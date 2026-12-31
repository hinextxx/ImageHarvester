"""Check the mounted image without automating Finder or installing the app."""

import os
import plistlib
import sys
import subprocess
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
for key in ("CFBundleName", "CFBundleDisplayName", "CFBundleExecutable"):
    require(info[key] == "ImageHarvester", f"Unexpected product name in {key}")
require(info["CFBundleIconName"] == "AppIcon", "Missing primary icon")
require(info["CFBundleIconFile"] in ("AppIcon", "AppIcon.icns"), "Missing Finder icon reference")
require(os.access(contents / "MacOS" / info["CFBundleExecutable"], os.X_OK), "Invalid executable")
icon = (contents / "Resources/AppIcon.icns").read_bytes()
require(icon.startswith(b"icns") and len(icon) > 1024, "Invalid app icon")
require((volume / ".VolumeIcon.icns").read_bytes() == icon, "Wrong volume icon")
require((volume / ".background.tiff").is_file(), "Missing installation background")
arch = sys.argv[3]
require(arch in ("arm64", "amd64"), "Missing CPU label")
require(info["SUFeedURL"] == f"https://github.com/hinextxx/ImageHarvester/releases/latest/download/appcast-{arch}.xml",
        "Incorrect update feed")
config = Path(__file__).resolve().parents[2] / "ImageHarvester/Updates.plist"
for key, value in plistlib.loads(config.read_bytes()).items():
    require(info[key] == value, f"Incorrect {key}")
framework = contents / "Frameworks/Sparkle.framework"
nested = framework / "Versions/B"
binaries = [contents / "MacOS" / info["CFBundleExecutable"], nested / "Sparkle",
            nested / "Autoupdate", nested / "Updater.app/Contents/MacOS/Updater"]
for name in ("Installer", "Downloader"):
    binaries.append(nested / f"XPCServices/{name}.xpc/Contents/MacOS/{name}")
for binary in binaries:
    expected = "arm64" if arch == "arm64" else "x86_64"
    require(subprocess.check_output(["lipo", "-archs", binary], text=True).strip() == expected,
            f"Wrong CPU for {binary.name}")
    signature = subprocess.check_output(["codesign", "-dv", binary], stderr=subprocess.STDOUT)
    require(b"Signature=adhoc" in signature and b"Authority=" not in signature,
            f"Expected anonymous ad hoc signature for {binary.name}")
links = {framework / "Versions/Current": "B"}
for name in ("Sparkle", "Resources", "XPCServices", "Autoupdate", "Updater.app"):
    links[framework / name] = f"Versions/Current/{name}"
for item in app.rglob("*"):
    if item.is_symlink():
        require(item in links and os.readlink(item) == links[item] and item.exists(),
                f"Unexpected symlink {item.name}")
        continue
    require(not item.name.startswith(".")
            and item.suffix not in (".dylib", ".dSYM", ".mobileprovision", ".provisionprofile", ".p12", ".pem", ".key"),
            f"Unexpected bundle entry {item.name}")
    if item.is_file():
        data = item.read_bytes()
        for marker in (b"/Users/", b"/private/var/folders/", b"/home/runner/", b"/Volumes/",
                       b"-----BEGIN PRIVATE KEY-----", b"ghp_", b"github_pat_"):
            require(marker not in data, f"Unexpected local metadata in {item.name}")

with DSStore.open(str(volume / ".DS_Store"), "r") as db:
    left, right = db[app.name]["Iloc"], db[link.name]["Iloc"]
    require(left == (148, 161) and right == (492, 161), "Unexpected icon positions")
    view = db["."]["icvp"]
    require(view["iconSize"] == 128 and view["arrangeBy"] == "none", "Incorrect icon layout")
    require(view["backgroundType"] == 2 and view["backgroundImageAlias"], "Missing background alias")
    require(not db["."]["bwsp"]["ShowToolbar"], "Finder toolbar should be hidden")
    print(f"Verified ImageHarvester {sys.argv[2]} at {left} and /Applications at {right}")
