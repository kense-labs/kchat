"""Disposable loopback services for KChat integration tests."""
from contextlib import contextmanager
from pathlib import Path
import os
import re
import secrets
import shlex
import shutil
import signal
import socket
import subprocess as sp
import time


def require(ok, message):
    if not ok:
        raise SystemExit(message)


def executable(name):
    path = shutil.which(name)
    require(path, "Required test tool not found: " + name)
    return str(Path(path).absolute())


_workspace_k = (Path.cwd().parent / "klang" / "build" / "k")
k = executable(os.getenv("K_BIN") or (str(_workspace_k) if _workspace_k.is_file() else "k"))
loopback = "127.0.0.1"
root = Path.cwd()
# No deployment URLs, injected make variables or client auth settings.
base = {key: value for key, value in os.environ.items()
        if not key.startswith(("PG", "REDIS", "KCHAT", "KFS_", "KBOOT_", "KACT", "KFIK", "MAKE"))
        and key not in ("K", "MFLAGS", "DATABASE_URL", "ENV", "BASH_ENV")}
base.update(K=shlex.quote(k), NO_PROXY="localhost,127.0.0.1,::1", no_proxy="localhost,127.0.0.1,::1")
base.setdefault("LC_ALL", "en_US.UTF-8")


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
def child(args, folder, label, stop_signal=signal.SIGTERM, *, env=base, cwd=None):
    # Keep the actual foreground child handle. Never stop a service by name,
    # by port, or by an externally supplied PID or data directory.
    with (folder / (label + ".log")).open("wb") as log:
        proc = sp.Popen(args, cwd=cwd or folder, env=env, stdout=log, stderr=log)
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


@contextmanager
def postgres_cluster(folder):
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
        yield user, port, password


@contextmanager
def private_gateway(folder, *, clients=()):
    """Run a stable copy of the stack on disposable loopback ports."""
    from check_e2e_ports import check_ports
    ports = set()
    while len(ports) < 7:
        ports.add(free_port())
    control = ports.pop()
    mapping = dict(zip(range(9000, 9006), sorted(ports)))
    host = f"{loopback}:{mapping[9000]}"
    password = secrets.token_urlsafe(24)
    env = dict(base, KCHAT_ADMIN_INITIAL_PASSWORD=password, KCHAT_DATABASE_URL=str(folder / "chat.db"),
               KCHAT_PUBLIC_HOST=host, KCHAT_STORAGE_DIR=str(folder / "objects"), KCHAT_STORAGE_BACKEND="local")
    for name in ("build/kchat-server", "build/wallet/ethers.js", *clients):
        (folder / name).parent.mkdir(exist_ok=True, parents=True)
        shutil.copy2(root / name, folder / name)
    (folder / "gateway").mkdir()
    for name in ("kact.kcl", "gateway/kchat.acl"):
        text = (root / name).read_text().replace("0.0.0.0:9000", "127.0.0.1:9000")
        text = re.sub(r"\b900[0-5]\b", lambda hit: str(mapping[int(hit[0])]), text)
        (folder / name).write_text(text)
    check_ports([control, *ports])
    options = ["--port", str(control)]
    with child(["kact", "up", *options], folder, "kact", env=env, cwd=folder) as proc:
        try:
            time.sleep(2)
            require(proc.poll() is None, "Private kact supervisor exited at startup")
            run(["kact", "wait", *options, "--timeout", "120"], cwd=folder, env=env, timeout=130)
            require(proc.poll() is None and (folder / "chat.db").is_file(), "Missing private KChat stack")
            yield env
            require(proc.poll() is None, "Supervisor exited during the test")
        finally:
            if proc.poll() is None:
                run(["kact", "down", *options], env=env, cwd=folder, timeout=25, stdout=sp.DEVNULL)
