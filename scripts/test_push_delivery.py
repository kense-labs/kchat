"""Exercise production offline delivery against a disposable loopback HTTP v1 receiver."""
from contextlib import ExitStack, contextmanager
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import os
import re
from pathlib import Path
import secrets
import tempfile
from threading import Thread

from live_fixtures import base, loopback, postgres_cluster, require, run
from test_storage_matrix import gateway


@contextmanager
def receiver():
    events = []

    class Endpoint(BaseHTTPRequestHandler):
        def log_message(self, *args):
            pass

        def do_POST(self):
            message = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
            events.append((self.path, self.headers.get("Authorization") == "Bearer local-fixture", message))
            status = 200 if 2 <= len(events) <= 5 else 503
            body = b'{"name":"projects/kchat-fixture/messages/accepted"}' if status == 200 else b'{}'
            self.send_response(status)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

    with ThreadingHTTPServer((loopback, 0), Endpoint) as server:
        worker = Thread(target=server.serve_forever, daemon=True)
        worker.start()
        try:
            yield server.server_port, events
        finally:
            server.shutdown()
            worker.join()


def suite(database):
    with tempfile.TemporaryDirectory(dir="/tmp", prefix="kchat-push-") as tmp, ExitStack() as services:
        folder = Path(tmp)
        port, events = services.enter_context(receiver())
        env = dict(base, KCHAT_ADMIN_INITIAL_PASSWORD=secrets.token_urlsafe(24),
                   KCHAT_SERVER_URL=f"http://{loopback}:9000", KCHAT_STORAGE_DIR=str(folder / "objects"),
                   KCHAT_STORAGE_BACKEND="local", KCHAT_DATABASE_URL=str(folder / "chat.db"),
                   KCHAT_FCM_PROJECT_ID="kchat-fixture", KCHAT_PUSH_TEST="isolated", KCHAT_FCM_TEST_PORT=str(port))
        if database == "postgres":
            user, db_port, password = services.enter_context(postgres_cluster(folder))
            env["KCHAT_DATABASE_URL"] = f"postgresql://{user}:{password}@{loopback}:{db_port}/{user}"
        with gateway(folder, env):
            run(["./build/push_live"], env=env, timeout=90)
        require(len(events) == 7, "Unexpected delivery count after logout, revocation, or WebSocket replay")
        ids = []
        registrations = []
        expected = ["direct", "direct", "mention", "group", "mention", "direct", "direct"]
        for (path, authorized, request), token, audience in zip(events, ["retry"] * 5 + ["logout", "revoke"], expected):
            require(path == "/v1/projects/kchat-fixture/messages:send" and authorized, "Bad HTTP v1 request")
            notification_id = request["message"]["data"]["notificationId"]
            registration = request["message"]["data"]["registrationId"]
            require(re.fullmatch("[A-Za-z0-9]{24}", registration), "Missing registration binding")
            registrations.append(registration)
            ids.append(notification_id)
            require(isinstance(notification_id, str) and notification_id.isdecimal() and
                    request == {"message": {"token": token, "android": {"priority": "HIGH"},
                                            "data": {"kind": "message", "notificationId": notification_id,
                                                     "registrationId": registration, "audience": audience}}},
                    "Delivery was not limited to the expected data-only notification")
        require(ids[0] == ids[1] and len(set(ids)) == 6, "Retry identity changed or independent events collided")
        require(len(set(registrations[:5])) == 1 and len(set(registrations)) == 3, "Registration rotation mismatch")
    print("PASS", database, "live push registration, presence, retry, replay, mention filtering, logout and revocation")


if __name__ == "__main__":
    os.umask(0o077)
    suite("sqlite")
    if os.environ.get("KCHAT_PUSH_TEST_POSTGRES") == "1":
        suite("postgres")
