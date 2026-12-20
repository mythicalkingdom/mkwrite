unit uRich;
{$mode objfpc}{$H+}
{ Rich text document model for mkwrite. No GUI dependencies.

  A document has a style sheet and a list of paragraphs.

  Styles are named, have a kind (paragraph or character), may be based on another style, may name the style that
  follows after Enter, and carry a semantic Role (an open string: 'title', 'heading', 'body', 'quote', or one of your
  own such as 'bible-quote') and an outline level. A style also keeps an open list of extra key/value pairs, so
  properties this program does not know survive a load and save.

  A paragraph names its paragraph style and may carry direct paragraph properties that override it. A run is text
  with a character style name and direct character properties. Direct properties are *overrides*: they say only
  what differs from the style, so restyling changes all text that uses the style, and the text keeps knowing what
  it is. What is shown is the resolution: document defaults, then the paragraph style chain, then the character
  style chain, then direct properties (ResolveRun, ParaStyle).

  Adjacent runs with equal format are always merged and empty runs dropped, except that an empty paragraph keeps one
  empty run so it remembers the format typing should continue with.

  Text is UnicodeString (UTF-16); positions are (paragraph, UTF-16 unit offset). In text passed in or out, #10
  separates paragraphs. Sizes are in half points, indents and spacing in twips (1/20 pt), colors are $RRGGBB.

  Every text or paragraph edit goes through ReplaceParas, which records the paragraphs it replaces, so Undo / Redo
  are exact. A change of the style sheet (ApplyStyleSheet) is one undo step that restores the whole sheet and the
  style names of all paragraphs; single DefineStyle / RemoveStyle calls are not undoable. }

interface

uses SysUtils, Classes, uImage;

type
  TFontFlag = (ffBold, ffItalic, ffUnderline, ffStrike, ffSuper, ffSub);     { ffSuper and ffSub: raised or lowered, smaller; not both }
  TFontFlags = set of TFontFlag;

  { fully resolved character attributes, what is drawn }
  TCharAttrs = record
    FontName: string;
    SizeHalfPt: Integer;
    Flags: TFontFlags;
    Color: Cardinal;
    Highlight: Cardinal;     { the marker pen: 0 = none, else HighlightOn or $RRGGBB }
    Rise: Integer;           { set by the layout for raised and lowered text: pixels above the baseline (below if negative); SizeHalfPt is then already the smaller size }
  end;

  TCharField = (cfName, cfSize, cfColor, cfBold, cfItalic, cfUnderline, cfStrike, cfHighlight, cfSuper, cfSub);
  TCharFields = set of TCharField;

  { character properties where each field may be unset (inherit): a field counts only if it is in Has }
  TCharProps = record
    Has: TCharFields;
    FontName: string;
    SizeHalfPt: Integer;
    Flags: TFontFlags;      { for a flag field in Has: the flag is on when it is in Flags, off when not }
    Color: Cardinal;
    Highlight: Cardinal;    { in Has with 0: no highlight (even if the style has one) }
  end;

const
  HighlightOn = $01000000;       { set in TCharAttrs.Highlight when there is a highlight: the colour is in the low 24 bits }

