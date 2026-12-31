"""Make per-architecture Sparkle feeds from final, versioned GitHub release DMGs."""

import argparse
import base64
import hashlib
import json
import os
import plistlib
import re
import shutil
import subprocess
import tempfile
import xml.etree.ElementTree as ET
from contextlib import contextmanager
from html import escape
from pathlib import Path


RELEASES = "https://github.com/hinextxx/ImageHarvester/releases"
BUNDLE = "com.imageharvester.native"
ARCHS = {"arm64": "arm64", "amd64": "x86_64"}
IMAGE = re.compile(r"ImageHarvester-(\d+\.\d+\.\d+)-macOS-(arm64|amd64)\.dmg")
NOTES = Path(__file__).with_name("notes")
SPARKLE = "http://www.andymatuschak.org/xml-namespaces/sparkle"


def require(condition, message):
    if not condition:
        raise ValueError(message)


def versions(directory):
    images = {}
    for path in directory.rglob("*.dmg"):
        match = IMAGE.fullmatch(path.name)
        if not match:
            continue
        version, arch = match.groups()
        require(not path.is_symlink() and path.is_file(), f"Expected a DMG file: {path.name}")
        group = images.setdefault(tuple(map(int, version.split("."))), {})
        require(arch not in group, f"Duplicate DMG: {path.name}")
        group[arch] = path
    return images


def run(*args):
    return subprocess.check_output(args)


@contextmanager
def mounted(image):
    attached = run("hdiutil", "attach", "-readonly", "-nobrowse", "-noautoopen", "-plist", image)
    entities = plistlib.loads(attached)["system-entities"]
    mount = next(Path(entry["mount-point"]) for entry in entities if "mount-point" in entry)
    try:
        app = mount / "ImageHarvester.app"
        require(app.is_dir() and not app.is_symlink(), f"Missing app in {image.name}")
        run("codesign", "--verify", "--deep", "--strict", app)
        yield app
    finally:
        run("hdiutil", "detach", mount)


def metadata(app, image):
    version, arch = IMAGE.fullmatch(image.name).groups()
    info = plistlib.loads((app / "Contents/Info.plist").read_bytes())
    require(info["CFBundleIdentifier"] == BUNDLE, "Unexpected bundle identifier")
    require(info["CFBundleShortVersionString"] == version, f"Wrong version in {image.name}")
    require(info["SUFeedURL"] == f"{RELEASES}/latest/download/appcast-{arch}.xml",
            f"Wrong feed in {image.name}")
    require(all(info[name] is True for name in ("SUVerifyUpdateBeforeExtraction",
            "SURequireSignedFeed", "SURequireFeedBundleIdentifier")), "Missing Sparkle protections")
    require(len(base64.b64decode(info["SUPublicEDKey"], validate=True)) == 32, "Missing public key")
    # The first updater release used the old product name inside the same .app.
    executable = "ImageHarvesterNative" if version == "0.1.3" else "ImageHarvester"
    require(info["CFBundleExecutable"] == executable, f"Unexpected executable in {image.name}")
    binary = app / "Contents/MacOS" / executable
    require(run("lipo", "-archs", binary).decode().strip() == ARCHS[arch], f"Wrong CPU in {image.name}")
    return info


def bundle_contents(app):
    """Compare the restored app, including nested code, resources and symlink targets."""
    contents = {}
    for path in app.rglob("*"):
        name = path.relative_to(app)
        if path.is_symlink():
            contents[name] = ("link", os.readlink(path))
        elif path.is_dir():
            contents[name] = ("directory",)
        else:
            require(path.is_file(), f"Unexpected file type at {name}")
            contents[name] = ("file", path.stat().st_mode & 0o111, hashlib.sha256(path.read_bytes()).digest())
    return contents


