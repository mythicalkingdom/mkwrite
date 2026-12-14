unit uHtml;
{$mode objfpc}{$H+}
{ Tagged HTML export. The document becomes HTML5 in which the structure and the style names are kept as tags and
  classes, so that a style sheet of your own can pick them up:

  - a paragraph is <p class="style-name" data-role="role"> (Bible Quote -> class "bible-quote"); headings (styles with
    an outline level) are <h1>..<h6>; styles with a quote role are <blockquote>; a Figure with the Caption after it is
    <figure> and <figcaption>; list items are <li> in nested <ul> / <ol>; tables are <table> with <thead>, <th>, <td>
  - a character style is <span class="style-name"> (so the parts of a Bible quote or a dictionary entry are marked);
    links are <a href>; direct bold, italic, underline and strike-through are <strong>, <em>, <u> and <s>
  - pictures are <img> with the picture inside the file (a data: address) and its description as alt text

  With Css the page also carries a <style> block made from the style sheet of the document (and direct colours,
  sizes and fonts become style attributes), so it looks like the document; without it the file is the bare markup. }

interface

uses SysUtils, Classes, Math, StrUtils, base64, uRich;

{ the page as UTF-8 text }
function HtmlFromDoc(Doc: TRichDoc; Css: Boolean; const Title: string): string;
procedure ExportHtml(Doc: TRichDoc; const FileName: string; Css: Boolean);

{ a style name as a class name: "Bible Quote" -> "bible-quote" }
function HtmlClass(const Name: string): string;

implementation

function HtmlClass(const Name: string): string;
var
  i: Integer;
  c: Char;
  dash: Boolean;
begin
  Result := '';
  dash := False;
  for i := 1 to Length(Name) do
  begin
    c := Name[i];
    if c in ['A'..'Z'] then c := Chr(Ord(c) + 32);
    if (c in ['a'..'z', '0'..'9']) or (Ord(c) >= 128) then
    begin
      if dash and (Result <> '') then Result := Result + '-';
      dash := False;
      Result := Result + c;
    end
    else dash := True;
  end;
  if Result = '' then Result := 'style';
  if Result[1] in ['0'..'9'] then Result := 's-' + Result;
end;

function Esc(const s: string): string;
var
  i: Integer;
begin
  Result := '';
  for i := 1 to Length(s) do
    case s[i] of
      '&': Result := Result + '&amp;';
      '<': Result := Result + '&lt;';
      '>': Result := Result + '&gt;';
      '"': Result := Result + '&quot;';
    else
      Result := Result + s[i];
    end;
end;

{ an id may not hold spaces: bookmarks and the links to them are written with underscores }
function BookmarkId(const Name: string): string;
begin
  Result := StringReplace(Name, ' ', '_', [rfReplaceAll]);
end;

function HrefOf(const Link: string): string;
begin
  if (Link <> '') and (Link[1] = '#') then Result := '#' + BookmarkId(Copy(Link, 2, MaxInt)) else Result := Link;
end;

function EscU(const s: UnicodeString): string;
begin
  Result := Esc(UTF8Encode(s));
end;

function Hex(c: Cardinal): string;
begin
  Result := '#' + LowerCase(IntToHex(c and $FFFFFF, 6));
end;

function Inches(Twips: Integer): string;
var
  s: string;
begin
  Str(Twips / 1440 : 0 : 3, s);
  Result := s + 'in';
end;

function Num(v: Double; Digits: Integer): string;
var
  s: string;
begin
  Str(v : 0 : Digits, s);
  Result := s;
end;

{ ===================================================================== the style sheet as CSS }

type
  TExporter = class
  private
    Doc: TRichDoc;
    Css: Boolean;
    Out: string;
    Notes: array of string;             { the footnotes met so far, for the end of the page }
    ListKinds: array of TListKind;      { the open lists, outermost first }
    ListKeys: array of string;          { and the look of each (format or bullet), a different look is another list }
    procedure Put(const s: string);
    function Flat(const Name: string; Kind: TStyleKind; out P: TParaProps; out C: TCharProps): Boolean;
    function CharCss(const C: TCharProps): string;
    function ParaCss(const P: TParaProps; InList: Boolean): string;
    function StyleSheetCss: string;
    function Inline(i: Integer): string;
    function ImageTag(const f: TRunFormat): string;
    procedure OpenBlock(i: Integer; out Tag: string);
    function IdAttr(i: Integer): string;
    procedure CloseLists(ToDepth: Integer);
    procedure ListItem(const St: TParaStyle);
    procedure EmitTable(First, Last: Integer);
    procedure EmitRange(First, Last: Integer; InCell: Boolean);
  end;

