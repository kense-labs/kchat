"""Run the native desktop smoke test with a disposable local service stack."""
import os
import secrets
import tempfile

from check_e2e_ports import check_ports
from live_fixtures import base, free_port, k, run

if __name__ == "__main__":
    os.umask(0o077)
    with tempfile.TemporaryDirectory(prefix="kchat-smoke-") as folder:
        port = free_port()
        check_ports([port, *range(9000, 9006)])
        env = dict(base, KACT_PORT=str(port), KCHAT_ADMIN_INITIAL_PASSWORD=secrets.token_urlsafe(24),
                   KCHAT_STORAGE_BACKEND="local", KCHAT_STORAGE_DIR=folder + "/objects",
                   KCHAT_SERVER_URL="http://127.0.0.1:9000", KCHAT_REQUIRE_LIVE="1",
                   KCHAT_DATABASE_URL=folder + "/chat.db")
        run([k, "task", "dev", "--", "--smoke"], env=env, timeout=None)
