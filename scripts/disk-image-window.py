#!/usr/bin/python3
"""Writes the .DS_Store that tells Finder how to show the disk image. Finder itself is not involved,
so the build machine never has to allow anything. Usage: disk-image-window.py <mounted volume>

If Finder ever stops understanding the file, it shows a plain window and everything still works."""
import os
import plistlib
import struct
import sys

WINDOW = "{{200, 180}, {600, 408}}"  # the picture is 600 x 380, plus the title bar
ICONS = {"Applications": (440, 160), "jpy.app": (160, 160)}
PICTURE = ".background/background.tiff"


def mac_time(seconds):
    return int(seconds) + 2082844800  # counted from 1904


def alias(volume):
    """The older kind of file reference, which Finder still uses for the picture. Holds nothing about the build machine."""
    folder, name = os.path.split(PICTURE)
    root, parent, file = (os.stat(os.path.join(volume, path)) for path in ("", folder, PICTURE))
    title = os.path.basename(volume)
    born = mac_time(root.st_birthtime)

    def pascal(text, size):
        raw = text.encode("ascii")
        return bytes([len(raw)]) + raw.ljust(size - 1, b"\0")

    def wide(text):
        return struct.pack(">H", len(text)) + text.encode("utf-16-be")

    body = struct.pack(">H", 0) + pascal(title, 28) + struct.pack(">I2sHI", born, b"H+", 5, parent.st_ino)
    body += pascal(name, 64) + struct.pack(">II", file.st_ino, mac_time(file.st_birthtime)) + bytes(8)
    body += struct.pack(">hhI2s10s", -1, -1, 0, b"\0\0", bytes(10))
    for tag, data in [
        (0, folder.encode()),
        (1, struct.pack(">I", parent.st_ino)),
        (2, f"{title}:{folder}:{name}".encode()),
        (14, wide(name)),
        (15, wide(title)),
        (16, struct.pack(">Q", born << 16)),
        (17, struct.pack(">Q", mac_time(file.st_birthtime) << 16)),
        (18, f"/{PICTURE}".encode()),
        (19, f"/Volumes/{title}".encode()),
    ]:
        body += struct.pack(">hH", tag, len(data)) + data + bytes(len(data) % 2)
    body += struct.pack(">hH", -1, 0)
    return struct.pack(">4sHH", bytes(4), len(body) + 8, 2) + body


def records(volume):
    def plist(value):
        data = plistlib.dumps(value, fmt=plistlib.FMT_BINARY)
        return b"blob" + struct.pack(">I", len(data)) + data

    window = {"WindowBounds": WINDOW, "ShowSidebar": False, "ContainerShowSidebar": False, "ShowToolbar": False,
              "ShowStatusBar": False, "ShowPathbar": False, "ShowTabView": False, "PreviewPaneVisibility": False}
    view = {"viewOptionsVersion": 1, "arrangeBy": "none", "iconSize": 112.0, "textSize": 13.0, "labelOnBottom": True,
            "showIconPreview": True, "showItemInfo": False, "gridSpacing": 100.0, "gridOffsetX": 0.0, "gridOffsetY": 0.0,
            "backgroundType": 2, "backgroundColorRed": 1.0, "backgroundColorGreen": 1.0, "backgroundColorBlue": 1.0,
            "backgroundImageAlias": alias(volume)}
    yield ".", b"bwsp", plist(window)
    yield ".", b"icvp", plist(view)
    yield ".", b"vSrn", b"long" + struct.pack(">I", 1)
    for name, (x, y) in sorted(ICONS.items(), key=lambda icon: icon[0].lower()):
        yield name, b"Iloc", b"blob" + struct.pack(">IIIII", 16, x, y, 0xFFFFFFFF, 0xFFFF0000)


def store(entries):
    """One leaf of a B-tree inside a buddy allocator, laid out the way Finder does it for a small folder."""
    entries = list(entries)
    leaf = struct.pack(">II", 0, len(entries))
    for name, code, value in entries:
        leaf += struct.pack(">I", len(name)) + name.encode("utf-16-be") + code + value
    assert len(leaf) <= 4096, "too much for one page"

    # Addresses carry their size as a power of two in the low bits.
    info = struct.pack(">II", 3, 0) + struct.pack(">256I", 0x1000 | 11, 0x40 | 5, 0x2000 | 12, *[0] * 253)
    info += struct.pack(">I", 1) + b"\x04DSDB" + struct.pack(">I", 1)
    free = {5: [0x60], 7: [0x80], 8: [0x100], 9: [0x200], 10: [0x400], 11: [0x800, 0x1800], 12: [0x3000]}
    free.update({power: [1 << power] for power in range(14, 31)})
    for power in range(32):
        spots = free.get(power, [])
        info += struct.pack(f">I{len(spots)}I", len(spots), *spots)

    space = bytearray(0x3000)
    head = b"Bud1" + struct.pack(">III", 0x1000, 0x800, 0x1000)
    tree = struct.pack(">IIIII", 2, 0, len(entries), 1, 0x1000)
    for at, data in ((0, head), (0x40, tree), (0x1000, info), (0x2000, leaf)):
        space[at:at + len(data)] = data
    return struct.pack(">I", 1) + bytes(space)


if __name__ == "__main__":
    target = sys.argv[1].rstrip("/")
    with open(os.path.join(target, ".DS_Store"), "wb") as file:
        file.write(store(records(target)))
