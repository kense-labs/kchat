"""Smoke the admin console on a fresh, isolated kact E2E database."""
from concurrent.futures import ThreadPoolExecutor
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
    script = get("/admin/console.js")
    assert "/admin/api/" in script and "apps:['应用管理'" in script and "scope.onchange" in script
    assert "scope.value='kchat'" not in script and "loadMore" in script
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

    def paged(path, field):
        separator = "&" if "?" in path else "?"
        url = path + separator + "limit=1"
        expected = [item[field] for item in api(path, admin)["items"]]
        assert len(expected) > 1, path
        seen = []
        for _ in range(len(expected)):
            page = api(url, admin)
            assert len(page["items"]) == 1
            seen.append(page["items"][0][field])
            assert page["has_more"] == bool(page["offset"]) == (len(seen) < len(expected))
            url = path + separator + "limit=1&offset=" + page["offset"]
        assert seen == expected and len(set(seen)) == len(seen), path

    paged("apps/list", "app_key")
    for invalid in ("limit=0", "limit=201", "offset=invalid"):
        get("/admin/api/apps/list?" + invalid, 400, token=admin)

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
    session = api("imapiagent", admin, dict(app_key=key, path="/users/register", method="POST",
                                           body=json.dumps(dict(user_id="file_writer"))))
    verify_file_publication(origin, key, session["token"])
    paged("accounts/list", "account")
    paged("apps/users/list?app_key=" + key, "user_id")
    paged(queue + params, "id")
    print("PASS admin app selection and pagination across accounts, users and admission requests")
    print("PASS server API admission and existing account login")
    print("PASS wallet admission, duplicate requests, approvals, rejection and existing identity")
    print("PASS admin console routes, login, resources, moderation and account permissions")


def verify_file_publication(origin, app, token):
    fid = "parallel-" + secrets.token_hex(8)
    headers = {"x-kchat-app": app, "Authorization": token, "Content-Type": "application/octet-stream"}

    def write(data):
        req = urllib.request.Request(origin + "/kchat/files/upload?id=" + fid, data, headers)
        try:
            response = urllib.request.urlopen(req, timeout=15)
        except urllib.error.HTTPError as error:
            response = error
        with response:
            return (response.status, json.load(response)["code"]), data

    with ThreadPoolExecutor(max_workers=4) as pool:
        results = list(pool.map(write, [b"first", b"other", b"first", b"third"]))
    winners = [body for status, body in results if status == (200, 0)]
    assert len(winners) == 1, results
    assert sum(status == (409, 15003) for status, _ in results) == 3, results
    req = urllib.request.Request(origin + "/kchat/files/" + fid, headers=headers)
    with urllib.request.urlopen(req, timeout=10) as downloaded:
        assert downloaded.read() == winners[0]
    print("PASS concurrent publication, duplicate conflicts and unchanged object bytes")


if __name__ == "__main__":
    if os.environ.get("KCHAT_ADMIN_TEST_DB") != "isolated":
        raise SystemExit("Requires an isolated test database. Run via make e2e.")
    check_console(int(os.environ.get("KCHAT_ADMIN_TEST_PORT", "9000")))
