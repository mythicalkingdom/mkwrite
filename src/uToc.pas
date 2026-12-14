unit uToc;
{$mode objfpc}{$H+}
{ A table of contents made from the headings of a document: every paragraph whose style has an outline level (Heading 1..6,
  or any style the user gave one) becomes an entry in the style TOC <level>, with its page number after a tab (the style has
  a right tab with a dot leader at the margin), linked to the heading. It is a made thing, not a live one: Update rebuilds it.
  A table of contents is a run of paragraphs whose styles have the role 'toc'; that is how it is found again.
  No GUI: the page of a paragraph comes from the caller, who has the layout. }

interface

uses
  Classes, SysUtils, Math, uRich;

type
  TIntArray = array of Integer;
  TParaPageFunc = function(Para: Integer): Integer of object;     { the page (from 1) a paragraph starts on }

const
  TocRole = 'toc';
  TocMaxLevel = 9;
  TocBookmarkPrefix = '_toc';

function TocStyleName(Level: Integer): string;
procedure EnsureTocStyles(Doc: TRichDoc);
{ the table of contents at or nearest after Near (the first one if there is none after); False if the document has none }
function FindToc(Doc: TRichDoc; Near: Integer; out First, Count: Integer): Boolean;
{ puts a table of contents in at Where: an empty paragraph there is replaced, else it goes after that paragraph; one undo
  step. Returns the first paragraph of it, or -1 (the caret is in a table). Entries is how many headings it found. }
function InsertToc(Doc: TRichDoc; Where, MaxLevel: Integer; PageNumbers: Boolean; PageOf: TParaPageFunc; out Entries: Integer): Integer;
{ builds the table of contents again with the levels and the page numbers it has; False if there is none }
function UpdateToc(Doc: TRichDoc; Near: Integer; PageOf: TParaPageFunc; out Entries: Integer): Boolean;

implementation

function TocStyleName(Level: Integer): string;
begin
  Result := 'TOC ' + IntToStr(Level);
end;

function TextWidth(Doc: TRichDoc): Integer;
var
  ps: TPageSetup;
begin
  ps := Doc.PageSetup;
  Result := ps.Width - ps.MarginLeft - ps.MarginRight;
  if Result < 1440 then Result := 1440;
end;

procedure EnsureTocStyles(Doc: TRichDoc);
var
  i, k, w: Integer;
  s: TStyleDef;
begin
  w := TextWidth(Doc);
  for i := 1 to TocMaxLevel do
  begin
    if Doc.FindStyle(TocStyleName(i), k) then
    begin
      { follow the page: the page numbers stay at the right margin }
      s := Doc.StyleAt(k);
      if (Length(s.Para.V.Tabs) = 1) and (s.Para.V.Tabs[0].Align = taRight) and (s.Para.V.Tabs[0].Pos <> w) then
      begin
        s.Para.V.Tabs[0].Pos := w;
        Doc.DefineStyle(s);
      end;
      Continue;
    end;
    s := Default(TStyleDef);
    s.Name := TocStyleName(i);
    s.BasedOn := 'Normal';
    s.NextStyle := s.Name;
    s.Role := TocRole;
    s.Para.Has := [pfLeft, pfAfter, pfTabs];
    s.Para.V.LeftIndent := (i - 1) * 360;
    s.Para.V.SpaceAfter := 60;
    SetLength(s.Para.V.Tabs, 1);
    s.Para.V.Tabs[0].Pos := w;
    s.Para.V.Tabs[0].Align := taRight;
    s.Para.V.Tabs[0].Leader := tlDots;
    Doc.DefineStyle(s);
  end;
end;

function IsTocPara(Doc: TRichDoc; i: Integer): Boolean;
begin
  Result := Doc.StyleRole(Doc.ParaStyleName(i)) = TocRole;
end;

function FindToc(Doc: TRichDoc; Near: Integer; out First, Count: Integer): Boolean;
var
  i, a, b: Integer;
