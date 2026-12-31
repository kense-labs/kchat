"""Paired KChat clients with an isolated kact + kfik gateway.

From the KChat root build the probe on each device:
    k build --locked --offline -O0 lan_live.k -o build/lan_live
On the receiving host also run `make build-server`. Default local regression:
    python3 -B -u scripts/test_lan.py

For two physical devices run `python3 -B -u scripts/test_lan.py --host` on the
receiving device. Use an authorized private forward from the sender's loopback
port to the printed test gateway loopback port, then run the printed --send
command on the sender (adjust --port to the local forwarded port if needed).
This script never exposes a listener to the LAN. Record the two devices and
transport separately. Forwarded measurements include the forwarding overhead.
Require PASS on BOTH devices. No shared filesystem, clock or key is needed.
"""
import argparse
import os
from pathlib import Path
import re
import secrets
import sqlite3
import subprocess
import tempfile
import time

from live_fixtures import base, child, private_gateway, require, root, run


PROBE = root / "build/lan_live"


def transcript(lines, sender):
    """Independently check every row before trusting a process's PASS line."""
    lines = iter(lines)
    rows, times, reconnects = [], [], []
    kind = "ack" if sender else "received"
    for index in range(51):
        if sender and index in (12, 25, 38):
            cycle = len(reconnects) + 1
            match = re.fullmatch(rf"reconnect cycle={cycle} elapsed_ns=(\d+)", next(lines, ""))
            require(match and 0 < int(match[1]) <= 5_000_000_000, f"Missing or slow reconnect {cycle}")
            reconnects.append(int(match[1]))
        pattern = rf"{kind} index={index} seq={index + 1} id=(\S+)"
        if sender:
            pattern += r" elapsed_ns=(\d+)"
        match = re.fullmatch(pattern, next(lines, ""))
        require(match, f"Missing or out-of-order {kind} sample {index}")
        rows.append((f"sample-{index}", index + 1, match[1]))
        if sender:
            require(int(match[2]) > 0, f"Invalid ACK time at sample {index}")
            times.append(int(match[2]))
    require(len({row[2] for row in rows}) == 51, f"Repeated {kind} message ID")
    if sender:
        times.sort()
        p95 = times[48]  # nearest rank ceil(51 * 0.95)
        slow = sum(value > 100_000_000 for value in times)
        require(p95 <= 100_000_000, f"ACK P95 exceeded 100 ms ({p95} ns)")
        summary = (f"samples=51 slow={slow} p95_ns={p95} max_ns={times[-1]} "
                   f"reconnects=3 max_reconnect_ns={max(reconnects)}")
        require(next(lines, "") == summary, "ACK or reconnect summary disagrees with samples")
        marker = "PASS sender matched=51 receipt_verified=1"
    else:
        marker = "PASS receiver matched=51 duplicates=0 sender_confirmed=1"
    require(list(lines) == [marker], f"Missing terminal {marker} or unexpected extra events")
    return rows


def send(binary, port, ticket):
    parts = re.fullmatch(r"([a-f0-9]{32}):([A-Za-z0-9]{11})", ticket)
    require(parts and 49152 <= port <= 65535, "Expected the disposable ticket and a high loopback port")
    tag, peer = parts.groups()
    env = dict(base, KCHAT_LAN_ROLE="send", KCHAT_LAN_PORT=str(port), KCHAT_LAN_TAG=tag, KCHAT_LAN_PEER=peer)
    try:
        output = run([binary], timeout=125, env=env, stdout=subprocess.PIPE, text=True).stdout
    except subprocess.CalledProcessError as error:
        print(error.stdout, end="", flush=True)
        raise
    rows = transcript(output.splitlines(), sender=True)
    print(output, end="", flush=True)
    return rows


def check_persistence(records, received, reader_id):
    require([row[:3] for row in records] == received,
            "Persisted client IDs, sequences or message IDs disagree with receiver")
    require(len({row[3] for row in records}) == 1 and records[0][3] != reader_id
            and all(row[4] == reader_id for row in records), "Unexpected persisted sender or receiver")


