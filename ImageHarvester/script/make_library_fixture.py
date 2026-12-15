#!/usr/bin/env python3
"""Create an isolated, offline UI fixture under the managed QA directory.

Run with ../scripts/dev.sh exec python3 <absolute-path-to-this-script>.
Never reads or changes the development library. Prints a fresh data directory
to pass to ImageHarvesterNative's --data-directory launch argument.
"""

import json
import os
from pathlib import Path
import struct
import tempfile
import uuid
import zipfile
import zlib


def png(width, height, color):
    def chunk(kind, data):
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))

    # The contrasting border makes accidental cover cropping easy to spot.
    rows = bytearray()
    for y in range(height):
        rows.append(0)
        for x in range(width):
            border = min(x, y, width - 1 - x, height - 1 - y) < 8
            rows.extend((245, 245, 245) if border else color)
    return (
        b"\x89PNG\r\n\x1a\n"
        + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0))
        + chunk(b"IDAT", zlib.compress(rows))
        + chunk(b"IEND", b"")
    )


def main():
    work = Path(os.environ["IMAGE_HARVESTER_WORK_ROOT"])
    qa = work / "qa"
    if not qa.is_dir():
        raise SystemExit("Use scripts/dev.sh exec with a configured work directory.")
    root = Path(tempfile.mkdtemp(prefix="native-library-fixture-", dir=qa))
    items = []
    for number in range(1, 14):
        filename = f"fixture-{number}.zip"
        if number != 13:
            size = (180, 260) if number % 2 else (320, 180)
            image = png(*size, (40 + number * 10, 100, 140))
            with zipfile.ZipFile(root / filename, "w") as archive:
                for page in range(1, 4):
                    archive.writestr(f"{page:04}.png", image)
        title = f"QA Collection {number}"
        if number == 1:
            title += " — a longer title that wraps without escaping the cover"
        if number == 13:
            title += " — missing cover"
        items.append(dict(id=str(uuid.uuid4()), title=title, filename=filename,
                          pageCount=3, createdAt=number, lastPage=1 if number == 2 else 0,
                          favorite=number % 3 == 0))
    (root / "library.json").write_text(json.dumps(items), encoding="utf-8")
    print(root)


if __name__ == "__main__":
    main()
