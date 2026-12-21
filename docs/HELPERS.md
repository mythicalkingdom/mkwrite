# Helper programs

A helper is a small separate program that adds a feature to mkwrite: inserting Bible verses, dictionary entries,
citations, anything that produces styled text. mkwrite does not need any helper; they only add menu items.

A helper can be written in any language. It talks to mkwrite through its command line, standard input and standard
output, with JSON (UTF-8). Version of the protocol: **1**.

## Setting up (the user's side)

`Helpers > Helper Programs...` edits the file `helpers.txt` in mkwrite's config folder
(`~/.config/mkwrite/helpers.txt`, `%LOCALAPPDATA%\mkwrite\helpers.txt` on Windows):

```
# one command per line; arguments are allowed, quote a path with spaces
command = /usr/bin/mkbiblehelper
command = "C:\Program Files\mkbible\mkbiblehelper.exe"
# a key for an action: <combo> : <helper name>/<action id>
key = Ctrl+Alt+V : MKBible Helper/insert-verse
```

The helpers and their actions appear in the **Helpers** menu the next time mkwrite starts. A key is Ctrl, Alt and/or
Shift plus a letter, digit or F1-F12 (a key with only Shift, or none, is text and is refused). The dialog refuses a key
that a menu item already has. A helper may suggest a key (`"key"` in `describe`); it is used only if the user has not
assigned one and nothing else has it. A helper that is missing or fails to describe itself is just left out.

## The two commands

mkwrite runs the command line from `helpers.txt` with extra arguments.

### `<command> describe`

No input. Prints one JSON object and exits 0 within a few seconds:

```json
{ "protocol": 1,
  "name": "MKBible Helper",
  "actions": [
    { "id": "insert-verse", "label": "Bible Verse...", "edit": true, "key": "Ctrl+Alt+V" }
  ] }
```

- `name`: shown to the user; also the identity stored in the document (do not change it between versions).
- `actions[].id`: stable identifier. `label`: the menu text. `edit`: true if the action can be run again on text it
  inserted (see "edit" below). `key`: optional suggestion.

### `<command> run <action id>`

Reads one JSON object on stdin, does its work (it may open its own window and wait for the user), and prints one JSON
object on stdout. Exit code 0 even for a cancel; a non-zero exit shows the first line of stderr to the user. mkwrite
waits up to ten minutes.

Request:

```json
{ "protocol": 1,
  "action": "insert-verse",
  "mode": "new",
  "selection": "text selected in the document, plain",
  "data": { },
  "paragraphStyles": ["Normal", "Bible Quote", "Heading 1"],
  "characterStyles": ["Bible Reference"] }
```

- `mode`: `"new"` (insert at the caret) or `"edit"` (the user chose Edit Helper Text on text this action inserted;
  `data` is what the helper stored with it, so the helper can start with the old choice filled in).
- `selection` can be used as the starting point (e.g. a typed reference like "Mt 6:33"). When the answer is inserted
  (mode `new`), a selection of up to 200 characters inside one paragraph is replaced by it, with the blanks around it;
  a paragraph that held only the selection is replaced whole. With no selection the text goes after the caret's paragraph.

Answer, success:

```json
{ "ok": true,
  "notice": "KJV: public domain.",
  "data": { "ref": "Matthew 6:33", "module": "KJV", "text": "..." },
  "paragraphs": [
    { "style": "Bible Quote",
      "runs": [
        { "text": "But seek ye first the kingdom of God... " },
        { "text": "Matthew 6:33 KJV", "style": "Bible Reference" } ] } ] }
```

