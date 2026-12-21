# mkwrite

A fast, clean word processor for Linux and Windows. It opens and saves standard OpenDocument (.odt) files, reads Word and
RTF documents, and exports to PDF, Word and HTML. Its main idea is **styles**: you describe what a piece of text *is*
(a heading, a quotation, a dictionary entry) and mkwrite keeps it looking right everywhere.

![mkwrite with a formatted document](docs/screenshots/main.png)

## Download

Get the latest version from the [Releases page](https://github.com/mythicalkingdom/mkwrite/releases/latest):

- **Windows:** `mkwrite-<version>-setup.exe`, run it and follow the steps.
- **Debian, Ubuntu, Mint and relatives:** `mkwrite_<version>_amd64.deb`, install it with
  `sudo apt install ./mkwrite_<version>_amd64.deb`.

## What it does

### Write and format

Type, and format with the toolbar, the menus or the keyboard: bold, italic, underline, strikethrough, fonts and sizes,
colors, left, center, right and justified text, indents, and line spacing. Bulleted and numbered lists can be nested, and
numbering can be set to start at any number or carry on from an earlier list. Find and Replace stays open beside your
document, and there is a full undo and redo.

### Styles

Every paragraph has a style, and changing the style changes every paragraph that uses it. You get Normal, Title, Headings
1 to 6, Quote, lists, Figure and Caption out of the box, and you can make your own, for paragraphs and for characters.
Select some text you formatted by hand and **Update Style from Selection** turns it into the style.

![The Styles dialog](docs/screenshots/styles.png)

A style can also have **parts**, for entries that always have the same pieces. A *Bible Quote* is the verse plus its
reference; a *Dictionary Entry* is a headword, a pronunciation, a part of speech and a meaning. Each part has its own look,
may be required, and is joined to the next by a separator of your choice. (If you use a helper program that fills in
the parts, they can arrive in the order you listed.)

A character style can also have **text before and after** it (Styles > the style > Text round it). When a helper program sends text in that style, mkwrite puts that text round it as ordinary text: give *Verse Number* a Before of `[` and an After of `]` and the Bible helper's verse numbers arrive as [12], raised and grey like the style. Text you format yourself, and text the helper sent earlier, is not changed.

**Save as Startup Defaults** keeps your styles, page setup and default font for every new document.

### Ruler, tab stops and leaders

The ruler shows the margins and the indents of the paragraph you are in. Drag the markers to change the first-line, left
and right indents. Click the ruler to add a **tab stop**, then press Tab in your text to line up on it. The square at the
left end of the ruler chooses the kind of stop: left, center, right or decimal. Right-click a stop to give it a
**leader** (dots, dashes or a line), as in a table of contents. Drag a stop away to remove it. The ruler can be hidden
from the View menu.

![Tabs, tab stops with dotted leaders and the ruler](docs/screenshots/tabs.png)

### Several documents at once

Each document opens in its own tab. Drag the tabs to put them in order, click the dot or cross to close one, and switch
with Ctrl+Tab. The files that were open when you quit come back the next time you start. Unsaved changes are always asked
about before anything is closed.

### Table of contents

**Insert > Table of Contents...** builds a table of contents from your headings: every paragraph whose style has an outline
level (Heading 1 to 6, or any style of your own that you give one) becomes an entry with its page number, a dotted leader and
a link to the heading. Choose how many levels to show and whether to show page numbers. After you edit, press **F9** (Insert >
Update Table of Contents) to bring it up to date. The entries use the styles *TOC 1* to *TOC 9*, which you can change like any
other style.

### Spelling and spacing

F7 jumps to the next misspelled word, Shift+F7 to the previous one. Format > Line and Paragraph Spacing... sets the line spacing and
the space above and below paragraphs.

### Tables, pictures and links

- **Tables:** insert a table, add and remove rows and columns, give it a header row and borders.
- **Pictures:** insert PNG and JPEG pictures in the text, resize them, add a description, or let text flow around a
  picture floating at the left or right. Figure and Caption styles keep a picture with its caption.
- **Links and bookmarks:** web and mail links (Ctrl+click opens them), and bookmarks you can link to inside the document.

![A table](docs/screenshots/table.png)

### Pages, headers and footers

Page Setup sets the paper size, orientation and margins. Headers and footers can hold text and page numbers ("Page 3 of
12"), with a different first page or different odd and even pages. The Header and Footer window stays open beside the
document, and the usual formatting buttons and lists (font, size, bold, colour, alignment...) act on the header or footer you are in, as do the Edit menu commands (cut, copy, paste, undo, select all). Buttons put in the page number, page count, date, time or file name. Page breaks and "keep with next" give you control of
where pages end, and widows and orphans are looked after for you.

The font box shows a tooltip saying when the text is using the document's default font (Style > Default Font...). Text a helper inserts takes the font of the text around it, unless its style sets a font.

### Google Docs

File > Send to Google Docs... uploads the document to your Google Drive and has Google convert it to a native Google Docs document; it goes into a folder called mkwrite that the program makes in your Drive, and sending it again updates the same one. You sign in to Google in your browser, and mkwrite can only touch the files it made itself. It needs a client id and secret of your own, once: see [docs/GOOGLE.md](docs/GOOGLE.md).

### Copy and paste

Copy and paste keep the formatting between documents and tabs, and with other programs: what you copy also goes out as HTML and RTF,
and a web page, a Word or LibreOffice selection pastes with its bold, italic, colours, links and lists. **Edit > Paste as Plain Text**
(Ctrl+Shift+V) pastes just the words.

### Tables

Table > Merge Cells joins cells of a row into one (select them first), Split Cell undoes it.

The Table menu also sets the width of a column in inches, shades a cell, row, column or the whole table, and selects a row or the
table.

### Sections

Insert > Section Break... makes the paragraph with the caret start a new page with its own number of columns (1 to 4); pages after
it keep that number until the next section break.

### Footnotes

Insert > Footnote... adds a numbered note at the caret; the note's text is at the foot of the page. With the caret next to a
number, the same command changes the note. Notes are saved in ODT and DOCX files, and in PDF and HTML.

### Borders, shading and lines

Style > Borders and Shading... puts lines on any side of the paragraph and a background behind it. Insert > Horizontal Line draws a
line across the page.

### Templates

File > New from Template... starts a new document from a Letter, Resume, Report or Meeting Notes, or from a template of your own:
The disk icon at the right end of the menu bar saves (the same as Ctrl+S); it is a grey outline when there is nothing to save and blue and filled when there are unsaved changes.

File > Save as Template... keeps the current document (its text, styles, page setup, header and footer) under a name. Your templates are
ODT files in the `templates` folder of the settings; delete the file to remove one.

### Smart quotes and dashes

While you type, straight quotes become curly ones (opening or closing as the text needs) and two hyphens become an em dash. View >
Smart Quotes and Dashes turns this off.

### Columns

File > Page Setup... has a Columns choice (1 to 4). The text fills the first column down the page, then the next one, like a
newsletter; headers and footers stay across the whole page. Style > Column Break Before (Ctrl+Shift+Enter) starts a paragraph at the top of the next column, and the gap between columns is set in
the same dialog. Columns are saved in ODT and DOCX files and used by PDF export and printing.

### Recent files and dropping files

File > Open Recent... lists the last ten files you opened or saved. You can also drop files from your file manager onto the window
to open them in tabs.

### Autosave and recovery

While you work, mkwrite keeps a recovery copy of every document with unsaved changes (once a minute). If the program or the computer
stops unexpectedly, the next start offers to open them again. Saving or closing normally removes the copy.

### Page number, date and special characters

Insert > **Page Number** puts a centered number in the footer (or at the cursor when there already is a footer), **Date** and **Time**
insert today's date and the time as text, and **Special Characters...** opens a picker for quotes, dashes, currency, math, arrows, accented
letters, Greek and more; it stays open so you can insert several.

### Superscript and subscript

Format > Superscript (Ctrl+Shift+P) and Subscript (Ctrl+Shift+B) for "1st", "H2O" and footnote marks. They survive ODT, Word, RTF and HTML.

### Text color and highlight

The **A** and **ab** buttons on the toolbar (or Format > Text Color... and Highlight Color...) open a palette: pick a color for the selected text,
or a marker-pen background. *Automatic* and *No Highlight* take it away again. Both survive ODT, Word, RTF and HTML.

### Spell checking

Unknown words get a red wavy underline; right-click one for suggestions, **Add to Dictionary** or **Ignore All**. View > Check
Spelling turns it off, View > Spelling Language... picks the dictionary. It uses Hunspell and its dictionaries when they are
installed (on Debian and Ubuntu: `libhunspell-1.7-0` and e.g. `hunspell-en-us`). On Windows, View > Check Spelling offers to download and install
them for you (about 2 MB; no administrator needed, they go into the settings folder) and turns spelling on when it is done. Without them the
program simply doesn't check. More languages: copy Hunspell `.dic` and `.aff` files into
`dict` next to the program (or into `dict` in the settings folder).

### Printing

**File > Print...** (Ctrl+P) lets you pick the printer, the number of copies and the pages. The page looks as it does on
screen and in PDF export. On Linux it needs CUPS, which comes with desktop systems.

The dialog also has a **Paper** (Letter, Legal, A4, A5) and an **Orientation** choice: the text is set again for the paper you pick, and
your document keeps its own page setup. **File > Print Preview...** shows the pages one at a time, as they will print, with the same choices.
With text selected, the dialog can print just the selection. On Windows the choice changes the layout; set the same paper in the printer's own settings.

### Opening and saving

| | Open | Save / export |
|---|---|---|
| OpenDocument text (.odt) | yes | yes (the native format) |
| Word (.docx) | yes: text, formatting, styles, lists, tables, links, pictures, page setup, headers and footers | yes (File > Export as Word) |
| Rich Text Format (.rtf) | yes | |
| Markdown (.md) | yes, onto real styles, lists and tables | |
| PDF | | yes, with the fonts embedded |
| HTML | | yes, one self-contained page; the styles become classes, or choose "Classes Only" to bring your own style sheet |
| Plain text | yes | yes |

Files from Word, RTF and Markdown open as new, unsaved documents, so they are never overwritten by mistake. Word files
are read for everyday use, not for pixel-perfect round trips: if something could not be kept, you are told.

### Comfortable to use

- **Light and dark themes** (Ctrl+Shift+D), a flat modern look that scales on high-resolution screens.
- **Zoom** from the View menu, Ctrl+mouse wheel, Fit Page Width and Fit Whole Page.
- **Keyboard first:** Alt+letter opens a menu (Alt+F for File), the arrow keys move through it, and every common command
  has a shortcut.
- **WordStar keys:** if you grew up on WordStar, the `^K` and `^Q` commands work too (View > WordStar Keys turns them
  off). See [docs/DEVELOPING.md](docs/DEVELOPING.md#wordstar-style-keys) for the list.

![The dark theme](docs/screenshots/dark.png)

![The Style menu](docs/screenshots/menu.png)

### Helper programs

Other programs can add features to mkwrite, such as inserting Bible verses, dictionary entries or citations as styled
text. They show up in the **Helpers** menu and can have their own keyboard shortcuts. mkwrite works fine without any. See
[docs/HELPERS.md](docs/HELPERS.md).

## Your settings

Settings such as the theme, zoom and open files are kept in `~/.config/mkwrite/mkwrite.ini` on Linux and in
`%LOCALAPPDATA%\mkwrite` on Windows.

## What is coming

See [docs/TODO.md](docs/TODO.md).

---

## For developers

mkwrite is written in Free Pascal with Lazarus (LCL) and drawn with
[BGRABitmap](https://github.com/bgrabitmap/bgrabitmap) and [BGRAControls](https://github.com/bgrabitmap/bgracontrols).
The document model, layout, and the file readers and writers are plain Free Pascal with no GUI code, and have their own
tests.

    git clone --recurse-submodules https://github.com/mythicalkingdom/mkwrite   # mkdoc, the document layer, is a submodule
    git clone https://github.com/bgrabitmap/bgrabitmap ~/lazarus-packages/bgrabitmap
    git clone https://github.com/bgrabitmap/bgracontrols ~/lazarus-packages/bgracontrols
    lazbuild --add-package-link ~/lazarus-packages/bgrabitmap/bgrabitmap/bgrabitmappack.lpk
    lazbuild --add-package-link ~/lazarus-packages/bgracontrols/bgracontrols.lpk
    make              # build/mkwrite
    make test         # mkdoc's tests (model, ODT, layout, PDF, Markdown, HTML, RTF, Word, helpers), then mkwrite's own
    make deb          # Debian package
    make win          # Windows build, cross-compiled on Linux
    make installer    # Windows installer

The source layout, the file-format notes and the WordStar key table are in [docs/DEVELOPING.md](docs/DEVELOPING.md).
The version number is in `src/uVersion.pas`; `tools/release.sh` builds and publishes a release.

## Licence

GNU General Public License, version 3. See [LICENSE](LICENSE).
