#!/usr/bin/env python3
"""Verify the live KChat Web shell and PWA static asset contract."""

from __future__ import annotations

import json
import re
import sys
from urllib.error import HTTPError, URLError
from urllib.request import Request, urlopen


def fetch(base: str, path: str) -> tuple[int, str, bytes, dict[str, str]]:
    request = Request(base.rstrip("/") + path, headers={"User-Agent": "kchat-web-assets-check/1"})
    try:
        with urlopen(request, timeout=8) as response:
            headers = {key.lower(): value for key, value in response.headers.items()}
            return response.status, headers.get("content-type", ""), response.read(), headers
    except HTTPError as exc:
        return exc.code, exc.headers.get("Content-Type", ""), exc.read(), {
            key.lower(): value for key, value in exc.headers.items()
        }
    except URLError as exc:
        raise SystemExit(f"web asset check: request failed for {path}: {exc}") from exc


def require_ok(base: str, path: str, content_type: str | None = None) -> bytes:
    status, actual_type, body, _ = fetch(base, path)
    if status != 200:
        raise SystemExit(f"web asset check: {path} returned HTTP {status}")
    if content_type and not actual_type.startswith(content_type):
        raise SystemExit(f"web asset check: {path} returned {actual_type}, expected {content_type}")
    return body


