unit uRichView;
{$mode objfpc}{$H+}
{ The page view of mkwrite: lays a TRichDoc out as word-wrapped lines on a white page (continuous, no page breaks
  yet), paints it, and handles caret, selection, mouse and typing. Menu commands (clipboard, undo, formatting) are
  public methods; the main form binds them to shortcuts. Layout is in page pixels at 96 dpi. }

interface

uses
  Classes, SysUtils, Graphics, Controls, Forms, StdCtrls, ExtCtrls, Clipbrd, LCLType, LCLIntf, Math, uRich;

type
  TSeg = record
    StartOff, EndOff: Integer;   { paragraph offsets }
    X, W: Integer;               { relative to the line's content start }
    Text: UnicodeString;
    Attrs: TCharAttrs;           { effective: heading size and weight applied }
  end;

  TLine = record
    Para, StartOff, EndOff: Integer;
    Y, H, Asc: Integer;          { document space, Y includes the top margin }
    X0: Integer;                 { content start relative to the page's left edge }
    Last: Boolean;               { last line of its paragraph }
    Segs: array of TSeg;
  end;

  TRichView = class(TCustomControl)
  private
    FDoc: TRichDoc;
    FBar: TScrollBar;
    FLines: array of TLine;
    FParaFirst: array of Integer;
    FDirty: Boolean;
    FTotalH: Integer;
    FScrollY: Integer;
    FAnchor, FCaret: TDocPos;
    FGoalX: Integer;             { x kept while moving up and down, -1 = take from the caret }
    FPending: TRunFormat;        { format for the next typed text after a format change without selection }
    FPendingValid: Boolean;
    FCaretOn: Boolean;
    FBlink: TTimer;
    FDragging: Boolean;
    FTyping: Boolean;            { the last action was typing: more typing merges into one undo step }
    FOnState: TNotifyEvent;
    FOnModified: TNotifyEvent;
    procedure DocChanged(Sender: TObject);
    procedure BarChange(Sender: TObject);
    procedure BlinkTick(Sender: TObject);
    procedure SetFontFor(const a: TCharAttrs);
    function TextW(const a: TCharAttrs; const s: UnicodeString): Integer;
    procedure LayoutPara(i: Integer; var y: Integer);
    procedure EnsureLayout;
    procedure UpdateBar;
    function PageLeft: Integer;
    function LineIndexOf(p: TDocPos): Integer;
    function XOfPos(const L: TLine; off: Integer): Integer;
    function PosFromXY(x, y: Integer): TDocPos;
    function LineEndCaret(const L: TLine): Integer;
    procedure SetCaret(p: TDocPos; Extend: Boolean; KeepGoal: Boolean = False);
    procedure CaretMoved;
    procedure ScrollToCaret;
    procedure StateChanged;
    function HasSel: Boolean;
    procedure SelBounds(out a, b: TDocPos);
    function InsertFormat: TRunFormat;
    procedure InsertString(const s: UnicodeString; Typing: Boolean);
    procedure DeleteSel;
    function StepLeft(p: TDocPos): TDocPos;
    function StepRight(p: TDocPos): TDocPos;
    function WordLeft(p: TDocPos): TDocPos;
    function WordRight(p: TDocPos): TDocPos;
    procedure MoveVertical(Lines: Integer; Extend: Boolean);
  protected
    procedure Paint; override;
    procedure Resize; override;
    procedure KeyDown(var Key: Word; Shift: TShiftState); override;
    procedure UTF8KeyPress(var UTF8Key: TUTF8Char); override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure MouseMove(Shift: TShiftState; X, Y: Integer); override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure DblClick; override;
    function DoMouseWheel(Shift: TShiftState; WheelDelta: Integer; MousePos: TPoint): Boolean; override;
    procedure DoEnter; override;
    procedure DoExit; override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;

    property Doc: TRichDoc read FDoc;
    property OnState: TNotifyEvent read FOnState write FOnState;        { caret, selection or format changed }
    property OnModified: TNotifyEvent read FOnModified write FOnModified;

    procedure NewDocument;
    procedure LoadText(const s: UnicodeString);
    procedure DocumentReplaced;             { call after the document was loaded into Doc from a file }
    function CurrentAttrs: TCharAttrs;      { of the selection's first character, or what typing would get }
    function CurrentStyle: TParaStyle;       { resolved }
    function CurrentStyleName: string;
    function CurrentCharStyleName: string;
    function Caret: TDocPos;
    function SelectionText: UnicodeString;

    procedure CopyToClipboard;
    procedure CutToClipboard;
    procedure PasteFromClipboard;
    procedure SelectAll;
    procedure Undo;
    procedure Redo;
    procedure ToggleFlag(f: TFontFlag);
    procedure ApplyMod(const m: TCharProps);
    procedure SetAlign(a: TParaAlign);
    procedure SetParaStyleName(const StyleName: string);
    procedure SetCharStyleName(const StyleName: string);
    procedure ChangeIndent(Delta: Integer);
  end;

const
  PAGE_W = 816;          { 8.5 in at 96 dpi }
  MARGIN_X = 96;
  MARGIN_Y = 96;
  PAGE_GAP = 12;

implementation

function RGBToCol(c: Cardinal): TColor;
begin
  Result := TColor(((c and $FF) shl 16) or (c and $FF00) or ((c shr 16) and $FF));
end;

function IsWordCh(c: WideChar): Boolean;
begin
  Result := (c <> ' ') and (c <> #9) and (c <> #0);
end;

{ ===================================================================== create }

constructor TRichView.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FDoc := TRichDoc.Create;
  FDoc.OnChange := @DocChanged;
  ControlStyle := ControlStyle + [csOpaque];
  DoubleBuffered := True;
  TabStop := True;
  Cursor := crIBeam;
  Color := TColor($00606060);
  FBar := TScrollBar.Create(Self);
  FBar.Parent := Self;
  FBar.Kind := sbVertical;
  FBar.Align := alRight;
  FBar.TabStop := False;
  FBar.OnChange := @BarChange;
  FBlink := TTimer.Create(Self);
  FBlink.Interval := 530;
  FBlink.OnTimer := @BlinkTick;
  FCaretOn := True;
  FGoalX := -1;
  FDirty := True;
end;

destructor TRichView.Destroy;
begin
  FDoc.OnChange := nil;
  FDoc.Free;
  inherited Destroy;
end;

procedure TRichView.NewDocument;
begin
  FDoc.Clear;
  FAnchor := DocPos(0, 0);
  FCaret := FAnchor;
  FPendingValid := False;
  FScrollY := 0;
  FDirty := True;
  Invalidate;
  StateChanged;
end;

procedure TRichView.DocumentReplaced;
begin
  FAnchor := DocPos(0, 0);
  FCaret := FAnchor;
  FPendingValid := False;
  FTyping := False;
  FScrollY := 0;
  FDirty := True;
  Invalidate;
  StateChanged;
end;

procedure TRichView.LoadText(const s: UnicodeString);
begin
  FDoc.SetPlainText(s);
  DocumentReplaced;
end;

{ ===================================================================== layout }

procedure TRichView.SetFontFor(const a: TCharAttrs);
var
  st: TFontStyles;
begin
  with Canvas.Font do
  begin
    Name := a.FontName;
    Height := -Round(a.SizeHalfPt / 2 * 96 / 72);
    st := [];
    if ffBold in a.Flags then Include(st, fsBold);
    if ffItalic in a.Flags then Include(st, fsItalic);
    if ffUnderline in a.Flags then Include(st, fsUnderline);
    if ffStrike in a.Flags then Include(st, fsStrikeOut);
    Style := st;
    Color := RGBToCol(a.Color);
  end;
end;

function TRichView.TextW(const a: TCharAttrs; const s: UnicodeString): Integer;
begin
  if s = '' then Exit(0);
  SetFontFor(a);
  Result := Canvas.TextWidth(UTF8Encode(s));
end;

procedure TRichView.LayoutPara(i: Integer; var y: Integer);
type
  TAtom = record
    Text: UnicodeString;
    Start: Integer;
    RunIdx: Integer;
    Attrs: TCharAttrs;
  end;
var
  st: TParaStyle;
  avail, indentL, firstL: Integer;
  atoms: array of TAtom;
  cur: array of TAtom;       { the atoms of the line being built }
  curW: Integer;
  firstLine: Boolean;
  pt: UnicodeString;
  nAtoms, ai, j, k, base, rs, re, ws, we: Integer;
  a: TAtom;
  R: TRun;
  wFull, wTrim, pct: Integer;

  procedure Flush(IsLast: Boolean);
  var
    L: TLine;
    n, m, x, maxAsc, maxDesc, contentW, tw, extra, tm_asc, tm_desc: Integer;
    sg: TSeg;
    tmx: TTextMetric;
    merged: Boolean;
  begin
    L := Default(TLine);
    L.Para := i;
    L.Last := IsLast;
    { merge atoms of the same run into segments }
    for n := 0 to High(cur) do
    begin
      merged := False;
      m := Length(L.Segs) - 1;
      if (m >= 0) and (L.Segs[m].EndOff = cur[n].Start) and AttrsEqual(L.Segs[m].Attrs, cur[n].Attrs) then
      begin
        L.Segs[m].Text := L.Segs[m].Text + cur[n].Text;
        L.Segs[m].EndOff := cur[n].Start + Length(cur[n].Text);
        merged := True;
      end;
      if not merged then
      begin
        SetLength(L.Segs, m + 2);
        L.Segs[m + 1].StartOff := cur[n].Start;
        L.Segs[m + 1].EndOff := cur[n].Start + Length(cur[n].Text);
        L.Segs[m + 1].Text := cur[n].Text;
        L.Segs[m + 1].Attrs := cur[n].Attrs;
      end;
    end;
    maxAsc := 0;
    maxDesc := 0;
    x := 0;
    for n := 0 to High(L.Segs) do
    begin
      sg := L.Segs[n];
      SetFontFor(sg.Attrs);
      GetTextMetrics(Canvas.Handle, tmx);
      tm_asc := tmx.tmAscent;
      tm_desc := tmx.tmDescent;
      if tm_asc > maxAsc then maxAsc := tm_asc;
      if tm_desc > maxDesc then maxDesc := tm_desc;
      L.Segs[n].X := x;
      L.Segs[n].W := TextW(sg.Attrs, sg.Text);
      Inc(x, L.Segs[n].W);
    end;
    if Length(L.Segs) = 0 then
    begin
      { empty paragraph: the height of its remembered attributes }
      R := FDoc.Run(i, 0);
      sg.Attrs := FDoc.ResolveRun(i, 0);
      SetFontFor(sg.Attrs);
      GetTextMetrics(Canvas.Handle, tmx);
      maxAsc := tmx.tmAscent;
      maxDesc := tmx.tmDescent;
    end;
    contentW := x;
    if (Length(L.Segs) > 0) then
    begin
      sg := L.Segs[High(L.Segs)];
      k := Length(sg.Text);
      tw := 0;
      while (k > 0) and (sg.Text[k] = ' ') do begin Inc(tw); Dec(k); end;
      if tw > 0 then Dec(contentW, sg.W - TextW(sg.Attrs, Copy(sg.Text, 1, k)));
    end;
    extra := (maxAsc + maxDesc) * (pct - 100) div 100;
    L.Asc := maxAsc + extra;
    L.H := maxAsc + maxDesc + extra;
    L.StartOff := 0;
    if Length(L.Segs) > 0 then begin L.StartOff := L.Segs[0].StartOff; L.EndOff := L.Segs[High(L.Segs)].EndOff; end
    else begin L.StartOff := 0; L.EndOff := 0; end;
    if firstLine then L.X0 := MARGIN_X + indentL + firstL else L.X0 := MARGIN_X + indentL;
    case st.Align of
      pgCenter: Inc(L.X0, (avail - contentW) div 2);
      pgRight: Inc(L.X0, avail - contentW);
    end;
    if firstLine then
    begin
      Inc(y, st.SpaceBefore div 15);
      FParaFirst[i] := Length(FLines);
    end;
    L.Y := y;
    Inc(y, L.H);
    if IsLast then Inc(y, st.SpaceAfter div 15);
    SetLength(FLines, Length(FLines) + 1);
    FLines[High(FLines)] := L;
    firstLine := False;
    cur := nil;
    curW := 0;
  end;

begin
  st := FDoc.ParaStyle(i);
  pct := st.LinePercent;
  if pct < 50 then pct := 100;
  indentL := st.LeftIndent div 15;
  firstL := st.FirstIndent div 15;
  avail := PAGE_W - 2 * MARGIN_X - indentL - st.RightIndent div 15;
  if avail < 40 then avail := 40;
  firstLine := True;
  cur := nil;
  curW := 0;
  atoms := nil;
  { build atoms: a word plus the spaces after it, never crossing a run }
  base := 0;
  for j := 0 to FDoc.RunCount(i) - 1 do
  begin
    R := FDoc.Run(i, j);
    k := 1;
    while k <= Length(R.Text) do
    begin
      ws := k;
      while (k <= Length(R.Text)) and (R.Text[k] <> ' ') do Inc(k);
      while (k <= Length(R.Text)) and (R.Text[k] = ' ') do Inc(k);
      SetLength(atoms, Length(atoms) + 1);
      with atoms[High(atoms)] do
      begin
        Text := Copy(R.Text, ws, k - ws);
        Start := base + ws - 1;
        RunIdx := j;
        Attrs := FDoc.ResolveRun(i, j);
      end;
    end;
    Inc(base, Length(R.Text));
  end;
  ai := 0;
  nAtoms := Length(atoms);
  while ai < nAtoms do
  begin
    a := atoms[ai];
    wFull := TextW(a.Attrs, a.Text);
    k := Length(a.Text);
    while (k > 0) and (a.Text[k] = ' ') do Dec(k);
    wTrim := TextW(a.Attrs, Copy(a.Text, 1, k));
    { available width of this line }
    if firstLine then we := avail - firstL else we := avail;
    if (curW + wTrim > we) and (Length(cur) > 0) then
    begin
      Flush(False);
      Continue;               { retry the atom on the new line }
    end;
    if (curW + wTrim > we) and (Length(cur) = 0) and (Length(a.Text) > 1) then
    begin
      { a word wider than a line: cut it at the last character that fits }
      k := 1;
      while (k < Length(a.Text)) and (TextW(a.Attrs, Copy(a.Text, 1, k + 1)) <= we) do Inc(k);
      SetLength(cur, 1);
      cur[0].Text := Copy(a.Text, 1, k);
      cur[0].Start := a.Start;
      cur[0].RunIdx := a.RunIdx;
      cur[0].Attrs := a.Attrs;
      atoms[ai].Text := Copy(a.Text, k + 1, Length(a.Text));
      atoms[ai].Start := a.Start + k;
      Flush(False);
      Continue;
    end;
    SetLength(cur, Length(cur) + 1);
    cur[High(cur)] := a;
    Inc(curW, wFull);
    Inc(ai);
  end;
  Flush(True);
end;

procedure TRichView.EnsureLayout;
var
  i, y: Integer;
begin
  if not FDirty then Exit;
  FDirty := False;
  FLines := nil;
  SetLength(FParaFirst, FDoc.ParaCount);
  y := MARGIN_Y;
  for i := 0 to FDoc.ParaCount - 1 do LayoutPara(i, y);
  FTotalH := y + MARGIN_Y;
  UpdateBar;
end;

procedure TRichView.UpdateBar;
var
  total, mx: Integer;
begin
  total := FTotalH + 2 * PAGE_GAP;
  mx := Max(0, total - ClientHeight);
  if FScrollY > mx then FScrollY := mx;
  if FScrollY < 0 then FScrollY := 0;
  FBar.OnChange := nil;
  FBar.Min := 0;
  FBar.Max := Max(total, 1);
  FBar.PageSize := Max(1, ClientHeight);
  FBar.SmallChange := 24;
  FBar.LargeChange := Max(24, ClientHeight - 48);
  FBar.Position := FScrollY;
  FBar.OnChange := @BarChange;
end;

procedure TRichView.BarChange(Sender: TObject);
begin
  FScrollY := FBar.Position;
  Invalidate;
end;

function TRichView.PageLeft: Integer;
begin
  Result := Max(PAGE_GAP, (ClientWidth - FBar.Width - PAGE_W) div 2);
end;

procedure TRichView.Resize;
begin
  inherited Resize;
  FDirty := True;
  Invalidate;
end;

{ ===================================================================== position <-> pixels }

function TRichView.LineIndexOf(p: TDocPos): Integer;
var
  i: Integer;
begin
  EnsureLayout;
  i := FParaFirst[p.Para];
  while (i < High(FLines)) and (not FLines[i].Last) and (p.Offset >= FLines[i].EndOff) do Inc(i);
  Result := i;
end;

function TRichView.XOfPos(const L: TLine; off: Integer): Integer;
var
  n: Integer;
begin
  Result := 0;
  for n := 0 to High(L.Segs) do
    if off <= L.Segs[n].EndOff then
    begin
      if off <= L.Segs[n].StartOff then Exit(L.Segs[n].X);
      Exit(L.Segs[n].X + TextW(L.Segs[n].Attrs, Copy(L.Segs[n].Text, 1, off - L.Segs[n].StartOff)));
    end;
  if Length(L.Segs) > 0 then Result := L.Segs[High(L.Segs)].X + L.Segs[High(L.Segs)].W;
end;

function TRichView.LineEndCaret(const L: TLine): Integer;
begin
  Result := L.EndOff;
  if (not L.Last) and (Result > L.StartOff) then Dec(Result);
end;

function TRichView.PosFromXY(x, y: Integer): TDocPos;
var
  i, n, k, rel: Integer;
  w0, w1: Integer;
  dy: Integer;
begin
  EnsureLayout;
  dy := y + FScrollY - PAGE_GAP;
  i := 0;
  while (i < High(FLines)) and (FLines[i].Y + FLines[i].H <= dy) do Inc(i);
  rel := x - PageLeft - FLines[i].X0;
  Result := DocPos(FLines[i].Para, FLines[i].StartOff);
  if rel <= 0 then Exit;
  for n := 0 to High(FLines[i].Segs) do
    with FLines[i].Segs[n] do
      if rel < X + W then
      begin
        w0 := 0;
        for k := 1 to Length(Text) do
        begin
          w1 := TextW(Attrs, Copy(Text, 1, k));
          if X + (w0 + w1) div 2 > rel then Exit(DocPos(FLines[i].Para, StartOff + k - 1));
          w0 := w1;
        end;
        Exit(DocPos(FLines[i].Para, EndOff));
      end;
  Result := DocPos(FLines[i].Para, LineEndCaret(FLines[i]));
end;

{ ===================================================================== painting }

procedure TRichView.Paint;
var
  pl, i, n, sy, x1, x2, ly, bot: Integer;
  L: TLine;
  sa, sb: TDocPos;
  sel: Boolean;
  lo, hi: Integer;
  cl: TLine;
  cx: Integer;
  pageR: TRect;
  tm: TTextMetric;
begin
  EnsureLayout;
  Canvas.Brush.Style := bsSolid;
  Canvas.Brush.Color := Color;
  Canvas.FillRect(0, 0, ClientWidth, ClientHeight);
  pl := PageLeft;
  pageR := Rect(pl, PAGE_GAP - FScrollY, pl + PAGE_W, PAGE_GAP - FScrollY + FTotalH);
  Canvas.Pen.Color := TColor($00404040);
  Canvas.Brush.Color := clWhite;
  Canvas.Rectangle(pageR.Left, pageR.Top, pageR.Right + 1, pageR.Bottom + 1);
  sel := HasSel;
  SelBounds(sa, sb);
  for i := 0 to High(FLines) do
  begin
    L := FLines[i];
    ly := L.Y - FScrollY + PAGE_GAP;
    if ly + L.H < 0 then Continue;
    if ly > ClientHeight then Break;
    if sel and (FDoc.Compare(DocPos(L.Para, L.EndOff), sa) >= 0) and (FDoc.Compare(DocPos(L.Para, L.StartOff), sb) <= 0)
       and not ((FDoc.Compare(DocPos(L.Para, L.EndOff), sa) = 0) and (L.EndOff > L.StartOff)) then
    begin
      lo := L.StartOff;
      hi := L.EndOff;
      if L.Para = sa.Para then lo := Max(lo, sa.Offset);
      if L.Para = sb.Para then hi := Min(hi, sb.Offset);
      x1 := pl + L.X0 + XOfPos(L, lo);
      x2 := pl + L.X0 + XOfPos(L, hi);
      if L.Last and (L.Para < sb.Para) then Inc(x2, 6);   { the paragraph mark is selected }
      if x2 > x1 then
      begin
        Canvas.Brush.Color := TColor($00F0C8A0);
        Canvas.FillRect(x1, ly, x2, ly + L.H);
      end;
    end;
    Canvas.Brush.Style := bsClear;
    for n := 0 to High(L.Segs) do
    begin
      SetFontFor(L.Segs[n].Attrs);
      GetTextMetrics(Canvas.Handle, tm);
      Canvas.TextOut(pl + L.X0 + L.Segs[n].X, ly + L.Asc - tm.tmAscent, UTF8Encode(L.Segs[n].Text));
    end;
    Canvas.Brush.Style := bsSolid;
  end;
  { caret }
  if Focused and FCaretOn and (not HasSel) then
  begin
    cl := FLines[LineIndexOf(FCaret)];
    cx := pl + cl.X0 + XOfPos(cl, FCaret.Offset);
    sy := cl.Y - FScrollY + PAGE_GAP;
    Canvas.Pen.Color := clBlack;
    Canvas.Pen.Width := 1;
    Canvas.Line(cx, sy, cx, sy + cl.H);
  end;
end;

{ ===================================================================== selection and caret }

function TRichView.HasSel: Boolean;
begin
  Result := FDoc.Compare(FAnchor, FCaret) <> 0;
end;

procedure TRichView.SelBounds(out a, b: TDocPos);
begin
  if FDoc.Compare(FAnchor, FCaret) <= 0 then begin a := FAnchor; b := FCaret; end
  else begin a := FCaret; b := FAnchor; end;
end;

function TRichView.Caret: TDocPos;
begin
  Result := FCaret;
end;

function TRichView.SelectionText: UnicodeString;
var
  a, b: TDocPos;
begin
  SelBounds(a, b);
  Result := FDoc.GetText(a, b);
end;

procedure TRichView.StateChanged;
begin
  if Assigned(FOnState) then FOnState(Self);
end;

procedure TRichView.CaretMoved;
begin
  FCaretOn := True;
  FBlink.Enabled := False;
  FBlink.Enabled := True;
  ScrollToCaret;
  Invalidate;
  StateChanged;
end;

procedure TRichView.SetCaret(p: TDocPos; Extend: Boolean; KeepGoal: Boolean);
begin
  FCaret := FDoc.Clamp(p);
  if not Extend then FAnchor := FCaret;
  if not KeepGoal then FGoalX := -1;
  FPendingValid := False;
  FTyping := False;
  CaretMoved;
end;

procedure TRichView.ScrollToCaret;
var
  L: TLine;
  ltop, bot, mx: Integer;
begin
  EnsureLayout;
  L := FLines[LineIndexOf(FCaret)];
  ltop := L.Y + PAGE_GAP;
  bot := ltop + L.H;
  if ltop < FScrollY + 8 then FScrollY := Max(0, ltop - 8)
  else if bot > FScrollY + ClientHeight - 8 then FScrollY := bot - ClientHeight + 8;
  mx := Max(0, FTotalH + 2 * PAGE_GAP - ClientHeight);
  if FScrollY > mx then FScrollY := mx;
  if FScrollY < 0 then FScrollY := 0;
  if FBar.Position <> FScrollY then
  begin
    FBar.OnChange := nil;
    FBar.Position := FScrollY;
    FBar.OnChange := @BarChange;
  end;
end;

procedure TRichView.BlinkTick(Sender: TObject);
begin
  FCaretOn := not FCaretOn;
  if Focused then Invalidate;
end;

procedure TRichView.DoEnter;
begin
  inherited DoEnter;
  FCaretOn := True;
  Invalidate;
end;

procedure TRichView.DoExit;
begin
  inherited DoExit;
  Invalidate;
end;

function TRichView.StepLeft(p: TDocPos): TDocPos;
begin
  Result := p;
  if p.Offset > 0 then
  begin
    Dec(Result.Offset);
    if (Result.Offset > 0) and (Ord(FDoc.ParaText(p.Para)[Result.Offset + 1]) >= $DC00) and (Ord(FDoc.ParaText(p.Para)[Result.Offset + 1]) <= $DFFF) then Dec(Result.Offset);
  end
  else if p.Para > 0 then Result := DocPos(p.Para - 1, FDoc.ParaLength(p.Para - 1));
end;

function TRichView.StepRight(p: TDocPos): TDocPos;
begin
  Result := p;
  if p.Offset < FDoc.ParaLength(p.Para) then
  begin
    Inc(Result.Offset);
    if (Ord(FDoc.ParaText(p.Para)[p.Offset + 1]) >= $D800) and (Ord(FDoc.ParaText(p.Para)[p.Offset + 1]) <= $DBFF) and (Result.Offset < FDoc.ParaLength(p.Para)) then
      Inc(Result.Offset);
  end
  else if p.Para < FDoc.ParaCount - 1 then Result := DocPos(p.Para + 1, 0);
end;

function TRichView.WordLeft(p: TDocPos): TDocPos;
var
  t: UnicodeString;
begin
  Result := p;
  if p.Offset = 0 then Exit(StepLeft(p));
  t := FDoc.ParaText(p.Para);
  while (Result.Offset > 0) and not IsWordCh(t[Result.Offset]) do Dec(Result.Offset);
  while (Result.Offset > 0) and IsWordCh(t[Result.Offset]) do Dec(Result.Offset);
end;

function TRichView.WordRight(p: TDocPos): TDocPos;
var
  t: UnicodeString;
begin
  Result := p;
  t := FDoc.ParaText(p.Para);
  if p.Offset >= Length(t) then Exit(StepRight(p));
  while (Result.Offset < Length(t)) and IsWordCh(t[Result.Offset + 1]) do Inc(Result.Offset);
  while (Result.Offset < Length(t)) and not IsWordCh(t[Result.Offset + 1]) do Inc(Result.Offset);
end;

procedure TRichView.MoveVertical(Lines: Integer; Extend: Boolean);
var
  li, ni: Integer;
  L: TLine;
  rel: Integer;
begin
  EnsureLayout;
  li := LineIndexOf(FCaret);
  if FGoalX < 0 then FGoalX := FLines[li].X0 + XOfPos(FLines[li], FCaret.Offset);
  ni := li + Lines;
  if ni < 0 then begin SetCaret(DocPos(0, 0), Extend, True); Exit; end;
  if ni > High(FLines) then begin SetCaret(FDoc.DocEnd, Extend, True); Exit; end;
  L := FLines[ni];
  SetCaret(PosFromXY(PageLeft + FGoalX, L.Y - FScrollY + PAGE_GAP + L.H div 2), Extend, True);
end;

{ ===================================================================== editing }

function TRichView.CurrentAttrs: TCharAttrs;
var
  a, b: TDocPos;
begin
  if HasSel then
  begin
    SelBounds(a, b);
    if a.Offset < FDoc.ParaLength(a.Para) then Result := FDoc.EffectiveAt(DocPos(a.Para, a.Offset + 1))
    else Result := FDoc.EffectiveAt(a);
  end
  else Result := FDoc.ResolveFormat(FCaret.Para, InsertFormat);
end;

function TRichView.CurrentStyle: TParaStyle;
begin
  Result := FDoc.ParaStyle(FCaret.Para);
end;

function TRichView.InsertFormat: TRunFormat;
var
  a, b: TDocPos;
begin
  if HasSel then
  begin
    SelBounds(a, b);
    if a.Offset < FDoc.ParaLength(a.Para) then Result := FDoc.FormatAt(DocPos(a.Para, a.Offset + 1))
    else Result := FDoc.FormatAt(a);
  end
  else if FPendingValid then Result := FPending
  else Result := FDoc.FormatAt(FCaret);
end;

function TRichView.CurrentStyleName: string;
begin
  Result := FDoc.ParaStyleName(FCaret.Para);
end;

function TRichView.CurrentCharStyleName: string;
begin
  Result := InsertFormat.Style;
end;

procedure TRichView.DeleteSel;
var
  a, b: TDocPos;
begin
  if not HasSel then Exit;
  SelBounds(a, b);
  FDoc.DeleteRange(a, b);
  FCaret := a;
  FAnchor := a;
end;

procedure TRichView.InsertString(const s: UnicodeString; Typing: Boolean);
var
  at: TRunFormat;
begin
  at := InsertFormat;
  if HasSel then begin FDoc.Coalesce := False; DeleteSel; end;
  FDoc.Coalesce := Typing and FTyping;
  FCaret := FDoc.InsertText(FCaret, s, at);
  FDoc.Coalesce := False;
  FAnchor := FCaret;
  FGoalX := -1;
  FTyping := Typing;
  FPending := at;
  FPendingValid := False;
  CaretMoved;
end;

procedure TRichView.DocChanged(Sender: TObject);
begin
  FDirty := True;
  FCaret := FDoc.Clamp(FCaret);
  FAnchor := FDoc.Clamp(FAnchor);
  Invalidate;
  if Assigned(FOnModified) then FOnModified(Self);
end;

procedure TRichView.CopyToClipboard;
begin
  if HasSel then Clipboard.AsText := UTF8Encode(SelectionText);
end;

procedure TRichView.CutToClipboard;
begin
  if not HasSel then Exit;
  CopyToClipboard;
  FDoc.Coalesce := False;
  DeleteSel;
  FTyping := False;
  CaretMoved;
end;

procedure TRichView.PasteFromClipboard;
var
  s: UnicodeString;
begin
  s := UTF8Decode(Clipboard.AsText);
  if s <> '' then InsertString(s, False);
end;

procedure TRichView.SelectAll;
begin
  FAnchor := DocPos(0, 0);
  SetCaret(FDoc.DocEnd, True);
end;

procedure TRichView.Undo;
begin
  FTyping := False;
  FDoc.Undo;
  FAnchor := FCaret;
  CaretMoved;
end;

procedure TRichView.Redo;
begin
  FTyping := False;
  FDoc.Redo;
  FAnchor := FCaret;
  CaretMoved;
end;

procedure TRichView.ApplyMod(const m: TCharProps);
var
  a, b: TDocPos;
begin
  FTyping := False;
  if HasSel then
  begin
    SelBounds(a, b);
    FDoc.ApplyChar(a, b, m);
  end
  else
  begin
    FPending := InsertFormat;
    FPending.Props := OverlayChar(FPending.Props, m, []);
    FPendingValid := True;
    { an empty paragraph shows the format at once }
    if FDoc.ParaLength(FCaret.Para) = 0 then FDoc.ApplyChar(FCaret, FCaret, m);
  end;
  Invalidate;
  StateChanged;
end;

procedure TRichView.ToggleFlag(f: TFontFlag);
begin
  ApplyMod(PropsFlag(f, not (f in CurrentAttrs.Flags)));
end;

procedure TRichView.SetAlign(a: TParaAlign);
begin
  FTyping := False;
  FDoc.ApplyPara(Min(FAnchor.Para, FCaret.Para), Max(FAnchor.Para, FCaret.Para), ParaAlign(a));
  StateChanged;
end;

procedure TRichView.SetParaStyleName(const StyleName: string);
begin
  FTyping := False;
  FDoc.SetParaStyle(Min(FAnchor.Para, FCaret.Para), Max(FAnchor.Para, FCaret.Para), StyleName);
  FPendingValid := False;
  StateChanged;
end;

procedure TRichView.SetCharStyleName(const StyleName: string);
var
  a, b: TDocPos;
begin
  FTyping := False;
  if HasSel then
  begin
    SelBounds(a, b);
    FDoc.SetCharStyle(a, b, StyleName);
  end
  else
  begin
    FPending := InsertFormat;
    FPending.Style := StyleName;
    FPendingValid := True;
  end;
  Invalidate;
  StateChanged;
end;

procedure TRichView.ChangeIndent(Delta: Integer);
var
  m: TParaProps;
  i: Integer;
begin
  FTyping := False;
  for i := Min(FAnchor.Para, FCaret.Para) to Max(FAnchor.Para, FCaret.Para) do
  begin
    m := Default(TParaProps);
    m.Has := [pfLeft];
    m.V.LeftIndent := Max(0, FDoc.ParaStyle(i).LeftIndent + Delta);
    FDoc.ApplyPara(i, i, m);
  end;
  StateChanged;
end;

{ ===================================================================== keyboard and mouse }

procedure TRichView.KeyDown(var Key: Word; Shift: TShiftState);
var
  ext, ctrl: Boolean;
  li: Integer;
  p, L0: TDocPos;
  L: TLine;
begin
  inherited KeyDown(Key, Shift);
  ext := ssShift in Shift;
  ctrl := ssCtrl in Shift;
  EnsureLayout;
  if HasSel and not ext and not ctrl and (Key in [VK_LEFT, VK_RIGHT]) then
  begin
    SelBounds(p, L0);
    if Key = VK_LEFT then SetCaret(p, False) else SetCaret(L0, False);
    Key := 0;
    Exit;
  end;
  case Key of
    VK_LEFT, VK_RIGHT, VK_HOME, VK_END, VK_UP, VK_DOWN, VK_PRIOR, VK_NEXT: ;
  else
    if not (Key in [VK_BACK, VK_DELETE, VK_RETURN]) then Exit;
  end;
  case Key of
    VK_LEFT:
      if ctrl then SetCaret(WordLeft(FCaret), ext) else SetCaret(StepLeft(FCaret), ext);
    VK_RIGHT:
      if ctrl then SetCaret(WordRight(FCaret), ext) else SetCaret(StepRight(FCaret), ext);
    VK_UP: MoveVertical(-1, ext);
    VK_DOWN: MoveVertical(1, ext);
    VK_PRIOR: MoveVertical(-Max(1, ClientHeight div 20), ext);
    VK_NEXT: MoveVertical(Max(1, ClientHeight div 20), ext);
    VK_HOME:
      if ctrl then SetCaret(DocPos(0, 0), ext)
      else begin L := FLines[LineIndexOf(FCaret)]; SetCaret(DocPos(L.Para, L.StartOff), ext); end;
    VK_END:
      if ctrl then SetCaret(FDoc.DocEnd, ext)
      else begin L := FLines[LineIndexOf(FCaret)]; SetCaret(DocPos(L.Para, LineEndCaret(L)), ext); end;
    VK_RETURN:
      begin
        InsertString(#10, False);
      end;
    VK_BACK:
      begin
        if HasSel then begin FDoc.Coalesce := False; DeleteSel; end
        else if (FCaret.Para > 0) or (FCaret.Offset > 0) then
        begin
          p := StepLeft(FCaret);
          FDoc.DeleteRange(p, FCaret);
          FCaret := p;
          FAnchor := p;
        end;
        FTyping := False;
        FPendingValid := False;
        FGoalX := -1;
        CaretMoved;
      end;
    VK_DELETE:
      begin
        if HasSel then DeleteSel
        else
        begin
          p := StepRight(FCaret);
          FDoc.DeleteRange(FCaret, p);
        end;
        FTyping := False;
        FPendingValid := False;
        FGoalX := -1;
        CaretMoved;
      end;
  end;
  Key := 0;
end;

procedure TRichView.UTF8KeyPress(var UTF8Key: TUTF8Char);
begin
  inherited UTF8KeyPress(UTF8Key);
  if (Length(UTF8Key) = 0) or (UTF8Key[1] < ' ') or (UTF8Key[1] = #127) then Exit;
  InsertString(UTF8Decode(UTF8Key), True);
  UTF8Key := '';
end;

procedure TRichView.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  inherited MouseDown(Button, Shift, X, Y);
  if not Focused then SetFocus;
  if Button <> mbLeft then Exit;
  SetCaret(PosFromXY(X, Y), ssShift in Shift);
  FDragging := True;
end;

procedure TRichView.MouseMove(Shift: TShiftState; X, Y: Integer);
begin
  inherited MouseMove(Shift, X, Y);
  if FDragging then
  begin
    FCaret := FDoc.Clamp(PosFromXY(X, Y));
    CaretMoved;
  end;
end;

procedure TRichView.MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  inherited MouseUp(Button, Shift, X, Y);
  FDragging := False;
end;

procedure TRichView.DblClick;
var
  t: UnicodeString;
  a, b: Integer;
begin
  inherited DblClick;
  t := FDoc.ParaText(FCaret.Para);
  a := FCaret.Offset;
  b := FCaret.Offset;
  while (a > 0) and IsWordCh(t[a]) do Dec(a);
  while (b < Length(t)) and IsWordCh(t[b + 1]) do Inc(b);
  FAnchor := DocPos(FCaret.Para, a);
  FCaret := DocPos(FCaret.Para, b);
  FDragging := False;
  CaretMoved;
end;

function TRichView.DoMouseWheel(Shift: TShiftState; WheelDelta: Integer; MousePos: TPoint): Boolean;
begin
  FScrollY := Max(0, Min(FScrollY - WheelDelta div 2, Max(0, FTotalH + 2 * PAGE_GAP - ClientHeight)));
  FBar.OnChange := nil;
  FBar.Position := FScrollY;
  FBar.OnChange := @BarChange;
  Invalidate;
  Result := True;
end;

end.
