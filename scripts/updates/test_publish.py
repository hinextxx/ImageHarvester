"""Offline tests. No real disk mounts, credentials, signing or network requests."""

import base64
import json
import plistlib
import shutil
import tempfile
import unittest
import xml.etree.ElementTree as ET
from contextlib import nullcontext
from pathlib import Path
from unittest.mock import patch

import publish as p
from history import baselines


NS = {"s": p.SPARKLE}


class FeedTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.release = Path(temp.name) / "release"
        self.previous = Path(temp.name) / "previous"
        self.release.mkdir()
        self.previous.mkdir()
        for name, fake in [
            ("mounted", lambda image: nullcontext(image.with_suffix(".app"))),
            ("run", self.run_tool),
            ("sign_assets", self.make_feed),
        ]:
            mock = patch.object(p, name, fake)
            mock.start()
            self.addCleanup(mock.stop)

    def run_tool(self, tool, *args):
        if tool == "lipo":
            return args[1].read_bytes()
        if str(tool).endswith("BinaryDelta") and args[0] == "create":
            args[-1].write_bytes(b"patch")
        elif str(tool).endswith("BinaryDelta") and args[0] == "apply":
            self.assertEqual(args[-1].read_bytes(), b"patch")
            arch = args[1].stem.split("-")[-1]
            current = next(self.release.glob(f"*-{arch}.app"))
            shutil.copytree(current, args[2], symlinks=True)
            if getattr(self, "damage_patch", False):
                (args[2] / "Contents/extra.txt").write_text("unexpected resource")
        elif tool != "codesign":
            self.fail(f"Unexpected tool {tool}")

    @staticmethod
    def make_feed(tools, image, info, patches, feed, description):
        feed.write_bytes(p.appcast(image, info, patches, lambda asset: "test-signature", description))

    def fixture(self, patch_number, *, previous=False, arch="arm64", cpu=None, key=b"a", build=None):
        version = f"0.1.{patch_number}"
        folder = self.previous / version if previous else self.release
        image = folder / f"ImageHarvester-{version}-macOS-{arch}.dmg"
        contents = image.with_suffix(".app") / "Contents"
        (contents / "MacOS").mkdir(parents=True)
        executable = "ImageHarvesterNative" if patch_number <= 3 else "ImageHarvester"
        (contents / "MacOS" / executable).write_bytes((cpu or p.ARCHS[arch]).encode())
        info = {
            "CFBundleExecutable": executable,
            "CFBundleIdentifier": p.BUNDLE,
            "CFBundleVersion": str(build or patch_number + 1),
            "CFBundleShortVersionString": version,
            "LSMinimumSystemVersion": "14.0",
            "SUFeedURL": f"{p.RELEASES}/latest/download/appcast-{arch}.xml",
            "SUPublicEDKey": base64.b64encode(key * 32).decode(),
            "SUVerifyUpdateBeforeExtraction": True,
            "SURequireSignedFeed": True,
            "SURequireFeedBundleIdentifier": True,
        }
        (contents / "Info.plist").write_bytes(plistlib.dumps(info))
        image.write_bytes(b"disk image")
        return image

    def test_bootstrap_and_architecture(self):
        for arch in p.ARCHS:
            self.fixture(3, arch=arch)
        p.publish(Path("fake"), self.release, None)
        for arch in p.ARCHS:
            channel = ET.parse(self.release / f"appcast-{arch}.xml").find("channel")
            self.assertEqual(channel.findtext("s:bundleIdentifier", namespaces=NS), p.BUNDLE)
            item = channel.find("item")
            self.assertEqual(item.findtext("s:channel", namespaces=NS), arch)
            self.assertEqual(item.findtext("s:version", namespaces=NS), "4")
            self.assertEqual(item.findtext("s:shortVersionString", namespaces=NS), "0.1.3")
            self.assertIsNone(item.find("s:deltas", NS))
            url = f"{p.RELEASES}/download/v0.1.3/ImageHarvester-0.1.3-macOS-{arch}.dmg"
            self.assertEqual(item.find("enclosure").get("url"), url)

    def test_numbered_notes_match_in_both_feeds(self):
        for arch in p.ARCHS:
            self.fixture(4, arch=arch)
            self.fixture(3, arch=arch, previous=True)
        p.publish(Path("fake"), self.release, self.previous)
        changes = json.loads((p.NOTES / "0.1.4.json").read_text(encoding="utf-8"))
        for arch in p.ARCHS:
            item = ET.parse(self.release / f"appcast-{arch}.xml").find("channel/item")
            self.assertIsNotNone(item.find("s:deltas/enclosure", NS))
            self.assertEqual(len(item.findall("description")), 1)
            body = ET.fromstring(f"<body>{item.findtext('description')}</body>")
            self.assertEqual([li.text for li in body.findall("ol/li")],
                             [change["zh-Hans"] for change in changes])
            self.assertEqual([line.text for line in body.findall("ol/li/span")],
                             [change["en"] for change in changes])
            self.assertEqual(body.find("a").get("href"), f"{p.RELEASES}/tag/v0.1.4")

    def test_notes_are_plain_text_inside_numbered_items(self):
        changes = [{"en": "Images & <script>alert(1)</script>", "zh-Hans": "导入 <图片> & ZIP"}]
        with patch.object(p, "NOTES", self.release):
            (self.release / "0.1.5.json").write_text(json.dumps(changes))
            body = ET.fromstring(f"<body>{p.release_notes('0.1.5')}</body>")
            self.assertEqual(body.findtext("ol/li"), changes[0]["zh-Hans"])
            self.assertEqual(body.findtext("ol/li/span"), changes[0]["en"])
            self.assertIsNone(body.find(".//script"))

    def test_missing_or_incomplete_notes_fail_before_packaging(self):
        for arch in p.ARCHS:
            self.fixture(5, arch=arch)
        with patch.object(p, "NOTES", self.previous), patch.object(p, "mounted") as mount:
            with self.assertRaisesRegex(ValueError, "Missing release notes"):
                p.publish(Path("fake"), self.release, None, prepare_only=True)
            for value in ([], [{}], [{"en": "Fix"}], [{"en": "Fix", "zh-Hans": "   "}]):
                (self.previous / "0.1.5.json").write_text(json.dumps(value))
                with self.assertRaises(ValueError):
                    p.publish(Path("fake"), self.release, None)
            mount.assert_not_called()

    def test_last_three_by_version_with_full_fallback(self):
        for arch in p.ARCHS:
            self.fixture(12, arch=arch)
        for version in (2, 8, 9, 11, 10, 13):
            self.fixture(version, previous=True)
        self.fixture(11, previous=True, arch="amd64", key=b"b")
        with patch.object(p, "NOTES", self.previous):
            changes = [{"en": "Sample change", "zh-Hans": "示例更新"}]
            (self.previous / "0.1.12.json").write_text(json.dumps(changes))
            p.publish(Path("fake"), self.release, self.previous)
        item = ET.parse(self.release / "appcast-arm64.xml").find("channel/item")
        self.assertIsNotNone(item.find("enclosure"))
        enclosures = item.findall("s:deltas/enclosure", NS)
        self.assertEqual([node.get(f"{{{p.SPARKLE}}}deltaFrom") for node in enclosures],
                         ["12", "11", "10"])
        for node in enclosures:
            self.assertIn("/download/v0.1.12/", node.get("url"))
            self.assertTrue(node.get("url").endswith("-macOS-arm64.delta"))
            self.assertEqual(node.get(f"{{{p.SPARKLE}}}edSignature"), "test-signature")
        self.assertEqual(len(list(self.release.glob("*.delta"))), 3)
        self.assertIsNone(ET.parse(self.release / "appcast-amd64.xml").find("channel/item/s:deltas", NS))

    def test_ci_prepares_patches_without_feeds_or_keychain(self):
        for arch in p.ARCHS:
            self.fixture(4, arch=arch)
            self.fixture(3, arch=arch, previous=True)
        with patch.object(p, "sign_assets", side_effect=AssertionError("unexpected signing")):
            p.publish(Path("fake"), self.release, self.previous, prepare_only=True)
        self.assertEqual(len(list(self.release.glob("*.delta"))), 2)
        self.assertFalse(list(self.release.glob("*.xml")))
        p.publish(Path("fake"), self.release, self.previous)
        self.assertEqual(len(list(self.release.glob("*.xml"))), 2)

    def test_patch_with_wrong_resources_is_rejected_before_signing(self):
        for arch in p.ARCHS:
            self.fixture(4, arch=arch)
            self.fixture(3, previous=True, arch=arch)
        p.publish(Path("fake"), self.release, self.previous, prepare_only=True)
        self.damage_patch = True
        with self.assertRaisesRegex(ValueError, "Restored bundle differs"):
            p.publish(Path("fake"), self.release, self.previous)
        self.assertFalse(list(self.release.glob("*.xml")))

    def test_unexpected_artifacts_are_rejected(self):
        for arch in p.ARCHS:
            self.fixture(3, arch=arch)
        stale = self.release / "appcast-arm64.xml"
        stale.write_text("stale")
        with self.assertRaisesRegex(ValueError, "Unexpected feed"):
            p.publish(Path("fake"), self.release, None, prepare_only=True)
        (self.release / "extra.delta").symlink_to(stale)
        with self.assertRaisesRegex(ValueError, "Unexpected asset type"):
            p.publish(Path("fake"), self.release, None)

    def test_oversized_delta_is_omitted(self):
        self.fixture(4).write_bytes(b"tiny")
        self.fixture(4, arch="amd64")
        self.fixture(3, previous=True)
        p.publish(Path("fake"), self.release, self.previous)
        self.assertFalse(list(self.release.glob("*.delta")))

    def test_executable_name_is_checked_for_both_sides_of_the_rename(self):
        for number, expected, wrong in [(3, "ImageHarvesterNative", "ImageHarvester"),
                                        (4, "ImageHarvester", "ImageHarvesterNative")]:
            with self.subTest(version=number):
                image = self.fixture(number, previous=number == 3)
                app = image.with_suffix(".app")
                self.assertEqual(p.metadata(app, image)["CFBundleExecutable"], expected)
                path = app / "Contents/Info.plist"
                info = plistlib.loads(path.read_bytes())
                info["CFBundleExecutable"] = wrong
                path.write_bytes(plistlib.dumps(info))
                with self.assertRaisesRegex(ValueError, "Unexpected executable"):
                    p.metadata(app, image)

    def test_wrong_architecture_is_rejected(self):
        self.fixture(3, cpu="x86_64")
        self.fixture(3, arch="amd64")
        with self.assertRaisesRegex(ValueError, "Wrong CPU"):
            p.publish(Path("fake"), self.release, None)
        self.assertFalse(list(self.release.glob("*.xml")))

    def test_repeated_build_is_rejected(self):
        self.fixture(4, build=4)
        self.fixture(4, arch="amd64", build=4)
        self.fixture(3, previous=True)
        with self.assertRaisesRegex(ValueError, "newer, unique build"):
            p.publish(Path("fake"), self.release, self.previous)

    def test_only_stable_earlier_github_releases_with_digest(self):
        def release(patch, draft=False, prerelease=False):
            return {
                "tag_name": f"v0.1.{patch}", "draft": draft, "prerelease": prerelease,
                "assets": [{"name": f"ImageHarvester-0.1.{patch}-macOS-arm64.dmg",
                            "digest": "sha256:" + "a" * 64}],
            }
        releases = [release(i) for i in (2, 3, 4, 5, 6, 9, 10)]
        releases += [release(7, draft=True), release(8, prerelease=True)]
        found = list(baselines(releases, (0, 1, 9)))
        self.assertEqual([name for name, _, _ in found],
                         [f"ImageHarvester-0.1.{i}-macOS-arm64.dmg" for i in (6, 5, 4)])
        self.assertTrue(all(url.startswith(p.RELEASES + "/download/") for _, url, _ in found))
        releases[3]["assets"][0]["digest"] = None
        with self.assertRaisesRegex(ValueError, "Missing SHA-256"):
            list(baselines(releases, (0, 1, 9)))


if __name__ == "__main__":
    unittest.main()
