unit uPdf;
{$mode objfpc}{$H+}
{ PDF export. The document is laid out with uLayout, measured with the real TrueType fonts it will be written with
  (so the lines break in the PDF where the layout broke them), and each page is drawn with fcl-pdf: text with the
  fonts embedded as subsets, underline and strike-through, colours, the header and footer with their page numbers.

  Fonts are found by name and bold/italic among the TrueType fonts installed on the system. A family or style that is
  not installed is replaced by the nearest thing that is (the regular face of the family, then a list of common
  families, then any font at all), so an export always works, though it may not look exactly like the screen. }

interface

uses SysUtils, Classes, uRich, uLayout;

type
  EPdfError = class(Exception);

{ write Doc to FileName as PDF }
procedure ExportPdf(Doc: TRichDoc; const FileName: string);

type
  { the document laid out with the fonts a PDF would use, for drawing it some other way (printing straight to a Windows
    printer): the pages are the same as in the PDF }
  TPrintLayout = class
  private
    FFonts: TObject;
    FMeas: TTextMeasurer;
    FLay: TLayout;
  public
    constructor Create(Doc: TRichDoc);
    destructor Destroy; override;
    property Layout: TLayout read FLay;
    { size in points the text is set in (whole points) }
    function Points(const a: TCharAttrs): Integer;
    procedure Metrics(const a: TCharAttrs; out Asc, Desc: Integer);   { layout pixels }
  end;

implementation

uses StrUtils, fppdf, fpttf, FPImage, FPReadPNG, FPReadJPEG;

const
  PxToPt = 0.75;          { layout pixels are 1/96 inch, PDF points are 1/72 inch }
  Fallbacks: array[0..6] of string = ('Liberation Serif', 'DejaVu Serif', 'Times New Roman', 'Liberation Sans',
    'DejaVu Sans', 'Arial', 'FreeSerif');

var
  CacheReady: Boolean = False;

{ fcl-pdf of FPC 3.2 takes whole point sizes, so that is what the layout measures with too (10.5 pt becomes 11 pt) }
function PdfPoints(const a: TCharAttrs): Integer;
begin
  Result := (a.SizeHalfPt + 1) div 2;
  if Result < 1 then Result := 1;
end;

procedure EnsureFontCache;
begin
  if CacheReady then Exit;
  gTTFontCache.DPI := 96;                 { widths come out in layout pixels }
  gTTFontCache.ReadStandardFonts;
  gTTFontCache.BuildFontCache;
  CacheReady := True;
end;

type
  { finds a font file for a name and style, and measures with it }
  TPdfFonts = class
  private
    FItems: TStringList;      { key -> TFPFontCacheItem }
  public
    constructor Create;
    destructor Destroy; override;
    function Find(const Name: string; Bold, Italic: Boolean): TFPFontCacheItem;
  end;

  TPdfMeasurer = class(TTextMeasurer)
  private
    FFonts: TPdfFonts;
  public
    constructor Create(AFonts: TPdfFonts);
    function Width(const a: TCharAttrs; const s: UnicodeString): Integer; override;
    procedure Metrics(const a: TCharAttrs; out Asc, Desc: Integer); override;
  end;

constructor TPdfFonts.Create;
begin
  inherited Create;
  FItems := TStringList.Create;
  FItems.CaseSensitive := False;
  FItems.Sorted := True;
end;

destructor TPdfFonts.Destroy;
begin
  FItems.Free;
  inherited Destroy;
end;

function TPdfFonts.Find(const Name: string; Bold, Italic: Boolean): TFPFontCacheItem;
var
  key: string;
  i, k: Integer;
  fam: string;
