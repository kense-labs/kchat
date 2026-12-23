#!/usr/bin/env python3
"""Generate KChat architecture SVG diagrams following Kense OS diagram-style tokens.

Palette (Kense OS BRAND / diagram-style.md):
  Paper: #F8F6F0  Ink: #141413  Blue: #4E60FF  Card: #FDFCF9  Muted: #7A756C
Typography: Menlo monospace; sizes 10.5 / 11 / 12.5 / 16; strokes 0.9 / 1.2 (arrow 1.5); rx 6 / 8 / 14.
"""

from __future__ import annotations

from html import escape
from pathlib import Path

DOCS = Path(__file__).resolve().parents[1]

PAPER = "#F8F6F0"
INK = "#141413"
BLUE = "#4E60FF"
CARD = "#FDFCF9"
MUTED = "#7A756C"


def build_technical_overview() -> str:
    """680x470 technical architecture overview (same geometry & visual tokens as kense-os-technical.svg)."""
    mid = "kchat-architecture-osA"
    lines = [
        '<?xml version="1.0" encoding="UTF-8"?>',
        '<svg viewBox="0 0 680 470" width="680" height="470" role="img" xmlns="http://www.w3.org/2000/svg">',
        "<title>KChat · Technical Architecture</title>",
        "<desc>Self-contained Pure-K IM platform. KChat Desktop (kgpui) connects through kfik unified gateway (:9000) to KBoot DDD services (connect, api, nav, admin) backed by SQLite3 WAL and local file storage, orchestrated by KAct.</desc>",
        "<defs>",
        f'  <marker id="{mid}" viewBox="0 0 10 10" refX="8" refY="5" markerWidth="7" markerHeight="7" orient="auto-start-reverse">',
        f'    <path d="M2 1L8 5L2 9" fill="none" stroke="{INK}" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"/>',
        "  </marker>",
        "</defs>",
        f'<rect x="0" y="0" width="680" height="470" rx="14" fill="{PAPER}"/>',
        '<g font-family="Fira Code, Menlo, SFMono-Regular, Consolas, monospace">',
        # Top row: Desktop client (skeleton) <-> CLI/E2E
        f'<rect x="230" y="20" width="220" height="46" rx="8" fill="{INK}"/>',
        f'<text x="340" y="39" font-size="12.5" fill="{CARD}" text-anchor="middle">KChat Desktop · kgpui</text>',
        f'<text x="340" y="55" font-size="11" fill="{CARD}" text-anchor="middle">Metal GPU · Pure-K Client</text>',
        f'<path d="M454 43H482" fill="none" stroke="{INK}" stroke-width="1.2" marker-start="url(#{mid})" marker-end="url(#{mid})"/>',
        f'<text x="468" y="34" font-size="10.5" fill="{MUTED}" text-anchor="middle">E2E</text>',
        f'<rect x="486" y="20" width="164" height="46" rx="6" fill="{CARD}" stroke="{INK}" stroke-width="0.9"/>',
        f'<text x="568" y="39" font-size="12.5" fill="{INK}" text-anchor="middle">KChat CLI</text>',
        f'<text x="568" y="55" font-size="11" fill="{MUTED}" text-anchor="middle">k task dev · e2e</text>',
        # Arrow down to kfik unified gateway
        f'<path d="M340 66 L340 90" fill="none" stroke="{INK}" stroke-width="1.2" marker-end="url(#{mid})"/>',
        f'<rect x="110" y="92" width="460" height="48" rx="8" fill="{INK}"/>',
        f'<text x="340" y="112" font-size="12.5" fill="{CARD}" text-anchor="middle">kfik · Unified Edge Gateway (:9000)</text>',
        f'<text x="340" y="130" font-size="11" fill="{CARD}" text-anchor="middle">/kchat/ws · /v1/* · /nav/* · /api/* · /admin/* · /files/*</text>',
        f'<path d="M340 140 L340 162" fill="none" stroke="{INK}" stroke-width="1.2" marker-end="url(#{mid})"/>',
        # Dashed group container for KBoot DDD Services
        f'<rect x="24" y="164" width="452" height="204" rx="8" fill="none" stroke="{INK}" stroke-width="0.9" stroke-dasharray="3 5" opacity="0.45"/>',
        # Row 1: Concrete HTTP/WS services (regular white blocks)
        f'<rect x="30" y="176" width="136" height="52" rx="6" fill="{CARD}" stroke="{INK}" stroke-width="0.9"/>',
        f'<text x="98" y="197" font-size="12.5" fill="{INK}" text-anchor="middle">kchat-connect</text>',
        f'<text x="98" y="215" font-size="11" fill="{MUTED}" text-anchor="middle">:9003 · WS · /v1</text>',
        f'<rect x="182" y="176" width="136" height="52" rx="6" fill="{CARD}" stroke="{INK}" stroke-width="0.9"/>',
        f'<text x="250" y="197" font-size="12.5" fill="{INK}" text-anchor="middle">kchat-api</text>',
        f'<text x="250" y="215" font-size="11" fill="{MUTED}" text-anchor="middle">:9001 · S2S API</text>',
        f'<rect x="334" y="176" width="136" height="52" rx="6" fill="{CARD}" stroke="{INK}" stroke-width="0.9"/>',
        f'<text x="402" y="197" font-size="12.5" fill="{INK}" text-anchor="middle">kchat-nav</text>',
        f'<text x="402" y="215" font-size="11" fill="{MUTED}" text-anchor="middle">:9002 · Discovery</text>',
        # Row 2: Admin + Core Real-time & Application plane (skeleton core hubs)
        f'<rect x="30" y="240" width="136" height="52" rx="6" fill="{CARD}" stroke="{INK}" stroke-width="0.9"/>',
        f'<text x="98" y="261" font-size="12.5" fill="{INK}" text-anchor="middle">kchat-admin</text>',
        f'<text x="98" y="279" font-size="11" fill="{MUTED}" text-anchor="middle">:9004 · Console</text>',
        f'<rect x="182" y="240" width="136" height="52" rx="6" fill="{INK}"/>',
        f'<text x="250" y="261" font-size="12.5" fill="{CARD}" text-anchor="middle">KChatWsHub</text>',
        f'<text x="250" y="279" font-size="11" fill="{CARD}" text-anchor="middle">Protobuf3 · XOR</text>',
        f'<rect x="334" y="240" width="136" height="52" rx="6" fill="{INK}"/>',
        f'<text x="402" y="261" font-size="12.5" fill="{CARD}" text-anchor="middle">Application</text>',
        f'<text x="402" y="279" font-size="11" fill="{CARD}" text-anchor="middle">Auth · Messaging</text>',
        # Row 3: Change / Orchestration / Protocol plane (blue solid outline)
        f'<rect x="30" y="304" width="136" height="52" rx="6" fill="{CARD}" stroke="{BLUE}" stroke-width="1.2"/>',
        f'<text x="98" y="325" font-size="12.5" fill="{INK}" text-anchor="middle">KAct</text>',
        f'<text x="98" y="343" font-size="11" fill="{BLUE}" text-anchor="middle">kact.kcl · Dev/CI</text>',
        f'<rect x="182" y="304" width="136" height="52" rx="6" fill="{CARD}" stroke="{BLUE}" stroke-width="1.2"/>',
        f'<text x="250" y="325" font-size="12.5" fill="{INK}" text-anchor="middle">kfik ACL</text>',
        f'<text x="250" y="343" font-size="11" fill="{BLUE}" text-anchor="middle">gateway/kchat.acl</text>',
        f'<rect x="334" y="304" width="136" height="52" rx="6" fill="{CARD}" stroke="{BLUE}" stroke-width="1.2"/>',
        f'<text x="402" y="325" font-size="12.5" fill="{INK}" text-anchor="middle">Wire Protocol</text>',
        f'<text x="402" y="343" font-size="11" fill="{BLUE}" text-anchor="middle">kchat1v1 · kchat:*</text>',
        # Dotted connectors to right cross-cutting / governance stack
        f'<path d="M476 200 L486 200 M476 264 L486 264 M476 328 L486 328" fill="none" stroke="{INK}" stroke-width="0.9" stroke-dasharray="3 4" opacity="0.5"/>',
        # Right stack: KBoot foundations, sole sensitive blue accent (Token Crypto), ink-dashed governance gates
        f'<rect x="486" y="176" width="164" height="34" rx="6" fill="{CARD}" stroke="{INK}" stroke-width="0.9"/>',
        f'<text x="568" y="197" font-size="11" fill="{INK}" text-anchor="middle">KBoot DDD · ORM</text>',
        f'<rect x="486" y="216" width="164" height="34" rx="6" fill="{CARD}" stroke="{INK}" stroke-width="0.9"/>',
        f'<text x="568" y="237" font-size="11" fill="{INK}" text-anchor="middle">KBoot HTTP · WS</text>',
        f'<rect x="486" y="256" width="164" height="34" rx="6" fill="{CARD}" stroke="{INK}" stroke-width="0.9" stroke-dasharray="4 4"/>',
        f'<text x="568" y="277" font-size="11" fill="{INK}" text-anchor="middle">Domain · Zero I/O</text>',
        f'<rect x="486" y="296" width="164" height="34" rx="6" fill="{BLUE}"/>',
        f'<text x="568" y="317" font-size="11" fill="{CARD}" text-anchor="middle">Token Crypto · JWT</text>',
        f'<rect x="486" y="336" width="164" height="34" rx="6" fill="{CARD}" stroke="{INK}" stroke-width="0.9" stroke-dasharray="4 4"/>',
        f'<text x="568" y="357" font-size="11" fill="{INK}" text-anchor="middle">DDD · Brand Gate</text>',
        # Arrow down to persistence / runtime foundation
        f'<path d="M250 368 L250 394" fill="none" stroke="{INK}" stroke-width="1.2" marker-end="url(#{mid})"/>',
        f'<rect x="110" y="396" width="460" height="54" rx="8" fill="{INK}"/>',
        f'<text x="340" y="417" font-size="12.5" fill="{CARD}" text-anchor="middle">Pure K (klang &gt;= 0.8.3) · GitHub k.kcl / k.lock</text>',
        f'<text x="340" y="436" font-size="11" fill="{CARD}" text-anchor="middle">SQLite3 WAL (./data/kchat.db)  /  Files (./data/files)</text>',
        "</g>",
        "</svg>",
    ]
    return "\n".join(lines) + "\n"


