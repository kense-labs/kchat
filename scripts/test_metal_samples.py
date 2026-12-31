"""Offline tests for KChat Metal log capture and replay. No GUI or system log access."""
from contextlib import redirect_stdout
import csv
from io import StringIO
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

if __package__:
    from . import test_metal_frames as metal
else:
    import test_metal_frames as metal


VISITS = [
    "KChat frame visit=1 samples=240 scrolls=238 first_us=50000 loop_p95_us=8500 work_p95_us=2500",
    "KChat frame visit=2 samples=240 scrolls=238 first_us=8300 loop_p95_us=8400 work_p95_us=2300",
    "KChat frame run complete driver=metal pixels=2240.0x1480.0 scale=2.0 system_cjk=true",
]


def batch(number, count=60, pair="8.33,1.42", pid=42):
    data = ",".join([pair] * count)
    return f"kchat[{pid}:aaa] (libMTLHud.dylib) metal-HUD: {number},102.53,349.86,{data}\n"


def repeat(line):
    return line + line.replace("(libMTLHud.dylib)", "[com.apple.metal.hud:Logging]")


class MetalSamplesTest(unittest.TestCase):
    def test_stream_predicate_is_not_an_event(self):
        banner = 'Filtering the log data using "composedMessage BEGINSWITH "metal-HUD: ""\n'
        data = batch(100) + batch(199)
        self.assertEqual(metal.hud_rows(banner + data, 42), metal.hud_rows(data, 42))
        with self.assertRaisesRegex(SystemExit, "process ID"):
            metal.hud_rows(banner + "kchat metal-HUD: 1,2,3,4,5\n" + data, 42)

    def test_dedup_preserves_startup_zero_gpu_and_repeated_timings(self):
        raw = repeat(batch(98, 1, "30.00,0.00")) + repeat(batch(196, 119))
        intervals, gpu = metal.hud_samples(raw, 42)
        self.assertEqual(intervals, [30.0] + [8.33] * 119)
        self.assertEqual(gpu, [0.0] + [1.42] * 119)
        with TemporaryDirectory() as folder:
            path = Path(folder) / "samples.csv"
            log = StringIO()
            with redirect_stdout(log):
                metal.report(metal.hud_rows(raw), [], [], path)
            self.assertIn("HUD-only replay", log.getvalue())
            self.assertIn("samples=120 batches=2 duplicate_batches=2", log.getvalue())
            self.assertIn("present_ge_30ms=1", log.getvalue())
            self.assertIn("present_p50_ms=8.33 present_p95_ms=8.33", log.getvalue())
            with path.open() as source:
                rows = list(csv.DictReader(source))
            self.assertEqual(len(rows), 120)
            self.assertEqual(rows[0]["present_ms"], "30.0")
            self.assertNotIn("visit", rows[0])

    def test_conflicts_in_header_or_timing_are_rejected(self):
        data = batch(100) + batch(199)
        for extra in (batch(100, pair="10,1"), batch(199).replace("102.53", "100.00")):
            with self.assertRaisesRegex(SystemExit, "Inconsistent"):
                metal.hud_samples(data + extra, 42)

    def test_incomplete_or_redacted_duplicate_is_not_ignored(self):
        data = batch(100) + batch(199)
        for pair in ("8.33", "8.33,", "8.33,1.22,4", "<private>"):
            with self.assertRaises(SystemExit):
                metal.hud_samples(data + batch(100, 1, pair), 42)

    def test_bad_headers_or_durations_are_rejected(self):
        for pair in ("nan,1", "1,inf", "-1,1", "0,1", "1,-2", "1,0", "1,3_0", "9" * 400 + ",1"):
            with self.subTest(pair=pair), self.assertRaises(SystemExit):
                metal.hud_samples(batch(1, pair=pair) + batch(2, pair=pair), 42)
        for value in ("", "private", "inf", "-1"):
            with self.assertRaises(SystemExit):
                metal.hud_samples(batch(1).replace("102.53", value) + batch(2), 42)
        with self.assertRaises(SystemExit):
            metal.hud_samples(batch("oops") + batch(2), 42)

    def test_duplicate_rows_cannot_meet_sample_or_batch_minimum(self):
        for data in ("", repeat(batch(100, 120)), repeat(batch(98)) + repeat(batch(196, 59))):
            with self.assertRaises(SystemExit):
                metal.hud_samples(data, 42)

    def test_live_pid_filter_and_single_process_replay(self):
        raw = batch(100) + batch(199) + batch(100, pid=142, pair="20.0,2.01")
        intervals, _ = metal.hud_samples(raw, 42)
        self.assertEqual(intervals, [8.33] * 120)
        with self.assertRaisesRegex(SystemExit, "one Metal HUD process"):
            metal.hud_rows(raw)
        with self.assertRaisesRegex(SystemExit, "process ID"):
            metal.hud_rows(raw.replace("[42:aaa]", ""))

    def test_unchanged_nearest_rank_threshold(self):
        self.assertEqual(metal.p95([8.33] * 114 + [30.0] * 6), 8.33)
        self.assertEqual(metal.p95([8.33] * 113 + [30.0] * 7), 30.0)
        with redirect_stdout(StringIO()):
            for value in ("16.70", "16.701"):
                raw = batch(1, pair=value + ",1") + batch(2, pair=value + ",1")
                if value == "16.70":
                    metal.report(metal.hud_rows(raw), [], VISITS)
                else:
                    with self.assertRaisesRegex(SystemExit, "16.7 ms"):
                        metal.report(metal.hud_rows(raw), [], VISITS)

    def test_visit_and_font_proof_are_required(self):
        metal.check_workload(VISITS)
        for before, after in (("visit=2", "visit=1"), ("samples=240", "samples=239"),
                              ("scrolls=238", "scrolls=235"), ("driver=metal", "driver=other"),
                              ("scale=2.0", "scale=0"), ("system_cjk=true", "system_cjk=false")):
            with self.assertRaises(SystemExit):
                metal.check_workload([line.replace(before, after) for line in VISITS])
        with self.assertRaises(SystemExit):
            metal.check_workload(VISITS[1:])

    def test_replay_metadata_and_legacy_log(self):
        with TemporaryDirectory() as folder:
            hud = Path(folder) / "run.hud"
            log = Path(folder) / "run.log"
            data = batch(100) + batch(199)
            hud.write_text(data)
            log.write_text("\n".join(VISITS))
            _, info, visits = metal.replay(hud, log)
            self.assertEqual(visits, VISITS)
            self.assertIn("status=unknown", info[0])
            header = ["KChat capture pid=42 binary_sha256=" + "a" * 64,
                      "KChat display status=unavailable reason=probe-build"]
            hud = Path(folder) / "captured.hud"
            metal.save_capture(hud, metal.hud_rows(data), header, VISITS)
            _, info, visits = metal.replay(hud)
            self.assertEqual((info, visits), (header, VISITS))
            log.write_text("\n".join(VISITS).replace("50000", "50001"))
            with self.assertRaisesRegex(SystemExit, "conflicting"):
                metal.replay(hud, log)
            hud.write_text(hud.read_text().removesuffix(batch(199)))
            with self.assertRaisesRegex(SystemExit, "modified"):
                metal.replay(hud)
            hud = Path(folder) / "wrong-pid.hud"
            metal.save_capture(hud, metal.hud_rows(data), [header[0].replace("42", "41"), header[1]], VISITS)
            with self.assertRaisesRegex(SystemExit, "metadata"):
                metal.replay(hud)

    def test_probe_failure_cannot_infer_a_display_refresh_rate(self):
        with patch.object(metal.sp, "run", side_effect=subprocess.TimeoutExpired("probe", 4)):
            for probe in (None, "fake"):
                display = metal.display_snapshot(probe, 42)
                self.assertIn("status=unavailable", display)
                self.assertNotIn("mode_hz", display)


if __name__ == "__main__":
    unittest.main()
