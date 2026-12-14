# Packages

## Debian package

`make deb` (after `make`) builds `build/mkwrite_<version>_<arch>.deb` with `tools/mkdeb.sh`: the program, a menu entry,
icons, the licence and a changelog. It depends on GTK 2 (`libgtk2.0-0t64`). Install with `sudo apt install ./build/mkwrite_*.deb`.
`make install` (PREFIX=/usr/local by default) and `make uninstall` do the same without a package.

## Windows installer

An [Inno Setup](https://jrsoftware.org/isinfo.php) 6 installer for the 64 bit `mkwrite.exe`: a Start menu entry, an
optional desktop shortcut, an optional "Open with" entry for `.odt` files, and an uninstaller. It installs for the current
user by default (no administrator needed). The settings and the startup defaults (`%LOCALAPPDATA%\mkwrite`) are left alone when uninstalling.

On Linux: `make installer` cross-compiles `build/mkwrite.exe` (see `tools/cross-win64.sh`) and runs Inno Setup under wine
(it must be installed in `~/.wine`), giving `installer/Output/mkwrite-<version>-setup.exe`.

On Windows: `installer\build-installer.bat` (64 bit Lazarus with BGRABitmap and BGRAControls, and `winget install JRSoftware.InnoSetup`).

The installer is unsigned, so Windows SmartScreen may warn on first run ("More info", "Run anyway").

## Version

The version is the `VERSION` constant in `src/uVersion.pas`; both packages read it from there.
