#!/usr/bin/env bash
# Default: disposable loopback Redis + SQLite. KCHAT_TEST_POSTGRES=1 adds
# PostgreSQL 16. KCHAT_TEST_STACK=1 also runs the local kact/kfik E2E stack.
set -eu
cd "$(dirname "$0")/.."
exec python3 - <<'PY'
from contextlib import contextmanager
from pathlib import Path
import os
import secrets
import shlex
import shutil
import signal
import socket
import subprocess as sp
import tempfile
import time


def require(ok, message):
    if not ok:
        raise SystemExit(message)


def executable(name):
    path = shutil.which(name)
    require(path, "Required test tool not found: " + name)
    return str(Path(path).absolute())


k = executable(os.getenv("K_BIN", "k"))
redis = executable("redis-server")
cli = executable("redis-cli")
use_pg = os.getenv("KCHAT_TEST_POSTGRES") == "1"
use_stack = os.getenv("KCHAT_TEST_STACK") == "1"
loopback = "127.0.0.1"
root = Path.cwd()
# No deployment URLs, injected make variables or client auth settings.
base = {key: value for key, value in os.environ.items()
        if not key.startswith(("PG", "REDIS", "KCHAT", "KBOOT_", "KACT", "KFIK", "MAKE"))
        and key not in ("K", "MFLAGS", "DATABASE_URL", "ENV", "BASH_ENV")}
base.update(K=shlex.quote(k), NO_PROXY="localhost,127.0.0.1,::1", no_proxy="localhost,127.0.0.1,::1")


def interrupted(signum, frame):
    raise SystemExit(128 + signum)


for sig in (signal.SIGTERM, signal.SIGHUP):
    signal.signal(sig, interrupted)


def run(args, *, env=base, cwd=root, timeout=180, **kwargs):
    return sp.run(args, cwd=cwd, env=env, timeout=timeout, check=True, **kwargs)


def free_port():
    for _ in range(128):
        port = 49152 + secrets.randbelow(16384)
        with socket.socket() as guard:
            try:
                guard.bind((loopback, port))
                return port
            except OSError:
                continue
    raise SystemExit("No unused high loopback port")


@contextmanager
def child(args, folder, label, stop_signal=signal.SIGTERM):
    # Keep the actual foreground child handle. Never stop a service by name,
    # by port, or by an externally supplied PID or data directory.
    with (folder / (label + ".log")).open("wb") as log:
        proc = sp.Popen(args, cwd=folder, env=base, stdout=log, stderr=log)
        try:
            yield proc
        finally:
            if proc.poll() is None:
                proc.send_signal(stop_signal)
                try:
                    proc.wait(timeout=6)
                except sp.TimeoutExpired:
                    proc.kill()
                    proc.wait()


def ready(proc, predicate, label):
    for _ in range(200):
        require(proc.poll() is None, "Temporary " + label + " stopped before initialization")
        if predicate():
            return
        time.sleep(0.05)
    raise SystemExit("Temporary " + label + " did not become ready")


def postgres_suite(folder, tests):
    paths = [os.getenv("PG_BIN"), "/opt/homebrew/opt/postgresql@16/bin",
             "/usr/local/opt/postgresql@16/bin", "/usr/lib/postgresql/16/bin"]
    if shutil.which("postgres"):
        paths.append(str(Path(shutil.which("postgres")).parent))
    pg = next((Path(p) for p in paths if p and (Path(p) / "postgres").is_file()
               and "16." in sp.check_output([str(Path(p) / "postgres"), "--version"], text=True)), None)
    require(pg, "PostgreSQL 16 required. Set PG_BIN to its bin directory.")
    port = free_port()
    user = "kchat_directory"
    password = secrets.token_hex(24)
    (folder / "pg-secret").write_text(password + "\n")
    run([pg / "initdb", "-D", "cluster", "--no-sync", "-U", user, "--pwfile=pg-secret",
         "--auth-host=scram-sha-256", "--auth-local=trust", "--locale=C", "--encoding=UTF8"],
        cwd=folder, stdout=sp.DEVNULL)
    pg_env = dict(base, PGHOST=loopback, PGPORT=str(port), PGUSER=user, PGPASSWORD=password)
    with child([pg / "postgres", "-D", "cluster", "-k", str(folder), "-h", loopback, "-p", str(port), "-F"],
               folder, "postgres", signal.SIGINT) as proc:
        def same_cluster():
            cmd = [pg / "psql", "-XAt", "-d", "postgres", "-c", "SHOW data_directory"]
            result = sp.run(cmd, cwd=folder, env=pg_env, stdout=sp.PIPE,
                            stderr=sp.DEVNULL, text=True, timeout=3)
            return result.returncode == 0 and Path(result.stdout.strip()).resolve() == (folder / "cluster").resolve()
        ready(proc, same_cluster, "PostgreSQL")
        run([pg / "createdb", user], env=pg_env, cwd=folder)
        run([folder / "redis_directory_test"], cwd=folder,
            env=dict(tests, KCHAT_DIRECTORY_TEST_PG_PORT=str(port), KCHAT_DIRECTORY_TEST_PG_PASSWORD=password))


