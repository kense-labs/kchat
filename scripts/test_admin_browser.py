"""Drive the real management console on a private kact + kfik stack in a new headless profile."""
import json
import os
from pathlib import Path
import secrets
import shutil
import tempfile
from urllib.parse import urlsplit

from playwright.sync_api import expect, sync_playwright

from live_fixtures import private_gateway, require


def chromium_path(playwright):
    candidates = [os.getenv("CHROME_BIN"), "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome",
                  "/Applications/Chromium.app/Contents/MacOS/Chromium", shutil.which("google-chrome"),
                  shutil.which("chromium"), shutil.which("chromium-browser"), playwright.chromium.executable_path]
    path = next((name for name in candidates if name and Path(name).is_file() and os.access(name, os.X_OK)), None)
    require(path, "Chrome or Chromium required. Set CHROME_BIN to the browser executable.")
    return path


def exercise(page, origin, password):
    select = page.locator
    rows = select("#content tbody tr")
    scope = select("#scope")
    reviews = select('nav [data-key="reviews"]')
    add = select("#add")

    def fixture(route, data=None, expected=200):
        # Use the browser's actual same-origin cookie policy. Playwright's
        # separate HTTP client treats Secure cookies on loopback differently.
        status, code = page.evaluate("""async ([path, body]) => {
            const response = await fetch('/admin/api/' + path, {
                method: body ? 'POST' : 'GET', headers: {'Content-Type':'application/json'},
                body: body ? JSON.stringify(body) : undefined, redirect: 'error'
            });
            return [response.status, (await response.json()).code];
        }""", [route, data])
        require(status == expected and (code == 0) == (expected == 200),
                f"Fixture {route} returned HTTP {status} with code {code}")

    def ready():
        expect(select("#refresh")).to_be_enabled()
        expect(select("#content table")).to_be_visible()

    def navigate(section):
        select(f'nav [data-key="{section}"]').click()
        ready()

    def login(account, secret):
        expect(select("#signIn")).to_be_visible()
        select("#account").fill(account)
        select("#password").fill(secret)
        select("#signIn button[type=submit]").click()
        expect(select("#identity")).to_have_text(account)
        ready()

    def logout():
        with page.expect_response(origin + "/admin/api/logout") as result:
            select("#logout").click()
        require(result.value.status == 200, "Logout request failed")
        expect(select("#signIn")).to_be_visible()
        page.reload()
        expect(select("#signIn")).to_be_visible()
        expect(select("#shell")).to_be_hidden()

    def submit(fields):
        add.click()
        for key, value in fields.items():
            select(f'#editor input[name="{key}"]').fill(value)
        select("#submit").click()
        expect(select("dialog")).to_be_hidden()
        ready()

    page.goto(origin + "/admin/", wait_until="domcontentloaded")
    login("admin", password)
    expect(reviews).to_be_visible()
    expect(scope).to_have_value("kchat")
    page.reload()
    expect(select("#identity")).to_have_text("admin")
    ready()

    navigate("apps")
    name = "Browser " + secrets.token_hex(4)
    submit({"app_name": name})
    created = rows.filter(has_text=name)
    expect(created).to_have_count(1)
    created.get_by_role("button", name="查看用户").click()
    ready()
    expect(scope).to_be_visible()
    key = scope.input_value()
    require(key and key != "kchat", "Selecting the new app did not change the active scope")
    expect(rows).to_have_count(0)
    # The default seeded bot is deliberately hidden from the user directory.
    fixture("imapiagent", dict(app_key="kchat", path="/users/register", method="POST",
                               body=json.dumps(dict(user_id="browser_fixture_user", nickname="Browser User"))))
    scope.select_option("kchat")
    ready()
    expect(rows.filter(has_text="browser_fixture_user")).to_have_count(1)
    scope.select_option(key)
    ready()
    expect(rows).to_have_count(0)

    # Set up enough data for both ten-row UI pages and a server cursor.
    words = [{"word": f"fixture-{n:03d}"} for n in range(211)]
    for start in range(0, len(words), 100):
        fixture("apps/sensitivewords/add", dict(app_key=key, words=words[start:start + 100]))
    navigate("sensitivewords")
    expect(rows).to_have_count(10)
    expect(select("#more")).to_be_visible()
    first = rows.all_text_contents()
    select("#next").click()
    expect(rows).to_have_count(10)
    require(set(first).isdisjoint(rows.all_text_contents()), "Second page repeated rows")
    select("#prev").click()
    require(rows.all_text_contents() == first, "Previous page did not restore its rows")
    with page.expect_response(lambda response: "offset=" in response.url and
                              urlsplit(response.url).path == "/admin/api/apps/sensitivewords/list") as more:
        select("#more").click()
    require(more.value.status == 200, "Cursor request failed")
    expect(select("#more")).to_have_count(0)
    expect(select("footer")).to_contain_text(str(len(words)))
    select("#query").fill("fixture-000")
    expect(rows).to_have_count(1)
    expect(rows.first).to_contain_text("fixture-000")
    scope.select_option("kchat")
    ready()
    expect(rows).to_have_count(0)

    navigate("reviews")
    expect(select("#allowLogin")).to_be_visible()
    navigate("accounts")
    member = "operator_" + secrets.token_hex(4)
    secret = secrets.token_urlsafe(18)
    submit(dict(account=member, password=secret, password_confirm=secret))
    expect(rows.filter(has_text=member).get_by_role("button", name="停用")).to_be_visible()
    logout()
    login(member, secret)
    expect(reviews).to_be_hidden()
    navigate("accounts")
    expect(add).to_be_hidden()
    expect(select("#content button[data-op]")).to_have_count(0)
    fixture("apps/admission-policies?appKey=kchat", expected=403)
    logout()


def main():
    os.umask(0o077)
    with tempfile.TemporaryDirectory(prefix="kchat-browser-", dir="/tmp") as tmp, sync_playwright() as playwright:
        folder = Path(tmp)
        binary = chromium_path(playwright)
        with private_gateway(folder) as env:
            origin = "http://" + env["KCHAT_PUBLIC_HOST"]
            password = env["KCHAT_ADMIN_INITIAL_PASSWORD"]
            browser = playwright.chromium.launch_persistent_context(
                user_data_dir=str(folder / "profile"), executable_path=binary, headless=True,
                args=["--disable-background-networking", "--disable-component-update", "--no-first-run",
                      "--no-proxy-server", "--host-resolver-rules=MAP * ~NOTFOUND, EXCLUDE 127.0.0.1",
                      "--password-store=basic", "--use-mock-keychain"],
                locale="zh-CN", viewport={"width": 1440, "height": 960}, service_workers="block")
            try:
                browser.route("**/*", lambda route: route.continue_() if route.request.url.startswith(origin + "/")
                              else route.abort())
                page = browser.new_page()
                errors = []
                page.on("pageerror", lambda error: errors.append(error.name))
                page.on("console", lambda msg: errors.append("script blocked by CSP")
                        if "Executing inline script violates" in msg.text else None)
                try:
                    exercise(page, origin, password)
                finally:
                    require(not errors, f"Unhandled page errors: {errors}")
            finally:
                browser.close()
    print("PASS admin browser login, restore, app create/switch, pagination, role restrictions and logout")


if __name__ == "__main__":
    main()
