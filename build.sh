#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only OR GPL-3.0-or-later
# Build upstream MPV and its required libraries for EFI64-DOS's Linux ELF ABI.
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
work=${EFI64DOS_MPV_BUILD_DIR:-/private/tmp/efi64dos-mpv-port}
build_type=${EFI64DOS_MPV_BUILD_TYPE:-debugoptimized}
case "$build_type" in debug|debugoptimized|release) ;; *) echo "Invalid EFI64DOS_MPV_BUILD_TYPE" >&2; exit 1;; esac
stage="$work/stage"
meson="$root/meson/upstream/meson.py"
export EFI64DOS_LINUX_RUNTIME=${EFI64DOS_LINUX_RUNTIME:-"$root/cmake-build-debug/linux-ports/linuxmusl"}
export PKG_CONFIG_LIBDIR="$stage/lib/pkgconfig"
unset PKG_CONFIG_PATH
export PYTHONPATH="$root/jinja2/upstream/src:$root/markupsafe/upstream/src${PYTHONPATH:+:$PYTHONPATH}"
for source in mpv ffmpeg freetype fribidi harfbuzz libass libplacebo meson fast_float vulkan-headers jinja2 markupsafe expat fontconfig google-fonts; do
    test -d "$root/$source/upstream" || { echo "Missing $root/$source/upstream" >&2; exit 1; }
done
test -f "$EFI64DOS_LINUX_RUNTIME/lib/libc.a" || { echo "Build the Linux musl runtime first" >&2; exit 1; }
test -f "$root/cmake-build-debug/gnu/gcc/runtime/stage/usr/include/c++/bits/c++config.h" || {
    echo "Build the guest GCC C++ headers first" >&2; exit 1;
}

if ! command -v ninja >/dev/null 2>&1; then
    export PATH="/Applications/CLion.app/Contents/bin/ninja/mac/aarch64:$PATH"
fi
command -v ninja >/dev/null 2>&1 || { echo "Ninja is required" >&2; exit 1; }
mkdir -p "$work" "$stage/lib/pkgconfig"
cross="$work/efi64dos-linux.cross"
cat > "$cross" <<EOF
[binaries]
c = '$root/mpv/tools/linux-cc'
cpp = '$root/mpv/tools/linux-cxx'
ar = '/opt/homebrew/opt/llvm/bin/llvm-ar'
ranlib = '/opt/homebrew/opt/llvm/bin/llvm-ranlib'
pkg-config = '$(command -v pkg-config)'

[properties]
needs_exe_wrapper = true

[host_machine]
system = 'linux'
cpu_family = 'x86_64'
cpu = 'x86_64'
endian = 'little'
EOF

build_meson() {
    name=$1
    shift
    output="$work/$name-build"
    if [ ! -f "$output/build.ninja" ]; then
        python3 "$meson" setup "$output" "$root/$name/upstream" \
            --cross-file "$cross" --prefix "$stage" --libdir lib \
            -Ddefault_library=static -Dbuildtype="$build_type" "$@"
    else
        python3 "$meson" setup --reconfigure "$output" "$root/$name/upstream" \
            --cross-file "$cross" --prefix "$stage" --libdir lib \
            -Ddefault_library=static -Dbuildtype="$build_type" "$@"
    fi
    python3 "$meson" compile -C "$output" -j4
    python3 "$meson" install -C "$output"
}

# FFmpeg's configure cannot use a source path containing spaces, so stage an
# APFS copy under the build directory. The original upstream tree is intact.
if [ ! -f "$work/ffmpeg-src/configure" ]; then
    cp -cR "$root/ffmpeg/upstream" "$work/ffmpeg-src"
fi
mkdir -p "$work/ffmpeg-build"
ln -sfn "$root/mpv/tools/linux-cc" "$work/linux-cc"
if [ ! -f "$work/ffmpeg-build/ffbuild/config.mak" ]; then
    ffmpeg_debug=--enable-debug
    [ "$build_type" != release ] || ffmpeg_debug=--disable-debug
    (cd "$work/ffmpeg-build" && "$work/ffmpeg-src/configure" \
        --enable-cross-compile --arch=x86_64 --target-os=linux \
        --cc="$work/linux-cc" --ld="$work/linux-cc" \
        --ar=/opt/homebrew/opt/llvm/bin/llvm-ar \
        --ranlib=/opt/homebrew/opt/llvm/bin/llvm-ranlib \
        --pkg-config=/bin/false --enable-gpl --enable-version3 \
        --disable-shared --enable-static --disable-stripping "$ffmpeg_debug" --prefix="$stage")
fi
make -C "$work/ffmpeg-build" -j4
make -C "$work/ffmpeg-build" install-libs install-headers

build_meson freetype -Dzlib=internal -Dharfbuzz=disabled -Dpng=disabled \
    -Dbrotli=disabled -Dbzip2=disabled -Dtests=disabled
build_meson fribidi -Ddocs=false -Dbin=false -Dtests=false
build_meson harfbuzz -Dglib=disabled -Dgobject=disabled -Dcairo=disabled \
    -Dfreetype=enabled -Dtests=disabled -Dutilities=disabled -Ddocs=disabled \
    -Dintrospection=disabled -Dsubset=disabled -Draster=disabled \
    -Dgpu=disabled -Dvector=disabled