procedure TExporter.Put(const s: string);
begin
  Out := Out + s;
end;

{ the style with what it is based on laid over each other, as one }
function TExporter.Flat(const Name: string; Kind: TStyleKind; out P: TParaProps; out C: TCharProps): Boolean;
var
  chain: array[0..15] of TStyleDef;
  n, k, idx: Integer;
  cur: string;
begin
  P := Default(TParaProps);
  C := Default(TCharProps);
  Result := False;
  n := 0;
  cur := Name;
  while (cur <> '') and (n < 16) and Doc.FindStyle(cur, idx) do
  begin
    chain[n] := Doc.StyleAt(idx);
    if chain[n].Kind <> Kind then Break;
    Inc(n);
    cur := Doc.StyleAt(idx).BasedOn;
    Result := True;
  end;
  for k := n - 1 downto 0 do
  begin
    C := OverlayChar(C, chain[k].Char, []);
    P.Has := P.Has + chain[k].Para.Has;
    ResolveParaInto(P.V, chain[k].Para);
  end;
end;

function TExporter.CharCss(const C: TCharProps): string;
var
  deco: string;
begin
  Result := '';
  if cfName in C.Has then Result := Result + 'font-family:"' + Esc(C.FontName) + '";';
  if cfSize in C.Has then Result := Result + 'font-size:' + Num(C.SizeHalfPt / 2, 1) + 'pt;';
  if cfColor in C.Has then Result := Result + 'color:' + Hex(C.Color) + ';';
  if (cfSuper in C.Has) or (cfSub in C.Has) then
    if ffSuper in C.Flags then Result := Result + 'vertical-align:super;font-size:smaller;'
    else if ffSub in C.Flags then Result := Result + 'vertical-align:sub;font-size:smaller;'
    else Result := Result + 'vertical-align:baseline;';
  if cfHighlight in C.Has then
    if C.Highlight <> 0 then Result := Result + 'background-color:' + Hex(C.Highlight) + ';' else Result := Result + 'background-color:transparent;';
  if cfBold in C.Has then
    if ffBold in C.Flags then Result := Result + 'font-weight:bold;' else Result := Result + 'font-weight:normal;';
  if cfItalic in C.Has then
    if ffItalic in C.Flags then Result := Result + 'font-style:italic;' else Result := Result + 'font-style:normal;';
  if (cfUnderline in C.Has) or (cfStrike in C.Has) then
  begin
    deco := '';
    if (cfUnderline in C.Has) and (ffUnderline in C.Flags) then deco := 'underline';
    if (cfStrike in C.Has) and (ffStrike in C.Flags) then deco := deco + ' line-through';
    deco := Trim(deco);
    if deco = '' then deco := 'none';
    Result := Result + 'text-decoration:' + deco + ';';
  end;
end;

function TExporter.ParaCss(const P: TParaProps; InList: Boolean): string;
const
  Al: array[TParaAlign] of string = ('left', 'center', 'right', 'justify');
var
  bc: string;
begin
  Result := '';
  if pfAlign in P.Has then Result := Result + 'text-align:' + Al[P.V.Align] + ';';
  if (pfLeft in P.Has) and not InList then Result := Result + 'margin-left:' + Inches(P.V.LeftIndent) + ';';
  if (pfRight in P.Has) then Result := Result + 'margin-right:' + Inches(P.V.RightIndent) + ';';
  if (pfFirst in P.Has) and not InList then Result := Result + 'text-indent:' + Inches(P.V.FirstIndent) + ';';
  if pfBefore in P.Has then Result := Result + 'margin-top:' + Inches(P.V.SpaceBefore) + ';';
  if pfAfter in P.Has then Result := Result + 'margin-bottom:' + Inches(P.V.SpaceAfter) + ';';
  if pfLine in P.Has then Result := Result + 'line-height:' + Num(P.V.LinePercent / 100, 2) + ';';
  if (pfBreak in P.Has) and P.V.BreakBefore then Result := Result + 'break-before:page;'
  else if (pfColBreak in P.Has) and P.V.ColBreak then Result := Result + 'break-before:column;';
  if pfBorder in P.Has then
  begin
    bc := '1px solid #' + LowerCase(IntToHex(P.V.BorderColor and $FFFFFF, 6)) + ';';
    if bsTop in P.V.Borders then Result := Result + 'border-top:' + bc;
    if bsBottom in P.V.Borders then Result := Result + 'border-bottom:' + bc;
    if bsLeft in P.V.Borders then Result := Result + 'border-left:' + bc;
    if bsRight in P.V.Borders then Result := Result + 'border-right:' + bc;
    if P.V.Borders <> [] then Result := Result + 'padding:3px 5px;';
  end;
  if (pfShade in P.Has) and (P.V.Shade <> 0) then Result := Result + 'background-color:#' + LowerCase(IntToHex(P.V.Shade and $FFFFFF, 6)) + ';';
  if (pfKeep in P.Has) and P.V.KeepNext then Result := Result + 'break-after:avoid;';
