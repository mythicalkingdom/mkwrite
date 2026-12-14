unit uRuler;
{$mode objfpc}{$H+}
{ The ruler above the page: the margins, the indents of the paragraph (first line, left, right) and its tab stops.
  Drag the markers to change the indents; click on the ruler to add a tab stop of the kind shown at the left end (click
  that square to change the kind: left, center, right, decimal); drag a tab stop to move it, or off the ruler to remove
  it. The ruler only shows and asks: the owner applies what it reports and gives the new values back. }

interface

uses
  Classes, SysUtils, Graphics, Controls, Math, Types, LCLType, BGRABitmap, BGRABitmapTypes, BGRAVirtualScreen, uRich, uTheme;

type
  TRulerIndentsEvent = procedure(Sender: TObject; ALeft, AFirst, ARight: Integer) of object;
  TRulerTabsEvent = procedure(Sender: TObject; const Tabs: TTabArray) of object;

  TRulerDrag = (rdNone, rdFirst, rdLeft, rdRight, rdTab);

  TFlatRuler = class(TBGRAVirtualScreen)
  private
    FOrigin: Integer;                { screen x of the left edge of the text area }
    FPxPerTwip: Double;
    FPageL, FPageR: Integer;         { screen x of the page edges }
    FTextTw: Integer;                { width of the text area in twips }
    FLeft, FFirst, FRight: Integer;  { the paragraph's indents; First is relative to Left }
    FTabs: TTabArray;
    FActive, FShowIndents: Boolean;
    FKind: TTabAlign;                { the kind of tab a click adds }
    FDrag: TRulerDrag;
    FDragTab: Integer;
    FRemoving: Boolean;
    FOnIndents: TRulerIndentsEvent;
    FOnTabs: TRulerTabsEvent;
    function XOf(Tw: Integer): Integer;
    function TwOf(X: Integer): Integer;
    function Snap(Tw: Integer): Integer;
    procedure DoRedraw(Sender: TObject; B: TBGRABitmap);
    procedure DoDown(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
    procedure DoMove(Sender: TObject; Shift: TShiftState; X, Y: Integer);
    procedure DoUp(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
    function SelectorW: Integer;
    procedure DrawTab(B: TBGRABitmap; X, Y: Integer; Kind: TTabAlign; C: TBGRAPixel; Lead: TTabLeader = tlNone);
  public
    constructor Create(AOwner: TComponent); override;
    { where the text area is on the screen: Origin and the page edges in pixels, the scale, the text width in twips }
    procedure SetView(Origin: Integer; PxPerTwip: Double; PageL, PageR, TextTw: Integer);
    { the paragraph: Active false when there is none to show (a table cell); ShowIndents false for list items }
    procedure SetPara(Active, ShowIndents: Boolean; ALeft, AFirst, ARight: Integer; const Tabs: TTabArray);
    property OnIndents: TRulerIndentsEvent read FOnIndents write FOnIndents;
    property OnTabs: TRulerTabsEvent read FOnTabs write FOnTabs;
  end;

implementation

const
  TwPerInch = 1440;
  GridTw = 90;            { positions snap to a sixteenth of an inch }

constructor TFlatRuler.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  OnRedraw := @DoRedraw;
  OnMouseDown := @DoDown;
  OnMouseMove := @DoMove;
  OnMouseUp := @DoUp;
  FPxPerTwip := 96 / TwPerInch;
  FTextTw := 9360;
  FKind := taLeft;
  FDrag := rdNone;
end;

function TFlatRuler.SelectorW: Integer;
begin
  Result := S_(24);
end;

function TFlatRuler.XOf(Tw: Integer): Integer;
begin
  Result := FOrigin + Round(Tw * FPxPerTwip);
end;

function TFlatRuler.TwOf(X: Integer): Integer;
begin
  if FPxPerTwip <= 0 then Exit(0);
  Result := Round((X - FOrigin) / FPxPerTwip);
end;

function TFlatRuler.Snap(Tw: Integer): Integer;
begin
  Result := Round(Tw / GridTw) * GridTw;
end;

procedure TFlatRuler.SetView(Origin: Integer; PxPerTwip: Double; PageL, PageR, TextTw: Integer);
begin
  if (Origin = FOrigin) and (Abs(PxPerTwip - FPxPerTwip) < 1e-9) and (PageL = FPageL) and (PageR = FPageR) and (TextTw = FTextTw) then Exit;
  FOrigin := Origin;
  FPxPerTwip := PxPerTwip;
  FPageL := PageL;
  FPageR := PageR;
  FTextTw := TextTw;
  DiscardBitmap;
end;

procedure TFlatRuler.SetPara(Active, ShowIndents: Boolean; ALeft, AFirst, ARight: Integer; const Tabs: TTabArray);
begin
  if FDrag <> rdNone then Exit;           { not while the user is dragging }
  if (Active = FActive) and (ShowIndents = FShowIndents) and (ALeft = FLeft) and (AFirst = FFirst) and (ARight = FRight) and TabsEqual(Tabs, FTabs) then Exit;
  FActive := Active;
  FShowIndents := ShowIndents;
  FLeft := ALeft;
  FFirst := AFirst;
  FRight := ARight;
  FTabs := Copy(Tabs);
  DiscardBitmap;
end;

{ a tab stop glyph with its corner at X, Y (the bottom of the stem) }
procedure TFlatRuler.DrawTab(B: TBGRABitmap; X, Y: Integer; Kind: TTabAlign; C: TBGRAPixel; Lead: TTabLeader);
var
  h, w, q: Integer;
begin
  h := S_(9);
  w := S_(5);
  B.DrawLineAntialias(X, Y - h, X, Y, C, 1.5);
  case Kind of
    taLeft: B.DrawLineAntialias(X, Y, X + w, Y, C, 1.5);
    taRight: B.DrawLineAntialias(X, Y, X - w, Y, C, 1.5);
    taCenter: B.DrawLineAntialias(X - w, Y, X + w, Y, C, 1.5);
    taDecimal:
      begin
        B.DrawLineAntialias(X - w, Y, X + w, Y, C, 1.5);
        B.FillEllipseAntialias(X + S_(3), Y - h + S_(3), 1.5, 1.5, C);
      end;
  end;
  { the leader: a few dots, dashes or a line along the ruler's bottom edge, to the left of the stop }
  if Lead <> tlNone then
    for q := 1 to 3 do
      case Lead of
        tlDots: B.FillRect(X - w - q * S_(3), Y + S_(2), X - w - q * S_(3) + 1, Y + S_(3), C, dmSet);
        tlDashes: B.FillRect(X - w - q * S_(4), Y + S_(2), X - w - q * S_(4) + S_(2), Y + S_(3), C, dmSet);
      else B.FillRect(X - w - q * S_(3), Y + S_(2), X - w - q * S_(3) + S_(3), Y + S_(3), C, dmSet);
      end;
end;

procedure TFlatRuler.DoRedraw(Sender: TObject; B: TBGRABitmap);
var
  H, y0, y1, t, x, k, tall, maxT, minT, inch: Integer;
  txt: string;
  c, ctext: TBGRAPixel;
  i: Integer;
  tri: array of TPointF;
begin
  H := Height;
  B.Fill(Pix(Theme.Panel));
  B.FillRect(0, H - 1, Width, H, Pix(Theme.Line), dmSet);
  y0 := S_(5);
  y1 := H - S_(5);
  { the page strip: the margins darker, the text area light }
  B.FillRect(FPageL, y0, FPageR, y1, Pix(Theme.Hover), dmSet);
  B.FillRect(XOf(0), y0, XOf(FTextTw), y1, Pix(Theme.Bg), dmSet);
  ctext := Pix(Theme.Muted);
  B.FontName := Theme.SansName;
  B.FontHeight := S_(10);
  B.FontQuality := fqFineAntialiasing;
  { ticks: every eighth of an inch, longer at the half, numbered at the inch, counted from the left margin }
  minT := -((XOf(0) - FPageL) * TwPerInch div Max(1, Round(TwPerInch * FPxPerTwip)));
  minT := TwOf(FPageL);
  maxT := TwOf(FPageR);
  k := (minT div 180) - 1;
  while True do
  begin
    t := k * 180;
    Inc(k);
    if t > maxT then Break;
    if t < minT then Continue;
    x := XOf(t);
    if (t mod TwPerInch) = 0 then
    begin
      tall := S_(8);
      inch := t div TwPerInch;
      if inch <> 0 then
      begin
        txt := IntToStr(Abs(inch));
        B.TextOut(x, (H - B.TextSize(txt).cy) div 2, txt, ctext, TAlignment.taCenter);
      end
      else B.FillRect(x, y0 + S_(2), x + 1, y1 - S_(2), ctext, dmSet);
      Continue;
    end
    else if (t mod 720) = 0 then tall := S_(6)
    else tall := S_(3);
    B.FillRect(x, (H - tall) div 2, x + 1, (H + tall) div 2, ctext, dmSet);
  end;
  if not FActive then Exit;
  c := Pix(Theme.Accent);
  { tab stops }
  for i := 0 to High(FTabs) do
    if not (FRemoving and (FDrag = rdTab) and (i = FDragTab)) then DrawTab(B, XOf(FTabs[i].Pos), y1 - S_(3), FTabs[i].Align, c, FTabs[i].Leader);
  { indents: the first line marker points down from the top, the left and right ones up from the bottom }
  if FShowIndents then
  begin
    x := XOf(FLeft + FFirst);
    SetLength(tri, 3);
    tri[0] := PointF(x - S_(5), y0 - S_(3)); tri[1] := PointF(x + S_(5), y0 - S_(3)); tri[2] := PointF(x, y0 + S_(5));
    B.FillPolyAntialias(tri, c);
    x := XOf(FLeft);
    tri[0] := PointF(x - S_(5), y1 + S_(3)); tri[1] := PointF(x + S_(5), y1 + S_(3)); tri[2] := PointF(x, y1 - S_(5));
    B.FillPolyAntialias(tri, c);
    x := XOf(FTextTw - FRight);
    tri[0] := PointF(x - S_(5), y1 + S_(3)); tri[1] := PointF(x + S_(5), y1 + S_(3)); tri[2] := PointF(x, y1 - S_(5));
    B.FillPolyAntialias(tri, c);
  end;
  { the kind of tab a click adds }
  B.FillRoundRectAntialias(S_(3), S_(3), SelectorW - S_(3), H - S_(4), S_(4), S_(4), Pix(Theme.AccentSoft));
  DrawTab(B, SelectorW div 2 - S_(1), H - S_(8), FKind, c);
end;

procedure TFlatRuler.DoDown(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  i, h, tw: Integer;
  na: TTabArray;
  tab: TTabStop;
begin
  h := Height;
  if Button = mbRight then
  begin
    { a right click on a tab stop changes its leader: none, dots, dashes, a line }
    for i := 0 to High(FTabs) do
      if Abs(X - XOf(FTabs[i].Pos)) <= S_(5) then
      begin
        FTabs[i].Leader := TTabLeader((Ord(FTabs[i].Leader) + 1) mod 4);
        DiscardBitmap;
        if Assigned(FOnTabs) then FOnTabs(Self, Copy(FTabs));
        Exit;
      end;
    Exit;
  end;
  if Button <> mbLeft then Exit;
  if X < SelectorW then
  begin
    FKind := TTabAlign((Ord(FKind) + 1) mod 4);
    DiscardBitmap;
    Exit;
  end;
  if not FActive then Exit;
  FDrag := rdNone;
  FRemoving := False;
  if FShowIndents then
  begin
    if (Y < h * 42 div 100) and (Abs(X - XOf(FLeft + FFirst)) <= S_(6)) then FDrag := rdFirst
    else if (Y > h * 58 div 100) and (Abs(X - XOf(FLeft)) <= S_(6)) then FDrag := rdLeft
    else if (Y > h * 58 div 100) and (Abs(X - XOf(FTextTw - FRight)) <= S_(6)) then FDrag := rdRight;
  end;
  if FDrag = rdNone then
  begin
    for i := 0 to High(FTabs) do
      if Abs(X - XOf(FTabs[i].Pos)) <= S_(5) then begin FDrag := rdTab; FDragTab := i; Break; end;
  end;
  if FDrag = rdNone then
  begin
    { a click in the text area adds a tab stop, which can then be dragged }
    tw := Snap(TwOf(X));
    if (tw < 0) or (tw > FTextTw) then Exit;
    tab.Pos := tw;
    tab.Align := FKind;
    na := Copy(FTabs);
    SetLength(na, Length(na) + 1);
    na[High(na)] := tab;
    SortTabs(na);
    FTabs := na;
    for i := 0 to High(FTabs) do if FTabs[i].Pos = tw then FDragTab := i;
    FDrag := rdTab;
  end;
  DiscardBitmap;
end;

procedure TFlatRuler.DoMove(Sender: TObject; Shift: TShiftState; X, Y: Integer);
var
  tw, absFirst, i: Integer;
  keep: TTabStop;
begin
  if FDrag = rdNone then Exit;
  tw := Snap(TwOf(X));
  case FDrag of
    rdFirst: FFirst := Max(-FLeft, Min(tw, FTextTw) - FLeft);
    rdLeft:
      begin
        { the first line stays where it is, the rest moves }
        absFirst := FLeft + FFirst;
        FLeft := Max(0, Min(tw, FTextTw - 100));
        FFirst := absFirst - FLeft;
      end;
    rdRight: FRight := Max(0, Min(FTextTw - tw, FTextTw));
    rdTab:
      begin
        FRemoving := (Y < -S_(14)) or (Y > Height + S_(14)) or (tw < 0) or (tw > FTextTw);
        if not FRemoving then
        begin
          keep := FTabs[FDragTab];
          keep.Pos := tw;
          FTabs[FDragTab] := keep;
          { keep the list in order while a tab passes another }
          i := FDragTab;
          while (i > 0) and (FTabs[i].Pos < FTabs[i - 1].Pos) do begin keep := FTabs[i]; FTabs[i] := FTabs[i - 1]; FTabs[i - 1] := keep; Dec(i); end;
          while (i < High(FTabs)) and (FTabs[i].Pos > FTabs[i + 1].Pos) do begin keep := FTabs[i]; FTabs[i] := FTabs[i + 1]; FTabs[i + 1] := keep; Inc(i); end;
          FDragTab := i;
        end;
      end;
  end;
  DiscardBitmap;
end;

procedure TFlatRuler.DoUp(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  d: TRulerDrag;
  na: TTabArray;
  i: Integer;
begin
  if FDrag = rdNone then Exit;
  d := FDrag;
  FDrag := rdNone;
  if d = rdTab then
  begin
    na := nil;
    for i := 0 to High(FTabs) do
      if not (FRemoving and (i = FDragTab)) then
      begin
        SetLength(na, Length(na) + 1);
        na[High(na)] := FTabs[i];
      end;
    SortTabs(na);
    FRemoving := False;
    FTabs := na;
    if Assigned(FOnTabs) then FOnTabs(Self, na);
  end
  else if Assigned(FOnIndents) then FOnIndents(Self, FLeft, FFirst, FRight);
  DiscardBitmap;
end;

end.
