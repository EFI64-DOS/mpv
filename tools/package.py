#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only OR GPL-3.0-or-later
"""Stage the complete MPV epkg payload and print its index row."""
from pathlib import Path
import argparse
import shutil
import subprocess

workspace = Path(__file__).resolve().parents[2]
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("build", type=Path, help="EFI64DOS_MPV_BUILD_DIR")
parser.add_argument("output", type=Path)
parser.add_argument("url", help="immutable HTTPS URL of the published archive")
args = parser.parse_args()
stage = args.output.parent / "mpv-package-stage"
if stage.exists():
    shutil.rmtree(stage)

def put(source, dest, executable=False):
    target = stage / dest
    target.parent.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(source, target)
    target.chmod(0o755 if executable else 0o644)

put(args.build / "mpv-build/mpv", "usr/bin/MPV.EXE", True)
put(args.build / "guest-root/etc/fonts/fonts.conf", "etc/fonts/fonts.conf")
put(args.build / "guest-root/usr/share/fonts/NotoSans.ttf",
    "usr/share/fonts/NotoSans.ttf")
put(args.build / "guest-root/usr/share/licenses/noto-sans/OFL.txt",
    "usr/share/licenses/noto-sans/OFL.txt")

notices = [
    "mpv/upstream/Copyright", "mpv/upstream/LICENSE.GPL",
    "ffmpeg/upstream/LICENSE.md", "ffmpeg/upstream/COPYING.GPLv3",
    "libass/upstream/COPYING", "libplacebo/upstream/LICENSE",
    "freetype/upstream/LICENSE.TXT", "fribidi/upstream/COPYING",
    "harfbuzz/upstream/COPYING", "harfbuzz/upstream/COPYING.unicode",
    "fontconfig/upstream/COPYING", "expat/upstream/COPYING",
]
notice = stage / "usr/share/licenses/mpv/COPYING"
notice.parent.mkdir(parents=True, exist_ok=True)
with notice.open("wb") as out:
    for name in notices:
        out.write(("\n\n===== " + name + " =====\n").encode())
        out.write((workspace / name).read_bytes())
        out.write(b"\n")
notice.chmod(0o644)

subprocess.run([
    "python3", str(workspace / "epkg/tools/makepkg.py"), "mpv", "0.42.0",
    str(stage), str(args.output), args.url,
], check=True)
