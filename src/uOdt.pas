unit uOdt;
{$mode objfpc}{$H+}
{ OpenDocument Text (.odt) load and save for TRichDoc. No GUI dependencies.

  Save writes mimetype, META-INF/manifest.xml, styles.xml (document defaults and every named style) and content.xml
  (automatic styles for direct formatting, then the paragraphs). Everything mkwrite adds that ODF has no place for goes
  in the foreign namespace mkw (urn:mkwrite:1), which other programs ignore: a style's role, its parts, and its
  extra key/value pairs. Names are stored the way LibreOffice does: a safe internal style:name (spaces and other
  characters as _20_ ...) plus style:display-name with the real name.

  Load reads what mkwrite writes and, as far as the model can hold it, files from LibreOffice and Word: named
  paragraph and character styles, automatic styles, spans, spaces, tabs, headings. What the model has no place for
  yet (tables, images, notes, list markers, page layout, links) is dropped or flattened to paragraphs and reported in
  Warnings. }

interface

uses Classes, SysUtils, uRich;

procedure SaveOdt(Doc: TRichDoc; const FileName: string);
procedure LoadOdt(Doc: TRichDoc; const FileName: string; Warnings: TStrings = nil);

implementation

uses DOM, XMLRead, Zipper, zstream, Math;

const
  NS_MKW = 'urn:mkwrite:1';
  MIME = 'application/vnd.oasis.opendocument.text';

var
  FS: TFormatSettings;

{ ===================================================================== names and units }

function W(const s: string): UnicodeString;
begin
  Result := UTF8Decode(s);
end;

function Utf(const s: UnicodeString): string;
begin
  Result := UTF8Encode(s);
end;

{ style names as ODF wants them: NCName characters only, the rest as _hex_ }
function EncName(const n: string): string;
var
  u: UnicodeString;
  i: Integer;
  c: WideChar;
begin
  u := UTF8Decode(n);
  Result := '';
  for i := 1 to Length(u) do
  begin
    c := u[i];
    if ((c >= 'A') and (c <= 'Z')) or ((c >= 'a') and (c <= 'z')) or (c = '_') or
       ((i > 1) and (((c >= '0') and (c <= '9')) or (c = '-'))) then
      Result := Result + string(c)
    else
      Result := Result + '_' + LowerCase(IntToHex(Ord(c), 2)) + '_';
  end;
  if Result = '' then Result := '_';
end;

function DecName(const n: string): string;
var
  i, j: Integer;
  hex: string;
  code: Integer;
  u: UnicodeString;
begin
  u := '';
  i := 1;
  while i <= Length(n) do
  begin
    if n[i] = '_' then
    begin
      j := i + 1;
      hex := '';
      while (j <= Length(n)) and (n[j] in ['0'..'9', 'a'..'f', 'A'..'F']) do begin hex := hex + n[j]; Inc(j); end;
      if (Length(hex) >= 2) and (j <= Length(n)) and (n[j] = '_') and TryStrToInt('$' + hex, code) then
      begin
        u := u + WideChar(code);
        i := j + 1;
        Continue;
      end;
    end;
    u := u + WideChar(Ord(n[i]));
    Inc(i);
  end;
  Result := Utf(u);
end;

function PtStr(twips: Integer): string;
begin
  Result := FormatFloat('0.##', twips / 20, FS) + 'pt';
end;

function SizeStr(halfPt: Integer): string;
begin
  Result := FormatFloat('0.#', halfPt / 2, FS) + 'pt';
end;

{ a length such as 12pt, 0.5in, 1.2cm, 10mm, 3pc, 16px into twips }
function ParseLen(const str: string; out tw: Integer): Boolean;
var
  s, num, unit_: string;
  i: Integer;
  v: Double;
begin
  Result := False;
  s := LowerCase(Trim(str));
  i := 1;
  while (i <= Length(s)) and (s[i] in ['0'..'9', '.', '-', '+']) do Inc(i);
  num := Copy(s, 1, i - 1);
  unit_ := Trim(Copy(s, i, MaxInt));
  if not TryStrToFloat(num, v, FS) then Exit;
  if (unit_ = 'pt') or (unit_ = '') then v := v * 20
  else if unit_ = 'in' then v := v * 1440
  else if unit_ = 'cm' then v := v * 566.929
  else if unit_ = 'mm' then v := v * 56.6929
  else if unit_ = 'pc' then v := v * 240
  else if unit_ = 'px' then v := v * 15
  else Exit;
  tw := Round(v);
  Result := True;
end;

function ParsePercent(const s: string; out pct: Integer): Boolean;
var
  v: Double;
  t: string;
begin
  t := Trim(s);
  Result := (t <> '') and (t[Length(t)] = '%') and TryStrToFloat(Copy(t, 1, Length(t) - 1), v, FS);
  if Result then pct := Round(v);
end;

{ ===================================================================== DOM helpers }

function Attr(el: TDOMElement; const name: string): string;
begin
  if el.HasAttribute(W(name)) then Result := Utf(el.GetAttribute(W(name))) else Result := '';
end;

function HasAttr(el: TDOMElement; const name: string): Boolean;
begin
  Result := el.HasAttribute(W(name));
end;

function TagOf(n: TDOMNode): string;
begin
  if n.NodeType = ELEMENT_NODE then Result := Utf(TDOMElement(n).TagName) else Result := '';
end;

function ChildEl(parent: TDOMNode; const tag: string): TDOMElement;
var
  n: TDOMNode;
begin
  Result := nil;
  if parent = nil then Exit;
  n := parent.FirstChild;
  while n <> nil do
  begin
    if (n.NodeType = ELEMENT_NODE) and (TagOf(n) = tag) then Exit(TDOMElement(n));
    n := n.NextSibling;
  end;
end;

function NewEl(doc: TXMLDocument; parent: TDOMNode; const tag: string): TDOMElement;
begin
  Result := doc.CreateElement(W(tag));
  parent.AppendChild(Result);
end;

{ ===================================================================== writing }

procedure WriteCharProps(doc: TXMLDocument; parent: TDOMElement; const p: TCharProps);
var
  e: TDOMElement;

  procedure Flag(f: TFontFlag; const a1, on1, off1: string);
  begin
    if FlagField(f) in p.Has then
      if f in p.Flags then e.SetAttribute(W(a1), W(on1)) else e.SetAttribute(W(a1), W(off1));
  end;

begin
  if p.Has = [] then Exit;
  e := NewEl(doc, parent, 'style:text-properties');
  if cfName in p.Has then e.SetAttribute('fo:font-family', W(p.FontName));
  if cfSize in p.Has then e.SetAttribute('fo:font-size', W(SizeStr(p.SizeHalfPt)));
  if cfColor in p.Has then e.SetAttribute('fo:color', W('#' + LowerCase(IntToHex(p.Color and $FFFFFF, 6))));
  if cfHighlight in p.Has then
    if p.Highlight <> 0 then e.SetAttribute('fo:background-color', W('#' + LowerCase(IntToHex(p.Highlight and $FFFFFF, 6))))
    else e.SetAttribute('fo:background-color', W('transparent'));
  if (cfSuper in p.Has) or (cfSub in p.Has) then
    if ffSuper in p.Flags then e.SetAttribute('style:text-position', W('super 58%'))
    else if ffSub in p.Flags then e.SetAttribute('style:text-position', W('sub 58%'))
    else e.SetAttribute('style:text-position', W('0% 100%'));
  Flag(ffBold, 'fo:font-weight', 'bold', 'normal');
  Flag(ffItalic, 'fo:font-style', 'italic', 'normal');
  Flag(ffUnderline, 'style:text-underline-style', 'solid', 'none');
  Flag(ffStrike, 'style:text-line-through-style', 'solid', 'none');
  if (cfUnderline in p.Has) and (ffUnderline in p.Flags) then
  begin
    e.SetAttribute('style:text-underline-width', 'auto');
    e.SetAttribute('style:text-underline-color', 'font-color');
  end;
end;

const
  BorderAttr: array[TBorderSide] of string = ('top', 'bottom', 'left', 'right');

procedure WriteParaProps(doc: TXMLDocument; parent: TDOMElement; const p: TParaProps);
const
  Al: array[TParaAlign] of string = ('start', 'center', 'end', 'justify');
var
  bd: UnicodeString;
  bs: TBorderSide;
  e, ts: TDOMElement;
  i, pos: Integer;
