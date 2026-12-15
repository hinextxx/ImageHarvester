#!/usr/bin/env python3
"""Isolated download-history fixtures plus an optional loopback-only slow gallery.

Run via scripts/dev.sh exec python3 <this-file> [--serve]. The printed data root
is fresh; development data is never read. --serve binds a random 127.0.0.1 port
and serves only generated HTML/PNG, not files from the machine.
"""

import argparse
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import os
from pathlib import Path
import sys
import tempfile
import time
from urllib.parse import urlparse
import uuid
import zipfile

sys.dont_write_bytecode = True
from make_library_fixture import png

IMAGE = png(320, 240, (60, 140, 170))


class Gallery(BaseHTTPRequestHandler):
    def do_GET(self):
        path = urlparse(self.path).path
        if path in ("/gallery", "/cancel"):
            count = 6 if path == "/gallery" else 8
            title = "QA Slow Gallery" if path == "/gallery" else "QA Cancellation Gallery"
            content = (f"<title>{title}</title>" + "".join(
                f'<img src="{path}/image-{index}.png">' for index in range(count)
            )).encode()
            kind = "text/html; charset=utf-8"
        elif path.startswith(("/gallery/image-", "/cancel/image-")):
            time.sleep(2)
            if path == "/gallery/image-5.png":
                self.send_error(404, "Intentional QA image failure")
                return
            content, kind = IMAGE, "image/png"
        else:
            self.send_error(404)
            return
        self.send_response(200)
        self.send_header("Content-Type", kind)
        self.send_header("Content-Length", str(len(content)))
        self.end_headers()
        try:
            self.wfile.write(content)
        except (BrokenPipeError, ConnectionResetError):
            pass


def fixture(source):
    work = Path(os.environ["IMAGE_HARVESTER_WORK_ROOT"])
    qa = work / "qa"
    if not qa.is_dir():
        raise SystemExit("Use scripts/dev.sh exec with a configured work directory.")
    root = Path(tempfile.mkdtemp(prefix="native-downloads-fixture-", dir=qa))
    library_id = str(uuid.uuid4())
    with zipfile.ZipFile(root / "fixture.zip", "w") as archive:
        for page in range(1, 4):
            archive.writestr(f"{page:04}.png", IMAGE)
    now = time.time() - 978307200  # Swift Date's reference epoch.
    (root / "library.json").write_text(json.dumps([dict(
        id=library_id, title="QA Download Archive", filename="fixture.zip",
        source=source, pageCount=3, createdAt=now, lastPage=0, favorite=False)]))
    records = []
    for index, status in enumerate([
        "Completed", "Completed with errors", "Failed", "Cancelled", "Interrupted",
        "Downloading", "Cancelling", "Finishing", "Paused in a newer version",
        "Completed", "Completed", "Completed", "Completed", "Completed", "Completed",
    ]):
        record = dict(
            id=str(uuid.uuid4()), title=f"QA {index + 1:02} — {status}", source=source,
            total=4, processed=4, saved=3, skipped=0, failures=1 if status in ("Failed", "Completed with errors") else 0,
            status=status, detail="", createdAt=now - index * 3600)
        if index == 1:
            record["title"] += " — a much longer collection title that must stay inside a compact native row"
        if status.startswith("Completed"):
            record["libraryID"] = library_id if index != 9 else str(uuid.uuid4())
        if status in ("Failed", "Completed with errors"):
            record["detail"] = "The server returned HTTP 404. Review the source page to capture the available images again."
        records.append(record)
    (root / "downloads.json").write_text(json.dumps(records))
    return root


def main():
    args = argparse.ArgumentParser()
    args.add_argument("--serve", action="store_true")
    serve = args.parse_args().serve
    server = ThreadingHTTPServer(("127.0.0.1", 0), Gallery) if serve else None
    source = f"http://127.0.0.1:{server.server_port}/gallery" if server else "https://example.invalid/gallery"
    root = fixture(source)
    print(json.dumps(dict(data_directory=str(root), gallery=source)), flush=True)
    if server:
        try:
            server.serve_forever()
        except KeyboardInterrupt:
            pass
        finally:
            server.server_close()


if __name__ == "__main__":
    main()
