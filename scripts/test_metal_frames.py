"""Measure visible KChat Metal frames or review one saved HUD capture offline."""
import argparse
import csv
from datetime import datetime, timezone
import hashlib
import math
import os
from pathlib import Path
import re
import signal
from statistics import median
import subprocess as sp
import sys
import tempfile
import time


# Compile before launching the benchmark so Swift compilation cannot skew the run.
# Use the largest intersection of this PID's window with an actual display,
# not the focused screen of a shell or the refresh rate of an unrelated panel.
DISPLAY_PROBE = r"""
import AppKit
import CoreGraphics

guard let pid = Int(CommandLine.arguments[1]) else { exit(1) }
for _ in 0..<25 {
    Thread.sleep(forTimeInterval: 0.08)
    guard let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
        kCGNullWindowID) as? [[String: Any]] else { continue }
    var area: CGFloat = 0
    var selected: NSScreen?
    var display: CGDirectDisplayID = 0
    for window in windows {
        guard window[kCGWindowOwnerPID as String] as? Int == pid,
              window[kCGWindowLayer as String] as? Int == 0,
              let raw = window[kCGWindowBounds as String] as? NSDictionary,
              let bounds = CGRect(dictionaryRepresentation: raw) else { continue }
        for screen in NSScreen.screens {
            guard let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
                else { continue }
            let overlap = bounds.intersection(CGDisplayBounds(id.uint32Value))
            if !overlap.isEmpty && overlap.width * overlap.height > area {
                selected = screen
                display = id.uint32Value
                area = overlap.width * overlap.height
            }
        }
    }
    guard let screen = selected, let mode = CGDisplayCopyDisplayMode(display) else { continue }
    let hz = mode.refreshRate.isFinite && mode.refreshRate > 0 ? String(mode.refreshRate) : "unknown"
    var maximum = "unknown"
    if #available(macOS 12.0, *), screen.maximumFramesPerSecond > 0 {
        maximum = String(screen.maximumFramesPerSecond)
    }
    print("display_id=\(display) mode_hz=\(hz) maximum_fps=\(maximum) backing_scale=\(screen.backingScaleFactor)"
          + " mode_points=\(mode.width)x\(mode.height) mode_pixels=\(mode.pixelWidth)x\(mode.pixelHeight)")
    exit(0)
}
exit(1)
"""


def require(ok, detail):
    if not ok:
        raise SystemExit(detail)


def compile_probe(folder):
    probe = Path(folder) / "kchat-display"
    try:
        sp.run(["/usr/bin/xcrun", "swiftc", "-o", str(probe), "-"], input=DISPLAY_PROBE,
               text=True, capture_output=True, check=True, timeout=45)
    except (OSError, sp.SubprocessError):
        return None
    return probe


def display_snapshot(probe, pid):
    if probe is None:
        return "KChat display status=unavailable reason=probe-build"
    try:
        proc = sp.run([str(probe), str(pid)], text=True, capture_output=True, timeout=4, check=True)
    except (OSError, sp.SubprocessError):
        return "KChat display status=unavailable reason=window-or-mode"
    now = datetime.now(timezone.utc).isoformat(timespec="milliseconds")
    return f"KChat display timestamp={now} {proc.stdout.strip()}"


def hud_rows(output, pid=None):
    rows = []
    for line in output.splitlines():
        # macOS log stream echoes the filter (including "metal-HUD: ") before the first event.
        if line.startswith("Filtering the log data using ") or "metal-HUD:" not in line:
            continue
        prefix, payload = line.split("metal-HUD:", 1)
        owner = re.search(r"\[(\d+):", prefix)
        require(owner and int(owner[1]) > 0, "Missing Metal HUD process ID")
        if pid is None or int(owner[1]) == pid:
            rows.append((int(owner[1]), line, payload.strip()))
    require(len({owner for owner, _, _ in rows}) == 1, "Expected one Metal HUD process")
    return rows