def delta(tool, before, after, output, full_size, prepared=None):
    # Sparkle 2.11 reads format 4. Test the actual patch before signing it.
    if prepared is not None and prepared.exists():
        require(not prepared.is_symlink() and prepared.is_file(), "Unexpected patch type")
        shutil.copyfile(prepared, output)
    else:
        run(tool, "create", "--version", "4", before, after, output)
    if output.stat().st_size >= full_size:
        output.unlink()
        return False
    with tempfile.TemporaryDirectory(dir=output.parent) as scratch:
        patched = Path(scratch) / "ImageHarvester.app"
        run(tool, "apply", before, patched, output)
        run("codesign", "--verify", "--deep", "--strict", patched)
        require(bundle_contents(after) == bundle_contents(patched), "Restored bundle differs from release")
    return True


def release_notes(version):
    path = NOTES / f"{version}.json"
    require(path.is_file(), f"Missing release notes: {path.name}")
    changes = json.loads(path.read_text(encoding="utf-8"))
    require(isinstance(changes, list) and changes, f"Expected a list of changes in {path.name}")

    # Older hosts only declare English, so Sparkle would hide a separate Chinese description.
    items = []
    for change in changes:
        require(isinstance(change, dict) and change.keys() == {"en", "zh-Hans"}
                and all(isinstance(text, str) and text.strip() for text in change.values()),
                f"Each change needs English and Simplified Chinese text in {path.name}")
        zh = escape(change["zh-Hans"].strip())
        en = escape(change["en"].strip())
        items.append(f'<li lang="zh-Hans">{zh}<span lang="en">{en}</span></li>')

    return (
        "<style>:root{color-scheme:light dark}body{font:13px/1.5 -apple-system}"
        "ol{margin:0 0 10px;padding-inline-start:1.8em}li+li{margin-top:9px}"
        "span{display:block;font-size:12px;opacity:.8}a{margin-inline-start:1.8em}</style>"
        f"<ol>{''.join(items)}</ol>"
        f'<a href="{RELEASES}/tag/v{version}">在 GitHub 查看完整说明 · View release on GitHub</a>'
    )


def appcast(image, info, patches, sign, description):
    version, arch = IMAGE.fullmatch(image.name).groups()
    tag = f"{RELEASES}/tag/v{version}"
    root = ET.Element("rss", {"version": "2.0", "xmlns:sparkle": SPARKLE})
    channel = ET.SubElement(root, "channel")
    ET.SubElement(channel, "title").text = "ImageHarvester"
    ET.SubElement(channel, "link").text = RELEASES
    ET.SubElement(channel, "sparkle:bundleIdentifier").text = BUNDLE
    item = ET.SubElement(channel, "item")
    ET.SubElement(item, "title").text = f"ImageHarvester {version}"
    ET.SubElement(item, "link").text = tag
    ET.SubElement(item, "description").text = description
    ET.SubElement(item, "sparkle:channel").text = arch
    ET.SubElement(item, "sparkle:version").text = info["CFBundleVersion"]
    ET.SubElement(item, "sparkle:shortVersionString").text = version
    ET.SubElement(item, "sparkle:minimumSystemVersion").text = info["LSMinimumSystemVersion"]

    def enclose(parent, asset, extra):
        ET.SubElement(parent, "enclosure", {
            "url": f"{RELEASES}/download/v{version}/{asset.name}",
            "type": "application/octet-stream",
            "length": str(asset.stat().st_size),
            "sparkle:edSignature": sign(asset),
            **extra,
        })

    enclose(item, image, {})
    if patches:
        deltas = ET.SubElement(item, "sparkle:deltas")
        for build, asset in patches.items():
            enclose(deltas, asset, {"sparkle:deltaFrom": build})
    ET.indent(root)
    return ET.tostring(root, encoding="utf-8", xml_declaration=True) + b"\n"


def sign_assets(tools, image, info, patches, feed, description):
    command = [tools / "sign_update", "--account", "ImageHarvester"]

    def invoke(*args):
        result = subprocess.run([*command, *args], capture_output=True)
        require(result.returncode == 0, "Sparkle signing or verification failed")
        return result.stdout.strip().decode()

    verify = ["xcrun", "swift", "-module-cache-path",
              Path(os.environ["IMAGE_HARVESTER_WORK_ROOT"]) / "native/cache/swift",
              Path(__file__).with_name("verify.swift"), info["SUPublicEDKey"]]

    def sign(asset):
        signature = invoke("-p", asset)
        require(len(base64.b64decode(signature, validate=True)) == 64, "Invalid signature")
        verify.extend([asset, signature])
        return signature

    feed.write_bytes(appcast(image, info, patches, sign, description))
    run(*verify)
    invoke("-p", feed)
    invoke("--verify", feed)


