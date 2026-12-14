#!/bin/sh
# Build a Debian package of the GUI program:  tools/mkdeb.sh  (or make deb)
#   build/mkwrite_<version>_<arch>.deb   Run make first (it needs Lazarus, BGRABitmap and BGRAControls).
set -e
cd "$(dirname "$0")/.."
[ -x build/mkwrite ] || { echo "build first: make"; exit 1; }
VERSION=$(sed -n "s/^ *VERSION = '\(.*\)';/\1/p" src/uVersion.pas | head -1)
ARCH=$(dpkg --print-architecture)
STAGE=build/deb-stage
OUT=build/mkwrite_${VERSION}_${ARCH}.deb
[ -d "$STAGE" ] && rm -r "$STAGE"
make install DESTDIR="$STAGE" PREFIX=/usr > /dev/null
# no debug symbols
strip --strip-unneeded "$STAGE/usr/bin/mkwrite"
cat > "$STAGE/usr/share/doc/mkwrite/copyright" <<EOT
Format: https://www.debian.org/doc/packaging-manuals/copyright-format/1.0/
Upstream-Name: mkwrite
Source: https://github.com/mythicalkingdom/mkwrite

Files: *
Copyright: 2026 The mkwrite authors
License: GPL-3
 This program is free software: you can redistribute it and/or modify it under the terms of the GNU General
 Public License version 3 as published by the Free Software Foundation.
 .
 On Debian systems the full text of the GNU General Public License version 3 is in
 /usr/share/common-licenses/GPL-3.
EOT
rm -f "$STAGE/usr/share/doc/mkwrite/LICENSE"
MAINT="${DEBFULLNAME:-mkwrite} <${DEBEMAIL:-noreply@users.noreply.github.com}>"
cat > "$STAGE/usr/share/doc/mkwrite/changelog" <<EOT
mkwrite ($VERSION) unstable; urgency=low

  * Release $VERSION.

 -- $MAINT  $(date -R)
EOT
gzip -9n "$STAGE/usr/share/doc/mkwrite/changelog"
SIZE=$(du -sk "$STAGE" | cut -f1)
mkdir -p "$STAGE/DEBIAN"
cat > "$STAGE/DEBIAN/control" <<EOT
Package: mkwrite
Version: $VERSION
Section: editors
Priority: optional
Architecture: $ARCH
Depends: libc6, libgtk2.0-0t64 | libgtk2.0-0
Installed-Size: $SIZE
Maintainer: $MAINT
Homepage: https://github.com/mythicalkingdom/mkwrite
Description: Word processor with real styles
 mkwrite is a word processor that loads and saves OpenDocument text (.odt). It
 has paragraph and character styles (including styles with required parts, such
 as a Bible quote or a dictionary entry), lists, tables, pictures, links and
 bookmarks, headers and footers, and exports PDF and HTML. It imports Markdown
 and has optional WordStar style keys.
EOT
find "$STAGE" -type d -exec chmod 755 {} +
find "$STAGE/usr/share" -type f -exec chmod 644 {} +
fakeroot dpkg-deb --build --root-owner-group "$STAGE" "$OUT" > /dev/null
rm -r "$STAGE"
echo "$OUT"
dpkg-deb --info "$OUT" | grep -E "Package|Version|Architecture|Depends|Installed"