- `paragraphs`: one or more. `style` is a paragraph style name; if the document does not have it, `Normal` is used.
  The sample styles **Bible Quote**, **Bible Reference** (character), **Dictionary Entry**, **Headword**,
  **Pronunciation** and **Part of Speech** (character) are added to the document if missing, so a helper can use them.
  Their parts (e.g. Bible Quote's required Reference) are character-styled runs, as in the example.
  A character style may have **text before and after** (set in the Styles dialog, stored in the ODT as `mkw:text-before`
  and `mkw:text-after`, inherited from the base style): mkwrite puts it round every run a helper sends in that style, as
  ordinary text (a run that already starts and ends with it is left alone). So a helper sends just the digits of a verse
  number in **Verse Number**, and the user decides about the brackets.
- `runs[]`: `text`; optional `style` (character style name, ignored if unknown); optional `bold`, `italic`,
  `underline`, `strike` (booleans). Line breaks in `text` become spaces: use more paragraphs.
- `data`: anything (JSON). mkwrite stores it **verbatim in the document** with the paragraphs (see below) and hands it
  back in `edit` mode. Keep it small and self-describing: module, book, chapter, verse range, and what is needed to
  rebuild the text.
- `notice`: optional short text shown in mkwrite's status bar after inserting (no dialog opens). Best for a one-line
  reminder; a helper that has a window should show the full terms (e.g. what the module's licence says) there, before the
  user chooses, and may leave `notice` out.

Cancel: `{ "ok": false, "cancelled": true }` (nothing changes, no message).
Failure: `{ "ok": false, "error": "Module KJV not found" }`.

### Edit

`Helpers > Edit Helper Text...` with the caret in inserted text runs the same action with `"mode": "edit"` and the stored
`data`; the answer replaces all the paragraphs of that insertion (neighbouring paragraphs with the same stored source).
Only actions with `"edit": true` can be edited this way. If the helper is not set up on this computer, the text stays as
it is: it is ordinary text and the stored source is just kept.

## Programs with slides (mkpresent)

The same helper works in mkwrite and mkpresent. mkpresent adds optional fields; a helper that ignores them works as
before (the protocol version stays 1, and mkwrite ignores them).

Request: `"program": "mkpresent"`, and `"slide": {"index": 3, "layouts": ["Title Slide", "Scripture", ...]}` (the slide
being edited and the layouts of the deck).

Reply: besides (or instead of) `paragraphs`, a helper may answer with `"slides"`, when it knows where the slides should
break (a song helper that knows verse and chorus):

    "slides": [ { "layout": "Scripture",
                  "placeholders": { "body": [<paragraph>, ...], "footer": [<paragraph>, ...] },
                  "notes": [<paragraph>, ...] } ]

A paragraph is as in `paragraphs`. mkpresent uses `slides` when it is there and spreads `paragraphs` over slides as the user
chooses. A helper that wants to work in both programs answers with `paragraphs` only.

## Where the parts go

The style decides the order, not the helper: in `Style > Styles...`, the parts list of a style (e.g. Bible Quote's
Reference, or a Dictionary Entry's Headword, Pronunciation and Part of speech) also has a row "[ the text of the entry ]"
for everything that is not a part. With "Text from a helper: in the order listed", mkwrite puts the components in the
order of the list (Up and Down move a row, the text row included), with each row's *Separator after* between it and the
next one (empty = one space). Parts the helper did not send are skipped, with their separators. For a passage of several
paragraphs, what stands before the text goes to the start of the first paragraph and what stands after it to the end of
the last. Blanks the helper put around parts are dropped. "As it was sent" (the default) leaves the helper's order. So a
helper just marks each part with its character style and need not offer an order option.

## What is stored in the document

Each inserted paragraph gets a source: `{"helper": <name>, "action": <id>, "data": <data>}`. In an ODT file it is the
attribute `mkw:source` on the `text:p` (namespace `urn:mkwrite:extensions:1.0`); other programs ignore it. Typing in the
paragraph keeps it; splitting a paragraph keeps it on the first part. HTML export writes `data-source`.

## Notes for helper authors

- Print only the JSON on stdout (logs to stderr). Read all of stdin.
- A helper that opens a window must exit when the window closes; mkwrite stays responsive while it waits.
- Test without mkwrite: `echo '{"protocol":1,"action":"x","mode":"new"}' | ./helper run x`. `tests/data/fakehelper.sh`
  in mkdoc (the `mkdoc` submodule, where the helper code `uHelper` lives) is a complete example, and its `tests/helper_test.pas` shows how mkwrite uses it.
- Not in version 1: inline images, tables, footnotes, superscript. A cross-reference link scheme (Ctrl+click on a verse
  reference opening the Bible program) is planned.
