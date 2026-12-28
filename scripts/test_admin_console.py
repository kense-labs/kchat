"""Smoke the admin console on a fresh, isolated kact E2E database."""
from pathlib import Path
import json
import os
import secrets
import subprocess
import urllib.error
import urllib.request


def check_console(port=9000):
    origin = f"http://127.0.0.1:{port}"

    def get(path, status=200, body=None, token=None):
        headers = {"Content-Type": "application/json"}
        if token:
            if token.startswith("kchat_admin="):
                headers["Cookie"] = token
            else:
                headers["Authorization"] = token
        payload = json.dumps(body).encode() if body is not None else None
        req = urllib.request.Request(origin + path, payload, headers)
        try:
            response = urllib.request.urlopen(req, timeout=10)
        except urllib.error.HTTPError as error:
            response = error
        with response:
            assert response.status == status, (path, response.status)
            return response.read().decode()

    for path in ["/admin", "/admin/"]:
        html = get(path)
        assert "/admin/console.js" in html
        assert 'rel="icon" href="/admin/kchat.png"' in html
        assert html.count('src="/admin/kchat.png"') == 2
        form = html.split('<form id="signIn"', 1)[1].split("</form>", 1)[0]
        assert "<h1>KChat</h1>" not in form and 'placeholder="请输入账号"' in form
        for name, autocomplete in [("account", "username"), ("password", "current-password")]:
            assert f'autocomplete="{autocomplete}"' in form
            assert f'aria-describedby="{name}Hint"' in form and f'id="{name}Hint"' in form
    for account, password in [("", "sample"), ("admin", "")]:
        result = json.loads(get("/admin/api/login", 400, dict(account=account, password=password)))
        assert result["code"] == 17001
    for url, name in [("/admin/kchat.png", "kchat-flat-128.png"), ("/admin/auth-bg.png", "auth-bg.png")]:
        with urllib.request.urlopen(origin + url, timeout=10) as image:
            assert image.headers.get_content_type() == "image/png"
            assert image.read() == (Path(__file__).resolve().parents[1] / "assets" / name).read_bytes()
    wallet = "/kchat/v1/auth/wallet/"
    expired = get(wallet + "connect?id=expired")
    assert 'rel="icon" href="' + wallet + 'kchat.png"' in expired
    assert "登录请求已失效" in expired
    for path, asset in [("kchat.png", "kchat-flat-128.png"), ("auth-bg.png", "auth-bg.png")]:
        with urllib.request.urlopen(origin + wallet + path, timeout=10) as image:
            assert image.headers.get_content_type() == "image/png"
            assert image.read() == (Path(__file__).resolve().parents[1] / "assets" / asset).read_bytes()
    assert "--surface-base" in get("/admin/console.css")
    assert "/admin/api/" in get("/admin/console.js")
    get("/admin/api/apps/list", 401)
    get("/kchat/admin/apps/list", 404)

    def api(path, token=None, body=None):
        result = json.loads(get("/admin/api/" + path, body=body, token=token))
        assert result["code"] == 0, (path, result["code"])
        return result["data"]

    def login(account, password):
        payload = json.dumps(dict(account=account, password=password)).encode()
        request = urllib.request.Request(
            origin + "/admin/api/login", payload,
            {"Content-Type": "application/json"},
        )
        with urllib.request.urlopen(request, timeout=10) as response:
            result = json.loads(response.read().decode())
            cookie = response.headers.get("Set-Cookie", "").split(";", 1)[0]
        assert result["code"] == 0 and cookie.startswith("kchat_admin=")
        return cookie

    admin = login("admin", os.environ["KCHAT_ADMIN_INITIAL_PASSWORD"])
    app = api("apps/create", admin, {"app_name": "Console E2E"})
    key = app["app_key"]
    assert key in [r["app_key"] for r in api("apps/list", admin)["items"]]
    for page in ["users", "groups"]:
        assert api(f"apps/{page}/list?app_key={key}", admin)["items"] == []
    get(f"/admin/api/apps/bots/list?app_key={key}", 404, token=admin)

    def words():
        return [w["word"] for w in api("apps/sensitivewords/list?app_key=" + key, admin)["items"]]

    api("apps/sensitivewords/add", admin, dict(app_key=key, word="测试"))
    assert "测试" in words()
    api("apps/sensitivewords/delete", admin, dict(app_key=key, words=["测试"]))
    assert "测试" not in words()
    account = "test_" + secrets.token_hex(6)
    password = secrets.token_hex(12)
    api("accounts/add", admin, dict(account=account, password=password))
    member = login(account, password)
    get("/admin/api/accounts/disable", 403, dict(accounts=[account]), member)
    api("accounts/disable", admin, dict(accounts=[account], is_disable=1))
    get("/admin/api/apps/list", 401, token=member)
    api("accounts/disable", admin, dict(accounts=[account], is_disable=0))
    assert login(account, password)
    params = "?appKey=" + key
    policy = "apps/admission-policies" + params
    queue = "apps/registration-requests"
    decisions = queue + "/decisions" + params

    def save(enabled, mode):
        settings = dict(loginEnabled=enabled, registrationMode=mode)
        assert api(policy, admin, settings) == settings
        assert api(policy, admin) == settings

    def wallet(label, expected):
        code = subprocess.check_output(
            ["build/admission_live", str(port), key, label], text=True, timeout=45)
        assert int(code.strip()) == expected, (label, code, expected)

    def users():
        return api("apps/users/list?app_key=" + key, admin)["items"]

    def pending():
        return [r for r in api(queue + params, admin)["items"] if r["reviewState"] == 1]

    assert api(policy, admin) == dict(loginEnabled=1, registrationMode=1)
    get("/admin/api/" + policy, 403, dict(loginEnabled=0, registrationMode=0), member)
    get("/admin/api/" + policy, 400, dict(loginEnabled=1, registrationMode=8), admin)
    wallet("existing", 0)
    original = users()[0]["user_id"]
    save(1, 0)
    wallet("existing", 0)
    wallet("new", 18102)
    assert not pending() and users()[0]["user_id"] == original
    save(1, 2)
    wallet("existing", 0)
    wallet("new", 18103)
    wallet("new", 18103)
    waiting = pending()
    assert len(waiting) == 1 and len(users()) == 1
    approve = dict(requestId=waiting[0]["id"], decision=2)
    get("/admin/api/" + decisions, 403, approve, member)
    get("/admin/api/" + queue + "/decisions?appKey=kchat", 409, approve, admin)
    api(decisions, admin, approve)
    get("/admin/api/" + decisions, 409, approve, admin)
    wallet("new", 0)
    assert len(users()) == 2
    wallet("rejected", 18103)
    api(decisions, admin, dict(requestId=pending()[0]["id"], decision=3))
    wallet("rejected", 18104)
    save(0, 1)
    wallet("existing", 18101)
    save(1, 1)
    wallet("rejected", 18104)
    wallet("existing", 0)
    assert original in [u["user_id"] for u in users()]

    def register(subject, expected, route="/users/register"):
        command = dict(app_key=key, path=route, method="POST", body=json.dumps({"user_id": subject}))
        result = json.loads(get("/admin/api/imapiagent", 403 if expected else 200, command, admin))
        assert result["code"] == expected, (route, result["code"])
        assert bool((result.get("data") or {}).get("token")) == (expected == 0)

    save(1, 0)
    register("api_new", 18102)
    register("api_bot", 18102, "/bots/register")
    save(1, 2)
    register("api_new", 18103)
    assert len(pending()) == 1
    api(decisions, admin, dict(requestId=pending()[0]["id"], decision=2))
    register("api_new", 0)
    save(0, 2)
    register("api_new", 18101)
    save(1, 0)
    register("api_new", 0)
    save(1, 1)
    print("PASS server API admission and existing account login")
    print("PASS wallet admission, duplicate requests, approvals, rejection and existing identity")
    print("PASS admin console routes, login, resources, moderation and account permissions")


if __name__ == "__main__":
    if os.environ.get("KCHAT_ADMIN_TEST_DB") != "isolated":
        raise SystemExit("Requires an isolated test database. Run via make e2e.")
    check_console(int(os.environ.get("KCHAT_ADMIN_TEST_PORT", "9000")))