# The on-screen display needs an actual font provider.  Keep Fontconfig's
# runtime paths at /etc and /usr; stage its headers and archive for linking.
if [ ! -f "$work/expat-build/build.ninja" ]; then
    cmake -S "$root/expat/upstream/expat" -B "$work/expat-build" -G Ninja \
        -DCMAKE_SYSTEM_NAME=Linux -DCMAKE_SYSTEM_PROCESSOR=x86_64 \
        -DCMAKE_C_COMPILER="$root/mpv/tools/linux-cc" \
        -DCMAKE_AR=/opt/homebrew/opt/llvm/bin/llvm-ar \
        -DCMAKE_RANLIB=/opt/homebrew/opt/llvm/bin/llvm-ranlib \
        -DCMAKE_TRY_COMPILE_TARGET_TYPE=STATIC_LIBRARY \
        -DCMAKE_BUILD_TYPE="$build_type" \
        -DEXPAT_SHARED_LIBS=OFF -DEXPAT_BUILD_TOOLS=OFF \
        -DEXPAT_BUILD_TESTS=OFF -DEXPAT_BUILD_EXAMPLES=OFF \
        -DCMAKE_INSTALL_PREFIX="$stage"
fi
cmake --build "$work/expat-build" -j4
cmake --install "$work/expat-build"
if [ ! -f "$work/fontconfig-build/build.ninja" ]; then
    python3 "$meson" setup "$work/fontconfig-build" "$root/fontconfig/upstream" \
        --cross-file "$cross" --prefix /usr --sysconfdir /etc \
        --localstatedir /var --libdir lib64 -Ddefault_library=static \
        -Dbuildtype="$build_type" \
        -Ddoc=disabled -Dnls=disabled -Dtests=disabled -Dtools=disabled \
        -Dcache-build=disabled -Dwoff=disabled -Dwoff2=disabled \
        -Dxml-backend=expat -Ddefault-fonts-dirs=/usr/share/fonts \
        -Dadditional-fonts-dirs=no -Dcache-dir=/var/cache/fontconfig
fi
python3 "$meson" compile -C "$work/fontconfig-build" -j4
DESTDIR="$work/fontconfig-dest" python3 "$meson" install -C "$work/fontconfig-build"
mkdir -p "$stage/include/fontconfig" "$stage/share/fonts" \
    "$stage/share/licenses/noto-sans" "$stage/lib/pkgconfig" \
    "$work/guest-root/etc/fonts" "$work/guest-root/usr/share/fonts" \
    "$work/guest-root/usr/share/licenses/noto-sans"
cp "$work/fontconfig-dest/usr/include/fontconfig/"*.h "$stage/include/fontconfig/"
cp "$work/fontconfig-dest/usr/lib64/libfontconfig.a" "$stage/lib/"
sed -e "s@^prefix=/usr\$@prefix=$stage@" \
    -e 's@^libdir=${prefix}/lib64$@libdir=${prefix}/lib@' \
    "$work/fontconfig-dest/usr/lib64/pkgconfig/fontconfig.pc" \
    > "$stage/lib/pkgconfig/fontconfig.pc"
cp "$root/google-fonts/upstream/ofl/notosans/NotoSans[wdth,wght].ttf" \
    "$stage/share/fonts/NotoSans.ttf"
cp "$root/google-fonts/upstream/ofl/notosans/OFL.txt" \
    "$stage/share/licenses/noto-sans/OFL.txt"
cp "$work/fontconfig-dest/etc/fonts/fonts.conf" "$work/guest-root/etc/fonts/"
cp "$stage/share/fonts/NotoSans.ttf" "$work/guest-root/usr/share/fonts/"
cp "$stage/share/licenses/noto-sans/OFL.txt" \
    "$work/guest-root/usr/share/licenses/noto-sans/"

build_meson libass -Dfontconfig=enabled -Drequire-system-font-provider=true \
    -Dtest=disabled -Dcompare=disabled -Dprofile=disabled \
    -Dfuzz=disabled -Dcheckasm=disabled

if git -C "$root/libplacebo/upstream" apply --reverse --check "$root/mpv/patches/libplacebo-fast-float.patch" >/dev/null 2>&1; then
    :
else
    git -C "$root/libplacebo/upstream" apply "$root/mpv/patches/libplacebo-fast-float.patch"
fi
ln -sfn "$root/vulkan-headers/upstream" "$work/vulkan-headers"
ln -sfn "$root/fast_float/upstream" "$work/fast_float"
build_meson libplacebo -Ddemos=false -Dtests=false -Dvulkan=disabled \
    -Dopengl=disabled -Dglslang=disabled -Dshaderc=disabled -Dlcms=disabled \
    -Dunwind=disabled "-Dc_args=-I$work/vulkan-headers/include" \
    "-Dcpp_args=-fno-exceptions -fno-rtti -DHAS_STD_TO_CHARS_FP=0 -DHAS_STD_FROM_CHARS_FP=0 -I$work/fast_float/include"
ln -sfn "$root/shared/include" "$work/sdk-headers"
if git -C "$root/mpv/upstream" apply --reverse --check "$root/mpv/patches/mpv-edos.patch" >/dev/null 2>&1; then
    :
else
    git -C "$root/mpv/upstream" apply "$root/mpv/patches/mpv-edos.patch"
fi
cp "$root/mpv/port/vo_edos.c" "$root/mpv/upstream/video/out/vo_edos.c"
# Meson caches pkg-config dependencies.  A previous build made before
# Fontconfig was enabled in libass cannot acquire those archives by a normal
# reconfigure, so regenerate that scratch build once.
if [ -f "$work/mpv-build/build.ninja" ] &&
   ! grep -q "$stage/lib/libfontconfig.a" "$work/mpv-build/build.ninja"; then
    rm -rf "$work/mpv-build"
fi
build_meson mpv -Dlibmpv=true -Dcplayer=true \
    "-Dc_args=-I$work/sdk-headers"
echo "MPV: $work/mpv-build/mpv"
echo "Guest font files: $work/guest-root"