begin
  if p.Has - [pfList, pfListFmt, pfListStart] = [] then Exit;
  e := NewEl(doc, parent, 'style:paragraph-properties');
  if pfAlign in p.Has then e.SetAttribute('fo:text-align', W(Al[p.V.Align]));
  if pfLeft in p.Has then e.SetAttribute('fo:margin-left', W(PtStr(p.V.LeftIndent)));
  if pfRight in p.Has then e.SetAttribute('fo:margin-right', W(PtStr(p.V.RightIndent)));
  if pfFirst in p.Has then e.SetAttribute('fo:text-indent', W(PtStr(p.V.FirstIndent)));
  if pfBefore in p.Has then e.SetAttribute('fo:margin-top', W(PtStr(p.V.SpaceBefore)));
  if pfAfter in p.Has then e.SetAttribute('fo:margin-bottom', W(PtStr(p.V.SpaceAfter)));
  if pfLine in p.Has then e.SetAttribute('fo:line-height', W(IntToStr(p.V.LinePercent) + '%'));
  if pfKeep in p.Has then
    if p.V.KeepNext then e.SetAttribute('fo:keep-with-next', 'always') else e.SetAttribute('fo:keep-with-next', 'auto');
  if pfBreak in p.Has then
    if p.V.BreakBefore then e.SetAttribute('fo:break-before', 'page')
    else if (pfColBreak in p.Has) and p.V.ColBreak then e.SetAttribute('fo:break-before', 'column')
    else e.SetAttribute('fo:break-before', 'auto')
  else if (pfColBreak in p.Has) and p.V.ColBreak then e.SetAttribute('fo:break-before', 'column');
  if pfBorder in p.Has then
  begin
    bd := W('0.75pt solid #' + LowerCase(IntToHex(p.V.BorderColor and $FFFFFF, 6)));
    for bs := Low(TBorderSide) to High(TBorderSide) do
      if bs in p.V.Borders then e.SetAttribute('fo:border-' + BorderAttr[bs], bd) else e.SetAttribute('fo:border-' + BorderAttr[bs], 'none');
  end;
  if (pfShade in p.Has) and (p.V.Shade <> 0) then e.SetAttribute('fo:background-color', W('#' + LowerCase(IntToHex(p.V.Shade and $FFFFFF, 6))));
  if pfTabs in p.Has then
  begin
    { tab stops: ODF measures them from the left indent of the paragraph; an empty list takes the style's stops away }
    ts := NewEl(doc, e, 'style:tab-stops');
    for i := 0 to High(p.V.Tabs) do
    begin
      pos := p.V.Tabs[i].Pos;
      if pfLeft in p.Has then Dec(pos, p.V.LeftIndent);
      with NewEl(doc, ts, 'style:tab-stop') do
      begin
        SetAttribute('style:position', W(PtStr(pos)));
        case p.V.Tabs[i].Align of
          taCenter: SetAttribute('style:type', 'center');
          taRight: SetAttribute('style:type', 'right');
          taDecimal: begin SetAttribute('style:type', 'char'); SetAttribute('style:char', '.'); end;
        else SetAttribute('style:type', 'left');
        end;
        case p.V.Tabs[i].Leader of
          tlDots: SetAttribute('style:leader-style', 'dotted');
          tlDashes: SetAttribute('style:leader-style', 'dash');
          tlLine: SetAttribute('style:leader-style', 'solid');
        end;
      end;
    end;
  end;
end;

procedure WritePageSetup(doc: TXMLDocument; root: TDOMElement; const pg: TPageSetup; HasHead, HasFoot: Boolean;
  out auto, master: TDOMElement);
var
  layout, ms, pprops: TDOMElement;
  mt, mb: Integer;
begin
  auto := NewEl(doc, root, 'office:automatic-styles');
  { with a header, the page margin is the distance to the header and the rest of the top margin becomes its minimum height }
  mt := pg.MarginTop;
  mb := pg.MarginBottom;
  if HasHead then mt := Min(pg.HeaderDistance, pg.MarginTop);
  if HasFoot then mb := Min(pg.FooterDistance, pg.MarginBottom);
  layout := NewEl(doc, auto, 'style:page-layout');
  layout.SetAttribute('style:name', 'pm1');
  pprops := NewEl(doc, layout, 'style:page-layout-properties');
  with pprops do
  begin
    SetAttribute('fo:page-width', W(PtStr(pg.Width)));
    SetAttribute('fo:page-height', W(PtStr(pg.Height)));
    if pg.Width > pg.Height then SetAttribute('style:print-orientation', 'landscape')
    else SetAttribute('style:print-orientation', 'portrait');
    SetAttribute('fo:margin-top', W(PtStr(mt)));
    SetAttribute('fo:margin-bottom', W(PtStr(mb)));
    SetAttribute('fo:margin-left', W(PtStr(pg.MarginLeft)));
    SetAttribute('fo:margin-right', W(PtStr(pg.MarginRight)));
    if pg.Columns > 1 then
      with NewEl(doc, pprops, 'style:columns') do
      begin
        SetAttribute('fo:column-count', W(IntToStr(pg.Columns)));
        SetAttribute('fo:column-gap', W(PtStr(pg.ColumnGap)));
      end;
  end;
  if HasHead then
    with NewEl(doc, NewEl(doc, layout, 'style:header-style'), 'style:header-footer-properties') do
    begin
      SetAttribute('fo:min-height', W(PtStr(pg.MarginTop - mt)));
      SetAttribute('fo:margin-bottom', '0pt');
    end;
  if HasFoot then
    with NewEl(doc, NewEl(doc, layout, 'style:footer-style'), 'style:header-footer-properties') do
    begin
      SetAttribute('fo:min-height', W(PtStr(pg.MarginBottom - mb)));
      SetAttribute('fo:margin-top', '0pt');
    end;
  ms := NewEl(doc, root, 'office:master-styles');
  master := NewEl(doc, ms, 'style:master-page');
  master.SetAttribute('style:name', 'Standard');
  master.SetAttribute('style:page-layout-name', 'pm1');
end;

const
  { the bullets a list style is written for, besides those the document uses }
  BulletPalette: array[0..8] of WideChar = (#$2022, #$25E6, #$25AA, #$2013, #$27A2, #$2713, #$2605, #$25A0, #$2192);
  NumFormats: array[TListFormat] of string = ('1', '1', '1', 'a', 'a', 'A', 'I', 'i');

{ the name of the list style for a kind of list: MkwBullet / MkwNumber when automatic, else with the bullet's code or
  the number of the format }
function ListStyleFor(Kind: TListKind; Fmt: TListFormat; Bullet: WideChar): string;
begin
  case Kind of
    lkBullet:
      if Bullet = #0 then Result := 'MkwBullet' else Result := 'MkwBullet' + IntToHex(Ord(Bullet), 4);
    lkNumber:
      if Fmt = lfAuto then Result := 'MkwNumber' else Result := 'MkwNumber' + IntToStr(Ord(Fmt));
  else
    Result := '';
  end;
end;

{ the list style a paragraph style or automatic style refers to ('' = none, also when a direct no-list overrides a style) }
procedure WriteListRef(e: TDOMElement; const p: TParaProps);
var
  fmt: TListFormat;
  bul: WideChar;
begin
  if not (pfList in p.Has) then Exit;
  fmt := lfAuto;
  bul := #0;
  if pfListFmt in p.Has then begin fmt := p.V.ListFormat; bul := p.V.ListBullet; end;
  e.SetAttribute('style:list-style-name', W(ListStyleFor(p.V.ListKind, fmt, bul)));
end;

{ the list styles every file gets: bullets and numbers, automatic and with each format, levels 1 to 9, indented like in
  mkwrite (the text of level n starts (n + 1) * 0.25 inch in, with the label in the last 0.25 inch of that) }
procedure WriteListStyles(doc: TXMLDocument; parent: TDOMElement; Doc2: TRichDoc);
var
  bullets: array of WideChar;

  procedure Level(e: TDOMElement; lv: Integer; Kind: TListKind; Fmt: TListFormat; Bullet: WideChar);
  var
    pr: TDOMElement;
    how: string;
  begin
    if Kind = lkBullet then
    begin
      pr := NewEl(doc, e, 'text:list-level-style-bullet');
      pr.SetAttribute('text:level', W(IntToStr(lv)));
      pr.SetAttribute('text:bullet-char', W(UTF8Encode(ListMarker(lkBullet, lv - 1, 1, lfAuto, Bullet))));
    end
    else
    begin
      pr := NewEl(doc, e, 'text:list-level-style-number');
      pr.SetAttribute('text:level', W(IntToStr(lv)));
      if Fmt = lfAuto then
        case (lv - 1) mod 3 of
          0: how := '1';
          1: how := 'a';
        else
          how := 'i';
        end
      else how := NumFormats[Fmt];
      pr.SetAttribute('style:num-format', W(how));
      if Fmt in [lfDecimalParen, lfLowerAlphaParen] then pr.SetAttribute('style:num-suffix', ')')
      else pr.SetAttribute('style:num-suffix', '.');
    end;
    with NewEl(doc, pr, 'style:list-level-properties') do
    begin
      SetAttribute('text:space-before', W(PtStr(ListIndent * (lv - 1))));
      SetAttribute('text:min-label-width', W(PtStr(ListIndent)));
    end;
  end;

  procedure OneStyle(Kind: TListKind; Fmt: TListFormat; Bullet: WideChar);
  var
    e: TDOMElement;
    lv: Integer;
  begin
    e := NewEl(doc, parent, 'text:list-style');
    e.SetAttribute('style:name', W(ListStyleFor(Kind, Fmt, Bullet)));
    for lv := 1 to MaxListLevel + 1 do Level(e, lv, Kind, Fmt, Bullet);
  end;

  procedure AddBullet(b: WideChar);
  var
    k: Integer;
  begin
    for k := 0 to High(bullets) do if bullets[k] = b then Exit;
    SetLength(bullets, Length(bullets) + 1);
    bullets[High(bullets)] := b;
  end;

var
  f: TListFormat;
  i, k: Integer;
begin
  OneStyle(lkBullet, lfAuto, #0);
  OneStyle(lkNumber, lfAuto, #0);
  for f := lfDecimal to High(TListFormat) do OneStyle(lkNumber, f, #0);
  bullets := nil;
  for k := 0 to High(BulletPalette) do AddBullet(BulletPalette[k]);
  { bullets of the text and of the styles }
  for i := 0 to Doc2.ParaCount - 1 do
    if Doc2.ParaStyle(i).ListBullet <> #0 then AddBullet(Doc2.ParaStyle(i).ListBullet);
  for i := 0 to Doc2.StyleCount - 1 do
    if (pfListFmt in Doc2.StyleAt(i).Para.Has) and (Doc2.StyleAt(i).Para.V.ListBullet <> #0) then AddBullet(Doc2.StyleAt(i).Para.V.ListBullet);
  for k := 0 to High(bullets) do OneStyle(lkBullet, lfAuto, bullets[k]);
end;

procedure WriteStyleDef(doc: TXMLDocument; parent: TDOMElement; const d: TStyleDef);
var
  e, x: TDOMElement;
  i: Integer;
  fam: string;
begin
  e := NewEl(doc, parent, 'style:style');
  if d.Kind = skParagraph then fam := 'paragraph' else fam := 'text';
  e.SetAttribute('style:name', W(EncName(d.Name)));
  if EncName(d.Name) <> d.Name then e.SetAttribute('style:display-name', W(d.Name));
  e.SetAttribute('style:family', W(fam));
  if d.BasedOn <> '' then e.SetAttribute('style:parent-style-name', W(EncName(d.BasedOn)));
  if (d.Kind = skParagraph) and (d.NextStyle <> '') then e.SetAttribute('style:next-style-name', W(EncName(d.NextStyle)));
  if d.Kind = skParagraph then e.SetAttribute('style:class', 'text');
  if d.OutlineLevel > 0 then e.SetAttribute('style:default-outline-level', W(IntToStr(d.OutlineLevel)));
  if d.Role <> '' then e.SetAttribute('mkw:role', W(d.Role));
  if d.Kind = skParagraph then begin WriteListRef(e, d.Para); WriteParaProps(doc, e, d.Para); end;
  WriteCharProps(doc, e, d.Char);
  if Length(d.Parts) > 0 then
  begin
    x := NewEl(doc, e, 'mkw:parts');
    if d.Arrange then
    begin
      x.SetAttribute('mkw:arrange', 'true');
      x.SetAttribute('mkw:body-index', W(IntToStr(d.BodyIndex)));
      if d.BodySeparator <> '' then x.SetAttribute('mkw:body-separator', W(d.BodySeparator));
    end;
    for i := 0 to High(d.Parts) do
      with NewEl(doc, x, 'mkw:part') do
      begin
        SetAttribute('mkw:name', W(d.Parts[i].Name));
        SetAttribute('mkw:char-style', W(d.Parts[i].CharStyle));
        if d.Parts[i].Required then SetAttribute('mkw:required', 'true');
        if d.Parts[i].Separator <> '' then SetAttribute('mkw:separator', W(d.Parts[i].Separator));
      end;
  end;
  for i := 0 to High(d.Extra) do
    with NewEl(doc, e, 'mkw:extra') do
    begin
      SetAttribute('mkw:key', W(d.Extra[i].Key));
      SetAttribute('mkw:value', W(d.Extra[i].Value));
    end;
end;

type
  TAutoPara = record
    Name, Parent: string;
    Props: TParaProps;
  end;
  TAutoText = record
    Name, Parent: string;
    Props: TCharProps;
  end;

{ the text of a run as text nodes, text:s for spaces ODF would collapse, text:tab for tabs }
procedure AddText(doc: TXMLDocument; parent: TDOMElement; const t: UnicodeString; var prevSpace: Boolean);
var
  buf: UnicodeString;
  i, n: Integer;
  e: TDOMElement;

  procedure Flush;
  begin
    if buf <> '' then parent.AppendChild(doc.CreateTextNode(buf));
    buf := '';
  end;

begin
  buf := '';
  i := 1;
  while i <= Length(t) do
  begin
    case t[i] of
      ' ':
        if prevSpace then
        begin
          n := 1;
          while (i + n <= Length(t)) and (t[i + n] = ' ') do Inc(n);
          Flush;
          e := NewEl(doc, parent, 'text:s');
          if n > 1 then e.SetAttribute('text:c', W(IntToStr(n)));
          Inc(i, n - 1);
        end
        else begin buf := buf + ' '; prevSpace := True; end;
      #9: begin Flush; NewEl(doc, parent, 'text:tab'); prevSpace := False; end;
    else
      begin buf := buf + t[i]; prevSpace := False; end;
    end;
    Inc(i);
  end;
  Flush;
end;

function ImageFileName(Id: Integer; const Mime: string): string;
begin
  if Mime = 'image/png' then Result := 'Pictures/img' + IntToStr(Id) + '.png'
  else Result := 'Pictures/img' + IntToStr(Id) + '.jpg';
end;

function NewDocRoot(const tag: string; out doc: TXMLDocument): TDOMElement;
begin
  doc := TXMLDocument.Create;
  Result := doc.CreateElement(W(tag));
  doc.AppendChild(Result);
  Result.SetAttribute('xmlns:office', 'urn:oasis:names:tc:opendocument:xmlns:office:1.0');
  Result.SetAttribute('xmlns:style', 'urn:oasis:names:tc:opendocument:xmlns:style:1.0');
  Result.SetAttribute('xmlns:text', 'urn:oasis:names:tc:opendocument:xmlns:text:1.0');
  Result.SetAttribute('xmlns:fo', 'urn:oasis:names:tc:opendocument:xmlns:xsl-fo-compatible:1.0');
  Result.SetAttribute('xmlns:xlink', 'http://www.w3.org/1999/xlink');
  Result.SetAttribute('xmlns:mkw', 'urn:mkwrite:extensions:1.0');
  Result.SetAttribute('xmlns:draw', 'urn:oasis:names:tc:opendocument:xmlns:drawing:1.0');
  Result.SetAttribute('xmlns:table', 'urn:oasis:names:tc:opendocument:xmlns:table:1.0');
  Result.SetAttribute('xmlns:svg', 'urn:oasis:names:tc:opendocument:xmlns:svg-compatible:1.0');
  Result.SetAttribute('xmlns:mkw', NS_MKW);
  Result.SetAttribute('office:version', '1.2');
end;

procedure PutString(ms: TMemoryStream; const str: string);
begin
  if str <> '' then ms.WriteBuffer(str[1], Length(str));
end;

function ApplyDefaults(const a: TCharAttrs; const p: TCharProps): TCharAttrs;
begin
  Result := a;
  ResolveCharInto(Result, p);
end;

function ApplyParaDefaults(const a: TParaStyle; const p: TParaProps): TParaStyle;
begin
  Result := a;
  ResolveParaInto(Result, p);
end;

function XmlEsc(const t: UnicodeString; IsAttr: Boolean): UnicodeString;
var
  i: Integer;
begin
  Result := '';
  for i := 1 to Length(t) do
    case t[i] of
      '&': Result := Result + '&amp;';
      '<': Result := Result + '&lt;';
      '>': Result := Result + '&gt;';
      '"': if IsAttr then Result := Result + '&quot;' else Result := Result + '"';
      #9, #10, #13: if IsAttr then Result := Result + '&#' + IntToStr(Ord(t[i])) + ';' else Result := Result + t[i];
    else
      Result := Result + t[i];
    end;
end;

{ our own serializer: FPC's XMLWrite indents elements whose first child is not text, and inside text:p that
  indentation would turn into spaces }
procedure WriteNode(n: TDOMNode; var outp: UnicodeString);
var
  i: Integer;
  c, a: TDOMNode;
begin
  case n.NodeType of
    ELEMENT_NODE:
      begin
        outp := outp + '<' + TDOMElement(n).TagName;
        for i := 0 to n.Attributes.Length - 1 do
        begin
          a := n.Attributes.Item[i];
          outp := outp + ' ' + a.NodeName + '="' + XmlEsc(a.NodeValue, True) + '"';
        end;
        c := n.FirstChild;
        if c = nil then outp := outp + '/>'
        else
        begin
          outp := outp + '>';
          while c <> nil do begin WriteNode(c, outp); c := c.NextSibling; end;
          outp := outp + '</' + TDOMElement(n).TagName + '>';
        end;
      end;
    TEXT_NODE: outp := outp + XmlEsc(n.NodeValue, False);
  end;
end;

procedure SaveXml(doc: TXMLDocument; ms: TMemoryStream);
var
  u: UnicodeString;
begin
  u := '';
  WriteNode(doc.DocumentElement, u);
  PutString(ms, '<?xml version="1.0" encoding="UTF-8"?>'#10 + Utf(u));
  ms.Position := 0;
end;

procedure SaveOdt(Doc: TRichDoc; const FileName: string);
var
  sdoc, cdoc: TXMLDocument;
  sroot, croot, styles, auto, body, text, ds, e, sauto, smaster, hel: TDOMElement;
  i, j, k: Integer;
  autoP: array of TAutoPara;
  autoT: array of TAutoText;
  pics: string;
  ims: TMemoryStream;
  imStreams: TList;
  wr: TImageWrap;
  usedFloat: array[TImageWrap] of Boolean;   { which kinds of floating picture the text has }
  usedImages: array of Integer;    { the pictures in the text: each goes into Pictures/ once }
  colWidths: array of Integer;     { the table columns widths in use: each gets a style }
  secCols: array of Integer;       { the section column counts in use: each gets a style }
  ms, mc, mm, mmime: TMemoryStream;
  z: TZipper;
  P: TPara;
  pel, parent: TDOMElement;
  pname, tname: string;
  prevSpace: Boolean;
  def: TStyleDef;
  da: TCharProps;
  dp: TParaProps;
  R: TRun;

  function ParaAutoName(const Parent: string; const props: TParaProps): string;
  var
    n: Integer;
  begin
    for n := 0 to High(autoP) do
      if (autoP[n].Parent = Parent) and ParaPropsEqual(autoP[n].Props, props) then Exit(autoP[n].Name);
    SetLength(autoP, Length(autoP) + 1);
    autoP[High(autoP)].Name := 'P' + IntToStr(Length(autoP));
    autoP[High(autoP)].Parent := Parent;
    autoP[High(autoP)].Props := props;
    Result := autoP[High(autoP)].Name;
  end;

  function TextAutoName(const Parent: string; const props: TCharProps): string;
  var
    n: Integer;
  begin
    for n := 0 to High(autoT) do
      if (autoT[n].Parent = Parent) and PropsEqual(autoT[n].Props, props) then Exit(autoT[n].Name);
    SetLength(autoT, Length(autoT) + 1);
    autoT[High(autoT)].Name := 'T' + IntToStr(Length(autoT));
    autoT[High(autoT)].Parent := Parent;
    autoT[High(autoT)].Props := props;
    Result := autoT[High(autoT)].Name;
  end;

  { writes the paragraphs of the document or of a header or footer }
  procedure WriteParas(d: TRichDoc; cd: TXMLDocument; parent: TDOMElement);
  var
    i, j: Integer;
    P: TPara;
    R: TRun;
    pel, e, target, fe, nb, container, linkEl, host: TDOMElement;
    linkURL: string;
    pname, tname, ftag: string;
    prevSpace: Boolean;
    dp: TParaProps;
    st: TParaStyle;
    lists, items: array of TDOMElement;     { the open lists, and the current item of each }
    lnames: array of string;                  { the list style of each open list }
    depth, lvl: Integer;
    lname: string;
    justOpened: Boolean;
    cur: TDOMElement;                        { where paragraphs go: the body, or the table cell being written }

    procedure CloseTo(n: Integer);       { keep n open lists }
    begin
      if n < 0 then n := 0;
      if n < Length(lists) then
      begin
        SetLength(lists, n);
        SetLength(items, n);
        SetLength(lnames, n);
      end;
    end;

    procedure OpenList(const sname: string);
    var
      host: TDOMElement;
      n: Integer;
    begin
      n := Length(lists);
      if n = 0 then host := cur else host := items[n - 1];
      SetLength(lists, n + 1);
      SetLength(items, n + 1);
      SetLength(lnames, n + 1);
      lists[n] := NewEl(cd, host, 'text:list');
      lists[n].SetAttribute('text:style-name', W(sname));
      lnames[n] := sname;
      items[n] := NewEl(cd, lists[n], 'text:list-item');
    end;

    { a picture is a frame anchored as a character: it stays in the line like a letter }
    procedure WriteImage(host: TDOMElement; const Fmt: TRunFormat);
    var
      n: Integer;
      known: Boolean;
      fr, im, dsc: TDOMElement;
      d2: TDocImage;
    begin
      known := False;
      for n := 0 to High(usedImages) do
        if usedImages[n] = Fmt.Image then known := True;
      if not known then
      begin
        SetLength(usedImages, Length(usedImages) + 1);
        usedImages[High(usedImages)] := Fmt.Image;
      end;
      d2 := Doc.ImageAt(Fmt.Image);
      fr := NewEl(cd, host, 'draw:frame');
      case Fmt.Wrap of
        iwLeft: fr.SetAttribute('draw:style-name', 'MkwImageLeft');
        iwRight: fr.SetAttribute('draw:style-name', 'MkwImageRight');
      else fr.SetAttribute('draw:style-name', 'MkwImage');
      end;
      usedFloat[Fmt.Wrap] := True;
      fr.SetAttribute('draw:name', W('Image' + IntToStr(Fmt.Image)));
      if Fmt.Wrap = iwInline then fr.SetAttribute('text:anchor-type', 'as-char')
      else fr.SetAttribute('text:anchor-type', 'paragraph');
      fr.SetAttribute('svg:width', W(FormatFloat('0.####', Fmt.ImgW / 1440, FS) + 'in'));
      fr.SetAttribute('svg:height', W(FormatFloat('0.####', Fmt.ImgH / 1440, FS) + 'in'));
      im := NewEl(cd, fr, 'draw:image');
      im.SetAttribute('xlink:href', W(ImageFileName(Fmt.Image, d2.Mime)));
      im.SetAttribute('xlink:type', 'simple');
      im.SetAttribute('xlink:show', 'embed');
      im.SetAttribute('xlink:actuate', 'onLoad');
      if d2.Alt <> '' then
      begin
        dsc := NewEl(cd, fr, 'svg:desc');
        dsc.AppendChild(cd.CreateTextNode(W(d2.Alt)));
      end;
    end;

    procedure WriteOne(i: Integer);
    var
      j: Integer;
    begin
      P := d.ParaAt(i);
      st := d.ParaStyle(i);
      dp := P.Direct;
      { a direct list item setting is written as the list structure around the paragraph, not as a style }
      if (pfList in dp.Has) and (dp.V.ListKind <> lkNone) then Exclude(dp.Has, pfList);
      if st.ListKind <> lkNone then dp.Has := dp.Has - [pfListFmt, pfListStart];
      if dp.Has <> [] then pname := ParaAutoName(EncName(P.StyleName), dp)
      else pname := EncName(P.StyleName);
      container := cur;
      if st.ListKind = lkNone then CloseTo(0)
      else
      begin
        lvl := st.ListLevel;
        if lvl < 0 then lvl := 0;
        if lvl > MaxListLevel then lvl := MaxListLevel;
        CloseTo(lvl + 1);
        lname := ListStyleFor(st.ListKind, st.ListFormat, st.ListBullet);
        if (Length(lists) = lvl + 1) and (lnames[lvl] <> lname) then CloseTo(lvl);
        justOpened := Length(lists) < lvl + 1;
        while Length(lists) < lvl + 1 do OpenList(lname);
        depth := Length(lists);
        { a new list item, unless the list was only just opened for this paragraph }
        if items[depth - 1].FirstChild <> nil then items[depth - 1] := NewEl(cd, lists[depth - 1], 'text:list-item');
        container := items[depth - 1];
        { numbering that starts again at a number, or goes on from the list before }
        if st.ListStart > 0 then items[depth - 1].SetAttribute('text:start-value', W(IntToStr(st.ListStart)))
        else if (st.ListStart < 0) and justOpened then lists[depth - 1].SetAttribute('text:continue-numbering', 'true');
      end;
      if (d.StyleOutline(P.StyleName) > 0) and (d = Doc) then
      begin
        pel := NewEl(cd, container, 'text:h');
        pel.SetAttribute('text:outline-level', W(IntToStr(d.StyleOutline(P.StyleName))));
      end
      else pel := NewEl(cd, container, 'text:p');
      pel.SetAttribute('text:style-name', W(pname));
      if P.Source <> '' then pel.SetAttribute('mkw:source', W(P.Source));
      if P.Bookmark <> '' then NewEl(cd, pel, 'text:bookmark').SetAttribute('text:name', W(P.Bookmark));
      prevSpace := True;
      linkEl := nil;
      linkURL := '';
      for j := 0 to High(P.Runs) do
      begin
        R := P.Runs[j];
        if (R.Text = '') and not ((d.ParaLength(i) = 0) and not FormatEqual(R.Fmt, EmptyFormat)) then Continue;
        { runs of one link share one text:a }
        if R.Fmt.Link = '' then linkEl := nil
        else if (linkEl = nil) or (linkURL <> R.Fmt.Link) then
        begin
          linkEl := NewEl(cd, pel, 'text:a');
          linkEl.SetAttribute('xlink:type', 'simple');
          linkEl.SetAttribute('xlink:href', W(R.Fmt.Link));
          linkURL := R.Fmt.Link;
        end;
        if linkEl <> nil then host := linkEl else host := pel;
        if (R.Fmt.Style = '') and (R.Fmt.Props.Has = []) then target := host
        else
        begin
          if R.Fmt.Props.Has = [] then tname := EncName(R.Fmt.Style)
          else if R.Fmt.Style = '' then tname := TextAutoName('', R.Fmt.Props)
          else tname := TextAutoName(EncName(R.Fmt.Style), R.Fmt.Props);
          target := NewEl(cd, host, 'text:span');
          target.SetAttribute('text:style-name', W(tname));
        end;
        if R.Fmt.Image <> 0 then
        begin
          WriteImage(target, R.Fmt);
          prevSpace := False;
        end
        else if R.Fmt.Field = fkNote then
        begin
          fe := NewEl(cd, target, 'text:note');
          fe.SetAttribute('text:note-class', 'footnote');
          nb := NewEl(cd, fe, 'text:note-citation');
          nb.AppendChild(cd.CreateTextNode('1'));
          nb := NewEl(cd, fe, 'text:note-body');
          nb := NewEl(cd, nb, 'text:p');
          nb.AppendChild(cd.CreateTextNode(W(R.Fmt.Note)));
          prevSpace := False;
        end
        else if R.Fmt.Field <> fkNone then
        begin
          if R.Fmt.Field = fkPage then ftag := 'text:page-number' else ftag := 'text:page-count';
          fe := NewEl(cd, target, ftag);
          if R.Fmt.Field = fkPage then fe.SetAttribute('text:select-page', 'current');
          fe.AppendChild(cd.CreateTextNode('1'));
          prevSpace := False;
        end
        else AddText(cd, target, R.Text, prevSpace);
      end;
    end;

    function ColStyle(tw: Integer): string;
    var
      n: Integer;
    begin
      for n := 0 to High(colWidths) do
        if colWidths[n] = tw then Exit('MkwCol' + IntToStr(tw));
      SetLength(colWidths, Length(colWidths) + 1);
      colWidths[High(colWidths)] := tw;
      Result := 'MkwCol' + IntToStr(tw);
    end;

    { a table: its first and last paragraph; the rows are written as the cells go by }
    procedure WriteTable(f, l: Integer);
    var
      tp: TTableProps;
      tel, rows, row, cell, hdrEl: TDOMElement;
      n, r, c, k, nrows, cspan, cc2: Integer;
      cellStyle: string;
    begin
      tp := d.ParaAt(f).Tbl;
      nrows := d.ParaAt(l).Cell.Row + 1;
      tel := NewEl(cd, cur, 'table:table');
      tel.SetAttribute('table:name', W('Table' + IntToStr(d.ParaAt(f).Cell.Table)));
      tel.SetAttribute('table:style-name', 'MkwTable');
      for n := 0 to High(tp.Cols) do
      begin
        e := NewEl(cd, tel, 'table:table-column');
        e.SetAttribute('table:style-name', W(ColStyle(tp.Cols[n])));
      end;
      if tp.Borders then cellStyle := 'MkwCellB' else cellStyle := 'MkwCell';
      hdrEl := nil;
      if (tp.HeaderRows > 0) and (tp.HeaderRows < nrows) then hdrEl := NewEl(cd, tel, 'table:table-header-rows');
      k := f;
      for r := 0 to nrows - 1 do
      begin
        if r < tp.HeaderRows then rows := hdrEl else rows := tel;
        if (hdrEl <> nil) and (r = tp.HeaderRows) then rows := tel;
        row := NewEl(cd, rows, 'table:table-row');
        c := 0;
        while c <= High(tp.Cols) do
        begin
          cell := NewEl(cd, row, 'table:table-cell');
          cell.SetAttribute('table:style-name', cellStyle);
          cell.SetAttribute('office:value-type', 'string');
          cspan := 1;
          if (k <= l) and (d.ParaAt(k).Cell.Row = r) and (d.ParaAt(k).Cell.Col = c) then cspan := Max(1, d.ParaAt(k).Cell.Span);
          if c + cspan > Length(tp.Cols) then cspan := Length(tp.Cols) - c;
          if cspan > 1 then cell.SetAttribute('table:number-columns-spanned', W(IntToStr(cspan)));
          cur := cell;
          lists := nil; items := nil; lnames := nil;
          while (k <= l) and (d.ParaAt(k).Cell.Row = r) and (d.ParaAt(k).Cell.Col = c) do
          begin
            WriteOne(k);
            Inc(k);
          end;
          lists := nil; items := nil; lnames := nil;
          { the columns it covers are written as covered cells }
          for cc2 := 2 to cspan do NewEl(cd, row, 'table:covered-table-cell');
          Inc(c, cspan);
        end;
      end;
    end;

  var
    f, l, sc, k2, n2: Integer;
    top: TDOMElement;
  begin
    lists := nil;
    items := nil;
    lnames := nil;
    top := parent;
    cur := top;
    i := 0;
    while i < d.ParaCount do
    begin
      { a new section: its paragraphs go into a text:section with its own number of columns }
      if d.ParaStyle(i).SectCols > 0 then
      begin
        CloseTo(0);
        sc := d.ParaStyle(i).SectCols;
        k2 := -1;
        for n2 := 0 to High(secCols) do if secCols[n2] = sc then k2 := n2;
        if k2 < 0 then begin SetLength(secCols, Length(secCols) + 1); secCols[High(secCols)] := sc; end;
        top := NewEl(cd, parent, 'text:section');
        top.SetAttribute('text:style-name', W('MkwSec' + IntToStr(sc)));
        top.SetAttribute('text:name', W('Section' + IntToStr(i)));
        cur := top;
      end;
      if d.TableExtent(i, f, l) then
      begin
        CloseTo(0);
        cur := top;
        WriteTable(f, l);
        cur := top;
        i := l + 1;
      end
      else
      begin
        WriteOne(i);
        Inc(i);
      end;
    end;
  end;

begin
  FillChar(usedFloat, SizeOf(usedFloat), 0);
  { ---- styles.xml }
  sroot := NewDocRoot('office:document-styles', sdoc);
  ms := nil;
  begin
    styles := NewEl(sdoc, sroot, 'office:styles');
    ds := NewEl(sdoc, styles, 'style:default-style');
    ds.SetAttribute('style:family', 'paragraph');
    dp := Default(TParaProps);
    dp.Has := [pfAlign, pfLeft, pfRight, pfFirst, pfBefore, pfAfter, pfLine];
    dp.V := Doc.DefaultStyle;
    WriteParaProps(sdoc, ds, dp);
    da := Default(TCharProps);
    da.Has := [cfName, cfSize, cfColor, cfBold, cfItalic, cfUnderline, cfStrike];
    da.FontName := Doc.DefaultAttrs.FontName;
    da.SizeHalfPt := Doc.DefaultAttrs.SizeHalfPt;
    da.Color := Doc.DefaultAttrs.Color;
    da.Flags := Doc.DefaultAttrs.Flags;
    WriteCharProps(sdoc, ds, da);
    WriteListStyles(sdoc, styles, Doc);
    for i := 0 to Doc.StyleCount - 1 do WriteStyleDef(sdoc, styles, Doc.StyleAt(i));
    WritePageSetup(sdoc, sroot, Doc.PageSetup, Length(Doc.HeaderStories) > 0, Length(Doc.FooterStories) > 0, sauto, smaster);
  end;

  { ---- content.xml }
  croot := NewDocRoot('office:document-content', cdoc);
  mc := TMemoryStream.Create;
  try
    auto := NewEl(cdoc, croot, 'office:automatic-styles');
    body := NewEl(cdoc, croot, 'office:body');
    text := NewEl(cdoc, body, 'office:text');
    WriteParas(Doc, cdoc, text);
    { headers and footers live in the master page of styles.xml, with their own automatic styles }
    if Length(Doc.HeaderStories) > 0 then
    begin
      WriteParas(Doc.Header, sdoc, NewEl(sdoc, smaster, 'style:header'));
      if Doc.PageSetup.OddEven then WriteParas(Doc.HeaderEven, sdoc, NewEl(sdoc, smaster, 'style:header-left'));
      if Doc.PageSetup.DifferentFirst then WriteParas(Doc.HeaderFirst, sdoc, NewEl(sdoc, smaster, 'style:header-first'));
    end;
    if Length(Doc.FooterStories) > 0 then
    begin
      WriteParas(Doc.Footer, sdoc, NewEl(sdoc, smaster, 'style:footer'));
      if Doc.PageSetup.OddEven then WriteParas(Doc.FooterEven, sdoc, NewEl(sdoc, smaster, 'style:footer-left'));
      if Doc.PageSetup.DifferentFirst then WriteParas(Doc.FooterFirst, sdoc, NewEl(sdoc, smaster, 'style:footer-first'));
    end;
    for k := 0 to High(autoP) do
    begin
      e := NewEl(cdoc, auto, 'style:style');
      e.SetAttribute('style:name', W(autoP[k].Name));
      e.SetAttribute('style:family', 'paragraph');
      if autoP[k].Parent <> '' then e.SetAttribute('style:parent-style-name', W(autoP[k].Parent));
      WriteListRef(e, autoP[k].Props);
      WriteParaProps(cdoc, e, autoP[k].Props);
    end;
    for k := 0 to High(autoT) do
    begin
      e := NewEl(cdoc, auto, 'style:style');
      e.SetAttribute('style:name', W(autoT[k].Name));
      e.SetAttribute('style:family', 'text');
      if autoT[k].Parent <> '' then e.SetAttribute('style:parent-style-name', W(autoT[k].Parent));
      WriteCharProps(cdoc, e, autoT[k].Props);
    end;
    if Length(usedImages) > 0 then
    begin
      e := NewEl(cdoc, auto, 'style:style');
      e.SetAttribute('style:name', 'MkwImage');
      e.SetAttribute('style:family', 'graphic');
      ds := NewEl(cdoc, e, 'style:graphic-properties');
      ds.SetAttribute('style:vertical-pos', 'top');
      ds.SetAttribute('style:vertical-rel', 'baseline');
      ds.SetAttribute('style:horizontal-pos', 'center');
      ds.SetAttribute('style:horizontal-rel', 'paragraph');
      ds.SetAttribute('style:wrap', 'none');
      ds.SetAttribute('fo:margin-left', '0in');
      ds.SetAttribute('fo:margin-right', '0in');
    end;
    { floating pictures: at the top of the paragraph, at its left or right edge, the text runs around them }
    for wr := iwLeft to iwRight do
      if usedFloat[wr] then
      begin
        e := NewEl(cdoc, auto, 'style:style');
        if wr = iwLeft then e.SetAttribute('style:name', 'MkwImageLeft') else e.SetAttribute('style:name', 'MkwImageRight');
        e.SetAttribute('style:family', 'graphic');
        ds := NewEl(cdoc, e, 'style:graphic-properties');
        ds.SetAttribute('style:vertical-pos', 'top');
        ds.SetAttribute('style:vertical-rel', 'paragraph');
        if wr = iwLeft then ds.SetAttribute('style:horizontal-pos', 'left') else ds.SetAttribute('style:horizontal-pos', 'right');
        ds.SetAttribute('style:horizontal-rel', 'paragraph');
        ds.SetAttribute('style:wrap', 'parallel');
        ds.SetAttribute('style:number-wrapped-paragraphs', 'no-limit');
        if wr = iwLeft then begin ds.SetAttribute('fo:margin-left', '0in'); ds.SetAttribute('fo:margin-right', '0.125in'); end
        else begin ds.SetAttribute('fo:margin-left', '0.125in'); ds.SetAttribute('fo:margin-right', '0in'); end;
        ds.SetAttribute('fo:margin-top', '0in');
        ds.SetAttribute('fo:margin-bottom', '0.0625in');
      end;
    { table styles: the table itself, the cells with and without borders, a style for the width of each column }
    if Length(colWidths) > 0 then
    begin
      e := NewEl(cdoc, auto, 'style:style');
      e.SetAttribute('style:name', 'MkwTable');
      e.SetAttribute('style:family', 'table');
      NewEl(cdoc, e, 'style:table-properties').SetAttribute('table:align', 'margins');
      for k := 0 to 1 do
      begin
        e := NewEl(cdoc, auto, 'style:style');
        if k = 0 then e.SetAttribute('style:name', 'MkwCell') else e.SetAttribute('style:name', 'MkwCellB');
        e.SetAttribute('style:family', 'table-cell');
        ds := NewEl(cdoc, e, 'style:table-cell-properties');
        ds.SetAttribute('fo:padding', '0.0556in');
        if k = 1 then ds.SetAttribute('fo:border', '0.5pt solid #000000') else ds.SetAttribute('fo:border', 'none');
      end;
      for k := 0 to High(colWidths) do
      begin
        e := NewEl(cdoc, auto, 'style:style');
        e.SetAttribute('style:name', W('MkwCol' + IntToStr(colWidths[k])));
        e.SetAttribute('style:family', 'table-column');
        NewEl(cdoc, e, 'style:table-column-properties').SetAttribute('style:column-width',
          W(FormatFloat('0.####', colWidths[k] / 1440, FS) + 'in'));
      end;
    end;
    for k := 0 to High(secCols) do
    begin
      e := NewEl(cdoc, auto, 'style:style');
      e.SetAttribute('style:name', W('MkwSec' + IntToStr(secCols[k])));
      e.SetAttribute('style:family', 'section');
      e := NewEl(cdoc, e, 'style:section-properties');
      e := NewEl(cdoc, e, 'style:columns');
      e.SetAttribute('fo:column-count', W(IntToStr(secCols[k])));
      e.SetAttribute('fo:column-gap', W(PtStr(Doc.PageSetup.ColumnGap)));
    end;
    { styles.xml gets a copy, for the header and footer paragraphs }
    for k := 0 to High(autoP) do
    begin
      e := NewEl(sdoc, sauto, 'style:style');
      e.SetAttribute('style:name', W(autoP[k].Name));
      e.SetAttribute('style:family', 'paragraph');
      if autoP[k].Parent <> '' then e.SetAttribute('style:parent-style-name', W(autoP[k].Parent));
      WriteListRef(e, autoP[k].Props);
      WriteParaProps(sdoc, e, autoP[k].Props);
    end;
    for k := 0 to High(autoT) do
    begin
      e := NewEl(sdoc, sauto, 'style:style');
      e.SetAttribute('style:name', W(autoT[k].Name));
      e.SetAttribute('style:family', 'text');
      if autoT[k].Parent <> '' then e.SetAttribute('style:parent-style-name', W(autoT[k].Parent));
      WriteCharProps(sdoc, e, autoT[k].Props);
    end;
    ms := TMemoryStream.Create;
    SaveXml(sdoc, ms);
    SaveXml(cdoc, mc);
  finally
    cdoc.Free;
    sdoc.Free;
  end;

  { ---- manifest, mimetype, zip }
  mm := TMemoryStream.Create;
  mmime := TMemoryStream.Create;
  z := TZipper.Create;
  imStreams := TList.Create;
  try
    PutString(mmime, MIME);
    pics := '';
    for k := 0 to High(usedImages) do
      pics := pics + ' <manifest:file-entry manifest:full-path="' + ImageFileName(usedImages[k], Doc.ImageAt(usedImages[k]).Mime) +
        '" manifest:media-type="' + Doc.ImageAt(usedImages[k]).Mime + '"/>'#10;
    PutString(mm,
      '<?xml version="1.0" encoding="UTF-8"?>'#10 +
      '<manifest:manifest xmlns:manifest="urn:oasis:names:tc:opendocument:xmlns:manifest:1.0" manifest:version="1.2">'#10 +
      ' <manifest:file-entry manifest:full-path="/" manifest:media-type="' + MIME + '"/>'#10 +
      ' <manifest:file-entry manifest:full-path="content.xml" manifest:media-type="text/xml"/>'#10 +
      ' <manifest:file-entry manifest:full-path="styles.xml" manifest:media-type="text/xml"/>'#10 +
      pics +
      '</manifest:manifest>'#10);
    mmime.Position := 0;
    mm.Position := 0;
    mc.Position := 0;
    ms.Position := 0;
    { the mimetype entry comes first and is stored, not compressed, so file(1) and other programs can recognise it }
    z.Entries.AddFileEntry(mmime, 'mimetype').CompressionLevel := clnone;
    z.Entries.AddFileEntry(mm, 'META-INF/manifest.xml');
    z.Entries.AddFileEntry(mc, 'content.xml');
    z.Entries.AddFileEntry(ms, 'styles.xml');
    for k := 0 to High(usedImages) do
    begin
      ims := TMemoryStream.Create;
      imStreams.Add(ims);
      if Length(Doc.ImageAt(usedImages[k]).Data) > 0 then
        ims.WriteBuffer(Doc.ImageAt(usedImages[k]).Data[1], Length(Doc.ImageAt(usedImages[k]).Data));
      ims.Position := 0;
      z.Entries.AddFileEntry(ims, ImageFileName(usedImages[k], Doc.ImageAt(usedImages[k]).Mime));
    end;
    if FileExists(FileName) then DeleteFile(FileName);
    z.SaveToFile(FileName);
  finally
    for k := 0 to imStreams.Count - 1 do TObject(imStreams[k]).Free;
    imStreams.Free;
    z.Free;
    mm.Free;
    mmime.Free;
    ms.Free;
    mc.Free;
  end;
end;

{ ===================================================================== reading }

const
  CellBorderAttrs: array[0..4] of string = ('fo:border', 'fo:border-top', 'fo:border-bottom', 'fo:border-left', 'fo:border-right');

type
  TStyleInfo = class
    Name, Display, Family, Parent, Next, Role: string;
    Outline: Integer;
    Char: TCharProps;
    SizePct: Integer;       { font-size given as a percentage of the parent's }
    Para: TParaProps;
    Parts: TStylePartArray;
    Arrange: Boolean;
    BodyIndex: Integer;
    BodySeparator: string;
    Extra: array of TExtra;
    Auto: Boolean;
  end;

  { collects the files of the zip in memory }
  TZipSink = class
    Names: TStringList;
    constructor Create;
    destructor Destroy; override;
    procedure OnCreate(Sender: TObject; var AStream: TStream; AItem: TFullZipFileEntry);
    procedure OnDone(Sender: TObject; var AStream: TStream; AItem: TFullZipFileEntry);
    function Get(const Name: string): TMemoryStream;
  end;

constructor TZipSink.Create;
begin
  Names := TStringList.Create;
  Names.CaseSensitive := True;
end;

destructor TZipSink.Destroy;
var
  i: Integer;
begin
  for i := 0 to Names.Count - 1 do Names.Objects[i].Free;
  Names.Free;
  inherited Destroy;
end;

procedure TZipSink.OnCreate(Sender: TObject; var AStream: TStream; AItem: TFullZipFileEntry);
begin
  AStream := TMemoryStream.Create;
end;

procedure TZipSink.OnDone(Sender: TObject; var AStream: TStream; AItem: TFullZipFileEntry);
begin
  { the stream is ours now }
  AStream.Position := 0;
  Names.AddObject(AItem.ArchiveFileName, AStream);
end;

function TZipSink.Get(const Name: string): TMemoryStream;
var
  i: Integer;
begin
  i := Names.IndexOf(Name);
  if i < 0 then Result := nil else
  begin
    Result := TMemoryStream(Names.Objects[i]);
    Result.Position := 0;
  end;
end;

{ parse with whitespace kept: a lone space between two spans is text }
function ParseXml(ms: TMemoryStream): TXMLDocument;
var
  parser: TDOMParser;
  src: TXMLInputSource;
begin
  parser := TDOMParser.Create;
  try
    parser.Options.PreserveWhitespace := True;
    src := TXMLInputSource.Create(ms);
    try
      parser.Parse(src, Result);
    finally
      src.Free;
    end;
  finally
    parser.Free;
  end;
end;

function FontFamily(const v: string): string;
var
  p: Integer;
begin
  Result := v;
  p := Pos(',', Result);
  if p > 0 then Result := Copy(Result, 1, p - 1);
  Result := Trim(Result);
  while (Result <> '') and ((Result[1] = '''') or (Result[1] = '"')) do Delete(Result, 1, 1);
  while (Result <> '') and ((Result[Length(Result)] = '''') or (Result[Length(Result)] = '"')) do
    Delete(Result, Length(Result), 1);
end;

procedure LoadOdt(Doc: TRichDoc; const FileName: string; Warnings: TStrings);
var
  sink: TZipSink;
  uz: TUnZipper;
  sdoc, cdoc: TXMLDocument;
  imageIds: TStringList;                     { href of a picture in the file = its number in the document }
  colStyles: TStringList;                    { table-column style name = width in twips }
  floatStyles: TStringList;                  { graphic style name = 1 (floats left) or 2 (right) }
  borderedCells: TStringList;                { names of cell styles that have a border }
  sectionCols: TStringList;                  { section style name = its number of columns }
  pendingSect: Integer;                      { the next paragraph starts a section with this many columns (0 = none) }
  tableSeq: Integer;                         { tables so far in the body }
  needPara: Boolean;                         { a table was just read: a paragraph has to follow it }
  inStory: Boolean;                          { reading a header or footer, which cannot hold tables }
  cell: TCellRef;                            { the table cell being read; Table = 0 outside }
  infos, fonts, listStyles, listLevels: TStringList;     { list style name -> kinds of its levels: b(ullet) or n(umber), level 1 first }
  curLevel: Integer;                         { while reading a list item: its level (0-based) and kind, else -1 }
  curKind: TListKind;
  curListStyle: string;
  pendingStart: Integer;                     { the numbering start of the next list item: 0 none, N, or -1 go on }
  defChar: TCharProps;
  defPara: TParaProps;
  haveDef: Boolean;
  paras, mainParas: TParaArray;
  mp, sm: TDOMNode;
  pgs: TPageSetup;
  k: Integer;
  saved: TNotifyEvent;
  root: TDOMNode;
  i: Integer;

  procedure Warn(const msg: string);
  begin
    if (Warnings <> nil) and (Warnings.IndexOf(msg) < 0) then Warnings.Add(msg);
  end;

  procedure ReadFonts(r: TDOMNode);
  var
    d, f: TDOMNode;
  begin
    d := ChildEl(r, 'office:font-face-decls');
    if d = nil then Exit;
    f := d.FirstChild;
    while f <> nil do
    begin
      if TagOf(f) = 'style:font-face' then
        fonts.Values[Attr(TDOMElement(f), 'style:name')] := FontFamily(Attr(TDOMElement(f), 'svg:font-family'));
      f := f.NextSibling;
    end;
  end;

  function ReadChar(tp: TDOMElement; out pct: Integer): TCharProps;
  var
    v: string;
    tw: Integer;
    c: Cardinal;
    wt: Integer;
  begin
    Result := Default(TCharProps);
    pct := 0;
    if tp = nil then Exit;
    v := Attr(tp, 'fo:font-family');
    if (v = '') and HasAttr(tp, 'style:font-name') then v := fonts.Values[Attr(tp, 'style:font-name')];
    if v <> '' then begin Include(Result.Has, cfName); Result.FontName := FontFamily(v); end;
    v := Attr(tp, 'fo:font-size');
    if v <> '' then
      if ParseLen(v, tw) then begin Include(Result.Has, cfSize); Result.SizeHalfPt := Round(tw / 10); end
      else ParsePercent(v, pct);
    v := Attr(tp, 'fo:color');
    if (Length(v) = 7) and (v[1] = '#') and TryStrToDWord('$' + Copy(v, 2, 6), c) then
    begin Include(Result.Has, cfColor); Result.Color := c; end;
    v := Attr(tp, 'fo:background-color');
    if v = 'transparent' then begin Include(Result.Has, cfHighlight); Result.Highlight := 0; end
    else if (Length(v) = 7) and (v[1] = '#') and TryStrToDWord('$' + Copy(v, 2, 6), c) then
    begin Include(Result.Has, cfHighlight); Result.Highlight := HighlightOn or c; end;
    v := Attr(tp, 'fo:font-weight');
    if v <> '' then
    begin
      Include(Result.Has, cfBold);
      wt := StrToIntDef(v, -1);
      if (v = 'bold') or (wt >= 600) then Include(Result.Flags, ffBold);
    end;
    v := Attr(tp, 'fo:font-style');
    if v <> '' then
    begin
      Include(Result.Has, cfItalic);
      if (v = 'italic') or (v = 'oblique') then Include(Result.Flags, ffItalic);
    end;
    v := Attr(tp, 'style:text-underline-style');
    if v <> '' then
    begin
      Include(Result.Has, cfUnderline);
      if v <> 'none' then Include(Result.Flags, ffUnderline);
    end;
    v := Attr(tp, 'style:text-position');
    if v <> '' then
    begin
      Result.Has := Result.Has + [cfSuper, cfSub];
      if Copy(v, 1, 5) = 'super' then Include(Result.Flags, ffSuper)
      else if Copy(v, 1, 3) = 'sub' then Include(Result.Flags, ffSub)
      else if (StrToIntDef(Trim(StringReplace(Copy(v, 1, Pos('%', v + '%') - 1), '+', '', [rfReplaceAll])), 0) > 0) then Include(Result.Flags, ffSuper)
      else if (StrToIntDef(Trim(Copy(v, 1, Pos('%', v + '%') - 1)), 0) < 0) then Include(Result.Flags, ffSub);
    end;
    v := Attr(tp, 'style:text-line-through-style');
    if v <> '' then
    begin
      Include(Result.Has, cfStrike);
      if v <> 'none' then Include(Result.Flags, ffStrike);
    end;
  end;

  function ReadPara(pp: TDOMElement): TParaProps;
  var
    v, v2: string;
    tw, pc, k: Integer;
    c: DWord;
    bs: TBorderSide;
    bsides: TBorderSides;
    bcol: Cardinal;
    ts: TDOMElement;
    tn: TDOMNode;
  begin
    Result := Default(TParaProps);
    if pp = nil then Exit;
    v := Attr(pp, 'fo:text-align');
    if v <> '' then
    begin
      Include(Result.Has, pfAlign);
      if v = 'center' then Result.V.Align := pgCenter
      else if (v = 'end') or (v = 'right') then Result.V.Align := pgRight
      else if v = 'justify' then Result.V.Align := pgJustify
      else Result.V.Align := pgLeft;
    end;
    if ParseLen(Attr(pp, 'fo:margin'), tw) then
    begin
      Result.Has := Result.Has + [pfLeft, pfRight, pfBefore, pfAfter];
      Result.V.LeftIndent := tw; Result.V.RightIndent := tw; Result.V.SpaceBefore := tw; Result.V.SpaceAfter := tw;
    end;
    if ParseLen(Attr(pp, 'fo:margin-left'), tw) then begin Include(Result.Has, pfLeft); Result.V.LeftIndent := tw; end;
    if ParseLen(Attr(pp, 'fo:margin-right'), tw) then begin Include(Result.Has, pfRight); Result.V.RightIndent := tw; end;
    if ParseLen(Attr(pp, 'fo:text-indent'), tw) then begin Include(Result.Has, pfFirst); Result.V.FirstIndent := tw; end;
    if ParseLen(Attr(pp, 'fo:margin-top'), tw) then begin Include(Result.Has, pfBefore); Result.V.SpaceBefore := tw; end;
    if ParseLen(Attr(pp, 'fo:margin-bottom'), tw) then begin Include(Result.Has, pfAfter); Result.V.SpaceAfter := tw; end;
    if ParsePercent(Attr(pp, 'fo:line-height'), pc) then begin Include(Result.Has, pfLine); Result.V.LinePercent := pc; end;
    v := Attr(pp, 'fo:break-before');
    v2 := Attr(pp, 'fo:keep-with-next');
    if (v2 = 'always') or (v2 = 'auto') then begin Include(Result.Has, pfKeep); Result.V.KeepNext := v2 = 'always'; end;
    if (v = 'page') or (v = 'auto') then begin Include(Result.Has, pfBreak); Result.V.BreakBefore := v = 'page'; end;
    if v = 'column' then begin Include(Result.Has, pfColBreak); Result.V.ColBreak := True; end;
    { lines round the paragraph: "0.75pt solid #000000" for a side, or one value for all }
    bsides := [];
    bcol := 0;
    for bs := Low(TBorderSide) to High(TBorderSide) do
    begin
      v := Attr(pp, 'fo:border-' + BorderAttr[bs]);
      if v = '' then v := Attr(pp, 'fo:border');
      if (v <> '') and (v <> 'none') then
      begin
        Include(bsides, bs);
        k := Pos('#', v);
        if (k > 0) and (Length(v) >= k + 6) and TryStrToDWord('$' + Copy(v, k + 1, 6), c) then bcol := c;
      end;
    end;
    if bsides <> [] then begin Include(Result.Has, pfBorder); Result.V.Borders := bsides; Result.V.BorderColor := bcol; end;
    v := Attr(pp, 'fo:background-color');
    if (Length(v) = 7) and (v[1] = '#') and TryStrToDWord('$' + Copy(v, 2, 6), c) then begin Include(Result.Has, pfShade); Result.V.Shade := HighlightOn or c; end;
    ts := ChildEl(pp, 'style:tab-stops');
    if ts <> nil then
    begin
      Include(Result.Has, pfTabs);
      Result.V.Tabs := nil;
      tn := ts.FirstChild;
      while tn <> nil do
      begin
        if (TagOf(tn) = 'style:tab-stop') and ParseLen(Attr(TDOMElement(tn), 'style:position'), tw) then
        begin
          SetLength(Result.V.Tabs, Length(Result.V.Tabs) + 1);
          if pfLeft in Result.Has then Inc(tw, Result.V.LeftIndent);
          Result.V.Tabs[High(Result.V.Tabs)].Pos := tw;
          v := Attr(TDOMElement(tn), 'style:type');
          if v = 'center' then Result.V.Tabs[High(Result.V.Tabs)].Align := taCenter
          else if v = 'right' then Result.V.Tabs[High(Result.V.Tabs)].Align := taRight
          else if v = 'char' then Result.V.Tabs[High(Result.V.Tabs)].Align := taDecimal
          else Result.V.Tabs[High(Result.V.Tabs)].Align := taLeft;
          v := Attr(TDOMElement(tn), 'style:leader-style');
          if v = '' then
          begin
            { a leader made of a character }
            v := Attr(TDOMElement(tn), 'style:leader-text');
            if v = '.' then v := 'dotted' else if v = '-' then v := 'dash' else if v = '_' then v := 'solid' else v := 'none';
          end;
          if v = 'solid' then Result.V.Tabs[High(Result.V.Tabs)].Leader := tlLine
          else if Pos('dash', v) > 0 then Result.V.Tabs[High(Result.V.Tabs)].Leader := tlDashes
          else if (v = 'dotted') or (v = 'dot-dash') or (v = 'dot-dot-dash') then Result.V.Tabs[High(Result.V.Tabs)].Leader := tlDots
          else Result.V.Tabs[High(Result.V.Tabs)].Leader := tlNone;
        end;
        tn := tn.NextSibling;
      end;
      SortTabs(Result.V.Tabs);
    end;
  end;

  function ListKindOf(const styleName: string; level: Integer): TListKind;
  var
    k: Integer;
    v: string;
  begin
    Result := lkBullet;
    k := listStyles.IndexOfName(styleName);
    if k < 0 then Exit;
    v := listStyles.ValueFromIndex[k];
    if (level >= 0) and (level < Length(v)) then
    begin
      if v[level + 1] = 'n' then Result := lkNumber;
    end
    else if (v <> '') and (v[Length(v)] = 'n') then Result := lkNumber;
  end;

  { the format and bullet a level of a list style asks for, as the paragraph property: lfAuto and #0 where it is what
    mkwrite does by itself at that level }
  procedure ListLookOf(const styleName: string; level: Integer; out Fmt: TListFormat; out Bullet: WideChar);
  var
    k, o, code: Integer;
    v: string;
  begin
    Fmt := lfAuto;
    Bullet := #0;
    k := listLevels.IndexOfName(styleName);
    if k < 0 then Exit;
    v := listLevels.ValueFromIndex[k];
    if (level < 0) or (Length(v) < level * 5 + 5) then Exit;
    v := Copy(v, level * 5 + 1, 5);
    if v[1] = 'b' then
    begin
      code := StrToIntDef('$' + Trim(Copy(v, 2, 4)), 0);
      if (code <> 0) and (WideChar(code) <> ListMarker(lkBullet, level, 1, lfAuto, #0)[1]) then Bullet := WideChar(code);
    end
    else
    begin
      o := StrToIntDef(Trim(v), 0);
      if (o >= 0) and (o <= Ord(High(TListFormat))) then Fmt := TListFormat(o);
      if (Fmt <> lfAuto) and (ListMarker(lkNumber, level, 1, Fmt, #0) = ListMarker(lkNumber, level, 1, lfAuto, #0)) then Fmt := lfAuto;
    end;
  end;

  procedure ReadListStyles(parent: TDOMNode);
  var
    c, l: TDOMNode;
    kinds, levels, fm, suf: string;
    bc: UnicodeString;
    lv, n: Integer;
  begin
    if parent = nil then Exit;
    c := parent.FirstChild;
    while c <> nil do
    begin
      if TagOf(c) = 'text:list-style' then
      begin
        kinds := '';
        levels := '';
        l := c.FirstChild;
        while l <> nil do
        begin
          if Copy(TagOf(l), 1, 21) = 'text:list-level-style' then
          begin
            lv := StrToIntDef(Attr(TDOMElement(l), 'text:level'), Length(kinds) + 1);
            while Length(kinds) < lv do kinds := kinds + 'b';
            if TagOf(l) = 'text:list-level-style-number' then kinds[lv] := 'n';
            { what each level looks like: the number format (as the ordinal of TListFormat) or the bullet, as one token }
            while Length(levels) div 5 < lv do levels := levels + '0    ';
            if TagOf(l) = 'text:list-level-style-number' then
            begin
              fm := Attr(TDOMElement(l), 'style:num-format');
              suf := Attr(TDOMElement(l), 'style:num-suffix');
              n := 0;
              if fm = '1' then if suf = ')' then n := Ord(lfDecimalParen) else n := Ord(lfDecimal)
              else if fm = 'a' then if suf = ')' then n := Ord(lfLowerAlphaParen) else n := Ord(lfLowerAlpha)
              else if fm = 'A' then n := Ord(lfUpperAlpha)
              else if fm = 'I' then n := Ord(lfUpperRoman)
              else if fm = 'i' then n := Ord(lfLowerRoman);
              Delete(levels, (lv - 1) * 5 + 1, 5);
              Insert(IntToStr(n) + '    ', levels, (lv - 1) * 5 + 1);
            end
            else
            begin
              bc := UTF8Decode(Attr(TDOMElement(l), 'text:bullet-char'));
              Delete(levels, (lv - 1) * 5 + 1, 5);
              if bc <> '' then Insert('b' + IntToHex(Ord(bc[1]), 4), levels, (lv - 1) * 5 + 1)
              else Insert('b    ', levels, (lv - 1) * 5 + 1);
            end;
          end;
          l := l.NextSibling;
        end;
        n := listStyles.IndexOfName(Attr(TDOMElement(c), 'style:name'));
        if n < 0 then listStyles.Add(Attr(TDOMElement(c), 'style:name') + '=' + kinds)
        else listStyles.ValueFromIndex[n] := kinds;
        n := listLevels.IndexOfName(Attr(TDOMElement(c), 'style:name'));
        if n < 0 then listLevels.Add(Attr(TDOMElement(c), 'style:name') + '=' + levels)
        else listLevels.ValueFromIndex[n] := levels;
      end;
      c := c.NextSibling;
    end;
  end;

  procedure ParseStyleEl(el: TDOMElement; IsAuto: Boolean);
  var
    info: TStyleInfo;
    fam: string;
    lfm: TListFormat;
    bch: WideChar;
    x, c: TDOMNode;
    k: Integer;
  begin
    fam := Attr(el, 'style:family');
    if fam = 'table-column' then
    begin
      x := ChildEl(el, 'style:table-column-properties');
      if (x <> nil) and ParseLen(Attr(TDOMElement(x), 'style:column-width'), k) then
        colStyles.Values[Attr(el, 'style:name')] := IntToStr(k);
      Exit;
    end;
    if fam = 'graphic' then
    begin
      x := ChildEl(el, 'style:graphic-properties');
      if (x <> nil) and (Attr(TDOMElement(x), 'style:wrap') <> '') and (Attr(TDOMElement(x), 'style:wrap') <> 'none') and
         (Attr(TDOMElement(x), 'style:wrap') <> 'run-through') then
      begin
        if Attr(TDOMElement(x), 'style:horizontal-pos') = 'right' then floatStyles.Values[Attr(el, 'style:name')] := '2'
        else floatStyles.Values[Attr(el, 'style:name')] := '1';
      end;
      Exit;
    end;
    if fam = 'section' then
    begin
      x := ChildEl(ChildEl(el, 'style:section-properties'), 'style:columns');
      if x <> nil then sectionCols.Values[Attr(el, 'style:name')] := Attr(TDOMElement(x), 'fo:column-count');
      Exit;
    end;
    if fam = 'table-cell' then
    begin
      x := ChildEl(el, 'style:table-cell-properties');
      if x <> nil then
        for k := 0 to 4 do
          if (Attr(TDOMElement(x), CellBorderAttrs[k]) <> '') and (Attr(TDOMElement(x), CellBorderAttrs[k]) <> 'none') and
             (Attr(TDOMElement(x), CellBorderAttrs[k]) <> '0pt') then
            borderedCells.Add(Attr(el, 'style:name'));
      Exit;
    end;
    if (fam <> 'paragraph') and (fam <> 'text') then Exit;
    info := TStyleInfo.Create;
    info.Auto := IsAuto;
    info.Family := fam;
    info.Name := Attr(el, 'style:name');
    info.Display := Attr(el, 'style:display-name');
    info.Parent := Attr(el, 'style:parent-style-name');
    info.Next := Attr(el, 'style:next-style-name');
    info.Outline := StrToIntDef(Attr(el, 'style:default-outline-level'), 0);
    info.Role := Attr(el, 'mkw:role');
    info.Char := ReadChar(ChildEl(el, 'style:text-properties'), info.SizePct);
    info.Para := ReadPara(ChildEl(el, 'style:paragraph-properties'));
    if HasAttr(el, 'style:list-style-name') then
    begin
      Include(info.Para.Has, pfList);
      if Attr(el, 'style:list-style-name') = '' then info.Para.V.ListKind := lkNone
      else
      begin
        info.Para.V.ListKind := ListKindOf(Attr(el, 'style:list-style-name'), 0);
        ListLookOf(Attr(el, 'style:list-style-name'), 0, lfm, bch);
        if (lfm <> lfAuto) or (bch <> #0) then
        begin
          Include(info.Para.Has, pfListFmt);
          info.Para.V.ListFormat := lfm;
          info.Para.V.ListBullet := bch;
        end;
      end;
      info.Para.V.ListLevel := 0;
    end;
    x := ChildEl(el, 'mkw:parts');
    if x <> nil then
    begin
      info.Arrange := Attr(TDOMElement(x), 'mkw:arrange') = 'true';
      info.BodyIndex := StrToIntDef(Attr(TDOMElement(x), 'mkw:body-index'), 0);
      info.BodySeparator := Attr(TDOMElement(x), 'mkw:body-separator');
      c := x.FirstChild;
      while c <> nil do
      begin
        if TagOf(c) = 'mkw:part' then
        begin
          SetLength(info.Parts, Length(info.Parts) + 1);
          info.Parts[High(info.Parts)].Name := Attr(TDOMElement(c), 'mkw:name');
          info.Parts[High(info.Parts)].CharStyle := Attr(TDOMElement(c), 'mkw:char-style');
          info.Parts[High(info.Parts)].Required := Attr(TDOMElement(c), 'mkw:required') = 'true';
          info.Parts[High(info.Parts)].Separator := Attr(TDOMElement(c), 'mkw:separator');
        end;
        c := c.NextSibling;
      end;
    end;
    c := el.FirstChild;
    while c <> nil do
    begin
      if TagOf(c) = 'mkw:extra' then
      begin
        k := Length(info.Extra);
        SetLength(info.Extra, k + 1);
        info.Extra[k].Key := Attr(TDOMElement(c), 'mkw:key');
        info.Extra[k].Value := Attr(TDOMElement(c), 'mkw:value');
      end;
      c := c.NextSibling;
    end;
    infos.AddObject(fam + '|' + info.Name, info);
  end;

  procedure ParseStyleList(parent: TDOMNode; IsAuto: Boolean);
  var
    c: TDOMNode;
    pc: Integer;
  begin
    if parent = nil then Exit;
    c := parent.FirstChild;
    while c <> nil do
    begin
      if TagOf(c) = 'style:style' then ParseStyleEl(TDOMElement(c), IsAuto)
      else if (TagOf(c) = 'style:default-style') and (Attr(TDOMElement(c), 'style:family') = 'paragraph') then
      begin
        defChar := ReadChar(ChildEl(c, 'style:text-properties'), pc);
        defPara := ReadPara(ChildEl(c, 'style:paragraph-properties'));
        haveDef := True;
      end;
      c := c.NextSibling;
    end;
  end;

  function FindInfo(const fam, name: string): TStyleInfo;
  var
    k: Integer;
  begin
    k := infos.IndexOf(fam + '|' + name);
    if k < 0 then Result := nil else Result := TStyleInfo(infos.Objects[k]);
  end;

  function RealName(const fam, name: string): string;
  var
    inf: TStyleInfo;
  begin
    if name = '' then Exit('');
    inf := FindInfo(fam, name);
    if (inf <> nil) and (inf.Display <> '') then Result := inf.Display else Result := DecName(name);
    if (fam = 'paragraph') and (Result = 'Standard') then Result := 'Normal';
  end;

  { the font size of a style in half points, following percentages up the basedOn chain }
  function EffSize(inf: TStyleInfo; depth: Integer): Integer;
  var
    par: TStyleInfo;
    base: Integer;
  begin
    Result := 0;
    if cfSize in inf.Char.Has then Exit(inf.Char.SizeHalfPt);
    if (inf.SizePct > 0) and (depth < 16) then
    begin
      par := FindInfo(inf.Family, inf.Parent);
      if par <> nil then base := EffSize(par, depth + 1) else base := 0;
      if base = 0 then base := Doc.DefaultAttrs.SizeHalfPt;
      Result := base * inf.SizePct div 100;
    end;
  end;

  procedure ReadPageSetup(r: TDOMNode);
  var
    ms, mp, auto, c, pp: TDOMNode;
    hf, cl: TDOMElement;
    lname: string;
    pg: TPageSetup;
    tw: Integer;
  begin
    if r = nil then Exit;
    lname := '';
    ms := ChildEl(r, 'office:master-styles');
    mp := ChildEl(ms, 'style:master-page');
    if mp <> nil then lname := Attr(TDOMElement(mp), 'style:page-layout-name');
    auto := ChildEl(r, 'office:automatic-styles');
    if auto = nil then Exit;
    c := auto.FirstChild;
    while c <> nil do
    begin
      if (TagOf(c) = 'style:page-layout') and ((lname = '') or (Attr(TDOMElement(c), 'style:name') = lname)) then
      begin
        pp := ChildEl(c, 'style:page-layout-properties');
        if pp <> nil then
        begin
          pg := Doc.PageSetup;
          if ParseLen(Attr(TDOMElement(pp), 'fo:page-width'), tw) then pg.Width := tw;
          if ParseLen(Attr(TDOMElement(pp), 'fo:page-height'), tw) then pg.Height := tw;
          if ParseLen(Attr(TDOMElement(pp), 'fo:margin-top'), tw) then pg.MarginTop := tw;
          if ParseLen(Attr(TDOMElement(pp), 'fo:margin-bottom'), tw) then pg.MarginBottom := tw;
          if ParseLen(Attr(TDOMElement(pp), 'fo:margin-left'), tw) then pg.MarginLeft := tw;
          if ParseLen(Attr(TDOMElement(pp), 'fo:margin-right'), tw) then pg.MarginRight := tw;
          pg.Columns := 1;
          pg.ColumnGap := 720;
          cl := ChildEl(pp, 'style:columns');
          if cl <> nil then
          begin
            pg.Columns := StrToIntDef(Attr(cl, 'fo:column-count'), 1);
            if ParseLen(Attr(cl, 'fo:column-gap'), tw) then pg.ColumnGap := tw;
          end;
          { with a header the page margin is the distance to it, and the text starts below it }
          if (mp <> nil) and (ChildEl(mp, 'style:header') <> nil) then
          begin
            pg.HeaderDistance := pg.MarginTop;
            hf := ChildEl(ChildEl(c, 'style:header-style'), 'style:header-footer-properties');
            if hf <> nil then
            begin
              if ParseLen(Attr(hf, 'fo:min-height'), tw) or ParseLen(Attr(hf, 'svg:height'), tw) then Inc(pg.MarginTop, tw);
              if ParseLen(Attr(hf, 'fo:margin-bottom'), tw) then Inc(pg.MarginTop, tw);
            end;
          end;
          if (mp <> nil) and (ChildEl(mp, 'style:footer') <> nil) then
          begin
            pg.FooterDistance := pg.MarginBottom;
            hf := ChildEl(ChildEl(c, 'style:footer-style'), 'style:header-footer-properties');
            if hf <> nil then
            begin
              if ParseLen(Attr(hf, 'fo:min-height'), tw) or ParseLen(Attr(hf, 'svg:height'), tw) then Inc(pg.MarginBottom, tw);
              if ParseLen(Attr(hf, 'fo:margin-top'), tw) then Inc(pg.MarginBottom, tw);
            end;
          end;
          Doc.PageSetup := pg;
        end;
        Exit;
      end;
      c := c.NextSibling;
    end;
  end;

  procedure DefineNamedStyles;
  var
    k, sz: Integer;
    inf: TStyleInfo;
    d: TStyleDef;
  begin
    for k := 0 to infos.Count - 1 do
    begin
      inf := TStyleInfo(infos.Objects[k]);
      if inf.Auto then Continue;
      d := Default(TStyleDef);
      d.Name := RealName(inf.Family, inf.Name);
      if inf.Family = 'paragraph' then d.Kind := skParagraph else d.Kind := skCharacter;
      d.BasedOn := RealName(inf.Family, inf.Parent);
      d.NextStyle := RealName(inf.Family, inf.Next);
      d.Role := inf.Role;
      d.OutlineLevel := inf.Outline;
      if (d.Role = '') and (inf.Outline > 0) then d.Role := 'heading';
      d.Char := inf.Char;
      sz := EffSize(inf, 0);
      if sz > 0 then begin Include(d.Char.Has, cfSize); d.Char.SizeHalfPt := sz; end;
      if d.Kind = skParagraph then d.Para := inf.Para;
      d.Parts := inf.Parts;
      d.Arrange := inf.Arrange;
      d.BodyIndex := inf.BodyIndex;
      d.BodySeparator := inf.BodySeparator;
      d.Extra := inf.Extra;
      Doc.DefineStyle(d);
    end;
  end;

  { ---- body }

  procedure AddPara(el: TDOMElement);
  var
    P: TPara;
    sname: string;
    inf: TStyleInfo;
    prevSpace, lineBreak, haveEmpty: Boolean;
    f0, emptyFmt: TRunFormat;
    sk: TListKind;
    sl, step: Integer;
    n: string;
    lfm: TListFormat;
    bch: WideChar;

    procedure Emit(const t: UnicodeString; const f: TRunFormat);
    begin
      if t = '' then Exit;
      SetLength(P.Runs, Length(P.Runs) + 1);
      P.Runs[High(P.Runs)].Text := t;
      P.Runs[High(P.Runs)].Fmt := f;
    end;

    { a picture: kept where it is in the text, at its size; one that was floating or anchored to the page is put in the text }
    procedure Frame(fr: TDOMElement; const f: TRunFormat);
    var
      im: TDOMNode;
      href: string;
      ms: TMemoryStream;
      data: RawByteString;
      id, k, w, h: Integer;
      ff: TRunFormat;
      alt: TDOMNode;
    begin
      im := ChildEl(fr, 'draw:image');
      if im = nil then begin Warn('drawings and text boxes were skipped'); Exit; end;
      href := Attr(TDOMElement(im), 'xlink:href');
      id := 0;
      k := imageIds.IndexOf(href);
      if k >= 0 then id := PtrInt(imageIds.Objects[k])
      else
      begin
        ms := sink.Get(href);
        if ms <> nil then
        begin
          SetLength(data, ms.Size);
          if ms.Size > 0 then ms.ReadBuffer(data[1], ms.Size);
          alt := ChildEl(fr, 'svg:desc');
          if alt = nil then alt := ChildEl(fr, 'svg:title');
          if alt <> nil then id := Doc.AddImage(data, string(UTF8Encode(UnicodeString(alt.TextContent))))
          else id := Doc.AddImage(data, '');
          if id > 0 then imageIds.AddObject(href, TObject(PtrInt(id)));
        end;
      end;
      if id = 0 then begin Warn('pictures that are not PNG or JPEG files were skipped'); Exit; end;
      if not (ParseLen(Attr(fr, 'svg:width'), w) and ParseLen(Attr(fr, 'svg:height'), h)) then begin w := 0; h := 0; end;
      ff := f;
      if (Attr(fr, 'text:anchor-type') <> 'as-char') and (Attr(fr, 'text:anchor-type') <> '') then
      begin
        k := StrToIntDef(floatStyles.Values[Attr(fr, 'draw:style-name')], 0);
        if (k > 0) and ((Attr(fr, 'text:anchor-type') = 'paragraph') or (Attr(fr, 'text:anchor-type') = 'char')) then ff.Wrap := TImageWrap(k)
        else Warn('pictures that float were put in the text');
      end;
      if w <= 0 then w := Doc.ImageAt(id).PxW * 15;
      if h <= 0 then h := Round(w * Doc.ImageAt(id).PxH / Doc.ImageAt(id).PxW);
      ff.Field := fkNone;
      ff.Image := id;
      ff.ImgW := w;
      ff.ImgH := h;
      Emit(UnicodeString(ImageChar), ff);
      prevSpace := False;
    end;

    function SpanFormat(span: TDOMElement; const outer: TRunFormat): TRunFormat;
    var
      si: TStyleInfo;
      nm: string;
    begin
      Result := outer;
      nm := Attr(span, 'text:style-name');
      if nm = '' then Exit;
      si := FindInfo('text', nm);
      if si = nil then begin Result.Style := DecName(nm); Exit; end;
      if si.Auto then
      begin
        if si.Parent <> '' then Result.Style := RealName('text', si.Parent);
        Result.Props := OverlayChar(Result.Props, si.Char, []);
      end
      else Result.Style := RealName('text', nm);
    end;

    procedure Walk(node: TDOMNode; const f: TRunFormat);
    var
      c: TDOMNode;
      t, buf: UnicodeString;
      k, cnt: Integer;
      tag: string;
      ff: TRunFormat;
      nn: TDOMNode;
    begin
      c := node.FirstChild;
      while c <> nil do
      begin
        case c.NodeType of
          TEXT_NODE, CDATA_SECTION_NODE:
            begin
              t := c.NodeValue;
              buf := '';
              for k := 1 to Length(t) do
                if (t[k] = ' ') or (t[k] = #9) or (t[k] = #10) or (t[k] = #13) then
                begin
                  if not prevSpace then begin buf := buf + ' '; prevSpace := True; end;
                end
                else begin buf := buf + t[k]; prevSpace := False; end;
              Emit(buf, f);
            end;
          ELEMENT_NODE:
            begin
              tag := TagOf(c);
              if tag = 'text:span' then
              begin
                if c.FirstChild = nil then begin emptyFmt := SpanFormat(TDOMElement(c), f); haveEmpty := True; end
                else Walk(c, SpanFormat(TDOMElement(c), f));
              end
              else if tag = 'text:s' then
              begin
                cnt := StrToIntDef(Attr(TDOMElement(c), 'text:c'), 1);
                Emit(UnicodeString(StringOfChar(' ', cnt)), f);
                prevSpace := False;
              end
              else if (tag = 'text:page-number') or (tag = 'text:page-count') then
              begin
                ff := f;
                if tag = 'text:page-number' then ff.Field := fkPage else ff.Field := fkPages;
                Emit(UnicodeString(FieldChar), ff);
                prevSpace := False;
              end
              else if tag = 'text:tab' then begin Emit(#9, f); prevSpace := False; end
              else if tag = 'text:line-break' then
              begin
                Emit(' ', f);
                prevSpace := True;
                lineBreak := True;
              end
              else if (tag = 'text:note') and (Attr(TDOMElement(c), 'text:note-class') <> 'endnote') then
              begin
                ff := f;
                ff.Field := fkNote;
                ff.Note := '';
                nn := c.FirstChild;
                while nn <> nil do
                begin
                  if TagOf(nn) = 'text:note-body' then ff.Note := Trim(UTF8Encode(nn.TextContent));
                  nn := nn.NextSibling;
                end;
                Emit(UnicodeString(FieldChar), ff);
                prevSpace := False;
              end
              else if (tag = 'text:note') or (tag = 'office:annotation') then Warn('notes and comments were skipped')
              else if tag = 'draw:frame' then Frame(TDOMElement(c), f)
              else if Copy(tag, 1, 5) = 'draw:' then Warn('drawings were skipped')
              else if (tag = 'text:bookmark') or (tag = 'text:bookmark-start') then
              begin
                if (P.Bookmark = '') and (Attr(TDOMElement(c), 'text:name') <> '') then P.Bookmark := Attr(TDOMElement(c), 'text:name');
              end
              else if (tag = 'text:bookmark-end') or (tag = 'text:soft-page-break') then
              else
              begin
                if tag = 'text:a' then
                begin
                  ff := SpanFormat(TDOMElement(c), f);
                  ff.Link := Attr(TDOMElement(c), 'xlink:href');
                  Walk(c, ff);
                end
                else Walk(c, f);
              end;
            end;
        end;
        c := c.NextSibling;
      end;
    end;

  begin
    P := Default(TPara);
    P.Source := Attr(el, 'mkw:source');
    P.StyleName := 'Normal';
    f0 := EmptyFormat;
    sname := Attr(el, 'text:style-name');
    if sname <> '' then
    begin
      inf := FindInfo('paragraph', sname);
      if inf = nil then P.StyleName := DecName(sname)
      else if inf.Auto then
      begin
        if inf.Parent <> '' then P.StyleName := RealName('paragraph', inf.Parent);
        P.Direct := inf.Para;
        f0.Props := inf.Char;
      end
      else P.StyleName := RealName('paragraph', sname);
    end;
    if curLevel >= 0 then
    begin
      { an item of a list: what the paragraph style already says about lists need not be repeated as direct formatting }
      sk := lkNone;
      sl := 0;
      n := P.StyleName;
      for step := 0 to 15 do
      begin
        inf := FindInfo('paragraph', EncName(n));
        if inf = nil then Break;
        if pfList in inf.Para.Has then begin sk := inf.Para.V.ListKind; sl := inf.Para.V.ListLevel; Break; end;
        if inf.Parent = '' then Break;
        n := RealName('paragraph', inf.Parent);
      end;
      if (sk <> curKind) or (sl <> curLevel) then
      begin
        Include(P.Direct.Has, pfList);
        P.Direct.V.ListKind := curKind;
        P.Direct.V.ListLevel := curLevel;
      end
      else Exclude(P.Direct.Has, pfList);
      ListLookOf(curListStyle, curLevel, lfm, bch);
      if (lfm <> lfAuto) or (bch <> #0) then
      begin
        Include(P.Direct.Has, pfListFmt);
        P.Direct.V.ListFormat := lfm;
        P.Direct.V.ListBullet := bch;
      end;
      if pendingStart <> 0 then
      begin
        Include(P.Direct.Has, pfListStart);
        P.Direct.V.ListStart := pendingStart;
        pendingStart := 0;
      end;
    end;
    prevSpace := True;
    lineBreak := False;
    haveEmpty := False;
    emptyFmt := f0;
    Walk(el, f0);
    if lineBreak then Warn('line breaks were turned into spaces');
    if Length(P.Runs) = 0 then
    begin
      SetLength(P.Runs, 1);
      if haveEmpty then P.Runs[0].Fmt := emptyFmt else P.Runs[0].Fmt := f0;
    end;
    if pendingSect > 0 then
    begin
      Include(P.Direct.Has, pfSection);
      P.Direct.V.SectCols := pendingSect;
      pendingSect := 0;
    end;
    P.Cell := cell;
    needPara := False;
    SetLength(paras, Length(paras) + 1);
    paras[High(paras)] := P;
  end;

  procedure WalkBlocks(node: TDOMNode); forward;

  { ---- a table: read into a grid of cells, each with its paragraphs }
  procedure ReadTable(el: TDOMElement);
  var
    tp: TTableProps;
    c, rc, cc, hc: TDOMNode;
    nameStr: string;
    rep, w, nrows, ncol, k, r, firstP, lastP, rr, n, spans: Integer;
    bordered, hadParas: Boolean;
    savedLevel: Integer;
    savedKind: TListKind;
    first: TPara;
    rowIdx: Integer;
    headerCount: Integer;

    procedure DoRow(rowEl: TDOMElement; IsHeader: Boolean);
    var
      cEl: TDOMNode;
      col, i2, times, t, before: Integer;
      cs: string;
      isCell: Boolean;
      coverLeft: Integer;
    begin
      times := StrToIntDef(Attr(rowEl, 'table:number-rows-repeated'), 1);
      if times > 50 then times := 1;
      for t := 1 to times do
      begin
        col := 0;
        coverLeft := 0;
        cEl := rowEl.FirstChild;
        while cEl <> nil do
        begin
          if cEl.NodeType = ELEMENT_NODE then
          begin
            isCell := TagOf(cEl) = 'table:table-cell';
            if isCell or (TagOf(cEl) = 'table:covered-table-cell') then
            begin
              rep := StrToIntDef(Attr(TDOMElement(cEl), 'table:number-columns-repeated'), 1);
              if rep > 50 then rep := 1;
              if StrToIntDef(Attr(TDOMElement(cEl), 'table:number-rows-spanned'), 1) > 1 then spans := 1;
              for i2 := 1 to rep do
              begin
                if coverLeft > 0 then
                begin
                  { covered by the cell before it in this row: it has no paragraphs }
                  Dec(coverLeft);
                end
                else if col < ncol then
                begin
                  cell.Row := rowIdx;
                  cell.Col := col;
                  cell.Span := 0;
                  if isCell and (rep = 1) then
                  begin
                    n := StrToIntDef(Attr(TDOMElement(cEl), 'table:number-columns-spanned'), 1);
                    if n > ncol - col then n := ncol - col;
                    if n > 1 then begin cell.Span := n; coverLeft := n - 1; end;
                  end;
                  before := Length(paras);
                  if isCell then WalkBlocks(cEl);
                  if Length(paras) = before then
                  begin
                    { an empty cell still holds a paragraph }
                    first := Default(TPara);
                    first.StyleName := 'Normal';
                    SetLength(first.Runs, 1);
                    first.Runs[0].Fmt := EmptyFormat;
                    first.Cell := cell;
                    SetLength(paras, Length(paras) + 1);
                    paras[High(paras)] := first;
                  end;
                  if isCell then
                  begin
                    cs := Attr(TDOMElement(cEl), 'table:style-name');
                    if (cs <> '') and (borderedCells.IndexOf(cs) >= 0) then bordered := True;
                  end;
                  cell.Span := 0;
                end;
                Inc(col);
              end;
            end;
          end;
          cEl := cEl.NextSibling;
        end;
        { a short row is filled up with empty cells }
        while col < ncol do
        begin
          cell.Row := rowIdx;
          cell.Col := col;
          first := Default(TPara);
          first.StyleName := 'Normal';
          SetLength(first.Runs, 1);
          first.Runs[0].Fmt := EmptyFormat;
          first.Cell := cell;
          SetLength(paras, Length(paras) + 1);
          paras[High(paras)] := first;
          Inc(col);
        end;
        if IsHeader then Inc(headerCount);
        Inc(rowIdx);
      end;
    end;

    procedure DoRows(parent: TDOMNode; IsHeader: Boolean);
    var
      x: TDOMNode;
    begin
      x := parent.FirstChild;
      while x <> nil do
      begin
        if x.NodeType = ELEMENT_NODE then
        begin
          if TagOf(x) = 'table:table-row' then DoRow(TDOMElement(x), IsHeader)
          else if (TagOf(x) = 'table:table-header-rows') then DoRows(x, True)
          else if (TagOf(x) = 'table:table-row-group') or (TagOf(x) = 'table:table-rows') then DoRows(x, IsHeader);
        end;
        x := x.NextSibling;
      end;
    end;

  begin
    { count the columns and their widths }
    tp := Default(TTableProps);
    ncol := 0;
    c := el.FirstChild;
    while c <> nil do
    begin
      if (c.NodeType = ELEMENT_NODE) and ((TagOf(c) = 'table:table-column') or (TagOf(c) = 'table:table-columns')) then
      begin
        if TagOf(c) = 'table:table-columns' then cc := c.FirstChild else cc := c;
        while cc <> nil do
        begin
          if (cc.NodeType = ELEMENT_NODE) and (TagOf(cc) = 'table:table-column') then
          begin
            rep := StrToIntDef(Attr(TDOMElement(cc), 'table:number-columns-repeated'), 1);
            if rep > 50 then rep := 1;
            nameStr := colStyles.Values[Attr(TDOMElement(cc), 'table:style-name')];
            w := StrToIntDef(nameStr, 0);
            if w < 400 then w := 2400;
            for k := 1 to rep do
            begin
              SetLength(tp.Cols, Length(tp.Cols) + 1);
              tp.Cols[High(tp.Cols)] := w;
            end;
          end;
          if TagOf(c) = 'table:table-columns' then cc := cc.NextSibling else cc := nil;
        end;
      end;
      c := c.NextSibling;
    end;
    ncol := Length(tp.Cols);
    if ncol = 0 then begin Warn('a table without columns was skipped'); Exit; end;
    { a table never follows another table directly }
    if needPara then
    begin
      first := Default(TPara);
      first.StyleName := 'Normal';
      SetLength(first.Runs, 1);
      first.Runs[0].Fmt := EmptyFormat;
      SetLength(paras, Length(paras) + 1);
      paras[High(paras)] := first;
    end;
    Inc(tableSeq);
    firstP := Length(paras);
    cell.Table := tableSeq;
    rowIdx := 0;
    headerCount := 0;
    bordered := False;
    spans := 0;
    savedLevel := curLevel;
    savedKind := curKind;
    curLevel := -1;
    curKind := lkNone;
    DoRows(el, False);
    curLevel := savedLevel;
    curKind := savedKind;
    cell := Default(TCellRef);
    if Length(paras) = firstP then begin Dec(tableSeq); Exit; end;
    tp.Borders := bordered;
    tp.HeaderRows := headerCount;
    paras[firstP].Tbl := tp;
    if spans > 0 then Warn('merged table cells were split into single cells');
    needPara := True;
  end;

  procedure WalkBlocks(node: TDOMNode);
  var
    c: TDOMNode;
    tag, savedStyle: string;
    savedLevel, sc: Integer;
    savedKind: TListKind;
  begin
    c := node.FirstChild;
    while c <> nil do
    begin
      if c.NodeType = ELEMENT_NODE then
      begin
        tag := TagOf(c);
        if (tag = 'text:p') or (tag = 'text:h') then AddPara(TDOMElement(c))
        else if tag = 'text:list' then
        begin
          savedLevel := curLevel;
          savedKind := curKind;
          savedStyle := curListStyle;
          if HasAttr(TDOMElement(c), 'text:style-name') then curListStyle := Attr(TDOMElement(c), 'text:style-name');
          if Attr(TDOMElement(c), 'text:continue-numbering') = 'true' then pendingStart := -1;
          Inc(curLevel);
          if curLevel > MaxListLevel then curLevel := MaxListLevel;
          curKind := ListKindOf(curListStyle, curLevel);
          WalkBlocks(c);
          curLevel := savedLevel;
          curKind := savedKind;
          curListStyle := savedStyle;
        end
        else if tag = 'text:list-item' then
        begin
          if HasAttr(TDOMElement(c), 'text:start-value') then pendingStart := StrToIntDef(Attr(TDOMElement(c), 'text:start-value'), 0);
          WalkBlocks(c);
        end
        else if (tag = 'table:table') and (not inStory) and (cell.Table = 0) then ReadTable(TDOMElement(c))
        else if Copy(tag, 1, 6) = 'table:' then begin Warn('tables in this place were turned into plain paragraphs'); WalkBlocks(c); end
        else if Copy(tag, 1, 5) = 'draw:' then Warn('images and drawings were skipped')
        else if (Copy(tag, 1, 5) = 'text:') and ((Copy(tag, Length(tag) - 5, 6) = '-decls') or (tag = 'text:tracked-changes')) then
        else if tag = 'office:forms' then
        else if (tag = 'text:section') and (not inStory) and (cell.Table = 0) then
        begin
          { a section with columns starts a new page; what follows it goes back to one column }
          sc := StrToIntDef(sectionCols.Values[Attr(TDOMElement(c), 'text:style-name')], 0);
          if sc > 0 then pendingSect := sc;
          WalkBlocks(c);
          if (sc > 0) and not ((c.NextSibling <> nil) and (TagOf(c.NextSibling) = 'text:section')) then pendingSect := 1;
        end
        else WalkBlocks(c);
      end;
      c := c.NextSibling;
    end;
  end;

begin
  sink := TZipSink.Create;
  uz := TUnZipper.Create;
  infos := TStringList.Create;
  infos.CaseSensitive := True;
  fonts := TStringList.Create;
  listStyles := TStringList.Create;
  listLevels := TStringList.Create;
  colStyles := TStringList.Create;
  floatStyles := TStringList.Create;
  imageIds := TStringList.Create;
  borderedCells := TStringList.Create;
  sectionCols := TStringList.Create;
  pendingSect := 0;
  tableSeq := 0;
  needPara := False;
  inStory := False;
  cell := Default(TCellRef);
  curLevel := -1;
  curKind := lkNone;
  curListStyle := '';
  pendingStart := 0;
  sdoc := nil;
  cdoc := nil;
  paras := nil;
  haveDef := False;
  defChar := Default(TCharProps);
  defPara := Default(TParaProps);
  try
    uz.FileName := FileName;
    uz.OnCreateStream := @sink.OnCreate;
    uz.OnDoneStream := @sink.OnDone;
    uz.UnZipAllFiles;
    if sink.Get('content.xml') = nil then raise Exception.Create('Not an OpenDocument text file (no content.xml)');
    cdoc := ParseXml(sink.Get('content.xml'));
    if sink.Get('styles.xml') <> nil then sdoc := ParseXml(sink.Get('styles.xml'));

    if sdoc <> nil then ReadFonts(sdoc.DocumentElement);
    ReadFonts(cdoc.DocumentElement);
    if sdoc <> nil then ReadListStyles(ChildEl(sdoc.DocumentElement, 'office:styles'));
    if sdoc <> nil then ReadListStyles(ChildEl(sdoc.DocumentElement, 'office:automatic-styles'));
    ReadListStyles(ChildEl(cdoc.DocumentElement, 'office:styles'));
    ReadListStyles(ChildEl(cdoc.DocumentElement, 'office:automatic-styles'));
    if sdoc <> nil then ParseStyleList(ChildEl(sdoc.DocumentElement, 'office:styles'), False);
    if sdoc <> nil then ParseStyleList(ChildEl(sdoc.DocumentElement, 'office:automatic-styles'), True);
    ParseStyleList(ChildEl(cdoc.DocumentElement, 'office:styles'), False);
    ParseStyleList(ChildEl(cdoc.DocumentElement, 'office:automatic-styles'), True);

    saved := Doc.OnChange;
    Doc.OnChange := nil;
    try
      Doc.ResetStyles;
      Doc.ClearImages;
      if haveDef then
      begin
        Doc.DefaultAttrs := ApplyDefaults(Doc.DefaultAttrs, defChar);
        Doc.DefaultStyle := ApplyParaDefaults(Doc.DefaultStyle, defPara);
      end;
      Doc.PageSetup := LetterPage;
      if sdoc <> nil then ReadPageSetup(sdoc.DocumentElement);
      DefineNamedStyles;
      root := ChildEl(ChildEl(cdoc.DocumentElement, 'office:body'), 'office:text');
      if root <> nil then WalkBlocks(root);
      if needPara then
      begin
        SetLength(paras, Length(paras) + 1);
        paras[High(paras)] := Default(TPara);
        paras[High(paras)].StyleName := 'Normal';
        SetLength(paras[High(paras)].Runs, 1);
        paras[High(paras)].Runs[0].Fmt := EmptyFormat;
        needPara := False;
      end;
      inStory := True;
      { header and footer of the first master page }
      if Doc.HasHeader then Doc.Header.Clear;
      if Doc.HasFooter then Doc.Footer.Clear;
      if sdoc <> nil then
      begin
        mainParas := paras;
        mp := ChildEl(ChildEl(sdoc.DocumentElement, 'office:master-styles'), 'style:master-page');
        for k := 1 to 2 do
        begin
          if k = 1 then sm := ChildEl(mp, 'style:header') else sm := ChildEl(mp, 'style:footer');
          if sm = nil then Continue;
          paras := nil;
          WalkBlocks(sm);
          if Length(paras) > 0 then
            if k = 1 then Doc.Header.ReplaceAll(paras) else Doc.Footer.ReplaceAll(paras);
        end;
        { the headers and footers of the first page and of the even pages }
        for k := 0 to 3 do
        begin
          case k of
            0: sm := ChildEl(mp, 'style:header-first');
            1: sm := ChildEl(mp, 'style:footer-first');
            2: sm := ChildEl(mp, 'style:header-left');
          else sm := ChildEl(mp, 'style:footer-left');
          end;
          if sm = nil then Continue;
          pgs := Doc.PageSetup;
          if k < 2 then pgs.DifferentFirst := True else pgs.OddEven := True;
          Doc.PageSetup := pgs;
          paras := nil;
          WalkBlocks(sm);
          if Length(paras) > 0 then
            case k of
              0: Doc.HeaderFirst.ReplaceAll(paras);
              1: Doc.FooterFirst.ReplaceAll(paras);
              2: Doc.HeaderEven.ReplaceAll(paras);
            else Doc.FooterEven.ReplaceAll(paras);
            end;
        end;
        paras := mainParas;
      end;
    finally
      Doc.OnChange := saved;
    end;
    Doc.ReplaceAll(paras);
  finally
    for i := 0 to infos.Count - 1 do infos.Objects[i].Free;
    infos.Free;
    fonts.Free;
    listStyles.Free;
    listLevels.Free;
    colStyles.Free;
    floatStyles.Free;
    imageIds.Free;
    borderedCells.Free;
    sectionCols.Free;
    sdoc.Free;
    cdoc.Free;
    uz.Free;
    sink.Free;
  end;
end;

initialization
  FS := DefaultFormatSettings;
  FS.DecimalSeparator := '.';
end.
