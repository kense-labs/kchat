import socket
import unittest

from check_e2e_ports import check_ports


class LocalStackTest(unittest.TestCase):
    def test_busy_port_rejected_and_released_port_accepted(self):
        with socket.socket() as existing:
            existing.bind(("127.0.0.1", 0))
            existing.listen(1)
            port = existing.getsockname()[1]
            with self.assertRaisesRegex(SystemExit, str(port)):
                check_ports([port])
        check_ports([port])


if __name__ == "__main__":
    unittest.main()
