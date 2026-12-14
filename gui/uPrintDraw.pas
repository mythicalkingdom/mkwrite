unit uPrintDraw;
{$mode objfpc}{$H+}
{ Draws one page of a document on a canvas of any resolution: a printer's (Windows), or a bitmap's. The page is the one the
  PDF export would make (same layout, same fonts); text is drawn with the system's fonts of those names. }

interface

uses
  Classes, SysUtils, Graphics, Math, BGRABitmap, BGRABitmapTypes, uRich, uLayout, uPdf;

{ ScaleX and ScaleY are canvas pixels per layout pixel (1/96 inch): dpi / 96. OffX and OffY are what the canvas leaves
  of the paper at its top left (a printer cannot print right to the edge), in canvas pixels. }
procedure DrawPage(Doc: TRichDoc; PL: TPrintLayout; Page: Integer; C: TCanvas; ScaleX, ScaleY: Double; OffX, OffY: Integer);

implementation

procedure DrawPage(Doc: TRichDoc; PL: TPrintLayout; Page: Integer; C: TCanvas; ScaleX, ScaleY: Double; OffX, OffY: Integer);
var
  Lay: TLayout;
  ps: TPageSetup;
  pics: array of TBGRABitmap;

  function X_(v: Integer): Integer;
  begin
    Result := Round(v * ScaleX) - OffX;
  end;

  function Y_(v: Integer): Integer;
  begin
    Result := Round(v * ScaleY) - OffY;
  end;

  procedure Picture(Id, x, y, w, h: Integer);
  var
    ms: TMemoryStream;
    im: TDocImage;
    r: TBGRABitmap;
  begin
    if (Id < 1) or (Id > Doc.ImageCount) then Exit;
    if Length(pics) < Id then SetLength(pics, Id);
    if pics[Id - 1] = nil then
    begin
      im := Doc.ImageAt(Id);
      ms := TMemoryStream.Create;
      try
        ms.WriteBuffer(im.Data[1], Length(im.Data));
        ms.Position := 0;
        try
          pics[Id - 1] := TBGRABitmap.Create(ms);
        except
          pics[Id - 1] := nil;
        end;
      finally
        ms.Free;
      end;
    end;
    if pics[Id - 1] = nil then Exit;
    w := Max(1, w);
    h := Max(1, h);
    r := pics[Id - 1].Resample(w, h, rmFineResample) as TBGRABitmap;
    try
      r.Draw(C, x, y, False);
    finally
      r.Free;
    end;
  end;

  procedure SetText(const a: TCharAttrs);
  var
    st: TFontStyles;
    pt: Integer;
  begin
    C.Font.Name := a.FontName;
    st := [];
    if ffBold in a.Flags then Include(st, fsBold);
    if ffItalic in a.Flags then Include(st, fsItalic);
    if ffUnderline in a.Flags then Include(st, fsUnderline);
    if ffStrike in a.Flags then Include(st, fsStrikeOut);
    C.Font.Style := st;
    pt := PL.Points(a);
    C.Font.Height := -Max(1, Round(pt * ScaleY * 96 / 72));
    C.Font.Color := RGBToColor((a.Color shr 16) and $FF, (a.Color shr 8) and $FF, a.Color and $FF);
    C.Brush.Style := bsClear;
  end;

  { text whose baseline is at layout height By }
  procedure Text(const a: TCharAttrs; Bx, By: Integer; const S: UnicodeString);
  var
    asc, dsc: Integer;
  begin
    if S = '' then Exit;
    SetText(a);
    PL.Metrics(a, asc, dsc);
    C.TextOut(X_(Bx), Y_(By - asc - a.Rise), UTF8Encode(S));
  end;

  procedure Lines(const Arr: TLineArray; ox, oy: Integer);
  var
    i, n: Integer;
    s: TSeg;
  begin
    for i := 0 to High(Arr) do
    begin
      if Arr[i].Shade <> 0 then
      begin
        C.Brush.Style := bsSolid;
        C.Brush.Color := RGBToColor((Arr[i].Shade shr 16) and $FF, (Arr[i].Shade shr 8) and $FF, Arr[i].Shade and $FF);
        C.FillRect(X_(ox + Arr[i].BdL), Y_(oy + Arr[i].Y), X_(ox + Arr[i].BdR), Y_(oy + Arr[i].Y + Arr[i].H));
        C.Brush.Style := bsClear;
      end;
      if Arr[i].Bd <> [] then
      begin
        C.Pen.Color := RGBToColor((Arr[i].BdColor shr 16) and $FF, (Arr[i].BdColor shr 8) and $FF, Arr[i].BdColor and $FF);
        if bsTop in Arr[i].Bd then begin C.MoveTo(X_(ox + Arr[i].BdL), Y_(oy + Arr[i].Y)); C.LineTo(X_(ox + Arr[i].BdR), Y_(oy + Arr[i].Y)); end;
        if bsBottom in Arr[i].Bd then begin C.MoveTo(X_(ox + Arr[i].BdL), Y_(oy + Arr[i].Y + Arr[i].H)); C.LineTo(X_(ox + Arr[i].BdR), Y_(oy + Arr[i].Y + Arr[i].H)); end;
        if bsLeft in Arr[i].Bd then begin C.MoveTo(X_(ox + Arr[i].BdL), Y_(oy + Arr[i].Y)); C.LineTo(X_(ox + Arr[i].BdL), Y_(oy + Arr[i].Y + Arr[i].H)); end;
        if bsRight in Arr[i].Bd then begin C.MoveTo(X_(ox + Arr[i].BdR), Y_(oy + Arr[i].Y)); C.LineTo(X_(ox + Arr[i].BdR), Y_(oy + Arr[i].Y + Arr[i].H)); end;
      end;
      if Arr[i].Marker <> '' then Text(Arr[i].MarkerAttrs, ox + Arr[i].MarkerX, oy + Arr[i].Y + Arr[i].Asc, Arr[i].Marker);
      for n := 0 to High(Arr[i].Segs) do
      begin
        s := Arr[i].Segs[n];
        if s.Image <> 0 then
        begin
          Picture(s.Image, X_(ox + Arr[i].X0 + s.X), Y_(oy + Arr[i].Y + Arr[i].Asc - s.ImgH),
            X_(ox + Arr[i].X0 + s.X + s.W) - X_(ox + Arr[i].X0 + s.X), Y_(oy + Arr[i].Y + Arr[i].Asc) - Y_(oy + Arr[i].Y + Arr[i].Asc - s.ImgH));
          Continue;
        end;
        if s.IsTab then
        begin
          if s.Leader <> '' then Text(s.Attrs, ox + Arr[i].X0 + s.X + s.LeaderX, oy + Arr[i].Y + Arr[i].Asc, s.Leader);
          Continue;
        end;
        if (s.Attrs.Highlight <> 0) and (s.W > 0) then
        begin
          C.Brush.Style := bsSolid;
          C.Brush.Color := RGBToColor((s.Attrs.Highlight shr 16) and $FF, (s.Attrs.Highlight shr 8) and $FF, s.Attrs.Highlight and $FF);
          C.FillRect(X_(ox + Arr[i].X0 + s.X), Y_(oy + Arr[i].Y), X_(ox + Arr[i].X0 + s.X + s.W), Y_(oy + Arr[i].Y + Arr[i].H));
          C.Brush.Style := bsClear;
        end;
        Text(s.Attrs, ox + Arr[i].X0 + s.X, oy + Arr[i].Y + Arr[i].Asc, s.Text);
      end;
    end;
  end;

var
  i, h: Integer;
  PageLines, ls: TLineArray;
  b: TBox;
  f: TFloatBox;
begin
  Lay := PL.Layout;
  ps := Doc.PageSetup;
  pics := nil;
  try
    C.Pen.Color := RGBToColor($20, $20, $20);
    C.Pen.Style := psSolid;
    C.Pen.Width := Max(1, Round(ScaleX * 0.7));
    for i := 0 to High(Lay.Boxes) do
      if (Lay.Boxes[i].Page = Page) and (Lay.Boxes[i].Shade <> 0) then
      begin
        b := Lay.Boxes[i];
        C.Brush.Style := bsSolid;
        C.Brush.Color := RGBToColor((b.Shade shr 16) and $FF, (b.Shade shr 8) and $FF, b.Shade and $FF);
        C.FillRect(X_(b.X), Y_(b.Y), X_(b.X + b.W), Y_(b.Y + b.H));
      end;
    for i := 0 to High(Lay.Boxes) do
      if (Lay.Boxes[i].Page = Page) and Lay.Boxes[i].Border then
      begin
        b := Lay.Boxes[i];
        C.Brush.Style := bsClear;
        C.Rectangle(X_(b.X), Y_(b.Y), X_(b.X + b.W), Y_(b.Y + b.H));
      end;
    for i := 0 to High(Lay.Floats) do
      if Lay.Floats[i].Page = Page then
      begin
        f := Lay.Floats[i];
        Picture(f.Image, X_(f.X), Y_(f.Y), X_(f.X + f.W) - X_(f.X), Y_(f.Y + f.H) - Y_(f.Y));
      end;
    PageLines := nil;
    for i := 0 to High(Lay.Lines) do
      if Lay.Lines[i].Page = Page then
      begin
        SetLength(PageLines, Length(PageLines) + 1);
        PageLines[High(PageLines)] := Lay.Lines[i];
      end;
    Lines(PageLines, 0, 0);
    if Doc.HeaderFor(Page + 1) <> nil then
    begin
      Lay.HeaderLines(Page + 1, Lay.PageCount, ls, h);
      Lines(ls, Lay.MarginL, TwipsToPx(ps.HeaderDistance));
    end;
    if Doc.FooterFor(Page + 1) <> nil then
    begin
      Lay.FooterLines(Page + 1, Lay.PageCount, ls, h);
      Lines(ls, Lay.MarginL, Lay.PageH - TwipsToPx(ps.FooterDistance) - h);
    end;
    if (Page <= High(Lay.NoteSep)) and (Lay.NoteSep[Page] > 0) then
    begin
      C.Pen.Color := RGBToColor(90, 90, 90);
      C.MoveTo(X_(Lay.MarginL), Y_(Lay.NoteSep[Page]));
      C.LineTo(X_(Lay.MarginL + (Lay.PageW - Lay.MarginL - Lay.MarginR) div 3), Y_(Lay.NoteSep[Page]));
      for i := 0 to High(Lay.Notes) do
        if Lay.Notes[i].Page = Page then Lines(Lay.Notes[i].Lines, Lay.MarginL, Lay.Notes[i].Top);
    end;
  finally
    for i := 0 to High(pics) do pics[i].Free;
  end;
end;

end.
