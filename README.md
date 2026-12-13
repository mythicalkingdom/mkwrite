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