begin
  key := Format('%s|%d|%d', [Name, Ord(Bold), Ord(Italic)]);
  k := FItems.IndexOf(key);
  if k >= 0 then Exit(TFPFontCacheItem(FItems.Objects[k]));
  EnsureFontCache;
  Result := gTTFontCache.Find(Name, Bold, Italic);
  if Result = nil then Result := gTTFontCache.Find(Name, False, False);     { the style is not installed }
  i := 0;
  while (Result = nil) and (i <= High(Fallbacks)) do
  begin
    fam := Fallbacks[i];
    Result := gTTFontCache.Find(fam, Bold, Italic);
    if Result = nil then Result := gTTFontCache.Find(fam, False, False);
    Inc(i);
  end;
  if (Result = nil) and (gTTFontCache.Count > 0) then Result := gTTFontCache.Items[0];
  if Result = nil then raise EPdfError.Create('No TrueType fonts were found on this system');
  FItems.AddObject(key, Result);
end;

constructor TPdfMeasurer.Create(AFonts: TPdfFonts);
begin
  inherited Create;
  FFonts := AFonts;
end;

function TPdfMeasurer.Width(const a: TCharAttrs; const s: UnicodeString): Integer;
begin
  if s = '' then Exit(0);
  Result := Round(FFonts.Find(a.FontName, ffBold in a.Flags, ffItalic in a.Flags).TextWidth(UTF8Encode(s), PdfPoints(a)));
end;

procedure TPdfMeasurer.Metrics(const a: TCharAttrs; out Asc, Desc: Integer);
var
  it: TFPFontCacheItem;
  upm: Integer;
  px: Double;
