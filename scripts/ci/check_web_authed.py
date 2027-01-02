#!/usr/bin/env python3
"""Verify authenticated KChat Web UI/UX across desktop, tablet, and mobile viewports."""

from __future__ import annotations

import glob
import os
import sys
from playwright.sync_api import sync_playwright

VIEWPORTS = [
    (1440, 900),
    (1024, 768),
    (768, 1024),
    (390, 844),
    (430, 932),
    (320, 568),
    (844, 390),
]


def launch_browser(p):
    try:
        return p.chromium.launch(headless=True)
    except Exception:
        candidates = [
            c
            for c in glob.glob(
                os.path.expanduser("~/.cache/bombadil-browsers/**/chrome-headless-shell"),
                recursive=True,
            )
            if os.path.isfile(c) and os.access(c, os.X_OK)
        ]
        if not candidates:
            mac_chrome = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
            if os.path.isfile(mac_chrome) and os.access(mac_chrome, os.X_OK):
                candidates = [mac_chrome]
        if not candidates:
            raise
        return p.chromium.launch(headless=True, executable_path=candidates[0])


def assert_dom_invariants(page, label: str) -> None:
    metrics = page.evaluate(
        """() => {
          const overflow = Math.max(
            document.documentElement?.scrollWidth ?? 0,
            document.body?.scrollWidth ?? 0,
          ) - window.innerWidth;
          const seen = new Set();
          const dupIds = [];
          document.querySelectorAll('[id]').forEach((el) => {
            const id = el.getAttribute('id');
            if (!id) return;
            if (seen.has(id)) dupIds.push(id);
            seen.add(id);
          });
          let buttonsNoType = 0;
          document.querySelectorAll('button').forEach((btn) => {
            if (!btn.getAttribute('type')) buttonsNoType += 1;
          });
          return { overflow, dupIds, buttonsNoType };
        }"""
    )
    if metrics["overflow"] > 1:
        raise AssertionError(f"{label}: horizontal overflow {metrics['overflow']}px")
    if metrics["dupIds"]:
        raise AssertionError(f"{label}: duplicate DOM ids {metrics['dupIds']}")
    if metrics["buttonsNoType"] > 0:
        raise AssertionError(f"{label}: {metrics['buttonsNoType']} buttons missing type attribute")


