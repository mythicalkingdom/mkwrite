# mkwrite

A word processor in Free Pascal / Lazarus. Started from the GUI editor `mkeditg`
(from `/home/mmay/mkedit`): the text buffer, undo log, key bindings, theme and
dialogs are carried over; the terminal front end and mktui are left out.

- `src/uRich.pas`  rich text model: style sheet (with roles, parts, extras), paragraphs of styled runs, edits, undo (no GUI)
- `src/uLayout.pas` line breaking and pagination through a text-measurer interface (no GUI); orphan/widow control, page breaks
- `src/uOdt.pas`   ODT load/save of the model (no GUI); `make test` runs the model and round-trip tests
- `tests/odt_dump.pas`  prints what mkwrite makes of an .odt file (debugging aid)
- `src/`   the older mkeditg editor core (uText, uDoc, uApp, ...), not used by the word processor yet
- `gui/uRichView.pas`  page view: paints the layout's pages, caret, selection, typing
- `gui/uPageDlg.pas`   Page Setup dialog
- `gui/uHeaderDlg.pas` header and footer editor (two small views on the header and footer stories)
- `gui/uWriteMain.pas` main window: menus, toolbar, plain text open/save (`mkwrite --demo` loads a formatted sample)
- `gui/uMain.pas` etc.  the old mkeditg GUI, kept for reference, not built
- `mkrtl/` base runtime units

Build: `make` -> `build/mkwrite`.

## Building

mkwrite is drawn with BGRABitmap / BGRAControls on Lazarus (LCL), in the same flat style as mkbible. Lazarus 4 and the
two packages are needed:

    git clone https://github.com/bgrabitmap/bgrabitmap ~/lazarus-packages/bgrabitmap
    git clone https://github.com/bgrabitmap/bgracontrols ~/lazarus-packages/bgracontrols
    lazbuild --add-package-link ~/lazarus-packages/bgrabitmap/bgrabitmap/bgrabitmappack.lpk
    lazbuild --add-package-link ~/lazarus-packages/bgracontrols/bgracontrols.lpk
    make              # build/mkwrite   (WS=qt6 or WS=gtk3 for another widgetset)
    make test         # model, ODT and layout tests

Windows: `make win` cross-compiles `build/mkwrite.exe` on Linux with `tools/cross-win64.sh` (the cross compiler from
fpcupdeluxe, mingw-w64 binutils and the Lazarus sources; see `tools/lazbuild-win64.sh`, shared with mkbible). It has
been run under wine; it has not been run on real Windows. There is no GUI build for arm64; the model, layout and ODT
units and their tests are plain FPC and have no OS-specific code.

Settings (the dark theme) are in `~/.config/mkwrite/mkwrite.ini` (`%LOCALAPPDATA%\mkwrite` on Windows).
