#!/usr/bin/env python3
"""Package a standard 16–1024 px iconset into Apple ICNS PNG chunks."""
import pathlib
import struct
import sys

if len(sys.argv) != 3:
    raise SystemExit("usage: create_icns.py ICONSET_DIR OUTPUT.icns")
iconset, output = map(pathlib.Path, sys.argv[1:])
representations = [
    ("icp4", "icon_16x16.png", 16),
    ("icp5", "icon_16x16@2x.png", 32),
    ("icp6", "icon_32x32@2x.png", 64),
    ("ic07", "icon_128x128.png", 128),
    ("ic08", "icon_256x256.png", 256),
    ("ic09", "icon_256x256@2x.png", 512),
    ("ic10", "icon_512x512@2x.png", 1024),
]
chunks = []
for kind, filename, pixels in representations:
    payload = (iconset / filename).read_bytes()
    if payload[:8] != b"\x89PNG\r\n\x1a\n" or struct.unpack(">II", payload[16:24]) != (pixels, pixels):
        raise SystemExit(f"Invalid {pixels}×{pixels} PNG: {filename}")
    chunks.append(kind.encode("ascii") + struct.pack(">I", len(payload) + 8) + payload)
body = b"".join(chunks)
output.write_bytes(b"icns" + struct.pack(">I", len(body) + 8) + body)