def main() -> int:
    base = sys.argv[1] if len(sys.argv) > 1 else "http://127.0.0.1:9000"
    page_errors: list[str] = []
    dialog_triggered: list[str] = []

    with sync_playwright() as p:
        browser = launch_browser(p)
        context = browser.new_context(viewport={"width": 1440, "height": 900})
        page = context.new_page()
        page.on("pageerror", lambda err: page_errors.append(str(err)))
        page.on("dialog", lambda d: (dialog_triggered.append(d.message), d.dismiss()))

        page.goto(base, wait_until="networkidle")
        page.wait_for_selector(".login-shell", timeout=15000)

        # Create a fresh local wallet and sign in through the real Web UI
        page.click('button[data-lmode="create"]')
        page.fill("#in-new-pw1", "KChatGaPass!2027")
        page.fill("#in-new-pw2", "KChatGaPass!2027")
        page.click("#btn-create-login")
        page.wait_for_selector(".shell", timeout=20000)

        # 1. Desktop authenticated flow checks (1440x900)
        assert_dom_invariants(page, "authed-desktop-1440x900-chats")

        # Quick Menu -> QR Scan -> verify #btn-qr-scan-file is a focusable <button> -> Escape
        page.click("#btn-quick-group")
        page.wait_for_selector("#quick-menu", timeout=5000)
        page.click("#qm-scan")
        page.wait_for_selector("#btn-qr-scan-file", timeout=5000)
        tag = page.eval_on_selector("#btn-qr-scan-file", "el => `${el.tagName}:${el.getAttribute('type')}`")
        if tag != "BUTTON:button":
            raise AssertionError(f"Expected #btn-qr-scan-file to be BUTTON:button, got {tag}")
        if not page.eval_on_selector(".shell", "el => el.hasAttribute('inert')"):
            raise AssertionError("Expected .shell to be inert while QR scan dialog is open")
        page.keyboard.press("Escape")
        page.wait_for_selector(".qr-scan-modal", state="detached", timeout=5000)
        if page.eval_on_selector(".shell", "el => el.hasAttribute('inert')"):
            raise AssertionError("Expected .shell inert attribute to clear after closing dialog")

        # 1b. Create a second real user to verify live group chat, contextual search, @mention, and layered Escape
        ctx_b = browser.new_context(viewport={"width": 1440, "height": 900})
        page_b = ctx_b.new_page()
        page_b.on("pageerror", lambda err: page_errors.append(f"userB: {err}"))
        page_b.goto(base, wait_until="networkidle")
        page_b.wait_for_selector(".login-shell", timeout=15000)
        page_b.click('button[data-lmode="create"]')
        page_b.fill("#in-new-pw1", "KChatGaPassB!2027")
        page_b.fill("#in-new-pw2", "KChatGaPassB!2027")
        page_b.click("#btn-create-login")
        page_b.wait_for_selector(".shell", timeout=20000)
        user_b_id = page_b.evaluate(
            """() => {
              for (let i = 0; i < localStorage.length; i++) {
                const raw = localStorage.getItem(localStorage.key(i)) || '';
                if (raw.includes('"userId"')) {
                  try {
                    const parsed = JSON.parse(raw);
                    if (parsed?.userId) return parsed.userId;
                  } catch {}
                }
              }
              return '';
            }"""
        )
        if not user_b_id:
            raise AssertionError("Failed to read second user's userId from session storage")
        ctx_b.close()

        # User A creates a real group with User B through the UI
        page.click("#btn-quick-group")
        page.wait_for_selector("#qm-group", timeout=5000)
        page.click("#qm-group")
        page.wait_for_selector("#cg-name", timeout=5000)
        page.fill("#cg-name", "GA Verify Group")
        page.fill("#cg-members", user_b_id)
        page.click("#cg-submit")
        page.wait_for_selector("#msg-input", timeout=15000)

        # Send 3 messages and verify contextual in-chat search (1/2 -> 2/2) without hiding context
        for text in ("alpha release check", "beta middle context", "alpha final verify"):
            page.fill("#msg-input", text)
            page.keyboard.press("Enter")
            page.wait_for_function(
                "(needle) => (document.getElementById('msg-scroll')?.innerText || '').includes(needle)",
                arg=text,
                timeout=10000,
            )

        page.click("#btn-header-search")
        page.wait_for_selector("#chat-msg-search", timeout=5000)
        page.fill("#chat-msg-search", "alpha")
        page.wait_for_function(
            "() => (document.getElementById('chat-search-bar')?.innerText || '').includes('1/2')",
            timeout=5000,
        )
        if "beta middle context" not in (page.inner_text("#msg-scroll") or ""):
            raise AssertionError("In-chat search hid non-matching surrounding context message")
        page.click("#btn-chat-search-next")
        page.wait_for_function(
            "() => (document.getElementById('chat-search-bar')?.innerText || '').includes('2/2')",
            timeout=5000,
        )
        page.keyboard.press("Escape")
        page.wait_for_selector("#chat-search-bar", state="detached", timeout=5000)

        # Verify group @mention listbox keyboard navigation (ArrowDown + Enter inserts without sending)
        page.click("#msg-input")
        page.type("#msg-input", "hi @")
        page.wait_for_selector('#mention-popover[role="listbox"]', timeout=5000)
        page.keyboard.press("ArrowDown")
        page.keyboard.press("Enter")
        page.wait_for_selector("#mention-popover", state="detached", timeout=5000)
        draft_val = page.input_value("#msg-input")
        if not draft_val.startswith("hi @") or not draft_val.endswith(" "):
            raise AssertionError(f"Expected @mention keyboard selection to populate composer, got {draft_val!r}")
        page.fill("#msg-input", "")

        # Verify message context menu -> multi-select mode -> Escape exits cleanly
        page.locator(".msg-row[data-ctx-mid]").first.click(button="right")
        page.wait_for_selector("#ctx-multi", timeout=5000)
        page.click("#ctx-multi")
        page.wait_for_selector(".multiselect-bar", timeout=5000)
        page.keyboard.press("Escape")
        page.wait_for_selector(".multiselect-bar", state="detached", timeout=5000)

        # Verify nested drawer -> group members -> transfer owner unified dialog -> layered Escape
        page.click("#btn-header-more")
        page.wait_for_selector("#drawer-all-members", timeout=5000)
        page.click("#drawer-all-members")
        page.wait_for_selector("[data-transfer-owner-uid]", timeout=5000)
        page.click("[data-transfer-owner-uid]")
        page.wait_for_selector("#btn-confirm-transfer-owner", timeout=5000)
        page.keyboard.press("Escape")
        page.wait_for_selector("#btn-confirm-transfer-owner", state="detached", timeout=5000)
        # Drawer underneath must remain open after first Escape (layered dismissal)
        page.wait_for_selector("#chat-drawer", timeout=5000)
        page.keyboard.press("Escape")
        page.wait_for_selector("#chat-drawer", state="detached", timeout=5000)

        # Switch across desktop primary tabs
        for tab in ("contacts", "wallet", "settings", "chats"):
            page.click(f'.rail-btn[data-nav="{tab}"]')
            page.wait_for_timeout(200)
            assert_dom_invariants(page, f"authed-desktop-1440x900-{tab}")
            if tab == "settings" and page.query_selector('[data-stab="security"]'):
                page.click('[data-stab="security"]')
                page.wait_for_timeout(150)
                if page.query_selector("#btn-clear-local-wallet"):
                    page.click("#btn-clear-local-wallet")
                    page.wait_for_selector("#btn-confirm-clear-local-wallet", timeout=5000)
                    page.keyboard.press("Escape")
                    page.wait_for_selector("#btn-confirm-clear-local-wallet", state="detached", timeout=5000)

        # 2. All 7 viewports geometry & DOM invariant check while authenticated
        for width, height in VIEWPORTS:
            page.set_viewport_size({"width": width, "height": height})
            page.wait_for_timeout(250)
            assert_dom_invariants(page, f"authed-{width}x{height}")

        # 3. Mobile chat detail navigation + bottom sheet keyboard nav + logout -> forget-local-key dialog
        page.set_viewport_size({"width": 390, "height": 844})
        page.wait_for_timeout(250)
        first_conv = page.locator("#conv-list-scroll .conv-item").first
        if first_conv.count() > 0:
            first_conv.click()
            page.wait_for_selector("#btn-mobile-chat-back", timeout=5000)
            assert_dom_invariants(page, "authed-mobile-390x844-chat-detail")
            page.click("#btn-mobile-chat-back")
            page.wait_for_selector('.mobile-bottom-tabs [data-nav="settings"]', timeout=5000)
        page.click('.mobile-bottom-tabs [data-nav="settings"]')
        page.wait_for_selector("#m-btn-logout", timeout=5000)
        page.click("#m-btn-logout")
        page.wait_for_selector("#btn-confirm-mob-logout", timeout=5000)

        # Verify ArrowDown navigates inside .m-sheet
        before_focus = page.evaluate("document.activeElement?.id || ''")
        page.keyboard.press("ArrowDown")
        after_focus = page.evaluate("document.activeElement?.id || ''")
        if before_focus == after_focus:
            raise AssertionError(f"Expected ArrowDown to move focus inside .m-sheet (stayed on {before_focus})")

        # Escape closes sheet cleanly
        page.keyboard.press("Escape")
        page.wait_for_selector("#btn-confirm-mob-logout", state="detached", timeout=5000)

        # Re-open and actually sign out to verify unified forget-local-key dialog (no native confirm)
        page.click("#m-btn-logout")
        page.wait_for_selector("#btn-confirm-mob-logout", timeout=5000)
        page.click("#btn-confirm-mob-logout")
        page.wait_for_selector("#btn-forget-local", timeout=10000)
        page.click("#btn-forget-local")
        page.wait_for_selector("#btn-confirm-forget-local", timeout=5000)
        page.keyboard.press("Escape")
        page.wait_for_selector("#btn-confirm-forget-local", state="detached", timeout=5000)

        if dialog_triggered:
            raise AssertionError(f"Unexpected native browser dialog triggered: {dialog_triggered}")
        if page_errors:
            raise AssertionError(f"Uncaught page errors: {page_errors}")

        browser.close()

    print(f"web authed check: PASS ({base}, {len(VIEWPORTS)} viewports)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
