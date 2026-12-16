"""Finder layout for the read-only ImageHarvester volume."""

from pathlib import Path

app = Path(defines["app"])
format = "UDZO"
filesystem = "HFS+"
files = [(str(app), "ImageHarvester.app")]
symlinks = {"Applications": "/Applications"}
icon = str(app / "Contents/Resources/AppIcon.icns")
background = defines["background"]
window_rect = ((180, 160), (640, 332))
default_view = "icon-view"
icon_size = 128
text_size = 14
icon_locations = {"ImageHarvester.app": (148, 161), "Applications": (492, 161)}
show_icon_preview = True