def publish(tools, release, previous, prepare_only=False):
    permitted_feeds = set() if prepare_only else {f"appcast-{arch}.xml" for arch in ARCHS}
    for asset in release.iterdir():
        if asset.suffix in (".delta", ".xml", ".dmg") or asset.name == "SHA256SUMS":
            require(asset.is_file() and not asset.is_symlink(), f"Unexpected asset type: {asset.name}")
        if asset.suffix == ".xml":
            require(asset.name in permitted_feeds, "Unexpected feed in release directory")
        if asset.suffix == ".dmg":
            require(IMAGE.fullmatch(asset.name), f"Unexpected DMG: {asset.name}")
    current = versions(release)
    require(len(current) == 1, "Expected one version in --release")
    number, images = next(iter(current.items()))
    require(number >= (0, 1, 3) and images.keys() == ARCHS.keys(), "Expected both update DMGs")
    require(all(path.parent == release for path in images.values()), "Unexpected nested DMG")
    description = release_notes(".".join(map(str, number)))
    if previous is not None:
        require(previous.is_dir(), "Previous releases directory does not exist")
    history = versions(previous) if previous else {}
    eligible = [v for v in sorted(history, reverse=True) if (0, 1, 3) <= v < number]
    identity = None
    with tempfile.TemporaryDirectory(dir=release) as directory:
        stage = Path(directory)
        for arch, image in images.items():
            patches = {}
            with mounted(image) as after:
                info = metadata(after, image)
                build = info["CFBundleVersion"]
                require(int(build) > 0, "Invalid build number")
                expected = (build, info["SUPublicEDKey"], info["LSMinimumSystemVersion"])
                require(identity in (None, expected), "Release DMGs have different builds, keys or targets")
                identity = expected
                for old in [v for v in eligible if arch in history[v]][:3]:
                    source = history[old][arch]
                    with mounted(source) as before:
                        baseline = metadata(before, source)
                        if baseline["SUPublicEDKey"] != info["SUPublicEDKey"]:
                            continue
                        old_build = baseline["CFBundleVersion"]
                        require(0 < int(old_build) < int(build) and old_build not in patches,
                                "Each update needs a newer, unique build number")
                        old_version = baseline["CFBundleShortVersionString"]
                        version = info["CFBundleShortVersionString"]
                        patch = stage / f"ImageHarvester-{old_version}-{version}-macOS-{arch}.delta"
                        if delta(tools / "BinaryDelta", before, after, patch,
                                 image.stat().st_size, prepared=release / patch.name):
                            patches[old_build] = patch
            if not prepare_only:
                sign_assets(tools, image, info, patches, stage / f"appcast-{arch}.xml", description)
            print(f"{arch}: build {build} with {len(patches)} verified deltas")

        for existing in release.glob("*.delta"):
            require((stage / existing.name).is_file(), "Stale delta in release directory")
        for asset in stage.iterdir():
            asset.replace(release / asset.name)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--tools", type=Path, required=True, help="Sparkle bin directory")
    parser.add_argument("--release", type=Path, required=True, help="Current version's DMGs and output")
    parser.add_argument("--previous", type=Path, help="Earlier, verified release DMGs")
    parser.add_argument("--prepare-only", action="store_true", help="Verify patches without signing")
    args = parser.parse_args()
    release = args.release.resolve()
    publish(args.tools.resolve(), release, args.previous, args.prepare_only)
    assets = sorted(p for p in release.iterdir() if p.suffix in (".dmg", ".delta"))
    # Keep SHA256SUMS limited to versioned files. Appcast names are shared by all versions.
    lines = [f"{hashlib.sha256(p.read_bytes()).hexdigest()}  {p.name}\n" for p in assets]
    (release / "SHA256SUMS").write_text("".join(lines))


if __name__ == "__main__":
    main()
