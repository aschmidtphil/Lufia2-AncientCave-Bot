"""TCP side of the BizHawk Lua socket bridge (protocol 1, 18.11.2026).

Source-based facts (BizHawk 2.11.1, SocketServer.cs / CommLuaLibrary.cs):
- EmuHawk is the TCP *client*. It connects once at program start to
  ``--socket_ip``/``--socket_port``; Python must listen first.
- Every message in both directions is ``b"<byte length> <payload>"`` (ASCII digits,
  one space, payload). ``comm.socketServerResponse`` expects the same form.

Lua sends JSON objects (pure ASCII, see lufia_rl_bridge.lua). Python answers only
``hello`` and ``episode_end`` with a short text command: ``OK``, ``CONTINUE`` or ``STOP``.
"""
from __future__ import annotations

import json
import socket
from typing import Iterator

MAX_MESSAGE_BYTES = 1_000_000


class ProtocolError(RuntimeError):
    pass


def encode_message(text: str) -> bytes:
    payload = text.encode("utf-8")
    return str(len(payload)).encode("ascii") + b" " + payload


class FrameDecoder:
    """Incremental decoder for ``<len> <payload>`` frames."""

    def __init__(self) -> None:
        self._buf = bytearray()

    def feed(self, data: bytes) -> list[str]:
        self._buf.extend(data)
        out: list[str] = []
        while True:
            space = self._buf.find(b" ")
            if space < 0:
                if len(self._buf) > 12:
                    raise ProtocolError("length prefix too long")
                return out
            prefix = bytes(self._buf[:space])
            if not prefix.isdigit():
                raise ProtocolError(f"invalid length prefix {prefix[:20]!r}")
            length = int(prefix)
            if length > MAX_MESSAGE_BYTES:
                raise ProtocolError(f"message too large ({length} bytes)")
            end = space + 1 + length
            if len(self._buf) < end:
                return out
            out.append(bytes(self._buf[space + 1:end]).decode("utf-8"))
            del self._buf[:end]


def parse_lua_message(text: str) -> dict:
    msg = json.loads(text)
    if not isinstance(msg, dict) or "type" not in msg:
        raise ProtocolError("message without type")
    if msg.get("v") != 1:
        raise ProtocolError(f"unsupported protocol version {msg.get('v')!r}")
    return msg


class Connection:
    def __init__(self, sock: socket.socket) -> None:
        self.sock = sock
        self.decoder = FrameDecoder()
        self.pending: list[str] = []

    def messages(self) -> Iterator[dict]:
        while True:
            while self.pending:
                yield parse_lua_message(self.pending.pop(0))
            data = self.sock.recv(65536)
            if not data:
                return
            self.pending.extend(self.decoder.feed(data))

    def reply(self, text: str) -> None:
        self.sock.sendall(encode_message(text))

    def close(self) -> None:
        try:
            self.sock.close()
        except OSError:
            pass


def listen(host: str = "127.0.0.1", port: int = 47911) -> socket.socket:
    if host not in ("127.0.0.1", "localhost", "::1"):
        raise ValueError("Bridge listens on localhost only.")
    srv = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    srv.bind((host, port))
    srv.listen(1)
    return srv