def main() -> int:
    base = sys.argv[1] if len(sys.argv) > 1 else "http://127.0.0.1:9000"
    index = require_ok(base, "/", "text/html").decode("utf-8", errors="replace")
    require_ok(base, "/index.html", "text/html")
    if 'name="viewport"' not in index or "interactive-widget=resizes-content" not in index:
        raise SystemExit("web asset check: viewport must declare Android keyboard content resizing")
    manifest_paths = re.findall(r'<link[^>]+rel=["\']manifest["\'][^>]+href=["\']([^"\']+)', index)
    if not manifest_paths:
        raise SystemExit("web asset check: index has no manifest link")
    manifest_path = manifest_paths[0].split("?", 1)[0]
    manifest = json.loads(require_ok(base, manifest_path, "application/manifest+json"))
    if manifest.get("start_url") != "/" or manifest.get("scope") != "/":
        raise SystemExit("web asset check: Manifest must use / start_url and scope")
    if manifest.get("display") != "standalone":
        raise SystemExit("web asset check: Manifest must use standalone display mode")
    manifest_icons = {icon.get("src") for icon in manifest.get("icons", [])}
    if {"/assets/kchat-flat-128.png", "/assets/kchat-flat.png"} - manifest_icons:
        raise SystemExit("web asset check: PWA manifest must use static KChat icons")
    if 'rel="apple-touch-icon" href="/assets/kchat-flat-128.png"' not in index:
        raise SystemExit("web asset check: Apple touch icon must use the static KChat icon")

    sw_body = require_ok(base, "/sw.js", "text/javascript")
    if "CACHE_NAME" not in sw_body.decode("utf-8", errors="replace"):
        raise SystemExit("web asset check: /sw.js does not look like the KChat service worker")
    _, _, _, sw_headers = fetch(base, "/sw.js")
    if sw_headers.get("service-worker-allowed") != "/":
        raise SystemExit("web asset check: /sw.js must allow root scope")
    require_ok(base, "/web/sw.js", "text/javascript")

    for icon in manifest.get("icons", []):
        require_ok(base, icon["src"], "image/png")

    touch_icons = re.findall(r'<link[^>]+rel=["\']apple-touch-icon["\'][^>]+href=["\']([^"\']+)', index)
    for icon in touch_icons:
        require_ok(base, icon.split("?", 1)[0], "image/png")
    favicon_paths = re.findall(r'<link[^>]+rel=["\']icon["\'][^>]+href=["\']([^"\']+)', index)
    for icon in favicon_paths:
        require_ok(base, icon.split("?", 1)[0], "image/png")

    for path in re.findall(r'(?:href|src)=["\'](/web/[^"\']+)', index):
        status, _, _, headers = fetch(base, path)
        if status != 200:
            raise SystemExit(f"web asset check: {path} returned HTTP {status}")
        if "?v=" in path and "immutable" not in headers.get("cache-control", ""):
            raise SystemExit(f"web asset check: versioned asset {path} must serve immutable Cache-Control")
        require_ok(base, path.split("?", 1)[0])

    asset_versions = re.findall(r'(?:href|src)=["\']/web/[^"\']+\?v=([^"\']+)', index)
    if not asset_versions or len(set(asset_versions)) != 1:
        raise SystemExit("web asset check: Web entry assets must share one cache version")
    sw_text = sw_body.decode("utf-8", errors="replace")
    if "startsWith('/admin')" not in sw_text or "startsWith('/ws')" not in sw_text or "isImmutableAsset" not in sw_text:
        raise SystemExit("web asset check: Service worker must bypass /admin and /ws and use cache-first for versioned assets")
    if asset_versions[0] not in sw_text:
        raise SystemExit("web asset check: Service worker cache version must match Web entry")
    static_versions = re.findall(r"/web/[^']+\?v=([^']+)", sw_text)
    if static_versions and any(version != asset_versions[0] for version in static_versions):
        raise SystemExit("web asset check: Service worker pre-cache versions must match Web entry")

    css_body = require_ok(base, "/web/app.css").decode("utf-8", errors="replace")
    for marker in ("@media (max-width: 768px)", "@media (max-width: 1024px) and (max-height: 560px)", "place-items: start center", ".login-shell", ".mobile-bottom-tabs", ".filter-tab.active", ".filter-tab-list", "safe-area-inset-bottom", "--touch-target: 44px", ".qr-scan-modal", ".lightbox-backdrop", ".qr-scan-video", ".mobile-pull-indicator", ".empty-state-actions > .btn", ".filter-fav-btn", ".stage-sub[data-copy-text]", ".wallet-hdr-actions > .btn", ".kui-switch", ".coin-card-top .coin-net-tag", ".m-me-card > .avatar", ".msg-file-card", ".msg-merge-card", ".mention-item.active", ".msg-row.chat-search-active", "text-overflow: ellipsis", "min-height: 44px", "touch-action: pan-y"):
        if marker not in css_body:
            raise SystemExit(f"web asset check: app.css is missing responsive contract marker {marker}")
    js_body = require_ok(base, "/web/app.js").decode("utf-8", errors="replace")
    button_tags = re.findall(r"<button\b(?:(?!>).)*>", js_body, flags=re.DOTALL)
    missing_button_type = [tag for tag in button_tags if not re.search(r"\btype\s*=", tag)]
    if missing_button_type:
        raise SystemExit(f"web asset check: {len(missing_button_type)} button tags lack an explicit type")
    dialog_tags = re.findall(r"<(?:div|section|aside)\b(?:(?!>).)*role=\"dialog\"(?:(?!>).)*>", js_body, flags=re.DOTALL)
    if any("aria-modal=\"true\"" not in tag or "aria-label=" not in tag for tag in dialog_tags):
        raise SystemExit("web asset check: every source dialog must declare aria-modal and aria-label")
    menu_tags = re.findall(r"<(?:div|section|aside)\b(?:(?!>).)*role=\"menu\"(?:(?!>).)*>", js_body, flags=re.DOTALL)
    if any("aria-label=" not in tag for tag in menu_tags):
        raise SystemExit("web asset check: every source menu must declare aria-label")

    interactive_data_markers = (
        "data-lightbox=", "data-open-merge=", "data-claim-rp=", "data-accept-tx=",
        "data-start-chat=", "data-pick-friend=", "data-pick-group=", "data-pick-cg=",
        "data-fwd-to=", "data-pick-invite=", "data-copy-text=", "data-jump-quote=",
        "data-pin-mid=", "data-ctab=",
    )
    interactive_data_tags = re.findall(
        r"<(?:div|span|section|aside)\b(?:(?!>).)*data-[\w-]+=(?:(?!>).)*>",
        js_body,
        flags=re.DOTALL,
    )
    missing_interactive_semantics = [
        tag for tag in interactive_data_tags
        if any(marker in tag for marker in interactive_data_markers)
        and not any(state_marker in tag for state_marker in ("data-loading=", "data-error=", "data-partial-error="))
        and "role=" not in tag
        and "tabindex=" not in tag
    ]
    if missing_interactive_semantics:
        raise SystemExit("web asset check: interactive data elements must declare role or tabindex")

    if "window.confirm(" in js_body or "window.alert(" in js_body or "window.prompt(" in js_body:
        raise SystemExit("web asset check: app.js must not use native browser confirm/alert/prompt dialogs")
    if re.search(r"showToast\('[^']*[\u4e00-\u9fff][^']*'\)", js_body):
        raise SystemExit("web asset check: showToast must use tr(...) instead of hardcoded Chinese strings")

    for marker in ("/kchat/v1/auth/qr-login/scan", "/kchat/v1/auth/qr-login/authorize", "BarcodeDetector", "qr-scan-file", "id=\"btn-qr-scan-file\"", "btn-chat-search-prev", "btn-chat-search-next", "confirm_transfer_owner", "confirm_clear_local_wallet", "confirm_clear_history", "btn-confirm-clear-history", "btn-confirm-forget-local", "groupActionBusy", "payActionBusy", "contactActionBusy", "nickSaving", "GRAPHEME_SEGMENTER", "previewCache", "schedulePersistDrafts", "id=\"btn-confirm-claim-rp\" class=\"rp-open-coin\" aria-label=", "class=\"login-status ${loginStatusOk ? 'ok' : ''}\" role=", "layoutViewportMode", "qrScanRun", "bindMobilePullToRefresh", "networkRecoveryInFlight", "btn-close-chat-search", "mobile-bottom-tabs\" role=\"tablist", "kchat-main-stage", "aria-controls=\"kchat-main-stage\"", "id=\"drawer-toggle-mute\" class=\"kui-switch", "data-insert-emoji=\"${em}\" aria-label=", "id=\"sel-mic-device\" class=\"search-input\" aria-label=", "id=\"login-lang-menu\" class=\"m-sheet dark\" role=\"dialog\"", "会话操作", "消息操作", "autocomplete=\"current-password\"", "aria-controls=\"contacts-list-scroll\" aria-label=\"${contactsTab === 'friends'", "class=\"filter-tab-list\" role=\"tablist\"", "aria-controls=\"conv-list-scroll\" class=\"filter-tab", "id=\"btn-open-favs\" class=\"filter-fav-btn\"", "id=\"btn-jump-pin\" data-pin-mid=\"${esc(pRec.mid || '')}\" role=\"button\" tabindex=\"0\"", "msg-quote-card\" data-jump-quote=\"${esc(qm[2].slice(0, 32))}\" role=\"button\"", "msg-merge-card\" data-open-merge=\"${esc(m.msg_content || '')}\" role=\"button\"", "drawer-view-profile\" role=\"button\" tabindex=\"0\"", "drawer-add-group\" role=\"button\" tabindex=\"0\"", "id=\"kcb-file-display\" class=\"login-file-display", "id=\"btn-copy-my-wallet\" role=\"button\" tabindex=\"0\"", "fileCardOpen", "aria-label=\"${esc(tr('下载文件：', 'Download file: '))}", "pay-card redpacket", "pay-card transfer", "lightbox-backdrop\" id=\"lightbox-bg\" role=\"dialog\"", "role=\"menuitem\" class=\"quick-menu-item\"", "class=\"ctx-menu\" role=\"menu\"", "data-font-scale=\"small\" aria-pressed=", "data-set-lang=\"${o.code}\" aria-pressed=", "class=\"lightbox-img", "data-lightbox=\"${esc(safeUrl)}\" role=\"button\" tabindex=\"0\"", "id=\"chat-search-bar\" class=\"chat-search-bar\" role=\"search\"", "id=\"draft-tr-bar\" class=\"draft-tr-bar\" role=\"region\"", "aria-controls=\"draft-tr-bar\"", "data-dtr-lang=\"en\" aria-pressed=", "aria-pressed=\"${isSelected ? 'true' : 'false'}\"", "id=\"mention-popover\" class=\"mention-popover\" role=\"listbox\"", "data-play-voice=\"${esc(safeUrl)}\" data-voice-id=\"${esc(m.msg_id || safeUrl)}\" aria-pressed=", "id=\"pay-over-warn\" class=\"pay-over-warn\" role=\"alert\" aria-live=\"polite\""):
        if marker not in js_body:
            raise SystemExit(f"web asset check: app.js is missing QR scan contract marker {marker}")
    for marker in ("data-copy-text=\"${esc(wAddr || session.userId)}\" role=\"button\" tabindex=\"0\"", "dir-new-friends ${contactsTab === 'requests' ? 'active' : ''}\" data-ctab=\"requests\" role=\"button\" tabindex=\"0\""):
        if marker not in js_body:
            raise SystemExit(f"web asset check: app.js is missing source keyboard contract marker {marker}")
    for marker in ("data-pick-cg=\"${esc(f.user_id)}\" role=\"button\" tabindex=\"0\"", "data-fwd-to=\"${esc(c.target_id)}\" data-fwd-ch=\"${c.channel_type}\"", "data-pick-invite=\"${esc(f.user_id)}\" role=\"button\" tabindex=\"0\""):
        if marker not in js_body:
            raise SystemExit(f"web asset check: app.js is missing picker keyboard contract marker {marker}")
    for marker in ("data-start-chat=\"${esc(f.user_id)}\" data-chat-type=\"1\" data-chat-name=\"${esc(fn)}\" role=\"button\" tabindex=\"0\"", "data-start-chat=\"${esc(g.group_id)}\" data-chat-type=\"2\" data-chat-name=\"${esc(gn)}\" role=\"button\" tabindex=\"0\""):
        if marker not in js_body:
            raise SystemExit(f"web asset check: app.js is missing search-result keyboard contract marker {marker}")

    print(f"web asset check: PASS ({base})")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
