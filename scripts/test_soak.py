"""Run a short sample or an uninterrupted 24-hour two-client soak on private ports."""
import argparse
from contextlib import closing
import os
from pathlib import Path
import re
import sqlite3
import tempfile
import time

from live_fixtures import child, private_gateway, require


CHECKPOINT = re.compile(r"soak delivered=(\d+) slow=(\d+) elapsed_ms=(\d+) reconnects=(\d+) reconnect_ns=(\d+)")
FINAL = re.compile(r"PASS soak mode=(short|24h) delivered=(\d+) slow=(\d+) elapsed_ms=(\d+) "
                   r"reconnects=(\d+) max_reconnect_ns=(\d+)")


def validate(mode, lines, runtime_ms):
    """Cross-check the final report against every completed period and host time."""
    periods, count, interval = {"short": (3, 10, 1000), "24h": (24, 360, 10000)}[mode]
    require(len(lines) == periods + 1, "Missing or unexpected soak report")
    previous_slow = previous_elapsed = longest = 0
    for number, line in enumerate(lines[:-1], 1):
        row = CHECKPOINT.fullmatch(line)
        require(row, f"Invalid soak progress at checkpoint {number}")
        delivered, slow, elapsed, cycles, reconnect = map(int, row.groups())
        require(delivered == number * count and cycles == number, f"Incomplete checkpoint {number}")
        require(0 <= slow - previous_slow <= count, f"Invalid slow ACK count at checkpoint {number}")
        require(elapsed >= delivered * interval and elapsed > previous_elapsed, f"Early checkpoint {number}")
        require(0 < reconnect <= 5_000_000_000, f"Invalid reconnect duration at checkpoint {number}")
        previous_slow, previous_elapsed = slow, elapsed
        longest = max(longest, reconnect)
    final = FINAL.fullmatch(lines[-1])
    require(final and final[1] == mode, "Missing PASS for the requested soak mode")
    delivered, slow, elapsed, cycles, peak = map(int, final.groups()[1:])
    require(delivered == periods * count and cycles == periods and peak == longest, "Inconsistent soak totals")
    require(slow == previous_slow and slow * 20 <= delivered, "Invalid or excessive slow ACK count")
    require(runtime_ms >= delivered * interval and previous_elapsed <= elapsed <= runtime_ms + 1,
            "Soak duration inconsistent with checkpoints or host runtime")
    return delivered


def exercise(folder, mode, probe="build/soak_live"):
    with private_gateway(folder, clients=(probe,)) as env:
        start = time.monotonic()
        timeout = 87000 if mode == "24h" else 120
        with child([folder / probe], folder, "soak", env=dict(env, KCHAT_SOAK_MODE=mode)) as proc:
            log = folder / "soak.log"
            reported = 0
            while True:
                code = proc.poll()
                lines = log.read_text().splitlines()
                # Show progress live but withhold PASS until both checks succeed.
                for line in lines[reported:]:
                    if CHECKPOINT.fullmatch(line):
                        print(line, flush=True)
                        reported += 1
                    else:
                        break
                if code is not None:
                    break
                require(time.monotonic() - start < timeout, "Soak exceeded its deadline")
                time.sleep(1)
            runtime_ms = int((time.monotonic() - start) * 1000)
            require(code == 0, f"Soak exited with status {code}: {lines[-1:]}")
            delivered = validate(mode, lines, runtime_ms)
        with closing(sqlite3.connect(f"file:{folder / 'chat.db'}?mode=ro", uri=True)) as db:
            counts = db.execute("""SELECT count(*), count(DISTINCT client_uid), count(DISTINCT msg_id),
                                 count(DISTINCT msg_seq), count(DISTINCT sender_id), count(DISTINCT target_id)
                                 FROM messages WHERE app_key='kchat' AND client_uid LIKE 'soak-%'""").fetchone()
        require(counts == (delivered,) * 4 + (1, 1), f"Unexpected persisted soak deliveries {counts}")
    print(lines[-1], flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--mode", choices=["short", "24h"], default="short")
    args = parser.parse_args()
    os.umask(0o077)
    with tempfile.TemporaryDirectory(prefix="kchat-soak-") as temp:
        exercise(Path(temp), args.mode)
