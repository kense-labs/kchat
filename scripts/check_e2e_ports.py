"""Refuse to run the destructive live fixtures against an existing local stack."""
import socket
import sys
from contextlib import ExitStack


def check_ports(ports):
    with ExitStack() as stack:
        for port in ports:
            sock = stack.enter_context(socket.socket())
            sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
            try:
                sock.bind(("127.0.0.1", port))
                sock.listen(1)
            except OSError as error:
                raise SystemExit(f"KChat E2E requires a free local port {port} ({error})") from error


if __name__ == "__main__":
    check_ports([int(sys.argv[1]), *range(9000, 9006)])
