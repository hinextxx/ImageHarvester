"""Check the mounted image without automating Finder or installing the app."""

import os
import plistlib
import sys
from pathlib import Path

from ds_store import DSStore


def require(condition, message):
    if not condition:
        raise SystemExit(message)


volume = Path(sys.argv[1])
app = volume / "ImageHarvester.app"
link = volume / "Applications"
require(app.is_dir() and not app.is_symlink(), "Missing application bundle")
require(link.is_symlink() and os.readlink(link) == "/Applications", "Wrong Applications target")
require({p.name for p in volume.iterdir() if not p.name.startswith(".")} == {app.name, link.name},
        "Unexpected items in the installation window")

contents = app / "Contents"
info = plistlib.loads((contents / "Info.plist").read_bytes())
require(info["CFBundleShortVersionString"] == sys.argv[2], "Unexpected app version")
require(info["CFBundleIdentifier"] == "com.imageharvester.native", "Unexpected bundle ID")
require(info["CFBundleIconName"] == "AppIcon", "Missing primary icon")
require(info["CFBundleIconFile"] in ("AppIcon", "AppIcon.icns"), "Missing Finder icon reference")
require(os.access(contents / "MacOS" / info["CFBundleExecutable"], os.X_OK), "Invalid executable")
icon = (contents / "Resources/AppIcon.icns").read_bytes()
require(icon.startswith(b"icns") and len(icon) > 1024, "Invalid app icon")
require((volume / ".VolumeIcon.icns").read_bytes() == icon, "Wrong volume icon")
require((volume / ".background.tiff").is_file(), "Missing installation background")
for item in app.rglob("*"):
    require(not item.is_symlink() and not item.name.startswith(".")
            and item.suffix not in (".dylib", ".dSYM", ".mobileprovision"),
            f"Unexpected bundle entry {item.name}")

with DSStore.open(str(volume / ".DS_Store"), "r") as db:
    left, right = db[app.name]["Iloc"], db[link.name]["Iloc"]
    require(left == (148, 161) and right == (492, 161), "Unexpected icon positions")
    view = db["."]["icvp"]
    require(view["iconSize"] == 128 and view["arrangeBy"] == "none", "Incorrect icon layout")
    require(view["backgroundType"] == 2 and view["backgroundImageAlias"], "Missing background alias")
    require(not db["."]["bwsp"]["ShowToolbar"], "Finder toolbar should be hidden")
    print(f"Verified ImageHarvester {sys.argv[2]} at {left} and /Applications at {right}")
