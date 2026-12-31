"""Check operational reports through an isolated gateway and real WebSockets."""
from contextlib import ExitStack
import json
import os
from pathlib import Path
import secrets
import tempfile
import urllib.error
import urllib.request

from live_fixtures import base, loopback, postgres_cluster, require, run
from test_storage_matrix import gateway


def exercise(env):
    cookie = ""

    def api(route, body=None, expected=200):
        nonlocal cookie
        headers = {"Content-Type": "application/json"}
        if cookie:
            headers["Cookie"] = cookie
        payload = json.dumps(body).encode() if body is not None else None
        request = urllib.request.Request(env["KCHAT_SERVER_URL"] + "/admin/api/" + route, payload, headers)
        try:
            response = urllib.request.urlopen(request, timeout=10)
        except urllib.error.HTTPError as error:
            response = error
        with response:
            require(response.status == expected, f"{route} returned HTTP {response.status}, expected {expected}")
            result = json.load(response)
            if route == "login":
                cookie = response.headers.get("Set-Cookie", "").split(";", 1)[0]
                require(cookie.startswith("kchat_admin="), "Missing temporary admin session")
            require((result["code"] == 0) == (expected == 200), "Unexpected response code for " + route)
            return result.get("data")

    def stats(kind):
        return api(f"apps/statistic/{kind}?app_key=kchat")["items"]

    def signed(path, **fields):
        return api("imapiagent", dict(app_key="kchat", path=path, method="POST", body=json.dumps(fields)))

    api("login", dict(account="admin", password=env["KCHAT_ADMIN_INITIAL_PASSWORD"]))
    for suffix in ("list", "get"):
        api("apps/not-implemented/" + suffix, expected=404)
        api("apps/clientlogs/" + suffix, expected=503)
    for suffix in ("set", "upload"):
        api("apps/not-implemented/" + suffix, {"app_key": "kchat"}, 404)
    api("apps/statistic/unknown?app_key=kchat", expected=404)
    api("apps/statistic/useractivity", expected=400)
    api("apps/monitor/performance/get?node_name=missing", expected=404)
    api("apps/configs/set", dict(app_key="kchat", configs=dict(language="zh")))
    require(api("apps/configs/get?app_key=kchat")["configs"]["language"] == "zh", "Config read lost saved value")
    rules = "apps/interceptors/"
    api(rules + "add", dict(app_key="kchat", name="first", block_keyword="sample"))
    rule = api(rules + "list?app_key=kchat")["items"][0]
    replacement = dict(app_key="kchat", id=rule["id"], name="replacement", block_keyword="changed", sort=9)
    api(rules + "update", dict(replacement, interceptor_type=2), 501)
    api(rules + "update", dict(replacement, block_all=True), 400)
    api(rules + "update", dict(replacement, id=0), 400)
    other = api("apps/create", dict(app_name="Separate app"))["app_key"]
    api(rules + "update", dict(replacement, app_key=other), 404)
    account = dict(account="operator", password=secrets.token_hex(16))
    api("accounts/add", account)
    admin_cookie = cookie
    api("login", account)
    api(rules + "update", replacement, 403)
    api(rules + "delete", replacement, 403)
    cookie = admin_cookie
    require(api(rules + "list?app_key=kchat")["items"] == [rule], "Rejected change affected original rule")
    api(rules + "update", replacement)
    saved = api(rules + "list?app_key=kchat")["items"]
    require(len(saved) == 1 and saved[0]["id"] == rule["id"] and saved[0]["name"] == "replacement" and
            saved[0]["sort"] == 9 and json.loads(saved[0]["conf"])["block_keyword"] == "changed",
            "Interceptor update did not persist")
    api(rules + "delete", replacement)
    api(rules + "update", replacement, 404)
    api(rules + "delete", replacement, 404)
    require(api(rules + "list?app_key=kchat")["items"] == [], "Deleted rule remained active")
    api("accounts/disable", dict(accounts=["operator", "missing"]), 409)
    api("login", account)  # Earlier targets must have rolled back.
    cookie = admin_cookie
    api("plugins/toggle", dict(app_key="kchat", plugin_id="missing"), 409)
    api("apps/applications/update", dict(app_key="kchat", app_id="missing"), 409)
    api("apps/groups/dissolve", dict(app_key="kchat", group_ids=["missing"]), 409)
    api("apps/historymsgs/recall", dict(app_key="kchat", msg_id="missing"), 409)
    api("apps/historymsgs/del", dict(app_key="kchat", msgs=[dict(msg_id="missing")]), 409)
    api("apps/users/ban", dict(app_key="kchat", items=[dict(user_id="missing")]), 409)
    api("apps/sensitivewords/delete", dict(app_key="kchat", words=["missing"]), 409)

    api("plugins/register", dict(app_key="kchat", plugin_id="kense.fixture", endpoint_url="http://127.0.0.1:1", enabled=False))
    api("plugins/toggle", dict(app_key="kchat", plugin_id="kense.fixture", enabled=False))
    run(["./build/plugin_live"], env=env, timeout=45)
    require(sum(row["count"] for row in stats("connect")) == 2, "Missing authenticated connections")
    active = stats("useractivity")
    require(active and all(row["count"] == 1 for row in active), "Duplicate daily active user")
    require(api("apps/statistic/useractivity?app_key=other")["items"] == [], "Application counts mixed")
    signed("/users/register", user_id="report_receiver")
    signed("/users/register", user_id="report_receiver")
    require(sum(row["count"] for row in stats("userreg")) == 2, "Registration count included repeat login or bot")
    signed("/messages/private/send", sender_id="plugin-bot", target_id="report_receiver",
           msg_type="kchat:text", msg_content=json.dumps(dict(content="private fixture message")))
    for kind, mark in (("msg", "d"), ("msgrealtime", "m")):
        rows = stats(kind)
        require(sum(row["count"] for row in rows) == 3 and all(row["time_mark"].startswith(mark) for row in rows),
                "Missing or replayed messages in " + kind)
    business = api("apps/serverlogs/business?app_key=kchat")["items"]
    require(len(business) == 1 and business[0]["action"] == "message_sent" and
            "private fixture message" not in json.dumps(business), "Business log missing or contained text")
    for suffix in ("nodes", "get", "list"):
        row = api("apps/monitor/performance/" + suffix)["items"][0]
        require(row["node_name"] == "kchat-connect" and row["scope"] == "process" and
                row["totalConnections"] >= 2 and 0 <= row["activeConnections"] <= row["totalConnections"] and
                row["totalMessages"] == 2 and row["sampledAtMs"] > 0, "Connect process metrics not available")


def suite(database):
    with tempfile.TemporaryDirectory(dir="/tmp", prefix="kchat-observe-") as tmp, ExitStack() as services:
        folder = Path(tmp)
        env = dict(base, KCHAT_ADMIN_INITIAL_PASSWORD=secrets.token_urlsafe(24),
                   KCHAT_SERVER_URL=f"http://{loopback}:9000", KCHAT_STORAGE_BACKEND="local",
                   KCHAT_STORAGE_DIR=str(folder / "objects"), KCHAT_DATABASE_URL=str(folder / "chat.db"),
                   KCHAT_PLUGIN_LIVE="isolated", KCHAT_OBSERVABILITY_LIVE="isolated")
        if database == "postgres":
            user, port, password = services.enter_context(postgres_cluster(folder))
            env["KCHAT_DATABASE_URL"] = f"postgresql://{user}:{password}@{loopback}:{port}/{user}"
        with gateway(folder, env):
            exercise(env)
    print("PASS", database, "admin statistics, process metrics, logs and unavailable endpoints")


if __name__ == "__main__":
    os.umask(0o077)
    suite("sqlite")
    if os.environ.get("KCHAT_OBSERVABILITY_TEST_POSTGRES") == "1":
        suite("postgres")
