unit uDocx;
{$mode objfpc}{$H+}
{ Word (.docx) import (one way: mkwrite does not write .docx). It aims at what is common in everyday documents, not at a
  faithful copy:

    text with bold, italic, underline, strike-through, colour, font and size (as in the file's styles and direct formatting)
    paragraph alignment, indents, spacing, page break before, keep with next
    styles named Heading 1..6, Title, Quote, List Bullet, List Number, Normal become the styles of mkwrite; other styles
      keep their look as direct formatting
    bulleted and numbered lists (from the numbering of the file), with nesting
    tables (merged cells become empty cells; header rows; column widths)
    hyperlinks and bookmarks (internal links), PNG and JPEG pictures (shown in the line, even when they float)
    page size and margins, headers and footers (also of the first page and of even pages) with page number fields
    tracked changes: the text as if all changes were accepted

  The font and size of the document's default text become those of Normal. What is dropped is reported in Warnings:
  footnotes and endnotes, text boxes and drawings, other kinds of pictures, content in several columns or sections (only
  the first page setup is used), nested tables (their text is kept in the cell). }

interface

uses SysUtils, Classes, uRich;

procedure ImportDocx(Doc: TRichDoc; const FileName: string; Warnings: TStrings = nil);

implementation

uses DOM, XMLRead, Zipper, Math, uToc;

const
  Unset = -1000000;

type
  TFmt = record
    Bold, Italic, Under, Strike: Integer;   { -1 not set, 0 off, 1 on }
    Font: string;                            { UTF-8, '' not set }
    Size: Integer;                           { half points, 0 not set }
    Color: Integer;                          { $RRGGBB, -1 not set, -2 automatic }
    Hi: Integer;                             { highlight or shading: $RRGGBB, -1 not set, -2 none }
    VA: Integer;                             { -1 not set, 0 baseline, 1 superscript, 2 subscript }
  end;

  TPFmt = record
    Align: Integer;                          { Unset or Ord(TParaAlign) }
    Left, Right, First, Before, After, Line: Integer;
    Keep, Break, ColBreak: Integer;          { -1 not set }
    SectNum: Integer;                        { > 0: the paragraph ends a section with this many columns }
    Bd, BdColor, Shd: Integer;               { borders: a set of TBorderSide as bits, -1 not set; the line colour; the background, -1 none }
    NumId, Ilvl: Integer;                    { Unset }
    Tabs: TTabArray;                         { stops set here }
    Clears: array of Integer;                { positions cleared here (w:tab w:val="clear") }
  end;

  TSty = record
    Id, Name, Kind, BasedOn: string;
    Mapped: string;
    R: TFmt;
    P: TPFmt;
  end;

  TSpan = record
    Text: UnicodeString;
    F: TFmt;                                 { the formatting that is different from the body text's }
    Link: string;
    Image: Integer;                          { > 0: the image of this document (AddImage numbers) }
    ImgW, ImgH: Integer;
    Field: TFieldKind;
    Note: string;                            { for fkNote: the text of the footnote }
    Bin: RawByteString;
    Alt: string;
  end;

  TPar = record
    Spans: array of TSpan;
    Mapped: string;                          { style of mkwrite, '' = Normal }
    P: TPFmt;                                { direct and style paragraph formatting }
    Kind: TListKind;
    NumFmt: string;                          { numFmt of the list level }
    ListStart: Integer;                      { > 0 on the first item of a numbered list }
    Bookmark: string;
    CellEnd, RowEnd, RowHead: Boolean;
    ColSpan: Integer;                        { on the first cell of a merged cell: the columns it covers (the cells after it are blank) }
    ColW: array of Integer;                  { on the last cell of the first row: the column widths }
  end;
  TParList = array of TPar;
  TMergeRec = record MR, MC, MN: Integer; end;

  TFld = record
    Instr: string;
    InResult: Boolean;
    Link: string;
    Kind: TFieldKind;
    Hide: Boolean;
  end;

  TNum = record
    NumId, AbstractId: Integer;
  end;

  TLvl = record
    AbstractId, Level: Integer;
    Fmt: string;
    Start: Integer;
  end;

  TRel = record
    Id, Target: string;
    External: Boolean;
  end;

  TMem = class
    Names: TStringList;
    constructor Create;
    destructor Destroy; override;
    procedure OnCreate(Sender: TObject; var AStream: TStream; AItem: TFullZipFileEntry);
    procedure OnDone(Sender: TObject; var AStream: TStream; AItem: TFullZipFileEntry);
    function Get(const Name: string): TMemoryStream;
  end;

  TImp = class
  private
    FMem: TMem;
    FDocPath: string;                        { 'word/document.xml' }
    FRels: array of TRel;
    FRelsDir: string;
    FStyles: array of TSty;
    FNums: array of TNum;
    FLvls: array of TLvl;
    FMinorFont, FMajorFont: string;
    FBody: TFmt;                             { the default text: what a run has when it says nothing }
    FBodyP: TPFmt;
    FFlds: array of TFld;
    FBreakNext: Boolean;
    FLastNum: Integer;                       { numId of the list item before, Unset when it was no item }
    FBookmarks: TStringList;
    FImgCache: TStringList;
    FNotes: TStringList;                     { footnote id = text }
    FWarnNote, FWarnBox, FWarnPic, FWarnNest, FWarnSect: Boolean;
    FDoc: TRichDoc;
    FSect: Integer;
    FPage: TPageSetup;
    FHavePage: Boolean;
    FHeaders: array[0..5] of string;         { default, first, even header and footer: part names }
    FEvenOdd: Boolean;
    function PartXml(const Name: string): TXMLDocument;
    procedure LoadRels(const Part: string);
    function RelTarget(const Id: string; out External: Boolean): string;
    procedure ReadTheme;
    procedure ReadStyles;
    procedure ReadNumbering;
    function FindStyle(const Id: string): Integer;
    function StyleByName(const Name: string): Integer;
    procedure StyleChain(const Id: string; var R: TFmt; var P: TPFmt; Depth: Integer);
    procedure ReadRPr(n: TDOMNode; var F: TFmt);
    procedure ReadPPr(n: TDOMNode; var P: TPFmt; var StyleId: string);
    function LevelOf(NumId, Ilvl: Integer; out Fmt: string; out Start: Integer): Boolean;
    procedure Blocks(Parent: TDOMNode; var Out: TParList; AllowTables: Boolean);
    procedure ReadPara(p: TDOMNode; var Out: TParList);
    procedure ReadTable(t: TDOMNode; var Out: TParList);
    procedure Inline(n: TDOMNode; var Par: TPar; const Link: string; const RStyle: TFmt; var StyleCtx: TFmt);
    procedure ReadRun(r: TDOMNode; var Par: TPar; const Link: string; const ParaFmt: TFmt);
    procedure AddSpan(var Par: TPar; const Text: UnicodeString; const F: TFmt; const Link: string);
    procedure ReadFootnotes;
    procedure AddImageSpan(var Par: TPar; draw: TDOMNode);
    procedure FieldChar(const Typ: string; var Par: TPar; const F: TFmt);
    function CurrentLink: string;
    function Hidden: Boolean;
    procedure Emit(Target: TRichDoc; const Pars: TParList; Main: Boolean);
    procedure ReadSection(sect: TDOMNode);
    procedure ReadStory(const Part: string; Target: TRichDoc);
  public
    procedure Run(Doc: TRichDoc; const FileName: string; Warnings: TStrings);
  end;

{ ---------------------------------------------------------------------- helpers }

function Utf(const s: UnicodeString): string;
begin
  Result := UTF8Encode(s);
end;

function Loc(n: TDOMNode): string;
var
  s: string;
  i: Integer;
begin
  Result := '';
  if (n = nil) or (n.NodeType <> ELEMENT_NODE) then Exit;
  s := Utf(n.NodeName);
  i := Pos(':', s);
  if i > 0 then s := Copy(s, i + 1, MaxInt);
  Result := s;
end;

{ the value of an attribute by its local name (w:val -> 'val') }
function Av(n: TDOMNode; const Name: string): string;
var
  i: Integer;
  s: string;
  m: TDOMNamedNodeMap;
begin
  Result := '';
  if (n = nil) or (n.NodeType <> ELEMENT_NODE) then Exit;
  m := n.Attributes;
  if m = nil then Exit;
  for i := 0 to m.Length - 1 do
  begin
    s := Utf(m.Item[i].NodeName);
    if Pos(':', s) > 0 then s := Copy(s, Pos(':', s) + 1, MaxInt);
    if s = Name then Exit(Utf(m.Item[i].NodeValue));
  end;
end;

function Child(n: TDOMNode; const Name: string): TDOMNode;
var
  c: TDOMNode;
begin
  Result := nil;
  if n = nil then Exit;
  c := n.FirstChild;
  while c <> nil do
  begin
    if Loc(c) = Name then Exit(c);
    c := c.NextSibling;
  end;
end;

{ the first descendant of that name }
function Deep(n: TDOMNode; const Name: string): TDOMNode;
var
  c: TDOMNode;
begin
  Result := nil;
  if n = nil then Exit;
  c := n.FirstChild;
  while c <> nil do
  begin
    if Loc(c) = Name then Exit(c);
    Result := Deep(c, Name);
    if Result <> nil then Exit;
    c := c.NextSibling;
  end;
end;

function IsOn(n: TDOMNode): Integer;
var
  v: string;
begin
  v := LowerCase(Av(n, 'val'));
  if (v = '0') or (v = 'false') or (v = 'off') then Result := 0 else Result := 1;
end;

function IntOf(const s: string; Def: Integer): Integer;
begin
  Result := StrToIntDef(Trim(s), Def);
end;

{ the colours Word's marker pen has, by name; -2 for none }
function NamedHighlight(const s: string): Integer;
begin
  case LowerCase(s) of
    'yellow': Result := $FFFF00;
    'green': Result := $00FF00;
    'cyan': Result := $00FFFF;
    'magenta': Result := $FF00FF;
    'blue': Result := $0000FF;
    'red': Result := $FF0000;
    'darkblue': Result := $000080;
    'darkcyan': Result := $008080;
    'darkgreen': Result := $008000;
    'darkmagenta': Result := $800080;
    'darkred': Result := $800000;
    'darkyellow': Result := $808000;
    'darkgray': Result := $808080;
    'lightgray': Result := $C0C0C0;
    'black': Result := $000000;
    'white': Result := $FFFFFF;
  else
    Result := -2;
  end;
end;

function HexColor(const s: string): Integer;
begin
  Result := -1;
  if (Length(s) = 6) then Result := StrToIntDef('$' + s, -1)
  else if LowerCase(s) = 'auto' then Result := -2;
end;

procedure InitFmt(out F: TFmt);
begin
  F := Default(TFmt);
  F.Bold := -1; F.Italic := -1; F.Under := -1; F.Strike := -1;
  F.Color := -1;
  F.Hi := -1;
  F.VA := -1;
end;

procedure InitP(out P: TPFmt);
begin
  P := Default(TPFmt);
  P.Align := Unset;
  P.Left := Unset; P.Right := Unset; P.First := Unset; P.Before := Unset; P.After := Unset; P.Line := Unset;
  P.Keep := -1; P.Break := -1; P.ColBreak := -1; P.Bd := -1; P.BdColor := 0; P.Shd := -1;
  P.NumId := Unset; P.Ilvl := Unset;
  P.Tabs := nil; P.Clears := nil;
end;

{ Over wins where it says something }
procedure MergeFmt(var F: TFmt; const O: TFmt);
begin
  if O.Bold >= 0 then F.Bold := O.Bold;
  if O.Italic >= 0 then F.Italic := O.Italic;
  if O.Under >= 0 then F.Under := O.Under;
  if O.Strike >= 0 then F.Strike := O.Strike;
  if O.Font <> '' then F.Font := O.Font;
  if O.Size > 0 then F.Size := O.Size;
  if O.Color <> -1 then F.Color := O.Color;
  if O.Hi <> -1 then F.Hi := O.Hi;
  if O.VA <> -1 then F.VA := O.VA;
end;

procedure MergeP(var P: TPFmt; const O: TPFmt);
var
  i, j, k: Integer;
begin
  if O.Align <> Unset then P.Align := O.Align;
  if O.Left <> Unset then P.Left := O.Left;
  if O.Right <> Unset then P.Right := O.Right;
  if O.First <> Unset then P.First := O.First;
  if O.Before <> Unset then P.Before := O.Before;
  if O.After <> Unset then P.After := O.After;
  if O.Line <> Unset then P.Line := O.Line;
  if O.Keep >= 0 then P.Keep := O.Keep;
  if O.Break >= 0 then P.Break := O.Break;
  if O.ColBreak >= 0 then P.ColBreak := O.ColBreak;
  if O.SectNum > 0 then P.SectNum := O.SectNum;
  if O.Bd >= 0 then begin P.Bd := O.Bd; P.BdColor := O.BdColor; end;
  if O.Shd >= 0 then P.Shd := O.Shd;
  if O.NumId <> Unset then P.NumId := O.NumId;
  if O.Ilvl <> Unset then P.Ilvl := O.Ilvl;
  { tab stops add up through the style chain; a clear removes one set further down }
  for i := 0 to High(O.Clears) do
  begin
    k := 0;
    for j := 0 to High(P.Tabs) do
      if P.Tabs[j].Pos <> O.Clears[i] then begin P.Tabs[k] := P.Tabs[j]; Inc(k); end;
    SetLength(P.Tabs, k);
  end;
  for i := 0 to High(O.Tabs) do
  begin
    SetLength(P.Tabs, Length(P.Tabs) + 1);
    P.Tabs[High(P.Tabs)] := O.Tabs[i];
  end;
  SortTabs(P.Tabs);
end;

function SameFmt(const A, B: TFmt): Boolean;
begin
  Result := (A.Bold = B.Bold) and (A.Italic = B.Italic) and (A.Under = B.Under) and (A.Strike = B.Strike) and (A.Font = B.Font) and
            (A.Size = B.Size) and (A.Color = B.Color) and (A.Hi = B.Hi) and (A.VA = B.VA);
end;

function MapStyleName(const N: string): string;
var
  l: string;
begin
  l := LowerCase(N);
  Result := '';
  if (Copy(l, 1, 8) = 'heading ') and (Length(l) = 9) and (l[9] in ['1'..'6']) then Result := 'Heading ' + l[9]
  else if (Copy(l, 1, 4) = 'toc ') and (Length(l) = 5) and (l[5] in ['1'..'9']) then Result := 'TOC ' + l[5]
  else if l = 'title' then Result := 'Title'
  else if (l = 'quote') or (l = 'intense quote') then Result := 'Quote'
  else if l = 'list bullet' then Result := 'List Bullet'
  else if l = 'list number' then Result := 'List Number'
  else if (l = 'normal') or (l = 'body text') or (l = 'list paragraph') or (l = 'no spacing') or (l = 'default') then Result := 'Normal';
end;

{ ---------------------------------------------------------------------- zip in memory }

constructor TMem.Create;
begin
  Names := TStringList.Create;
  Names.CaseSensitive := True;
end;

destructor TMem.Destroy;
var
  i: Integer;
begin
  for i := 0 to Names.Count - 1 do Names.Objects[i].Free;
  Names.Free;
  inherited Destroy;
end;

procedure TMem.OnCreate(Sender: TObject; var AStream: TStream; AItem: TFullZipFileEntry);
begin
  AStream := TMemoryStream.Create;
end;

procedure TMem.OnDone(Sender: TObject; var AStream: TStream; AItem: TFullZipFileEntry);
begin
  AStream.Position := 0;
  Names.AddObject(AItem.ArchiveFileName, AStream);
end;

function TMem.Get(const Name: string): TMemoryStream;
var
  i: Integer;
begin
  i := Names.IndexOf(Name);
  if i < 0 then Result := nil else Result := TMemoryStream(Names.Objects[i]);
end;

function TImp.PartXml(const Name: string): TXMLDocument;
var
  ms: TMemoryStream;
  parser: TDOMParser;
  src: TXMLInputSource;
begin
  Result := nil;
  ms := FMem.Get(Name);
  if ms = nil then Exit;
  ms.Position := 0;
  parser := TDOMParser.Create;
  try
    parser.Options.PreserveWhitespace := True;      { text such as " of " keeps its blanks }
    src := TXMLInputSource.Create(ms);
    try
      try
        parser.Parse(src, Result);
      except
        Result := nil;
      end;
    finally
      src.Free;
    end;
  finally
    parser.Free;
  end;
end;

{ ---------------------------------------------------------------------- relationships, theme, styles, numbering }

procedure TImp.LoadRels(const Part: string);
var
  d: TXMLDocument;
  n: TDOMNode;
  dir, base: string;
begin
  FRels := nil;
  dir := ExtractFilePath(StringReplace(Part, '/', PathDelim, [rfReplaceAll]));
  base := ExtractFileName(StringReplace(Part, '/', PathDelim, [rfReplaceAll]));
  FRelsDir := StringReplace(dir, PathDelim, '/', [rfReplaceAll]);
  d := PartXml(FRelsDir + '_rels/' + base + '.rels');
  if d = nil then Exit;
  try
    n := d.DocumentElement.FirstChild;
    while n <> nil do
    begin
      if Loc(n) = 'Relationship' then
      begin
        SetLength(FRels, Length(FRels) + 1);
        FRels[High(FRels)].Id := Av(n, 'Id');
        FRels[High(FRels)].Target := Av(n, 'Target');
        FRels[High(FRels)].External := SameText(Av(n, 'TargetMode'), 'External');
      end;
      n := n.NextSibling;
    end;
  finally
    d.Free;
  end;
end;

function TImp.RelTarget(const Id: string; out External: Boolean): string;
var
  i: Integer;
begin
  Result := '';
  External := False;
  for i := 0 to High(FRels) do
    if FRels[i].Id = Id then
    begin
      External := FRels[i].External;
      Result := FRels[i].Target;
      Exit;
    end;
end;

procedure TImp.ReadTheme;
var
  d: TXMLDocument;
  n: TDOMNode;
begin
  d := PartXml('word/theme/theme1.xml');
  if d = nil then Exit;
  try
    n := Deep(d.DocumentElement, 'minorFont');
    if n <> nil then FMinorFont := Av(Child(n, 'latin'), 'typeface');
    n := Deep(d.DocumentElement, 'majorFont');
    if n <> nil then FMajorFont := Av(Child(n, 'latin'), 'typeface');
  finally
    d.Free;
  end;
end;

procedure TImp.ReadRPr(n: TDOMNode; var F: TFmt);
var
  c: TDOMNode;
  t, v: string;
begin
  if n = nil then Exit;
  c := n.FirstChild;
  while c <> nil do
  begin
    t := Loc(c);
    if t = 'b' then F.Bold := IsOn(c)
    else if t = 'i' then F.Italic := IsOn(c)
    else if t = 'u' then begin if LowerCase(Av(c, 'val')) = 'none' then F.Under := 0 else F.Under := 1; end
    else if (t = 'strike') or (t = 'dstrike') then F.Strike := IsOn(c)
    else if t = 'sz' then begin if IntOf(Av(c, 'val'), 0) > 0 then F.Size := IntOf(Av(c, 'val'), 0); end
    else if t = 'color' then begin v := Av(c, 'val'); if HexColor(v) <> -1 then F.Color := HexColor(v); end
    else if t = 'vertAlign' then begin v := LowerCase(Av(c, 'val')); if v = 'superscript' then F.VA := 1 else if v = 'subscript' then F.VA := 2 else F.VA := 0; end
    else if t = 'highlight' then F.Hi := NamedHighlight(Av(c, 'val'))
    else if t = 'shd' then
    begin
      v := Av(c, 'fill');
      if (HexColor(v) >= 0) and (HexColor(v) <> $FFFFFF) then F.Hi := HexColor(v) else if LowerCase(v) = 'auto' then F.Hi := -2;
    end
    else if t = 'rFonts' then
    begin
      v := Av(c, 'asciiTheme');
      if v = '' then v := Av(c, 'hAnsiTheme');
      if v <> '' then
      begin
        if Pos('minor', LowerCase(v)) > 0 then begin if FMinorFont <> '' then F.Font := FMinorFont; end
        else if FMajorFont <> '' then F.Font := FMajorFont;
      end
      else
      begin
        v := Av(c, 'ascii');
        if v = '' then v := Av(c, 'hAnsi');
        if v <> '' then F.Font := v;
      end;
    end;
    c := c.NextSibling;
  end;
end;

procedure TImp.ReadPPr(n: TDOMNode; var P: TPFmt; var StyleId: string);
var
  c, x: TDOMNode;
  t, v: string;
  h: Integer;
begin
  if n = nil then Exit;
  c := n.FirstChild;
  while c <> nil do
  begin
    t := Loc(c);
    if t = 'pStyle' then StyleId := Av(c, 'val')
    else if t = 'jc' then
    begin
      v := LowerCase(Av(c, 'val'));
      if (v = 'left') or (v = 'start') then P.Align := Ord(pgLeft)
      else if v = 'center' then P.Align := Ord(pgCenter)
      else if (v = 'right') or (v = 'end') then P.Align := Ord(pgRight)
      else if (v = 'both') or (v = 'distribute') then P.Align := Ord(pgJustify);
    end
    else if t = 'ind' then
    begin
      v := Av(c, 'left'); if v = '' then v := Av(c, 'start');
      if v <> '' then P.Left := IntOf(v, 0);
      v := Av(c, 'right'); if v = '' then v := Av(c, 'end');
      if v <> '' then P.Right := IntOf(v, 0);
      if Av(c, 'firstLine') <> '' then P.First := IntOf(Av(c, 'firstLine'), 0);
      h := IntOf(Av(c, 'hanging'), 0);
      if h > 0 then P.First := -h;
    end
    else if t = 'spacing' then
    begin
      if Av(c, 'before') <> '' then P.Before := IntOf(Av(c, 'before'), 0);
      if Av(c, 'after') <> '' then P.After := IntOf(Av(c, 'after'), 0);
      if (Av(c, 'line') <> '') and ((Av(c, 'lineRule') = '') or (Av(c, 'lineRule') = 'auto')) then
        P.Line := IntOf(Av(c, 'line'), 240) * 100 div 240;
    end
    else if t = 'tabs' then
    begin
      x := c.FirstChild;
      while x <> nil do
      begin
        if Loc(x) = 'tab' then
        begin
          v := LowerCase(Av(x, 'val'));
          h := IntOf(Av(x, 'pos'), -1);
          if h >= 0 then
            if v = 'clear' then
            begin
              SetLength(P.Clears, Length(P.Clears) + 1);
              P.Clears[High(P.Clears)] := h;
            end
            else if v <> 'bar' then
            begin
              SetLength(P.Tabs, Length(P.Tabs) + 1);
              P.Tabs[High(P.Tabs)].Pos := h;
              if v = 'center' then P.Tabs[High(P.Tabs)].Align := taCenter
              else if (v = 'right') or (v = 'end') then P.Tabs[High(P.Tabs)].Align := taRight
              else if v = 'decimal' then P.Tabs[High(P.Tabs)].Align := taDecimal
              else P.Tabs[High(P.Tabs)].Align := taLeft;
              v := LowerCase(Av(x, 'leader'));
              if v = 'dot' then P.Tabs[High(P.Tabs)].Leader := tlDots
              else if (v = 'hyphen') or (v = 'heavy') then P.Tabs[High(P.Tabs)].Leader := tlDashes
              else if (v = 'underscore') or (v = 'middledot') then P.Tabs[High(P.Tabs)].Leader := tlLine
              else P.Tabs[High(P.Tabs)].Leader := tlNone;
            end;
        end;
        x := x.NextSibling;
      end;
    end
    else if t = 'pBdr' then
    begin
      P.Bd := 0;
      x := c.FirstChild;
      while x <> nil do
      begin
        v := LowerCase(Av(x, 'val'));
        if (v <> '') and (v <> 'nil') and (v <> 'none') then
        begin
          if x.NodeName = 'w:top' then P.Bd := P.Bd or 1
          else if x.NodeName = 'w:bottom' then P.Bd := P.Bd or 2
          else if x.NodeName = 'w:left' then P.Bd := P.Bd or 4
          else if x.NodeName = 'w:right' then P.Bd := P.Bd or 8;
          if HexColor(Av(x, 'color')) >= 0 then P.BdColor := HexColor(Av(x, 'color'));
        end;
        x := x.NextSibling;
      end;
      if P.Bd = 0 then P.Bd := -1;
    end
    else if t = 'shd' then
    begin
      if (HexColor(Av(c, 'fill')) >= 0) and (HexColor(Av(c, 'fill')) <> $FFFFFF) then P.Shd := HexColor(Av(c, 'fill'));
    end
    else if t = 'sectPr' then P.SectNum := Max(1, IntOf(Av(Child(c, 'cols'), 'num'), 1))
    else if t = 'keepNext' then P.Keep := IsOn(c)
    else if t = 'pageBreakBefore' then P.Break := IsOn(c)
    else if t = 'numPr' then
    begin
      x := Child(c, 'numId');
      if x <> nil then P.NumId := IntOf(Av(x, 'val'), 0);
      x := Child(c, 'ilvl');
      if x <> nil then P.Ilvl := IntOf(Av(x, 'val'), 0);
    end;
    c := c.NextSibling;
  end;
end;

procedure TImp.ReadStyles;
var
  d: TXMLDocument;
  n, c: TDOMNode;
  s: TSty;
  dummy: string;
  dd: TFmt;
  dp: TPFmt;
begin
  InitFmt(FBody);
  InitP(FBodyP);
  d := PartXml('word/styles.xml');
  if d = nil then Exit;
  try
    c := Child(d.DocumentElement, 'docDefaults');
    if c <> nil then
    begin
      dummy := '';
      ReadRPr(Child(Child(c, 'rPrDefault'), 'rPr'), FBody);
      ReadPPr(Child(Child(c, 'pPrDefault'), 'pPr'), FBodyP, dummy);
    end;
    n := d.DocumentElement.FirstChild;
    while n <> nil do
    begin
      if Loc(n) = 'style' then
      begin
        s := Default(TSty);
        InitFmt(s.R);
        InitP(s.P);
        s.Id := Av(n, 'styleId');
        s.Kind := Av(n, 'type');
        s.Name := Av(Child(n, 'name'), 'val');
        s.BasedOn := Av(Child(n, 'basedOn'), 'val');
        dummy := '';
        ReadPPr(Child(n, 'pPr'), s.P, dummy);
        ReadRPr(Child(n, 'rPr'), s.R);
        if s.Kind = 'paragraph' then s.Mapped := MapStyleName(s.Name);
        SetLength(FStyles, Length(FStyles) + 1);
        FStyles[High(FStyles)] := s;
      end;
      n := n.NextSibling;
    end;
  finally
    d.Free;
  end;
  { the default text: the document's defaults and the Normal style }
  dd := FBody;
  dp := FBodyP;
  if StyleByName('Normal') >= 0 then
  begin
    MergeFmt(dd, FStyles[StyleByName('Normal')].R);
    MergeP(dp, FStyles[StyleByName('Normal')].P);
  end;
  FBody := dd;
  FBodyP := dp;
end;

function TImp.FindStyle(const Id: string): Integer;
var
  i: Integer;
begin
  for i := 0 to High(FStyles) do
    if FStyles[i].Id = Id then Exit(i);
  Result := -1;
end;

function TImp.StyleByName(const Name: string): Integer;
var
  i: Integer;
begin
  for i := 0 to High(FStyles) do
    if SameText(FStyles[i].Name, Name) then Exit(i);
  Result := -1;
end;

{ the formatting a style stands for, with what it is based on }
procedure TImp.StyleChain(const Id: string; var R: TFmt; var P: TPFmt; Depth: Integer);
var
  i: Integer;
begin
  i := FindStyle(Id);
  if (i < 0) or (Depth > 20) then Exit;
  if FStyles[i].BasedOn <> '' then StyleChain(FStyles[i].BasedOn, R, P, Depth + 1);
  MergeFmt(R, FStyles[i].R);
  MergeP(P, FStyles[i].P);
end;

procedure TImp.ReadNumbering;
var
  d: TXMLDocument;
  n, l: TDOMNode;
  aid: Integer;
  lv: TLvl;
begin
  d := PartXml('word/numbering.xml');
  if d = nil then Exit;
  try
    n := d.DocumentElement.FirstChild;
    while n <> nil do
    begin
      if Loc(n) = 'abstractNum' then
      begin
        aid := IntOf(Av(n, 'abstractNumId'), -1);
        l := n.FirstChild;
        while l <> nil do
        begin
          if Loc(l) = 'lvl' then
          begin
            lv := Default(TLvl);
            lv.AbstractId := aid;
            lv.Level := IntOf(Av(l, 'ilvl'), 0);
            lv.Fmt := Av(Child(l, 'numFmt'), 'val');
            lv.Start := IntOf(Av(Child(l, 'start'), 'val'), 1);
            SetLength(FLvls, Length(FLvls) + 1);
            FLvls[High(FLvls)] := lv;
          end;
          l := l.NextSibling;
        end;
      end
      else if Loc(n) = 'num' then
      begin
        SetLength(FNums, Length(FNums) + 1);
        FNums[High(FNums)].NumId := IntOf(Av(n, 'numId'), -1);
        FNums[High(FNums)].AbstractId := IntOf(Av(Child(n, 'abstractNumId'), 'val'), -1);
      end;
      n := n.NextSibling;
    end;
  finally
    d.Free;
  end;
end;

function TImp.LevelOf(NumId, Ilvl: Integer; out Fmt: string; out Start: Integer): Boolean;
var
  i, a: Integer;
begin
  Result := False;
  Fmt := '';
  Start := 1;
  a := -2;
  for i := 0 to High(FNums) do if FNums[i].NumId = NumId then a := FNums[i].AbstractId;
  if a = -2 then Exit;
  for i := 0 to High(FLvls) do
    if (FLvls[i].AbstractId = a) and (FLvls[i].Level = Ilvl) then
    begin
      Fmt := FLvls[i].Fmt;
      Start := FLvls[i].Start;
      Exit(True);
    end;
end;

{ ---------------------------------------------------------------------- the body }

function TImp.CurrentLink: string;
var
  i: Integer;
begin
  Result := '';
  for i := High(FFlds) downto 0 do
    if FFlds[i].InResult and (FFlds[i].Link <> '') then Exit(FFlds[i].Link);
end;

{ the result of a page number field is not text: the field itself stands for it }
function TImp.Hidden: Boolean;
var
  i: Integer;
begin
  Result := False;
  for i := 0 to High(FFlds) do
    if FFlds[i].Hide and FFlds[i].InResult then Exit(True);
  for i := 0 to High(FFlds) do
    if not FFlds[i].InResult then Exit(True);     { the instruction itself }
end;

{ the text of what is under a node: the w:t elements, paragraphs apart by a space }
function NoteText(n: TDOMNode): string;
var
  c: TDOMNode;
begin
  Result := '';
  c := n.FirstChild;
  while c <> nil do
  begin
    if Loc(c) = 't' then Result := Result + UTF8Encode(c.TextContent)
    else if c.HasChildNodes then Result := Result + NoteText(c);
    if Loc(c) = 'p' then Result := Result + ' ';
    c := c.NextSibling;
  end;
end;

procedure TImp.ReadFootnotes;
var
  d: TXMLDocument;
  c: TDOMNode;
  ty: string;
begin
  d := PartXml('word/footnotes.xml');
  if d = nil then Exit;
  try
    c := d.DocumentElement.FirstChild;
    while c <> nil do
    begin
      ty := Av(c, 'type');
      if (Loc(c) = 'footnote') and ((ty = '') or (ty = 'normal')) then
        FNotes.Values[Av(c, 'id')] := Trim(NoteText(c));
      c := c.NextSibling;
    end;
  finally
    d.Free;
  end;
end;

procedure TImp.AddSpan(var Par: TPar; const Text: UnicodeString; const F: TFmt; const Link: string);
var
  n: Integer;
begin
  if Text = '' then Exit;
  n := Length(Par.Spans);
  if (n > 0) and (Par.Spans[n - 1].Image = 0) and (Par.Spans[n - 1].Field = fkNone) and SameFmt(Par.Spans[n - 1].F, F) and (Par.Spans[n - 1].Link = Link) then
  begin
    Par.Spans[n - 1].Text := Par.Spans[n - 1].Text + Text;
    Exit;
  end;
  SetLength(Par.Spans, n + 1);
  Par.Spans[n] := Default(TSpan);
  Par.Spans[n].Text := Text;
  Par.Spans[n].F := F;
  Par.Spans[n].Link := Link;
end;

procedure TImp.AddImageSpan(var Par: TPar; draw: TDOMNode);
var
  blip, ext: TDOMNode;
  id, target, key, nm: string;
  ext1: Boolean;
  ms: TMemoryStream;
  bin: RawByteString;
  sp: TSpan;
  p: string;
begin
  blip := Deep(draw, 'blip');
  if blip = nil then begin FWarnBox := True; Exit; end;
  id := Av(blip, 'embed');
  target := RelTarget(id, ext1);
  if (target = '') or ext1 then begin FWarnPic := True; Exit; end;
  if Copy(target, 1, 1) = '/' then nm := Copy(target, 2, MaxInt) else nm := FRelsDir + target;
  ms := FMem.Get(nm);
  if ms = nil then begin FWarnPic := True; Exit; end;
  p := LowerCase(ExtractFileExt(nm));
  if (p <> '.png') and (p <> '.jpg') and (p <> '.jpeg') then begin FWarnPic := True; Exit; end;
  SetLength(bin, ms.Size);
  ms.Position := 0;
  if ms.Size > 0 then ms.ReadBuffer(bin[1], ms.Size);
  sp := Default(TSpan);
  sp.Image := 1;
  sp.Bin := bin;
  key := nm;
  sp.Alt := Av(Deep(draw, 'docPr'), 'descr');
  ext := Deep(draw, 'extent');
  if ext <> nil then
  begin
    sp.ImgW := IntOf(Av(ext, 'cx'), 0) div 635;
    sp.ImgH := IntOf(Av(ext, 'cy'), 0) div 635;
  end;
  SetLength(Par.Spans, Length(Par.Spans) + 1);
  Par.Spans[High(Par.Spans)] := sp;
end;

procedure TImp.FieldChar(const Typ: string; var Par: TPar; const F: TFmt);
var
  k, u: string;
  fl: TFld;
begin
  if Typ = 'begin' then
  begin
    fl := Default(TFld);
    SetLength(FFlds, Length(FFlds) + 1);
    FFlds[High(FFlds)] := fl;
  end
  else if Typ = 'separate' then
  begin
    if Length(FFlds) = 0 then Exit;
    k := Trim(FFlds[High(FFlds)].Instr);
    u := UpperCase(k);
    FFlds[High(FFlds)].InResult := True;
    if Copy(u, 1, 9) = 'HYPERLINK' then
    begin
      k := Trim(Copy(k, 10, MaxInt));
      if (k <> '') and (k[1] = '"') then
      begin
        Delete(k, 1, 1);
        if Pos('"', k) > 0 then k := Copy(k, 1, Pos('"', k) - 1);
      end
      else if Copy(k, 1, 2) = '\l' then
      begin
        k := Trim(Copy(k, 3, MaxInt));
        if (k <> '') and (k[1] = '"') then Delete(k, 1, 1);
        if Pos('"', k) > 0 then k := Copy(k, 1, Pos('"', k) - 1);
        k := '#' + k;
      end;
      FFlds[High(FFlds)].Link := k;
    end
    else if (Copy(u, 1, 4) = 'PAGE') or (Copy(u, 1, 8) = 'NUMPAGES') then
    begin
      if Copy(u, 1, 4) = 'PAGE' then FFlds[High(FFlds)].Kind := fkPage else FFlds[High(FFlds)].Kind := fkPages;
      FFlds[High(FFlds)].Hide := True;
      SetLength(Par.Spans, Length(Par.Spans) + 1);
      Par.Spans[High(Par.Spans)] := Default(TSpan);
      Par.Spans[High(Par.Spans)].Field := FFlds[High(FFlds)].Kind;
      Par.Spans[High(Par.Spans)].F := F;
    end;
  end
  else if Typ = 'end' then
  begin
    if Length(FFlds) > 0 then SetLength(FFlds, Length(FFlds) - 1);
  end;
end;

procedure TImp.ReadRun(r: TDOMNode; var Par: TPar; const Link: string; const ParaFmt: TFmt);
var
  c: TDOMNode;
  t, rs: string;
  f: TFmt;
  rf: TFmt;
  pf: TPFmt;
  lk: string;
  s: UnicodeString;
begin
  { the run's formatting: the paragraph's, the character style, then what it says itself }
  f := ParaFmt;
  InitFmt(rf);
  rs := Av(Child(Child(r, 'rPr'), 'rStyle'), 'val');
  if rs <> '' then
  begin
    InitP(pf);
    StyleChain(rs, rf, pf, 0);
    MergeFmt(f, rf);
  end;
  InitFmt(rf);
  ReadRPr(Child(r, 'rPr'), rf);
  MergeFmt(f, rf);
  lk := Link;
  if lk = '' then lk := CurrentLink;
  c := r.FirstChild;
  while c <> nil do
  begin
    t := Loc(c);
    if t = 'fldChar' then FieldChar(Av(c, 'fldCharType'), Par, f)
    else if t = 'instrText' then
    begin
      if (Length(FFlds) > 0) and not FFlds[High(FFlds)].InResult then FFlds[High(FFlds)].Instr := FFlds[High(FFlds)].Instr + Utf(c.TextContent);
    end
    else if not Hidden then
    begin
      if t = 't' then
      begin
        s := c.TextContent;
        AddSpan(Par, s, f, lk);
      end
      else if t = 'tab' then AddSpan(Par, #9, f, lk)
      else if t = 'br' then
      begin
        if Av(c, 'type') = 'page' then
        begin
          if Length(Par.Spans) = 0 then Par.P.Break := 1 else FBreakNext := True;
        end
        else if (Av(c, 'type') = 'column') and (Length(Par.Spans) = 0) then Par.P.ColBreak := 1
        else AddSpan(Par, ' ', f, lk);
      end
      else if t = 'noBreakHyphen' then AddSpan(Par, '-', f, lk)
      else if t = 'drawing' then AddImageSpan(Par, c)
      else if t = 'pict' then FWarnBox := True
      else if (t = 'footnoteReference') and (FNotes.IndexOfName(Av(c, 'id')) >= 0) then
      begin
        SetLength(Par.Spans, Length(Par.Spans) + 1);
        Par.Spans[High(Par.Spans)] := Default(TSpan);
        Par.Spans[High(Par.Spans)].Field := fkNote;
        Par.Spans[High(Par.Spans)].Note := FNotes.Values[Av(c, 'id')];
      end
      else if (t = 'footnoteReference') or (t = 'endnoteReference') then FWarnNote := True;
    end;
    c := c.NextSibling;
  end;
end;

procedure TImp.Inline(n: TDOMNode; var Par: TPar; const Link: string; const RStyle: TFmt; var StyleCtx: TFmt);
var
  c, x: TDOMNode;
  t, lk, id, anchor, instr: string;
  ext: Boolean;
  fl: TFld;
begin
  c := n.FirstChild;
  while c <> nil do
  begin
    t := Loc(c);
    if t = 'r' then ReadRun(c, Par, Link, StyleCtx)
    else if t = 'hyperlink' then
    begin
      lk := Link;
      id := Av(c, 'id');
      anchor := Av(c, 'anchor');
      if id <> '' then lk := RelTarget(id, ext)
      else if anchor <> '' then lk := '#' + anchor;
      Inline(c, Par, lk, RStyle, StyleCtx);
    end
    else if t = 'fldSimple' then
    begin
      instr := Trim(Av(c, 'instr'));
      fl := Default(TFld);
      fl.InResult := True;
      if SameText(Copy(instr, 1, 4), 'PAGE') then fl.Kind := fkPage
      else if SameText(Copy(instr, 1, 8), 'NUMPAGES') then fl.Kind := fkPages;
      if fl.Kind <> fkNone then
      begin
        SetLength(Par.Spans, Length(Par.Spans) + 1);
        Par.Spans[High(Par.Spans)] := Default(TSpan);
        Par.Spans[High(Par.Spans)].Field := fl.Kind;
      end
      else
      begin
        if SameText(Copy(instr, 1, 9), 'HYPERLINK') then
        begin
          instr := Trim(Copy(instr, 10, MaxInt));
          if (instr <> '') and (instr[1] = '"') then Delete(instr, 1, 1);
          if Pos('"', instr) > 0 then instr := Copy(instr, 1, Pos('"', instr) - 1);
          fl.Link := instr;
        end;
        SetLength(FFlds, Length(FFlds) + 1);
        FFlds[High(FFlds)] := fl;
        Inline(c, Par, Link, RStyle, StyleCtx);
        SetLength(FFlds, Length(FFlds) - 1);
      end;
    end
    else if (t = 'ins') or (t = 'smartTag') or (t = 'customXml') or (t = 'moveTo') or (t = 'sdt') then
    begin
      if t = 'sdt' then
      begin
        x := Child(c, 'sdtContent');
        if x <> nil then Inline(x, Par, Link, RStyle, StyleCtx);
      end
      else Inline(c, Par, Link, RStyle, StyleCtx);
    end
    else if t = 'AlternateContent' then
    begin
      x := Child(c, 'Choice');
      if x <> nil then
      begin
        if Deep(x, 'txbxContent') <> nil then FWarnBox := True
        else Inline(x, Par, Link, RStyle, StyleCtx);
      end;
    end
    else if t = 'bookmarkStart' then
    begin
      id := Av(c, 'name');
      if (id <> '') and (id[1] <> '_') and (Par.Bookmark = '') then Par.Bookmark := id;
    end;
    c := c.NextSibling;
  end;
end;

procedure TImp.ReadPara(p: TDOMNode; var Out: TParList);
var
  par: TPar;
  sid, fmtDummy: string;
  pf, sp: TPFmt;
  sr: TFmt;
  i, si, start: Integer;
  nf: string;
  mapped: string;
  base: TFmt;
begin
  par := Default(TPar);
  InitP(par.P);
  par.ListStart := 0;
  sid := '';
  InitP(pf);
  ReadPPr(Child(p, 'pPr'), pf, sid);
  { the style }
  InitP(sp);
  InitFmt(sr);
  if sid <> '' then StyleChain(sid, sr, sp, 0);
  si := FindStyle(sid);
  mapped := '';
  if si >= 0 then mapped := FStyles[si].Mapped;
  par.Mapped := mapped;
  base := FBody;
  if (si >= 0) and (mapped = '') then
  begin
    MergeFmt(base, sr);            { another style: what it looked like becomes direct formatting }
    MergeP(par.P, sp);
  end
  else if mapped <> '' then
  begin
    { the style of mkwrite looks after itself; only a list given by the style is wanted }
    par.P.NumId := sp.NumId;
    par.P.Ilvl := sp.Ilvl;
  end;
  MergeP(par.P, pf);
  if FBreakNext then begin par.P.Break := 1; FBreakNext := False; end;
  fmtDummy := '';
  Inline(p, par, '', base, base);
  { a list item? }
  par.Kind := lkNone;
  if (par.P.NumId <> Unset) and (par.P.NumId > 0) then
  begin
    if par.P.Ilvl = Unset then par.P.Ilvl := 0;
    if LevelOf(par.P.NumId, par.P.Ilvl, nf, start) then
    begin
      par.NumFmt := nf;
      if SameText(nf, 'bullet') then par.Kind := lkBullet
      else if SameText(nf, 'none') then par.Kind := lkNone
      else par.Kind := lkNumber;
    end
    else par.Kind := lkBullet;
    if par.Kind = lkNumber then
    begin
      if (par.P.NumId <> FLastNum) and ((FLastNum <> Unset) or (start > 1)) then par.ListStart := Max(1, start);
    end;
    FLastNum := par.P.NumId;
  end
  else FLastNum := Unset;
  { remember what the spans are compared with: the body text }
  i := Length(Out);
  SetLength(Out, i + 1);
  Out[i] := par;
end;

procedure TImp.ReadTable(t: TDOMNode; var Out: TParList);
var
  row, cell, c, g: TDOMNode;
  grid: array of Integer;
  nrows, i, span, k, startIdx, cellCount, cols: Integer;
  sub: TParList;
  cp: TPar;
  hdr: Boolean;
  cellPars: TParList;
  j, q: Integer;
  firstOfRow: Integer;
begin
  grid := nil;
  g := Child(t, 'tblGrid');
  if g <> nil then
  begin
    c := g.FirstChild;
    while c <> nil do
    begin
      if Loc(c) = 'gridCol' then begin SetLength(grid, Length(grid) + 1); grid[High(grid)] := IntOf(Av(c, 'w'), 0); end;
      c := c.NextSibling;
    end;
  end;
  startIdx := Length(Out);
  nrows := 0;
  row := t.FirstChild;
  while row <> nil do
  begin
    if Loc(row) = 'tr' then
    begin
      hdr := Child(Child(row, 'trPr'), 'tblHeader') <> nil;
      cellCount := 0;
      firstOfRow := Length(Out);
      cell := row.FirstChild;
      while cell <> nil do
      begin
        if Loc(cell) = 'tc' then
        begin
          span := IntOf(Av(Child(Child(cell, 'tcPr'), 'gridSpan'), 'val'), 1);
          sub := nil;
          Blocks(cell, sub, False);
          { a cell is one paragraph: the paragraphs of the cell are joined }
          cp := Default(TPar);
          InitP(cp.P);
          if Length(sub) > 0 then begin cp := sub[0]; cp.ListStart := 0; end;
          for j := 1 to High(sub) do
          begin
            if (Length(cp.Spans) > 0) and (Length(sub[j].Spans) > 0) then AddSpan(cp, ' ', FBody, '');
            for q := 0 to High(sub[j].Spans) do
            begin
              SetLength(cp.Spans, Length(cp.Spans) + 1);
              cp.Spans[High(cp.Spans)] := sub[j].Spans[q];
            end;
          end;
          cp.Kind := lkNone;
          cp.CellEnd := True;
          cp.RowEnd := False;
          cp.ColSpan := span;
          cp.Bookmark := '';
          SetLength(Out, Length(Out) + 1);
          Out[High(Out)] := cp;
          Inc(cellCount);
          for k := 2 to span do
          begin
            cp := Default(TPar);
            InitP(cp.P);
            cp.CellEnd := True;
            SetLength(Out, Length(Out) + 1);
            Out[High(Out)] := cp;
            Inc(cellCount);
          end;
        end;
        cell := cell.NextSibling;
      end;
      if cellCount > 0 then
      begin
        Out[High(Out)].RowEnd := True;
        Out[High(Out)].RowHead := hdr;
        if nrows = 0 then
        begin
          Out[High(Out)].ColW := nil;
          SetLength(Out[High(Out)].ColW, Length(grid));
          for i := 0 to High(grid) do Out[High(Out)].ColW[i] := grid[i];
        end;
        Inc(nrows);
      end;
      if firstOfRow < 0 then ;
    end;
    row := row.NextSibling;
  end;
  if (nrows = 0) and (startIdx = Length(Out)) then ;
  cols := 0;
  if cols = 0 then ;
  FLastNum := Unset;
end;

procedure TImp.Blocks(Parent: TDOMNode; var Out: TParList; AllowTables: Boolean);
var
  c, x: TDOMNode;
  t: string;
  sub: TParList;
  i, k: Integer;
begin
  c := Parent.FirstChild;
  while c <> nil do
  begin
    t := Loc(c);
    if t = 'p' then ReadPara(c, Out)
    else if t = 'tbl' then
    begin
      if AllowTables then ReadTable(c, Out)
      else
      begin
        { a table inside a cell or a header: its text only, one paragraph per row }
        FWarnNest := True;
        x := c.FirstChild;
        while x <> nil do
        begin
          if Loc(x) = 'tr' then
          begin
            sub := nil;
            k := Length(Out);
            Blocks(x, sub, False);
            for i := 0 to High(sub) do
            begin
              SetLength(Out, Length(Out) + 1);
              Out[High(Out)] := sub[i];
            end;
          end
          else if Loc(x) = 'tc' then Blocks(x, Out, False);
          x := x.NextSibling;
        end;
      end;
    end
    else if (t = 'tc') then Blocks(c, Out, False)
    else if (t = 'tr') then Blocks(c, Out, False)
    else if t = 'sdt' then
    begin
      x := Child(c, 'sdtContent');
      if x <> nil then Blocks(x, Out, AllowTables);
    end
    else if (t = 'ins') or (t = 'customXml') or (t = 'smartTag') then Blocks(c, Out, AllowTables)
    else if t = 'AlternateContent' then
    begin
      x := Child(c, 'Choice');
      if x <> nil then Blocks(x, Out, AllowTables);
    end;
    c := c.NextSibling;
  end;
end;

{ ---------------------------------------------------------------------- the document }

procedure TImp.ReadSection(sect: TDOMNode);
var
  c: TDOMNode;
  t, ty, id: string;
  ext: Boolean;
  tg: string;
begin
  if sect = nil then Exit;
  FPage := Default(TPageSetup);
  FHavePage := False;
  c := sect.FirstChild;
  while c <> nil do
  begin
    t := Loc(c);
    if t = 'pgSz' then
    begin
      FPage.Width := IntOf(Av(c, 'w'), 0);
      FPage.Height := IntOf(Av(c, 'h'), 0);
      FHavePage := (FPage.Width > 0) and (FPage.Height > 0);
    end
    else if t = 'pgMar' then
    begin
      FPage.MarginTop := Max(0, IntOf(Av(c, 'top'), 1440));
      FPage.MarginBottom := Max(0, IntOf(Av(c, 'bottom'), 1440));
      FPage.MarginLeft := Max(0, IntOf(Av(c, 'left'), 1440));
      FPage.MarginRight := Max(0, IntOf(Av(c, 'right'), 1440));
      FPage.HeaderDistance := IntOf(Av(c, 'header'), 720);
      FPage.FooterDistance := IntOf(Av(c, 'footer'), 720);
    end
    else if t = 'cols' then
    begin
      FPage.Columns := Max(1, IntOf(Av(c, 'num'), 1));
      FPage.ColumnGap := IntOf(Av(c, 'space'), 720);
    end
    else if t = 'titlePg' then FPage.DifferentFirst := True
    else if (t = 'headerReference') or (t = 'footerReference') then
    begin
      ty := LowerCase(Av(c, 'type'));
      id := Av(c, 'id');
      tg := RelTarget(id, ext);
      if tg <> '' then
      begin
        if Copy(tg, 1, 1) = '/' then tg := Copy(tg, 2, MaxInt) else tg := FRelsDir + tg;
        if t = 'headerReference' then
        begin
          if ty = 'first' then FHeaders[1] := tg else if ty = 'even' then FHeaders[2] := tg else FHeaders[0] := tg;
        end
        else
        begin
          if ty = 'first' then FHeaders[4] := tg else if ty = 'even' then FHeaders[5] := tg else FHeaders[3] := tg;
        end;
      end;
    end
    else if t = 'cols' then
      if IntOf(Av(c, 'num'), 1) > 1 then FWarnSect := True;
    c := c.NextSibling;
  end;
end;

procedure TImp.Emit(Target: TRichDoc; const Pars: TParList; Main: Boolean);
var
  prevCols, nextStart: Integer;
  plan: TParList;
  i, j, k, a, b, r, c, cur, cols, nt, id, level, lastCols: Integer;
  p, blank: TPar;
  sp: TSpan;
  f: TRunFormat;
  e: TDocPos;
  cp: TCharProps;
  pr: TParaProps;
  rowCells: array of Integer;
  firstOfTbl, tblRows, tblCols, tblHead: array of Integer;
  tblW: array of array of Integer;
  tblMerge: array of array of TMergeRec;
  widths: array of Integer;
  tp: TTableProps;
  sname: string;
  maxW, total, q, n1: Integer;
  pg: TPageSetup;

  procedure SectMark(Idx, N: Integer);
  var
    m: TParaProps;
  begin
    if (Idx < 0) or (Idx >= Target.ParaCount) then Exit;
    m := Default(TParaProps);
    m.Has := [pfSection];
    m.V.SectCols := N;
    Target.ApplyPara(Idx, Idx, m);
  end;

begin
  pg := Target.PageSetup;
  maxW := 9000;
  if Main then maxW := Max(1000, pg.Width - pg.MarginLeft - pg.MarginRight);
  { cells: short rows are filled up with empty cells }
  plan := nil;
  blank := Default(TPar);
  InitP(blank.P);
  i := 0;
  while i < Length(Pars) do
  begin
    if not Pars[i].CellEnd then
    begin
      SetLength(plan, Length(plan) + 1);
      plan[High(plan)] := Pars[i];
      Inc(i);
      Continue;
    end;
    a := i;
    b := i;
    while (b + 1 < Length(Pars)) and Pars[b + 1].CellEnd do Inc(b);
    rowCells := nil;
    cur := 0;
    cols := 0;
    for j := a to b do
    begin
      Inc(cur);
      if Pars[j].RowEnd or (j = b) then
      begin
        SetLength(rowCells, Length(rowCells) + 1);
        rowCells[High(rowCells)] := cur;
        if cur > cols then cols := cur;
        cur := 0;
      end;
    end;
    nt := 0;
    j := a;
    r := 0;
    while (r < Length(rowCells)) and Pars[j + rowCells[r] - 1].RowHead do begin Inc(nt); Inc(j, rowCells[r]); Inc(r); end;
    if nt >= Length(rowCells) then nt := 0;
    widths := nil;
    j := a + rowCells[0] - 1;
    if (Length(Pars[j].ColW) = cols) and (cols > 0) then
    begin
      SetLength(widths, cols);
      total := 0;
      for c := 0 to cols - 1 do begin widths[c] := Max(200, Pars[j].ColW[c]); Inc(total, widths[c]); end;
      if (total > maxW) and (total > 0) then
        for c := 0 to cols - 1 do widths[c] := widths[c] * maxW div total;
    end;
    SetLength(firstOfTbl, Length(firstOfTbl) + 1); firstOfTbl[High(firstOfTbl)] := Length(plan);
    SetLength(tblRows, Length(tblRows) + 1); tblRows[High(tblRows)] := Length(rowCells);
    SetLength(tblCols, Length(tblCols) + 1); tblCols[High(tblCols)] := cols;
    SetLength(tblHead, Length(tblHead) + 1); tblHead[High(tblHead)] := nt;
    SetLength(tblW, Length(tblW) + 1); tblW[High(tblW)] := widths;
    SetLength(tblMerge, Length(tblMerge) + 1); tblMerge[High(tblMerge)] := nil;
    j := a;
    for r := 0 to High(rowCells) do
    begin
      for c := 0 to rowCells[r] - 1 do
      begin
        if Pars[j].ColSpan > 1 then
        begin
          SetLength(tblMerge[High(tblMerge)], Length(tblMerge[High(tblMerge)]) + 1);
          with tblMerge[High(tblMerge)][High(tblMerge[High(tblMerge)])] do begin MR := r; MC := c; MN := Min(Pars[j].ColSpan, cols - c); end;
        end;
        SetLength(plan, Length(plan) + 1);
        plan[High(plan)] := Pars[j];
        Inc(j);
      end;
      for c := rowCells[r] to cols - 1 do
      begin
        SetLength(plan, Length(plan) + 1);
        plan[High(plan)] := blank;
      end;
    end;
    i := b + 1;
  end;
  lastCols := 0;
  if lastCols = 0 then ;

  for i := 0 to High(plan) do
  begin
    p := plan[i];
    if i > 0 then Target.InsertText(DocPos(i - 1, Target.ParaLength(i - 1)), #10, EmptyFormat);
    e := DocPos(i, 0);
    for j := 0 to High(p.Spans) do
    begin
      sp := p.Spans[j];
      f := EmptyFormat;
      cp := Default(TCharProps);
      if sp.Field = fkNote then
      begin
        e := Target.InsertNote(e, sp.Note);
        Continue;
      end;
      if sp.Field <> fkNone then
      begin
        e := Target.InsertField(e, sp.Field, f);
        Continue;
      end;
      if sp.Image <> 0 then
      begin
        id := Target.AddImage(sp.Bin, sp.Alt);
        if id > 0 then e := Target.InsertImage(e, id, sp.ImgW, sp.ImgH, f) else FWarnPic := True;
        Continue;
      end;
      if sp.Link <> '' then
      begin
        if (sp.Link[1] <> '#') or (FBookmarks.IndexOf(Copy(sp.Link, 2, MaxInt)) >= 0) then
        begin
          f.Style := 'Hyperlink';
          f.Link := sp.Link;
        end;
      end;
      if f.Link = '' then
      begin
        if sp.F.Bold = 1 then begin Include(cp.Has, cfBold); Include(cp.Flags, ffBold); end;
        if sp.F.Italic = 1 then begin Include(cp.Has, cfItalic); Include(cp.Flags, ffItalic); end;
        if sp.F.Under = 1 then begin Include(cp.Has, cfUnderline); Include(cp.Flags, ffUnderline); end;
        if sp.F.Color >= 0 then begin Include(cp.Has, cfColor); cp.Color := sp.F.Color; end;
        if sp.F.VA >= 0 then begin cp.Has := cp.Has + [cfSuper, cfSub]; if sp.F.VA = 1 then Include(cp.Flags, ffSuper) else if sp.F.VA = 2 then Include(cp.Flags, ffSub); end;
        if sp.F.Hi >= 0 then begin Include(cp.Has, cfHighlight); cp.Highlight := HighlightOn or sp.F.Hi; end;
      end;
      if sp.F.Strike = 1 then begin Include(cp.Has, cfStrike); Include(cp.Flags, ffStrike); end;
      if (sp.F.Size > 0) and (sp.F.Size <> FBody.Size) then begin Include(cp.Has, cfSize); cp.SizeHalfPt := sp.F.Size; end;
      if (sp.F.Font <> '') and (sp.F.Font <> FBody.Font) then begin Include(cp.Has, cfName); cp.FontName := sp.F.Font; end;
      f.Props := cp;
      e := Target.InsertText(e, sp.Text, f);
    end;
    if p.Bookmark <> '' then Target.SetBookmark(i, p.Bookmark);
    if Main then
    begin
      sname := p.Mapped;
      if sname = '' then sname := 'Normal';
      if Copy(sname, 1, 4) = 'TOC ' then EnsureTocStyles(Target);
      level := 0;
      if p.Kind <> lkNone then
      begin
        if (p.Mapped = '') or (p.Mapped = 'Normal') then
          if p.Kind = lkBullet then sname := 'List Bullet' else sname := 'List Number';
        if (p.Mapped = '') or (p.Mapped = 'Normal') or (Copy(p.Mapped, 1, 5) = 'List ') then level := Min(8, Max(0, p.P.Ilvl));
      end;
      Target.SetParaStyle(i, i, sname);
      pr := Default(TParaProps);
      if p.Kind = lkNone then
      begin
        if (p.P.Left <> Unset) and (p.P.Left <> FBodyP.Left) and (p.Mapped = '') then begin Include(pr.Has, pfLeft); pr.V.LeftIndent := p.P.Left; end;
        if (p.P.First <> Unset) and (p.P.First <> FBodyP.First) and (p.Mapped = '') then begin Include(pr.Has, pfFirst); pr.V.FirstIndent := p.P.First; end;
      end;
      if (p.P.Right <> Unset) and (p.P.Right <> FBodyP.Right) and (p.Mapped = '') then begin Include(pr.Has, pfRight); pr.V.RightIndent := p.P.Right; end;
      if (p.P.Align <> Unset) and (p.P.Align <> Ord(pgLeft)) then begin Include(pr.Has, pfAlign); pr.V.Align := TParaAlign(p.P.Align); end;
      if p.Mapped = '' then
      begin
        if (p.P.Before <> Unset) and (p.P.Before <> FBodyP.Before) then begin Include(pr.Has, pfBefore); pr.V.SpaceBefore := p.P.Before; end;
        if (p.P.After <> Unset) and (p.P.After <> FBodyP.After) then begin Include(pr.Has, pfAfter); pr.V.SpaceAfter := p.P.After; end;
        if (p.P.Line <> Unset) and (p.P.Line <> FBodyP.Line) and (p.P.Line > 0) then begin Include(pr.Has, pfLine); pr.V.LinePercent := p.P.Line; end;
      end;
      if Length(p.P.Tabs) > 0 then begin Include(pr.Has, pfTabs); pr.V.Tabs := Copy(p.P.Tabs); end;
      if p.P.Break = 1 then begin Include(pr.Has, pfBreak); pr.V.BreakBefore := True; end;
      if p.P.ColBreak = 1 then begin Include(pr.Has, pfColBreak); pr.V.ColBreak := True; end;
      if p.P.Bd > 0 then
      begin
        Include(pr.Has, pfBorder);
        pr.V.Borders := [];
        if p.P.Bd and 1 <> 0 then Include(pr.V.Borders, bsTop);
        if p.P.Bd and 2 <> 0 then Include(pr.V.Borders, bsBottom);
        if p.P.Bd and 4 <> 0 then Include(pr.V.Borders, bsLeft);
        if p.P.Bd and 8 <> 0 then Include(pr.V.Borders, bsRight);
        pr.V.BorderColor := p.P.BdColor;
      end;
      if p.P.Shd >= 0 then begin Include(pr.Has, pfShade); pr.V.Shade := HighlightOn or Cardinal(p.P.Shd); end;
      if p.P.Keep = 1 then begin Include(pr.Has, pfKeep); pr.V.KeepNext := True; end;
      if level > 0 then
      begin
        Include(pr.Has, pfList);
        pr.V.ListKind := Target.ParaStyle(i).ListKind;
        pr.V.ListLevel := level;
      end;
      if (p.Kind = lkNumber) and (p.ListStart > 0) and (Pos('List Number', sname) = 1) then
      begin
        Include(pr.Has, pfListStart);
        pr.V.ListStart := p.ListStart;
      end;
      if pr.Has <> [] then Target.ApplyPara(i, i, pr);
    end;
  end;
  { sections: a new one starts after a paragraph that ends one, on a new page, where its number of columns is another }
  if Main then
  begin
    prevCols := -1;
    nextStart := 0;
    for i := 0 to High(plan) do
      if plan[i].P.SectNum > 0 then
      begin
        if prevCols < 0 then
        begin
          if (plan[i].P.SectNum <> Max(1, FPage.Columns)) then SectMark(0, plan[i].P.SectNum);
        end
        else if plan[i].P.SectNum <> prevCols then SectMark(nextStart, plan[i].P.SectNum);
        prevCols := plan[i].P.SectNum;
        nextStart := i + 1;
      end;
    { the section the document ends with }
    if (prevCols >= 0) and (Max(1, FPage.Columns) <> prevCols) then SectMark(nextStart, Max(1, FPage.Columns));
  end;
  if Main then
    for k := High(firstOfTbl) downto 0 do
    begin
      Target.ConvertToTable(firstOfTbl[k], tblRows[k], tblCols[k], tblHead[k]);
      if Length(tblW[k]) = tblCols[k] then
      begin
        tp := Target.TableProps(firstOfTbl[k]);
        if Length(tp.Cols) = tblCols[k] then
        begin
          tp.Cols := tblW[k];
          Target.SetTableProps(firstOfTbl[k], tp);
        end;
      end;
      { merged cells: from the last, so that the places of the ones before do not move }
      for q := High(tblMerge[k]) downto 0 do
        with tblMerge[k][q] do
          if MN > 1 then
          begin
            n1 := firstOfTbl[k] + MR * tblCols[k] + MC;
            Target.TableMerge(n1, n1 + MN - 1);
          end;
    end;
  Target.ClearUndo;
end;

procedure TImp.ReadStory(const Part: string; Target: TRichDoc);
var
  d: TXMLDocument;
  pars: TParList;
  saveRels: array of TRel;
  saveDir: string;
  body: TDOMNode;
begin
  if (Part = '') or (FMem.Get(Part) = nil) then Exit;
  d := PartXml(Part);
  if d = nil then Exit;
  saveRels := Copy(FRels);
  saveDir := FRelsDir;
  try
    LoadRels(Part);
    pars := nil;
    FLastNum := Unset;
    FFlds := nil;
    body := d.DocumentElement;
    Blocks(body, pars, False);
    if Length(pars) > 0 then begin Target.Clear; Emit(Target, pars, False); end;
  finally
    FRels := saveRels;
    FRelsDir := saveDir;
    d.Free;
  end;
end;

procedure TImp.Run(Doc: TRichDoc; const FileName: string; Warnings: TStrings);
var
  uz: TUnZipper;
  d, sd: TXMLDocument;
  body, c, last: TDOMNode;
  pars: TParList;
  st: TStyleDef;
  i, nsect: Integer;
  pg: TPageSetup;
  se: TDOMNode;
  hasOpen: Boolean;

  procedure Warn(const m: string);
  begin
    if (Warnings <> nil) and (Warnings.IndexOf(m) < 0) then Warnings.Add(m);
  end;

begin
  FDoc := Doc;
  FMem := TMem.Create;
  FBookmarks := TStringList.Create;
  FNotes := TStringList.Create;
  FImgCache := TStringList.Create;
  uz := TUnZipper.Create;
  d := nil;
  try
    uz.FileName := FileName;
    uz.OnCreateStream := @FMem.OnCreate;
    uz.OnDoneStream := @FMem.OnDone;
    uz.UnZipAllFiles;
    if FMem.Get('word/document.xml') = nil then raise Exception.Create('Not a Word document (no word/document.xml)');
    FDocPath := 'word/document.xml';
    ReadTheme;
    ReadStyles;
    ReadNumbering;
    ReadFootnotes;
    LoadRels(FDocPath);
    d := PartXml(FDocPath);
    if d = nil then raise Exception.Create('The document could not be read');
    body := Child(d.DocumentElement, 'body');
    if body = nil then raise Exception.Create('The document has no body');
    FLastNum := Unset;
    { bookmark names, so links to them can be told from links to what is not there }
    c := body;
    pars := nil;
    Blocks(body, pars, True);
    for i := 0 to High(pars) do
      if pars[i].Bookmark <> '' then FBookmarks.Add(pars[i].Bookmark);
    { sections: the last one gives the page }
    nsect := 0;
    se := nil;
    last := body.FirstChild;
    while last <> nil do
    begin
      if Loc(last) = 'sectPr' then se := last;
      if (Loc(last) = 'p') and (Deep(Child(last, 'pPr'), 'sectPr') <> nil) then Inc(nsect);
      last := last.NextSibling;
    end;
    if nsect > 0 then FWarnSect := True;
    ReadSection(se);
    sd := PartXml('word/settings.xml');
    if sd <> nil then
    begin
      FEvenOdd := Deep(sd.DocumentElement, 'evenAndOddHeaders') <> nil;
      sd.Free;
    end;

    Doc.Clear;
    { Normal: the font, size and spacing of the document's default text }
    if Doc.FindStyle('Normal', i) then
    begin
      st := Doc.StyleAt(i);
      if FBody.Font <> '' then begin Include(st.Char.Has, cfName); st.Char.FontName := FBody.Font; end;
      if FBody.Size > 0 then begin Include(st.Char.Has, cfSize); st.Char.SizeHalfPt := FBody.Size; end;
      if FBodyP.After <> Unset then begin Include(st.Para.Has, pfAfter); st.Para.V.SpaceAfter := FBodyP.After; end;
      if FBodyP.Before <> Unset then begin Include(st.Para.Has, pfBefore); st.Para.V.SpaceBefore := FBodyP.Before; end;
      if (FBodyP.Line <> Unset) and (FBodyP.Line > 0) then begin Include(st.Para.Has, pfLine); st.Para.V.LinePercent := FBodyP.Line; end;
      Doc.DefineStyle(st);
    end;
    if FHavePage then
    begin
      pg := Doc.PageSetup;
      pg.Width := FPage.Width; pg.Height := FPage.Height;
      pg.MarginTop := FPage.MarginTop; pg.MarginBottom := FPage.MarginBottom;
      pg.MarginLeft := FPage.MarginLeft; pg.MarginRight := FPage.MarginRight;
      pg.HeaderDistance := FPage.HeaderDistance; pg.FooterDistance := FPage.FooterDistance;
      pg.Columns := Max(1, FPage.Columns); pg.ColumnGap := FPage.ColumnGap;
      pg.DifferentFirst := FPage.DifferentFirst;
      pg.OddEven := FEvenOdd;
      Doc.PageSetup := pg;
    end;
    Emit(Doc, pars, True);
    Doc.PageSetup := Doc.PageSetup;
    { headers and footers }
    hasOpen := False;
    if FHeaders[0] <> '' then begin ReadStory(FHeaders[0], Doc.Header); hasOpen := True; end;
    if FHeaders[3] <> '' then ReadStory(FHeaders[3], Doc.Footer);
    if FPage.DifferentFirst then
    begin
      if FHeaders[1] <> '' then ReadStory(FHeaders[1], Doc.HeaderFirst);
      if FHeaders[4] <> '' then ReadStory(FHeaders[4], Doc.FooterFirst);
    end;
    if FEvenOdd then
    begin
      if FHeaders[2] <> '' then ReadStory(FHeaders[2], Doc.HeaderEven);
      if FHeaders[5] <> '' then ReadStory(FHeaders[5], Doc.FooterEven);
    end;
    Doc.ClearUndo;
    if hasOpen then ;
    if FWarnNote then Warn('Footnotes and endnotes were left out.');
    if FWarnBox then Warn('Text boxes, shapes and drawings were left out.');
    if FWarnPic then Warn('Pictures that are not PNG or JPEG were left out.');
    if FWarnNest then Warn('Tables inside tables were imported as their text.');
    if FWarnSect then Warn('Sections were turned into pages with their own columns; the page size and margins are those of the last one.');
  finally
    d.Free;
    uz.Free;
    FImgCache.Free;
    FBookmarks.Free;
    FNotes.Free;
    FMem.Free;
  end;
end;

procedure ImportDocx(Doc: TRichDoc; const FileName: string; Warnings: TStrings);
var
  imp: TImp;
begin
  imp := TImp.Create;
  try
    imp.Run(Doc, FileName, Warnings);
  finally
    imp.Free;
  end;
end;

end.
