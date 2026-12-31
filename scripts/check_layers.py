#!/usr/bin/env python3
"""Enforce KChat DDD layer boundaries (server/ + src/) and KChat brand hygiene."""

import pathlib
import re
import sys

ALLOWED_LAYERS = {
    "domain": set(),
    "infrastructure": {"domain"},
    "application": {"domain", "infrastructure"},
    "interfaces": {"domain", "infrastructure", "application"},
}

DOMAIN_EXTERNAL_ALLOW = {
    "server": {"std", "json", "hex", "base64", "crypto", "jwt", "kboot_ddd", "kboot_realtime", "kense_plugin_protocol", "ktrade_core"},
    "src": {"std", "json", "kense_plugin_protocol", "ktrade_core"},
}

FORBIDDEN_BRAND_PATTERNS = [
    (re.compile(r"\bjuggle(?:im|chat)?\b|jug9le1m", re.I), "third-party Juggle branding"),
    (re.compile(r"\bjim_gateway\b|\bdispatch_jim\b|\bverify_jim_auth\b", re.I), "legacy jim_ identifier"),
    (re.compile(r"/jim/|\"/im\"|\"/imbot\"|/apigateway/|/admingateway/|/navigator/"), "legacy non-kchat route"),
    (re.compile(r"\b(?:connectmanager|apigateway|admingateway)\b"), "legacy non-kchat service name"),
    (re.compile(r"\bjg:(?:text|img|file|recall|recallinfo|stream|online)\b"), "legacy jg:* message type"),
    (re.compile(r"\bim-server\b|\bim_server\b", re.I), "legacy im-server reference"),
    (re.compile(r"telegrambots", re.I), "legacy third-party bot route"),
]


def check_root(root_name: str) -> list[str]:
    errors: list[str] = []
    root = pathlib.Path(root_name)
    if not root.exists():
        return [f"missing DDD root directory: {root_name}/"]

    for path in sorted(root.glob("*.k")):
        errors.append(f"{path}: flat source file outside DDD layers (domain/infrastructure/application/interfaces)")

    for layer, permitted in ALLOWED_LAYERS.items():
        layer_dir = root / layer
        if not layer_dir.exists():
            errors.append(f"missing DDD layer directory: {layer_dir}/")
            continue
        for path in sorted(layer_dir.rglob("*.k")):
            text = path.read_text(encoding="utf-8")
            for module in re.findall(r"^import ([.\w]+);", text, re.M):
                if module.startswith(f"{root_name}."):
                    parts = module.split(".")
                    if len(parts) < 2 or parts[1] not in permitted | {layer}:
                        errors.append(f"{path}: forbidden layer import `{module}` from `{layer}`")
                if layer == "domain":
                    if not module.startswith((f"{root_name}.domain.", ".")) and module not in DOMAIN_EXTERNAL_ALLOW[root_name]:
                        errors.append(f"{path}: domain layer has forbidden external dependency `{module}`")
                if layer in ("application", "infrastructure") and module in ("kboot_http", "kgpui"):
                    errors.append(f"{path}: `{layer}` layer must not depend on interface framework `{module}`")
                if layer == "application" and module in ("net", "net.ws", "http.client"):
                    errors.append(f"{path}: `application` layer must not depend on transport `{module}`")
            if layer == "interfaces" and "kboot_orm::db_prepare" in text:
                errors.append(f"{path}: interface layer must not prepare SQL; persist through a repository")
    return errors


def check_branding() -> list[str]:
    errors: list[str] = []
    scan_paths: list[pathlib.Path] = []
    for base in ("server", "src"):
        p = pathlib.Path(base)
        if p.exists():
            scan_paths.extend(sorted(p.rglob("*.k")))
    for name in ("main.k", "mobile_main.k", "server_main.k", "pb_test.k", "ui_test.k", "mobile_test.k", "e2e_live.k",
                 "k.kcl", "kact.kcl", "Makefile", "README.md", "README.zh-CN.md",
                 "gateway/kchat.acl", "scripts/dev.sh", "docs/tools/architecture.py"):
        p = pathlib.Path(name)
        if p.exists():
            scan_paths.append(p)

    for path in scan_paths:
        for lineno, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
            for rx, desc in FORBIDDEN_BRAND_PATTERNS:
                if rx.search(line):
                    errors.append(f"{path}:{lineno}: {desc}: {line.strip()}")
    return errors


FORBIDDEN_DIALECT_PATTERNS = [
    (re.compile(r"\bdb\.driver\b"), "direct DB driver check outside db_dialect.k"),
    (re.compile(r"postgres(?:ql)?://"), "DB URL scheme check outside db_dialect.k"),
    (re.compile(r"\b(?:BEGIN IMMEDIATE|INSERT OR REPLACE|INSERT OR IGNORE|COLLATE NOCASE)\b"), "SQLite-only SQL syntax outside db_dialect.k"),
    (re.compile(r"\bPRAGMA\s+"), "SQLite PRAGMA outside db_dialect.k"),
    (re.compile(r"\b(?:instr|strpos|json_valid|json_extract|json_group_array|json_agg|pg_input_is_valid)\s*\("), "DB-dialect SQL function outside db_dialect.k"),
]


def check_db_dialect_isolation() -> list[str]:
    errors: list[str] = []
    dialect_file = pathlib.Path("server/infrastructure/db_dialect.k")
    scan_paths = [pathlib.Path("server_main.k")] + sorted(pathlib.Path("server").rglob("*.k"))
    for path in scan_paths:
        if not path.exists() or path == dialect_file:
            continue
        for lineno, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
            stripped = line.lstrip()
            if stripped.startswith("//"):
                continue
            for rx, desc in FORBIDDEN_DIALECT_PATTERNS:
                if rx.search(line):
                    errors.append(f"{path}:{lineno}: {desc}: {line.strip()}")
    return errors


def main() -> int:
    errors = check_root("server") + check_root("src") + check_branding() + check_db_dialect_isolation()
    if errors:
        for e in errors:
            print(f"FAIL {e}", file=sys.stderr)
        return 1
    print("PASS KChat DDD layer boundaries, DB dialect isolation & KChat branding checks")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
