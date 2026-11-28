#!/bin/bash
# Turns the MacPorts wine-cx install into a Decanter runtime:
#   wine/   bin, lib/wine, share/wine and every dylib Wine needs
#   dxvk/   DXVK built for CrossOver's Wine
# Usage: wine/package.sh <output.tar.xz>
set -euo pipefail

out="$1"
prefix=/opt/local
here="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT

dxvk_url="https://github.com/Gcenx/DXVK-macOS/releases/download/v1.10.3-20230402/dxvk-macOS-async-v1.10.3-20230402-CrossOver.tar.gz"
dxvk_sha="be657e1416ed792fdb783d1e6dea112c388be5eca7e96652e1a40a96b27ab240"

wine="$stage/wine"
mkdir -p "$wine/bin" "$wine/lib" "$wine/share"
cp -a "$prefix"/bin/wine* "$wine/bin/"
cp -a "$prefix/lib/wine" "$wine/lib/"
cp -a "$prefix/share/wine" "$wine/share/"

# Wine links some libraries and dlopen()s others by name. Decanter points
# DYLD_FALLBACK_LIBRARY_PATH at wine/lib, so a flat copy of each library
# (resolved to its real file) is enough; the leaf names stay the same.
queue=(
    libfreetype.6.dylib libgnutls.30.dylib libSDL2-2.0.0.dylib libvulkan.1.dylib
    libMoltenVK.dylib libpcap.1.dylib libinotify.0.dylib libintl.8.dylib
)
while IFS= read -r f; do
    while IFS= read -r dep; do queue+=("$(basename "$dep")"); done < <(
        otool -L "$f" | tail -n +2 | awk '{print $1}' | grep -E "^$prefix/lib/|^@rpath/lib" || true)
done < <(find "$wine/bin" "$wine/lib/wine" -type f \( -perm -u+x -o -name '*.so' \))

# macOS ships bash 3.2: no associative arrays, so track names in a string.
seen=" "
while ((${#queue[@]})); do
    name="${queue[0]}"; queue=("${queue[@]:1}")
    name="${name#@rpath/}"
    [[ "$seen" == *" $name "* ]] && continue
    seen+="$name "
    src="$prefix/lib/$name"
    [[ -e "$src" ]] || src="$(find "$prefix/lib" "$prefix/libexec" -name "$name" -print -quit 2>/dev/null || true)"
    if [[ -z "$src" || ! -e "$src" ]]; then
        echo "warning: $name not found in $prefix" >&2
        continue
    fi
    cp -L "$src" "$wine/lib/$name"
    chmod u+w "$wine/lib/$name"
    while IFS= read -r dep; do queue+=("$(basename "$dep")"); done < <(
        otool -L "$src" | tail -n +2 | awk '{print $1}' | grep -E "^$prefix/" || true)
done

# Each library also answers to its unversioned and short names.
for lib in "$wine"/lib/*.dylib; do
    base="$(basename "$lib")"
    short="${base%%.*}.dylib"
    [[ -e "$wine/lib/$short" ]] || ln -s "$base" "$wine/lib/$short"
done

mkdir -p "$stage/dxvk"
curl --fail --location --retry 5 --silent --show-error -o "$stage/dxvk.tar.gz" "$dxvk_url"
echo "$dxvk_sha  $stage/dxvk.tar.gz" | shasum -a 256 -c -
tar -xzf "$stage/dxvk.tar.gz" -C "$stage/dxvk" --strip-components 1
rm "$stage/dxvk.tar.gz"

# Licenses travel with the binaries.
mkdir -p "$wine/share/doc"
tar -xzf "$prefix/var/macports/distfiles/wine/crossover-sources-26.3.0.tar.gz" \
    -C "$stage" sources/wine/COPYING.LIB sources/wine/LICENSE
mv "$stage/sources/wine/COPYING.LIB" "$stage/sources/wine/LICENSE" "$wine/share/doc/"
rm -rf "$stage/sources"
cp "$here/../LICENSE" "$wine/share/doc/Decanter-LICENSE" 2>/dev/null || true

xattr -cr "$stage"
echo "Libraries bundled:"; ls "$wine/lib" | grep dylib
test -x "$wine/bin/wine"
test -x "$wine/bin/wineserver"
test -f "$wine/lib/libMoltenVK.dylib"

COPYFILE_DISABLE=1 tar -C "$stage" -cf - wine dxvk | xz -T0 -6 > "$out"
shasum -a 256 "$out"
du -h "$out"
