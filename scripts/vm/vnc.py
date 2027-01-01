#!/usr/bin/env python3
"""Minimal VNC (RFB 3.8) client for the guest's Virtualization VNC server.

Usage: scripts/vm/vnc.py URL screenshot OUT.png
       scripts/vm/vnc.py URL keys STEP...

URL is the vnc:// address tart run --vnc-experimental prints. A STEP is text to type, or a
key chord in braces such as {return}, {cmd+space}, {wait:2} (seconds),
{move:640,400} (the pointer to that framebuffer point) or {click:640,400} (a left click there). Keys go to the guest
framebuffer only, never to the host session, and the screenshot reads the guest framebuffer,
so the guest needs no Screen Recording grant for it.
"""

import os
import socket
import struct
import subprocess
import sys
import time
import urllib.parse
import zlib

KEYSYMS = {
    "return": 0xFF0D, "tab": 0xFF09, "escape": 0xFF1B, "backspace": 0xFF08, "delete": 0xFFFF,
    "space": 0x20, "left": 0xFF51, "up": 0xFF52, "right": 0xFF53, "down": 0xFF54,
    "shift": 0xFFE1, "ctrl": 0xFFE3, "alt": 0xFFE9, "cmd": 0xFFE7,
}
SHIFTED = '~!@#$%^&*()_+{}|:"<>?ABCDEFGHIJKLMNOPQRSTUVWXYZ'


def recv(sock, n):
    data = bytearray()
    while len(data) < n:
        chunk = sock.recv(n - len(data))
        if not chunk:
            raise ConnectionError("VNC server closed the connection")
        data += chunk
    return bytes(data)


def vnc_response(password, challenge):
    # VNC authentication uses DES with each key byte's bits reversed. LibreSSL's openssl ships
    # with macOS and still offers DES, so no third-party package is needed.
    key = (password.encode()[:8]).ljust(8, b"\0")
    key = bytes(int(f"{b:08b}"[::-1], 2) for b in key)
    out = subprocess.run(
        ["/usr/bin/openssl", "enc", "-des-ecb", "-K", key.hex(), "-nopad"],
        input=challenge, capture_output=True, check=True)
    return out.stdout


def connect(url):
    parts = urllib.parse.urlsplit(url)
    sock = socket.create_connection((parts.hostname, parts.port or 5900), timeout=30)
    recv(sock, 12)
    sock.sendall(b"RFB 003.008\n")
    count = recv(sock, 1)[0]
    if count == 0:
        raise ConnectionError(recv(sock, struct.unpack(">I", recv(sock, 4))[0]).decode())
    types = recv(sock, count)
    if 2 in types and parts.password is not None:
        sock.sendall(b"\x02")
        sock.sendall(vnc_response(urllib.parse.unquote(parts.password), recv(sock, 16)))
    elif 1 in types:
        sock.sendall(b"\x01")
    else:
        raise ConnectionError(f"no supported security type in {list(types)}")
    if struct.unpack(">I", recv(sock, 4))[0] != 0:
        raise ConnectionError("VNC authentication failed")
    sock.sendall(b"\x01")
    width, height = struct.unpack(">HH", recv(sock, 4))
    recv(sock, 16)
    recv(sock, struct.unpack(">I", recv(sock, 4))[0])
    # 32 bits per pixel, little endian, true colour, red at bit 16: bytes arrive as B, G, R, X.
    sock.sendall(struct.pack(">BxxxBBBBHHHBBBxxx", 0, 32, 24, 0, 1, 255, 255, 255, 16, 8, 0))
    # The Virtualization VNC server stops the whole VM when a client lacks the desktop size
    # pseudo-encodings, so they are announced even though the size never changes here.
    sock.sendall(struct.pack(">BxHiii", 2, 3, 0, -223, -308))
    return sock, width, height


