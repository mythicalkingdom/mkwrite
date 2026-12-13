#!/bin/sh
# Cross-compile mkwrite.exe (64 bit Windows) on Linux.
#   tools/cross-win64.sh        -> build/mkwrite.exe
# Uses tools/lazbuild-win64.sh: the fpcupdeluxe cross compiler, mingw-w64 binutils, the Lazarus sources and the BGRA
# packages (~/lazarus-packages); the Windows units are cached once in ~/.local/share/fpc-win64 and shared with other
# projects (mkbible). The GUI is not built for arm64 Linux; the non-GUI units and tests are plain FPC.
set -e
cd "$(dirname "$0")/.."
mkdir -p build/gui-units
LOG=$(mktemp)
tools/lazbuild-win64.sh gui/mkwrite.lpi > "$LOG" 2>&1 || { grep -i "error\|fatal" "$LOG" | tail; echo "build failed, full log: $LOG"; exit 1; }
rm -f "$LOG"
x86_64-w64-mingw32-strip --strip-unneeded build/mkwrite.exe
echo "build/mkwrite.exe  ($(du -h build/mkwrite.exe | cut -f1))"
