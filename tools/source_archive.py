#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only OR GPL-3.0-or-later
"""Export matching, patchable source trees for a binary MPV package."""
from pathlib import Path
import argparse
import shutil
import subprocess
import tarfile
import tempfile

workspace = Path(__file__).resolve().parents[2]
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("output", type=Path)
args = parser.parse_args()
names = (
    "mpv mpv-upstream ffmpeg libass libplacebo freetype fribidi harfbuzz fontconfig "
    "expat meson fast_float vulkan-headers jinja2 markupsafe"
).split()
with tempfile.TemporaryDirectory(prefix="mpv-source-") as tmp:
    root = Path(tmp) / "mpv-source-0.42.0"
    root.mkdir()
    manifest = []
    for name in names:
        repo = workspace / ("mpv/upstream" if name == "mpv-upstream" else name)
        if name not in ("mpv", "mpv-upstream"):
            repo /= "upstream"
        revision = subprocess.check_output(["git", "-C", str(repo), "rev-parse", "HEAD"], text=True).strip()
        manifest.append(f"{name} {revision}")
        dest = root / ("mpv/upstream" if name == "mpv-upstream" else name)
        dest.mkdir()
        archive = subprocess.check_output(["git", "-C", str(repo), "archive", "HEAD"])
        subprocess.run(["tar", "-xf", "-", "-C", str(dest)], input=archive, check=True)
    fonts = workspace / "google-fonts/upstream/ofl/notosans"
    target = root / "google-fonts/ofl/notosans"
    target.mkdir(parents=True)
    for path in fonts.iterdir():
        if path.is_file():
            shutil.copyfile(path, target / path.name)
    manifest.append("google-fonts " + subprocess.check_output(
        ["git", "-C", str(workspace / "google-fonts/upstream"), "rev-parse", "HEAD"], text=True).strip())
    (root / "SOURCES.txt").write_text("\n".join(manifest) + "\n")
    with tarfile.open(args.output, "w:xz", preset=9) as tar:
        tar.add(root, arcname=root.name)