begin
  Result := False;
  First := 0;
  Count := 0;
  if (Near >= 0) and (Near < Doc.ParaCount) and IsTocPara(Doc, Near) then i := Near
  else
  begin
    i := -1;
    for a := Max(0, Near) to Doc.ParaCount - 1 do
      if IsTocPara(Doc, a) then begin i := a; Break; end;
    if i < 0 then
      for a := 0 to Doc.ParaCount - 1 do
        if IsTocPara(Doc, a) then begin i := a; Break; end;
    if i < 0 then Exit;
  end;
  a := i;
  while (a > 0) and IsTocPara(Doc, a - 1) do Dec(a);
  b := i;
  while (b < Doc.ParaCount - 1) and IsTocPara(Doc, b + 1) do Inc(b);
  First := a;
  Count := b - a + 1;
  Result := True;
end;

{ the text of a heading as it goes in an entry: one line, no pictures or fields }
function HeadingText(Doc: TRichDoc; i: Integer): UnicodeString;
var
  p: TPara;
  k, n: Integer;
  s: UnicodeString;
begin
  Result := '';
  p := Doc.ParaAt(i);
  for k := 0 to High(p.Runs) do
    if (p.Runs[k].Fmt.Image = 0) and (p.Runs[k].Fmt.Field = fkNone) then Result := Result + p.Runs[k].Text;
  s := '';
  for n := 1 to Length(Result) do
    if Result[n] < ' ' then s := s + ' ' else s := s + Result[n];
  Result := Trim(s);
end;

{ the headings, as paragraph numbers with their levels; paragraphs of a table of contents are not headings }
procedure Headings(Doc: TRichDoc; MaxLevel: Integer; out Idx, Lvl: TIntArray);
var
  i, l: Integer;
begin
  Idx := nil;
  Lvl := nil;
  for i := 0 to Doc.ParaCount - 1 do
  begin
    if IsTocPara(Doc, i) then Continue;
    l := Doc.StyleOutline(Doc.ParaStyleName(i));
    if (l < 1) or (l > MaxLevel) then Continue;
    if HeadingText(Doc, i) = '' then Continue;
    SetLength(Idx, Length(Idx) + 1);
    SetLength(Lvl, Length(Lvl) + 1);
    Idx[High(Idx)] := i;
    Lvl[High(Lvl)] := l;
  end;
end;

{ gives every heading a bookmark the entries can link to (keeping one it has); returns the names }
function BookmarkHeadings(Doc: TRichDoc; const Idx: TIntArray): TNameList;
var
  n, i, next: Integer;
  nm: string;
begin
  Result := nil;
  SetLength(Result, Length(Idx));
  next := 1;
  for i := 0 to High(Idx) do
  begin
    nm := Doc.ParaBookmark(Idx[i]);
    if nm = '' then
    begin
      n := next;
      repeat
        nm := TocBookmarkPrefix + IntToStr(n);
        Inc(n);
      until Doc.FindBookmark(nm) < 0;
      next := n;
      Doc.SetBookmark(Idx[i], nm);
    end;
    Result[i] := nm;
  end;
end;

function MakeEntries(Doc: TRichDoc; const Idx, Lvl: TIntArray; const Marks: TNameList; Pages: Boolean; PageOf: TParaPageFunc): TParaArray;
var
  i: Integer;
  p: TPara;
  r: TRun;
  s: UnicodeString;
begin
  Result := nil;
  SetLength(Result, Length(Idx));
  for i := 0 to High(Idx) do
  begin
    p := Default(TPara);
    p.StyleName := TocStyleName(Lvl[i]);
    s := HeadingText(Doc, Idx[i]);
    if Pages and Assigned(PageOf) then s := s + #9 + UnicodeString(IntToStr(PageOf(Idx[i])));
    r := Default(TRun);
    r.Text := s;
    r.Fmt.Link := '#' + Marks[i];
    SetLength(p.Runs, 1);
    p.Runs[0] := r;
    Result[i] := p;
  end;
end;

function Fits(Doc: TRichDoc; First, Count: Integer; const Paras: TParaArray): Boolean;
var
  i: Integer;
