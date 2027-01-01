# MPV for EFI64-DOS

`build.sh` cross-builds upstream MPV 0.42 for EFI64-DOS's Linux x86-64 ELF
personality, using the guest musl runtime. It builds unstripped static PIE
`mpv`, static `libmpv`, and their FFmpeg, libass, libplacebo, HarfBuzz,
FreeType, FriBidi, Fontconfig and Expat dependencies. The build uses the upstream source trees
under the sibling `/<name>/upstream` directories. Build-time Jinja2,
MarkupSafe, fast_float, Vulkan-Headers and Google Fonts trees follow that layout too.

Run from the workspace after building the Linux musl runtime and guest GCC
C++ headers:

```sh
./mpv/build.sh
```

The output is `/private/tmp/efi64dos-mpv-port/mpv-build/mpv` by default.
The same build directory contains `guest-root/etc/fonts/fonts.conf`,
`guest-root/usr/share/fonts/NotoSans.ttf`, and the font's OFL license. Install
these files at their matching guest paths with MPV so subtitles and the
on-screen display can find a font. The font is from Google Fonts' Noto Sans
source tree and is licensed under the SIL Open Font License 1.1.
Set `EFI64DOS_MPV_BUILD_DIR` to change the scratch build directory. The
script copies FFmpeg's source into a path without spaces because FFmpeg's
out-of-tree configure cannot use a path containing spaces. It applies the
small libplacebo floating-point parser patch and adds the EFI64-DOS
framebuffer video output (`--vo=edos`). These changes leave existing MPV
options and CLI behavior intact.

QEMU validation on disposable disks confirmed `mpv --version`, decoding a
PPM image with `--vo=null`, and displaying it with `--vo=edos`, all with exit
status 0. A further QEMU run with Fontconfig and Noto Sans showed the OSD
over the video frame, with no font or rendering errors. Screen captures
confirmed framebuffer output and restoration of the terminal after playback.
An unstripped FFmpeg binary also generated a
PPM frame in the guest. The current bootloader is
needed for these large development binaries: an older installed bootloader
provided only a 128 MiB kernel heap and OOM-killed the test process, while
the current bootloader provided a 2 GiB heap.

The native video output uses `/dev/fb0`, with software color conversion and
letterboxing. It is selected before MPV's null output when no GPU output is
available. This machine has no usable OpenGL/Vulkan driver or native
audio output yet, so hardware video acceleration and sound cannot be used.
MPV's other video outputs and options remain in the source. Upstream license
texts are in `upstream/`; libraries carry their own licenses in their source
trees. MPV is not part of the default system image.

For the optional epkg package, build with
`EFI64DOS_MPV_BUILD_TYPE=release EFI64DOS_MPV_BUILD_DIR=/private/tmp/efi64dos-mpv-release ./mpv/build.sh`.
Release mode omits compiler debug information but does not strip the linked
program or disable MPV options. `tools/package.py` stages the executable,
Fontconfig configuration, Noto Sans and license notices into one ustar archive.
Publish that archive on the `packages/mpv-0.42` branch and pin its commit and
digest in both `system/packages.json` and `epkg/index.txt`. Setup downloads
the same epkg archive only when MPV is selected; the installer ISO contains
no MPV binary. `tools/source_archive.py` exports matching upstream source,
patches and build scripts for the published binary package. The
[package archive](https://github.com/EFI64-DOS/mpv/tree/packages/mpv-0.42)
and [complete corresponding source archive](https://github.com/EFI64-DOS/mpv/tree/sources/mpv-0.42)
are pinned on separate branches so recursive source checkouts stay small.