def parse_batches(rows):
    # The library and logging subsystem may print the same block twice.
    # A batch ID identifies a block, not an application visit or frame index.
    batches = {}
    for _, _, payload in rows:
        row = payload.split(",")
        require(len(row) >= 5 and len(row) % 2 == 1, "Incomplete Metal HUD batch")
        require(re.fullmatch(r"[0-9]{1,20}", row[0]), "Invalid Metal HUD batch number")
        number = int(row[0])
        require(all(re.fullmatch(r"[0-9]+(?:\.[0-9]+)?", x) for x in row[1:]), "Invalid Metal HUD value")
        data = [float(x) for x in row[1:]]
        require(all(math.isfinite(x) for x in data), "Non-finite Metal HUD value")
        require(number not in batches or batches[number] == data, "Inconsistent HUD logs")
        batches[number] = data
    # Retain each supplied pair, including startup and zero-duration GPU samples.
    samples = [(batch, index, present, gpu)
               for batch, values in batches.items()
               for index, (present, gpu) in enumerate(zip(values[2::2], values[3::2]), 1)]
    require(len(samples) >= 120 and len(batches) >= 2, "Not enough Metal HUD data")
    require(all(pair[2] > 0 for pair in samples) and any(pair[3] > 0 for pair in samples),
            "Missing presentation or GPU timings")
    return samples


def hud_samples(output, pid):
    samples = parse_batches(hud_rows(output, pid))
    return [s[2] for s in samples], [s[3] for s in samples]


