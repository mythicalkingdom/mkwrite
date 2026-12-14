unit uDocxOut;
{$mode objfpc}{$H+}
{ Word (.docx) export (one way). It aims at documents that open in Word and LibreOffice looking like the original, for
  everyday use, not at every feature:

    styles (paragraph and character, with what they are based on), the formatting that is direct on text and paragraphs
    bulleted and numbered lists (with nesting, number formats, restarts), tables (widths, header rows, borders)
    hyperlinks and bookmarks, pictures (PNG and JPEG, shown in the line), page size and margins
    headers and footers, also of the first page and of even pages, with page number fields

  Not written: helper-program source data, pictures that float (they are put in the line), pictures and links inside
  headers and footers (the text stays). }

interface

uses SysUtils, Classes, uRich;

procedure SaveDocx(Doc: TRichDoc; const FileName: string);

implementation

uses Zipper, Math;

const
  NS = 'xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" ' +
       'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" ' +
       'xmlns:wp="http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing" ' +
       'xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" ' +
       'xmlns:pic="http://schemas.openxmlformats.org/drawingml/2006/picture"';
  RelNS = 'http://schemas.openxmlformats.org/officeDocument/2006/relationships/';
  XmlHead = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'#10;

type
  { an output part, collected in memory }
  TOut = class
    M: TMemoryStream;
    constructor Create;
    destructor Destroy; override;
    procedure Add(const s: string);
  end;

  TRelItem = record
    Id, Typ, Target: string;
    External: Boolean;
  end;

  TNumInst = record
    Abstract: Integer;
    StartAt: Integer;            { 0 = no override }
  end;

  TAbs = record
    Numbered: Boolean;
    Fmt: TListFormat;
    Bullet: WideChar;
  end;

  TWriter = class
  private
    FDoc: TRichDoc;
    FRels: array of TRelItem;
    FNotes: array of string;        { the footnotes written so far (id = index + 1) }
    FNext: Integer;
    FImages: array of Integer;           { the pictures used: AddImage numbers }
    FAbs: array of TAbs;
    FNums: array of TNumInst;
    FBm: Integer;
    FLastNum: Integer;                   { the number instance of the list item before; 0 = none }
    FLastNumbered: Integer;              { the last numbered list: for "go on" }
    FLastKind: TListKind;
    FDocPr: Integer;
    FInStory: Boolean;
    FHdrIds: array[0..5] of string;       { the header and footer references, for the sections }
    FCurCols: Integer;                    { the columns of the section being written }
    FCellW: Integer;                     { the width of the table cell being written, twips; 0 = not in a table }
    function Rel(const Typ, Target: string; External: Boolean): string;
    function ImageRel(Id: Integer): string;
    function AbsFor(Numbered: Boolean; Fmt: TListFormat; Bullet: WideChar): Integer;
    function NumFor(Kind: TListKind; Fmt: TListFormat; Bullet: WideChar; StartAt: Integer; Fresh: Boolean): Integer;
    procedure WriteParas(d: TRichDoc; o: TOut; AllowTables: Boolean);
    procedure WriteOne(d: TRichDoc; i: Integer; o: TOut);
    procedure WriteRuns(d: TRichDoc; const P: TPara; o: TOut);
    procedure WriteRun(const R: TRun; o: TOut);
    procedure WriteImage(const R: TRun; o: TOut);
    function MaxPictureWidth: Integer;
    procedure WriteTable(d: TRichDoc; First, Last: Integer; o: TOut);
    function Styles: string;
    function Numbering: string;
    function StoryPart(d: TRichDoc; Footer: Boolean): string;
    function SectPr(const hdrIds: array of string; Cols: Integer): string;
  public
    procedure Save(Doc: TRichDoc; const FileName: string);
  end;

{ ---------------------------------------------------------------------- helpers }

constructor TOut.Create;
begin
  M := TMemoryStream.Create;
end;

destructor TOut.Destroy;
begin
  M.Free;
  inherited Destroy;
end;

procedure TOut.Add(const s: string);
begin
  if s <> '' then M.WriteBuffer(s[1], Length(s));
end;

function Esc(const s: UnicodeString): string;
var
  i: Integer;
  t: UnicodeString;
begin
  t := '';
  for i := 1 to Length(s) do
    case s[i] of
      '&': t := t + '&amp;';
      '<': t := t + '&lt;';
      '>': t := t + '&gt;';
      '"': t := t + '&quot;';
      #0..#8, #10..#31: ;
    else t := t + s[i];
    end;
  Result := UTF8Encode(t);
end;

function EscA(const s: string): string;
begin
  Result := Esc(UTF8Decode(s));
end;

function StyleId(const Name: string): string;
var
  i: Integer;
begin
  Result := '';
  for i := 1 to Length(Name) do
    if Name[i] in ['A'..'Z', 'a'..'z', '0'..'9'] then Result := Result + Name[i]
    else if Ord(Name[i]) >= 128 then Result := Result + 'x';
  if Result = '' then Result := 'Style';
end;

{ the name Word knows a built-in style by }
function WordName(const Name: string): string;
begin
  Result := Name;
  if (Length(Name) = 9) and (Copy(Name, 1, 8) = 'Heading ') then Result := 'heading ' + Name[9]
  else if (Length(Name) = 5) and (Copy(Name, 1, 4) = 'TOC ') then Result := 'toc ' + Name[5]
  else if Name = 'Header' then Result := 'header'
  else if Name = 'Footer' then Result := 'footer';
end;

