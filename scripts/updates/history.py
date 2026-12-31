"""Fetch the exact public DMGs for up to three eligible releases per CPU."""

import hashlib
import json
import re
import sys
import urllib.request
from pathlib import Path

from publish import ARCHS, RELEASES, require, versions


def baselines(releases, current):
    candidates = []
    for release in releases:
        match = re.fullmatch(r"v(\d+\.\d+\.\d+)", release["tag_name"])
        if not match or release["draft"] or release["prerelease"]:
            continue
        number = tuple(map(int, match[1].split(".")))
        if (0, 1, 3) <= number < current:
            candidates.append((number, match[1], release["assets"]))
    for arch in ARCHS:
        count = 0
        for _, version, assets in sorted(candidates, reverse=True):
            name = f"ImageHarvester-{version}-macOS-{arch}.dmg"
            asset = next((asset for asset in assets if asset["name"] == name), None)
            if not asset:
                continue
            digest = asset.get("digest") or ""
            require(re.fullmatch("sha256:[0-9a-f]{64}", digest), f"Missing SHA-256 for {name}")
            yield name, f"{RELEASES}/download/v{version}/{name}", digest
            count += 1
            if count == 3:
                break


def fetch(release, directory):
    current = versions(release)
    require(len(current) == 1, "Expected exactly one version of the new release")
    number = next(iter(current))
    directory.mkdir(parents=True, exist_ok=True)
    require(not any(directory.iterdir()), "Use an empty history directory")
    if number == (0, 1, 3):
        return
    api = "https://api.github.com/repos/hinextxx/ImageHarvester/releases?per_page=100"
    with urllib.request.urlopen(api, timeout=30) as response:
        releases = json.load(response)
    for name, url, digest in baselines(releases, number):
        print(f"Checking {name}")
        sha = hashlib.sha256()
        tmp = directory / (name + ".partial")
        with urllib.request.urlopen(url, timeout=90) as source, tmp.open("xb") as target:
            while chunk := source.read(1024 * 1024):
                sha.update(chunk)
                target.write(chunk)
        require("sha256:" + sha.hexdigest() == digest, f"Digest mismatch for {name}")
        tmp.rename(directory / name)


if __name__ == "__main__":
    fetch(Path(sys.argv[1]), Path(sys.argv[2]))
