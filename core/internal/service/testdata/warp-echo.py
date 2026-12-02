#!/usr/bin/env python3
"""A local stand-in for the WARP binary, used by the Linux fallback test."""
import socket
import sys

host, port = sys.argv[sys.argv.index("--bind") + 1].rsplit(":", 1)
assert host == "127.0.0.1"
with socket.socket() as listener:
    listener.bind((host, int(port)))
    listener.listen()
    print("socks5 server listening", flush=True)
    while True:
        connection, _ = listener.accept()
        with connection, connection.makefile("rb") as stream:
            connection.settimeout(10)
            version, methods = stream.read(2)
            assert version == 5 and 0 in stream.read(methods)
            connection.sendall(bytes([5, 0]))
            assert stream.read(4) == bytes([5, 1, 0, 3])
            length = stream.read(1)[0]
            assert stream.read(length) == b"echo.invalid"
            assert int.from_bytes(stream.read(2), "big") == 443
            connection.sendall(bytes([5, 0, 0, 1, 127, 0, 0, 1, 0, 0]))
            connection.sendall(b"fixture: " + stream.readline(64))
