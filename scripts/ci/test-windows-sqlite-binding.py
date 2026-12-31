#!/usr/bin/env python3
"""Regression test for the bundled Windows SQLite dynamic binding."""
from __future__ import annotations

import os
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]
K_BIN = Path(os.environ.get("K_BIN", str(ROOT.parent / "klang" / "build" / "k")))
ENTRY = ROOT / "server_main.k"
EXPECTED = '{ "sqlite3", "./sqlite3.dll", 0, "libsqlite3.so.0" }'


def main() -> int:
    if not K_BIN.is_file():
        raise SystemExit(f"K compiler not found: {K_BIN}")
    with tempfile.TemporaryDirectory(prefix="kchat-windows-sqlite-") as temp:
        output = Path(temp) / "server.c"
        subprocess.run(
            [
                str(K_BIN),
                "--locked",
                "--offline",
                "-o",
                str(output),
                "--standalone",
                "-O0",
                str(ENTRY),
            ],
            cwd=ROOT,
            check=True,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.PIPE,
            text=True,
        )
        generated = output.read_text(encoding="utf-8")
    if EXPECTED not in generated:
        raise SystemExit(
            "generated server C does not bind the bundled Windows SQLite DLL\n"
            f"expected: {EXPECTED}"
        )
    print("PASS bundled Windows SQLite binding")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