begin
  it := FFonts.Find(a.FontName, ffBold in a.Flags, ffItalic in a.Flags);
  upm := it.FontData.Head.UnitsPerEm;
  if upm <= 0 then upm := 1000;
  px := PdfPoints(a) * 96 / 72;
  Asc := Round(it.FontData.Ascender * px / upm);
  { the font's ascent and descent plus the usual leading, which makes the lines as far apart as on screen }
  Desc := Round(Abs(it.FontData.Descender) * px / upm + 0.1 * px);
  if Asc < 1 then Asc := 1;
end;

type
  TPageWriter = class
  private
    FPdf: TPDFDocument;
    FFonts: TPdfFonts;
    FPage: TPDFPage;
    FDoc: TRichDoc;
    FTargets: TStringList;           { bookmark name -> 'page:y' (page 0-based, y in points from the page bottom) }
    FImgIdx: array of Integer;       { the PDF picture number of each picture of the document, -1 = not added yet }
    function PdfImage(Id: Integer): Integer;
    function FontIndex(const a: TCharAttrs): Integer;
  public
    constructor Create(APdf: TPDFDocument; AFonts: TPdfFonts; ADoc: TRichDoc);
    property Targets: TStringList read FTargets write FTargets;
    procedure Begin_(Width, Height: Integer);
    procedure Lines(const Arr: TLineArray; ox, oy: Integer);
    procedure Rule(x, y, w: Integer);
    procedure Box(const B: TBox);
    procedure FloatPic(const F: TFloatBox);
  end;

{ the address stands in for a jump to 'page:y' until the file is written; its length is fixed so the file can be patched in place }
const
  GotoTag = 'mkwrite-goto:';
  GotoLen = 64;

function GotoPlaceholder(const Dest: string): string;
begin
  Result := GotoTag + Dest + ':';
  while Length(Result) < GotoLen do Result := Result + '~';
end;

function TPageWriter.PdfImage(Id: Integer): Integer;
var
  ms: TMemoryStream;
  im: TDocImage;
begin
  Result := -1;
  if (Id < 1) or (Id > Length(FImgIdx)) then Exit;
  if FImgIdx[Id - 1] >= 0 then Exit(FImgIdx[Id - 1]);
  im := FDoc.ImageAt(Id);
  ms := TMemoryStream.Create;
  try
    ms.WriteBuffer(im.Data[1], Length(im.Data));
    ms.Position := 0;
    try
      if im.Mime = 'image/png' then Result := FPdf.Images.AddFromStream(ms, TFPReaderPNG, False)
      else Result := FPdf.Images.AddFromStream(ms, TFPReaderJPEG, False);
    except
      Result := -1;      { a picture that cannot be read is left out }
    end;
  finally
    ms.Free;
  end;
  FImgIdx[Id - 1] := Result;
end;

constructor TPageWriter.Create(APdf: TPDFDocument; AFonts: TPdfFonts; ADoc: TRichDoc);
var
  k: Integer;
begin
  inherited Create;
  FDoc := ADoc;
  SetLength(FImgIdx, ADoc.ImageCount);
  for k := 0 to High(FImgIdx) do FImgIdx[k] := -1;
  FPdf := APdf;
  FFonts := AFonts;
end;

function TPageWriter.FontIndex(const a: TCharAttrs): Integer;
var
  it: TFPFontCacheItem;
begin
  it := FFonts.Find(a.FontName, ffBold in a.Flags, ffItalic in a.Flags);
  Result := FPdf.AddFont(it.FileName, it.PostScriptName);
end;

procedure TPageWriter.Begin_(Width, Height: Integer);
var
  pp: TPDFPaper;
begin
  FPage := FPdf.Pages.AddPage;
  pp.W := Round(Width * PxToPt);
  pp.H := Round(Height * PxToPt);
  FillChar(pp.Printable, SizeOf(pp.Printable), 0);
  FPage.Paper := pp;
  FPage.UnitOfMeasure := uomPixels;      { fcl-pdf's "pixels" are points }
  FPdf.Sections[0].AddPage(FPage);
end;

procedure TPageWriter.Box(const B: TBox);
var
  x1, y1, x2, y2: Single;
begin
  x1 := B.X * PxToPt;
  y1 := B.Y * PxToPt;
  x2 := (B.X + B.W) * PxToPt;
  y2 := (B.Y + B.H) * PxToPt;
  if B.Shade <> 0 then
  begin
    FPage.SetColor(B.Shade and $FFFFFF, False);
    FPage.DrawRect(x1, y2, x2 - x1, y2 - y1, 0, True, False);
  end;
  if B.Border then FPage.SetColor($202020, True) else Exit;
  FPage.DrawLine(x1, y1, x2, y1, 0.5);
  FPage.DrawLine(x2, y1, x2, y2, 0.5);
  FPage.DrawLine(x2, y2, x1, y2, 0.5);
  FPage.DrawLine(x1, y2, x1, y1, 0.5);
end;

procedure TPageWriter.Rule(x, y, w: Integer);
begin
  FPage.SetColor($5A5A5A, True);
  FPage.DrawLine(x * PxToPt, y * PxToPt, (x + w) * PxToPt, y * PxToPt, 0.5);
end;

procedure TPageWriter.Lines(const Arr: TLineArray; ox, oy: Integer);
var
  i, n, k: Integer;
  s: TSeg;
begin
  for i := 0 to High(Arr) do
  begin
    if Arr[i].Shade <> 0 then
    begin
      FPage.SetColor(Arr[i].Shade and $FFFFFF, False);
      FPage.DrawRect((ox + Arr[i].BdL) * PxToPt, (oy + Arr[i].Y + Arr[i].H) * PxToPt, (Arr[i].BdR - Arr[i].BdL) * PxToPt, Arr[i].H * PxToPt,
        0, True, False);
    end;
    if Arr[i].Bd <> [] then
    begin
      FPage.SetColor(Arr[i].BdColor and $FFFFFF, True);
      if bsTop in Arr[i].Bd then FPage.DrawLine((ox + Arr[i].BdL) * PxToPt, (oy + Arr[i].Y) * PxToPt, (ox + Arr[i].BdR) * PxToPt, (oy + Arr[i].Y) * PxToPt, 0.75);
      if bsBottom in Arr[i].Bd then FPage.DrawLine((ox + Arr[i].BdL) * PxToPt, (oy + Arr[i].Y + Arr[i].H) * PxToPt, (ox + Arr[i].BdR) * PxToPt, (oy + Arr[i].Y + Arr[i].H) * PxToPt, 0.75);
      if bsLeft in Arr[i].Bd then FPage.DrawLine((ox + Arr[i].BdL) * PxToPt, (oy + Arr[i].Y) * PxToPt, (ox + Arr[i].BdL) * PxToPt, (oy + Arr[i].Y + Arr[i].H) * PxToPt, 0.75);
      if bsRight in Arr[i].Bd then FPage.DrawLine((ox + Arr[i].BdR) * PxToPt, (oy + Arr[i].Y) * PxToPt, (ox + Arr[i].BdR) * PxToPt, (oy + Arr[i].Y + Arr[i].H) * PxToPt, 0.75);
    end;
    if Arr[i].Marker <> '' then
    begin
      FPage.SetFont(FontIndex(Arr[i].MarkerAttrs), PdfPoints(Arr[i].MarkerAttrs));
      FPage.SetColor(Arr[i].MarkerAttrs.Color and $FFFFFF, False);
      FPage.WriteText((ox + Arr[i].MarkerX) * PxToPt, (oy + Arr[i].Y + Arr[i].Asc) * PxToPt, UTF8Encode(Arr[i].Marker));
    end;
    for n := 0 to High(Arr[i].Segs) do
    begin
      s := Arr[i].Segs[n];
      if s.Image <> 0 then
      begin
        k := PdfImage(s.Image);
        if k >= 0 then
          FPage.DrawImage((ox + Arr[i].X0 + s.X) * PxToPt, (oy + Arr[i].Y + Arr[i].Asc) * PxToPt, s.W * PxToPt, s.ImgH * PxToPt, k);
        Continue;
      end;
      if s.IsTab and (s.Leader <> '') then
      begin
        FPage.SetFont(FontIndex(s.Attrs), PdfPoints(s.Attrs));
        FPage.SetColor(s.Attrs.Color and $FFFFFF, False);
        FPage.WriteText((ox + Arr[i].X0 + s.X + s.LeaderX) * PxToPt, (oy + Arr[i].Y + Arr[i].Asc) * PxToPt, UTF8Encode(s.Leader), 0, False, False);
        Continue;
      end;
      if (s.Text = '') or s.IsTab then Continue;
      if (s.Attrs.Highlight <> 0) and (s.W > 0) then
      begin
        { a highlight is a wide line the height of the text line }
        FPage.SetColor(s.Attrs.Highlight and $FFFFFF, True);
        FPage.DrawLine((ox + Arr[i].X0 + s.X) * PxToPt, (oy + Arr[i].Y + Arr[i].H / 2) * PxToPt,
          (ox + Arr[i].X0 + s.X + s.W) * PxToPt, (oy + Arr[i].Y + Arr[i].H / 2) * PxToPt, Arr[i].H * PxToPt);
      end;
      FPage.SetFont(FontIndex(s.Attrs), PdfPoints(s.Attrs));
      FPage.SetColor(s.Attrs.Color and $FFFFFF, False);
      FPage.WriteText((ox + Arr[i].X0 + s.X) * PxToPt, (oy + Arr[i].Y + Arr[i].Asc - s.Attrs.Rise) * PxToPt, UTF8Encode(s.Text),
        0, ffUnderline in s.Attrs.Flags, ffStrike in s.Attrs.Flags);
      { a clickable area over the whole line height of the text }
      if (s.Link <> '') and (s.Link[1] = '#') then
      begin
        { a link to a bookmark: a placeholder address that ExportPdf turns into a jump once the file is written }
        if (FTargets <> nil) and (FTargets.IndexOfName(Copy(s.Link, 2, MaxInt)) >= 0) then
          FPage.AddExternalLink((ox + Arr[i].X0 + s.X) * PxToPt, (oy + Arr[i].Y + Arr[i].H) * PxToPt, s.W * PxToPt, Arr[i].H * PxToPt,
            GotoPlaceholder(FTargets.Values[Copy(s.Link, 2, MaxInt)]), False);
      end
      else if s.Link <> '' then
        FPage.AddExternalLink((ox + Arr[i].X0 + s.X) * PxToPt, (oy + Arr[i].Y + Arr[i].H) * PxToPt, s.W * PxToPt, Arr[i].H * PxToPt, s.Link, False);
    end;
  end;
end;

{ replace each placeholder action by /S /GoTo /D [page /XYZ 0 y null], padded with spaces to the same length }
procedure PatchGotos(ms: TMemoryStream);
var
  s, act, rep, tail, pgs, ys, obj: string;
  pages: array of Integer;
  i, j, k, a, b, num, pg: Integer;
begin
  if ms.Size = 0 then Exit;
  SetLength(s, ms.Size);
  Move(PChar(ms.Memory)^, s[1], ms.Size);
  if Pos(GotoTag, s) = 0 then Exit;
  { the object numbers of the pages, in the order of the file }
  pages := nil;
  i := 1;
  repeat
    j := PosEx(' 0 obj', s, i);
    if j = 0 then Break;
    k := j - 1;
    while (k > 0) and (s[k] in ['0'..'9']) do Dec(k);
    num := StrToIntDef(Copy(s, k + 1, j - k - 1), 0);
    b := PosEx('endobj', s, j);
    if b = 0 then b := Length(s);
    obj := Copy(s, j, b - j);
    if (Pos('/Type /Page', obj) > 0) and (Pos('/Type /Pages', obj) = 0) then
    begin
      SetLength(pages, Length(pages) + 1);
      pages[High(pages)] := num;
    end;
    i := b + 6;
  until i > Length(s);
  if pages = nil then Exit;
  i := 1;
  repeat
    a := PosEx('/URI (' + GotoTag, s, i);
    if a = 0 then Break;
    b := PosEx(')', s, a);
    k := a;
    while (k > 1) and (Copy(s, k, 7) <> '/S /URI') do Dec(k);
    tail := Copy(s, a + 6 + Length(GotoTag), b - a - 6 - Length(GotoTag));
    pgs := Copy(tail, 1, Pos(':', tail) - 1);
    Delete(tail, 1, Pos(':', tail));
    ys := Copy(tail, 1, Pos(':', tail) - 1);
    pg := StrToIntDef(pgs, 0);
    if pg > High(pages) then pg := High(pages);
    act := Copy(s, k, b - k + 1);
    rep := '/S /GoTo /D [' + IntToStr(pages[pg]) + ' 0 R /XYZ 0 ' + ys + ' null]';
    if Length(rep) <= Length(act) then
    begin
      while Length(rep) < Length(act) do rep := rep + ' ';
      Move(rep[1], s[k], Length(rep));
    end;
    i := b + 1;
  until False;
  Move(s[1], PChar(ms.Memory)^, Length(s));
end;

procedure TPageWriter.FloatPic(const F: TFloatBox);
var
  k: Integer;
begin
  k := PdfImage(F.Image);
  if k >= 0 then FPage.DrawImage(F.X * PxToPt, (F.Y + F.H) * PxToPt, F.W * PxToPt, F.H * PxToPt, k);
end;

constructor TPrintLayout.Create(Doc: TRichDoc);
begin
  inherited Create;
  FFonts := TPdfFonts.Create;
  FMeas := TPdfMeasurer.Create(TPdfFonts(FFonts));
  FLay := TLayout.Create(Doc, FMeas);
  FLay.Run;
end;

destructor TPrintLayout.Destroy;
begin
  FLay.Free;
  FMeas.Free;
  FFonts.Free;
  inherited Destroy;
end;

function TPrintLayout.Points(const a: TCharAttrs): Integer;
begin
  Result := PdfPoints(a);
end;

procedure TPrintLayout.Metrics(const a: TCharAttrs; out Asc, Desc: Integer);
begin
  FMeas.Metrics(a, Asc, Desc);
end;

procedure ExportPdf(Doc: TRichDoc; const FileName: string);
var
  Pdf: TPDFDocument;
  Fonts: TPdfFonts;
  Meas: TPdfMeasurer;
  Lay: TLayout;
  W: TPageWriter;
  pg, i, h: Integer;
  PageLines, ls: TLineArray;
  ps: TPageSetup;
  fs: TFileStream;
  ms: TMemoryStream;
  targets: TStringList;
  bm: TNameList;
  ln: Integer;
begin
  targets := TStringList.Create;
  Pdf := TPDFDocument.Create(nil);
  Fonts := TPdfFonts.Create;
  Meas := TPdfMeasurer.Create(Fonts);
  Lay := TLayout.Create(Doc, Meas);
  W := TPageWriter.Create(Pdf, Fonts, Doc);
  try
    Lay.Run;
    { where each bookmark is: the page and height of the first line of its paragraph }
    bm := Doc.BookmarkNames;
    for i := 0 to High(bm) do
      for ln := 0 to High(Lay.Lines) do
        if Lay.Lines[ln].Para = Doc.FindBookmark(bm[i]) then
        begin
          targets.Values[bm[i]] := IntToStr(Lay.Lines[ln].Page) + ':' + IntToStr(Round((Lay.PageH - Lay.Lines[ln].Y) * PxToPt));
          Break;
        end;
    W.Targets := targets;
    ps := Doc.PageSetup;
    Pdf.Options := [poPageOriginAtTop, poCompressText, poCompressFonts, poSubsetFont];
    Pdf.Infos.Producer := 'mkwrite';
    Pdf.Infos.CreationDate := Now;
    Pdf.StartDocument;
    Pdf.Sections.AddSection;
    for pg := 0 to Lay.PageCount - 1 do
    begin
      W.Begin_(Lay.PageW, Lay.PageH);
      PageLines := nil;
      for i := 0 to High(Lay.Lines) do
        if Lay.Lines[i].Page = pg then
        begin
          SetLength(PageLines, Length(PageLines) + 1);
          PageLines[High(PageLines)] := Lay.Lines[i];
        end;
      for i := 0 to High(Lay.Boxes) do
        if Lay.Boxes[i].Page = pg then W.Box(Lay.Boxes[i]);
      for i := 0 to High(Lay.Floats) do
        if Lay.Floats[i].Page = pg then W.FloatPic(Lay.Floats[i]);
      W.Lines(PageLines, 0, 0);
      if Doc.HeaderFor(pg + 1) <> nil then
      begin
        Lay.HeaderLines(pg + 1, Lay.PageCount, ls, h);
        W.Lines(ls, Lay.MarginL, TwipsToPx(ps.HeaderDistance));
      end;
      if Doc.FooterFor(pg + 1) <> nil then
      begin
        Lay.FooterLines(pg + 1, Lay.PageCount, ls, h);
        W.Lines(ls, Lay.MarginL, Lay.PageH - TwipsToPx(ps.FooterDistance) - h);
      end;
      if (pg <= High(Lay.NoteSep)) and (Lay.NoteSep[pg] > 0) then
      begin
        W.Rule(Lay.MarginL, Lay.NoteSep[pg], (Lay.PageW - Lay.MarginL - Lay.MarginR) div 3);
        for i := 0 to High(Lay.Notes) do
          if Lay.Notes[i].Page = pg then W.Lines(Lay.Notes[i].Lines, Lay.MarginL, Lay.Notes[i].Top);
      end;
    end;
    ms := TMemoryStream.Create;
    try
      Pdf.SaveToStream(ms);
      PatchGotos(ms);
      fs := TFileStream.Create(FileName, fmCreate);
      try
        ms.Position := 0;
        fs.CopyFrom(ms, ms.Size);
      finally
        fs.Free;
      end;
    finally
      ms.Free;
    end;
  finally
    targets.Free;
    W.Free;
    Lay.Free;
    Meas.Free;
    Fonts.Free;
    Pdf.Free;
  end;
end;

end.