def build_ddd_layers() -> str:
    """680x386 DDD layer & dependency boundary diagram (Kense OS module diagram viewBox)."""
    mid = "kchat-ddd-layers-osA"
    lines = [
        '<?xml version="1.0" encoding="UTF-8"?>',
        '<svg viewBox="0 0 680 386" width="680" height="386" role="img" xmlns="http://www.w3.org/2000/svg">',
        "<title>KChat · KBoot DDD Layer Boundaries</title>",
        "<desc>Strict inward DDD dependencies across both server/ and src/ verified by scripts/check_layers.py. Domain stays zero I/O; infrastructure and application remain free of kboot_http and kgpui.</desc>",
        "<defs>",
        f'  <marker id="{mid}" viewBox="0 0 10 10" refX="8" refY="5" markerWidth="7" markerHeight="7" orient="auto">',
        f'    <path d="M2 1L8 5L2 9" fill="none" stroke="{INK}" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"/>',
        "  </marker>",
        "</defs>",
        f'<rect x="0" y="0" width="680" height="386" rx="14" fill="{PAPER}"/>',
        '<g font-family="Fira Code, Menlo, SFMono-Regular, Consolas, monospace">',
        # Header title block (skeleton)
        f'<rect x="24" y="18" width="632" height="36" rx="8" fill="{INK}"/>',
        f'<text x="340" y="41" font-size="12.5" fill="{CARD}" text-anchor="middle">KChat · Strict Inward DDD Layers (Server + Desktop Client)</text>',
        # Column containers (grouping dash 3 5, opacity 0.4)
        f'<rect x="24" y="66" width="306" height="254" rx="8" fill="none" stroke="{INK}" stroke-width="0.9" stroke-dasharray="3 5" opacity="0.45"/>',
        f'<text x="177" y="84" font-size="11" fill="{MUTED}" text-anchor="middle">Backend · server/ (KBoot)</text>',
        f'<rect x="350" y="66" width="306" height="254" rx="8" fill="none" stroke="{INK}" stroke-width="0.9" stroke-dasharray="3 5" opacity="0.45"/>',
        f'<text x="503" y="84" font-size="11" fill="{MUTED}" text-anchor="middle">Desktop · src/ (kgpui)</text>',
    ]

    server_layers = [
        ("interfaces/", "reactor · connect · api · nav · admin", "plain"),
        ("application/", "auth_service · messaging_service", "change"),
        ("infrastructure/", "schema · chat_repo · ext_repo · ws_hub", "plain"),
        ("domain/", "types · protocol · json_codec · token", "rule"),
    ]
    client_layers = [
        ("interfaces/", "theme · ui (kgpui Metal desktop)", "plain"),
        ("application/", "chat_state (KChatState workflows)", "change"),
        ("infrastructure/", "api_client (/kchat/*) · ws_client", "plain"),
        ("domain/", "protocol · json_codec · message", "rule"),
    ]

    def draw_col(x0: int, items: list[tuple[str, str, str]]) -> None:
        cx = x0 + 139
        for idx, (title, sub, kind) in enumerate(items):
            y = 94 + idx * 56
            if kind == "change":
                stroke, sw, dash, sub_fill = BLUE, "1.2", "", BLUE
            elif kind == "rule":
                stroke, sw, dash, sub_fill = INK, "1.2", ' stroke-dasharray="4 4"', MUTED
            else:
                stroke, sw, dash, sub_fill = INK, "0.9", "", MUTED
            lines.append(f'<rect x="{x0}" y="{y}" width="278" height="42" rx="6" fill="{CARD}" stroke="{stroke}" stroke-width="{sw}"{dash}/>')
            lines.append(f'<text x="{cx}" y="{y + 17}" font-size="12.5" fill="{INK}" text-anchor="middle">{escape(title)}</text>')
            lines.append(f'<text x="{cx}" y="{y + 33}" font-size="10.5" fill="{sub_fill}" text-anchor="middle">{escape(sub)}</text>')
            if idx < len(items) - 1:
                lines.append(f'<path d="M{cx} {y + 42} L{cx} {y + 54}" fill="none" stroke="{INK}" stroke-width="1.2" marker-end="url(#{mid})"/>')

    draw_col(38, server_layers)
    draw_col(364, client_layers)

    # Bottom non-negotiable invariant bar (accent blue fill, white text)
    constraint = "Zero vendor/ · Pure K >= 0.8.3 · domain/ zero I/O · /kchat/internal/* loopback-only"
    assert len(constraint) <= 88
    lines.extend([
        f'<rect x="24" y="334" width="632" height="34" rx="8" fill="{BLUE}"/>',
        f'<text x="340" y="355" font-size="11" fill="{CARD}" text-anchor="middle">{escape(constraint)}</text>',
        "</g>",
        "</svg>",
    ])
    return "\n".join(lines) + "\n"


def main() -> None:
    DOCS.mkdir(parents=True, exist_ok=True)
    (DOCS / "kchat-architecture.svg").write_text(build_technical_overview(), encoding="utf-8")
    (DOCS / "kchat-ddd-layers.svg").write_text(build_ddd_layers(), encoding="utf-8")
    print("Generated docs/kchat-architecture.svg and docs/kchat-ddd-layers.svg")


if __name__ == "__main__":
    main()