begin
  Result := Count = Length(Paras);
  if not Result then Exit;
  for i := 0 to Count - 1 do
    if (Doc.ParaText(First + i) <> Paras[i].Runs[0].Text) or (Doc.ParaStyleName(First + i) <> Paras[i].StyleName) then Exit(False);
end;

{ one table of contents in the place of Count paragraphs from First (0 = put in), page numbers settled by building it again
  until they stop changing (the table of contents moves the headings that follow it) }
procedure Build(Doc: TRichDoc; First, Count, MaxLevel: Integer; Pages: Boolean; PageOf: TParaPageFunc; out Entries: Integer);
var
  idx, lvl: TIntArray;
  marks: TNameList;
  paras: TParaArray;
  pass, n: Integer;
begin
  EnsureTocStyles(Doc);
  Headings(Doc, MaxLevel, idx, lvl);
  Entries := Length(idx);
  marks := BookmarkHeadings(Doc, idx);
  if Entries = 0 then
  begin
    { nothing to list: say so, in the style of the first level }
    SetLength(paras, 1);
    paras[0] := Default(TPara);
    paras[0].StyleName := TocStyleName(1);
    SetLength(paras[0].Runs, 1);
    paras[0].Runs[0] := Default(TRun);
    paras[0].Runs[0].Text := 'No headings found';
    Doc.ReplaceBlock(First, Count, paras);
    Exit;
  end;
  paras := MakeEntries(Doc, idx, lvl, marks, Pages, PageOf);
  Doc.ReplaceBlock(First, Count, paras);
  n := Length(paras);
  if not Pages then Exit;
  for pass := 1 to 3 do
  begin
    { the headings have moved: their paragraph numbers and pages are new }
    Headings(Doc, MaxLevel, idx, lvl);
    if Length(idx) <> n then Exit;
    paras := MakeEntries(Doc, idx, lvl, marks, Pages, PageOf);
    if Fits(Doc, First, n, paras) then Exit;
    Doc.ReplaceBlock(First, n, paras);
  end;
end;

function InsertToc(Doc: TRichDoc; Where, MaxLevel: Integer; PageNumbers: Boolean; PageOf: TParaPageFunc; out Entries: Integer): Integer;
var
  first, old: Integer;
begin
  Entries := 0;
  Result := -1;
  if (Where < 0) or (Where >= Doc.ParaCount) then Exit;
  if Doc.ParaAt(Where).Cell.Table > 0 then Exit;
  if MaxLevel < 1 then MaxLevel := 1;
  if MaxLevel > TocMaxLevel then MaxLevel := TocMaxLevel;
  if (Doc.ParaLength(Where) = 0) and not IsTocPara(Doc, Where) then begin first := Where; old := 1; end
  else begin first := Where + 1; old := 0; end;
  { a table of contents next to a table of contents would be one: put it after it }
  while (old = 0) and (first < Doc.ParaCount) and IsTocPara(Doc, first) do Inc(first);
  Doc.BeginGroup;
  try
    Build(Doc, first, old, MaxLevel, PageNumbers, PageOf, Entries);
  finally
    Doc.EndGroup;
  end;
  Result := first;
end;

function UpdateToc(Doc: TRichDoc; Near: Integer; PageOf: TParaPageFunc; out Entries: Integer): Boolean;
var
  first, count, k, lvl, maxL: Integer;
  pages: Boolean;
begin
  Entries := 0;
  Result := FindToc(Doc, Near, first, count);
  if not Result then Exit;
  { the levels and the page numbers it was made with: the deepest style used, a tab in the entries }
  maxL := 1;
  pages := False;
  if (count = 1) and (Doc.ParaText(first) = 'No headings found') then begin maxL := 3; pages := True; end;
  for k := first to first + count - 1 do
  begin
    lvl := StrToIntDef(Copy(Doc.ParaStyleName(k), 5, 3), 1);
    if lvl > maxL then maxL := lvl;
    if Pos(#9, Doc.ParaText(k)) > 0 then pages := True;
  end;
  Doc.BeginGroup;
  try
    Build(Doc, first, count, maxL, pages, PageOf, Entries);
  finally
    Doc.EndGroup;
  end;
end;

end.
