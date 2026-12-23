# The MKBible helper (mkbiblehelper): what mkwrite needs to know

mkbiblehelper is written, released (MKBible 0.4.11; the Strong's action is in the repository after that, in the next
release) and tested on Linux and Windows. It follows protocol 1 (`docs/HELPERS.md`). This page is everything about it
that matters on the mkwrite side. The helper's own code is in the mkbible repository (github.com/mythicalkingdom/mkbible:
`src/mkbibhelp.pas` is the logic, `gui/uPicker.pas` the windows, `gui/mkbiblehelper.lpr` the program).

## The program

- Linux: `/usr/bin/mkbiblehelper`, in the package **mkbible-gui** (the helper has windows, so it needs the GUI libraries).
- Windows: `mkbiblehelper.exe` in the MKBible install folder (`C:\Program Files\mkbible\` for an all users install), put
  there by the MKBible installer. It is a GUI program: its answer on stdout is written with the file handle directly, so a
  pipe works.
- `helpers.txt` line: `command = /usr/bin/mkbiblehelper` or `command = "C:\Program Files\mkbible\mkbiblehelper.exe"`.
  (The examples in `HELPERS.md` still say `mkverse`; that name was dropped.)
- The helper name stored in every document is **MKBible Helper**. It is fixed for good: documents contain it.
  Keys in `helpers.txt` read `key = Ctrl+Alt+V : MKBible Helper/insert-verse`.
- It only reads MKBible's configuration (`~/.config/mkbible/mkbible.cfg`, `%APPDATA%\mkbible\mkbible.cfg`): the module
  folders, which Bibles are pinned or recent, the dark mode, the Strong's dictionaries. It never writes it. Its own
  settings (last module, options) are in `~/.config/mkbiblehelper/mkbiblehelper.cfg` (`%APPDATA%\mkbiblehelper\`).

## Actions

`describe` answers:

```
{"protocol":1,"name":"MKBible Helper","actions":[
  {"id":"insert-verse","label":"Bible Verse...","edit":true},
  {"id":"search-verse","label":"Find Bible Verse...","edit":true},
  {"id":"insert-strongs","label":"Strong's Definition...","edit":true}]}
```

No `key` is suggested for either. Both open a window (Enter inserts, Esc cancels: `{"ok":false,"cancelled":true}`) and
both use `selection` as the starting text: a reference for the verse, a Strong's number for the definition.

### insert-verse

Window: reference box (live status line), the Bible (in MKBible's order), the module's copyright / terms in a box under
the list (the About button gives the full text), options (verse numbers automatic / always / never, one paragraph or one
per verse, reference after or before the quote), and the preview text. It accepts several ranges: `Matt 5:3-6; Ps 23:1`.
More than 300 verses is refused. A module that is not public domain gets a warning in the terms only: nothing is
refused.

Answer: one or more paragraphs in **Bible Quote**; the reference is a run with character style **Bible Reference**,
such as `Matthew 6:33 KJV` (display book names, so "3 John", "Revelation", "Psalm 23"; the module's abbreviation),
at the end of the last paragraph or the start of the first. Verse numbers are runs of their own with the character style `Verse Number` (text `33`, then a plain blank, never brackets). Footnotes, Strong's
numbers and headings are left out. Italic words of the translation are `italic` runs. The notice is one line for the
status bar, for example `NKJV: check the terms before you publish this text.` or `ASV: public domain.`

`data` (kept verbatim by mkwrite, returned in edit mode; the keys are stable):

```
{"v":1,"module":"kjv","ref":"Matthew 5:3-6; Psalm 23:1",
 "ranges":[{"book":40,"chapter":5,"verse":3,"endChapter":5,"endVerse":6},
           {"book":19,"chapter":23,"verse":1,"endChapter":23,"endVerse":1}],
 "options":{"numbers":"auto","layout":"one","refpos":"after"}}
```

`book` is 1..66 (Genesis = 1). `verse` 0 means from the start of the chapter, `endVerse` 0 to the end of it. In edit
mode the window starts from this data. If the module is not installed on this computer, the window still opens (so the user
can switch Bible); with `--no-window` it fails with "The module ... is not installed".

### search-verse

"Find Bible Verse...": the user types words (the selected text is the start), the window lists the verses that have them
(at most 50, "refine your search" beyond that), and the ticked verses become the quote. Words use the same rules as MKBible's
search: several words = all of them in the verse, a "quoted phrase", options Word starts (own: owner), Whole words, Match
case, scope whole Bible / OT / NT. When the chosen Bible has no such word, the verses of the fallback Bible (KJV by default,
a setting of MKBible) are found and shown in the chosen Bible; misspelled names get "did you mean". Like Google, a word or phrase in quotes is exactly that (whole words, no other forms; `"love"` finds love and not loved, beloved). Without quotes other forms of a word are found too (loving: love, loved; ran: run; has: hath), and when the words are a subject (anxiety, "when I am afraid") the verses about it come first, marked ◆ in the window and `"topic":true` in `search` (the top level has `"topic":"Anxiety"` or null); exact words (Whole words, Word starts, Match case) turn the forms and subjects off. `NEAR` (capitals) between words or quoted phrases finds them close together in any order (`faith NEAR/3 works`: at most 3 words apart; plain `NEAR` is 5; chains work). `-word` leaves verses with that word out (`-"a phrase"` too; quote a word to leave out only that exact word); `*` is any letters in a word (`lov*`, `*ing`) and `"the * of God"` any one word. A quoted phrase that no verse has as typed is matched loosely (its words in order, other words between them, other forms, a letter wrong): `"fuzzy":true` at the top level of `search`. `search ... --all` (and the All Bibles box in the window; `search.all` in the saved data) looks in every installed Bible: each verse is listed once with the text of the chosen module and `"bibles":["NKJV","KJV",...]`, the verses found in most Bibles first (it takes a few seconds). A Strong's number (`G26`, `h1254`) lists the verses that have it (through the fallback Bible when the chosen one has no numbers) and a place (`John 3:16-17`) lists its verses. Verses from different
places make one quote with several references ("Matthew 5:3-6; Psalm 23:1"). The answer is the same as insert-verse (same
paragraphs, same options) and `data` is the insert-verse data plus
`"search":{"query":"charity","scope":0,"starts":false,"words":false,"case":false}`, so Change opens the window with the
query and the verses ticked. The data also works for insert-verse's Change (it ignores `search`).

The list puts the best known verses first (starred in the window, tick "Well known first" off for Bible order); `search` marks them with `"popular":true` and takes `--bible-order`. `data.search` also keeps `popular`.

Scripts: `mkbiblehelper run search-verse --no-window --module KJV --query charity --pick 1,2` (`--pick all`; default 1;
`--scope all|ot|nt`, `--starts`, `--words`, `--case`, and the insert-verse options).

### search (any program, read only)

`mkbiblehelper search "words" [--module KJV] [--scope all|ot|nt] [--starts] [--words] [--case] [--max 50]` prints one JSON
object: `{"ok":true,"module","query","count","truncated","anyWord","fallback":null|"KJV","suggestions":[...],
"hits":[{"ref":"John 3:16","book":43,"chapter":3,"verse":16,"text":"..."}]}`; `--max` up to 300.

### insert-strongs

Window: the number (G26 for Greek, H1254 for Hebrew; any case, leading zeros allowed), a live status line with the
dictionary's name, three checkboxes (pronunciation, origin "from G25;", KJV usage) and the preview.

Answer: **one paragraph in Dictionary Entry**, runs in this order:

| run text | character style |
|---|---|
| the Greek or Hebrew word, e.g. `ἀγάπη` | `Headword` |
| `G26` | `Strong's Number` (see below) |
| transliteration and pronunciation, e.g. `agápē ag-ah'-pay` | `Pronunciation` (left out when unchecked) |
| `from G25; love, i.e. affection or benevolence; ...: (feast of) charity(-ably), dear, love.` | none (origin, meaning, then `: ` and the KJV usage, each left out when unchecked) |

Blank runs (one space, no style) stand between the first parts. `notice` is `G26: Strong's Greek Dictionary of Bible Words`.

`data`: `{"v":1,"kind":"strongs","number":"G26","options":{"pron":true,"origin":true,"usage":true}}`. Edit mode rebuilds
the entry from it. Entries come from the Strong's dictionaries MKBible uses (Sword StrongsGreek / StrongsHebrew; the
user's choice in MKBible, else the first module with the GreekDef / HebrewDef feature). With none installed the answer
is `{"ok":false,"error":"No Strong's Greek dictionary found. Add the folder ... in MKBible (Settings, Module folders)."}`.
The text is the dictionary's own: the Hebrew one has oddities such as `select6` and `{wood}` words; they are passed
through unchanged.

## What mkwrite should do

Status (mkwrite 0.3.3 development): 1, 2 and 5 are done; 3 is NOT done (mkwrite has no bidirectional text: a Hebrew headword is
drawn with its letters left to right, i.e. reversed; the stored text is correct); 4 is not done.

1. *(done)* **Add a character style `Strong's Number`** to the sample styles (`EnsureSampleStyles`, next to `Bible Reference`).
   Until it exists the number is plain text (unknown character styles are ignored). The apostrophe in the name is a
   plain `'`.
2. *(done: Dictionary Entry now has the optional parts Headword, Strong's number, Pronunciation, Part of speech; only the headword is required)* **Dictionary Entry has a required part "Part of speech"; Strong's entries have none.** Check what mkwrite does with a
   missing required part when the style arranges the parts ("in the order listed"): it must not insert a stray
   separator or refuse. Consider making the part optional, or a dedicated paragraph style for Strong's entries with
   parts Headword, Strong's number, Pronunciation. If the Strong's number becomes a part, tell the helper which style name
   to send (it is one constant in `src/mkbibhelp.pas`).
3. **Hebrew headword direction.** The Hebrew word is right to left; the definition around it is English. Insert `H1254`
   and see how the line looks in the editor, in ODT and in the HTML export (bidi). Greek needs nothing special.
4. **Ordinary tests with the real helper**: insert and Change (edit mode) for both actions, then move the document to
   another computer without the helper or without the Bible (the text stays; the stored source is kept).
5. *(done)* `HELPERS.md` examples still say `mkverse`/"MKBible verses"; the real name is `mkbiblehelper` / "MKBible Helper".
   The helper list is read at start, so mkwrite must be restarted after adding it.

## Open for the helper (found in mkwrite, 2026-12-19)

- *(done in MKBible Helper 0.4.15; update the installed helper)* **NKJV (and probably other modules with paragraph marks) comes as several paragraphs although `layout` is `one`.**
  `echo '{}' | mkbiblehelper run insert-verse --no-window --module NKJV --ref "Matthew 12:36-37"` answers three paragraphs:
  `[36]` alone, then the text of 36 ending in `[37]`, then the text of 37 with the reference. KJV gives one paragraph. mkwrite
  inserts exactly what it is sent, so the breaks come from the helper: the module's own paragraph marks (a paragraph starts
  at verse 36) are turned into paragraphs. With `layout: one` the helper should join them with a space (and keep the verse
  number with its text), and only `layout: verse` should break.
  Fixed: the module's paragraph marks become a space. The quote is one paragraph (`layout: one`) or one paragraph per verse
  (`layout: verse`), and a verse number is never left alone at the end of a paragraph.

- *(done in MKBible Helper 0.4.18; update the installed helper)* **Verse numbers go in their own run with the character style `Verse Number`**
  (requested and decided 2026-12-21: the user leaves all formatting to mkwrite; mkwrite has had the style since 0.3.11).
  The numbers are always sent this way (no brackets, no setting): each number is a run `{"text":"36","style":"Verse Number"}`
  followed by a plain run starting with a blank and the verse text. Text inserted earlier, with `[36]` in plain text, is rebuilt
  with the style when the user uses Change. How a number looks (superscript, grey by default) is changed in mkwrite's Styles
  dialog.

## Testing the helper without mkwrite

`mkbiblehelper run insert-verse --no-window --module KJV --ref "John 3:16"` (also `--numbers auto|yes|no`,
`--layout one|verse`, `--refpos after|before`) and `mkbiblehelper run insert-strongs --no-window --number G26
[--parts pron,origin,usage|none]`, the request JSON on stdin (it may be `{}`), the answer on stdout.
`mkbiblehelper --modules` lists the Bibles it finds. In the mkbible repository `python3 tools/test-helper.py` runs 36
checks of the protocol.

## Later

- Strong's by word: a reference, then a list of the verse's words that carry Strong's numbers to pick from (the mkbible
  side knows them; not started).
- `mkbible --ref "Matthew 6:33"`, so that Ctrl+click on a Bible Reference opens MKBible there (deferred by the user: it
  comes up rarely). It needs the stored `module` and `ranges` above, which are already in `data`.
