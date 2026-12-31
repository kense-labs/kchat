"""Exercise every supported DB/store pair with real binaries and temporary data."""
from contextlib import ExitStack, contextmanager
import os
from pathlib import Path
import secrets
import socket
import subprocess as sp
import tempfile
import time

from check_e2e_ports import check_ports
from live_fixtures import (base, child, executable, free_port, loopback, postgres_cluster,
                           ready, require, root, run)


@contextmanager
def kfs_store(folder, env):
    binary = executable(os.getenv("KFS_BIN", str(root.parent / "kfs/build/kfs")))
    port = free_port()
    access, secret = "kchat_test", secrets.token_hex(24)
    endpoint = f"http://{loopback}:{port}"
    bucket = "kchat-" + secrets.token_hex(8)

    def request(method):
        return run(["curl", "-q", "-fsS", "--max-time", "10", "--aws-sigv4", "aws:amz:us-east-1:s3",
                    "-K", "-", "-X", method, endpoint + "/" + bucket],
                   input=f'user = "{access}:{secret}"\n'.encode(), stdout=sp.PIPE).stdout

    def listening():
        with socket.socket() as sock:
            return sock.connect_ex((loopback, port)) == 0

    with child([binary, "server", "--data-dir", folder / "kfs", "--host", loopback, "--port", str(port),
                "--access-key", access], folder, "kfs",
               env=dict(base, KFS_ROOT_SECRET=secret, KFS_ENC_KEY=secrets.token_hex(32))) as proc:
        ready(proc, listening, "KFS")
        request("PUT")
        env.update(KCHAT_KFS_ENDPOINT=endpoint, KCHAT_KFS_REGION="us-east-1",
                   KCHAT_KFS_ACCESS_KEY=access, KCHAT_KFS_SECRET_KEY=secret, KCHAT_KFS_BUCKET=bucket)
        yield
        require(b"<Contents>" in request("GET"), "No live objects found in the KFS test bucket")
        require(not (folder / "objects").exists(), "KFS must not fall back to local storage")


@contextmanager
def gateway(folder, env):
    # Launch the production server-only layout. Changes to the editor's
    # working tree must not restart a service during a multi-step fixture.
    for name in ("kact.kcl", "gateway"):
        (folder / name).symlink_to(root / name)
    (folder / "build").mkdir()
    for name in ("kchat-server", "wallet"):
        (folder / "build" / name).symlink_to(root / "build" / name)
    port = free_port()
    check_ports([port, *range(9000, 9006)])
    options = ["--port", str(port)]
    with child(["kact", "up", *options], folder, "kact", env=env, cwd=folder) as proc:
        try:
            time.sleep(2)
            require(proc.poll() is None, "kact failed at startup")
            run(["kact", "wait", *options, "--timeout", "120"], env=env, cwd=folder, timeout=130)
            yield
        finally:
            if proc.poll() is None:
                run(["kact", "down", *options], env=env, cwd=folder, timeout=25, stdout=sp.DEVNULL)


def suite(database, store):
    print(f"Starting {database} + {store}")
    with tempfile.TemporaryDirectory(dir="/tmp", prefix="kchat-files-") as tmp, ExitStack() as services:
        folder = Path(tmp)
        env = dict(base, KCHAT_ADMIN_INITIAL_PASSWORD=secrets.token_urlsafe(24),
                   KCHAT_SERVER_URL=f"http://{loopback}:9000", KCHAT_STORAGE_DIR=str(folder / "objects"),
                   KCHAT_DATABASE_URL=str(folder / "chat.db"), KCHAT_LIVE_E2E="1", KCHAT_PAY_FAUCET="1", KCHAT_ADMIN_TEST_DB="isolated")
        if database == "postgres":
            user, port, password = services.enter_context(postgres_cluster(folder))
            env["KCHAT_DATABASE_URL"] = f"postgresql://{user}:{password}@{loopback}:{port}/{user}"
        if store == "kfs":
            services.enter_context(kfs_store(folder, env))
        else:
            env["KCHAT_STORAGE_BACKEND"] = "local"
        with gateway(folder, env):
            run(["./build/e2e_live"], env=env)
            run(["./build/cli_live"], env=env)
            run(["python3", "-B", "scripts/test_admin_console.py"], env=env)
        if store == "local":
            require(any((folder / "objects/files").glob("*")), "No live files found in temporary local storage")
        if database == "sqlite":
            require((folder / "chat.db").stat().st_size > 0, "Temporary SQLite DB was not initialized")
        else:
            require(not (folder / "chat.db").exists(), "Unexpected SQLite fallback")
    print(f"PASS {database} + {store}")


if __name__ == "__main__":
    os.umask(0o077)
    for database in ("sqlite", "postgres"):
        for store in ("kfs", "local"):
            suite(database, store)