def read_update(sock, width, height, pixels):
    """Reads server messages up to one framebuffer update and applies it. Returns the
    framebuffer size and pixels, and how many pixels the update painted."""
    while True:
        kind = recv(sock, 1)[0]
        if kind == 0:
            break
        if kind == 1:
            recv(sock, 3)
            recv(sock, 6 * struct.unpack(">H", recv(sock, 2))[0])
        elif kind == 3:
            recv(sock, 3)
            recv(sock, struct.unpack(">I", recv(sock, 4))[0])
        elif kind != 2:
            raise ConnectionError(f"unexpected server message {kind}")
    recv(sock, 1)
    painted = 0
    for _ in range(struct.unpack(">H", recv(sock, 2))[0]):
        x, y, w, h, encoding = struct.unpack(">HHHHi", recv(sock, 12))
        if encoding in (-223, -308):
            if encoding == -308:
                recv(sock, 16 * recv(sock, 4)[0])
            if (w, h) != (width, height):
                width, height = w, h
                pixels = bytearray(width * height * 4)
            continue
        if encoding != 0:
            raise ConnectionError(f"unexpected encoding {encoding}")
        data = recv(sock, w * h * 4)
        for row in range(h):
            start = ((y + row) * width + x) * 4
            pixels[start:start + w * 4] = data[row * w * 4:(row + 1) * w * 4]
        painted += w * h
    return width, height, pixels, painted


def screenshot(url, out):
    sock, width, height = connect(url)
    pixels = bytearray(width * height * 4)
    painted = 0
    for _ in range(10):
        sock.sendall(struct.pack(">BBHHHH", 3, 0, 0, 0, width, height))
        width, height, pixels, painted = read_update(sock, width, height, pixels)
        if painted >= width * height:
            break
    if painted < width * height:
        raise ConnectionError("the VNC server sent no full frame")
    sock.close()
    rows = bytearray()
    for row in range(height):
        rows.append(0)
        line = pixels[row * width * 4:(row + 1) * width * 4]
        for i in range(0, len(line), 4):
            rows += bytes((line[i + 2], line[i + 1], line[i]))

    def chunk(tag, body):
        return struct.pack(">I", len(body)) + tag + body + struct.pack(">I", zlib.crc32(tag + body))

    png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0))
    png += chunk(b"IDAT", zlib.compress(bytes(rows), 6)) + chunk(b"IEND", b"")
    with open(out, "wb") as f:
        f.write(png)


def keys(url, steps):
    sock, _, _ = connect(url)

    def key(sym, down):
        sock.sendall(struct.pack(">BBxxI", 4, 1 if down else 0, sym))

    def chord(names):
        syms = [KEYSYMS.get(name, ord(name[0]) if len(name) == 1 else None) for name in names]
        if None in syms:
            raise ValueError(f"unknown key in {'+'.join(names)}")
        for sym in syms:
            key(sym, True)
            time.sleep(0.05)
        for sym in reversed(syms):
            key(sym, False)
        time.sleep(0.15)

    for step in steps:
        if step.startswith("{") and step.endswith("}"):
            body = step[1:-1]
            if body.startswith("wait:"):
                time.sleep(float(body[5:]))
            elif body.startswith(("click:", "move:")):
                kind, _, point = body.partition(":")
                x, y = (int(v) for v in point.split(","))
                for mask in (0, 1, 0) if kind == "click" else (0,):
                    sock.sendall(struct.pack(">BBHH", 5, mask, x, y))
                    time.sleep(0.1)
            else:
                chord(body.split("+"))
            continue
        for char in step:
            if char in SHIFTED:
                chord(["shift", char.lower() if char.isalpha() else char])
            else:
                chord([char])
    sock.close()


def main(argv):
    if len(argv) < 2 or argv[1] in ("--help", "-h"):
        print(__doc__.strip())
        return 0
    if len(argv) >= 4 and argv[2] == "screenshot":
        screenshot(argv[1], argv[3])
        return 0
    if len(argv) >= 3 and argv[2] == "keys":
        keys(argv[1], argv[3:])
        return 0
    print(__doc__.strip(), file=sys.stderr)
    return 64


if __name__ == "__main__":
    sys.exit(main(sys.argv))
