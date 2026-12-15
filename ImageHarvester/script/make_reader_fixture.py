#!/usr/bin/env python3
"""Generate a fresh offline Roll QA library, including a broken page for Retry.

Run through scripts/dev.sh exec. Never reads or modifies an existing library.
"""

import json
import os
from pathlib import Path
import sys
import tempfile
import uuid
import zipfile

sys.dont_write_bytecode = True
from make_library_fixture import png


def main():
    work = Path(os.environ["IMAGE_HARVESTER_WORK_ROOT"])
    root = Path(tempfile.mkdtemp(prefix="native-roll-fixture-", dir=work / "qa"))
    with zipfile.ZipFile(root / "roll.zip", "w") as archive:
        for page in range(20):
            size = [(240, 360), (360, 200), (200, 900)][page % 3]
            data = png(*size, (40 + page * 8, 100 + page * 4, 160 - page * 5))
            archive.writestr(f"{page + 1:04}.png", b"broken QA image" if page == 10 else data)
    item = dict(id=str(uuid.uuid4()), title="Roll QA - Mixed Pages", filename="roll.zip",
                pageCount=20, createdAt=1, lastPage=0, favorite=False)
    (root / "library.json").write_text(json.dumps([item]), encoding="utf-8")
    record = dict(id=str(uuid.uuid4()), title="Roll QA Download", source="https://example.invalid/roll",
                  total=20, processed=20, saved=20, skipped=0, failures=0,
                  status="Completed", detail="", createdAt=1, libraryID=item["id"])
    (root / "downloads.json").write_text(json.dumps([record]), encoding="utf-8")
    print(root)


if __name__ == "__main__":
    main()