{ bookmark names: letters, digits, underscore, at most 40, starting with a letter }
function BmName(const s: string): string;
var
  i: Integer;
  u: UnicodeString;
begin
  Result := '';
  u := UTF8Decode(s);
  for i := 1 to Length(u) do
    if (u[i] < #128) and (Char(u[i]) in ['A'..'Z', 'a'..'z', '0'..'9', '_']) then Result := Result + Char(u[i])
    else Result := Result + '_';
  if (Result = '') or not (Result[1] in ['A'..'Z', 'a'..'z']) then Result := 'b' + Result;
  Result := Copy(Result, 1, 40);
end;

function Cap(F: TFontFlag; const P: TCharProps; Field: TCharField; const Tag: string): string;
begin
  Result := '';
  if Field in P.Has then
    if F in P.Flags then Result := '<w:' + Tag + '/>' else Result := '<w:' + Tag + ' w:val="0"/>';
end;

{ the inside of <w:rPr>, in the order the format wants }
function RPrInner(const StyleName: string; const P: TCharProps): string;
begin
  Result := '';
  if StyleName <> '' then Result := Result + '<w:rStyle w:val="' + StyleId(StyleName) + '"/>';
  if cfName in P.Has then
    Result := Result + '<w:rFonts w:ascii="' + EscA(P.FontName) + '" w:hAnsi="' + EscA(P.FontName) + '" w:cs="' + EscA(P.FontName) + '"/>';
  Result := Result + Cap(ffBold, P, cfBold, 'b') + Cap(ffItalic, P, cfItalic, 'i') + Cap(ffStrike, P, cfStrike, 'strike');
  if cfColor in P.Has then Result := Result + '<w:color w:val="' + IntToHex(P.Color and $FFFFFF, 6) + '"/>';
  if cfSize in P.Has then Result := Result + '<w:sz w:val="' + IntToStr(P.SizeHalfPt) + '"/><w:szCs w:val="' + IntToStr(P.SizeHalfPt) + '"/>';
  if cfUnderline in P.Has then
    if ffUnderline in P.Flags then Result := Result + '<w:u w:val="single"/>' else Result := Result + '<w:u w:val="none"/>';
  if (cfHighlight in P.Has) and (P.Highlight <> 0) then Result := Result + '<w:shd w:val="clear" w:color="auto" w:fill="' + IntToHex(P.Highlight and $FFFFFF, 6) + '"/>';
  if (cfSuper in P.Has) or (cfSub in P.Has) then
    if ffSuper in P.Flags then Result := Result + '<w:vertAlign w:val="superscript"/>'
    else if ffSub in P.Flags then Result := Result + '<w:vertAlign w:val="subscript"/>'
    else Result := Result + '<w:vertAlign w:val="baseline"/>';
end;

{ the inside of <w:pPr> after the style: keep, page break, list, spacing, indent, alignment }
function PPrInner(const P: TParaProps; const NumPr: string; Outline: Integer): string;
var
  s, lead, bc: string;
  i: Integer;
begin
  Result := '';
  if pfKeep in P.Has then
    if P.V.KeepNext then Result := Result + '<w:keepNext/>' else Result := Result + '<w:keepNext w:val="0"/>';
  if pfBreak in P.Has then
    if P.V.BreakBefore then Result := Result + '<w:pageBreakBefore/>' else Result := Result + '<w:pageBreakBefore w:val="0"/>';
  Result := Result + NumPr;
  if pfBorder in P.Has then
  begin
    bc := IntToHex(P.V.BorderColor and $FFFFFF, 6);
    Result := Result + '<w:pBdr>';
    if bsTop in P.V.Borders then Result := Result + '<w:top w:val="single" w:sz="6" w:space="1" w:color="' + bc + '"/>';
    if bsLeft in P.V.Borders then Result := Result + '<w:left w:val="single" w:sz="6" w:space="4" w:color="' + bc + '"/>';
    if bsBottom in P.V.Borders then Result := Result + '<w:bottom w:val="single" w:sz="6" w:space="1" w:color="' + bc + '"/>';
    if bsRight in P.V.Borders then Result := Result + '<w:right w:val="single" w:sz="6" w:space="4" w:color="' + bc + '"/>';
    Result := Result + '</w:pBdr>';
  end;
  if (pfShade in P.Has) and (P.V.Shade <> 0) then
    Result := Result + '<w:shd w:val="clear" w:color="auto" w:fill="' + IntToHex(P.V.Shade and $FFFFFF, 6) + '"/>';
  if pfTabs in P.Has then
  begin
    if Length(P.V.Tabs) = 0 then
      Result := Result + '<w:tabs/>'
    else
    begin
      Result := Result + '<w:tabs>';
      for i := 0 to High(P.V.Tabs) do
      begin
        case P.V.Tabs[i].Align of
          taCenter: s := 'center';
          taRight: s := 'right';
          taDecimal: s := 'decimal';
        else s := 'left';
        end;
        case P.V.Tabs[i].Leader of
          tlDots: lead := ' w:leader="dot"';
          tlDashes: lead := ' w:leader="hyphen"';
          tlLine: lead := ' w:leader="underscore"';
        else lead := '';
        end;
        Result := Result + '<w:tab w:val="' + s + '"' + lead + ' w:pos="' + IntToStr(P.V.Tabs[i].Pos) + '"/>';
      end;
      Result := Result + '</w:tabs>';
    end;
  end;
  s := '';
  if pfBefore in P.Has then s := s + ' w:before="' + IntToStr(P.V.SpaceBefore) + '"';
  if pfAfter in P.Has then s := s + ' w:after="' + IntToStr(P.V.SpaceAfter) + '"';
  if pfLine in P.Has then s := s + ' w:line="' + IntToStr(P.V.LinePercent * 240 div 100) + '" w:lineRule="auto"';
  if s <> '' then Result := Result + '<w:spacing' + s + '/>';
  s := '';
  if pfLeft in P.Has then s := s + ' w:left="' + IntToStr(P.V.LeftIndent) + '"';
  if pfRight in P.Has then s := s + ' w:right="' + IntToStr(P.V.RightIndent) + '"';
  if pfFirst in P.Has then
    if P.V.FirstIndent >= 0 then s := s + ' w:firstLine="' + IntToStr(P.V.FirstIndent) + '"'
    else s := s + ' w:hanging="' + IntToStr(-P.V.FirstIndent) + '"';
  if s <> '' then Result := Result + '<w:ind' + s + '/>';
  if pfAlign in P.Has then
    case P.V.Align of
      pgCenter: Result := Result + '<w:jc w:val="center"/>';
      pgRight: Result := Result + '<w:jc w:val="right"/>';
      pgJustify: Result := Result + '<w:jc w:val="both"/>';
    else Result := Result + '<w:jc w:val="left"/>';
    end;
  if Outline > 0 then Result := Result + '<w:outlineLvl w:val="' + IntToStr(Outline - 1) + '"/>';
end;

{ ---------------------------------------------------------------------- relationships and numbering }

function TWriter.Rel(const Typ, Target: string; External: Boolean): string;
var
  i: Integer;
begin
  for i := 0 to High(FRels) do
    if (FRels[i].Typ = Typ) and (FRels[i].Target = Target) and (FRels[i].External = External) then Exit(FRels[i].Id);
  Inc(FNext);
  SetLength(FRels, Length(FRels) + 1);
  FRels[High(FRels)].Id := 'rId' + IntToStr(FNext);
  FRels[High(FRels)].Typ := Typ;
  FRels[High(FRels)].Target := Target;
  FRels[High(FRels)].External := External;
  Result := FRels[High(FRels)].Id;
end;

function ImageName(Id: Integer; const Mime: string): string;
begin
  if Mime = 'image/png' then Result := 'media/image' + IntToStr(Id) + '.png' else Result := 'media/image' + IntToStr(Id) + '.jpg';
end;

function TWriter.ImageRel(Id: Integer): string;
var
  i: Integer;
  known: Boolean;
begin
  known := False;
  for i := 0 to High(FImages) do if FImages[i] = Id then known := True;
  if not known then
  begin
    SetLength(FImages, Length(FImages) + 1);
    FImages[High(FImages)] := Id;
  end;
  Result := Rel('image', ImageName(Id, FDoc.ImageAt(Id).Mime), False);
end;

function TWriter.AbsFor(Numbered: Boolean; Fmt: TListFormat; Bullet: WideChar): Integer;
var
  i: Integer;
begin
  for i := 0 to High(FAbs) do
    if (FAbs[i].Numbered = Numbered) and ((not Numbered) or (FAbs[i].Fmt = Fmt)) and (Numbered or (FAbs[i].Bullet = Bullet)) then Exit(i);
  SetLength(FAbs, Length(FAbs) + 1);
  FAbs[High(FAbs)].Numbered := Numbered;
  FAbs[High(FAbs)].Fmt := Fmt;
  FAbs[High(FAbs)].Bullet := Bullet;
  Result := High(FAbs);
end;

{ the number instance (w:num) of a list item; Fresh starts a new list }
function TWriter.NumFor(Kind: TListKind; Fmt: TListFormat; Bullet: WideChar; StartAt: Integer; Fresh: Boolean): Integer;
var
  a, i: Integer;
begin
  a := AbsFor(Kind = lkNumber, Fmt, Bullet);
  if (not Fresh) and (FLastNum > 0) and (FLastKind = Kind) and (FNums[FLastNum - 1].Abstract = a) then Exit(FLastNum);
  if (Kind = lkBullet) and (StartAt = 0) then
    for i := 0 to High(FNums) do
      if FNums[i].Abstract = a then Exit(i + 1);
  SetLength(FNums, Length(FNums) + 1);
  FNums[High(FNums)].Abstract := a;
  if Kind = lkNumber then FNums[High(FNums)].StartAt := Max(1, StartAt) else FNums[High(FNums)].StartAt := 0;
  Result := Length(FNums);
end;

function NumFmtName(F: TListFormat): string;
begin
  case F of
    lfLowerAlpha, lfLowerAlphaParen: Result := 'lowerLetter';
    lfUpperAlpha: Result := 'upperLetter';
    lfUpperRoman: Result := 'upperRoman';
    lfLowerRoman: Result := 'lowerRoman';
  else Result := 'decimal';
  end;
end;

function TWriter.Numbering: string;
const
  AutoFmt: array[0..2] of string = ('decimal', 'lowerLetter', 'lowerRoman');
  BulletCh: array[0..2] of UnicodeString = (#$2022, #$2013, #$25E6);
var
  i, l: Integer;
  fmtName, txt: string;
  paren: Boolean;
begin
  Result := XmlHead + '<w:numbering ' + NS + '>';
  for i := 0 to High(FAbs) do
  begin
    Result := Result + '<w:abstractNum w:abstractNumId="' + IntToStr(i) + '"><w:multiLevelType w:val="hybridMultilevel"/>';
    for l := 0 to 8 do
    begin
      Result := Result + '<w:lvl w:ilvl="' + IntToStr(l) + '"><w:start w:val="1"/>';
      if FAbs[i].Numbered then
      begin
        paren := FAbs[i].Fmt in [lfDecimalParen, lfLowerAlphaParen];
        if (FAbs[i].Fmt = lfAuto) or (l > 0) then fmtName := AutoFmt[l mod 3] else fmtName := NumFmtName(FAbs[i].Fmt);
        if l > 0 then paren := False;
        txt := '%' + IntToStr(l + 1);
        if paren then txt := txt + ')' else txt := txt + '.';
        Result := Result + '<w:numFmt w:val="' + fmtName + '"/><w:lvlText w:val="' + txt + '"/>';
      end
      else
      begin
        if FAbs[i].Bullet <> #0 then Result := Result + '<w:numFmt w:val="bullet"/><w:lvlText w:val="' + Esc(FAbs[i].Bullet) + '"/>'
        else Result := Result + '<w:numFmt w:val="bullet"/><w:lvlText w:val="' + Esc(BulletCh[l mod 3]) + '"/>';
      end;
      Result := Result + '<w:lvlJc w:val="left"/><w:pPr><w:ind w:left="' + IntToStr(720 * (l + 1)) + '" w:hanging="360"/></w:pPr></w:lvl>';
    end;
    Result := Result + '</w:abstractNum>';
  end;
  for i := 0 to High(FNums) do
  begin
    Result := Result + '<w:num w:numId="' + IntToStr(i + 1) + '"><w:abstractNumId w:val="' + IntToStr(FNums[i].Abstract) + '"/>';
    if FNums[i].StartAt >= 1 then
      Result := Result + '<w:lvlOverride w:ilvl="0"><w:startOverride w:val="' + IntToStr(FNums[i].StartAt) + '"/></w:lvlOverride>';
    Result := Result + '</w:num>';
  end;
  Result := Result + '</w:numbering>';
end;

{ ---------------------------------------------------------------------- styles }

function TWriter.Styles: string;
var
  i: Integer;
  s: TStyleDef;
  da: TCharAttrs;
  ds: TParaStyle;
  x, pp, rp: string;
  hasNormal: Boolean;
begin
  da := FDoc.DefaultAttrs;
  ds := FDoc.DefaultStyle;
  Result := XmlHead + '<w:styles ' + NS + '><w:docDefaults><w:rPrDefault><w:rPr><w:rFonts w:ascii="' + EscA(da.FontName) +
    '" w:hAnsi="' + EscA(da.FontName) + '" w:cs="' + EscA(da.FontName) + '"/><w:sz w:val="' + IntToStr(da.SizeHalfPt) + '"/><w:szCs w:val="' +
    IntToStr(da.SizeHalfPt) + '"/></w:rPr></w:rPrDefault><w:pPrDefault><w:pPr><w:spacing w:before="' + IntToStr(ds.SpaceBefore) +
    '" w:after="' + IntToStr(ds.SpaceAfter) + '" w:line="' + IntToStr(Max(100, ds.LinePercent) * 240 div 100) + '" w:lineRule="auto"/></w:pPr></w:pPrDefault></w:docDefaults>';
  hasNormal := False;
  for i := 0 to FDoc.StyleCount - 1 do
  begin
    s := FDoc.StyleAt(i);
    if s.Name = 'Normal' then hasNormal := True;
    if s.Kind = skParagraph then x := 'paragraph' else x := 'character';
    Result := Result + '<w:style w:type="' + x + '" w:styleId="' + StyleId(s.Name) + '"';
    if s.Name = 'Normal' then Result := Result + ' w:default="1"';
    Result := Result + '><w:name w:val="' + EscA(WordName(s.Name)) + '"/>';
    if s.BasedOn <> '' then Result := Result + '<w:basedOn w:val="' + StyleId(s.BasedOn) + '"/>';
    if (s.Kind = skParagraph) and (s.NextStyle <> '') and (s.NextStyle <> s.Name) then Result := Result + '<w:next w:val="' + StyleId(s.NextStyle) + '"/>';
    Result := Result + '<w:qFormat/>';
    if s.Kind = skParagraph then
    begin
      pp := PPrInner(s.Para, '', s.OutlineLevel);
      if pp <> '' then Result := Result + '<w:pPr>' + pp + '</w:pPr>';
    end;
    rp := RPrInner('', s.Char);
    if rp <> '' then Result := Result + '<w:rPr>' + rp + '</w:rPr>';
    Result := Result + '</w:style>';
  end;
  if not hasNormal then
    Result := Result + '<w:style w:type="paragraph" w:default="1" w:styleId="Normal"><w:name w:val="Normal"/><w:qFormat/></w:style>';
  Result := Result + '<w:style w:type="table" w:default="1" w:styleId="TableNormal"><w:name w:val="Normal Table"/><w:uiPriority w:val="99"/><w:semiHidden/>' +
    '<w:tblPr><w:tblInd w:w="0" w:type="dxa"/><w:tblCellMar><w:top w:w="0" w:type="dxa"/><w:left w:w="108" w:type="dxa"/><w:bottom w:w="0" w:type="dxa"/><w:right w:w="108" w:type="dxa"/></w:tblCellMar></w:tblPr></w:style>';
  Result := Result + '</w:styles>';
end;

{ ---------------------------------------------------------------------- the text }

{ the room a picture has: the text width of the page, or the width of the table cell it is in (Word does not shrink a picture to fit) }
function TWriter.MaxPictureWidth: Integer;
var
  ps: TPageSetup;
begin
  if FCellW > 0 then Exit(Max(300, FCellW - 216));
  ps := FDoc.PageSetup;
  Result := Max(300, ps.Width - ps.MarginLeft - ps.MarginRight);
end;

procedure TWriter.WriteImage(const R: TRun; o: TOut);
var
  d: TDocImage;
  w, h, k: Integer;
  rid, nm: string;
begin
  if FInStory then Exit;
  d := FDoc.ImageAt(R.Fmt.Image);
  if Length(d.Data) = 0 then Exit;
  w := R.Fmt.ImgW;
  h := R.Fmt.ImgH;
  if (w <= 0) or (h <= 0) then begin w := d.PxW * 15; h := d.PxH * 15; end;
  { as the layout does: no wider than the room, no taller than a page, keeping the shape }
  if w > MaxPictureWidth then begin h := h * MaxPictureWidth div w; w := MaxPictureWidth; end;
  k := FDoc.PageSetup.Height - FDoc.PageSetup.MarginTop - FDoc.PageSetup.MarginBottom - 240;
  if (k > 300) and (h > k) then begin w := w * k div h; h := k; end;
  w := w * 635;
  h := h * 635;
  rid := ImageRel(R.Fmt.Image);
  Inc(FDocPr);
  nm := 'image' + IntToStr(R.Fmt.Image);
  o.Add('<w:r><w:drawing><wp:inline distT="0" distB="0" distL="0" distR="0"><wp:extent cx="' + IntToStr(w) + '" cy="' + IntToStr(h) + '"/>' +
    '<wp:docPr id="' + IntToStr(FDocPr) + '" name="' + nm + '" descr="' + EscA(d.Alt) + '"/>' +
    '<wp:cNvGraphicFramePr><a:graphicFrameLocks noChangeAspect="1"/></wp:cNvGraphicFramePr>' +
    '<a:graphic><a:graphicData uri="http://schemas.openxmlformats.org/drawingml/2006/picture"><pic:pic>' +
    '<pic:nvPicPr><pic:cNvPr id="0" name="' + nm + '"/><pic:cNvPicPr/></pic:nvPicPr>' +
    '<pic:blipFill><a:blip r:embed="' + rid + '"/><a:stretch><a:fillRect/></a:stretch></pic:blipFill>' +
    '<pic:spPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="' + IntToStr(w) + '" cy="' + IntToStr(h) + '"/></a:xfrm><a:prstGeom prst="rect"><a:avLst/></a:prstGeom></pic:spPr>' +
    '</pic:pic></a:graphicData></a:graphic></wp:inline></w:drawing></w:r>');
end;

procedure TWriter.WriteRun(const R: TRun; o: TOut);
var
  rp, t: string;
  i, start: Integer;
  u: UnicodeString;
begin
  if R.Fmt.Image > 0 then begin WriteImage(R, o); Exit; end;
  rp := RPrInner(R.Fmt.Style, R.Fmt.Props);
  if rp <> '' then rp := '<w:rPr>' + rp + '</w:rPr>';
  if R.Fmt.Field = fkNote then
  begin
    SetLength(FNotes, Length(FNotes) + 1);
    FNotes[High(FNotes)] := R.Fmt.Note;
    o.Add('<w:r><w:rPr><w:vertAlign w:val="superscript"/></w:rPr><w:footnoteReference w:id="' + IntToStr(Length(FNotes)) + '"/></w:r>');
    Exit;
  end;
  if R.Fmt.Field <> fkNone then
  begin
    if R.Fmt.Field = fkPage then t := ' PAGE ' else t := ' NUMPAGES ';
    o.Add('<w:fldSimple w:instr="' + t + '"><w:r>' + rp + '<w:t>1</w:t></w:r></w:fldSimple>');
    Exit;
  end;
  u := R.Text;
  start := 1;
  for i := 1 to Length(u) + 1 do
    if (i > Length(u)) or (u[i] = #9) then
    begin
      if i > start then o.Add('<w:r>' + rp + '<w:t xml:space="preserve">' + Esc(Copy(u, start, i - start)) + '</w:t></w:r>');
      if i <= Length(u) then o.Add('<w:r>' + rp + '<w:tab/></w:r>');
      start := i + 1;
    end;
end;

procedure TWriter.WriteRuns(d: TRichDoc; const P: TPara; o: TOut);
var
  i, j: Integer;
  lk: string;
begin
  i := 0;
  while i <= High(P.Runs) do
  begin
    lk := P.Runs[i].Fmt.Link;
    if (lk = '') or FInStory then
    begin
      WriteRun(P.Runs[i], o);
      Inc(i);
      Continue;
    end;
    j := i;
    while (j <= High(P.Runs)) and (P.Runs[j].Fmt.Link = lk) do Inc(j);
    if lk[1] = '#' then o.Add('<w:hyperlink w:anchor="' + BmName(Copy(lk, 2, MaxInt)) + '" w:history="1">')
    else o.Add('<w:hyperlink r:id="' + Rel('hyperlink', lk, True) + '" w:history="1">');
    while i < j do begin WriteRun(P.Runs[i], o); Inc(i); end;
    o.Add('</w:hyperlink>');
  end;
end;

procedure TWriter.WriteOne(d: TRichDoc; i: Integer; o: TOut);
var
  P: TPara;
  st: TParaStyle;
  dp: TParaProps;
  numPr, inner: string;
  nid, lvl: Integer;
  fresh: Boolean;
begin
  P := d.ParaAt(i);
  st := d.ParaStyle(i);
  dp := P.Direct;
  Exclude(dp.Has, pfList);
  dp.Has := dp.Has - [pfListFmt, pfListStart];
  numPr := '';
  if (st.ListKind <> lkNone) and not FInStory then
  begin
    fresh := (FLastNum = 0) or (st.ListStart > 0) or (st.ListKind <> FLastKind);
    if (st.ListStart = -1) and (st.ListKind = lkNumber) and (FLastNumbered > 0) then
    begin
      nid := FLastNumbered;
      fresh := False;
    end
    else
      nid := NumFor(st.ListKind, st.ListFormat, st.ListBullet, Max(0, st.ListStart), fresh);
    FLastNum := nid;
    FLastKind := st.ListKind;
    if st.ListKind = lkNumber then FLastNumbered := nid;
    lvl := Min(8, Max(0, st.ListLevel));
    numPr := '<w:numPr><w:ilvl w:val="' + IntToStr(lvl) + '"/><w:numId w:val="' + IntToStr(nid) + '"/></w:numPr>';
  end
  else
  begin
    FLastNum := 0;
  end;
  inner := '<w:pStyle w:val="' + StyleId(P.StyleName) + '"/>' + PPrInner(dp, numPr, 0);
  { the paragraph before a new section holds the properties of the section that ends with it }
  if (not FInStory) and (P.Cell.Table = 0) and (i + 1 < d.ParaCount) and (d.ParaStyle(i + 1).SectCols > 0) then
    inner := inner + SectPr(FHdrIds, FCurCols);
  if (not FInStory) and (i + 1 < d.ParaCount) and (d.ParaStyle(i + 1).SectCols > 0) then FCurCols := d.ParaStyle(i + 1).SectCols;
  o.Add('<w:p><w:pPr>' + inner + '</w:pPr>');
  if (pfColBreak in dp.Has) and dp.V.ColBreak and not FInStory then o.Add('<w:r><w:br w:type="column"/></w:r>');
  if (P.Bookmark <> '') and not FInStory then
  begin
    Inc(FBm);
    o.Add('<w:bookmarkStart w:id="' + IntToStr(FBm) + '" w:name="' + BmName(P.Bookmark) + '"/>');
    WriteRuns(d, P, o);
    o.Add('<w:bookmarkEnd w:id="' + IntToStr(FBm) + '"/>');
  end
  else WriteRuns(d, P, o);
  o.Add('</w:p>'#10);
end;

procedure TWriter.WriteTable(d: TRichDoc; First, Last: Integer; o: TOut);
var
  tp: TTableProps;
  i, r, c, nrows, ncols, total, cspan, cw: Integer;
  P: TPara;
begin
  tp := d.TableProps(First);
  nrows := 0;
  ncols := 0;
  for i := First to Last do
  begin
    P := d.ParaAt(i);
    if P.Cell.Row + 1 > nrows then nrows := P.Cell.Row + 1;
    if P.Cell.Col + 1 > ncols then ncols := P.Cell.Col + 1;
  end;
  total := 0;
  for c := 0 to High(tp.Cols) do Inc(total, tp.Cols[c]);
  o.Add('<w:tbl><w:tblPr><w:tblW w:w="' + IntToStr(total) + '" w:type="dxa"/>');
  if tp.Borders then
    o.Add('<w:tblBorders><w:top w:val="single" w:sz="4" w:space="0" w:color="000000"/><w:left w:val="single" w:sz="4" w:space="0" w:color="000000"/>' +
      '<w:bottom w:val="single" w:sz="4" w:space="0" w:color="000000"/><w:right w:val="single" w:sz="4" w:space="0" w:color="000000"/>' +
      '<w:insideH w:val="single" w:sz="4" w:space="0" w:color="000000"/><w:insideV w:val="single" w:sz="4" w:space="0" w:color="000000"/></w:tblBorders>');
  o.Add('<w:tblLayout w:type="fixed"/></w:tblPr><w:tblGrid>');
  for c := 0 to ncols - 1 do
    if c <= High(tp.Cols) then o.Add('<w:gridCol w:w="' + IntToStr(tp.Cols[c]) + '"/>') else o.Add('<w:gridCol w:w="1000"/>');
  o.Add('</w:tblGrid>'#10);
  for r := 0 to nrows - 1 do
  begin
    o.Add('<w:tr>');
    if r < tp.HeaderRows then o.Add('<w:trPr><w:tblHeader/></w:trPr>');
    c := 0;
    while c < ncols do
    begin
      cspan := 1;
      for i := First to Last do
        if (d.ParaAt(i).Cell.Row = r) and (d.ParaAt(i).Cell.Col = c) then begin cspan := Max(1, d.ParaAt(i).Cell.Span); Break; end;
      if c + cspan > ncols then cspan := ncols - c;
      cw := 0;
      for i := c to c + cspan - 1 do
        if i <= High(tp.Cols) then Inc(cw, tp.Cols[i]) else Inc(cw, 1000);
      o.Add('<w:tc><w:tcPr>');
      o.Add('<w:tcW w:w="' + IntToStr(cw) + '" w:type="dxa"/>');
      if cspan > 1 then o.Add('<w:gridSpan w:val="' + IntToStr(cspan) + '"/>');
      o.Add('</w:tcPr>');
      FCellW := cw;
      for i := First to Last do
      begin
        P := d.ParaAt(i);
        if (P.Cell.Row = r) and (P.Cell.Col = c) then WriteOne(d, i, o);
      end;
      FCellW := 0;
      o.Add('</w:tc>');
      Inc(c, cspan);
    end;
    o.Add('</w:tr>'#10);
  end;
  o.Add('</w:tbl>'#10);
end;

procedure TWriter.WriteParas(d: TRichDoc; o: TOut; AllowTables: Boolean);
var
  i, j, t: Integer;
begin
  i := 0;
  while i < d.ParaCount do
  begin
    t := d.ParaAt(i).Cell.Table;
    if (t > 0) and AllowTables then
    begin
      j := i;
      while (j + 1 < d.ParaCount) and (d.ParaAt(j + 1).Cell.Table = t) do Inc(j);
      WriteTable(d, i, j, o);
      FLastNum := 0;
      if j = d.ParaCount - 1 then o.Add('<w:p/>');
      i := j + 1;
    end
    else
    begin
      WriteOne(d, i, o);
      Inc(i);
    end;
  end;
end;

{ ---------------------------------------------------------------------- headers, footers, sections }

function Empty(d: TRichDoc): Boolean;
begin
  Result := (d = nil) or ((d.ParaCount <= 1) and (d.ParaLength(0) = 0));
end;

function TWriter.StoryPart(d: TRichDoc; Footer: Boolean): string;
var
  o: TOut;
  tag: string;
  saved: Boolean;
begin
  if Footer then tag := 'w:ftr' else tag := 'w:hdr';
  o := TOut.Create;
  saved := FInStory;
  FInStory := True;
  FLastNum := 0;
  try
    o.Add(XmlHead + '<' + tag + ' ' + NS + '>');
    WriteParas(d, o, False);
    o.Add('</' + tag + '>');
    SetString(Result, PChar(o.M.Memory), o.M.Size);
  finally
    FInStory := saved;
    o.Free;
  end;
end;

function TWriter.SectPr(const hdrIds: array of string; Cols: Integer): string;
var
  pg: TPageSetup;
  i: Integer;
  tags: array[0..5] of string;
  types: array[0..5] of string;
begin
  pg := FDoc.PageSetup;
  tags[0] := 'headerReference'; types[0] := 'default';
  tags[1] := 'headerReference'; types[1] := 'first';
  tags[2] := 'headerReference'; types[2] := 'even';
  tags[3] := 'footerReference'; types[3] := 'default';
  tags[4] := 'footerReference'; types[4] := 'first';
  tags[5] := 'footerReference'; types[5] := 'even';
  Result := '<w:sectPr>';
  for i := 0 to 5 do
    if hdrIds[i] <> '' then Result := Result + '<w:' + tags[i] + ' w:type="' + types[i] + '" r:id="' + hdrIds[i] + '"/>';
  Result := Result + '<w:pgSz w:w="' + IntToStr(pg.Width) + '" w:h="' + IntToStr(pg.Height) + '"';
  if pg.Width > pg.Height then Result := Result + ' w:orient="landscape"';
  Result := Result + '/><w:pgMar w:top="' + IntToStr(pg.MarginTop) + '" w:right="' + IntToStr(pg.MarginRight) + '" w:bottom="' + IntToStr(pg.MarginBottom) +
    '" w:left="' + IntToStr(pg.MarginLeft) + '" w:header="' + IntToStr(pg.HeaderDistance) + '" w:footer="' + IntToStr(pg.FooterDistance) + '" w:gutter="0"/>';
  if Cols > 1 then Result := Result + '<w:cols w:num="' + IntToStr(Cols) + '" w:space="' + IntToStr(pg.ColumnGap) + '"/>';
  if pg.DifferentFirst then Result := Result + '<w:titlePg/>';
  Result := Result + '</w:sectPr>';
end;

procedure PutZip(z: TZipper; const Name, Content: string; Keep: TList);
var
  ms: TMemoryStream;
begin
  ms := TMemoryStream.Create;
  Keep.Add(ms);
  if Content <> '' then ms.WriteBuffer(Content[1], Length(Content));
  ms.Position := 0;
  z.Entries.AddFileEntry(ms, Name);
end;

procedure TWriter.Save(Doc: TRichDoc; const FileName: string);
var
  body: TOut;
  z: TZipper;
  keep: TList;
  docXml, relsXml, ct, settings, nx: string;
  hdr: array[0..5] of string;
  hd: array[0..5] of TRichDoc;
  parts: array[0..5] of string;
  i, n: Integer;
  pg: TPageSetup;
  im: TMemoryStream;
  stylesXml, numXml: string;
  names: array[0..5] of string;
begin
  FDoc := Doc;
  FNotes := nil;
  FCurCols := Max(1, Doc.PageSetup.Columns);
  if (Doc.ParaCount > 0) and (Doc.ParaStyle(0).SectCols > 0) then FCurCols := Doc.ParaStyle(0).SectCols;
  FNext := 0;
  FBm := 0;
  FDocPr := 0;
  FLastNum := 0;
  FLastNumbered := 0;
  FLastKind := lkNone;
  FInStory := False;
  pg := Doc.PageSetup;
  Rel('styles', 'styles.xml', False);
  Rel('numbering', 'numbering.xml', False);
  Rel('settings', 'settings.xml', False);
  { headers and footers that have content }
  hd[0] := Doc.Header; hd[1] := Doc.HeaderFirst; hd[2] := Doc.HeaderEven;
  hd[3] := Doc.Footer; hd[4] := Doc.FooterFirst; hd[5] := Doc.FooterEven;
  names[0] := 'header1.xml'; names[1] := 'header2.xml'; names[2] := 'header3.xml';
  names[3] := 'footer1.xml'; names[4] := 'footer2.xml'; names[5] := 'footer3.xml';
  for i := 0 to 5 do
  begin
    hdr[i] := '';
    parts[i] := '';
    if ((i = 1) or (i = 4)) and not pg.DifferentFirst then Continue;
    if ((i = 2) or (i = 5)) and not pg.OddEven then Continue;
    if Empty(hd[i]) then Continue;
    parts[i] := StoryPart(hd[i], i >= 3);
    if i < 3 then hdr[i] := Rel('header', names[i], False) else hdr[i] := Rel('footer', names[i], False);
  end;
  for i := 0 to 5 do FHdrIds[i] := hdr[i];
  body := TOut.Create;
  z := TZipper.Create;
  keep := TList.Create;
  try
    body.Add(XmlHead + '<w:document ' + NS + '><w:body>');
    WriteParas(Doc, body, True);
    body.Add(SectPr(hdr, FCurCols));
    body.Add('</w:body></w:document>');
    SetString(docXml, PChar(body.M.Memory), body.M.Size);
    stylesXml := Styles;
    numXml := Numbering;
    settings := XmlHead + '<w:settings ' + NS + '>';
    if pg.OddEven then settings := settings + '<w:evenAndOddHeaders/>';
    if Length(FNotes) > 0 then settings := settings + '<w:footnotePr><w:footnote w:id="-1"/><w:footnote w:id="0"/></w:footnotePr>';
    settings := settings + '</w:settings>';
    if Length(FNotes) > 0 then Rel('footnotes', 'footnotes.xml', False);
    relsXml := XmlHead + '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">';
    for i := 0 to High(FRels) do
    begin
      relsXml := relsXml + '<Relationship Id="' + FRels[i].Id + '" Type="' + RelNS + FRels[i].Typ + '" Target="' + EscA(FRels[i].Target) + '"';
      if FRels[i].External then relsXml := relsXml + ' TargetMode="External"';
      relsXml := relsXml + '/>';
    end;
    relsXml := relsXml + '</Relationships>';
    ct := XmlHead + '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">' +
      '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>' +
      '<Default Extension="xml" ContentType="application/xml"/><Default Extension="png" ContentType="image/png"/>' +
      '<Default Extension="jpg" ContentType="image/jpeg"/>' +
      '<Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>' +
      '<Override PartName="/word/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml"/>' +
      '<Override PartName="/word/numbering.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.numbering+xml"/>' +
      '<Override PartName="/word/settings.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.settings+xml"/>';
    for i := 0 to 5 do
      if parts[i] <> '' then
        if i < 3 then ct := ct + '<Override PartName="/word/' + names[i] + '" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.header+xml"/>'
        else ct := ct + '<Override PartName="/word/' + names[i] + '" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.footer+xml"/>';
    if Length(FNotes) > 0 then ct := ct + '<Override PartName="/word/footnotes.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.footnotes+xml"/>';
    ct := ct + '</Types>';
    PutZip(z, '[Content_Types].xml', ct, keep);
    PutZip(z, '_rels/.rels', XmlHead + '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">' +
      '<Relationship Id="rId1" Type="' + RelNS + 'officeDocument" Target="word/document.xml"/></Relationships>', keep);
    PutZip(z, 'word/document.xml', docXml, keep);
    PutZip(z, 'word/styles.xml', stylesXml, keep);
    PutZip(z, 'word/numbering.xml', numXml, keep);
    PutZip(z, 'word/settings.xml', settings, keep);
    if Length(FNotes) > 0 then
    begin
      nx := XmlHead + '<w:footnotes ' + NS + '><w:footnote w:type="separator" w:id="-1"><w:p><w:r><w:separator/></w:r></w:p></w:footnote>' +
        '<w:footnote w:type="continuationSeparator" w:id="0"><w:p><w:r><w:continuationSeparator/></w:r></w:p></w:footnote>';
      for i := 0 to High(FNotes) do
        nx := nx + '<w:footnote w:id="' + IntToStr(i + 1) + '"><w:p><w:r><w:rPr><w:vertAlign w:val="superscript"/></w:rPr><w:footnoteRef/></w:r>' +
          '<w:r><w:t xml:space="preserve"> ' + EscA(FNotes[i]) + '</w:t></w:r></w:p></w:footnote>';
      nx := nx + '</w:footnotes>';
      PutZip(z, 'word/footnotes.xml', nx, keep);
    end;
    PutZip(z, 'word/_rels/document.xml.rels', relsXml, keep);
    for i := 0 to 5 do
      if parts[i] <> '' then PutZip(z, 'word/' + names[i], parts[i], keep);
    for i := 0 to High(FImages) do
    begin
      im := TMemoryStream.Create;
      keep.Add(im);
      n := Length(Doc.ImageAt(FImages[i]).Data);
      if n > 0 then im.WriteBuffer(Doc.ImageAt(FImages[i]).Data[1], n);
      im.Position := 0;
      z.Entries.AddFileEntry(im, 'word/' + ImageName(FImages[i], Doc.ImageAt(FImages[i]).Mime));
    end;
    if FileExists(FileName) then DeleteFile(FileName);
    z.SaveToFile(FileName);
  finally
    for i := 0 to keep.Count - 1 do TObject(keep[i]).Free;
    keep.Free;
    z.Free;
    body.Free;
  end;
end;

procedure SaveDocx(Doc: TRichDoc; const FileName: string);
var
  w: TWriter;
begin
  w := TWriter.Create;
  try
    w.Save(Doc, FileName);
  finally
    w.Free;
  end;
end;

end.
