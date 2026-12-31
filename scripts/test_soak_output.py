"""Offline report fixtures only. No services, binaries or timed runs are started."""
import unittest

from test_soak import validate


def reports(full=False):
    mode, cycles, count, interval = ("24h", 24, 360, 10000) if full else ("short", 3, 10, 1000)
    rows = []
    for cycle in range(1, cycles + 1):
        delivered = count * cycle
        rows.append(f"soak delivered={delivered} slow={delivered // 20} elapsed_ms={delivered * interval + 8} "
                    f"reconnects={cycle} reconnect_ns={cycle * 100000}")
    rows.append(f"PASS soak mode={mode} delivered={delivered} slow={delivered // 20} "
                f"elapsed_ms={delivered * interval + 250} reconnects={cycles} max_reconnect_ns={cycles * 100000}")
    return rows


class SoakOutput(unittest.TestCase):
    def test_limits(self):
        self.assertEqual(validate("short", reports(), 30300), 30)
        self.assertEqual(validate("24h", reports(True), 86400300), 8640)

    def test_missing_or_misordered_output(self):
        rows = reports()
        for fixture in ([], rows[:-1], rows[1:], rows + [rows[-1]], [rows[1], rows[0], *rows[2:]]):
            with self.subTest(rows=len(fixture)), self.assertRaises(SystemExit):
                validate("short", fixture, 30300)

    def test_inconsistent_fields(self):
        for index, original, substitute in (
            (0, "delivered=10", "delivered=11"),
            (1, "elapsed_ms=20008", "elapsed_ms=19999"),
            (2, "reconnects=3", "reconnects=2"),
            (2, "reconnect_ns=300000", "reconnect_ns=5000000001"),
            (2, "reconnect_ns=300000", "reconnect_ns=0"),
            (2, "slow=1", "slow=0"),
            (-1, "mode=short", "mode=24h"),
            (-1, "delivered=30", "delivered=29"),
            (-1, "reconnects=3", "reconnects=2"),
            (-1, "max_reconnect_ns=300000", "max_reconnect_ns=1"),
            (-1, "elapsed_ms=30250", "elapsed_ms=29999"),
            (-1, "elapsed_ms=30250", "elapsed_ms=40000"),
        ):
            rows = reports()
            self.assertIn(original, rows[index])
            rows[index] = rows[index].replace(original, substitute)
            with self.subTest(index=index, substitute=substitute), self.assertRaises(SystemExit):
                validate("short", rows, 30300)

    def test_excessive_slow_acks(self):
        rows = [row.replace("slow=432", "slow=433") for row in reports(True)]
        with self.assertRaises(SystemExit):
            validate("24h", rows, 86400300)

    def test_premature_zero_exit(self):
        with self.assertRaises(SystemExit):
            validate("24h", reports(True), 2000)


if __name__ == "__main__":
    unittest.main()
