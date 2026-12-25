# To do

## Aim: simple, for casual use

mkwrite is meant for everyday writing, so the list below is in the order that serves that best: what an ordinary user
expects to find first. Keep new features simple to use; leave out what only specialists need (track changes, comments, mail
merge, equations, macros, live fields).

1. **Copy and paste that keeps formatting.** Done between documents and tabs of mkwrite (`src/uClip.pas`: the formatting, the
   styles the text used and its pictures come along; a style the other document already has is used as it is there). Other
   programs: copy also puts HTML and RTF on the system clipboard (`uHtml`, `uRtfOut`), paste reads HTML (`uHtmlIn`: paragraphs,
   headings, bold/italic/underline/strike, colours, links, lists, table cells as tabs) and else RTF; Edit > Paste as Plain Text,
   Ctrl+Shift+V. Tried on Linux with a web-page style clipboard; the Windows formats ("HTML Format", "Rich Text Format") are
   written the same way but untried. Still open: pictures in pasted HTML, tables as tables.
2. **Printing.** Done (File > Print..., Ctrl+P: printer, copies, page range). On Linux the pages are made into a PDF and given
   to CUPS with `lp` (so CUPS must be installed, as it is on desktop systems); on Windows they are drawn straight on the printer's device
   context with the same layout as the PDF (`gui/uPrintDraw.pas`, `gui/uPrint.pas`). Not tried on a real Windows printer yet. Print preview and the choice of paper and orientation are done (File > Print Preview...: the pages as printed, one at a time, with Paper and Orientation lists, the Print... button goes on to the Print dialog, which has the same lists and a Preview... button; the text is set again for the paper chosen, the document keeps its own setup; on Windows only the layout follows the choice: the printer's own paper setting is not changed). Printing just the selection is done (the Print dialog offers "Print only the selected text" when text is selected; the selection becomes a document of its own with the same styles, fonts and page setup, without header and footer). Still open:
   two pages to a sheet, a zoom in the preview, margins of the printer, 
3. **Spell check.** Done on Linux (`src/uSpell.pas`): Hunspell loaded at run time if present (so nothing breaks without it), its
   dictionaries from /usr/share/hunspell and friends; red squiggles under unknown words (not the word being typed; numbers, addresses,
   CAPITALS and one-letter words are skipped), right-click gives suggestions, Add to Dictionary (`dictionary.txt` in the settings
   folder) and Ignore All; View > Check Spelling and Spelling Language.... Windows: an optional download, `build/mkwrite-spell-win64.zip` from `tools/make-spell-pack.sh` (MSYS2's Hunspell 1.7.6 and the en_US
   dictionary, 1.5 MB; tools/release.sh attaches it to each release), unzipped next to mkwrite.exe by hand, or fetched by the program itself: View > Check Spelling offers to download it (`uSpellPack`, `uSpellDlg`; urlmon's
   URLDownloadToFile in a thread, unzipped into `spell` in the settings folder, which uSpell searches; no administrator needed) and turns spelling on. The
   download is only tested on Windows by compiling, not run. Tested under Wine, not on a real Windows. F7 and Shift+F7 (View > Next / Previous Misspelling) select the next or previous misspelled word, round the end of the document. Still open: several languages in one document (a language per style or run), checking headers and footers.
4. **Text color and highlight.** Done: toolbar buttons (A, ab) and Format > Text Color..., Highlight... open a palette (28 colors,
   Automatic / No Highlight, More Colors...). Highlight is a character property of its own (`cfHighlight`; ODT `fo:background-color`,
   DOCX `w:shd` and Word's named `w:highlight`, RTF `\highlight`, HTML background-color in and out, PDF and print). The Styles dialog has Color and Highlight
   fields. Ctrl+Alt+H toggles the last highlight color (Format > Highlight). No shortcut for text color (none is standard).
5. **Superscript and subscript.** Done: Format > Superscript (Ctrl+Shift+P) and Subscript (Ctrl+Shift+B), as in LibreOffice; two thirds of the size,
   raised a third or lowered a tenth (`ScriptAttrs` in the layout); ODT `style:text-position`, DOCX `w:vertAlign`, RTF `\super \sub`, HTML `<sup> <sub>`,
   PDF and print. Still open: toolbar buttons (no room left), the Styles dialog, Markdown.
6. **Insert menu: Page Number, Date, Special Characters.** Done. Insert > Page Number adds a centered page number to the footer when
   there is no footer, else puts a page number field at the caret; Date (the system's long date) and Time are inserted as plain
   text; Special Characters... (`gui/uSymbolDlg.pas`) has 8 groups (punctuation, currency, math, fractions, arrows, symbols, Latin
   letters, Greek) and stays open to insert several. Still open: a "recently used" group, a field that updates (date), searching by
   name, more groups.
7. **Autosave and crash recovery.** Done (`src/uRecovery.pas`): every minute a tab with unsaved changes (changed since the last copy) gets
   a recovery copy (ODT, with the name of its file) in `recovery` in the settings folder; saving, closing the tab or a normal exit
   removes it. At the next start, copies of a process that is gone are offered ("Open it now?"), opened as unsaved tabs under their old
   names. Several running copies of mkwrite do not touch each other's files (the process id is in the name). Still open: a setting
   to change the interval or turn it off, keeping the file's own autosave when it was never saved at all with a name suggestion.
8. **File > Open Recent**, and dropping a file on the window to open it. Done: File > Open Recent... lists the last ten files opened or saved
   (setting `recent`, files that are gone are left out); dropping files on the window opens each in a tab (`OnDropFiles`; not tried
   with a real drag, Xephyr cannot do one). Still open: pinning, clearing the list, a submenu instead of a list under the menu.
9. **Smart quotes and automatic dashes.** Done (`src/uSmart.pas`): typing ' or " gives a curly quote that opens after a space, bracket or
   dash and at the start of a paragraph, else closes (an apostrophe is a closing single quote); `--` becomes an em dash. View >
   Smart Quotes and Dashes turns it off (setting `smart`, on by default). Only typing is changed, never pasted or loaded text. Still open: `...` to
   an ellipsis, " - " to an en dash, fractions, a language for the style of quotes (German, French), undoing the change on the first Backspace.
10. Later: more.
   - Footnotes: done (plain text notes). Insert > Footnote... puts a numbered marker at the caret; with the caret by a marker the same
     command changes that note (empty text keeps it empty; delete the marker character to remove it). The notes are laid out at the foot of
     the page of their marker, under a short rule, and the body leaves room for them (the layout runs again until the room settles).
     Saved to ODT, DOCX (footnotes.xml) and PDF, HTML (at the end); LibreOffice reads both as real footnotes. Still open: notes with
     formatting or several paragraphs, a note that is too long for a page (it is cut off, not carried over), endnotes, notes in tables
     and headers (the number shows, the note does not), RTF, copy as HTML, a different numbering style.
   - Paragraph borders, shading and a horizontal line: done. Style > Borders and Shading... (lines on any of the four sides, a colour for
     them, a background from a short list); Insert > Horizontal Line (an empty paragraph with a line under it). A paragraph property
     (`Borders`, `BorderColor`, `Shade`), drawn in the view, PDF and print; ODT `fo:border-*` / `fo:background-color`, DOCX `w:pBdr` / `w:shd`,
     HTML; not in RTF. Still open: border width and style (always 1 px solid), neighbouring paragraphs with the same border joining into one box,
     the fields in the Styles dialog, any colour (the lists are short).
   - Templates: done (`gui/uTemplates.pas`). File > New from Template... offers Letter, Resume, Report and Meeting Notes (built from the styles of a new
     document, with words to write over) and your own: File > Save as Template... keeps the document as an ODT file in `templates` in the
     settings folder. A new document from a template is untitled. Still open: previews, deleting or renaming a template from the program
     (delete the file), template categories, more built-in ones, fields to fill in.
   - Word count: done (View > Word Count...: document and selection; the status bar counts with the same code, `src/uCount.pas`).
   - Columns: done as a setting of the whole document (File > Page Setup...: 1 to 4 columns, a half inch gap): text fills the first
     column to the bottom, then the next, then the next page (`Column` of a line in `uLayout`; headers, footers, tables and pictures
     work within a column; ODT `style:columns`, DOCX `w:cols`; PDF and print follow the layout). Style > Column Break Before (Ctrl+Shift+Enter) starts the paragraph in the next column
     (ODT `fo:break-before="column"`, DOCX a column `w:br` at the start of the paragraph, HTML `break-before:column`); Page Setup has the gap.
     Sections (done, new page only): Insert > Section Break... makes the paragraph with the caret start a new page with 1 to 4 columns (paragraph
     property `SectCols`; later pages keep it until the next section break; the layout knows each page's columns, `PageGeo`); ODT `text:section`
     with a column style (LibreOffice shows them as continuous sections, the headline above them is not moved to a new page there), DOCX `w:sectPr` in the last
     paragraph of the section (read back: a section only counts when its columns differ from the one before it, whatever its type). Not
     in HTML and RTF. Still open: sections that continue on the same page, other page sizes, margins or headers for a section, a gap
     of its own, balanced columns,
     Still open: balanced columns on the last page, a line between columns,
     unequal widths, the ruler showing the column (it shows the page margins), RTF and HTML (HTML ignores them).

## Editing
- WordStar keys (done, on by default, View menu switches them off): the prefixes ^K and ^Q (^P was dropped so Ctrl+P can print; second key with or
  without Ctrl, Esc cancels), ^Y delete line, ^T delete word. Still open: the diamond movement keys
  (^E ^X ^S ^D, they clash with Cut/Save/Dark), ^L repeat find (clashes with Align Left), ^KJ format
  paragraph, ^K[ ^K] macros, ^U unkill, column blocks, and a way to remap the keys.
- Find and replace (done: Edit menu, Ctrl+F, Ctrl+H, F3 / Shift+F3; match case, whole words; Replace All is one undo
  step; the replacement takes the format of the first replaced character). Still open: highlighting all matches,
  search in headers/footers, a search that crosses paragraphs, regular expressions, find by style or format.
- Tables, done since the first version: Table > Column Width... (inches, for the column the caret is in), Cell Shading... (a background for the
  cell, its row, its column or the table; it is the shade of the cell's paragraphs, drawn as the background of the cell box in the view, PDF
  and print, and saved with the paragraphs in ODT and DOCX), Select Row and Select Table.
  Merged cells across columns: Table > Merge Cells (select cells in one row, or put the caret in a cell to merge it with the one after it; the
  text of all of them goes into the merged cell) and Split Cell. A merged cell is `Cell.Span` columns wide (the cells it covers have no
  paragraphs); Insert/Delete Column, the layout, ODT (`number-columns-spanned`), DOCX (`gridSpan`, in and out) and HTML (`colspan`) know it.
  Not done: merging down (rows), merged cells in RTF, Markdown and pasted HTML, shading a column through a merged cell.
- Tables, still open (Table menu; ODT, PDF and Markdown import work): dragging row borders (rows are as tall as
  their text), merging down (rows), per-side borders and any colour for the shade, selecting a column, a table in a table, rows
  that may or may not split across pages (rows never split now), selecting whole cells / rows / columns, copy and
  paste of a table (a copy across cells pastes as plain paragraphs), "convert text to table", tab characters in
  cells, vertical alignment, a bold header row by style, a table in headers and footers.
- Links (web and mail links: Format > Link, Ctrl+Shift+K, Ctrl+click opens them. Bookmarks: Insert > Bookmarks... names a paragraph;
  a link to `#name` jumps there on Ctrl+click; ODT, HTML and PDF carry both). Still open: bookmarks on a stretch of text instead of a
  paragraph, a list of bookmarks to pick from in the Link dialog, and link checking. (Links to bookmarks in a PDF are made by patching the
  file after fcl-pdf writes it, as that library has no internal links.)
- Pictures, beyond the first version (Insert > Picture..., PNG and JPEG, inline in the text, sized, ODT, PDF and
  Markdown import work; a picture is a one-character object that never splits and moves only with its text; "Keep with
  Next" and the built-in Figure and Caption styles keep a picture with its caption): required parts (Image, Caption) for the Figure style;
  a size that stays relative to the text width when the page changes (a width given in % is turned into inches now);
  cropping; dragging the edges to change only the width or height (corners keep the shape); GIF/BMP/SVG; pictures in headers and footers; copy and paste of pictures
  (they are dropped from copied text); the description is kept in the file but shown only in the
  dialog (and not yet in PDF export as alt text); pictures that are not PNG or JPEG inside ODT files are skipped with a
  warning; pictures no longer in the text are dropped when saving.
- Floating pictures (done: Insert > Picture Size and Description... > Position: floating left or right. The picture sits at the top of
  its paragraph, the text beside it wraps around it, on into the following ordinary paragraphs (headings, list items, tables, page
  breaks and pictures in the line start below it); the picture and the lines beside it stay on one page; ODT (wrap parallel), HTML (`float`) and PDF carry it; clicking a floating picture selects it).
  Still open: dragging the corners of a floating picture (use the dialog), wrapping around a picture for headings and list items, more than one
  float per paragraph (the others stay in the line), floats in table cells and headers (they stay in the line), a float
  anchored to a bookmark or centred, Word files with floating objects not tied to a paragraph.
- Lists (done: Style > List Options... sets bullets or numbers, the number format (1. 1) a. a) A. I. i.), the bullet, and restarts at a
  number or goes on from the last list; Restart Numbering at 1; ODT, HTML, Markdown (`3.` start) carry it). Still open: other suffixes
  and prefixes ("(1)", "Article 1."), numbering that includes the
  levels above ("1.2.3"), a restart that is not for the first item of a selection, list styles as a separate style kind, HTML for lists
  that go on from an earlier one (the page numbers them from 1).
- Justified text (done: Ctrl+J, J button, Format menu; the room is shared out among the gaps on every line but the last).
  Still open: hyphenation, a gap only after a space (no widening inside a link or underline: its underline has gaps).
- Headers and footers: different first page and odd/even are done (File > Header and Footer...; ODT carries them). Still open: starting the page numbers at another number, different headers per section.

## Styles
- Startup defaults (done: Style > Default Font..., Save as Startup Defaults, Reset Startup Defaults; new documents and the program start use them). Still open: Markdown import and text files do not use them, several named templates, saving the other settings (zoom, view) per document.
- Style parts: the Styles dialog has a parts editor now; still to do: insert a part from the editor, jump to a missing part.
- Extra key/value editing in the Styles dialog.
- A flat colour picker (the Styles dialog uses the native colour dialog).

## View
- Line spacing: done (Format > Line and Paragraph Spacing...: any multiple from 0.5 to 5, space above and below in points; Format also has 1.0, 1.15, 1.5 and 2.0). Still open: a toolbar control, a "remove space before/after" shortcut.
- Zoom (done: View menu, Ctrl+=, Ctrl+-, Ctrl+0, Ctrl+wheel; fit width / whole page; remembered; scaled for HiDPI screens).
  Still open: a zoom box in the status bar, pinch / touch, keeping the caret's place on screen while zooming, text
  laid out at the zoomed size (it is laid out at 100% and scaled, so glyph widths differ by a pixel or so).
- Filter the font list in the font combo.

## Formats
- Import: Markdown is done (tables, links, lists; images become their alt text). RTF is done (`src/uRtf.pas`: text and character/paragraph formatting, styles by name, lists, tables, links, PNG/JPEG pictures, page size). Open for RTF: headers/footers, footnotes, bookmarks, other picture kinds, non-Western code pages, list numbering formats and starts, floating pictures, nested tables.
- Export: tagged HTML is done (File > Export as HTML...; style names become classes, roles `data-role`, the style sheet becomes a
  <style> block, pictures are inside the file). Still open there: headers and footers, a separate .css file and image files
  beside the page, merged cells, list numbering that starts at another number, tab stops. PDF bookmarks from headings.
- DOCX load/save (lossy is fine).

## Checks not done yet
- Run `mkwrite.exe` on real Windows (only run under wine so far); PDF export on Windows.
- qt6, gtk3 and cocoa widgetsets.
- Cross-compile the non-GUI units (model, layout, ODT) for arm64.

## Helpers
- Helper programs (done: the selected reference text is replaced by the inserted quote; docs/HELPERS.md, Helpers menu, keys, Edit Helper Text, stored source in ODT). Open: the menu is read at start (restart after Helper Programs...), helpers cannot insert into tables, no superscript/images/tables/footnotes in answers, cross-reference links (Ctrl+click a verse reference), the MKBible helper is done and working on Linux and Windows (docs/MKBIBLE-HELPER.md; the Strong's Number style and an optional Part of speech are done. Open: right-to-left text, so that a Hebrew headword reads correctly (mkwrite has no bidi: the letters are drawn left to right), and trying both helper actions end to end. Asked of the helper: verse numbers in a run with the character style Verse Number, which mkwrite now has).
- Part order: done for helper text, any number of parts and the text in any order (Styles dialog, ODT). Open: a command to apply it to text already in the document, typed parts, an empty separator meaning none.
- Import: DOCX is done for casual use (`src/uDocx.pas`: text and formatting, styles by name, lists, tables, links and bookmarks, PNG/JPEG pictures inline, page setup, headers and footers with page fields, tracked changes accepted). Open: footnotes, text boxes, floating pictures, sections and columns, number formats and starts beyond the basics, table cell shading and merged-cell spans.
- Export: DOCX is done for casual use (`src/uDocxOut.pas`, File > Export as Word: styles, direct formatting, lists with formats and restarts, tables, links and bookmarks, PNG/JPEG pictures in the line, page setup, headers and footers with page fields). Not written: helper source data, floating pictures (put in the line), pictures and links in headers and footers, style parts. Not tested in Microsoft Word itself, only in LibreOffice and by reading it back.

## Table of contents
- Done (Insert > Table of Contents..., F9 updates it): a made table of contents from the paragraphs whose style has an outline level, in the styles
  TOC 1..9 (a right tab with a dot leader at the margin), linked to hidden bookmarks (`_toc1`...) on the headings; page numbers
  come from the layout and are settled by building it again; ODT keeps it, Word import maps `TOC n` styles and export names them `toc n`.
- Still open: a live field that updates itself (when saving, printing or exporting), numbered headings ("1.2 Setup") in the entries, a
  title line ("Contents"), hiding the `_toc` bookmarks from the Bookmarks dialog, HTML and PDF export of the dot leader (the HTML has no
  leader), page numbers in Roman numerals or restarting after the table of contents, tables of figures.
- Text before/after a character style is done for helper text only (decided 2026-12-21). For text the user formats, it would be written as plain characters, so removing the style would leave the brackets, a re-applied style could double them and editing the style would not update old text. A middle route if it is wanted later: wrap on applying the style to a selection, strip on removing or changing it when the run still starts and ends with exactly those characters, nothing at a bare caret. Real generated text would need layout, caret and every exporter to know it.

## Shared view (uRichView in mkgui)
- Moved to mkgui in 0.3.14, with spell checking behind the `uViewSpell` hooks and a viewer mode (`AttachViewer`) for read-only previews. It is one class with a mode, not a base class and a descendant; splitting the editor part (typing, helper text, block marks, header/footer, picture and table dragging) from a read-only base is possible later behind the same API.
- Viewer, not done: a map from source lines (Markdown) to paragraphs so a preview can follow the editor (needs `ImportMarkdown` in mkdoc to record the line of each paragraph); Ctrl+wheel zoom, copy into another program and link clicks were not tried; selection and links in table cells and floating pictures are untested.
- Known: at zoom levels other than 100% a line can run a little wider than the layout, so right-aligned or justified text may overshoot the margin (the viewer inherits this).
- mkeditg still has its own preview view (`gui/uMdView.pas`); it can be replaced by the viewer once mkeditg takes the new mkgui.