def host(folder, external):
    with private_gateway(folder, clients=("build/lan_live",)) as env:
        # Both clients must resolve this fresh workspace key via serverinfos
        # before they attempt a wallet challenge or any mutation.
        tag = secrets.token_hex(16)
        gateway = env["KCHAT_PUBLIC_HOST"]
        port = int(gateway.split(":")[1])
        database = folder / "chat.db"
        with sqlite3.connect(f"file:{database}?mode=rw", uri=True) as db:
            db.execute("""INSERT INTO apps (app_key,app_name,app_secret,app_secure_key,alias,
                         ws_url,api_url,app_url,created_time,updated_time)
                         VALUES(?, 'LAN test', ?, ?, 'kchat_disposable_lan', ?, ?, ?, 1, 1)""",
                       (tag, secrets.token_hex(8), secrets.token_hex(8), gateway, "http://" + gateway,
                        "http://" + gateway))
        db.close()
        binary = folder / "build/lan_live"
        reader_env = dict(base, KCHAT_LAN_ROLE="receive", KCHAT_LAN_TAG=tag, KCHAT_LAN_PORT=str(port))
        log = folder / "reader.log"
        with child([binary], folder, "reader", env=reader_env) as reader:
            try:
                deadline = time.monotonic() + 30
                while time.monotonic() < deadline and reader.poll() is None:
                    identity = re.search(r"^reader=([A-Za-z0-9]{11})$", log.read_text(), re.MULTILINE)
                    if identity:
                        break
                    time.sleep(0.05)
                else:
                    raise SystemExit("Receiver did not log in")
                ticket = tag + ":" + identity[1]
                sent = None
                if external:
                    print(f"Forward only to disposable gateway {gateway}. Start the sender within 180 seconds.")
                    print(f"python3 -B -u scripts/test_lan.py --send {ticket} --port {port}", flush=True)
                else:
                    sent = send(binary, port, ticket)
                code = reader.wait(timeout=300 if external else 25)
                require(code == 0, f"Receiver exited with status {code}")
                output = log.read_text()
                lines = output.splitlines()
                require(lines and lines[0] == f"reader={identity[1]}", "Missing receiver identity")
                received = transcript(lines[1:], sender=False)
                require(external or sent == received, "Sender ACKs disagree with receiver")
            except (Exception, SystemExit):
                print(log.read_text(), end="")
                raise
        # Independent persistence check in this run's SQLite database only.
        with sqlite3.connect(f"file:{database}?mode=ro", uri=True) as db:
            records = db.execute("""SELECT client_uid, msg_seq, msg_id, sender_id, target_id
                                  FROM messages WHERE app_key=? AND client_uid LIKE 'sample-%'
                                  ORDER BY msg_seq""", (tag,)).fetchall()
            controls = db.execute("""SELECT client_uid FROM messages WHERE app_key=?
                                   AND client_uid IN ('receipt','complete','complete_ack','verified')
                                   ORDER BY id""", (tag,)).fetchall()
        db.close()
        check_persistence(records, received, identity[1])
        require(controls == [("receipt",), ("complete",), ("complete_ack",), ("verified",)],
                "Missing or duplicated terminal handshake")
    print(output, end="")
    print("PASS", "separate sender (transport unverified)" if external else "two processes on local loopback",
          "persisted=51 distinct=51")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--host", action="store_true", help="wait for a separately launched sender")
    mode.add_argument("--send", metavar="TICKET", help="use the printed ticket from the receiving host")
    parser.add_argument("--port", type=int, help="local forwarded test port, 49152 to 65535")
    args = parser.parse_args()
    os.umask(0o077)
    require(PROBE.is_file(), "Build build/lan_live first; see --help")
    if args.send is not None:
        require(args.port is not None, "--send requires --port")
        send(PROBE, args.port, args.send)
    else:
        require(args.port is None, "Only --send accepts --port")
        with tempfile.TemporaryDirectory(prefix="kchat-pair-", dir="/tmp") as tmp:
            host(Path(tmp), args.host)