def p95(values):
    return sorted(values)[len(values) - 1 - len(values) // 20]


def check_workload(lines):
    require(len(lines) == 3, "Missing KChat frame workload")
    for visit, line in enumerate(lines[:2], 1):
        match = re.fullmatch(rf"KChat frame visit={visit} samples=240 scrolls=(\d+) "
                             r"first_us=(\d+) loop_p95_us=(\d+) work_p95_us=(\d+)", line)
        require(match and 236 <= int(match[1]) <= 240 and all(int(n) > 0 for n in match.groups()[1:]),
                "Missing scroll or typing samples")
    complete = re.fullmatch(r"KChat frame run complete driver=metal pixels=([0-9.]+)x([0-9.]+) "
                            r"scale=([0-9.]+) system_cjk=true", lines[2])
    require(complete and all(re.fullmatch(r"[0-9]+(?:\.[0-9]+)?", n)
                             and math.isfinite(float(n)) and float(n) > 0 for n in complete.groups()),
            "Missing Metal, viewport, scale or system CJK coverage")


def save_capture(path, rows, info, visits):
    # Preserve both logging sources. A digest detects a truncated capture even
    # if it stops cleanly between two blocks and still has 120 valid samples.
    payload = "".join(f"# {line}\n" for line in info + visits)
    payload += "".join(f"{line}\n" for _, line, _ in rows)
    with path.open("x", encoding="utf-8") as dest:
        print("# KChat capture_sha256=" + hashlib.sha256(payload.encode()).hexdigest(), file=dest)
        dest.write(payload)


def measure(binary, raw=None):
    require(sys.platform == "darwin" and binary.is_file(), "Requires a macOS KChat binary")
    predicate = (f'processImagePath == "{binary}" AND '
                 'senderImagePath CONTAINS[c] "libMTLHud" AND eventMessage BEGINSWITH "metal-HUD: "')
    with tempfile.TemporaryDirectory(prefix="kchat-metal-") as home, tempfile.TemporaryFile() as logs:
        env = dict(os.environ, HOME=home, XDG_CONFIG_HOME=home, MTL_HUD_ENABLED="1",
                   MTL_HUD_LOG_ENABLED="1", OS_ACTIVITY_DT_MODE="1")
        probe = compile_probe(home)
        digest = hashlib.sha256(binary.read_bytes()).hexdigest()
        with sp.Popen(["/usr/bin/log", "stream", "--style", "compact", "--level", "debug",
                       "--predicate", predicate], stdout=logs) as stream:
            try:
                time.sleep(1)
                require(stream.poll() is None, "Cannot read the Metal HUD log")
                with sp.Popen([str(binary), "--demo", "--frame-benchmark"], env=env,
                              stdout=sp.PIPE, stderr=sp.STDOUT, text=True) as app:
                    display = display_snapshot(probe, app.pid)
                    try:
                        output, _ = app.communicate(timeout=90)
                    except sp.TimeoutExpired:
                        app.kill()
                        app.communicate()
                        raise SystemExit("KChat frame benchmark timed out")
                require(app.returncode == 0, output[-1600:])
                time.sleep(1)
                require(stream.poll() is None, "Metal HUD log stream ended early")
            finally:
                stream.send_signal(signal.SIGINT)
                try:
                    stream.wait(timeout=5)
                except sp.TimeoutExpired:
                    stream.kill()
        logs.seek(0)
        rows = hud_rows(logs.read().decode(), app.pid)
        info = [f"KChat capture pid={app.pid} binary_sha256={digest}", display]
        visits = [line for line in output.splitlines() if line.startswith("KChat frame")]
        if raw:
            save_capture(raw, rows, info, visits)
        require(visits, "Missing KChat frame workload")
        return rows, info, visits


def replay(path, run_log=None):
    text = path.read_text(encoding="utf-8")
    if "# KChat" in text:
        header, _, text = text.partition("\n")
        require(header == "# KChat capture_sha256=" + hashlib.sha256(text.encode()).hexdigest(),
                "Incomplete or modified KChat capture")
    rows = hud_rows(text)
    info = [line[2:] for line in text.splitlines() if line.startswith(("# KChat capture ", "# KChat display "))]
    visits = [line[2:] for line in text.splitlines() if line.startswith("# KChat frame")]
    if info or visits:
        require(len(info) == 2 and re.fullmatch(rf"KChat capture pid={rows[0][0]} binary_sha256=[a-f0-9]{{64}}", info[0])
                and info[1].startswith("KChat display ") and visits, "Incomplete or mismatched capture metadata")
    else:
        info = ["KChat display status=unknown reason=legacy-recording"]
    if run_log:
        other = [line for line in run_log.read_text().splitlines() if line.startswith("KChat frame")]
        require(other and (not visits or visits == other), "Missing or conflicting application log")
        visits = other
    return rows, info, visits


def report(rows, info, visits, export=None):
    for line in info + visits:
        print(line)
    if visits:
        check_workload(visits)
    else:
        print("HUD-only replay, application workload unverified")
    samples = parse_batches(rows)
    if export:
        with export.open("x", newline="") as dest:
            writer = csv.writer(dest)
            writer.writerow(("hud_batch", "pair_in_batch", "present_ms", "gpu_ms"))
            writer.writerows(samples)
    intervals = [s[2] for s in samples]
    gpu = [s[3] for s in samples]
    blocks = len({s[0] for s in samples})
    print(f"Metal HUD samples={len(samples)} batches={blocks} duplicate_batches={len(rows) - blocks} "
          f"present_p50_ms={median(intervals):.2f} present_p95_ms={p95(intervals):.2f} "
          f"present_max_ms={max(intervals):.2f} present_ge_30ms={sum(ms >= 30 for ms in intervals)} "
          f"gpu_p50_ms={median(gpu):.2f} gpu_p95_ms={p95(gpu):.2f} "
          f"mean_fps={1000 * len(intervals) / sum(intervals):.2f}")
    require(p95(intervals) <= 16.7, "Display interval exceeds 16.7 ms")
    print("PASS Metal presentation interval")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    source = parser.add_mutually_exclusive_group()
    source.add_argument("--binary", type=Path, help="macOS KChat binary, defaults to build/macos-arm64/bin/kchat")
    source.add_argument("--replay", type=Path, help="Review a saved .hud capture without launching an application")
    parser.add_argument("--run-log", type=Path, help="Same-run application log for older, HUD-only captures")
    parser.add_argument("--raw", type=Path, help="New file for the original HUD lines and application metadata")
    parser.add_argument("--samples", type=Path, help="New CSV for all deduplicated timing pairs in capture order")
    args = parser.parse_args()
    if args.replay:
        require(not args.raw, "--raw is only available during live measurement")
        result = replay(args.replay, args.run_log)
    else:
        require(not args.run_log, "--run-log requires --replay")
        result = measure((args.binary or Path("build/macos-arm64/bin/kchat")).resolve(), args.raw)
    report(*result, args.samples)


if __name__ == "__main__":
    main()