def stack_suite(port, password, info):
    # Existing live test clients and kfik config require these loopback ports.
    # Refuse to attach to a running stack, even if it appears healthy.
    for n in range(9000, 9005):
        with socket.socket() as guard:
            try:
                guard.bind((loopback, n))
            except OSError:
                raise SystemExit(f"Refusing stack test: loopback port {n} is occupied")
    def counters():
        hits = int(info("stats")["keyspace_hits"])
        writes = info("commandstats").get("cmdstat_set", "calls=0")
        return hits, int(writes.split(",")[0].split("=")[1])
    prefix = "kchat-stack-" + secrets.token_hex(12) + ":"
    local = dict(base, KACT_PORT=str(free_port()), KCHAT_SERVER_URL="http://127.0.0.1:9000",
                 KCHAT_REDIS_HOST=loopback, KCHAT_REDIS_PORT=str(port), KCHAT_REDIS_PASSWORD=password,
                 KCHAT_REDIS_TIMEOUT_MS="100", KCHAT_REDIS_PREFIX=prefix)
    before_hits, before_sets = counters()
    # Let the project's e2e recipe run its own kact cleanup trap.
    run([k, "task", "e2e"], env=local, timeout=None)
    hits, sets = counters()
    print(f"Stack Redis hits +{hits-before_hits}, SET calls +{sets-before_sets}", flush=True)
    require(hits > before_hits and sets > before_sets, "Stack did not both read and populate the isolated cache")


os.umask(0o077)
with tempfile.TemporaryDirectory(prefix="kchat-cache-", dir="/tmp") as tmp:
    folder = Path(tmp)
    for name in ("redis_client_test", "redis_directory_test"):
        run([k, "build", name + ".k", "--locked", "--offline", "-O2", "-o", folder / name])
    port = free_port()
    secret = secrets.token_hex(24)
    (folder / "redis.conf").write_text(
        f'bind {loopback}\nport {port}\nprotected-mode yes\ndaemonize no\n'
        f'appendonly no\nsave ""\nrequirepass {secret}\n')
    with child([redis, "redis.conf"], folder, "redis") as proc:
        def info(section):
            result = sp.run([cli, "-h", loopback, "-p", str(port), "--raw", "INFO", section],
                            env=dict(base, REDISCLI_AUTH=secret), cwd=folder, stdout=sp.PIPE,
                            stderr=sp.DEVNULL, text=True, timeout=3)
            return dict(line.split(":", 1) for line in result.stdout.splitlines() if ":" in line)
        ready(proc, lambda: info("server").get("process_id") == str(proc.pid), "Redis")
        tests = dict(base, KCHAT_REDIS_TEST_PORT=str(port), KCHAT_REDIS_TEST_PASSWORD=secret)
        run([folder / "redis_client_test"], env=tests, cwd=folder)
        run([folder / "redis_directory_test"], env=tests, cwd=folder)
        if use_pg:
            postgres_suite(folder, tests)
        if use_stack:
            require(info("server").get("process_id") == str(proc.pid), "Test Redis unavailable")
            stack_suite(port, secret, info)
PY
