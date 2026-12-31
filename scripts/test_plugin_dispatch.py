"""Use a disposable kact gateway, wallet and HTTP receiver to test plugin delivery."""
from contextlib import contextmanager
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import os
from pathlib import Path
import secrets
import sqlite3
import tempfile
from threading import Lock, Thread
import time
import urllib.request

from live_fixtures import base, loopback, require, run
from test_storage_matrix import gateway

origin = f"http://{loopback}:9000"


@contextmanager
def receiver():
    calls = []
    lock = Lock()

    class Endpoint(BaseHTTPRequestHandler):
        def log_message(self, *args):
            pass

        def do_POST(self):
            event = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
            with lock:
                if self.path == "/v1/events":
                    kind = self.headers.get("X-KChat-Plugin-Event")
                    message_id = event["msgId"]
                    result = 200
                else:
                    kind = event["event_type"]
                    message_id = event["payload"]["msg_id"]
                    retry = any(row[1] == message_id and row[0] == "/hook" for row in calls)
                    result = 204 if self.path == "/hook" and retry else 503
                calls.append((self.path, message_id, kind, result, event))
            body = b'{"cards":[]}' if result == 200 else b""
            self.send_response(result)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            if body:
                self.wfile.write(body)

    with ThreadingHTTPServer((loopback, 0), Endpoint) as server:
        worker = Thread(target=server.serve_forever, daemon=True)
        worker.start()
        try:
            yield f"http://{loopback}:{server.server_port}", calls
        finally:
            server.shutdown()
            worker.join()


def admin(password):
    cookie = ""

    def post(route, **fields):
        nonlocal cookie
        headers = {"Content-Type": "application/json"}
        if cookie:
            headers["Cookie"] = cookie
        request = urllib.request.Request(origin + "/admin/api/" + route, json.dumps(fields).encode(), headers)
        with urllib.request.urlopen(request, timeout=10) as response:
            if route == "login":
                cookie = response.headers.get("Set-Cookie", "").split(";", 1)[0]
                require(cookie.startswith("kchat_admin="), "No isolated admin session")
            result = json.load(response)
            require(result["code"] == 0, "Fixture request failed for " + route)
            return result.get("data")

    post("login", account="admin", password=password)
    return post


def await_stats(delivered, retried, dead):
    expected = (delivered, retried, dead, 0)
    until = time.monotonic() + 25
    while time.monotonic() < until:
        with urllib.request.urlopen(origin + "/kchat/broker/stats", timeout=5) as response:
            stats = json.load(response)
        actual = tuple(stats[key] for key in ("delivered", "retried", "dead", "suppressed"))
        if actual == expected:
            return
        time.sleep(0.1)
    raise SystemExit(f"Unexpected broker counters {actual}, expected {expected}")


def exercise(env, endpoint, calls):
    post = admin(env["KCHAT_ADMIN_INITIAL_PASSWORD"])
    post("plugins/register", app_key="kchat", plugin_id="kense.fixture", endpoint_url=endpoint, enabled=True)
    post("apps/eventsubconfig/set", app_key="kchat", event_sub_url=endpoint + "/hook")
    run(["./build/plugin_live"], env=env, timeout=60)
    await_stats(delivered=3, retried=2, dead=0)

    plugins = [row for row in calls if row[0] == "/v1/events"]
    require(len(plugins) == 1 and plugins[0][2] == "slash_cmd" and plugins[0][4]["text"] == "/plugin kense.fixture",
            "Disabled or replayed messages reached the plugin, or the enabled event was lost")
    hooks = [row for row in calls if row[0] == "/hook"]
    ids = {row[1] for row in hooks}
    require(len(ids) == 2 and plugins[0][1] in ids, "Missing or extra WebSocket webhook IDs")
    for message_id in ids:
        require([(row[2], row[3]) for row in hooks if row[1] == message_id] ==
                [("msg_send", 503), ("msg_send", 204)], "Webhook retry missed its real HTTP status")

    post("apps/eventsubconfig/set", app_key="kchat", event_sub_url=endpoint + "/dead")
    body = dict(sender_id="plugin-bot", target_id=plugins[0][4]["senderId"], msg_type="kchat:text",
                msg_content=json.dumps(dict(content="fixture")))
    sent = post("imapiagent", app_key="kchat", method="POST", path="/messages/private/send", body=json.dumps(body))
    require(len(sent) == 1, "Signed API failed to send message")
    await_stats(delivered=3, retried=6, dead=1)
    dead_id = sent[0]["msg_id"]
    require(len(calls) == 10 and [row[1:4] for row in calls if row[0] == "/dead"] ==
            [(dead_id, "msg_send", 503)] * 5, "Signed API webhook did not exhaust exactly five attempts")
    db = sqlite3.connect(Path(env["KCHAT_DATABASE_URL"]).as_uri() + "?mode=ro", uri=True)
    try:
        rows = db.execute("SELECT msg_id, status, attempts, last_error FROM plugin_event_outbox").fetchall()
        require(sorted(rows) == sorted([(plugins[0][1], 2, 0, ""), (dead_id, 3, 5, "http_503")] +
                                       [(message_id, 2, 1, "") for message_id in ids]),
                "Persisted outbox state diverged from HTTP results or replayed events")
    finally:
        db.close()


if __name__ == "__main__":
    os.umask(0o077)
    with tempfile.TemporaryDirectory(dir="/tmp", prefix="kchat-plugins-") as tmp:
        folder = Path(tmp)
        env = dict(base, KCHAT_ADMIN_INITIAL_PASSWORD=secrets.token_urlsafe(24), KCHAT_SERVER_URL=origin,
                   KCHAT_STORAGE_DIR=str(folder / "objects"), KCHAT_STORAGE_BACKEND="local",
                   KCHAT_DATABASE_URL=str(folder / "chat.db"), KCHAT_PLUGIN_LIVE="isolated")
        with gateway(folder, env), receiver() as (endpoint, calls):
            exercise(env, endpoint, calls)
    print("PASS live plugin binding, WebSocket replay, webhook retry and signed API dead letter")