end;

function TExporter.StyleSheetCss: string;
var
  i: Integer;
  s: TStyleDef;
  p: TParaProps;
  c: TCharProps;
  ps: TPageSetup;
  body, rule: string;
begin
  ps := Doc.PageSetup;
  Result := 'body{margin:2em auto;max-width:' + Inches(ps.Width - ps.MarginLeft - ps.MarginRight) + ';padding:0 1em;}'#10 +
    'p,h1,h2,h3,h4,h5,h6,blockquote,figure,ul,ol,li{margin:0;}'#10 +
    'h1,h2,h3,h4,h5,h6{font-size:inherit;font-weight:normal;}'#10 +
    'p,li,h1,h2,h3,h4,h5,h6,blockquote,figcaption{white-space:pre-wrap;}'#10 +
    'ul,ol{padding-left:' + Inches(ListIndent) + ';}'#10 +
    'table{border-collapse:collapse;table-layout:fixed;margin:.5em 0;}'#10 +
    'td,th{vertical-align:top;padding:.2em .4em;text-align:left;}'#10 +
    'table.bordered td,table.bordered th{border:1px solid #000;}'#10 +
    'figure{margin:.5em 0;}'#10 +
    'img{max-width:100%;height:auto;}'#10;
  { the document's normal text sets the page's text }
  if Flat('Normal', skParagraph, p, c) then
  begin
    body := CharCss(c);
    if body <> '' then Result := Result + 'body{' + body + '}'#10;
  end;
  for i := 0 to Doc.StyleCount - 1 do
  begin
    s := Doc.StyleAt(i);
    Flat(s.Name, s.Kind, p, c);
    rule := CharCss(c);
    if s.Kind = skParagraph then rule := rule + ParaCss(p, p.V.ListKind <> lkNone);
    if (s.Name = 'Hyperlink') and (s.Kind = skCharacter) then
      Result := Result + 'a{' + rule + '}'#10
    else if rule <> '' then
      Result := Result + '.' + HtmlClass(s.Name) + '{' + rule + '}'#10;
  end;
end;

{ ===================================================================== inline content }

function TExporter.ImageTag(const f: TRunFormat): string;
var
  im: TDocImage;
