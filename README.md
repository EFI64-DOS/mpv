# MPV for EFI64-DOS

`build.sh` cross-builds upstream MPV 0.42 for EFI64-DOS's Linux x86-64 ELF
personality, using the guest musl runtime. It builds unstripped static PIE
`mpv`, static `libmpv`, and their FFmpeg, libass, libplacebo, HarfBuzz,
FreeType and FriBidi dependencies. The build uses the upstream source trees
under the sibling `/<name>/upstream` directories. Build-time Jinja2,
MarkupSafe, fast_float and Vulkan-Headers trees follow that layout too.

Run from the workspace after building the Linux musl runtime and guest GCC
C++ headers:

```sh
./mpv/build.sh
```

The output is `/private/tmp/efi64dos-mpv-port/mpv-build/mpv` by default.
Set `EFI64DOS_MPV_BUILD_DIR` to change the scratch build directory. The
script copies FFmpeg's source into a path without spaces because FFmpeg's
out-of-tree configure cannot use a path containing spaces. It applies the
small libplacebo floating-point parser patch and adds the EFI64-DOS
framebuffer video output (`--vo=edos`). These changes leave existing MPV
options and CLI behavior intact.

QEMU validation on disposable disks confirmed `mpv --version`, decoding a
PPM image with `--vo=null`, and displaying it with `--vo=edos`, all with exit
status 0. Screen captures confirmed framebuffer output and restoration of
the terminal after playback. An unstripped FFmpeg binary also generated a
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
