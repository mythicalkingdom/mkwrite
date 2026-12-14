#!/bin/sh
# Builds the spell checking pack for Windows: build/mkwrite-spell-win64.zip, to be attached to a release.
#   tools/make-spell-pack.sh
# It holds Hunspell (libhunspell-1.7-0.dll and the C++ runtime it needs) and the English (US) dictionary, taken from the
# MSYS2 mingw64 packages (versions and SHA-256 sums are pinned below). The user unzips it into the folder of mkwrite.exe.
# More languages: put more .dic and .aff files into the dict folder of that folder.
# Needs curl, zstd, tar, zip and sha256sum.
set -e
cd "$(dirname "$0")/.."
BASE=https://repo.msys2.org/mingw/mingw64
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

get() {   # file name (as on the server), sha256, folder
  curl -fsSL -o "$WORK/$1" "$BASE/$1"
  echo "$2  $WORK/$1" | sha256sum -c --quiet - || { echo "checksum of $1 is wrong" >&2; exit 1; }
  mkdir -p "$WORK/$3"
  zstd -dqc "$WORK/$1" | tar -x -C "$WORK/$3"
}

get mingw-w64-x86_64-hunspell-1.7.6-1-any.pkg.tar.zst f9767c2e5d3c809b3835ef2e41a5a4730531f79b08abee3e514221b893126e0a hun
get mingw-w64-x86_64-hunspell-en-2026.02.25-1-any.pkg.tar.zst ee4adc50a6a3efb1e3af1f2d889aee526da82e68c0f681b5260e173700feefbb en
get 'mingw-w64-x86_64-libstdc%2B%2B-16.2.0-7-any.pkg.tar.zst' 578db695632bdb5bafd716958c4caa62560f3de2633680b258ae6f684201276d cpp
get mingw-w64-x86_64-libgcc-16.2.0-7-any.pkg.tar.zst 6d1311b397ba33be542fd46bae3de60338bfd967e95e221847f01269e98983b8 gcc
get mingw-w64-x86_64-libwinpthread-14.0.0.r777.g38da246f8-2-any.pkg.tar.zst d91352e827624a80a91a11bc164453156ff51ef5628098c33ddb4d5316134d07 pth

OUT="$WORK/pack"
mkdir -p "$OUT/dict" "$OUT/licenses"
cp "$WORK/hun/mingw64/bin/libhunspell-1.7-0.dll" "$WORK/cpp/mingw64/bin/libstdc++-6.dll" \
   "$WORK/gcc/mingw64/bin/libgcc_s_seh-1.dll" "$WORK/pth/mingw64/bin/libwinpthread-1.dll" "$OUT/"
cp "$WORK/en/mingw64/share/hunspell/en_US.dic" "$WORK/en/mingw64/share/hunspell/en_US.aff" "$OUT/dict/"
cp "$WORK/en/mingw64/share/licenses/hunspell-en/Copyright_en_US" "$OUT/licenses/dictionary-en_US.txt"
cat > "$OUT/licenses/README.txt" <<'EOF'
Spell checking for mkwrite on Windows.
- libhunspell-1.7-0.dll: Hunspell, https://github.com/hunspell/hunspell (MPL 1.1 / GPL 2 / LGPL 2.1).
- libstdc++-6.dll, libgcc_s_seh-1.dll, libwinpthread-1.dll: the MinGW-w64 runtime (GPL with the runtime library exception; MIT/ZPL).
- dict\en_US.*: the SCOWL English dictionary, see dictionary-en_US.txt.
All taken unchanged from the MSYS2 mingw64 packages.
EOF
mkdir -p build
rm -f build/mkwrite-spell-win64.zip
(cd "$OUT" && zip -qr "$OLDPWD/build/mkwrite-spell-win64.zip" .)
echo "build/mkwrite-spell-win64.zip  ($(du -h build/mkwrite-spell-win64.zip | cut -f1))"