begin
  Result := '';
  if (f.Image < 1) or (f.Image > Doc.ImageCount) then Exit;
  im := Doc.ImageAt(f.Image);
  Result := '<img src="data:' + im.Mime + ';base64,' + EncodeStringBase64(im.Data) + '" alt="' + Esc(im.Alt) + '"';
  if f.ImgW > 0 then Result := Result + ' width="' + IntToStr(f.ImgW div 15) + '"';
  if f.ImgH > 0 then Result := Result + ' height="' + IntToStr(f.ImgH div 15) + '"';
  if f.Wrap <> iwInline then
  begin
    { floats left or right; its paragraph's text runs beside it }
    Result := Result + ' data-float="' + IfThen(f.Wrap = iwLeft, 'left', 'right') + '"';
    if Css then
      Result := Result + ' style="float:' + IfThen(f.Wrap = iwLeft, 'left', 'right') + ';margin:0 ' +
        IfThen(f.Wrap = iwLeft, '12px 6px 0', '0 6px 12px') + '"';
  end;
  Result := Result + '>';
end;

function TExporter.Inline(i: Integer): string;
var
  j: Integer;
  r: TRun;
  link, opn, cls, sty, txt, tg: string;
  linkOpen: Boolean;
  c: TCharProps;
  floats: string;
begin
  Result := '';
  floats := '';
  link := '';
  linkOpen := False;
  for j := 0 to Doc.RunCount(i) - 1 do
  begin
    r := Doc.Run(i, j);
    if r.Fmt.Field = fkNote then
    begin
      SetLength(Notes, Length(Notes) + 1);
      Notes[High(Notes)] := r.Fmt.Note;
      Result := Result + '<sup id="fnref' + IntToStr(Length(Notes)) + '"><a href="#fn' + IntToStr(Length(Notes)) + '">' + IntToStr(Length(Notes)) + '</a></sup>';
      Continue;
    end;
    if r.Fmt.Field <> fkNone then Continue;
    if (r.Text = '') and (r.Fmt.Image = 0) then Continue;
    if linkOpen and (r.Fmt.Link <> link) then begin Result := Result + '</a>'; linkOpen := False; end;
    if (r.Fmt.Link <> '') and not linkOpen then
    begin
      Result := Result + '<a href="' + Esc(HrefOf(r.Fmt.Link)) + '">';
      linkOpen := True;
      link := r.Fmt.Link;
    end;
    if r.Fmt.Image <> 0 then
    begin
      if r.Fmt.Wrap <> iwInline then floats := floats + ImageTag(r.Fmt)      { a floating picture comes first in its paragraph }
      else Result := Result + ImageTag(r.Fmt);
      Continue;
    end;
    opn := '';
    cls := '';
    txt := EscU(r.Text);
    { the character style: a span with its class (the link's own style is the <a>) }
    if (r.Fmt.Style <> '') and not ((r.Fmt.Link <> '') and (r.Fmt.Style = 'Hyperlink')) then
      cls := HtmlClass(r.Fmt.Style);
    c := r.Fmt.Props;
    sty := '';
    if Css then
    begin
      c.Has := c.Has * [cfName, cfSize, cfColor, cfHighlight];
      sty := CharCss(c);
    end;
    { direct flags, innermost last }
    c := r.Fmt.Props;
    opn := EscU(r.Text);
    if (cfBold in c.Has) and (ffBold in c.Flags) then opn := '<strong>' + opn + '</strong>';
    if (cfItalic in c.Has) and (ffItalic in c.Flags) then opn := '<em>' + opn + '</em>';
    if (cfUnderline in c.Has) and (ffUnderline in c.Flags) then opn := '<u>' + opn + '</u>';
    if (cfStrike in c.Has) and (ffStrike in c.Flags) then opn := '<s>' + opn + '</s>';
    if (cfSuper in c.Has) and (ffSuper in c.Flags) then opn := '<sup>' + opn + '</sup>';
    if (cfSub in c.Has) and (ffSub in c.Flags) then opn := '<sub>' + opn + '</sub>';
    if (cls <> '') or (sty <> '') then
    begin
      tg := 'span';
      if Doc.StyleIsA(r.Fmt.Style, 'Strong') then tg := 'strong'
      else if Doc.StyleIsA(r.Fmt.Style, 'Emphasis') then tg := 'em';
      txt := '<' + tg;
      if cls <> '' then txt := txt + ' class="' + cls + '"';
      if sty <> '' then txt := txt + ' style="' + sty + '"';
      txt := txt + '>' + opn + '</' + tg + '>';
    end
    else txt := opn;
    Result := Result + txt;
  end;
  if linkOpen then Result := Result + '</a>';
  Result := floats + Result;
end;

{ ===================================================================== blocks }

procedure TExporter.CloseLists(ToDepth: Integer);
begin
  while Length(ListKinds) > ToDepth do
  begin
    if ListKinds[High(ListKinds)] = lkNumber then Put('</li></ol>') else Put('</li></ul>');
    SetLength(ListKinds, Length(ListKinds) - 1);
    SetLength(ListKeys, Length(ListKeys) - 1);
    if Length(ListKinds) = 0 then Put(#10);          { no line ends inside an item: its text keeps its white space }
  end;
end;

{ make the open lists fit an item with this style, then open its <li> }
procedure TExporter.ListItem(const St: TParaStyle);
const
  Types: array[TListFormat] of string = ('', '', '', 'a', 'a', 'A', 'I', 'i');
var
  level: Integer;
  key, opn, ty: string;
begin
  level := St.ListLevel;
  if St.ListKind = lkNumber then key := 'o' + IntToStr(Ord(St.ListFormat))
  else key := 'u' + IntToHex(Ord(St.ListBullet), 4);
  CloseLists(level + 1);
  { another look, or numbering that starts again, is another list }
  if (Length(ListKinds) = level + 1) and ((ListKeys[level] <> key) or (St.ListStart > 0)) then CloseLists(level);
  if Length(ListKinds) = level + 1 then Put('</li>'#10);
  while Length(ListKinds) < level + 1 do
  begin
    SetLength(ListKinds, Length(ListKinds) + 1);
    ListKinds[High(ListKinds)] := St.ListKind;
    SetLength(ListKeys, Length(ListKeys) + 1);
    ListKeys[High(ListKeys)] := key;
    if St.ListKind = lkNumber then
    begin
      opn := '<ol';
      ty := Types[St.ListFormat];
      if (St.ListFormat = lfAuto) then
        case level mod 3 of
          1: ty := 'a';
          2: ty := 'i';
        end;
      if ty <> '' then opn := opn + ' type="' + ty + '"';
      if (St.ListStart > 0) and (Length(ListKinds) = level + 1) then opn := opn + ' start="' + IntToStr(St.ListStart) + '"';
      Put(opn + '>');
    end
    else
    begin
      opn := '<ul';
      if St.ListBullet <> #0 then
      begin
        opn := opn + ' data-bullet="' + EscU(UnicodeString(St.ListBullet)) + '"';
        if Css then opn := opn + ' style="list-style-type:''' + EscU(UnicodeString(St.ListBullet)) + ' ''"';
      end;
      Put(opn + '>');
    end;
    if Length(ListKinds) < level + 1 then Put('<li>');      { a level that has no item of its own }
  end;
end;

function TExporter.IdAttr(i: Integer): string;
begin
  if Doc.ParaBookmark(i) = '' then Result := '' else Result := ' id="' + Esc(BookmarkId(Doc.ParaBookmark(i))) + '"';
  if Doc.ParaSource(i) <> '' then Result := Result + ' data-source="' + Esc(Doc.ParaSource(i)) + '"';
end;

procedure TExporter.OpenBlock(i: Integer; out Tag: string);
var
  st: TParaStyle;
  nm, role, cls, attrs, dir: string;
  lvl: Integer;
begin
  nm := Doc.ParaStyleName(i);
  st := Doc.ParaStyle(i);
  role := Doc.StyleRole(nm);
  lvl := Doc.StyleOutline(nm);
  cls := HtmlClass(nm);
  attrs := ' class="' + cls + '"';
  if role <> '' then attrs := attrs + ' data-role="' + Esc(role) + '"';
  { direct paragraph formatting, as a style attribute }
  dir := '';
  if Css then dir := ParaCss(Doc.ParaDirect(i), st.ListKind <> lkNone);
  if dir <> '' then attrs := attrs + ' style="' + dir + '"';
  if st.ListKind <> lkNone then
  begin
    ListItem(st);
    Tag := 'li';
    Put('<li' + attrs + IdAttr(i) + '>');
    Exit;
  end;
  CloseLists(0);
  if (lvl >= 1) and (lvl <= 9) then Tag := 'h' + IntToStr(Min(lvl, 6))
  else if role = 'figure' then Tag := 'figure'
  else if role = 'caption' then Tag := 'figcaption'
  else if Pos('quote', role) > 0 then Tag := 'blockquote'
  else Tag := 'p';
  Put('<' + Tag + attrs + IdAttr(i) + '>');
end;

procedure TExporter.EmitRange(First, Last: Integer; InCell: Boolean);
var
  i, a, b: Integer;
  tag, body: string;
begin
  i := First;
  while i <= Last do
  begin
    if (not InCell) and Doc.InTable(i) and Doc.TableExtent(i, a, b) then
    begin
      CloseLists(0);
      EmitTable(a, Min(b, Last));
      i := b + 1;
      Continue;
    end;
    OpenBlock(i, tag);
    body := Inline(i);
    if body = '' then body := '<br>';
    Put(body);
    { a picture and the caption under it are one figure }
    if (tag = 'figure') and (i + 1 <= Last) and (Doc.ParaRole(i + 1) = 'caption') and (InCell or not Doc.InTable(i + 1)) then
    begin
      Inc(i);
      Put(#10);
      OpenBlock(i, tag);
      Put(Inline(i));
      Put('</figcaption>'#10'</figure>'#10);
      Inc(i);
      Continue;
    end;
    if tag <> 'li' then Put('</' + tag + '>'#10);
    Inc(i);
  end;
  CloseLists(0);
end;

procedure TExporter.EmitTable(First, Last: Integer);
var
  props: TTableProps;
  i, row, cellFirst, k, total, hdr: Integer;
  cur: TCellRef;
  cell: string;
  inHead, rowOpen: Boolean;
begin
  props := Doc.TableProps(First);
  hdr := props.HeaderRows;
  total := 0;
  for k := 0 to High(props.Cols) do Inc(total, props.Cols[k]);
  Put('<table class="table' + IfThen(props.Borders, ' bordered', '') + '"');
  if Css and (total > 0) then Put(' style="width:' + Inches(total) + ';max-width:100%;"');
  Put('>'#10);
  if Css and (Length(props.Cols) > 0) then
  begin
    Put('<colgroup>');
    for k := 0 to High(props.Cols) do
      Put('<col style="width:' + Num(props.Cols[k] * 100 / Max(1, total), 1) + '%">');
    Put('</colgroup>'#10);
  end;
  inHead := False;
  rowOpen := False;
  row := -1;
  i := First;
  while i <= Last do
  begin
    cur := Doc.ParaAt(i).Cell;
    if cur.Row <> row then
    begin
      if rowOpen then Put('</tr>'#10);
      if (cur.Row < hdr) and not inHead then begin Put('<thead>'#10); inHead := True; end;
      if (cur.Row >= hdr) and (inHead or (row < 0)) then
      begin
        if inHead then Put('</thead>'#10);
        inHead := False;
        Put('<tbody>'#10);
      end;
      Put('<tr>');
      rowOpen := True;
      row := cur.Row;
    end;
    { the paragraphs of this cell }
    cellFirst := i;
    while (i + 1 <= Last) and SameCell(Doc.ParaAt(i + 1).Cell, cur) do Inc(i);
    if cur.Row < hdr then Put('<th') else Put('<td');
    if cur.Span > 1 then Put(' colspan="' + IntToStr(cur.Span) + '"');
    Put('>');
    EmitRange(cellFirst, i, True);
    if cur.Row < hdr then Put('</th>') else Put('</td>');
    Inc(i);
  end;
  if rowOpen then Put('</tr>'#10);
  if inHead then Put('</thead>'#10) else Put('</tbody>'#10);
  Put('</table>'#10);
end;

function HtmlFromDoc(Doc: TRichDoc; Css: Boolean; const Title: string): string;
var
  e: TExporter;
  k: Integer;
begin
  e := TExporter.Create;
  try
    e.Doc := Doc;
    e.Css := Css;
    e.Out := '<!DOCTYPE html>'#10'<html>'#10'<head>'#10'<meta charset="utf-8">'#10'<title>' + Esc(Title) + '</title>'#10;
    if Css then e.Out := e.Out + '<style>'#10 + e.StyleSheetCss + '</style>'#10;
    e.Out := e.Out + '</head>'#10'<body>'#10;
    e.EmitRange(0, Doc.ParaCount - 1, False);
    if Length(e.Notes) > 0 then
    begin
      e.Out := e.Out + '<hr>'#10;
      for k := 0 to High(e.Notes) do
        e.Out := e.Out + '<p id="fn' + IntToStr(k + 1) + '"><sup>' + IntToStr(k + 1) + '</sup> ' + Esc(e.Notes[k]) + ' <a href="#fnref' + IntToStr(k + 1) + '">&#8617;</a></p>'#10;
    end;
    e.Out := e.Out + '</body>'#10'</html>'#10;
    Result := e.Out;
  finally
    e.Free;
  end;
end;

procedure ExportHtml(Doc: TRichDoc; const FileName: string; Css: Boolean);
var
  s: string;
  fs: TFileStream;
begin
  s := HtmlFromDoc(Doc, Css, ChangeFileExt(ExtractFileName(FileName), ''));
  fs := TFileStream.Create(FileName, fmCreate);
  try
    if s <> '' then fs.WriteBuffer(s[1], Length(s));
  finally
    fs.Free;
  end;
end;

end.