type
  TParaAlign = (pgLeft, pgCenter, pgRight, pgJustify);
  TBorderSide = (bsTop, bsBottom, bsLeft, bsRight);
  TBorderSides = set of TBorderSide;

  { a paragraph can be an item of a list: bulleted or numbered, nested up to MaxListLevel. The marker (bullet or
    number) is not text; the layout works it out from the paragraphs before. Items that follow each other form a list;
    a paragraph that is not a list item ends it. }
  TListKind = (lkNone, lkBullet, lkNumber);
  { how the items of a numbered list are numbered; lfAuto follows the level: 1. a. i. 1. ... }
  TListFormat = (lfAuto, lfDecimal, lfDecimalParen, lfLowerAlpha, lfLowerAlphaParen, lfUpperAlpha, lfUpperRoman, lfLowerRoman);

  { a tab stop: Pos twips from the left edge of the text area (not from the indent). Beyond the last stop the default stops
    come every DefaultTabTwips. }
  TTabAlign = (taLeft, taCenter, taRight, taDecimal);
  TTabLeader = (tlNone, tlDots, tlDashes, tlLine);   { what fills the space before the stop }
  TTabStop = record
    Pos: Integer;
    Align: TTabAlign;
    Leader: TTabLeader;
  end;
  TTabArray = array of TTabStop;

  { fully resolved paragraph properties }
  TParaStyle = record
    Align: TParaAlign;
    LeftIndent, FirstIndent, RightIndent: Integer;   { twips; FirstIndent is relative to LeftIndent }
    SpaceBefore, SpaceAfter: Integer;                { twips }
    LinePercent: Integer;                            { 100 = single }
    BreakBefore: Boolean;                            { start a new page }
    ColBreak: Boolean;                               { start a new column (or the next page after the last column) }
    SectCols: Integer;                               { > 0: a new section starts here, on a new page, with this many text columns }
    Borders: TBorderSides;                           { lines around the paragraph }
    BorderColor: Cardinal;                           { $RRGGBB }
    Shade: Cardinal;                                 { the background: 0 = none, else HighlightOn or $RRGGBB }
    KeepNext: Boolean;                               { stay on the same page as the next paragraph or table or picture line }
    ListKind: TListKind;
    ListLevel: Integer;                              { 0 .. MaxListLevel }
    ListFormat: TListFormat;                         { numbered items }
    ListBullet: WideChar;                            { bulleted items: the bullet, #0 = by level }
    ListStart: Integer;                              { 0 = follow the item before; N > 0 = this item is number N (a new list
                                                       starts here); -1 = go on from the last list at this level }
    Tabs: TTabArray;                                 { sorted by Pos; a paragraph that sets tabs replaces those of its style }
  end;

  TParaField = (pfAlign, pfLeft, pfFirst, pfRight, pfBefore, pfAfter, pfLine, pfBreak, pfList, pfKeep, pfListFmt, pfListStart, pfTabs, pfColBreak, pfBorder, pfShade, pfSection);
  TParaFields = set of TParaField;

  TParaProps = record
    Has: TParaFields;
    V: TParaStyle;
  end;

  { page size and margins of the document, in twips }
  TPageSetup = record
    Width, Height: Integer;
    MarginTop, MarginBottom, MarginLeft, MarginRight: Integer;
    HeaderDistance, FooterDistance: Integer;     { from the page edge to the header / footer }
    DifferentFirst: Boolean;     { page 1 has a header and footer of its own }
    OddEven: Boolean;            { even pages have a header and footer of their own }
    Columns: Integer;            { text columns on the page; 0 or 1 = one }
    ColumnGap: Integer;          { the room between columns, twips; 0 = half an inch }
  end;

  TStyleKind = (skParagraph, skCharacter);
  TRichDoc = class;
  TDocArray = array of TRichDoc;

  TExtra = record
    Key, Value: string;
  end;

  { a named part a paragraph of some style is made of, marked in the text by a character style (the parts of a
    dictionary entry: Headword, Part of speech, Definition) }
  TStylePart = record
    Name: string;
    CharStyle: string;
    Required: Boolean;
    Separator: string;       { the text between this part and the next component, when the style arranges (UTF-8); '' = one space }
  end;
  TStylePartArray = array of TStylePart;
  TNameList = array of string;

  TStyleDef = record
    Name: string;
    Kind: TStyleKind;
    BasedOn: string;
    NextStyle: string;       { paragraph styles: the style of the paragraph made by Enter at the end }
    Role: string;            { semantic meaning, open: 'title', 'heading', 'body', 'quote', 'bible-quote', ... }
    OutlineLevel: Integer;   { 0 = not in the outline, 1..9 = heading level }
    Char: TCharProps;
    Para: TParaProps;        { paragraph styles only }
    Parts: TStylePartArray;  { paragraph styles: the parts a paragraph of this style is made of }
    { Arrange: text that arrives from a helper program is put in the order of Parts, the text itself (everything that is
      not a part) standing at BodyIndex (0 = before the first part, Length(Parts) = after the last), with each
      component's Separator after it. Without Arrange it stays as the helper sent it. }
    Arrange: Boolean;
    BodyIndex: Integer;
    BodySeparator: string;
    Extra: array of TExtra;
  end;

  TStyleDefArray = array of TStyleDef;
  TStyleRename = record
    OldName, NewName: string;
  end;
  TStyleRenames = array of TStyleRename;

  { a field is one placeholder character in the text that shows a value computed at layout time: the page number
    or the page count, in headers and footers }
  TFieldKind = (fkNone, fkPage, fkPages, fkNote);

  { how a picture sits: in the line like a letter, or floating to the left or right with the text of its paragraph wrapped
    around it (it is anchored at the top of that paragraph, the way CSS float works) }
  TImageWrap = (iwInline, iwLeft, iwRight);

  TRunFormat = record
    Style: string;           { character style name, '' = none }
    Props: TCharProps;
    Field: TFieldKind;       { fkNone for ordinary text; a field run is always exactly one character, FieldChar }
    Image: Integer;          { 0 = text; else the number of a picture of the document (AddImage): a run is then exactly one character, ImageChar }
    ImgW, ImgH: Integer;     { the size the picture is shown at, in twips }
    Wrap: TImageWrap;        { iwInline unless the picture floats }
    Note: string;            { for fkNote: the text of the footnote (UTF-8); the number is that of the marker's place in the document }
    Link: string;            { target of a hyperlink (an address, UTF-8), '' = not a link; looks come from the character style Hyperlink }
  end;

  { a picture kept in the document file: the bytes of a PNG or JPEG file }
  TDocImage = record
    Data: RawByteString;
    Mime: string;            { image/png or image/jpeg }
    PxW, PxH: Integer;       { size in pixels }
    Alt: string;             { text for those who cannot see it (UTF-8) }
  end;

  TRun = record
    Text: UnicodeString;
    Fmt: TRunFormat;
  end;
  TRunArray = array of TRun;

  { A table is a run of ordinary paragraphs that know which cell they are in: row by row, cell by cell, each cell with
    one or more paragraphs. So positions, editing and undo work as everywhere else. The properties of the whole table
    sit on the first paragraph of the first cell. Table 0 means not in a table. A table is never directly followed by
    another table (a paragraph in between), and cannot be inside a table cell. }
  TCellRef = record
    Table, Row, Col: Integer;
    Span: Integer;               { columns the cell covers, from Col on; 0 or 1 for an ordinary cell. The cells it covers have no paragraphs. }
  end;

  TTableProps = record
    Cols: array of Integer;      { column widths in twips; the number of columns }
    HeaderRows: Integer;         { rows repeated at the top of each page the table continues on }
    Borders: Boolean;            { a thin line around every cell }
  end;

  TPara = record
    StyleName: string;
    Direct: TParaProps;
    Runs: TRunArray;
    Cell: TCellRef;
    Tbl: TTableProps;            { only on the first paragraph of the first cell }
    Bookmark: string;            { a name links of the form #name jump to, '' = none (UTF-8) }
    Source: string;              { where the text came from, for a helper program to refresh it: JSON (UTF-8), '' = typed here }
  end;
  TParaArray = array of TPara;

  TDocPos = record
    Para, Offset: Integer;
  end;

const
  FieldChar: WideChar = '#';
  ImageChar: WideChar = #$FFFC;

type
  TUndoEntry = record
    First: Integer;       { first paragraph replaced }
    Old: TParaArray;      { what was there before }
    NewCount: Integer;    { how many paragraphs replaced it }
    { a snapshot entry (a change of the style sheet): the whole sheet and all paragraphs of the document and of its
      header and footer; Old and NewCount then describe the paragraphs of the document }
    Snap: Boolean;
    Sheet: TStyleDefArray;
    HeadP, FootP: TParaArray;
    HasHead, HasFoot: Boolean;
  end;
  TUndoStack = array of TUndoEntry;

  TRichDoc = class
  private
    FParas: TParaArray;
    FStyles: array of TStyleDef;
    FUndo, FRedo: TUndoStack;
    FGroupSnap: TUndoEntry;
    FGroupMark, FGroupDepth: Integer;
    FDefault: TCharAttrs;
    FDefaultStyle: TParaStyle;
    FOnChange: TNotifyEvent;
    FCoalesce: Boolean;
    FPage: TPageSetup;
    FRoot: TRichDoc;             { nil for the document; the document for its header and footer }
    FHeader, FFooter: TRichDoc;
    FExtra: array[0..3] of TRichDoc;     { header and footer of the first page, then of the even pages }
    FStoryStyle: string;
    FImages: array of TDocImage;     { only on the document: headers and footers use its pictures }
    function GetExtra(k: Integer): TRichDoc;
    function Root: TRichDoc;
    function GetDefault: TCharAttrs;
    procedure SetDefault(const v: TCharAttrs);
    function GetDefaultStyle: TParaStyle;
    procedure SetDefaultStyle(const v: TParaStyle);
    function GetPage: TPageSetup;
    function GetHeader: TRichDoc;
    function GetFooter: TRichDoc;
    function InsertRaw(p: TDocPos; const s: UnicodeString; const Fmt: TRunFormat): TDocPos;
    procedure SetPage(const v: TPageSetup);
    procedure RawSplice(First, Count: Integer; const NewParas: TParaArray);
    procedure ReplaceParas(First, OldCount: Integer; const NewParas: TParaArray);
    procedure Swap(var From, ToStack: TUndoStack);
    function TakeSnapshot: TUndoEntry;
    procedure ApplySnapshot(const E: TUndoEntry);
    procedure FixStyleRefs(var P: TPara; const Renames: TStyleRenames);
    function MapStyle(const n: string; const Renames: TStyleRenames): string;
    procedure Changed;
    function NewEmptyPara(const StyleName: string; const Fmt: TRunFormat): TPara;
    procedure Chain(const Name: string; Kind: TStyleKind; out Idx: array of Integer; out N: Integer);
  public
    constructor Create;
    constructor CreateStory(ARoot: TRichDoc; const StoryStyle: string);   { a header or footer: shares styles and page setup }
    destructor Destroy; override;
    procedure Clear;                      { one empty paragraph, default styles, no undo }

    property DefaultAttrs: TCharAttrs read GetDefault write SetDefault;
    property DefaultStyle: TParaStyle read GetDefaultStyle write SetDefaultStyle;
    property OnChange: TNotifyEvent read FOnChange write FOnChange;
    { while True, an edit that replaces exactly the paragraphs the previous edit produced is merged into it, so a run
      of typed characters undoes as one step }
    property Coalesce: Boolean read FCoalesce write FCoalesce;
    property PageSetup: TPageSetup read GetPage write SetPage;
    procedure SetPageQuiet(const v: TPageSetup);
    property Header: TRichDoc read GetHeader;       { created on first use; paragraphs of its own, same styles }
    property Footer: TRichDoc read GetFooter;
    { headers and footers for page 1 (with PageSetup.DifferentFirst) and for even pages (with PageSetup.OddEven); the
      Header and Footer above are for all the other pages }
    property HeaderFirst: TRichDoc index 0 read GetExtra;
    property FooterFirst: TRichDoc index 1 read GetExtra;
    property HeaderEven: TRichDoc index 2 read GetExtra;
    property FooterEven: TRichDoc index 3 read GetExtra;
    function HeaderFor(Page: Integer): TRichDoc;    { the header of a page (1 = first), nil when it has none }
    function FooterFor(Page: Integer): TRichDoc;
    function HeaderStories: TDocArray;              { all the non-empty headers that can show on some page }
    function FooterStories: TDocArray;
    function HasHeader: Boolean;                    { has any text }
    function HasFooter: Boolean;
    function IsEmpty: Boolean;                      { one empty paragraph }

    { style sheet }
    procedure ResetStyles;                { the built-in styles: Normal, Title, Heading 1..6, Quote, Emphasis, Strong, List Bullet, List Number }
    { example styles that show how a paragraph style can contain parts:
      Bible Quote       (paragraph, indented italic quote)  part: Reference -> Bible Reference (required)
      Dictionary Entry  (paragraph, hanging indent)         parts: Headword (required), Strong's Number, Part of Speech,
                                                            Pronunciation (all optional) -> character styles of the same names }
    procedure DefineSampleStyles;
    procedure EnsureSampleStyles;                                { the sample styles this document does not have yet }
    function StyleCount: Integer;
    function StyleAt(i: Integer): TStyleDef;
    function StyleSheet: TStyleDefArray;
    { replace the whole style sheet as one undoable step. Renames lists styles whose names changed (old -> new):
      paragraphs, runs and the references between styles follow them. A style that is gone and not renamed is
      replaced in paragraphs by Normal (paragraph styles) or by no style (character styles). }
    procedure ApplyStyleSheet(const Sheet: TStyleDefArray; const Renames: TStyleRenames);
    { make the styles match what the text looks like now ("update style from selection"), as one undoable step.
      - A selection inside the runs of one character style: that character style takes the formatting the selected runs
        have in common, and they lose it as direct formatting.
      - Otherwise the paragraph (the first one of the selection): the paragraph style takes the paragraph's direct
        paragraph properties and the formatting that all its plain runs have in common; each part of the style (a
        character style named in the style's Parts, e.g. the reference of a Bible quote) takes what its runs have in
        common. Character styles that are not parts are left alone, and so is formatting that varies within a group.
      The plain text and the paragraph look the same afterwards; the parts and other character styles inside the paragraph
      now also inherit what went into the paragraph style, as styles nested in a paragraph do. False if there was
      nothing to update; Summary says what happened. }
    function UpdateStyleFromSelection(A, B: TDocPos; out Summary: string): Boolean;
    function FindStyle(const Name: string; out Idx: Integer): Boolean;
    procedure DefineStyle(const s: TStyleDef);   { adds, or replaces the style of that name }
    procedure RemoveStyle(const Name: string);   { text that used it falls back to the defaults, the name is kept }
    function StyleRole(const Name: string): string;          { own or inherited }
    function StyleOutline(const Name: string): Integer;
    function StyleIsA(const Name, Ancestor: string): Boolean;   { Name is Ancestor or based on it }
    { puts the parts of paragraphs that come from a helper where their styles say (start or end, with the separator) }
    procedure ArrangeParts(var Paras: TParaArray);
    function StyleParts(const Name: string): TStylePartArray;   { own parts, else those of the nearest base }
    function ParaMissingParts(i: Integer): TNameList;           { required parts the paragraph does not have }
    procedure ClearStyles;                                      { no styles at all, for loading a file }

    { reading }
    function ParaCount: Integer;
    function ParaAt(i: Integer): TPara;
    procedure ReplaceAll(const Paras: TParaArray);     { the whole content, e.g. from a file; clears undo }
    function ParaLength(i: Integer): Integer;
    function ParaText(i: Integer): UnicodeString;
    function ParaStyle(i: Integer): TParaStyle;        { resolved }
    function ParaStyleName(i: Integer): string;
    function ParaDirect(i: Integer): TParaProps;
    function ParaRole(i: Integer): string;
    function RunCount(i: Integer): Integer;
    function Run(i, j: Integer): TRun;
    function ResolveRun(i, j: Integer): TCharAttrs;
    function ResolveFormat(i: Integer; const f: TRunFormat): TCharAttrs;
    function Clamp(p: TDocPos): TDocPos;
    { ---- tables (see TCellRef) }
    function InTable(Para: Integer): Boolean;
    function TableExtent(Para: Integer; out First, Last: Integer): Boolean;   { the paragraphs of the table Para is in }
    function TableProps(Para: Integer): TTableProps;
    function TableRows(Para: Integer): Integer;
    { a new table of Rows x Cols cells after paragraph After (not in a table); the paragraph that starts it, or -1 }
    function InsertTable(After, Rows, Cols: Integer): Integer;
    { the Rows * Cols paragraphs from First on, taken row by row, become the cells of a table, one paragraph each }
    function ConvertToTable(First, Rows, Cols, HeaderRows: Integer): Integer;
    function TableInsertRow(Para: Integer; Below: Boolean): Integer;          { the first paragraph of the new row; -1 if not in a table }
    function TableInsertColumn(Para: Integer; Right: Boolean): Integer;
    function TableDeleteRow(Para: Integer): Integer;                         { a paragraph to put the caret in afterwards }
    function TableDeleteColumn(Para: Integer): Integer;
    { the cells from the one Para1 is in to the one Para2 is in (the same row; the same paragraph means the cell and the one after it)
      become one cell with all their text; the paragraph it starts with, or -1 }
    function TableMerge(Para1, Para2: Integer): Integer;
    function TableSplit(Para: Integer): Integer;                              { a merged cell becomes cells again }
    function CellSpan(Para: Integer): Integer;                                { columns the cell Para is in covers (1 for an ordinary one) }
    function TableDelete(Para: Integer): Integer;
    procedure SetTableProps(Para: Integer; const Props: TTableProps);
    function NextCell(Para: Integer; Forward: Boolean): Integer;             { first paragraph of the neighbouring cell, or -1 }
    function CellStart(Para: Integer): Integer;                              { first paragraph of the cell Para is in }
    function Compare(a, b: TDocPos): Integer;
    function DocEnd: TDocPos;
    function FormatAt(p: TDocPos): TRunFormat;     { what typing at p would get: the character before p }
    function EffectiveAt(p: TDocPos): TCharAttrs;  { FormatAt, resolved }
    { does the paragraph style (or the character style) say what the font is? Then that style controls it }
    function StyleSetsFont(const PStyle, CStyle: string): Boolean;
    function GetText(a, b: TDocPos): UnicodeString;
    function PlainText: UnicodeString;

    { editing; formats are kept consistent, undo is recorded }
    procedure SetPlainText(const s: UnicodeString);
    function InsertText(p: TDocPos; const s: UnicodeString; const Fmt: TRunFormat): TDocPos;  { returns the end }
    { pictures: AddImage keeps the bytes (0 if they are not a PNG or JPEG file); InsertImage puts one in the text at a
      size in twips (0 = its natural size at 96 dpi, made to fit MaxW if that is above 0) }
    function AddImage(const Data: RawByteString; const Alt: string): Integer;
    function ImageCount: Integer;
    function ImageAt(Id: Integer): TDocImage;
    procedure SetImageAlt(Id: Integer; const Alt: string);
    procedure ClearImages;
    function InsertImage(p: TDocPos; Id, WTw, HTw: Integer; const Fmt: TRunFormat): TDocPos;
    { a different size for the picture at p (a run of one character) }
    procedure ResizeImage(p: TDocPos; WTw, HTw: Integer);
    procedure SetImageWrap(p: TDocPos; Wrap: TImageWrap);      { the picture at p floats or sits in the line }
    function InsertField(p: TDocPos; Kind: TFieldKind; const Fmt: TRunFormat): TDocPos;
    { a footnote marker at p with the given text }
    function InsertNote(p: TDocPos; const Text: string): TDocPos;
    { the text of the footnote whose marker is the character before or after p (or at p); '' and False when there is none }
    function NoteAt(p: TDocPos; out Start: TDocPos; out Text: string): Boolean;
    procedure SetNoteText(Start: TDocPos; const Text: string);
    procedure DeleteRange(a, b: TDocPos);
    { a copy of the text from a to b with its formats and the style of its paragraphs (not the table it was in), and
      putting such a copy in at p; returns the end of what was put in }
    { search: the next match at or after From (before From when Backward), within one paragraph; goes round the end
      of the document when Wrapped may be set }
    function FindText(const Needle: UnicodeString; From: TDocPos; Backward, MatchCase, WholeWord: Boolean;
      out A, B: TDocPos; out Wrapped: Boolean): Boolean;
    { replace one match (keeping the format of its first character); ReplaceAll returns how many, as one undo step }
    function ReplaceMatch(A, B: TDocPos; const Repl: UnicodeString): TDocPos;
    function ReplaceAll(const Needle, Repl: UnicodeString; MatchCase, WholeWord: Boolean): Integer;
    function Slice(a, b: TDocPos): TParaArray;
    function InsertParas(p: TDocPos; const Paras: TParaArray): TDocPos;
    { take paragraphs away (never all of them, and not those of a table): False if that is not possible }
    function DeleteParas(First, Count: Integer): Boolean;
    { edits between BeginGroup and EndGroup are one step of undo }
    procedure BeginGroup;
    procedure EndGroup;
    { overlay direct character properties on a range; Drop removes direct properties of those fields }
    procedure ApplyChar(a, b: TDocPos; const Props: TCharProps; Drop: TCharFields = []);
    procedure SetCharStyle(a, b: TDocPos; const Name: string);
    { make the text from a to b a hyperlink to URL (it gets the character style Hyperlink), or with '' not a link }
    procedure SetLink(a, b: TDocPos; const URL: string);
    { bookmarks: a name on a paragraph (a name is on one paragraph only; setting it again moves it) }
    procedure SetBookmark(Para: Integer; const Name: string);    { '' takes the paragraph's bookmark away }
    function ParaBookmark(Para: Integer): string;
    function FindBookmark(const Name: string): Integer;          { the paragraph, or -1 }
    { the source of a paragraph: what a helper program put there (see docs/HELPERS.md); '' takes it away }
    procedure SetParaSource(Para: Integer; const Src: string);
    function ParaSource(Para: Integer): string;
    { whole paragraphs put in the place of OldCount paragraphs from First (one undo step): what a helper program inserts }
    procedure ReplaceBlock(First, OldCount: Integer; const Paras: TParaArray);
    function BookmarkNames: TNameList;                           { in document order }
    function LinkAt(p: TDocPos): string;                     { the link the caret at p is in or at the edge of }
    function LinkInside(p: TDocPos): Boolean;                { p is between two characters of one link }
    function LinkRange(p: TDocPos; out a, b: TDocPos): Boolean;   { the whole link at p }
    procedure ApplyPara(FirstPara, LastPara: Integer; const Props: TParaProps; Drop: TParaFields = []);
    procedure SetParaStyle(FirstPara, LastPara: Integer; const Name: string; ClearDirect: Boolean = True);

    function CanUndo: Boolean;
    function CanRedo: Boolean;
    procedure Undo;
    procedure Redo;
    procedure ClearUndo;
  end;

function DocPos(Para, Offset: Integer): TDocPos;
function SameCell(const a, b: TCellRef): Boolean;
function AttrsEqual(const a, b: TCharAttrs): Boolean;
function PropsEqual(const a, b: TCharProps): Boolean;
const
  DefaultTabTwips = 720;                 { default tab stops: every half inch }

function TabsEqual(const a, b: TTabArray): Boolean;
procedure SortTabs(var Tabs: TTabArray);     { by position; stops at the same place keep the last }
function ParaPropsEqual(const a, b: TParaProps): Boolean;
function FormatEqual(const a, b: TRunFormat): Boolean;
function EmptyFormat: TRunFormat;
function PropsFont(const Name: string): TCharProps;
function PropsSize(HalfPt: Integer): TCharProps;
function PropsColor(Color: Cardinal): TCharProps;
{ the marker pen in Color ($RRGGBB); no highlight is Has = [cfHighlight] with 0, so PropsHighlight(0) takes a highlight away }
function PropsHighlight(Color: Cardinal): TCharProps;
function PropsFlag(f: TFontFlag; On: Boolean): TCharProps;
function ParaAlign(a: TParaAlign): TParaProps;
function FlagField(f: TFontFlag): TCharField;
const
  MaxListLevel = 8;
  ListIndent = 360;       { twips a list level is indented by, and the width of the marker area }

{ the marker of the n-th item (1-based) of a list of this kind at this level: 1. a. i. for numbers, bullets alternate }
function ListMarkerText(Kind: TListKind; Level, N: Integer): UnicodeString;
{ the marker with a format and bullet of the item's own (lfAuto and #0 = by level) }
function ListMarker(Kind: TListKind; Level, N: Integer; Fmt: TListFormat; Bullet: WideChar): UnicodeString;
function LetterPage: TPageSetup;
function A4Page: TPageSetup;
{ the page setup to print with: Paper 0 = as the document has it, 1 Letter, 2 Legal, 3 A4, 4 A5; Orient 0 = as the document has it
  (portrait for a paper chosen), 1 portrait, 2 landscape. The margins stay. }
function PageSetupFor(const Base: TPageSetup; Paper, Orient: Integer): TPageSetup;
function OverlayChar(const base, over: TCharProps; Drop: TCharFields): TCharProps;
procedure ResolveCharInto(var a: TCharAttrs; const p: TCharProps);
procedure ResolveParaInto(var s: TParaStyle; const p: TParaProps);

implementation

uses Math;

const
  HyperlinkStyle = 'Hyperlink';
  FlagFields: array[TFontFlag] of TCharField = (cfBold, cfItalic, cfUnderline, cfStrike, cfSuper, cfSub);
  MaxChain = 16;

{ ===================================================================== small helpers }

function SameCell(const a, b: TCellRef): Boolean;
begin
  Result := (a.Table = b.Table) and (a.Row = b.Row) and (a.Col = b.Col);
end;

function DocPos(Para, Offset: Integer): TDocPos;
begin
  Result.Para := Para;
  Result.Offset := Offset;
end;

function FlagField(f: TFontFlag): TCharField;
begin
  Result := FlagFields[f];
end;

function AttrsEqual(const a, b: TCharAttrs): Boolean;
begin
  Result := (a.SizeHalfPt = b.SizeHalfPt) and (a.Flags = b.Flags) and (a.Color = b.Color) and (a.Highlight = b.Highlight) and (a.Rise = b.Rise) and (a.FontName = b.FontName);
end;

{ only fields in Has count; flag bits of fields not in Has are ignored }
function PropsEqual(const a, b: TCharProps): Boolean;
var
  f: TFontFlag;
begin
  Result := False;
  if a.Has <> b.Has then Exit;
  if (cfName in a.Has) and (a.FontName <> b.FontName) then Exit;
  if (cfSize in a.Has) and (a.SizeHalfPt <> b.SizeHalfPt) then Exit;
  if (cfColor in a.Has) and (a.Color <> b.Color) then Exit;
  if (cfHighlight in a.Has) and (a.Highlight <> b.Highlight) then Exit;
  for f := Low(TFontFlag) to High(TFontFlag) do
    if (FlagFields[f] in a.Has) and ((f in a.Flags) <> (f in b.Flags)) then Exit;
  Result := True;
end;

function ListMarker(Kind: TListKind; Level, N: Integer; Fmt: TListFormat; Bullet: WideChar): UnicodeString;
const
  RomanV: array[0..12] of Integer = (1000, 900, 500, 400, 100, 90, 50, 40, 10, 9, 5, 4, 1);
  RomanS: array[0..12] of string = ('m', 'cm', 'd', 'cd', 'c', 'xc', 'l', 'xl', 'x', 'ix', 'v', 'iv', 'i');
var
  r, suffix: string;
  k, q: Integer;
  how: Integer;                  { 0 decimal, 1 alphabetic, 2 roman }
  upper: Boolean;
begin
  case Kind of
    lkBullet:
      if Bullet <> #0 then Result := Bullet
      else if Level mod 2 = 0 then Result := #$2022 else Result := #$2013;
    lkNumber:
      begin
        if N < 1 then N := 1;
        suffix := '.';
        upper := False;
        case Fmt of
          lfDecimal: how := 0;
          lfDecimalParen: begin how := 0; suffix := ')'; end;
          lfLowerAlpha: how := 1;
          lfLowerAlphaParen: begin how := 1; suffix := ')'; end;
          lfUpperAlpha: begin how := 1; upper := True; end;
          lfUpperRoman: begin how := 2; upper := True; end;
          lfLowerRoman: how := 2;
        else
          how := Level mod 3;                  { automatic: 1. a. i. }
        end;
        r := '';
        case how of
          0: r := IntToStr(N);
          1:
            begin
              k := N;
              while k > 0 do
              begin
                r := Chr(Ord('a') + (k - 1) mod 26) + r;
                k := (k - 1) div 26;
              end;
            end;
        else
          k := N;
          if k > 3999 then k := 3999;
          for q := 0 to High(RomanV) do
            while k >= RomanV[q] do begin r := r + RomanS[q]; Dec(k, RomanV[q]); end;
        end;
        if upper then r := UpperCase(r);
        Result := UnicodeString(r + suffix);
      end;
  else
    Result := '';
  end;
end;

function ListMarkerText(Kind: TListKind; Level, N: Integer): UnicodeString;
begin
  Result := ListMarker(Kind, Level, N, lfAuto, #0);
end;

procedure SortTabs(var Tabs: TTabArray);
var
  i, j, n: Integer;
  t: TTabStop;
begin
  for i := 1 to High(Tabs) do
  begin
    t := Tabs[i];
    j := i - 1;
    while (j >= 0) and (Tabs[j].Pos > t.Pos) do begin Tabs[j + 1] := Tabs[j]; Dec(j); end;
    Tabs[j + 1] := t;
  end;
  n := 0;
  for i := 0 to High(Tabs) do
    if (n > 0) and (Tabs[n - 1].Pos = Tabs[i].Pos) then Tabs[n - 1] := Tabs[i]
    else begin Tabs[n] := Tabs[i]; Inc(n); end;
  SetLength(Tabs, n);
end;

function TabsEqual(const a, b: TTabArray): Boolean;
var
  i: Integer;
begin
  Result := False;
  if Length(a) <> Length(b) then Exit;
  for i := 0 to High(a) do
    if (a[i].Pos <> b[i].Pos) or (a[i].Align <> b[i].Align) or (a[i].Leader <> b[i].Leader) then Exit;
  Result := True;
end;

function ParaPropsEqual(const a, b: TParaProps): Boolean;
begin
  Result := False;
  if a.Has <> b.Has then Exit;
  if (pfAlign in a.Has) and (a.V.Align <> b.V.Align) then Exit;
  if (pfLeft in a.Has) and (a.V.LeftIndent <> b.V.LeftIndent) then Exit;
  if (pfFirst in a.Has) and (a.V.FirstIndent <> b.V.FirstIndent) then Exit;
  if (pfRight in a.Has) and (a.V.RightIndent <> b.V.RightIndent) then Exit;
  if (pfBefore in a.Has) and (a.V.SpaceBefore <> b.V.SpaceBefore) then Exit;
  if (pfAfter in a.Has) and (a.V.SpaceAfter <> b.V.SpaceAfter) then Exit;
  if (pfLine in a.Has) and (a.V.LinePercent <> b.V.LinePercent) then Exit;
  if (pfBreak in a.Has) and (a.V.BreakBefore <> b.V.BreakBefore) then Exit;
  if (pfColBreak in a.Has) and (a.V.ColBreak <> b.V.ColBreak) then Exit;
  if (pfSection in a.Has) and (a.V.SectCols <> b.V.SectCols) then Exit;
  if (pfKeep in a.Has) and (a.V.KeepNext <> b.V.KeepNext) then Exit;
  if (pfList in a.Has) and ((a.V.ListKind <> b.V.ListKind) or (a.V.ListLevel <> b.V.ListLevel)) then Exit;
  if (pfListFmt in a.Has) and ((a.V.ListFormat <> b.V.ListFormat) or (a.V.ListBullet <> b.V.ListBullet)) then Exit;
  if (pfListStart in a.Has) and (a.V.ListStart <> b.V.ListStart) then Exit;
  if (pfBorder in a.Has) and ((a.V.Borders <> b.V.Borders) or (a.V.BorderColor <> b.V.BorderColor)) then Exit;
  if (pfShade in a.Has) and (a.V.Shade <> b.V.Shade) then Exit;
  if (pfTabs in a.Has) and not TabsEqual(a.V.Tabs, b.V.Tabs) then Exit;
  Result := True;
end;

function FormatEqual(const a, b: TRunFormat): Boolean;
begin
  Result := (a.Style = b.Style) and (a.Field = b.Field) and (a.Image = b.Image) and (a.ImgW = b.ImgW) and (a.ImgH = b.ImgH) and (a.Wrap = b.Wrap) and (a.Link = b.Link) and (a.Note = b.Note) and PropsEqual(a.Props, b.Props);
end;

function EmptyFormat: TRunFormat;
begin
  Result := Default(TRunFormat);
end;

function PropsFont(const Name: string): TCharProps;
begin
  Result := Default(TCharProps);
  Result.Has := [cfName];
  Result.FontName := Name;
end;

function PropsSize(HalfPt: Integer): TCharProps;
begin
  Result := Default(TCharProps);
  Result.Has := [cfSize];
  Result.SizeHalfPt := HalfPt;
end;

function PropsHighlight(Color: Cardinal): TCharProps;
begin
  Result := Default(TCharProps);
  Result.Has := [cfHighlight];
  if Color <> 0 then Result.Highlight := HighlightOn or (Color and $FFFFFF);
end;

function PropsColor(Color: Cardinal): TCharProps;
begin
  Result := Default(TCharProps);
  Result.Has := [cfColor];
  Result.Color := Color;
end;

function PropsFlag(f: TFontFlag; On: Boolean): TCharProps;
begin
  Result := Default(TCharProps);
  Result.Has := [FlagFields[f]];
  if On then Result.Flags := [f];
end;

function LetterPage: TPageSetup;
begin
  Result.Width := 12240; Result.Height := 15840;
  Result.MarginTop := 1440; Result.MarginBottom := 1440; Result.MarginLeft := 1440; Result.MarginRight := 1440;
  Result.HeaderDistance := 720; Result.FooterDistance := 720;
  Result.DifferentFirst := False; Result.OddEven := False;
  Result.Columns := 1; Result.ColumnGap := 720;
end;

function PageSetupFor(const Base: TPageSetup; Paper, Orient: Integer): TPageSetup;
const
  PaperW: array[1..4] of Integer = (12240, 12240, 11906, 8391);
  PaperH: array[1..4] of Integer = (15840, 20160, 16838, 11906);
var
  w, h, t: Integer;
begin
  Result := Base;
  if (Paper >= 1) and (Paper <= 4) then
  begin
    w := PaperW[Paper];
    h := PaperH[Paper];
    if (Orient = 0) and (Base.Width > Base.Height) then begin t := w; w := h; h := t; end;
  end
  else begin w := Base.Width; h := Base.Height; end;
  if ((Orient = 1) and (w > h)) or ((Orient = 2) and (w < h)) then begin t := w; w := h; h := t; end;
  Result.Width := w;
  Result.Height := h;
end;

function A4Page: TPageSetup;
begin
  Result.Width := 11906; Result.Height := 16838;
  Result.MarginTop := 1440; Result.MarginBottom := 1440; Result.MarginLeft := 1440; Result.MarginRight := 1440;
  Result.HeaderDistance := 720; Result.FooterDistance := 720;
  Result.DifferentFirst := False; Result.OddEven := False;
  Result.Columns := 1; Result.ColumnGap := 720;
end;

function ParaAlign(a: TParaAlign): TParaProps;
begin
  Result := Default(TParaProps);
  Result.Has := [pfAlign];
  Result.V.Align := a;
end;

{ base with the fields of over replaced; Drop drops fields of base first }
function OverlayChar(const base, over: TCharProps; Drop: TCharFields): TCharProps;
var
  f: TFontFlag;
begin
  Result := base;
  Result.Has := Result.Has - Drop;
  if cfName in over.Has then Result.FontName := over.FontName;
  if cfSize in over.Has then Result.SizeHalfPt := over.SizeHalfPt;
  if cfColor in over.Has then Result.Color := over.Color;
  if cfHighlight in over.Has then Result.Highlight := over.Highlight;
  for f := Low(TFontFlag) to High(TFontFlag) do
    if FlagFields[f] in over.Has then
      if f in over.Flags then Include(Result.Flags, f) else Exclude(Result.Flags, f);
  Result.Has := Result.Has + over.Has;
  { keep the value fields of unset properties zero so that records compare and copy cleanly }
  if not (cfName in Result.Has) then Result.FontName := '';
  if not (cfSize in Result.Has) then Result.SizeHalfPt := 0;
  if not (cfColor in Result.Has) then Result.Color := 0;
  if not (cfHighlight in Result.Has) then Result.Highlight := 0;
  for f := Low(TFontFlag) to High(TFontFlag) do
    if not (FlagFields[f] in Result.Has) then Exclude(Result.Flags, f);
end;

function OverlayPara(const base, over: TParaProps; Drop: TParaFields): TParaProps;
begin
  Result := base;
  Result.Has := Result.Has - Drop;
  if pfAlign in over.Has then Result.V.Align := over.V.Align;
  if pfLeft in over.Has then Result.V.LeftIndent := over.V.LeftIndent;
  if pfFirst in over.Has then Result.V.FirstIndent := over.V.FirstIndent;
  if pfRight in over.Has then Result.V.RightIndent := over.V.RightIndent;
  if pfBefore in over.Has then Result.V.SpaceBefore := over.V.SpaceBefore;
  if pfAfter in over.Has then Result.V.SpaceAfter := over.V.SpaceAfter;
  if pfLine in over.Has then Result.V.LinePercent := over.V.LinePercent;
  if pfBreak in over.Has then Result.V.BreakBefore := over.V.BreakBefore;
  if pfColBreak in over.Has then Result.V.ColBreak := over.V.ColBreak;
  if pfSection in over.Has then Result.V.SectCols := over.V.SectCols;
  if pfKeep in over.Has then Result.V.KeepNext := over.V.KeepNext;
  if pfList in over.Has then begin Result.V.ListKind := over.V.ListKind; Result.V.ListLevel := over.V.ListLevel; end;
  if pfListFmt in over.Has then begin Result.V.ListFormat := over.V.ListFormat; Result.V.ListBullet := over.V.ListBullet; end;
  if pfListStart in over.Has then Result.V.ListStart := over.V.ListStart;
  if pfBorder in over.Has then begin Result.V.Borders := over.V.Borders; Result.V.BorderColor := over.V.BorderColor; end;
  if pfShade in over.Has then Result.V.Shade := over.V.Shade;
  if pfTabs in over.Has then Result.V.Tabs := over.V.Tabs;
  Result.Has := Result.Has + over.Has;
end;

procedure ResolveCharInto(var a: TCharAttrs; const p: TCharProps);
begin
  if cfName in p.Has then a.FontName := p.FontName;
  if cfSize in p.Has then a.SizeHalfPt := p.SizeHalfPt;
  if cfColor in p.Has then a.Color := p.Color;
  if cfHighlight in p.Has then a.Highlight := p.Highlight;
  if cfBold in p.Has then if ffBold in p.Flags then Include(a.Flags, ffBold) else Exclude(a.Flags, ffBold);
  if cfItalic in p.Has then if ffItalic in p.Flags then Include(a.Flags, ffItalic) else Exclude(a.Flags, ffItalic);
  if cfUnderline in p.Has then if ffUnderline in p.Flags then Include(a.Flags, ffUnderline) else Exclude(a.Flags, ffUnderline);
  if cfStrike in p.Has then if ffStrike in p.Flags then Include(a.Flags, ffStrike) else Exclude(a.Flags, ffStrike);
  if cfSuper in p.Has then if ffSuper in p.Flags then Include(a.Flags, ffSuper) else Exclude(a.Flags, ffSuper);
  if cfSub in p.Has then if ffSub in p.Flags then Include(a.Flags, ffSub) else Exclude(a.Flags, ffSub);
end;

procedure ResolveParaInto(var s: TParaStyle; const p: TParaProps);
begin
  if pfAlign in p.Has then s.Align := p.V.Align;
  if pfLeft in p.Has then s.LeftIndent := p.V.LeftIndent;
  if pfFirst in p.Has then s.FirstIndent := p.V.FirstIndent;
  if pfRight in p.Has then s.RightIndent := p.V.RightIndent;
  if pfBefore in p.Has then s.SpaceBefore := p.V.SpaceBefore;
  if pfAfter in p.Has then s.SpaceAfter := p.V.SpaceAfter;
  if pfLine in p.Has then s.LinePercent := p.V.LinePercent;
  if pfBreak in p.Has then s.BreakBefore := p.V.BreakBefore;
  if pfColBreak in p.Has then s.ColBreak := p.V.ColBreak;
  if pfSection in p.Has then s.SectCols := p.V.SectCols;
  if pfKeep in p.Has then s.KeepNext := p.V.KeepNext;
  if pfList in p.Has then begin s.ListKind := p.V.ListKind; s.ListLevel := p.V.ListLevel; end;
  if pfListFmt in p.Has then begin s.ListFormat := p.V.ListFormat; s.ListBullet := p.V.ListBullet; end;
  if pfListStart in p.Has then s.ListStart := p.V.ListStart;
  if pfBorder in p.Has then begin s.Borders := p.V.Borders; s.BorderColor := p.V.BorderColor; end;
  if pfShade in p.Has then s.Shade := p.V.Shade;
  if pfTabs in p.Has then s.Tabs := p.V.Tabs;
end;

procedure AddRun(var Runs: TRunArray; const Text: UnicodeString; const Fmt: TRunFormat);
begin
  SetLength(Runs, Length(Runs) + 1);
  Runs[High(Runs)].Text := Text;
  Runs[High(Runs)].Fmt := Fmt;
end;

function RunsLength(const Runs: TRunArray): Integer;
var
  i: Integer;
begin
  Result := 0;
  for i := 0 to High(Runs) do Inc(Result, Length(Runs[i].Text));
end;

{ merge equal neighbours, drop empty runs; an all-empty paragraph keeps one empty run }
procedure Normalize(var P: TPara; const Fallback: TRunFormat);
var
  Res: TRunArray;
  i: Integer;
  Keep: TRunFormat;
begin
  if Length(P.Runs) > 0 then Keep := P.Runs[0].Fmt else Keep := Fallback;
  Res := nil;
  for i := 0 to High(P.Runs) do
  begin
    if P.Runs[i].Text = '' then Continue;
    if (Length(Res) > 0) and FormatEqual(Res[High(Res)].Fmt, P.Runs[i].Fmt) and (P.Runs[i].Fmt.Field = fkNone) and (P.Runs[i].Fmt.Image = 0) then
      Res[High(Res)].Text := Res[High(Res)].Text + P.Runs[i].Text
    else
      AddRun(Res, P.Runs[i].Text, P.Runs[i].Fmt);
  end;
  if Length(Res) = 0 then AddRun(Res, '', Keep);
  P.Runs := Res;
end;

{ cut a paragraph's runs at Off into a left and a right run list, both non-empty lists (maybe one empty run) }
procedure SplitRuns(const P: TPara; Off: Integer; out L, R: TRunArray);
var
  i, rs, re: Integer;
  Fb: TRunFormat;
begin
  L := nil;
  R := nil;
  Fb := P.Runs[0].Fmt;
  rs := 0;
  for i := 0 to High(P.Runs) do
  begin
    re := rs + Length(P.Runs[i].Text);
    if re > rs then
    begin
      if re <= Off then AddRun(L, P.Runs[i].Text, P.Runs[i].Fmt)
      else if rs >= Off then AddRun(R, P.Runs[i].Text, P.Runs[i].Fmt)
      else
      begin
        AddRun(L, Copy(P.Runs[i].Text, 1, Off - rs), P.Runs[i].Fmt);
        AddRun(R, Copy(P.Runs[i].Text, Off - rs + 1, re - Off), P.Runs[i].Fmt);
      end;
    end;
    rs := re;
  end;
  if Length(L) = 0 then
  begin
    if Length(R) > 0 then AddRun(L, '', R[0].Fmt) else AddRun(L, '', Fb);
  end;
  if Length(R) = 0 then AddRun(R, '', L[High(L)].Fmt);
end;

procedure AppendRuns(var Dest: TRunArray; const Src: TRunArray);
var
  i: Integer;
begin
  for i := 0 to High(Src) do AddRun(Dest, Src[i].Text, Src[i].Fmt);
end;

{ change the format of Lo..Hi of a paragraph: overlay properties, and/or set the character style }
procedure ChangeRange(var P: TPara; Lo, Hi: Integer; const Props: TCharProps; Drop: TCharFields;
  SetStyle: Boolean; const StyleName: string; SetLink: Boolean = False; const LinkURL: string = '');

  procedure Change(var f: TRunFormat);
  begin
    f.Props := OverlayChar(f.Props, Props, Drop);
    if SetStyle then f.Style := StyleName;
    if SetLink then
    begin
      f.Link := LinkURL;
      { a link looks like the Hyperlink style; taking the link away takes that look away }
      if LinkURL <> '' then f.Style := HyperlinkStyle
      else if f.Style = HyperlinkStyle then f.Style := '';
    end;
  end;

var
  Res: TRunArray;
  i, rs, re, a, b: Integer;
  f: TRunFormat;
begin
  if RunsLength(P.Runs) = 0 then
  begin
    Change(P.Runs[0].Fmt);
    Exit;
  end;
  Res := nil;
  rs := 0;
  for i := 0 to High(P.Runs) do
  begin
    re := rs + Length(P.Runs[i].Text);
    a := rs;
    if Lo > a then a := Lo;
    b := re;
    if Hi < b then b := Hi;
    if a >= b then
      AddRun(Res, P.Runs[i].Text, P.Runs[i].Fmt)
    else
    begin
      if a > rs then AddRun(Res, Copy(P.Runs[i].Text, 1, a - rs), P.Runs[i].Fmt);
      f := P.Runs[i].Fmt;
      Change(f);
      AddRun(Res, Copy(P.Runs[i].Text, a - rs + 1, b - a), f);
      if b < re then AddRun(Res, Copy(P.Runs[i].Text, b - rs + 1, re - b), P.Runs[i].Fmt);
    end;
    rs := re;
  end;
  P.Runs := Res;
  Normalize(P, P.Runs[0].Fmt);
end;

{ ===================================================================== TRichDoc }

constructor TRichDoc.Create;
begin
  inherited Create;
  FStoryStyle := 'Normal';
  FDefault := Default(TCharAttrs);
  FDefault.FontName := 'Liberation Serif';
  FDefault.SizeHalfPt := 24;      { 12 pt }
  FDefaultStyle := Default(TParaStyle);
  FDefaultStyle.LinePercent := 115;
  FPage := LetterPage;
  Clear;
end;

constructor TRichDoc.CreateStory(ARoot: TRichDoc; const StoryStyle: string);
begin
  inherited Create;
  FRoot := ARoot;
  FStoryStyle := StoryStyle;
  Clear;
end;

destructor TRichDoc.Destroy;
var
  k: Integer;
begin
  FHeader.Free;
  FFooter.Free;
  for k := 0 to 3 do FExtra[k].Free;
  inherited Destroy;
end;

function TRichDoc.Root: TRichDoc;
begin
  if FRoot <> nil then Result := FRoot else Result := Self;
end;

function TRichDoc.GetDefault: TCharAttrs;
begin
  Result := Root.FDefault;
end;

procedure TRichDoc.SetDefault(const v: TCharAttrs);
begin
  Root.FDefault := v;
end;

function TRichDoc.GetDefaultStyle: TParaStyle;
begin
  Result := Root.FDefaultStyle;
end;

procedure TRichDoc.SetDefaultStyle(const v: TParaStyle);
begin
  Root.FDefaultStyle := v;
end;

function TRichDoc.GetPage: TPageSetup;
begin
  Result := Root.FPage;
end;

function TRichDoc.GetHeader: TRichDoc;
begin
  if FRoot <> nil then Exit(nil);
  if FHeader = nil then FHeader := TRichDoc.CreateStory(Self, 'Header');
  Result := FHeader;
end;

function TRichDoc.GetFooter: TRichDoc;
begin
  if FRoot <> nil then Exit(nil);
  if FFooter = nil then FFooter := TRichDoc.CreateStory(Self, 'Footer');
  Result := FFooter;
end;

function TRichDoc.IsEmpty: Boolean;
begin
  Result := (Length(FParas) = 1) and (ParaLength(0) = 0);
end;

function TRichDoc.GetExtra(k: Integer): TRichDoc;
begin
  if FRoot <> nil then Exit(nil);
  if FExtra[k] = nil then
    if k mod 2 = 0 then FExtra[k] := TRichDoc.CreateStory(Self, 'Header') else FExtra[k] := TRichDoc.CreateStory(Self, 'Footer');
  Result := FExtra[k];
end;

function TRichDoc.HeaderFor(Page: Integer): TRichDoc;
begin
  Result := FHeader;
  if FPage.DifferentFirst and (Page = 1) then Result := FExtra[0]
  else if FPage.OddEven and (Page mod 2 = 0) then Result := FExtra[2];
  if (Result <> nil) and Result.IsEmpty then Result := nil;
end;

function TRichDoc.FooterFor(Page: Integer): TRichDoc;
begin
  Result := FFooter;
  if FPage.DifferentFirst and (Page = 1) then Result := FExtra[1]
  else if FPage.OddEven and (Page mod 2 = 0) then Result := FExtra[3];
  if (Result <> nil) and Result.IsEmpty then Result := nil;
end;

function TRichDoc.HeaderStories: TDocArray;
var
  cand: array[0..2] of TRichDoc;
  k: Integer;
begin
  Result := nil;
  cand[0] := FHeader;
  if FPage.DifferentFirst then cand[1] := FExtra[0] else cand[1] := nil;
  if FPage.OddEven then cand[2] := FExtra[2] else cand[2] := nil;
  for k := 0 to 2 do
    if (cand[k] <> nil) and not cand[k].IsEmpty then
    begin
      SetLength(Result, Length(Result) + 1);
      Result[High(Result)] := cand[k];
    end;
end;

function TRichDoc.FooterStories: TDocArray;
var
  cand: array[0..2] of TRichDoc;
  k: Integer;
begin
  Result := nil;
  cand[0] := FFooter;
  if FPage.DifferentFirst then cand[1] := FExtra[1] else cand[1] := nil;
  if FPage.OddEven then cand[2] := FExtra[3] else cand[2] := nil;
  for k := 0 to 2 do
    if (cand[k] <> nil) and not cand[k].IsEmpty then
    begin
      SetLength(Result, Length(Result) + 1);
      Result[High(Result)] := cand[k];
    end;
end;

function TRichDoc.HasHeader: Boolean;
begin
  Result := (FHeader <> nil) and not FHeader.IsEmpty;
end;

function TRichDoc.HasFooter: Boolean;
begin
  Result := (FFooter <> nil) and not FFooter.IsEmpty;
end;

function TRichDoc.NewEmptyPara(const StyleName: string; const Fmt: TRunFormat): TPara;
begin
  Result := Default(TPara);
  Result.StyleName := StyleName;
  AddRun(Result.Runs, '', Fmt);
end;

procedure TRichDoc.Clear;
var
  k: Integer;
begin
  if FRoot = nil then
  begin
    FPage := LetterPage;
    FreeAndNil(FHeader);
    FreeAndNil(FFooter);
    for k := 0 to 3 do FreeAndNil(FExtra[k]);
    ResetStyles;
  end;
  SetLength(FParas, 1);
  FParas[0] := NewEmptyPara(FStoryStyle, EmptyFormat);
  if FRoot = nil then FImages := nil;
  FUndo := nil;
  FRedo := nil;
  Changed;
end;

{ changes the page setup without telling anyone: for printing on other paper, with the old one put back afterwards }
procedure TRichDoc.SetPageQuiet(const v: TPageSetup);
begin
  Root.FPage := v;
end;

procedure TRichDoc.SetPage(const v: TPageSetup);
begin
  Root.FPage := v;
  Root.Changed;
end;

procedure TRichDoc.Changed;
begin
  if Assigned(FOnChange) then FOnChange(Self);
  if (FRoot <> nil) and Assigned(FRoot.FOnChange) then FRoot.FOnChange(FRoot);
end;

{ ----- style sheet }

procedure TRichDoc.ResetStyles;
const
  HSize: array[1..6] of Integer = (40, 32, 28, 26, 24, 24);
var
  s: TStyleDef;
  i: Integer;
begin
  Root.FStyles := nil;
  s := Default(TStyleDef);
  s.Name := 'Normal';
  s.Role := 'body';
  DefineStyle(s);

  s := Default(TStyleDef);
  s.Name := 'Title';
  s.BasedOn := 'Normal';
  s.NextStyle := 'Normal';
  s.Role := 'title';
  s.Char.Has := [cfSize, cfBold];
  s.Char.SizeHalfPt := 56;
  s.Char.Flags := [ffBold];
  s.Para.Has := [pfAlign, pfAfter];
  s.Para.V.Align := pgCenter;
  s.Para.V.SpaceAfter := 240;
  DefineStyle(s);

  for i := 1 to 6 do
  begin
    s := Default(TStyleDef);
    s.Name := 'Heading ' + IntToStr(i);
    s.BasedOn := 'Normal';
    s.NextStyle := 'Normal';
    s.Role := 'heading';
    s.OutlineLevel := i;
    s.Char.Has := [cfSize, cfBold];
    s.Char.SizeHalfPt := HSize[i];
    s.Char.Flags := [ffBold];
    if i = 6 then begin Include(s.Char.Has, cfItalic); Include(s.Char.Flags, ffItalic); end;
    s.Para.Has := [pfBefore, pfAfter, pfKeep];
    s.Para.V.SpaceBefore := 240;
    s.Para.V.SpaceAfter := 120;
    s.Para.V.KeepNext := True;       { a heading is never left alone at the bottom of a page }
    DefineStyle(s);
  end;

  for i := 1 to 2 do
  begin
    s := Default(TStyleDef);
    if i = 1 then s.Name := 'Header' else s.Name := 'Footer';
    s.BasedOn := 'Normal';
    s.Role := LowerCase(s.Name);
    s.Char.Has := [cfSize];
    s.Char.SizeHalfPt := 20;
    DefineStyle(s);
  end;

  s := Default(TStyleDef);
  s.Name := 'Quote';
  s.BasedOn := 'Normal';
  s.Role := 'quote';
  s.Char.Has := [cfItalic];
  s.Char.Flags := [ffItalic];
  s.Para.Has := [pfLeft, pfRight, pfBefore, pfAfter];
  s.Para.V.LeftIndent := 720;
  s.Para.V.RightIndent := 720;
  s.Para.V.SpaceBefore := 120;
  s.Para.V.SpaceAfter := 120;
  DefineStyle(s);

  s := Default(TStyleDef);
  s.Name := 'Emphasis';
  s.Kind := skCharacter;
  s.Role := 'emphasis';
  s.Char.Has := [cfItalic];
  s.Char.Flags := [ffItalic];
  DefineStyle(s);

  s := Default(TStyleDef);
  s.Name := 'Strong';
  s.Kind := skCharacter;
  s.Role := 'strong';
  s.Char.Has := [cfBold];
  s.Char.Flags := [ffBold];
  DefineStyle(s);

  s := Default(TStyleDef);
  s.Name := HyperlinkStyle;
  s.Kind := skCharacter;
  s.Role := 'hyperlink';
  s.Char.Has := [cfColor, cfUnderline];
  s.Char.Color := $0563C1;
  s.Char.Flags := [ffUnderline];
  DefineStyle(s);

  s := Default(TStyleDef);
  s.Name := 'List Bullet';
  s.BasedOn := 'Normal';
  s.NextStyle := 'List Bullet';
  s.Role := 'list-bullet';
  s.Para.Has := [pfList];
  s.Para.V.ListKind := lkBullet;
  DefineStyle(s);

  s := Default(TStyleDef);
  s.Name := 'List Number';
  s.BasedOn := 'Normal';
  s.NextStyle := 'List Number';
  s.Role := 'list-number';
  s.Para.Has := [pfList];
  s.Para.V.ListKind := lkNumber;
  DefineStyle(s);

  { a picture on a line of its own, kept with the caption under it }
  s := Default(TStyleDef);
  s.Name := 'Figure';
  s.BasedOn := 'Normal';
  s.NextStyle := 'Caption';
  s.Role := 'figure';
  s.Para.Has := [pfAlign, pfBefore, pfAfter, pfKeep];
  s.Para.V.Align := pgCenter;
  s.Para.V.SpaceBefore := 120;
  s.Para.V.SpaceAfter := 60;
  s.Para.V.KeepNext := True;
  DefineStyle(s);

  s := Default(TStyleDef);
  s.Name := 'Caption';
  s.BasedOn := 'Normal';
  s.NextStyle := 'Normal';
  s.Role := 'caption';
  s.Char.Has := [cfSize, cfItalic];
  s.Char.SizeHalfPt := 20;
  s.Char.Flags := [ffItalic];
  s.Para.Has := [pfAlign, pfAfter];
  s.Para.V.Align := pgCenter;
  s.Para.V.SpaceAfter := 120;
  DefineStyle(s);
end;

procedure TRichDoc.EnsureSampleStyles;
var
  t: TRichDoc;
  i, k: Integer;
begin
  t := TRichDoc.Create;
  try
    t.DefineSampleStyles;
    for i := 0 to t.StyleCount - 1 do
      if t.StyleAt(i).Role <> '' then
        if not FindStyle(t.StyleAt(i).Name, k) then DefineStyle(t.StyleAt(i));
  finally
    t.Free;
  end;
end;

procedure TRichDoc.DefineSampleStyles;

  procedure Part(var s: TStyleDef; const Name, CharStyle: string; Required: Boolean);
  begin
    SetLength(s.Parts, Length(s.Parts) + 1);
    s.Parts[High(s.Parts)].Name := Name;
    s.Parts[High(s.Parts)].CharStyle := CharStyle;
    s.Parts[High(s.Parts)].Required := Required;
  end;

var
  s: TStyleDef;
begin
  { character styles first: the parts name them }
  s := Default(TStyleDef);
  s.Name := 'Bible Reference'; s.Kind := skCharacter; s.Role := 'bible-reference';
  s.Char.Has := [cfBold, cfColor]; s.Char.Flags := [ffBold]; s.Char.Color := $1F3F9F;
  DefineStyle(s);
  s := Default(TStyleDef);
  s.Name := 'Headword'; s.Kind := skCharacter; s.Role := 'headword';
  s.Char.Has := [cfBold]; s.Char.Flags := [ffBold];
  DefineStyle(s);
  s := Default(TStyleDef);
  s.Name := 'Part of Speech'; s.Kind := skCharacter; s.Role := 'part-of-speech';
  s.Char.Has := [cfItalic, cfColor]; s.Char.Flags := [ffItalic]; s.Char.Color := $6B6B6B;
  DefineStyle(s);
  s := Default(TStyleDef);
  s.Name := 'Strong''s Number'; s.Kind := skCharacter; s.Role := 'strongs-number';   { a plain ' in the name: the helper sends it }
  s.Char.Has := [cfColor]; s.Char.Color := $9F3F1F;
  DefineStyle(s);
  s := Default(TStyleDef);
  s.Name := 'Pronunciation'; s.Kind := skCharacter; s.Role := 'pronunciation';
  s.Char.Has := [cfColor]; s.Char.Color := $6B6B6B;
  DefineStyle(s);

  s := Default(TStyleDef);
  s.Name := 'Bible Quote'; s.BasedOn := 'Quote'; s.NextStyle := 'Normal'; s.Role := 'bible-quote';
  Part(s, 'Reference', 'Bible Reference', True);
  DefineStyle(s);
  s := Default(TStyleDef);
  s.Name := 'Dictionary Entry'; s.BasedOn := 'Normal'; s.NextStyle := 'Dictionary Entry'; s.Role := 'dictionary-entry';
  s.Para.Has := [pfLeft, pfFirst, pfAfter];
  s.Para.V.LeftIndent := 360; s.Para.V.FirstIndent := -360; s.Para.V.SpaceAfter := 120;
  Part(s, 'Headword', 'Headword', True);
  Part(s, 'Strong''s number', 'Strong''s Number', False);
  Part(s, 'Pronunciation', 'Pronunciation', False);
  Part(s, 'Part of speech', 'Part of Speech', False);     { a Strong's entry has none }
  s.BodyIndex := 4;                 { the entry's text after its parts, when a style arranges them }
  DefineStyle(s);
end;

function TRichDoc.StyleCount: Integer;
begin
  Result := Length(Root.FStyles);
end;

function TRichDoc.StyleAt(i: Integer): TStyleDef;
begin
  Result := Root.FStyles[i];
end;

function TRichDoc.FindStyle(const Name: string; out Idx: Integer): Boolean;
var
  i: Integer;
begin
  Idx := -1;
  for i := 0 to High(Root.FStyles) do
    if SameText(Root.FStyles[i].Name, Name) then begin Idx := i; Exit(True); end;
  Result := False;
end;

procedure TRichDoc.DefineStyle(const s: TStyleDef);
var
  i: Integer;
begin
  if FindStyle(s.Name, i) then Root.FStyles[i] := s
  else
  begin
    SetLength(Root.FStyles, Length(Root.FStyles) + 1);
    Root.FStyles[High(Root.FStyles)] := s;
  end;
  Changed;
end;

procedure TRichDoc.RemoveStyle(const Name: string);
var
  i, j: Integer;
begin
  if not FindStyle(Name, i) then Exit;
  for j := i to High(Root.FStyles) - 1 do Root.FStyles[j] := Root.FStyles[j + 1];
  SetLength(Root.FStyles, Length(Root.FStyles) - 1);
  Changed;
end;

{ the styles of a basedOn chain, root first, at most MaxChain }
procedure TRichDoc.Chain(const Name: string; Kind: TStyleKind; out Idx: array of Integer; out N: Integer);
var
  cur: string;
  i, k, depth: Integer;
  tmp: array[0..MaxChain - 1] of Integer;
begin
  N := 0;
  cur := Name;
  depth := 0;
  while (cur <> '') and (depth < MaxChain) and FindStyle(cur, i) and (Root.FStyles[i].Kind = Kind) do
  begin
    tmp[depth] := i;
    Inc(depth);
    cur := Root.FStyles[i].BasedOn;
  end;
  for k := 0 to depth - 1 do Idx[k] := tmp[depth - 1 - k];
  N := depth;
end;

function TRichDoc.StyleRole(const Name: string): string;
var
  idx: array[0..MaxChain - 1] of Integer;
  n, k: Integer;
  kd: TStyleKind;
begin
  Result := '';
  for kd := Low(TStyleKind) to High(TStyleKind) do
  begin
    Chain(Name, kd, idx, n);
    for k := n - 1 downto 0 do
      if Root.FStyles[idx[k]].Role <> '' then Exit(Root.FStyles[idx[k]].Role);
  end;
end;

function TRichDoc.StyleOutline(const Name: string): Integer;
var
  idx: array[0..MaxChain - 1] of Integer;
  n, k: Integer;
begin
  Result := 0;
  Chain(Name, skParagraph, idx, n);
  for k := n - 1 downto 0 do
    if Root.FStyles[idx[k]].OutlineLevel > 0 then Exit(Root.FStyles[idx[k]].OutlineLevel);
end;

function TRichDoc.StyleIsA(const Name, Ancestor: string): Boolean;
var
  idx: array[0..MaxChain - 1] of Integer;
  n, k: Integer;
  kd: TStyleKind;
begin
  Result := SameText(Name, Ancestor);
  if Result then Exit;
  for kd := Low(TStyleKind) to High(TStyleKind) do
  begin
    Chain(Name, kd, idx, n);
    for k := 0 to n - 1 do
      if SameText(Root.FStyles[idx[k]].Name, Ancestor) then Exit(True);
  end;
end;

function TRichDoc.StyleParts(const Name: string): TStylePartArray;
var
  idx: array[0..MaxChain - 1] of Integer;
  n, k: Integer;
begin
  Result := nil;
  Chain(Name, skParagraph, idx, n);
  for k := n - 1 downto 0 do
    if Length(Root.FStyles[idx[k]].Parts) > 0 then Exit(Root.FStyles[idx[k]].Parts);
end;

procedure TRichDoc.ArrangeParts(var Paras: TParaArray);

  { drops blanks from the start or end of the runs, and runs left empty }
  procedure TrimRuns(var Runs: TRunArray; AtStart: Boolean);
  var
    k, n: Integer;
    t: UnicodeString;
  begin
    if AtStart then
      while Length(Runs) > 0 do
      begin
        t := Runs[0].Text;
        n := 1;
        while (n <= Length(t)) and (t[n] in [' ', #9]) do Inc(n);
        if n > Length(t) then
        begin
          for k := 1 to High(Runs) do Runs[k - 1] := Runs[k];
          SetLength(Runs, Length(Runs) - 1);
        end
        else begin Runs[0].Text := Copy(t, n, MaxInt); Break; end;
      end
    else
      while Length(Runs) > 0 do
      begin
        t := Runs[High(Runs)].Text;
        n := Length(t);
        while (n >= 1) and (t[n] in [' ', #9]) do Dec(n);
        if n < 1 then SetLength(Runs, Length(Runs) - 1)
        else begin Runs[High(Runs)].Text := Copy(t, 1, n); Break; end;
      end;
  end;

  procedure Append(var Dest: TRunArray; const Src: TRunArray);
  var
    k, n: Integer;
  begin
    n := Length(Dest);
    SetLength(Dest, n + Length(Src));
    for k := 0 to High(Src) do Dest[n + k] := Src[k];
  end;

  procedure AppendSep(var Dest: TRunArray; const Sep: string);
  var
    r: TRun;
    t: UnicodeString;
  begin
    t := UTF8Decode(UTF8String(Sep));
    if t = '' then t := ' ';
    r.Text := t;
    r.Fmt := EmptyFormat;
    SetLength(Dest, Length(Dest) + 1);
    Dest[High(Dest)] := r;
  end;

var
  i, j, k, pi, firstP, lastP, bodyAt, np, idx, lastBefore, lastAfter: Integer;
  sd: TStyleDef;
  partRuns: array of TRunArray;
  keep, pre, post: TRunArray;
  bodyEmpty, found: Boolean;
  styleName: string;
  parts: TStylePartArray;
  ix: array[0..MaxChain - 1] of Integer;
  n: Integer;
begin
  pi := 0;
  while pi <= High(Paras) do
  begin
    styleName := Paras[pi].StyleName;
    firstP := pi;
    lastP := pi;
    while (lastP < High(Paras)) and SameText(Paras[lastP + 1].StyleName, styleName) do Inc(lastP);
    pi := lastP + 1;
    if styleName = '' then Continue;
    { the style that has the parts of this paragraph style, with its arrangement }
    found := False;
    Chain(styleName, skParagraph, ix, n);
    for k := n - 1 downto 0 do
      if Length(Root.FStyles[ix[k]].Parts) > 0 then begin sd := Root.FStyles[ix[k]]; found := True; Break; end;
    if (not found) or (not sd.Arrange) then Continue;
    parts := sd.Parts;
    np := Length(parts);
    bodyAt := sd.BodyIndex;
    if bodyAt < 0 then bodyAt := 0;
    if bodyAt > np then bodyAt := np;
    { take the runs of every part out of the passage }
    SetLength(partRuns, np);
    for k := 0 to np - 1 do partRuns[k] := nil;
    for i := firstP to lastP do
    begin
      keep := nil;
      for j := 0 to High(Paras[i].Runs) do
      begin
        idx := -1;
        for k := 0 to np - 1 do
          if (parts[k].CharStyle <> '') and SameText(Paras[i].Runs[j].Fmt.Style, parts[k].CharStyle) then begin idx := k; Break; end;
        if idx >= 0 then
        begin
          SetLength(partRuns[idx], Length(partRuns[idx]) + 1);
          partRuns[idx][High(partRuns[idx])] := Paras[i].Runs[j];
        end
        else
        begin
          SetLength(keep, Length(keep) + 1);
          keep[High(keep)] := Paras[i].Runs[j];
        end;
      end;
      Paras[i].Runs := keep;
      TrimRuns(Paras[i].Runs, True);
      TrimRuns(Paras[i].Runs, False);
    end;
    for k := 0 to np - 1 do
    begin
      TrimRuns(partRuns[k], True);
      TrimRuns(partRuns[k], False);
    end;
    bodyEmpty := True;
    for i := firstP to lastP do if Length(Paras[i].Runs) > 0 then bodyEmpty := False;
    { what stands before the text and what after it: each present part, with the separator of the one before it }
    pre := nil;
    post := nil;
    lastBefore := -1;
    lastAfter := -1;
    for k := 0 to np - 1 do
      if Length(partRuns[k]) > 0 then
        if k < bodyAt then
        begin
          if lastBefore >= 0 then AppendSep(pre, parts[lastBefore].Separator);
          Append(pre, partRuns[k]);
          lastBefore := k;
        end
        else
        begin
          if lastAfter >= 0 then AppendSep(post, parts[lastAfter].Separator);
          Append(post, partRuns[k]);
          lastAfter := k;
        end;
    if bodyEmpty then
    begin
      { no text: the parts alone, in order }
      if (lastBefore >= 0) and (lastAfter >= 0) then AppendSep(pre, parts[lastBefore].Separator);
      Append(pre, post);
      Paras[firstP].Runs := pre;
      Continue;
    end;
    if lastBefore >= 0 then
    begin
      AppendSep(pre, parts[lastBefore].Separator);
      Append(pre, Paras[firstP].Runs);
      Paras[firstP].Runs := pre;
    end;
    if lastAfter >= 0 then
    begin
      keep := Paras[lastP].Runs;
      AppendSep(keep, sd.BodySeparator);
      Append(keep, post);
      Paras[lastP].Runs := keep;
    end;
  end;
end;

function TRichDoc.ParaMissingParts(i: Integer): TNameList;
var
  parts: TStylePartArray;
  pi, j: Integer;
  found: Boolean;
begin
  Result := nil;
  parts := StyleParts(FParas[i].StyleName);
  for pi := 0 to High(parts) do
  begin
    if not parts[pi].Required then Continue;
    found := False;
    for j := 0 to High(FParas[i].Runs) do
      if (FParas[i].Runs[j].Text <> '') and StyleIsA(FParas[i].Runs[j].Fmt.Style, parts[pi].CharStyle) then
      begin
        found := True;
        Break;
      end;
    if not found then
    begin
      SetLength(Result, Length(Result) + 1);
      Result[High(Result)] := parts[pi].Name;
    end;
  end;
end;

procedure TRichDoc.ClearStyles;
begin
  Root.FStyles := nil;
end;

function TRichDoc.ParaAt(i: Integer): TPara;
begin
  Result := FParas[i];
end;

procedure TRichDoc.ReplaceAll(const Paras: TParaArray);
var
  i: Integer;
begin
  FParas := Copy(Paras, 0, Length(Paras));
  if Length(FParas) = 0 then
  begin
    SetLength(FParas, 1);
    FParas[0] := NewEmptyPara(FStoryStyle, EmptyFormat);
  end;
  for i := 0 to High(FParas) do Normalize(FParas[i], EmptyFormat);
  FUndo := nil;
  FRedo := nil;
  Changed;
end;

{ ----- undo }

function TRichDoc.TakeSnapshot: TUndoEntry;
begin
  Result := Default(TUndoEntry);
  Result.Snap := True;
  Result.Sheet := Copy(Root.FStyles, 0, Length(Root.FStyles));
  Result.Old := Copy(FParas, 0, Length(FParas));
  Result.NewCount := Length(FParas);
  Result.HasHead := FHeader <> nil;
  if FHeader <> nil then Result.HeadP := Copy(FHeader.FParas, 0, Length(FHeader.FParas));
  Result.HasFoot := FFooter <> nil;
  if FFooter <> nil then Result.FootP := Copy(FFooter.FParas, 0, Length(FFooter.FParas));
end;

procedure TRichDoc.ApplySnapshot(const E: TUndoEntry);
begin
  Root.FStyles := Copy(E.Sheet, 0, Length(E.Sheet));
  FParas := Copy(E.Old, 0, Length(E.Old));
  if E.HasHead and (FHeader <> nil) then FHeader.FParas := Copy(E.HeadP, 0, Length(E.HeadP));
  if E.HasFoot and (FFooter <> nil) then FFooter.FParas := Copy(E.FootP, 0, Length(E.FootP));
end;

function TRichDoc.MapStyle(const n: string; const Renames: TStyleRenames): string;
var
  i: Integer;
begin
  Result := n;
  for i := 0 to High(Renames) do
    if Renames[i].OldName = n then Exit(Renames[i].NewName);
end;

{ make a paragraph's style and its runs' character styles follow renames, and fall back where a style is gone }
procedure TRichDoc.FixStyleRefs(var P: TPara; const Renames: TStyleRenames);
var
  i, k: Integer;
begin
  P.Runs := Copy(P.Runs, 0, Length(P.Runs));      { the snapshot shares the old array: never change it in place }
  P.StyleName := MapStyle(P.StyleName, Renames);
  if not FindStyle(P.StyleName, k) then P.StyleName := 'Normal';
  for i := 0 to High(P.Runs) do
    if P.Runs[i].Fmt.Style <> '' then
    begin
      P.Runs[i].Fmt.Style := MapStyle(P.Runs[i].Fmt.Style, Renames);
      if not FindStyle(P.Runs[i].Fmt.Style, k) then P.Runs[i].Fmt.Style := '';
    end;
  Normalize(P, EmptyFormat);
end;

function TRichDoc.StyleSheet: TStyleDefArray;
begin
  Result := Copy(Root.FStyles, 0, Length(Root.FStyles));
end;

procedure TRichDoc.ApplyStyleSheet(const Sheet: TStyleDefArray; const Renames: TStyleRenames);
var
  r: TRichDoc;
  i, j, k: Integer;
  E: TUndoEntry;
begin
  r := Root;
  E := r.TakeSnapshot;
  SetLength(r.FUndo, Length(r.FUndo) + 1);
  r.FUndo[High(r.FUndo)] := E;
  r.FRedo := nil;
  r.FCoalesce := False;
  r.FStyles := Copy(Sheet, 0, Length(Sheet));
  { references between styles }
  for i := 0 to High(r.FStyles) do
  begin
    r.FStyles[i].BasedOn := r.MapStyle(r.FStyles[i].BasedOn, Renames);
    r.FStyles[i].NextStyle := r.MapStyle(r.FStyles[i].NextStyle, Renames);
    if (r.FStyles[i].BasedOn <> '') and not r.FindStyle(r.FStyles[i].BasedOn, k) then r.FStyles[i].BasedOn := '';
    if (r.FStyles[i].NextStyle <> '') and not r.FindStyle(r.FStyles[i].NextStyle, k) then r.FStyles[i].NextStyle := '';
    for j := 0 to High(r.FStyles[i].Parts) do
    begin
      r.FStyles[i].Parts[j].CharStyle := r.MapStyle(r.FStyles[i].Parts[j].CharStyle, Renames);
      if (r.FStyles[i].Parts[j].CharStyle <> '') and not r.FindStyle(r.FStyles[i].Parts[j].CharStyle, k) then
        r.FStyles[i].Parts[j].CharStyle := '';
    end;
  end;
  for i := 0 to High(r.FParas) do r.FixStyleRefs(r.FParas[i], Renames);
  if r.FHeader <> nil then
    for i := 0 to High(r.FHeader.FParas) do r.FixStyleRefs(r.FHeader.FParas[i], Renames);
  if r.FFooter <> nil then
    for i := 0 to High(r.FFooter.FParas) do r.FixStyleRefs(r.FFooter.FParas[i], Renames);
  for k := 0 to 3 do
    if r.FExtra[k] <> nil then
      for i := 0 to High(r.FExtra[k].FParas) do r.FixStyleRefs(r.FExtra[k].FParas[i], Renames);
  r.Changed;
end;

{ the character properties that every one of the given runs sets, to the same value }
function UniformProps(const Runs: TRunArray; const Idx: array of Integer): TCharProps;
var
  k: Integer;
  f: TCharField;
  fl: TFontFlag;
  ok: Boolean;
  first: TCharProps;
begin
  Result := Default(TCharProps);
  if Length(Idx) = 0 then Exit;
  first := Runs[Idx[0]].Fmt.Props;
  for f := Low(TCharField) to High(TCharField) do
  begin
    if not (f in first.Has) then Continue;
    ok := True;
    for k := 1 to High(Idx) do
    begin
      if not (f in Runs[Idx[k]].Fmt.Props.Has) then begin ok := False; Break; end;
      case f of
        cfName: ok := Runs[Idx[k]].Fmt.Props.FontName = first.FontName;
        cfSize: ok := Runs[Idx[k]].Fmt.Props.SizeHalfPt = first.SizeHalfPt;
        cfColor: ok := Runs[Idx[k]].Fmt.Props.Color = first.Color;
        cfHighlight: ok := Runs[Idx[k]].Fmt.Props.Highlight = first.Highlight;
      else
        for fl := Low(TFontFlag) to High(TFontFlag) do
          if FlagFields[fl] = f then ok := (fl in Runs[Idx[k]].Fmt.Props.Flags) = (fl in first.Flags);
      end;
      if not ok then Break;
    end;
    if ok then
    begin
      Include(Result.Has, f);
      case f of
        cfName: Result.FontName := first.FontName;
        cfSize: Result.SizeHalfPt := first.SizeHalfPt;
        cfColor: Result.Color := first.Color;
        cfHighlight: Result.Highlight := first.Highlight;
      else
        for fl := Low(TFontFlag) to High(TFontFlag) do
          if (FlagFields[fl] = f) and (fl in first.Flags) then Include(Result.Flags, fl);
      end;
    end;
  end;
end;

function TRichDoc.UpdateStyleFromSelection(A, B: TDocPos; out Summary: string): Boolean;
var
  r: TRichDoc;
  sheet: TStyleDefArray;
  P: TPara;
  pi, si, k, j, pos, rs, re_, lo, hi: Integer;
  idx: array of Integer;
  uni: TCharProps;
  charMode, didChange, any_: Boolean;
  cs, names: string;
  tmp: TDocPos;
  E: TUndoEntry;

  procedure Note(const n: string);
  begin
    if names <> '' then names := names + ', ';
    names := names + '"' + n + '"';
  end;

  { move what the runs in idx have in common into the character style at sheet[ci] (or into def) }
  function PromoteInto(var target: TCharProps): Boolean;
  var
    t: Integer;
  begin
    uni := UniformProps(P.Runs, idx);
    Result := uni.Has <> [];
    if not Result then Exit;
    target := OverlayChar(target, uni, []);
    for t := 0 to High(idx) do P.Runs[idx[t]].Fmt.Props.Has := P.Runs[idx[t]].Fmt.Props.Has - uni.Has;
  end;

  procedure Collect(const style: string; onlyOverlap: Boolean);
  var
    q, start: Integer;
  begin
    idx := nil;
    start := 0;
    for q := 0 to High(P.Runs) do
    begin
      if P.Runs[q].Fmt.Style = style then
        if (not onlyOverlap) or ((start < hi) and (start + Length(P.Runs[q].Text) > lo)) or
           ((lo = hi) and (start <= lo) and (start + Length(P.Runs[q].Text) >= lo)) then
        begin
          SetLength(idx, Length(idx) + 1);
          idx[High(idx)] := q;
        end;
      Inc(start, Length(P.Runs[q].Text));
    end;
  end;

begin
  Result := False;
  Summary := 'Nothing to update';
  r := Root;
  if (FRoot <> nil) or (Length(FParas) = 0) then Exit;
  if Compare(A, B) > 0 then begin tmp := A; A := B; B := tmp; end;
  A := Clamp(A);
  B := Clamp(B);
  pi := A.Para;
  P := FParas[pi];
  P.Runs := Copy(P.Runs, 0, Length(P.Runs));
  sheet := Copy(r.FStyles, 0, Length(r.FStyles));
  names := '';
  didChange := False;

  { character mode: the selected text all has one character style }
  charMode := False;
  cs := '';
  if (Compare(A, B) <> 0) and (A.Para = B.Para) then
  begin
    lo := A.Offset;
    hi := B.Offset;
    pos := 0;
    any_ := False;
    charMode := True;
    for k := 0 to High(P.Runs) do
    begin
      rs := pos;
      re_ := pos + Length(P.Runs[k].Text);
      Inc(pos, Length(P.Runs[k].Text));
      if (re_ <= lo) or (rs >= hi) then Continue;
      if not any_ then begin cs := P.Runs[k].Fmt.Style; any_ := True; end
      else if P.Runs[k].Fmt.Style <> cs then charMode := False;
    end;
    charMode := charMode and any_ and (cs <> '') and r.FindStyle(cs, si) and (sheet[si].Kind = skCharacter);
  end;

  if charMode then
  begin
    Collect(cs, True);
    r.FindStyle(cs, si);
    if PromoteInto(sheet[si].Char) then begin didChange := True; Note(cs); end;
  end
  else
  begin
    if not r.FindStyle(P.StyleName, si) then Exit;
    { paragraph properties }
    if P.Direct.Has <> [] then
    begin
      sheet[si].Para := OverlayPara(sheet[si].Para, P.Direct, []);
      P.Direct := Default(TParaProps);
      didChange := True;
    end;
    { the plain runs belong to the paragraph style }
    Collect('', False);
    if PromoteInto(sheet[si].Char) then didChange := True;
    if didChange then Note(sheet[si].Name);
    { the parts }
    for j := 0 to High(sheet[si].Parts) do
    begin
      cs := sheet[si].Parts[j].CharStyle;
      if (cs = '') or not r.FindStyle(cs, k) or (sheet[k].Kind <> skCharacter) then Continue;
      Collect(cs, False);
      if PromoteInto(sheet[k].Char) then begin didChange := True; Note(cs); end;
    end;
  end;
  if not didChange then Exit;

  E := r.TakeSnapshot;
  SetLength(r.FUndo, Length(r.FUndo) + 1);
  r.FUndo[High(r.FUndo)] := E;
  r.FRedo := nil;
  r.FCoalesce := False;
  r.FStyles := sheet;
  Normalize(P, EmptyFormat);
  FParas[pi] := P;
  Summary := 'Updated ' + names;
  Result := True;
  r.Changed;
end;

procedure TRichDoc.RawSplice(First, Count: Integer; const NewParas: TParaArray);
var
  Res: TParaArray;
  i, n: Integer;
begin
  SetLength(Res, Length(FParas) - Count + Length(NewParas));
  n := 0;
  for i := 0 to First - 1 do begin Res[n] := FParas[i]; Inc(n); end;
  for i := 0 to High(NewParas) do begin Res[n] := NewParas[i]; Inc(n); end;
  for i := First + Count to High(FParas) do begin Res[n] := FParas[i]; Inc(n); end;
  FParas := Res;
end;

procedure TRichDoc.ReplaceParas(First, OldCount: Integer; const NewParas: TParaArray);
var
  E: TUndoEntry;
begin
  E := Default(TUndoEntry);
  if FCoalesce and (Length(FUndo) > 0) and (not FUndo[High(FUndo)].Snap) and (FUndo[High(FUndo)].First = First) and
     (FUndo[High(FUndo)].NewCount = OldCount) and (Length(FRedo) = 0) then
    FUndo[High(FUndo)].NewCount := Length(NewParas)
  else
  begin
    E.First := First;
    E.Old := Copy(FParas, First, OldCount);
    E.NewCount := Length(NewParas);
    SetLength(FUndo, Length(FUndo) + 1);
    FUndo[High(FUndo)] := E;
    FRedo := nil;
  end;
  RawSplice(First, OldCount, NewParas);
  Changed;
end;

procedure TRichDoc.Swap(var From, ToStack: TUndoStack);
var
  E, Inv: TUndoEntry;
begin
  E := From[High(From)];
  SetLength(From, Length(From) - 1);
  if E.Snap then
  begin
    Inv := TakeSnapshot;
    ApplySnapshot(E);
    SetLength(ToStack, Length(ToStack) + 1);
    ToStack[High(ToStack)] := Inv;
    Changed;
    Exit;
  end;
  Inv := Default(TUndoEntry);
  Inv.First := E.First;
  Inv.Old := Copy(FParas, E.First, E.NewCount);
  Inv.NewCount := Length(E.Old);
  RawSplice(E.First, E.NewCount, E.Old);
  SetLength(ToStack, Length(ToStack) + 1);
  ToStack[High(ToStack)] := Inv;
  Changed;
end;

function TRichDoc.CanUndo: Boolean;
begin
  Result := Length(FUndo) > 0;
end;

function TRichDoc.CanRedo: Boolean;
begin
  Result := Length(FRedo) > 0;
end;

procedure TRichDoc.Undo;
begin
  if CanUndo then Swap(FUndo, FRedo);
end;

procedure TRichDoc.Redo;
begin
  if CanRedo then Swap(FRedo, FUndo);
end;

procedure TRichDoc.ClearUndo;
begin
  FUndo := nil;
  FRedo := nil;
end;

{ ----- reading }

function TRichDoc.ParaCount: Integer;
begin
  Result := Length(FParas);
end;

function TRichDoc.ParaLength(i: Integer): Integer;
begin
  Result := RunsLength(FParas[i].Runs);
end;

function TRichDoc.ParaText(i: Integer): UnicodeString;
var
  j: Integer;
begin
  Result := '';
  for j := 0 to High(FParas[i].Runs) do Result := Result + FParas[i].Runs[j].Text;
end;

function TRichDoc.ParaStyle(i: Integer): TParaStyle;
var
  idx: array[0..MaxChain - 1] of Integer;
  n, k: Integer;
begin
  Result := Root.FDefaultStyle;
  Chain(FParas[i].StyleName, skParagraph, idx, n);
  for k := 0 to n - 1 do ResolveParaInto(Result, Root.FStyles[idx[k]].Para);
  ResolveParaInto(Result, FParas[i].Direct);
end;

function TRichDoc.ParaStyleName(i: Integer): string;
begin
  Result := FParas[i].StyleName;
end;

function TRichDoc.ParaDirect(i: Integer): TParaProps;
begin
  Result := FParas[i].Direct;
end;

function TRichDoc.ParaRole(i: Integer): string;
begin
  Result := StyleRole(FParas[i].StyleName);
end;

function TRichDoc.RunCount(i: Integer): Integer;
begin
  Result := Length(FParas[i].Runs);
end;

function TRichDoc.Run(i, j: Integer): TRun;
begin
  Result := FParas[i].Runs[j];
end;

function TRichDoc.ResolveFormat(i: Integer; const f: TRunFormat): TCharAttrs;
var
  idx: array[0..MaxChain - 1] of Integer;
  n, k: Integer;
begin
  Result := Root.FDefault;
  Chain(FParas[i].StyleName, skParagraph, idx, n);
  for k := 0 to n - 1 do ResolveCharInto(Result, Root.FStyles[idx[k]].Char);
  Chain(f.Style, skCharacter, idx, n);
  for k := 0 to n - 1 do ResolveCharInto(Result, Root.FStyles[idx[k]].Char);
  ResolveCharInto(Result, f.Props);
end;

function TRichDoc.ResolveRun(i, j: Integer): TCharAttrs;
begin
  Result := ResolveFormat(i, FParas[i].Runs[j].Fmt);
end;

function TRichDoc.Clamp(p: TDocPos): TDocPos;
begin
  Result := p;
  if Result.Para < 0 then Result := DocPos(0, 0);
  if Result.Para > High(FParas) then Result := DocPos(High(FParas), ParaLength(High(FParas)));
  if Result.Offset < 0 then Result.Offset := 0;
  if Result.Offset > ParaLength(Result.Para) then Result.Offset := ParaLength(Result.Para);
end;

function TRichDoc.Compare(a, b: TDocPos): Integer;
begin
  if a.Para <> b.Para then Result := a.Para - b.Para else Result := a.Offset - b.Offset;
end;

function TRichDoc.DocEnd: TDocPos;
begin
  Result := DocPos(High(FParas), ParaLength(High(FParas)));
end;

function TRichDoc.FormatAt(p: TDocPos): TRunFormat;
var
  j, rs, re: Integer;
begin
  p := Clamp(p);
  with FParas[p.Para] do
  begin
    if p.Offset = 0 then Exit(Runs[0].Fmt);
    rs := 0;
    for j := 0 to High(Runs) do
    begin
      re := rs + Length(Runs[j].Text);
      if p.Offset <= re then Exit(Runs[j].Fmt);
      rs := re;
    end;
    Result := Runs[High(Runs)].Fmt;
  end;
end;

function TRichDoc.StyleSetsFont(const PStyle, CStyle: string): Boolean;
var
  idx: array[0..MaxChain - 1] of Integer;
  n, k: Integer;
begin
  Result := False;
  Chain(PStyle, skParagraph, idx, n);
  for k := 0 to n - 1 do
    if cfName in Root.FStyles[idx[k]].Char.Has then Exit(True);
  Chain(CStyle, skCharacter, idx, n);
  for k := 0 to n - 1 do
    if cfName in Root.FStyles[idx[k]].Char.Has then Exit(True);
end;

function TRichDoc.EffectiveAt(p: TDocPos): TCharAttrs;
begin
  p := Clamp(p);
  Result := ResolveFormat(p.Para, FormatAt(p));
end;

function TRichDoc.GetText(a, b: TDocPos): UnicodeString;
var
  i, lo, hi: Integer;
  t: UnicodeString;
  p: TDocPos;
begin
  a := Clamp(a);
  b := Clamp(b);
  if Compare(a, b) > 0 then begin p := a; a := b; b := p; end;
  Result := '';
  for i := a.Para to b.Para do
  begin
    t := ParaText(i);
    lo := 0;
    hi := Length(t);
    if i = a.Para then lo := a.Offset;
    if i = b.Para then hi := b.Offset;
    if i > a.Para then Result := Result + #10;
    Result := Result + Copy(t, lo + 1, hi - lo);
  end;
end;

function TRichDoc.PlainText: UnicodeString;
begin
  Result := GetText(DocPos(0, 0), DocEnd);
end;

{ ----- editing }

procedure TRichDoc.SetPlainText(const s: UnicodeString);
begin
  SetLength(FParas, 1);
  FParas[0] := NewEmptyPara(FStoryStyle, EmptyFormat);
  FUndo := nil;
  FRedo := nil;
  InsertText(DocPos(0, 0), s, EmptyFormat);
  FUndo := nil;
  Changed;
end;

function TRichDoc.InsertText(p: TDocPos; const s: UnicodeString; const Fmt: TRunFormat): TDocPos;
var
  f: TRunFormat;
  txt: UnicodeString;
  k: Integer;
begin
  f := Fmt;
  f.Field := fkNone;      { typing next to a field does not continue the field }
  f.Image := 0;
  f.ImgW := 0;
  f.ImgH := 0;
  f.Wrap := iwInline;
  { a picture's place holder is no text: it is dropped from what is typed or pasted }
  txt := s;
  k := Pos(ImageChar, txt);
  while k > 0 do
  begin
    Delete(txt, k, 1);
    k := Pos(ImageChar, txt);
  end;
  Result := InsertRaw(p, txt, f);
end;

function TRichDoc.AddImage(const Data: RawByteString; const Alt: string): Integer;
var
  w, h: Integer;
  mime: string;
  R: TRichDoc;
begin
  Result := 0;
  if not ImageInfo(Data, mime, w, h) then Exit;
  R := Root;
  SetLength(R.FImages, Length(R.FImages) + 1);
  R.FImages[High(R.FImages)].Data := Data;
  R.FImages[High(R.FImages)].Mime := mime;
  R.FImages[High(R.FImages)].PxW := w;
  R.FImages[High(R.FImages)].PxH := h;
  R.FImages[High(R.FImages)].Alt := Alt;
  Result := Length(R.FImages);
end;

function TRichDoc.ImageCount: Integer;
begin
  Result := Length(Root.FImages);
end;

function TRichDoc.ImageAt(Id: Integer): TDocImage;
begin
  if (Id >= 1) and (Id <= Length(Root.FImages)) then Result := Root.FImages[Id - 1]
  else Result := Default(TDocImage);
end;

procedure TRichDoc.SetImageAlt(Id: Integer; const Alt: string);
begin
  if (Id >= 1) and (Id <= Length(Root.FImages)) then Root.FImages[Id - 1].Alt := Alt;
end;

procedure TRichDoc.ClearImages;
begin
  Root.FImages := nil;
end;

function TRichDoc.InsertImage(p: TDocPos; Id, WTw, HTw: Integer; const Fmt: TRunFormat): TDocPos;
var
  f: TRunFormat;
  im: TDocImage;
begin
  Result := p;
  if (Id < 1) or (Id > Length(Root.FImages)) then Exit;
  im := Root.FImages[Id - 1];
  if WTw <= 0 then WTw := im.PxW * 15;
  if HTw <= 0 then HTw := Round(WTw * im.PxH / im.PxW);
  f := Fmt;
  f.Field := fkNone;
  f.Image := Id;
  f.ImgW := WTw;
  f.ImgH := HTw;
  Result := InsertRaw(p, UnicodeString(ImageChar), f);
end;

procedure TRichDoc.SetImageWrap(p: TDocPos; Wrap: TImageWrap);
var
  Res: TParaArray;
  k, n, off: Integer;
begin
  if (p.Para < 0) or (p.Para >= Length(FParas)) then Exit;
  Res := Copy(FParas, p.Para, 1);
  Res[0].Runs := Copy(Res[0].Runs, 0, Length(Res[0].Runs));
  off := 0;
  for k := 0 to High(Res[0].Runs) do
  begin
    n := Length(Res[0].Runs[k].Text);
    if (off = p.Offset) and (Res[0].Runs[k].Fmt.Image <> 0) then
    begin
      if Res[0].Runs[k].Fmt.Wrap = Wrap then Exit;
      Res[0].Runs[k].Fmt.Wrap := Wrap;
      ReplaceParas(p.Para, 1, Res);
      Exit;
    end;
    Inc(off, n);
  end;
end;

procedure TRichDoc.ResizeImage(p: TDocPos; WTw, HTw: Integer);
var
  Res: TParaArray;
  k, n, off: Integer;
begin
  if (p.Para < 0) or (p.Para >= Length(FParas)) or (WTw < 60) or (HTw < 60) then Exit;
  Res := Copy(FParas, p.Para, 1);
  Res[0].Runs := Copy(Res[0].Runs, 0, Length(Res[0].Runs));      { not shared with the paragraph that undo keeps }
  off := 0;
  for k := 0 to High(Res[0].Runs) do
  begin
    n := Length(Res[0].Runs[k].Text);
    if (off = p.Offset) and (Res[0].Runs[k].Fmt.Image <> 0) then
    begin
      Res[0].Runs[k].Fmt.ImgW := WTw;
      Res[0].Runs[k].Fmt.ImgH := HTw;
      ReplaceParas(p.Para, 1, Res);
      Exit;
    end;
    Inc(off, n);
  end;
end;

function TRichDoc.InsertField(p: TDocPos; Kind: TFieldKind; const Fmt: TRunFormat): TDocPos;
var
  f: TRunFormat;
begin
  f := Fmt;
  f.Field := Kind;
  Result := InsertRaw(p, UnicodeString(FieldChar), f);
end;

function CharFormatAt(const P: TPara; o: Integer): TRunFormat; forward;

function TRichDoc.InsertNote(p: TDocPos; const Text: string): TDocPos;
var
  f: TRunFormat;
begin
  f := EmptyFormat;
  f.Note := Text;
  Result := InsertField(p, fkNote, f);
end;

function TRichDoc.NoteAt(p: TDocPos; out Start: TDocPos; out Text: string): Boolean;
var
  k, o: Integer;
  f: TRunFormat;
begin
  Result := False;
  Text := '';
  Start := p;
  if (p.Para < 0) or (p.Para >= Length(FParas)) then Exit;
  for k := 0 to 1 do
  begin
    o := p.Offset - k;
    if (o < 0) or (o >= ParaLength(p.Para)) then Continue;
    f := CharFormatAt(FParas[p.Para], o);
    if f.Field = fkNote then
    begin
      Start := DocPos(p.Para, o);
      Text := f.Note;
      Exit(True);
    end;
  end;
end;

procedure TRichDoc.SetNoteText(Start: TDocPos; const Text: string);
var
  Res: TParaArray;
  k, n, off: Integer;
begin
  if (Start.Para < 0) or (Start.Para >= Length(FParas)) then Exit;
  Res := Copy(FParas, Start.Para, 1);
  Res[0].Runs := Copy(Res[0].Runs, 0, Length(Res[0].Runs));
  off := 0;
  for k := 0 to High(Res[0].Runs) do
  begin
    n := Length(Res[0].Runs[k].Text);
    if (off = Start.Offset) and (Res[0].Runs[k].Fmt.Field = fkNote) then
    begin
      Res[0].Runs[k].Fmt.Note := Text;
      ReplaceParas(Start.Para, 1, Res);
      Exit;
    end;
    Inc(off, n);
  end;
end;

function TRichDoc.InsertRaw(p: TDocPos; const s: UnicodeString; const Fmt: TRunFormat): TDocPos;
var
  Segs: array of UnicodeString;
  Txt: UnicodeString;
  i, st, n, si: Integer;
  L, R: TRunArray;
  Res: TParaArray;
  Src: TPara;
begin
  p := Clamp(p);
  Txt := UnicodeStringReplace(s, #13#10, #10, [rfReplaceAll]);
  Txt := UnicodeStringReplace(Txt, #13, #10, [rfReplaceAll]);
  if Txt = '' then Exit(p);
  Segs := nil;
  st := 1;
  for i := 1 to Length(Txt) + 1 do
    if (i > Length(Txt)) or (Txt[i] = #10) then
    begin
      SetLength(Segs, Length(Segs) + 1);
      Segs[High(Segs)] := Copy(Txt, st, i - st);
      st := i + 1;
    end;
  Src := FParas[p.Para];
  SplitRuns(Src, p.Offset, L, R);
  n := Length(Segs);
  SetLength(Res, n);
  for i := 0 to n - 1 do
  begin
    Res[i] := Default(TPara);
    Res[i].StyleName := Src.StyleName;
    Res[i].Direct := Src.Direct;
    Res[i].Cell := Src.Cell;
    if i = 0 then begin Res[i].Tbl := Src.Tbl; Res[i].Bookmark := Src.Bookmark; Res[i].Source := Src.Source; end;
    if i = 0 then AppendRuns(Res[i].Runs, L);
    AddRun(Res[i].Runs, Segs[i], Fmt);
    if i = n - 1 then AppendRuns(Res[i].Runs, R);
    Normalize(Res[i], Fmt);
  end;
  { Enter at the end of a paragraph starts the style that is meant to follow it (Heading 1 -> Normal) }
  if (n > 1) and (RunsLength(R) = 0) and (Segs[n - 1] = '') and FindStyle(Src.StyleName, si) and
     (Root.FStyles[si].NextStyle <> '') then
  begin
    Res[n - 1].StyleName := Root.FStyles[si].NextStyle;
    Res[n - 1].Direct := Default(TParaProps);
  end;
  ReplaceParas(p.Para, 1, Res);
  Result := DocPos(p.Para + n - 1, Length(Segs[n - 1]));
  if n = 1 then Result.Offset := p.Offset + Length(Segs[0]);
end;

{ ===================================================================== tables }

type
  TCellParas = TParaArray;
  TGridRow = array of TCellParas;
  TGrid = array of TGridRow;

function TRichDoc.InTable(Para: Integer): Boolean;
begin
  Result := (Para >= 0) and (Para < Length(FParas)) and (FParas[Para].Cell.Table <> 0);
end;

function TRichDoc.TableExtent(Para: Integer; out First, Last: Integer): Boolean;
var
  t: Integer;
begin
  First := Para;
  Last := Para;
  Result := InTable(Para);
  if not Result then Exit;
  t := FParas[Para].Cell.Table;
  while (First > 0) and (FParas[First - 1].Cell.Table = t) do Dec(First);
  while (Last < High(FParas)) and (FParas[Last + 1].Cell.Table = t) do Inc(Last);
end;

function TRichDoc.TableProps(Para: Integer): TTableProps;
var
  f, l: Integer;
begin
  Result := Default(TTableProps);
  if TableExtent(Para, f, l) then Result := FParas[f].Tbl;
end;

function TRichDoc.TableRows(Para: Integer): Integer;
var
  f, l: Integer;
begin
  Result := 0;
  if TableExtent(Para, f, l) then Result := FParas[l].Cell.Row + 1;
end;

function TRichDoc.CellStart(Para: Integer): Integer;
begin
  Result := Para;
  while (Result > 0) and SameCell(FParas[Result - 1].Cell, FParas[Para].Cell) and (FParas[Para].Cell.Table <> 0) do Dec(Result);
end;

function TRichDoc.NextCell(Para: Integer; Forward: Boolean): Integer;
var
  f, l, k: Integer;
begin
  Result := -1;
  if not TableExtent(Para, f, l) then Exit;
  if Forward then
  begin
    k := Para;
    while (k <= l) and SameCell(FParas[k].Cell, FParas[Para].Cell) do Inc(k);
    if k <= l then Result := k;
  end
  else
  begin
    k := CellStart(Para) - 1;
    if k >= f then Result := CellStart(k);
  end;
end;

procedure SetSpan(var Cell: TCellParas; n: Integer);
var
  k: Integer;
begin
  for k := 0 to High(Cell) do
    if n > 1 then Cell[k].Cell.Span := n else Cell[k].Cell.Span := 0;
end;

function TRichDoc.CellSpan(Para: Integer): Integer;
begin
  Result := 1;
  if (Para >= 0) and (Para < Length(FParas)) and (FParas[Para].Cell.Table <> 0) then Result := Max(1, FParas[Para].Cell.Span);
end;

{ is the cell (a list of paragraphs) just one empty paragraph? }
function BlankCell(const Cell: TCellParas): Boolean;
var
  k, j: Integer;
begin
  for k := 0 to High(Cell) do
    for j := 0 to High(Cell[k].Runs) do
      if Cell[k].Runs[j].Text <> '' then Exit(False);
  Result := Length(Cell) <= 1;
end;

{ the paragraphs of a table sorted into a grid of cells }
procedure ReadGrid(const Paras: TParaArray; First, Last: Integer; out Grid: TGrid; out Props: TTableProps);
var
  k, r, c, rows, cols: Integer;
begin
  Props := Paras[First].Tbl;
  cols := Length(Props.Cols);
  rows := Paras[Last].Cell.Row + 1;
  Grid := nil;
  SetLength(Grid, rows);
  for r := 0 to rows - 1 do SetLength(Grid[r], cols);
  for k := First to Last do
  begin
    r := Paras[k].Cell.Row;
    c := Paras[k].Cell.Col;
    if (r < rows) and (c < cols) then
    begin
      SetLength(Grid[r][c], Length(Grid[r][c]) + 1);
      Grid[r][c][High(Grid[r][c])] := Paras[k];
    end;
  end;
end;

{ the paragraphs of a grid, numbered, with the properties on the first }
function WriteGrid(const Grid: TGrid; TableId: Integer; Props: TTableProps; const Blank: TPara): TParaArray;
var
  r, c, k, n, cover, span: Integer;
  P: TPara;
begin
  Result := nil;
  Props.Cols := Copy(Props.Cols, 0, Length(Props.Cols));
  for r := 0 to High(Grid) do
  begin
    cover := 0;
    for c := 0 to High(Grid[r]) do
    begin
      { a cell covered by the one before it has no paragraphs }
      if cover > 0 then begin Dec(cover); Grid[r][c] := nil; Continue; end;
      n := Length(Grid[r][c]);
      if n = 0 then
      begin
        SetLength(Grid[r][c], 1);
        Grid[r][c][0] := Blank;
        n := 1;
      end;
      span := Max(1, Grid[r][c][0].Cell.Span);
      if c + span > Length(Grid[r]) then span := Length(Grid[r]) - c;
      cover := span - 1;
      for k := 0 to n - 1 do
      begin
        P := Grid[r][c][k];
        if span > 1 then P.Cell.Span := span else P.Cell.Span := 0;
        P.Cell.Table := TableId;
        P.Cell.Row := r;
        P.Cell.Col := c;
        P.Tbl := Default(TTableProps);
        if (r = 0) and (c = 0) and (k = 0) then P.Tbl := Props;
        SetLength(Result, Length(Result) + 1);
        Result[High(Result)] := P;
      end;
    end;
  end;
end;

function TRichDoc.InsertTable(After, Rows, Cols: Integer): Integer;
var
  Grid: TGrid;
  Props: TTableProps;
  Res: TParaArray;
  Blank: TPara;
  r, c, id, k, w: Integer;
  ps: TPageSetup;
begin
  Result := -1;
  if (Root <> Self) or (After < 0) or (After >= Length(FParas)) or InTable(After) or (Rows < 1) or (Cols < 1) then Exit;
  id := 0;
  for k := 0 to High(FParas) do
    if FParas[k].Cell.Table > id then id := FParas[k].Cell.Table;
  Inc(id);
  ps := PageSetup;
  w := (ps.Width - ps.MarginLeft - ps.MarginRight) div Cols;
  Props := Default(TTableProps);
  SetLength(Props.Cols, Cols);
  for c := 0 to Cols - 1 do Props.Cols[c] := w;
  Props.HeaderRows := 0;
  Props.Borders := True;
  Blank := NewEmptyPara('Normal', EmptyFormat);
  SetLength(Grid, Rows);
  for r := 0 to Rows - 1 do SetLength(Grid[r], Cols);
  Res := WriteGrid(Grid, id, Props, Blank);
  { a paragraph always follows a table, so there is a place to type after it }
  if (After = High(FParas)) or InTable(After + 1) then
  begin
    SetLength(Res, Length(Res) + 1);
    Res[High(Res)] := NewEmptyPara(FParas[After].StyleName, EmptyFormat);
    Res[High(Res)].Direct := Default(TParaProps);
  end;
  ReplaceParas(After + 1, 0, Res);
  Result := After + 1;
end;

function TRichDoc.ConvertToTable(First, Rows, Cols, HeaderRows: Integer): Integer;
var
  Grid: TGrid;
  Props: TTableProps;
  Res: TParaArray;
  r, c, k, id, w: Integer;
  ps: TPageSetup;
begin
  Result := -1;
  if (Root <> Self) or (Rows < 1) or (Cols < 1) or (First < 0) or (First + Rows * Cols > Length(FParas)) then Exit;
  for k := First to First + Rows * Cols - 1 do
    if InTable(k) then Exit;
  id := 0;
  for k := 0 to High(FParas) do
    if FParas[k].Cell.Table > id then id := FParas[k].Cell.Table;
  Inc(id);
  ps := PageSetup;
  w := (ps.Width - ps.MarginLeft - ps.MarginRight) div Cols;
  Props := Default(TTableProps);
  SetLength(Props.Cols, Cols);
  for c := 0 to Cols - 1 do Props.Cols[c] := w;
  Props.HeaderRows := HeaderRows;
  Props.Borders := True;
  SetLength(Grid, Rows);
  for r := 0 to Rows - 1 do
  begin
    SetLength(Grid[r], Cols);
    for c := 0 to Cols - 1 do
    begin
      SetLength(Grid[r][c], 1);
      Grid[r][c][0] := FParas[First + r * Cols + c];
    end;
  end;
  Res := WriteGrid(Grid, id, Props, NewEmptyPara('Normal', EmptyFormat));
  k := First + Rows * Cols;
  if (k > High(FParas)) or InTable(k) then
  begin
    SetLength(Res, Length(Res) + 1);
    Res[High(Res)] := NewEmptyPara('Normal', EmptyFormat);
    ReplaceParas(First, Rows * Cols, Res);
  end
  else ReplaceParas(First, Rows * Cols, Res);
  Result := First;
end;

function TRichDoc.TableInsertRow(Para: Integer; Below: Boolean): Integer;
var
  f, l, r, c, k: Integer;
  Grid, G2: TGrid;
  Props: TTableProps;
  Res: TParaArray;
  Blank: TPara;
begin
  Result := -1;
  if not TableExtent(Para, f, l) then Exit;
  ReadGrid(FParas, f, l, Grid, Props);
  r := FParas[Para].Cell.Row;
  if Below then Inc(r);
  SetLength(G2, Length(Grid) + 1);
  for k := 0 to High(G2) do
    if k < r then G2[k] := Grid[k]
    else if k > r then G2[k] := Grid[k - 1]
    else SetLength(G2[k], Length(Props.Cols));
  if r < Props.HeaderRows then Inc(Props.HeaderRows);
  Blank := NewEmptyPara('Normal', EmptyFormat);
  Res := WriteGrid(G2, FParas[Para].Cell.Table, Props, Blank);
  ReplaceParas(f, l - f + 1, Res);
  { the new row's first paragraph }
  for k := 0 to High(Res) do
    if (Res[k].Cell.Row = r) and (Res[k].Cell.Col = 0) then Exit(f + k);
  c := 0;
  Result := f + c;
end;

function TRichDoc.TableInsertColumn(Para: Integer; Right: Boolean): Integer;
var
  f, l, r, c, k, w, cs: Integer;
  Grid, G2: TGrid;
  Props, P2: TTableProps;
  Res: TParaArray;
  Blank: TPara;
begin
  Result := -1;
  if not TableExtent(Para, f, l) then Exit;
  ReadGrid(FParas, f, l, Grid, Props);
  c := FParas[Para].Cell.Col;
  { next to a merged cell, the new column is beside all of it }
  cs := CellSpan(Para);
  if Right then Inc(c, cs);
  { the new column takes half of the width of the one it is made next to }
  P2 := Props;
  SetLength(P2.Cols, Length(Props.Cols) + 1);
  k := FParas[Para].Cell.Col;
  if Right then Inc(k, cs - 1);
  w := Props.Cols[k] div 2;
  for r := 0 to High(P2.Cols) do
    if r < c then P2.Cols[r] := Props.Cols[r]
    else if r > c then P2.Cols[r] := Props.Cols[r - 1]
    else P2.Cols[r] := w;
  if Right then P2.Cols[k] := Props.Cols[k] - w else P2.Cols[k + 1] := Props.Cols[k] - w;
  SetLength(G2, Length(Grid));
  for r := 0 to High(Grid) do
  begin
    SetLength(G2[r], Length(P2.Cols));
    for k := 0 to High(G2[r]) do
      if k < c then G2[r][k] := Grid[r][k]
      else if k > c then G2[r][k] := Grid[r][k - 1];
    { a merged cell the new column is inside of grows by it }
    for k := c - 1 downto 0 do
      if Length(G2[r][k]) > 0 then
      begin
        if k + Max(1, G2[r][k][0].Cell.Span) > c then SetSpan(G2[r][k], Max(1, G2[r][k][0].Cell.Span) + 1);
        Break;
      end;
  end;
  Blank := NewEmptyPara('Normal', EmptyFormat);
  Res := WriteGrid(G2, FParas[Para].Cell.Table, P2, Blank);
  k := FParas[Para].Cell.Row;
  ReplaceParas(f, l - f + 1, Res);
  for r := 0 to High(Res) do
    if (Res[r].Cell.Row = k) and (Res[r].Cell.Col = c) then Exit(f + r);
  Result := f;
end;

function TRichDoc.TableDelete(Para: Integer): Integer;
var
  f, l: Integer;
  Res: TParaArray;
begin
  Result := -1;
  if not TableExtent(Para, f, l) then Exit;
  Res := nil;
  ReplaceParas(f, l - f + 1, Res);
  { a table is always followed by a paragraph, which is the one that is left at its place }
  Result := f;
  if Result > High(FParas) then Result := High(FParas);
end;

function TRichDoc.TableDeleteRow(Para: Integer): Integer;
var
  f, l, r, k: Integer;
  Grid, G2: TGrid;
  Props: TTableProps;
  Res: TParaArray;
begin
  Result := -1;
  if not TableExtent(Para, f, l) then Exit;
  ReadGrid(FParas, f, l, Grid, Props);
  if Length(Grid) = 1 then Exit(TableDelete(Para));
  r := FParas[Para].Cell.Row;
  SetLength(G2, Length(Grid) - 1);
  for k := 0 to High(G2) do
    if k < r then G2[k] := Grid[k] else G2[k] := Grid[k + 1];
  if (r < Props.HeaderRows) then Dec(Props.HeaderRows);
  Res := WriteGrid(G2, FParas[Para].Cell.Table, Props, NewEmptyPara('Normal', EmptyFormat));
  ReplaceParas(f, l - f + 1, Res);
  if r > High(G2) then r := High(G2);
  for k := 0 to High(Res) do
    if (Res[k].Cell.Row = r) and (Res[k].Cell.Col = 0) then Exit(f + k);
  Result := f;
end;

function TRichDoc.TableDeleteColumn(Para: Integer): Integer;
var
  f, l, r, c, k, row: Integer;
  Grid, G2: TGrid;
  Props, P2: TTableProps;
  Res: TParaArray;
begin
  Result := -1;
  if not TableExtent(Para, f, l) then Exit;
  ReadGrid(FParas, f, l, Grid, Props);
  if Length(Props.Cols) = 1 then Exit(TableDelete(Para));
  c := FParas[Para].Cell.Col;
  row := FParas[Para].Cell.Row;
  P2 := Props;
  SetLength(P2.Cols, Length(Props.Cols) - 1);
  for k := 0 to High(P2.Cols) do
    if k < c then P2.Cols[k] := Props.Cols[k] else P2.Cols[k] := Props.Cols[k + 1];
  { the width of the removed column goes to its neighbour }
  if c > High(P2.Cols) then Inc(P2.Cols[High(P2.Cols)], Props.Cols[c]) else Inc(P2.Cols[c], Props.Cols[c]);
  SetLength(G2, Length(Grid));
  for r := 0 to High(Grid) do
  begin
    SetLength(G2[r], Length(P2.Cols));
    for k := 0 to High(G2[r]) do
      if k < c then G2[r][k] := Grid[r][k] else G2[r][k] := Grid[r][k + 1];
    { a merged cell the column was part of is one column narrower: its text stays, and when it began with the column it begins
      with the next one }
    if Length(Grid[r][c]) > 0 then
    begin
      if Max(1, Grid[r][c][0].Cell.Span) > 1 then
      begin
        G2[r][c] := Grid[r][c];
        SetSpan(G2[r][c], Grid[r][c][0].Cell.Span - 1);
        for k := c + 1 to High(G2[r]) do G2[r][k] := Grid[r][k + 1];
      end;
    end
    else
      for k := c - 1 downto 0 do
        if Length(Grid[r][k]) > 0 then
        begin
          if k + Max(1, Grid[r][k][0].Cell.Span) > c then SetSpan(G2[r][k], Max(1, Grid[r][k][0].Cell.Span) - 1);
          Break;
        end;
  end;
  Res := WriteGrid(G2, FParas[Para].Cell.Table, P2, NewEmptyPara('Normal', EmptyFormat));
  ReplaceParas(f, l - f + 1, Res);
  if c > High(P2.Cols) then c := High(P2.Cols);
  for k := 0 to High(Res) do
    if (Res[k].Cell.Row = row) and (Res[k].Cell.Col = c) then Exit(f + k);
  Result := f;
end;

function TRichDoc.TableMerge(Para1, Para2: Integer): Integer;
var
  f, l, r, c1, c2, c, k, j: Integer;
  Grid: TGrid;
  Props: TTableProps;
  Res: TParaArray;
  joined: TCellParas;
begin
  Result := -1;
  if not TableExtent(Para1, f, l) then Exit;
  if (Para2 < f) or (Para2 > l) then Exit;
  if FParas[Para1].Cell.Row <> FParas[Para2].Cell.Row then Exit;
  c1 := Min(FParas[Para1].Cell.Col, FParas[Para2].Cell.Col);
  c2 := Max(FParas[Para1].Cell.Col + CellSpan(Para1), FParas[Para2].Cell.Col + CellSpan(Para2)) - 1;
  if Para1 = Para2 then c2 := FParas[Para1].Cell.Col + CellSpan(Para1);       { with the next cell }
  ReadGrid(FParas, f, l, Grid, Props);
  r := FParas[Para1].Cell.Row;
  { the next cell can itself be a merged one }
  if (Para1 = Para2) then
  begin
    if c2 >= Length(Props.Cols) then Exit;
    if Length(Grid[r][c2]) > 0 then c2 := c2 + Max(1, Grid[r][c2][0].Cell.Span) - 1;
  end;
  if c2 >= Length(Props.Cols) then c2 := High(Props.Cols);
  if c2 <= c1 then Exit;
  joined := nil;
  for c := c1 to c2 do
    if (Length(Grid[r][c]) > 0) and not BlankCell(Grid[r][c]) then
      for k := 0 to High(Grid[r][c]) do
      begin
        SetLength(joined, Length(joined) + 1);
        joined[High(joined)] := Grid[r][c][k];
      end;
  if Length(joined) = 0 then joined := Grid[r][c1];
  for j := 0 to High(joined) do joined[j].Cell.Col := c1;
  SetSpan(joined, c2 - c1 + 1);
  Grid[r][c1] := joined;
  for c := c1 + 1 to c2 do Grid[r][c] := nil;
  Res := WriteGrid(Grid, FParas[Para1].Cell.Table, Props, NewEmptyPara('Normal', EmptyFormat));
  ReplaceParas(f, l - f + 1, Res);
  for k := 0 to High(Res) do
    if (Res[k].Cell.Row = r) and (Res[k].Cell.Col = c1) then Exit(f + k);
  Result := f;
end;

function TRichDoc.TableSplit(Para: Integer): Integer;
var
  f, l, r, c, k: Integer;
  Grid: TGrid;
  Props: TTableProps;
  Res: TParaArray;
begin
  Result := -1;
  if not TableExtent(Para, f, l) then Exit;
  if CellSpan(Para) < 2 then Exit;
  ReadGrid(FParas, f, l, Grid, Props);
  r := FParas[Para].Cell.Row;
  c := FParas[Para].Cell.Col;
  SetSpan(Grid[r][c], 1);
  Res := WriteGrid(Grid, FParas[Para].Cell.Table, Props, NewEmptyPara('Normal', EmptyFormat));
  ReplaceParas(f, l - f + 1, Res);
  for k := 0 to High(Res) do
    if (Res[k].Cell.Row = r) and (Res[k].Cell.Col = c) then Exit(f + k);
  Result := f;
end;

procedure TRichDoc.SetTableProps(Para: Integer; const Props: TTableProps);
var
  f, l: Integer;
  Res: TParaArray;
begin
  if not TableExtent(Para, f, l) then Exit;
  if Length(Props.Cols) <> Length(FParas[f].Tbl.Cols) then Exit;
  Res := Copy(FParas, f, 1);
  Res[0].Tbl := Props;
  Res[0].Tbl.Cols := Copy(Props.Cols, 0, Length(Props.Cols));
  ReplaceParas(f, 1, Res);
end;

function SearchWordCh(c: WideChar): Boolean;
begin
  Result := (c = '_') or ((c >= '0') and (c <= '9')) or ((c >= 'A') and (c <= 'Z')) or ((c >= 'a') and (c <= 'z')) or (c > #$7F);
end;

{ lower case, one character for one character (Latin, Greek and Cyrillic; needs no string manager) }
function FoldCase(const s: UnicodeString): UnicodeString;
var
  i: Integer;
  c: Word;
begin
  Result := s;
  for i := 1 to Length(Result) do
  begin
    c := Ord(Result[i]);
    case c of
      $41..$5A, $C0..$D6, $D8..$DE, $391..$3A9, $410..$42F: Inc(c, 32);
      $400..$40F: Inc(c, 80);
    end;
    Result[i] := WideChar(c);
  end;
end;

{ the first (last, when Backward) match of N in T whose start is in [Lo, Hi]; 0 if none; both already case-folded }
function MatchIn(const T, N: UnicodeString; Lo, Hi: Integer; Backward, WholeWord: Boolean): Integer;
var
  i, step, last: Integer;
  ok: Boolean;
begin
  Result := 0;
  if (N = '') or (Length(N) > Length(T)) then Exit;
  if Hi > Length(T) - Length(N) + 1 then Hi := Length(T) - Length(N) + 1;
  if Lo < 1 then Lo := 1;
  if Lo > Hi then Exit;
  if Backward then begin i := Hi; step := -1; last := Lo; end
  else begin i := Lo; step := 1; last := Hi; end;
  while (step > 0) and (i <= last) or (step < 0) and (i >= last) do
  begin
    if CompareMem(@T[i], @N[1], Length(N) * SizeOf(WideChar)) then
    begin
      ok := True;
      if WholeWord then
      begin
        if (i > 1) and SearchWordCh(T[i - 1]) and SearchWordCh(N[1]) then ok := False;
        if (i + Length(N) <= Length(T)) and SearchWordCh(T[i + Length(N)]) and SearchWordCh(N[Length(N)]) then ok := False;
      end;
      if ok then Exit(i);
    end;
    Inc(i, step);
  end;
end;

function TRichDoc.FindText(const Needle: UnicodeString; From: TDocPos; Backward, MatchCase, WholeWord: Boolean;
  out A, B: TDocPos; out Wrapped: Boolean): Boolean;
var
  n, t: UnicodeString;
  k, cnt, step, i, hit: Integer;
begin
  Result := False;
  Wrapped := False;
  A := From;
  B := From;
  if (Needle = '') or (Pos(#10, Needle) > 0) then Exit;
  From := Clamp(From);
  if MatchCase then n := Needle else n := FoldCase(Needle);
  cnt := Length(FParas);
  if Backward then step := -1 else step := 1;
  k := From.Para;
  { the paragraph of From, then the others, then the first paragraph's part before From again }
  for i := 0 to cnt do
  begin
    t := ParaText(k);
    if not MatchCase then t := FoldCase(t);
    if (i = 0) and not Backward then hit := MatchIn(t, n, From.Offset + 1, Length(t), False, WholeWord)
    else if (i = 0) and Backward then hit := MatchIn(t, n, 1, From.Offset - Length(n) + 1, True, WholeWord)
    else if (i = cnt) and not Backward then hit := MatchIn(t, n, 1, From.Offset, False, WholeWord)
    else if (i = cnt) and Backward then hit := MatchIn(t, n, From.Offset - Length(n) + 2, Length(t), True, WholeWord)
    else hit := MatchIn(t, n, 1, Length(t), Backward, WholeWord);
    if hit > 0 then
    begin
      A := DocPos(k, hit - 1);
      B := DocPos(k, hit - 1 + Length(n));
      Wrapped := (i > 0) and (((k < From.Para) and not Backward) or ((k > From.Para) and Backward) or (i = cnt));
      Exit(True);
    end;
    Inc(k, step);
    if k >= cnt then k := 0;
    if k < 0 then k := cnt - 1;
  end;
end;

function TRichDoc.ReplaceMatch(A, B: TDocPos; const Repl: UnicodeString): TDocPos;
var
  f: TRunFormat;
begin
  f := FormatAt(DocPos(A.Para, A.Offset + 1));
  BeginGroup;
  try
    DeleteRange(A, B);
    Result := A;
    if Repl <> '' then Result := InsertText(A, Repl, f);
  finally
    EndGroup;
  end;
end;

function TRichDoc.ReplaceAll(const Needle, Repl: UnicodeString; MatchCase, WholeWord: Boolean): Integer;
var
  starts: array of TDocPos;
  a, b, p: TDocPos;
  wr: Boolean;
  i: Integer;
begin
  Result := 0;
  starts := nil;
  p := DocPos(0, 0);
  while FindText(Needle, p, False, MatchCase, WholeWord, a, b, wr) and not wr do
  begin
    SetLength(starts, Length(starts) + 1);
    starts[High(starts)] := a;
    p := b;
  end;
  if starts = nil then Exit;
  BeginGroup;
  try
    for i := High(starts) downto 0 do        { from the end, so earlier positions stay right }
    begin
      ReplaceMatch(starts[i], DocPos(starts[i].Para, starts[i].Offset + Length(Needle)), Repl);
      Inc(Result);
    end;
  finally
    EndGroup;
  end;
end;

function TRichDoc.Slice(a, b: TDocPos): TParaArray;
var
  k, n: Integer;
  L, R, Tmp: TRunArray;
  P: TPara;
begin
  a := Clamp(a);
  b := Clamp(b);
  if Compare(a, b) > 0 then Exit(Slice(b, a));
  Result := nil;
  SetLength(Result, b.Para - a.Para + 1);
  for k := a.Para to b.Para do
  begin
    P := FParas[k];
    R := Copy(P.Runs, 0, Length(P.Runs));
    if k = b.Para then
    begin
      SplitRuns(P, b.Offset, L, Tmp);
      R := L;
      P.Runs := R;
    end;
    if k = a.Para then
    begin
      SplitRuns(P, a.Offset, Tmp, L);
      R := L;
    end;
    n := k - a.Para;
    Result[n] := Default(TPara);
    Result[n].StyleName := P.StyleName;
    Result[n].Direct := P.Direct;
    Result[n].Runs := R;
    Normalize(Result[n], EmptyFormat);
  end;
end;

function TRichDoc.InsertParas(p: TDocPos; const Paras: TParaArray): TDocPos;
var
  i, j, np: Integer;
begin
  Result := Clamp(p);
  for i := 0 to High(Paras) do
  begin
    if i > 0 then
    begin
      Result := InsertText(Result, #10, EmptyFormat);
      np := Result.Para;
      SetParaStyle(np, np, Paras[i].StyleName);
      if Paras[i].Direct.Has <> [] then ApplyPara(np, np, Paras[i].Direct);
    end;
    for j := 0 to High(Paras[i].Runs) do
      if Paras[i].Runs[j].Text <> '' then Result := InsertRaw(Result, Paras[i].Runs[j].Text, Paras[i].Runs[j].Fmt);
  end;
end;

function TRichDoc.DeleteParas(First, Count: Integer): Boolean;
var
  k: Integer;
  none: TParaArray;
begin
  Result := False;
  if (Count < 1) or (First < 0) or (First + Count > Length(FParas)) or (Count >= Length(FParas)) then Exit;
  for k := First to First + Count - 1 do
    if FParas[k].Cell.Table <> 0 then Exit;
  none := nil;
  ReplaceParas(First, Count, none);
  Result := True;
end;

procedure TRichDoc.BeginGroup;
begin
  Inc(FGroupDepth);
  if FGroupDepth > 1 then Exit;          { groups inside a group are part of it }
  FGroupSnap := TakeSnapshot;
  FGroupMark := Length(FUndo);
  FCoalesce := False;
end;

procedure TRichDoc.EndGroup;
begin
  Dec(FGroupDepth);
  if (FGroupDepth > 0) or (Length(FUndo) <= FGroupMark) then Exit;
  SetLength(FUndo, FGroupMark);
  SetLength(FUndo, FGroupMark + 1);
  FUndo[FGroupMark] := FGroupSnap;
  FRedo := nil;
end;

procedure TRichDoc.DeleteRange(a, b: TDocPos);
var
  L, R, Tmp: TRunArray;
  Res: TParaArray;
  First: TPara;
  k, tf, tl: Integer;
begin
  a := Clamp(a);
  b := Clamp(b);
  if Compare(a, b) > 0 then DeleteRange(b, a)
  else if Compare(a, b) < 0 then
  begin
    { a deletion does not reach out of the cell it starts in, or into a table from outside; whole tables go with a
      range that passes them }
    if FParas[a.Para].Cell.Table <> 0 then
    begin
      k := a.Para;
      while (k < High(FParas)) and SameCell(FParas[k + 1].Cell, FParas[a.Para].Cell) do Inc(k);
      if b.Para > k then b := DocPos(k, ParaLength(k));
    end
    else
      for k := a.Para + 1 to b.Para do
        if FParas[k].Cell.Table <> 0 then
        begin
          TableExtent(k, tf, tl);
          if b.Para <= tl then b := DocPos(tf - 1, ParaLength(tf - 1));
          Break;
        end;
    if Compare(a, b) >= 0 then Exit;
    SplitRuns(FParas[a.Para], a.Offset, L, Tmp);
    SplitRuns(FParas[b.Para], b.Offset, Tmp, R);
    First := Default(TPara);
    First.StyleName := FParas[a.Para].StyleName;
    First.Direct := FParas[a.Para].Direct;
    First.Cell := FParas[a.Para].Cell;
    First.Tbl := FParas[a.Para].Tbl;
    First.Bookmark := FParas[a.Para].Bookmark;
    if First.Bookmark = '' then First.Bookmark := FParas[b.Para].Bookmark;
    First.Source := FParas[a.Para].Source;
    if First.Source = '' then First.Source := FParas[b.Para].Source;
    AppendRuns(First.Runs, L);
    AppendRuns(First.Runs, R);
    Normalize(First, EmptyFormat);
    SetLength(Res, 1);
    Res[0] := First;
    ReplaceParas(a.Para, b.Para - a.Para + 1, Res);
  end;
end;

procedure TRichDoc.ApplyChar(a, b: TDocPos; const Props: TCharProps; Drop: TCharFields);
var
  i, Lo, Hi: Integer;
  Res: TParaArray;
begin
  a := Clamp(a);
  b := Clamp(b);
  if Compare(a, b) > 0 then begin ApplyChar(b, a, Props, Drop); Exit; end;
  if Compare(a, b) = 0 then
  begin
    { an empty paragraph remembers the format typing in it will get }
    if ParaLength(a.Para) = 0 then
    begin
      Res := Copy(FParas, a.Para, 1);
      ChangeRange(Res[0], 0, 0, Props, Drop, False, '');
      ReplaceParas(a.Para, 1, Res);
    end;
    Exit;
  end;
  Res := Copy(FParas, a.Para, b.Para - a.Para + 1);
  for i := 0 to High(Res) do
  begin
    Lo := 0;
    Hi := RunsLength(Res[i].Runs);
    if a.Para + i = a.Para then Lo := a.Offset;
    if a.Para + i = b.Para then Hi := b.Offset;
    ChangeRange(Res[i], Lo, Hi, Props, Drop, False, '');
  end;
  ReplaceParas(a.Para, Length(Res), Res);
end;

procedure TRichDoc.SetBookmark(Para: Integer; const Name: string);
var
  k: Integer;
  P: TPara;
begin
  if (Para < 0) or (Para >= Length(FParas)) then Exit;
  BeginGroup;
  try
    if Name <> '' then
    begin
      k := FindBookmark(Name);
      if (k >= 0) and (k <> Para) then
      begin
        P := FParas[k];
        P.Bookmark := '';
        ReplaceParas(k, 1, [P]);
      end;
    end;
    P := FParas[Para];
    if P.Bookmark <> Name then
    begin
      P.Bookmark := Name;
      ReplaceParas(Para, 1, [P]);
    end;
  finally
    EndGroup;
  end;
end;

procedure TRichDoc.ReplaceBlock(First, OldCount: Integer; const Paras: TParaArray);
begin
  if (First < 0) or (OldCount < 0) or (First + OldCount > Length(FParas)) then Exit;
  ReplaceParas(First, OldCount, Paras);
end;

function TRichDoc.ParaSource(Para: Integer): string;
begin
  if (Para < 0) or (Para >= Length(FParas)) then Result := '' else Result := FParas[Para].Source;
end;

procedure TRichDoc.SetParaSource(Para: Integer; const Src: string);
var
  P: TParaArray;
begin
  if (Para < 0) or (Para >= Length(FParas)) or (FParas[Para].Source = Src) then Exit;
  SetLength(P, 1);
  P[0] := FParas[Para];
  P[0].Source := Src;
  ReplaceParas(Para, 1, P);
end;

function TRichDoc.ParaBookmark(Para: Integer): string;
begin
  if (Para < 0) or (Para >= Length(FParas)) then Result := '' else Result := FParas[Para].Bookmark;
end;

function TRichDoc.FindBookmark(const Name: string): Integer;
var
  i: Integer;
begin
  Result := -1;
  if Name = '' then Exit;
  for i := 0 to High(FParas) do
    if FParas[i].Bookmark = Name then Exit(i);
end;

function TRichDoc.BookmarkNames: TNameList;
var
  i: Integer;
begin
  Result := nil;
  for i := 0 to High(FParas) do
    if FParas[i].Bookmark <> '' then
    begin
      SetLength(Result, Length(Result) + 1);
      Result[High(Result)] := FParas[i].Bookmark;
    end;
end;

procedure TRichDoc.SetLink(a, b: TDocPos; const URL: string);
var
  i, Lo, Hi: Integer;
  Res: TParaArray;
  s: TStyleDef;
begin
  a := Clamp(a);
  b := Clamp(b);
  if Compare(a, b) > 0 then begin SetLink(b, a, URL); Exit; end;
  if Compare(a, b) = 0 then Exit;
  if (URL <> '') and not FindStyle(HyperlinkStyle, i) then
  begin
    s := Default(TStyleDef);
    s.Name := HyperlinkStyle; s.Kind := skCharacter; s.Role := 'hyperlink';
    s.Char.Has := [cfColor, cfUnderline];
    s.Char.Color := $0563C1;
    s.Char.Flags := [ffUnderline];
    DefineStyle(s);
  end;
  Res := Copy(FParas, a.Para, b.Para - a.Para + 1);
  for i := 0 to High(Res) do
  begin
    Lo := 0;
    Hi := RunsLength(Res[i].Runs);
    if i = 0 then Lo := a.Offset;
    if a.Para + i = b.Para then Hi := b.Offset;
    ChangeRange(Res[i], Lo, Hi, Default(TCharProps), [], False, '', True, URL);
  end;
  ReplaceParas(a.Para, Length(Res), Res);
end;

{ the format of the character at offset o (0-based) of paragraph i }
function CharFormatAt(const P: TPara; o: Integer): TRunFormat;
var
  j, rs: Integer;
begin
  rs := 0;
  for j := 0 to High(P.Runs) do
  begin
    if o < rs + Length(P.Runs[j].Text) then Exit(P.Runs[j].Fmt);
    Inc(rs, Length(P.Runs[j].Text));
  end;
  Result := EmptyFormat;
end;

function TRichDoc.LinkInside(p: TDocPos): Boolean;
begin
  p := Clamp(p);
  Result := False;
  if (p.Offset <= 0) or (p.Offset >= ParaLength(p.Para)) then Exit;
  Result := (CharFormatAt(FParas[p.Para], p.Offset - 1).Link <> '') and
    (CharFormatAt(FParas[p.Para], p.Offset - 1).Link = CharFormatAt(FParas[p.Para], p.Offset).Link);
end;

function TRichDoc.LinkAt(p: TDocPos): string;
begin
  p := Clamp(p);
  Result := '';
  if p.Offset < ParaLength(p.Para) then Result := CharFormatAt(FParas[p.Para], p.Offset).Link;
  if (Result = '') and (p.Offset > 0) then Result := CharFormatAt(FParas[p.Para], p.Offset - 1).Link;
end;

function TRichDoc.LinkRange(p: TDocPos; out a, b: TDocPos): Boolean;
var
  url: string;
  lo, hi, n: Integer;
begin
  p := Clamp(p);
  url := LinkAt(p);
  Result := url <> '';
  a := p;
  b := p;
  if not Result then Exit;
  n := ParaLength(p.Para);
  { start from a character that is in the link }
  lo := p.Offset;
  if (lo >= n) or (CharFormatAt(FParas[p.Para], lo).Link <> url) then Dec(lo);
  hi := lo;
  while (lo > 0) and (CharFormatAt(FParas[p.Para], lo - 1).Link = url) do Dec(lo);
  while (hi < n) and (CharFormatAt(FParas[p.Para], hi).Link = url) do Inc(hi);
  a := DocPos(p.Para, lo);
  b := DocPos(p.Para, hi);
end;

procedure TRichDoc.SetCharStyle(a, b: TDocPos; const Name: string);
var
  i, Lo, Hi: Integer;
  Res: TParaArray;
begin
  a := Clamp(a);
  b := Clamp(b);
  if Compare(a, b) > 0 then begin SetCharStyle(b, a, Name); Exit; end;
  if Compare(a, b) = 0 then
  begin
    if ParaLength(a.Para) = 0 then
    begin
      Res := Copy(FParas, a.Para, 1);
      ChangeRange(Res[0], 0, 0, Default(TCharProps), [], True, Name);
      ReplaceParas(a.Para, 1, Res);
    end;
    Exit;
  end;
  Res := Copy(FParas, a.Para, b.Para - a.Para + 1);
  for i := 0 to High(Res) do
  begin
    Lo := 0;
    Hi := RunsLength(Res[i].Runs);
    if a.Para + i = a.Para then Lo := a.Offset;
    if a.Para + i = b.Para then Hi := b.Offset;
    ChangeRange(Res[i], Lo, Hi, Default(TCharProps), [], True, Name);
  end;
  ReplaceParas(a.Para, Length(Res), Res);
end;

procedure TRichDoc.ApplyPara(FirstPara, LastPara: Integer; const Props: TParaProps; Drop: TParaFields);
var
  i: Integer;
  Res: TParaArray;
begin
  if FirstPara > LastPara then begin i := FirstPara; FirstPara := LastPara; LastPara := i; end;
  if FirstPara < 0 then FirstPara := 0;
  if LastPara > High(FParas) then LastPara := High(FParas);
  if FirstPara > LastPara then Exit;
  Res := Copy(FParas, FirstPara, LastPara - FirstPara + 1);
  for i := 0 to High(Res) do Res[i].Direct := OverlayPara(Res[i].Direct, Props, Drop);
  ReplaceParas(FirstPara, Length(Res), Res);
end;

procedure TRichDoc.SetParaStyle(FirstPara, LastPara: Integer; const Name: string; ClearDirect: Boolean);
var
  i: Integer;
  Res: TParaArray;
begin
  if FirstPara > LastPara then begin i := FirstPara; FirstPara := LastPara; LastPara := i; end;
  if FirstPara < 0 then FirstPara := 0;
  if LastPara > High(FParas) then LastPara := High(FParas);
  if FirstPara > LastPara then Exit;
  Res := Copy(FParas, FirstPara, LastPara - FirstPara + 1);
  for i := 0 to High(Res) do
  begin
    Res[i].StyleName := Name;
    if ClearDirect then Res[i].Direct := Default(TParaProps);
  end;
  ReplaceParas(FirstPara, Length(Res), Res);
end;

end.
