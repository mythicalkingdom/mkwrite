# mkwrite: developer notes

The user guide is in the [README](../README.md); this file is about how the program is put together.

A word processor in Free Pascal / Lazarus, drawn with BGRABitmap in the same flat style as mkbible. Documents are
stored as OpenDocument text (.odt); styles (including custom ones with required parts) are part of the model.

- `mkdoc/src/uRich.pas`   rich text model: style sheet (with roles, parts, extras), paragraphs of styled runs, headers and
                    footers, fields, edits, undo (no GUI)
- `mkdoc/src/uLayout.pas` line breaking and pagination through a text-measurer interface (no GUI); orphan/widow control, page breaks
- `mkdoc/src/uImage.pas`  what is needed to know of a PNG or JPEG file (kind, size) without decoding it
- `mkdoc/src/uOdt.pas`    ODT load/save of the model (no GUI)
- `mkdoc/src/uMarkdown.pas`  Markdown import onto styles (headings, Quote, Strong/Emphasis/Code, real lists, links, tables, code blocks; one way)
- `mkdoc/src/uPdf.pas`    PDF export (fcl-pdf; lays the document out with the installed TrueType fonts, embeds them as subsets)
- `tests/`          the tests of the units above are in mkdoc (`make test` there, and mkwrite's `make test` runs them first): the model, ODT round-trip, layout, PDF and Markdown tests (the PDF test reads the result back with poppler's `pdfinfo`/`pdftotext` when installed); `odt_dump.pas` prints what mkwrite makes of an .odt
- `mkgui/src/uTheme.pas`, `uFlat.pas`, `uTabs.pas`  the flat look (the submodule mkgui, shared with mkpresent): palettes, menu bar, tool buttons, combo boxes, tabs, dialog helpers, the settings file (named after the executable)
- `mkgui/src/uRichView.pas`  page view (in the mkgui submodule, shared; spell checking comes through `gui/uSpellBind.pas`): paints the pages into a BGRA bitmap, caret, selection, typing
- `mkgui/src/uViewSpell.pas`, `gui/uSpellBind.pas`  the view does not know Hunspell: it calls hooks (`ViewSpellRanges`, `ViewSpellSuggest`, ...) that a program sets; `uSpellBind` (linked into mkwrite) sets them from `uSpell`. A program that sets none checks nothing
- `TRichView.AttachViewer(Doc)` (viewer mode, for previews such as mkeditg's Markdown preview): one strip as wide as the window, read only; the document's page setup is set to fit the window (`FitViewer`, on resize and zoom), links open on a plain click, `ScrollFraction`/`ScrollToPara`, and `DocumentReplaced` keeps the scroll position. Changes to `uRichView.pas` are changes to mkgui, shared with other programs: commit and push mkgui first, then move mkwrite's submodule (see `mkdoc/tools/check-consumers.sh`)
- `gui/uPageDlg.pas`, `gui/uHeaderDlg.pas`, `gui/uStyleDlg.pas`  Page Setup, Header and Footer, and Styles dialogs
- `gui/uWriteMain.pas` main window (`mkwrite --demo` loads a formatted sample)

## Building

mkwrite is drawn with BGRABitmap / BGRAControls on Lazarus (LCL), in the same flat style as mkbible. Lazarus 4 and the
two packages are needed. The document layer is the project mkdoc and the flat widgets are the project mkgui, git submodules in `mkdoc/` and `mkgui/`: clone with
`git clone --recurse-submodules https://github.com/mythicalkingdom/mkwrite` (or `git submodule update --init` after a plain clone). To build
against another checkout, such as a sibling `../mkdoc`, give `MKDOC=../mkdoc` (or `MKGUI=../mkgui`) to make; the Lazarus project itself looks in `mkdoc/src` and `mkgui/src`.

    git clone https://github.com/bgrabitmap/bgrabitmap ~/lazarus-packages/bgrabitmap
    git clone https://github.com/bgrabitmap/bgracontrols ~/lazarus-packages/bgracontrols
    lazbuild --add-package-link ~/lazarus-packages/bgrabitmap/bgrabitmap/bgrabitmappack.lpk
    lazbuild --add-package-link ~/lazarus-packages/bgracontrols/bgracontrols.lpk
    make              # build/mkwrite   (the LCL widgetset is gtk2 on Linux; WS=qt6 or WS=gtk3 to change it)
    make test         # mkdoc's tests (model, ODT, layout, PDF, Markdown ...), then spelling, Google, templates, printing

Windows: `make win` cross-compiles `build/mkwrite.exe` on Linux with `tools/cross-win64.sh` (the cross compiler from
fpcupdeluxe, mingw-w64 binutils and the Lazarus sources; see `tools/lazbuild-win64.sh`, shared with mkbible). It has
been run under wine; it has not been run on real Windows. There is no GUI build for arm64; the model, layout and ODT
units and their tests are plain FPC and have no OS-specific code.

Settings (the dark theme) are in `~/.config/mkwrite/mkwrite.ini` (`%LOCALAPPDATA%\mkwrite` on Windows).

See `docs/TODO.md` for what is planned.

## WordStar-style keys

On by default (View menu, "WordStar Keys", turns them off, which gives Ctrl+K = Link, Ctrl+Y = Redo back).
The `^Q` prefix is **off by default** so Ctrl+Q stays Quit; View > "WordStar ^Q Prefix" turns it on (Quit is then `^KQ`).
The second key of a pair may be typed with or without Ctrl; Esc cancels. The status bar lists the choices after a prefix.

| Keys | Does |
|---|---|
| `^KB` `^KK` | mark block begin / end (selects it); `^KH` unmark |
| `^KC` `^KV` (`^KM`) | copy / move the block to the caret; `^KY` delete it |
| `^KR` `^KW` | insert a text file at the caret / write the block to a text file |
| `^KS` `^KD` `^KX` `^KQ` | save / save and new / save and exit / quit |
| `^KU` `^KE` | start / end of document (also `^QR` `^QC` with the `^Q` prefix on) |
| `^K-` | previous position |
| `^KF` `^KN` `^KP` | find / next / previous (`^QF` find, `^QA` replace with the `^Q` prefix on) |
| `^QS` `^QD` `^QB` `^QK` `^QP` | (^Q prefix on) start / end of line, block begin / end, previous position |
| `^KL` | go to paragraph |
| `^Y` `^T` `^QY` | delete paragraph / word / to end of line (`^QY` needs the `^Q` prefix) |
| `^KA` `^K,` `^K.` | centre paragraph, outdent, indent |
| `^K0`..`^K3` `^KT` | Normal, Heading 1-3, Title |

Find and Replace: Ctrl+F, Ctrl+H, F3 next, Shift+F3 previous (Edit menu). The window stays open beside the document.

Zoom: View menu, Ctrl+= / Ctrl+- (or the keypad's + and -), Ctrl+0 for actual size, Ctrl+mouse wheel; Fit Page Width and Fit Whole Page. When the page is wider than the window, Shift+wheel or the bottom bar scrolls sideways. The zoom is remembered, and 100% is real size on HiDPI screens too.

## HTML export

File > Export as HTML... writes one self-contained HTML5 page: the structure and the style names are kept as tags and classes
(`Bible Quote` -> `<blockquote class="bible-quote" data-role="bible-quote">`, a character style such as the reference of a quote
-> `<span class="bible-reference">`, headings -> `<h1>`..`<h6>`, lists, tables with `<thead>`, a Figure with its Caption ->
`<figure>` / `<figcaption>`), the style sheet becomes a `<style>` block, and pictures are inside the file. "Export as HTML, Classes
Only..." leaves out the `<style>` block and every style attribute, so a style sheet of your own can do the looks.

## Lists

Ctrl+Shift+L and Ctrl+Shift+N make bulleted and numbered lists; Tab and Shift+Tab change the level. Style > List Options... chooses the
look (numbers as `1.`, `1)`, `a.`, `a)`, `A.`, `I.`, `i.`, or by level; the bullet), and where numbering starts: follow the list above,
start again at a number, or go on from the last list. Style > Restart Numbering at 1 is the quick form.

## Packages

`make deb` builds a Debian package and `make installer` the Windows installer (cross-compiled on Linux with wine and Inno
Setup); see `installer/README.md`. The version is in `src/uVersion.pas`.
