#!/usr/bin/env bash
# Default: disposable loopback Redis + SQLite. KCHAT_TEST_POSTGRES=1 adds
# PostgreSQL 16. KCHAT_TEST_STACK=1 also runs the local kact/kfik E2E stack.
set -eu
cd "$(dirname "$0")/.."
exec python3 -B - <<'PY'
from pathlib import Path
import os
import secrets
import subprocess as sp
import tempfile
from scripts.live_fixtures import (base, child, executable, free_port, k, loopback,
                                   postgres_cluster, ready, require, run)
from scripts.check_e2e_ports import check_ports

redis = executable("redis-server")
cli = executable("redis-cli")
use_pg = os.getenv("KCHAT_TEST_POSTGRES") == "1"
use_stack = os.getenv("KCHAT_TEST_STACK") == "1"

def stack_suite(port, password, info):
    # Existing live test clients and kfik config require these loopback ports.
    # Refuse to attach to a running stack, even if it appears healthy.
    check_ports(range(9000, 9006))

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
            with postgres_cluster(folder) as (_, pg_port, password):
                run([folder / "redis_directory_test"], cwd=folder,
                    env=dict(tests, KCHAT_DIRECTORY_TEST_PG_PORT=str(pg_port),
                             KCHAT_DIRECTORY_TEST_PG_PASSWORD=password))
        if use_stack:
            require(info("server").get("process_id") == str(proc.pid), "Test Redis unavailable")
            stack_suite(port, secret, info)
PY
