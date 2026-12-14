unit uLayout;
{$mode objfpc}{$H+}
{ Line breaking and pagination of a TRichDoc. No GUI dependencies: text is measured through a TTextMeasurer, which
  the screen view backs with a canvas, a PDF writer with font metrics, and the tests with fixed widths.

  Everything is in pixels at 96 dpi (a twip is 1/15 pixel). A line belongs to a page, and its Y is measured from the
  top of that page. Pagination keeps a paragraph's first two lines together and its last two lines together (orphan
  and widow control) and honours "page break before". }

interface

uses SysUtils, Math, uRich;

const
  FloatGap = 12;         { the room between a floating picture and the text beside it }
  NoteGapH = 12;         { room above the footnotes of a page, with the rule that sets them off }
  FloatGapV = 6;         { and below it }

type
  TTextMeasurer = class
  public
    function Width(const a: TCharAttrs; const s: UnicodeString): Integer; virtual; abstract;
    procedure Metrics(const a: TCharAttrs; out Asc, Desc: Integer); virtual; abstract;
  end;

  TSeg = record
    StartOff, EndOff: Integer;   { paragraph offsets }
    X, W: Integer;               { relative to the line's content start }
    Text: UnicodeString;         { for a field: the value shown, which stands for one source character }
    Attrs: TCharAttrs;           { resolved }
    IsField: Boolean;            { also true for a tab, which stands for one source character and has no text of its own }
    IsTab: Boolean;
    Leader: UnicodeString;       { a tab with a leader: the characters that fill it, to be drawn ending at its right edge }
    LeaderX: Integer;            { where they start, relative to the segment }
    Image: Integer;              { a picture (its number in the document): W is its width and ImgH its height in pixels }
    ImgH: Integer;
    Link: string;                { the hyperlink the text belongs to, '' = none }
  end;

  TLine = record
    Para, StartOff, EndOff: Integer;
    Page: Integer;               { 0-based }
    Column: Integer;             { 0-based: the text column of the page it is in }
    Y, H, Asc: Integer;          { Y from the top of the page }
    X0: Integer;                 { content start from the left edge of the page }
    Last: Boolean;               { last line of its paragraph }
    Marker: UnicodeString;       { first line of a list item: the bullet or number, drawn at MarkerX }
    MarkerAttrs: TCharAttrs;
    MarkerX: Integer;            { from the left edge of the page }
    BoxL, BoxR: Integer;         { the horizontal room of the line from the page's left edge: the text area, or a table cell }
    BdL, BdR: Integer;           { the box of a paragraph with borders or shading: its left and right edge from the page's left edge }
    Bd: TBorderSides;            { the border lines to draw with this line: top and bottom only on the first and last line of the paragraph }
    BdColor, Shade: Cardinal;    { Shade 0 = none }
    InCell: Boolean;             { the line is in a table cell: CellBox is its index in Boxes }
    CellBox: Integer;
    Repeated: Boolean;           { a copy of a header row at the top of a page the table continues on; the lines of the real row come first }
    Segs: array of TSeg;
  end;
  TLineArray = array of TLine;

  { a table cell as drawn on a page }
  TBox = record
    Page, X, Y, W, H: Integer;
    Border: Boolean;
    Shade: Cardinal;         { the background of the cell (the shade of its first paragraph), 0 = none }
    Col: Integer;            { its column }
    First: Integer;          { the first paragraph of its table }
  end;

  { a floating picture the following paragraphs still wrap around; Bottom: where the text may use the full width again }
  TCarry = record
    Active: Boolean;
    Side: TImageWrap;
    W, Page, Bottom: Integer;
  end;

  { a floating picture as placed on a page: its top-left corner and size, from the page's top-left }
  TFloatBox = record
    Page, Column, X, Y, W, H: Integer;
    Image: Integer;
    Para, Offset: Integer;       { the character that anchors it }
    Side: TImageWrap;
  end;

  { a footnote as placed: on Page, its lines (Y from the top of the text, X0 from the text area's left edge) start at Top }
  TNoteBox = record
    Page, No, Para, Offset: Integer;
    Text: string;
    Lines: TLineArray;
    H, Top: Integer;
  end;

  TLayout = class
  private
    FNoteList: array of TNoteBox;   { the footnotes of the document in order, with their lines; Page and Top are set after a pass }
    FReserve: array of Integer;     { per page: how much room the footnotes there take at the foot of the page }
    FCarry: TCarry;              { a floating picture the following paragraphs still wrap around }
    FUseCarry: Boolean;          { the paragraph just laid out wraps around the carried picture, for FCarryRem pixels }
    FCarryRem: Integer;
    FFloat: record               { the floating picture of the paragraph just laid out }
      Active: Boolean;
      Side: TImageWrap;
      W, H, Image, Offset: Integer;
      Zone: Integer;             { the height the text wraps for: the picture and a little room below it }
    end;
    FDoc: TRichDoc;
    FMeasure: TTextMeasurer;
    FPage, FCurY: Integer;      { pagination state while running }
    FCols, FColGap, FColIdx, FColOff: Integer;   { text columns: how many, the gap, the one being filled and how far it is from the first }
    FHasContent: Boolean;       { the current page already has a line }
    FOrgX, FColW: Integer;      { where the lines being laid out start and how wide they may be: the text area or a table cell }
    FCount: array[0..MaxListLevel] of Integer;      { list numbering: items so far at each level }
    FKind: array[0..MaxListLevel] of TListKind;     { and what kind of list they are in }
    FPrev: array[0..MaxListLevel] of Integer;       { the count a list at that level ended with: a later list can go on from it }
    function NoteNo(Para, Offset: Integer): Integer;
    function PageBottom: Integer;
    procedure BuildNotes;
    procedure RunPass;
    function FieldText(k: TFieldKind): UnicodeString;
    procedure StoryLayout(Story: TRichDoc; ANo, ATotal: Integer; out ALines: TLineArray; out H: Integer);
    function HasFloatRun(i: Integer): Boolean;
    function WrapEligible(i: Integer): Boolean;
    procedure ClearCarry;
    function Slot: Integer;
    procedure SetColumns(N, GapTw: Integer);
    procedure NotePageGeo;
    procedure NewPage;
    procedure NewPageForced;
    procedure LayoutPara(i: Integer; out Lines: TLineArray);
    procedure Place(i: Integer; var Lines: TLineArray);
    procedure PlaceTable(First, Last: Integer);
    procedure PlaceBlock(i: Integer);
  public
    Lines: TLineArray;
    Boxes: array of TBox;         { the cells of tables }
    Notes: array of TNoteBox;     { the footnotes as placed, with the page each is on }
    NoteSep: array of Integer;    { per page: the top of the foot of the page where the footnotes are, or 0 when there are none }
    Floats: array of TFloatBox;   { floating pictures: each sits at the top of its paragraph, text of that paragraph wraps beside it }
    ParaFirst: array of Integer;  { index of each paragraph's first line }
    PageCount: Integer;
    PageGeo: array of record Cols, ColW, Gap: Integer; end;    { per page: its text columns }
    PageW, PageH: Integer;
    MarginL, MarginR, MarginT, MarginB: Integer;   { the effective ones: room for a header and footer is included }
    HeaderH, FooterH: Integer;
    { Flat: lay the document out as one tall strip as wide as the text area of the page, without margins; used for
      headers and footers and for editing them }
    Flat: Boolean;
    PageNo, PageTotal: Integer;   { what the page number and page count fields show; 0 shows the placeholder }
    constructor Create(ADoc: TRichDoc; AMeasure: TTextMeasurer);
    procedure Run;
    function LineIndexOf(p: TDocPos): Integer;
    function XOfPos(const L: TLine; off: Integer): Integer;   { from the line's content start }
    function LineEndCaret(const L: TLine): Integer;           { the caret position for End on this line }
    function OffsetAtX(const L: TLine; rel: Integer): Integer; { paragraph offset nearest to rel (from the content start) }
    property Columns: Integer read FCols;
    function LineAtY(Page, y: Integer): Integer;              { the line at y on a page, or the nearest }
    function LineAtXY(Page, x, y: Integer): Integer;          { the same with tables: the line of the cell that is at x, y }
    { the header or footer for a given page: its lines (Y from the top of the story, X0 from the text area's left edge)
      and its height }
    procedure HeaderLines(ANo, ATotal: Integer; out ALines: TLineArray; out H: Integer);
    procedure FooterLines(ANo, ATotal: Integer; out ALines: TLineArray; out H: Integer);
  end;

function TwipsToPx(tw: Integer): Integer;

implementation

function ScriptAttrs(const a: TCharAttrs): TCharAttrs;
var
  px: Double;
begin
  Result := a;
  if not ((ffSuper in a.Flags) or (ffSub in a.Flags)) then Exit;
  px := a.SizeHalfPt / 2 * 96 / 72;
  if ffSuper in a.Flags then Result.Rise := Round(px * 0.33) else Result.Rise := -Round(px * 0.1);
  Result.SizeHalfPt := Max(2, a.SizeHalfPt * 2 div 3);
end;

function TwipsToPx(tw: Integer): Integer;
begin
  Result := Round(tw / 15);
end;

constructor TLayout.Create(ADoc: TRichDoc; AMeasure: TTextMeasurer);
begin
  inherited Create;
  FDoc := ADoc;
  FMeasure := AMeasure;
end;

{ the lines of one paragraph, without pages or Y }
procedure TLayout.LayoutPara(i: Integer; out Lines: TLineArray);
type
  TPiece = record
    IsTab: Boolean;
    W, DecW, X: Integer;
    Leader: TTabLeader;
  end;
  TAtom = record
    Text: UnicodeString;
    Start, SrcLen: Integer;      { the source characters it stands for }
    Attrs: TCharAttrs;
    IsField: Boolean;
    IsTab: Boolean;
    WFull, WTrim: Integer;       { measured width; without the spaces at the end }
    DecW: Integer;               { width of the text before a decimal point in it, -1 = none }
    Image, ImgW, ImgH: Integer;
    Link: string;
  end;
var
  st: TParaStyle;
  avail, indentL, firstL: Integer;
  atoms, cur: array of TAtom;
  firstLine: Boolean;
  nAtoms, ai, j, k, base, ws, we: Integer;
  a: TAtom;
  R: TRun;
  pct, bpad: Integer;
  marker: UnicodeString;
  markerX, lvl: Integer;
  mAttrs: TCharAttrs;
  flSide: TImageWrap;
  flW, flH, flImg, flOff, ins, yAcc: Integer;
  floatOk: Boolean;

  { how far the lines of the paragraph are pushed in from the floating picture: while they are beside it }
  function Inset: Integer;
  begin
    Result := 0;
    if (flSide = iwInline) or (yAcc >= flH + FloatGapV) then Exit;
    if flSide = iwLeft then Result := flW + FloatGap - indentL
    else Result := flW + FloatGap - TwipsToPx(st.RightIndent);
    if Result < 0 then Result := 0;
  end;

  { justified text: the room left on a line is shared out among its gaps between words. The segments are cut after
    each run of spaces, so every piece is placed on its own and drawing needs no change. }
  procedure Justify(var L: TLine; Slack: Integer);
  type
    TPiece = record
      S: TSeg;
      Gap: Boolean;
    end;
  var
    pcs: array of TPiece;
    n, b, e, gaps, g, share, rest, x, np, lastWord: Integer;
    sg: TSeg;
    t: UnicodeString;
    res: array of TSeg;
  begin
    np := 0;
    pcs := nil;
    for n := 0 to High(L.Segs) do
    begin
      sg := L.Segs[n];
      if (sg.Image <> 0) or sg.IsField or (Pos(' ', sg.Text) = 0) then
      begin
        SetLength(pcs, np + 1);
        pcs[np].S := sg;
        pcs[np].Gap := False;
        Inc(np);
        Continue;
      end;
      t := sg.Text;
      b := 1;
      while b <= Length(t) do
      begin
        e := b;
        while (e <= Length(t)) and (t[e] <> ' ') do Inc(e);        { the word }
        while (e <= Length(t)) and (t[e] = ' ') do Inc(e);         { and the spaces after it }
        SetLength(pcs, np + 1);
        pcs[np].S := sg;
        pcs[np].S.Text := Copy(t, b, e - b);
        pcs[np].S.StartOff := sg.StartOff + b - 1;
        pcs[np].S.EndOff := sg.StartOff + e - 1;
        pcs[np].S.W := FMeasure.Width(sg.Attrs, pcs[np].S.Text);
        pcs[np].Gap := t[e - 1] = ' ';
        Inc(np);
        b := e;
      end;
    end;
    { a gap only counts when something follows it on the line }
    lastWord := -1;
    for n := High(pcs) downto 0 do
      if (pcs[n].S.Image <> 0) or pcs[n].S.IsField or (Trim(string(pcs[n].S.Text)) <> '') then begin lastWord := n; Break; end;
    gaps := 0;
    for n := 0 to High(pcs) do
    begin
      if n >= lastWord then pcs[n].Gap := False;
      if pcs[n].Gap then Inc(gaps);
    end;
    if (gaps = 0) or (Slack <= 0) then Exit;
    share := Slack div gaps;
    rest := Slack mod gaps;
    SetLength(res, Length(pcs));
    x := 0;
    g := 0;
    for n := 0 to High(pcs) do
    begin
      res[n] := pcs[n].S;
      res[n].X := x;
      if pcs[n].Gap then
      begin
        Inc(res[n].W, share);
        if g < rest then Inc(res[n].W);
        Inc(g);
      end;
      Inc(x, res[n].W);
    end;
    L.Segs := res;
  end;

  { ---- tab stops: the stops of the paragraph in pixels from the left edge of the text area ---- }
  function ContentBase: Integer;
  begin
    if firstLine then Result := indentL + firstL else Result := indentL;
    if flSide = iwLeft then Inc(Result, ins);
  end;

  procedure TabStopAt(RelX: Integer; out Kind: TTabAlign; out Stop: Integer; out Lead: TTabLeader);
  var
    n, dt, last: Integer;
  begin
    last := 0;
    Lead := tlNone;
    for n := 0 to High(st.Tabs) do
    begin
      Stop := TwipsToPx(st.Tabs[n].Pos);
      if Stop > last then last := Stop;
      if Stop > RelX then begin Kind := st.Tabs[n].Align; Lead := st.Tabs[n].Leader; Exit; end;
    end;
    dt := TwipsToPx(DefaultTabTwips);
    if dt < 8 then dt := 8;
    if RelX < last then RelX := last;
    Stop := (RelX div dt + 1) * dt;
    Kind := taLeft;
  end;

  { puts the pieces of a line in place: the tabs take the width that brings the text after them to their stop }
  function PlaceX(var pc: array of TPiece; BaseRel: Integer): Integer;
  var
    n, j, x, fb, follow, dec, w, stop: Integer;
    kind: TTabAlign;
    lead: TTabLeader;
  begin
    x := 0;
    for n := 0 to High(pc) do
    begin
      pc[n].X := x;
      if not pc[n].IsTab then begin Inc(x, pc[n].W); Continue; end;
      TabStopAt(BaseRel + x, kind, stop, lead);
      pc[n].Leader := lead;
      follow := 0;
      dec := -1;
      for j := n + 1 to High(pc) do
      begin
        if pc[j].IsTab then Break;
        if (dec < 0) and (pc[j].DecW >= 0) then dec := follow + pc[j].DecW;
        Inc(follow, pc[j].W);
      end;
      if dec < 0 then dec := follow;
      case kind of
        taCenter: w := stop - follow div 2 - (BaseRel + x);
        taRight: w := stop - follow - (BaseRel + x);
        taDecimal: w := stop - dec - (BaseRel + x);
      else w := stop - (BaseRel + x);
      end;
      if w < 1 then w := 1;
      pc[n].W := w;
      Inc(x, w);
    end;
    Result := x;
  end;

  { the characters that fill a tab with a leader }
  procedure MakeLeader(var Sg: TSeg; Lead: TTabLeader);
  var
    ch: UnicodeString;
    cw, k, q: Integer;
  begin
    case Lead of
      tlDots: ch := '.';
      tlDashes: ch := '-';
    else ch := '_';
    end;
    cw := FMeasure.Width(Sg.Attrs, ch);
    if cw < 1 then Exit;
    k := (Sg.W - 2) div cw;
    if k < 1 then Exit;
    Sg.Leader := '';
    for q := 1 to k do Sg.Leader := Sg.Leader + ch;
    Sg.LeaderX := Sg.W - k * cw;
  end;

  procedure MeasureAtom(var At: TAtom);
  var
    n: Integer;
  begin
    At.DecW := -1;
    if At.Image <> 0 then begin At.WFull := At.ImgW; At.WTrim := At.ImgW; Exit; end;
    if At.IsTab then begin At.WFull := 0; At.WTrim := 0; Exit; end;
    At.WFull := FMeasure.Width(At.Attrs, At.Text);
    n := Length(At.Text);
    while (n > 0) and (At.Text[n] = ' ') do Dec(n);
    At.WTrim := FMeasure.Width(At.Attrs, Copy(At.Text, 1, n));
    if not At.IsField then
    begin
      n := Pos('.', At.Text);
      if n > 0 then At.DecW := FMeasure.Width(At.Attrs, Copy(At.Text, 1, n - 1));
    end;
  end;

  { where a line made of these atoms ends; the spaces at the end of the last one do not count }
  function EndX(const Lst: array of TAtom; TrimLast: Boolean): Integer;
  var
    pc: array of TPiece;
    n: Integer;
  begin
    SetLength(pc, Length(Lst));
    for n := 0 to High(Lst) do
    begin
      pc[n].IsTab := Lst[n].IsTab;
      pc[n].W := Lst[n].WFull;
      pc[n].DecW := Lst[n].DecW;
    end;
    if TrimLast and (Length(pc) > 0) and not pc[High(pc)].IsTab then pc[High(pc)].W := Lst[High(Lst)].WTrim;
    Result := PlaceX(pc, ContentBase);
  end;

  procedure Flush(IsLast: Boolean);
  var
    L: TLine;
    n, m, maxAsc, maxDesc, fontAsc, contentW, extra, asc, desc: Integer;
    sg: TSeg;
    merged, hasTab: Boolean;
    pcs: array of TPiece;
  begin
    L := Default(TLine);
    L.Para := i;
    L.Last := IsLast;
    for n := 0 to High(cur) do
    begin
      merged := False;
      m := Length(L.Segs) - 1;
      if (m >= 0) and (L.Segs[m].EndOff = cur[n].Start) and AttrsEqual(L.Segs[m].Attrs, cur[n].Attrs) and
         (L.Segs[m].Link = cur[n].Link) and not cur[n].IsField and not L.Segs[m].IsField then
      begin
        L.Segs[m].Text := L.Segs[m].Text + cur[n].Text;
        L.Segs[m].EndOff := cur[n].Start + cur[n].SrcLen;
        merged := True;
      end;
      if not merged then
      begin
        SetLength(L.Segs, m + 2);
        L.Segs[m + 1].StartOff := cur[n].Start;
        L.Segs[m + 1].EndOff := cur[n].Start + cur[n].SrcLen;
        L.Segs[m + 1].Text := cur[n].Text;
        L.Segs[m + 1].Attrs := cur[n].Attrs;
        L.Segs[m + 1].IsField := cur[n].IsField;
        L.Segs[m + 1].IsTab := cur[n].IsTab;
        L.Segs[m + 1].Image := cur[n].Image;
        L.Segs[m + 1].ImgH := cur[n].ImgH;
        if cur[n].Image <> 0 then L.Segs[m + 1].W := cur[n].ImgW;
        L.Segs[m + 1].Link := cur[n].Link;
      end;
    end;
    maxAsc := 0;
    maxDesc := 0;
    fontAsc := 0;
    hasTab := False;
    for n := 0 to High(L.Segs) do
    begin
      FMeasure.Metrics(L.Segs[n].Attrs, asc, desc);
      if asc > fontAsc then fontAsc := asc;
      if desc > maxDesc then maxDesc := desc;
      if L.Segs[n].Image <> 0 then
      begin
        { a picture stands on the baseline }
        if L.Segs[n].ImgH > maxAsc then maxAsc := L.Segs[n].ImgH;
      end
      else if not L.Segs[n].IsTab then L.Segs[n].W := FMeasure.Width(L.Segs[n].Attrs, L.Segs[n].Text)
      else hasTab := True;
    end;
    if Length(L.Segs) = 0 then
    begin
      { empty paragraph: the height of its remembered attributes }
      FMeasure.Metrics(FDoc.ResolveRun(i, 0), maxAsc, maxDesc);
    end;
    if fontAsc > maxAsc then maxAsc := fontAsc;
    { the tabs; the spaces at the end of the line do not count for where things stand }
    SetLength(pcs, Length(L.Segs));
    for n := 0 to High(L.Segs) do
    begin
      pcs[n].IsTab := L.Segs[n].IsTab;
      pcs[n].Leader := tlNone;
      pcs[n].W := L.Segs[n].W;
      pcs[n].DecW := -1;
      if (L.Segs[n].Image = 0) and not L.Segs[n].IsField then
      begin
        k := Pos('.', L.Segs[n].Text);
        if k > 0 then pcs[n].DecW := FMeasure.Width(L.Segs[n].Attrs, Copy(L.Segs[n].Text, 1, k - 1));
      end;
    end;
    if Length(pcs) > 0 then
    begin
      sg := L.Segs[High(L.Segs)];
      if (sg.Image = 0) and not sg.IsTab then
      begin
        k := Length(sg.Text);
        while (k > 0) and (sg.Text[k] = ' ') do Dec(k);
        pcs[High(pcs)].W := FMeasure.Width(sg.Attrs, Copy(sg.Text, 1, k));
      end;
    end;
    contentW := PlaceX(pcs, ContentBase);
    for n := 0 to High(L.Segs) do
    begin
      L.Segs[n].X := pcs[n].X;
      if L.Segs[n].IsTab then
      begin
        L.Segs[n].W := pcs[n].W;
        if pcs[n].Leader <> tlNone then MakeLeader(L.Segs[n], pcs[n].Leader);
      end;
    end;
    extra := (fontAsc + maxDesc) * (pct - 100) div 100;
    L.Asc := maxAsc + extra;
    L.H := maxAsc + maxDesc + extra;
    if Length(L.Segs) > 0 then
    begin
      L.StartOff := L.Segs[0].StartOff;
      L.EndOff := L.Segs[High(L.Segs)].EndOff;
    end;
    if firstLine and (marker <> '') then
    begin
      L.Marker := marker;
      L.MarkerAttrs := mAttrs;
      L.MarkerX := markerX;
    end;
    L.BoxL := FOrgX;
    L.BoxR := FOrgX + FColW;
    if firstLine then L.X0 := FOrgX + indentL + firstL else L.X0 := FOrgX + indentL;
    if (st.Align = pgJustify) and not IsLast and (Length(L.Segs) > 0) and not hasTab then
    begin
      if firstLine then k := avail - ins - firstL else k := avail - ins;
      Justify(L, k - contentW);
    end;
    case st.Align of
      pgCenter: Inc(L.X0, (avail - ins - contentW) div 2);
      pgRight: Inc(L.X0, avail - ins - contentW);
    end;
    if flSide = iwLeft then begin Inc(L.X0, ins); if L.Marker <> '' then Inc(L.MarkerX, ins); end;
    SetLength(Lines, Length(Lines) + 1);
    Lines[High(Lines)] := L;
    Inc(yAcc, L.H);
    ins := Inset;
    firstLine := False;
    cur := nil;
  end;

begin
  Lines := nil;
  FFloat.Active := False;
  flSide := iwInline;
  flW := 0; flH := 0; flImg := 0; flOff := 0; ins := 0; yAcc := 0;
  st := FDoc.ParaStyle(i);
  pct := st.LinePercent;
  if pct < 50 then pct := 100;
  bpad := 0;
  { in a table cell a shade is the background of the cell (drawn with the cell), so it takes no room }
  if (st.Borders <> []) or ((st.Shade <> 0) and not FDoc.InTable(i)) then bpad := 5;       { the text keeps off its lines and shading }
  indentL := TwipsToPx(st.LeftIndent) + bpad;
  firstL := TwipsToPx(st.FirstIndent);
  marker := '';
  if st.ListKind = lkNone then
  begin
    for k := 0 to MaxListLevel do if FCount[k] > 0 then FPrev[k] := FCount[k];
    FillChar(FCount, SizeOf(FCount), 0);
    FillChar(FKind, SizeOf(FKind), 0);
  end
  else
  begin
    { a list item: indented by its level with the marker hanging in front of the text; its own first-line indent is not used }
    lvl := st.ListLevel;
    if lvl < 0 then lvl := 0;
    if lvl > MaxListLevel then lvl := MaxListLevel;
    for k := lvl + 1 to MaxListLevel do
    begin
      if FCount[k] > 0 then FPrev[k] := FCount[k];
      FCount[k] := 0;
      FKind[k] := lkNone;
    end;
    if FKind[lvl] <> st.ListKind then
    begin
      if FCount[lvl] > 0 then FPrev[lvl] := FCount[lvl];
      FCount[lvl] := 0;
    end;
    FKind[lvl] := st.ListKind;
    if st.ListStart > 0 then FCount[lvl] := st.ListStart - 1             { numbering starts again here }
    else if (st.ListStart < 0) and (FCount[lvl] = 0) then FCount[lvl] := FPrev[lvl];   { goes on after text between }
    Inc(FCount[lvl]);
    indentL := indentL + TwipsToPx(ListIndent * (lvl + 1));
    firstL := 0;
    marker := ListMarker(st.ListKind, lvl, FCount[lvl], st.ListFormat, st.ListBullet);
    mAttrs := FDoc.ResolveRun(i, 0);
    mAttrs.Flags := mAttrs.Flags - [ffUnderline, ffStrike];
    markerX := FOrgX + indentL - TwipsToPx(ListIndent);
    k := FMeasure.Width(mAttrs, marker);
    if k + 4 > TwipsToPx(ListIndent) then markerX := FOrgX + indentL - k - 4;
  end;
  avail := FColW - indentL - TwipsToPx(st.RightIndent) - bpad;
  if avail < 40 then avail := 40;
  firstLine := True;
  cur := nil;
  atoms := nil;
  floatOk := (not Flat) and not FDoc.InTable(i);
  FUseCarry := False;
  if FCarry.Active and floatOk and (FCarry.Page = Slot) and WrapEligible(i) and not HasFloatRun(i) then
  begin
    { still beside a picture of an earlier paragraph: the first lines make room for it }
    k := FCurY + TwipsToPx(st.SpaceBefore);
    if FCarry.Bottom > k then
    begin
      flSide := FCarry.Side;
      flW := FCarry.W;
      flH := FCarry.Bottom - k - FloatGapV;
      FCarryRem := FCarry.Bottom - k;
      FUseCarry := True;
    end;
  end;
  { atoms: a word plus the spaces after it, never crossing a run }
  base := 0;
  for j := 0 to FDoc.RunCount(i) - 1 do
  begin
    R := FDoc.Run(i, j);
    if (R.Fmt.Image <> 0) and (R.Fmt.Wrap <> iwInline) and floatOk and (flSide = iwInline) then
    begin
      { the first floating picture of the paragraph: no room in the line, it is placed at the top of the paragraph }
      flSide := R.Fmt.Wrap;
      flImg := R.Fmt.Image;
      flOff := base;
      flW := TwipsToPx(R.Fmt.ImgW);
      flH := TwipsToPx(R.Fmt.ImgH);
      if flW < 4 then flW := 4;
      if flH < 4 then flH := 4;
      { at most half the width of the text, and not taller than the room on a page }
      if flW > avail div 2 then begin flH := flH * (avail div 2) div flW; flW := avail div 2; end;
      k := PageH - MarginT - MarginB - 2 * FloatGapV;
      if (k > 0) and (flH > k) then begin flW := flW * k div flH; flH := k; end;
      if flW < 4 then flW := 4;
      if flH < 4 then flH := 4;
      SetLength(atoms, Length(atoms) + 1);
      with atoms[High(atoms)] do
      begin
        Text := '';
        Start := base;
        SrcLen := Length(R.Text);
        IsField := True;
        Image := 0;
        Link := R.Fmt.Link;
        Attrs := ScriptAttrs(FDoc.ResolveRun(i, j));
      end;
      Inc(base, Length(R.Text));
      Continue;
    end;
    if R.Fmt.Image <> 0 then
    begin
      SetLength(atoms, Length(atoms) + 1);
      with atoms[High(atoms)] do
      begin
        Text := UnicodeString(ImageChar);
        Start := base;
        SrcLen := Length(R.Text);
        IsField := True;
        Image := R.Fmt.Image;
        ImgW := TwipsToPx(R.Fmt.ImgW);
        ImgH := TwipsToPx(R.Fmt.ImgH);
        if ImgW < 4 then ImgW := 4;
        if ImgH < 4 then ImgH := 4;
        { never wider than the line or taller than the page: the picture is made smaller, keeping its shape }
        if ImgW > avail - firstL then
        begin
          ImgH := ImgH * (avail - firstL) div ImgW;
          ImgW := avail - firstL;
        end;
        k := PageH - MarginT - MarginB;
        if (not Flat) and (k > 0) and (ImgH > k) then
        begin
          ImgW := ImgW * k div ImgH;
          ImgH := k;
        end;
        if ImgW < 4 then ImgW := 4;
        if ImgH < 4 then ImgH := 4;
        Link := R.Fmt.Link;
        Attrs := ScriptAttrs(FDoc.ResolveRun(i, j));
      end;
      Inc(base, Length(R.Text));
      Continue;
    end;
    if R.Fmt.Field <> fkNone then
    begin
      SetLength(atoms, Length(atoms) + 1);
      with atoms[High(atoms)] do
      begin
        if R.Fmt.Field = fkNote then
        begin
          Text := UnicodeString(IntToStr(NoteNo(i, base)));
          Attrs := FDoc.ResolveRun(i, j);
          Include(Attrs.Flags, ffSuper);
          Attrs := ScriptAttrs(Attrs);
        end
        else
        begin
          Text := FieldText(R.Fmt.Field);
          Attrs := ScriptAttrs(FDoc.ResolveRun(i, j));
        end;
        Start := base;
        SrcLen := Length(R.Text);
        IsField := True;
        Link := R.Fmt.Link;
      end;
      Inc(base, Length(R.Text));
      Continue;
    end;
    k := 1;
    while k <= Length(R.Text) do
    begin
      ws := k;
      if R.Text[k] = #9 then Inc(k)
      else
      begin
        while (k <= Length(R.Text)) and (R.Text[k] <> ' ') and (R.Text[k] <> #9) do Inc(k);
        while (k <= Length(R.Text)) and (R.Text[k] = ' ') do Inc(k);
      end;
      SetLength(atoms, Length(atoms) + 1);
      with atoms[High(atoms)] do
      begin
        Text := Copy(R.Text, ws, k - ws);
        Start := base + ws - 1;
        SrcLen := k - ws;
        IsTab := Text = #9;
        IsField := IsTab;
        Link := R.Fmt.Link;
        Attrs := ScriptAttrs(FDoc.ResolveRun(i, j));
      end;
    end;
    Inc(base, Length(R.Text));
  end;
  { measure the atoms once }
  for ai := 0 to High(atoms) do MeasureAtom(atoms[ai]);
  ai := 0;
  nAtoms := Length(atoms);
  ins := Inset;
  while ai < nAtoms do
  begin
    a := atoms[ai];
    if firstLine then we := avail - ins - firstL else we := avail - ins;
    SetLength(cur, Length(cur) + 1);
    cur[High(cur)] := a;
    k := EndX(cur, True);
    SetLength(cur, Length(cur) - 1);
    if (k > we) and (Length(cur) > 0) then
    begin
      Flush(False);
      Continue;
    end;
    if (k > we) and (Length(cur) = 0) and (Length(a.Text) > 1) and not a.IsField then
    begin
      { a word wider than a line: cut it at the last character that fits }
      k := 1;
      while (k < Length(a.Text)) and (FMeasure.Width(a.Attrs, Copy(a.Text, 1, k + 1)) <= we) do Inc(k);
      SetLength(cur, 1);
      cur[0].Text := Copy(a.Text, 1, k);
      cur[0].Start := a.Start;
      cur[0].SrcLen := k;
      cur[0].IsField := False;
      cur[0].IsTab := False;
      cur[0].Link := a.Link;
      cur[0].Attrs := a.Attrs;
      MeasureAtom(cur[0]);
      atoms[ai].Text := Copy(a.Text, k + 1, Length(a.Text));
      atoms[ai].Start := a.Start + k;
      atoms[ai].SrcLen := Length(atoms[ai].Text);
      MeasureAtom(atoms[ai]);
      Flush(False);
      Continue;
    end;
    SetLength(cur, Length(cur) + 1);
    cur[High(cur)] := a;
    Inc(ai);
  end;
  Flush(True);
  if bpad > 0 then
  begin
    { the box round the paragraph: every line knows it; the first and last are taller by the room inside the lines }
    for k := 0 to High(Lines) do
    begin
      Lines[k].BdL := FOrgX + TwipsToPx(st.LeftIndent);
      Lines[k].BdR := FOrgX + FColW - TwipsToPx(st.RightIndent);
      Lines[k].Bd := st.Borders - [bsTop, bsBottom];
      Lines[k].BdColor := st.BorderColor;
      if not FDoc.InTable(i) then Lines[k].Shade := st.Shade;
    end;
    if High(Lines) >= 0 then
    begin
      if bsTop in st.Borders then Include(Lines[0].Bd, bsTop);
      if bsBottom in st.Borders then Include(Lines[High(Lines)].Bd, bsBottom);
      Inc(Lines[0].H, bpad);
      Inc(Lines[0].Asc, bpad);
      Inc(Lines[High(Lines)].H, bpad);
    end;
  end;
  if (flSide <> iwInline) and not FUseCarry then
  begin
    FFloat.Active := True;
    FFloat.Side := flSide;
    FFloat.W := flW;
    FFloat.H := flH;
    FFloat.Image := flImg;
    FFloat.Offset := flOff;
    FFloat.Zone := flH + FloatGapV;
  end;
end;

function TLayout.FieldText(k: TFieldKind): UnicodeString;
begin
  if PageNo <= 0 then Exit(UnicodeString(FieldChar));
  case k of
    fkPage: Result := UnicodeString(IntToStr(PageNo));
    fkPages: Result := UnicodeString(IntToStr(PageTotal));
  else
    Result := UnicodeString(FieldChar);
  end;
end;

procedure TLayout.StoryLayout(Story: TRichDoc; ANo, ATotal: Integer; out ALines: TLineArray; out H: Integer);
var
  t: TLayout;
begin
  ALines := nil;
  H := 0;
  if (Story = nil) or Story.IsEmpty then Exit;
  t := TLayout.Create(Story, FMeasure);
  try
    t.Flat := True;
    t.PageNo := ANo;
    t.PageTotal := ATotal;
    t.Run;
    ALines := t.Lines;
    H := t.PageH;
  finally
    t.Free;
  end;
end;

procedure TLayout.HeaderLines(ANo, ATotal: Integer; out ALines: TLineArray; out H: Integer);
begin
  StoryLayout(FDoc.HeaderFor(ANo), ANo, ATotal, ALines, H);
end;

procedure TLayout.FooterLines(ANo, ATotal: Integer; out ALines: TLineArray; out H: Integer);
begin
  StoryLayout(FDoc.FooterFor(ANo), ANo, ATotal, ALines, H);
end;

{ is a floating picture anchored in this paragraph (and are floats possible here) }
function TLayout.HasFloatRun(i: Integer): Boolean;
var
  j: Integer;
begin
  Result := False;
  if Flat or FDoc.InTable(i) then Exit;
  for j := 0 to FDoc.RunCount(i) - 1 do
    if (FDoc.Run(i, j).Fmt.Image <> 0) and (FDoc.Run(i, j).Fmt.Wrap <> iwInline) then Exit(True);
end;

{ ordinary paragraphs wrap around a picture of an earlier one; headings, list items, pictures in the line, page breaks and tables do not }
function TLayout.WrapEligible(i: Integer): Boolean;
var
  st: TParaStyle;
  j: Integer;
begin
  st := FDoc.ParaStyle(i);
  Result := (not st.BreakBefore) and (st.ListKind = lkNone) and (FDoc.StyleOutline(FDoc.ParaStyleName(i)) = 0);
  for j := 0 to FDoc.RunCount(i) - 1 do
    if FDoc.Run(i, j).Fmt.Image <> 0 then Result := False;
end;

{ what cannot wrap starts below the picture }
procedure TLayout.ClearCarry;
begin
  if FCarry.Active and (FCarry.Page = Slot) and (FCurY < FCarry.Bottom) then FCurY := FCarry.Bottom;
  FCarry.Active := False;
end;

procedure TLayout.PlaceBlock(i: Integer);
var
  tf, tl, k2, zh: Integer;
  pl: TLineArray;
begin
  if FDoc.TableExtent(i, tf, tl) then
  begin
    ClearCarry;
    PlaceTable(tf, tl);
  end
  else
  begin
    if HasFloatRun(i) or not WrapEligible(i) then ClearCarry;
    LayoutPara(i, pl);
    if FUseCarry then
    begin
      { the lines beside the picture have to fit on its page, else the paragraph is laid out without wrapping }
      k2 := 0;
      zh := 0;
      while (k2 < Length(pl)) and (zh < FCarryRem) do begin Inc(zh, pl[k2].H); Inc(k2); end;
      if FCurY + TwipsToPx(FDoc.ParaStyle(i).SpaceBefore) + zh > PageH - MarginB then
      begin
        FCarry.Active := False;
        LayoutPara(i, pl);
      end;
    end;
    Place(i, pl);
  end;
end;

function TLayout.NoteNo(Para, Offset: Integer): Integer;
var
  k: Integer;
begin
  for k := 0 to High(FNoteList) do
    if (FNoteList[k].Para = Para) and (FNoteList[k].Offset = Offset) then Exit(FNoteList[k].No);
  Result := 0;
end;

function TLayout.PageBottom: Integer;
begin
  Result := PageH - MarginB;
  if FPage <= High(FReserve) then Dec(Result, FReserve[FPage]);
end;

{ find the footnotes and lay out the text of each; their page comes later }
procedure TLayout.BuildNotes;
var
  i, j, off, n: Integer;
  d: TRichDoc;
  ls: TLineArray;
  h: Integer;
  R: TRun;
  np: TCharProps;
begin
  FNoteList := nil;
  np := Default(TCharProps);
  np.Has := [cfSize];
  np.SizeHalfPt := 20;
  if Flat then Exit;
  n := 0;
  for i := 0 to FDoc.ParaCount - 1 do
  begin
    off := 0;
    for j := 0 to High(FDoc.ParaAt(i).Runs) do
    begin
      R := FDoc.ParaAt(i).Runs[j];
      if R.Fmt.Field = fkNote then
      begin
        Inc(n);
        SetLength(FNoteList, n);
        with FNoteList[n - 1] do
        begin
          No := n;
          Para := i;
          Offset := off;
          Text := R.Fmt.Note;
          Page := 0;
        end;
        { the note is its own small document, a size smaller than the text }
        d := TRichDoc.Create;
        try
          d.PageSetup := FDoc.PageSetup;
          d.SetPlainText(UnicodeString(IntToStr(n) + ' ' + R.Fmt.Note));
          d.ApplyChar(DocPos(0, 0), DocPos(0, d.ParaLength(0)), np, []);
          StoryLayout(d, 0, 0, ls, h);
        finally
          d.Free;
        end;
        FNoteList[n - 1].Lines := ls;
        FNoteList[n - 1].H := h;
      end;
      Inc(off, Length(R.Text));
    end;
  end;
end;

procedure TLayout.Run;
var
  pass, p, k, n, t, need: Integer;
  changed: Boolean;
  Used: array of Integer;
begin
  BuildNotes;
  FReserve := nil;
  Notes := nil;
  NoteSep := nil;
  for pass := 0 to 5 do
  begin
    RunPass;
    if Length(FNoteList) = 0 then Break;
    { which page is each marker on; the room each page needs for its notes }
    Used := nil;
    SetLength(Used, PageCount + 1);
    for k := 0 to High(FNoteList) do
    begin
      FNoteList[k].Page := 0;
      for n := 0 to High(Lines) do
        if (Lines[n].Para = FNoteList[k].Para) and not Lines[n].Repeated and (Lines[n].StartOff <= FNoteList[k].Offset) and
           ((FNoteList[k].Offset < Lines[n].EndOff) or (Lines[n].Last and (FNoteList[k].Offset <= Lines[n].EndOff))) then
        begin
          FNoteList[k].Page := Lines[n].Page;
          Break;
        end;
      if FNoteList[k].Page > High(Used) then Continue;
      if Used[FNoteList[k].Page] = 0 then Inc(Used[FNoteList[k].Page], NoteGapH);
      Inc(Used[FNoteList[k].Page], FNoteList[k].H);
    end;
    changed := False;
    if Length(FReserve) < Length(Used) then SetLength(FReserve, Length(Used));
    for p := 0 to High(Used) do
    begin
      { never more than most of the page; and the room only grows, so that the passes settle }
      need := Min(Used[p], (PageH - MarginT - MarginB) * 3 div 5);
      if need > FReserve[p] then begin FReserve[p] := need; changed := True; end;
    end;
    if not changed then Break;
  end;
  { where the notes go: stacked at the foot of the page, the first at the top }
  SetLength(NoteSep, PageCount);
  Notes := nil;
  for p := 0 to PageCount - 1 do
  begin
    t := 0;
    for k := 0 to High(FNoteList) do
      if FNoteList[k].Page = p then Inc(t, FNoteList[k].H);
    if t = 0 then Continue;
    NoteSep[p] := PageH - MarginB - t - NoteGapH + 4;
    t := NoteSep[p] + NoteGapH - 4;
    for k := 0 to High(FNoteList) do
      if FNoteList[k].Page = p then
      begin
        FNoteList[k].Top := t;
        Inc(t, FNoteList[k].H);
        SetLength(Notes, Length(Notes) + 1);
        Notes[High(Notes)] := FNoteList[k];
      end;
  end;
end;

procedure TLayout.RunPass;
var
  i, j, k, n, tf, tl, attempt, sLines, sBoxes, sFloats, sPage, sCol, sY: Integer;
  starts: array of Integer;
  more, broken, sHas: Boolean;
  sCount: array[0..MaxListLevel] of Integer;
  sKind: array[0..MaxListLevel] of TListKind;
  sPrev: array[0..MaxListLevel] of Integer;
  sCarry: TCarry;
  pl, tmp: TLineArray;
  ps: TPageSetup;
begin
  ps := FDoc.PageSetup;
  PageW := TwipsToPx(ps.Width);
  PageH := TwipsToPx(ps.Height);
  MarginL := TwipsToPx(ps.MarginLeft);
  MarginR := TwipsToPx(ps.MarginRight);
  MarginT := TwipsToPx(ps.MarginTop);
  MarginB := TwipsToPx(ps.MarginBottom);
  HeaderH := 0;
  FooterH := 0;
  if Flat then
  begin
    PageW := PageW - MarginL - MarginR;
    MarginL := 0; MarginR := 0; MarginT := 0; MarginB := 0;
    PageH := 1 shl 24;
  end
  else
  begin
    { a header or footer pushes the text away from the page edge; sized with a wide sample number }
    { the room is the same on every page: that of the tallest header (or footer) of any of the page kinds }
    for k := 0 to High(FDoc.HeaderStories) do
    begin
      StoryLayout(FDoc.HeaderStories[k], 888, 888, tmp, n);
      if n > HeaderH then HeaderH := n;
    end;
    if HeaderH > 0 then
      if TwipsToPx(ps.HeaderDistance) + HeaderH > MarginT then MarginT := TwipsToPx(ps.HeaderDistance) + HeaderH;
    for k := 0 to High(FDoc.FooterStories) do
    begin
      StoryLayout(FDoc.FooterStories[k], 888, 888, tmp, n);
      if n > FooterH then FooterH := n;
    end;
    if FooterH > 0 then
      if TwipsToPx(ps.FooterDistance) + FooterH > MarginB then MarginB := TwipsToPx(ps.FooterDistance) + FooterH;
  end;
  Lines := nil;
  Floats := nil;
  FillChar(FCount, SizeOf(FCount), 0);
  FillChar(FKind, SizeOf(FKind), 0);
  FillChar(FPrev, SizeOf(FPrev), 0);
  FCarry.Active := False;
  SetLength(ParaFirst, FDoc.ParaCount);
  FPage := 0;
  FCurY := MarginT;
  FHasContent := False;
  Boxes := nil;
  FOrgX := MarginL;
  PageGeo := nil;
  SetColumns(ps.Columns, ps.ColumnGap);
  i := 0;
  while i < FDoc.ParaCount do
  begin
    { a new section starts on a new page, with its own number of columns }
    if (not Flat) and (FDoc.ParaStyle(i).SectCols > 0) then
    begin
      if FHasContent or (FColIdx > 0) then NewPageForced;
      SetColumns(FDoc.ParaStyle(i).SectCols, ps.ColumnGap);
      ClearCarry;
      NotePageGeo;
    end;
    { a block is a paragraph or a table; blocks that are to stay with the next one form a group that is placed whole:
      if the group would be split between two of its blocks, it starts again on the next page }
    SetLength(starts, 0);
    j := i;
    repeat
      SetLength(starts, Length(starts) + 1);
      starts[High(starts)] := j;
      if FDoc.TableExtent(j, tf, tl) then k := tl + 1 else k := j + 1;
      more := FDoc.ParaStyle(j).KeepNext and (k < FDoc.ParaCount) and (FDoc.ParaStyle(k).SectCols = 0);
      j := k;
    until not more;
    sLines := Length(Lines);
    sBoxes := Length(Boxes);
    sFloats := Length(Floats);
    sPage := FPage;
    sCol := FColIdx;
    sY := FCurY;
    sHas := FHasContent;
    sCount := FCount;
    sKind := FKind;
    sPrev := FPrev;
    sCarry := FCarry;
    for attempt := 0 to 1 do
    begin
      for k := 0 to High(starts) do PlaceBlock(starts[k]);
      broken := False;
      for k := 1 to High(starts) do
      begin
        n := ParaFirst[starts[k]];
        if (n > 0) and (n < Length(Lines)) and (Lines[n].Page <> Lines[n - 1].Page) then broken := True;
      end;
      if (not broken) or (not sHas) or (attempt = 1) then Break;
      { undo the placing and go to a fresh page }
      SetLength(Lines, sLines);
      SetLength(Boxes, sBoxes);
      SetLength(Floats, sFloats);
      FPage := sPage;
      FColIdx := sCol;
      FColOff := sCol * (FColW + FColGap);
      FCurY := sY;
      FHasContent := sHas;
      FCount := sCount;
      FKind := sKind;
      FPrev := sPrev;
      FCarry := sCarry;
      NewPage;
      sHas := False;
      sLines := Length(Lines);
      sBoxes := Length(Boxes);
      sFloats := Length(Floats);
      sPage := FPage;
      sCol := FColIdx;
      sY := FCurY;
      sCount := FCount;
      sKind := FKind;
      sPrev := FPrev;
    end;
    i := j;
  end;
  PageCount := FPage + 1;
  if Flat then
  begin
    PageH := FCurY;
    if PageH < 1 then PageH := 1;
  end;
end;

{ N columns with GapTw between them, from the first; the page keeps what it is told, for finding the column of a point }
procedure TLayout.SetColumns(N, GapTw: Integer);
begin
  FColW := PageW - MarginL - MarginR;
  FCols := 1;
  FColGap := 0;
  FColIdx := 0;
  FColOff := 0;
  if (not Flat) and (N > 1) then
  begin
    FCols := Min(N, 6);
    FColGap := TwipsToPx(GapTw);
    if FColGap <= 0 then FColGap := TwipsToPx(720);
    { the columns have to keep some room }
    while (FCols > 1) and ((FColW - (FCols - 1) * FColGap) div FCols < 60) do Dec(FCols);
    FColW := (FColW - (FCols - 1) * FColGap) div FCols;
  end;
  NotePageGeo;
end;

procedure TLayout.NotePageGeo;
begin
  if FPage >= Length(PageGeo) then SetLength(PageGeo, FPage + 1);
  PageGeo[FPage].Cols := FCols;
  PageGeo[FPage].ColW := FColW;
  PageGeo[FPage].Gap := FColGap;
end;

function TLayout.Slot: Integer;
begin
  Result := FPage * FCols + FColIdx;
end;

{ the next column, or the next page after the last column }
procedure TLayout.NewPage;
begin
  if FColIdx < FCols - 1 then Inc(FColIdx)
  else begin FColIdx := 0; Inc(FPage); end;
  FColOff := FColIdx * (FColW + FColGap);
  FCurY := MarginT;
  FHasContent := False;
  NotePageGeo;
end;

{ always a new page ("page break before") }
procedure TLayout.NewPageForced;
begin
  FColIdx := FCols - 1;
  NewPage;
end;

{ put the lines of paragraph i on pages }
procedure TLayout.Place(i: Integer; var Lines: TLineArray);
var
  st: TParaStyle;
  n, idx, f, bottom, y, k, zn, zoneH: Integer;
begin
  st := FDoc.ParaStyle(i);
  n := Length(Lines);
  bottom := PageBottom;
  if st.BreakBefore and FHasContent then NewPageForced
  else if st.ColBreak and FHasContent then NewPage;
  Inc(FCurY, TwipsToPx(st.SpaceBefore));
  { the lines beside a floating picture stay on one page with it }
  zn := 0;
  if FFloat.Active then
  begin
    zoneH := 0;
    while (zn < n) and (zoneH < FFloat.Zone) do begin Inc(zoneH, Lines[zn].H); Inc(zn); end;
    if zoneH < FFloat.Zone then zoneH := FFloat.Zone;
    if FHasContent and (FCurY + zoneH > bottom) then begin NewPage; end;
  end
  else if FUseCarry then
  begin
    zoneH := 0;
    while (zn < n) and (zoneH < FCarryRem) do begin Inc(zoneH, Lines[zn].H); Inc(zn); end;
  end;
  ParaFirst[i] := Length(Self.Lines);
  idx := 0;
  while idx < n do
  begin
    { how many of the remaining lines fit on this page }
    bottom := PageBottom;
    f := 0;
    y := FCurY;
    while (idx + f < n) and (y + Lines[idx + f].H <= bottom) do
    begin
      Inc(y, Lines[idx + f].H);
      Inc(f);
    end;
    if idx + f < n then
    begin
      { the paragraph has to break; keep two lines together at both ends where there are enough lines }
      if (idx = 0) and (f = 1) and (n >= 2) and FHasContent then f := 0           { orphan: lone first line }
      else if n - idx - f = 1 then                                                 { widow: lone last line }
      begin
        if f >= 3 then Dec(f)
        else if (f = 2) and (idx = 0) and FHasContent then f := 0;
      end;
      if FFloat.Active and (idx = 0) and (f < zn) and (f > 0) then f := 0;
      if FUseCarry and (idx = 0) and (f < zn) then f := zn;
      if f = 0 then
      begin
        if FHasContent then begin NewPage; Continue; end;
        f := Max(1, zn);        { at the top of a page at least one line goes, however tall }
      end;
    end;
    for k := idx to idx + f - 1 do
    begin
      Lines[k].Page := FPage;
      Lines[k].Column := FColIdx;
      Lines[k].Y := FCurY;
      Inc(Lines[k].X0, FColOff);
      Inc(Lines[k].BoxL, FColOff);
      Inc(Lines[k].BoxR, FColOff);
      Inc(Lines[k].BdL, FColOff);
      Inc(Lines[k].BdR, FColOff);
      Inc(Lines[k].MarkerX, FColOff);
      if (k = 0) and FFloat.Active then
      begin
        SetLength(Floats, Length(Floats) + 1);
        with Floats[High(Floats)] do
        begin
          Page := FPage;
          Column := FColIdx;
          Y := FCurY;
          W := FFloat.W;
          H := FFloat.H;
          if FFloat.Side = iwLeft then X := FOrgX + FColOff else X := FOrgX + FColOff + FColW - FFloat.W;
          Image := FFloat.Image;
          Para := i;
          Offset := FFloat.Offset;
          Side := FFloat.Side;
        end;
      end;
      Inc(FCurY, Lines[k].H);
      FHasContent := True;
      SetLength(Self.Lines, Length(Self.Lines) + 1);
      Self.Lines[High(Self.Lines)] := Lines[k];
    end;
    Inc(idx, f);
    if idx < n then NewPage;
  end;
  Inc(FCurY, TwipsToPx(st.SpaceAfter));
  if FFloat.Active then
  begin
    FCarry.Active := True;
    FCarry.Side := FFloat.Side;
    FCarry.W := FFloat.W;
    FCarry.Page := Floats[High(Floats)].Page * FCols + Floats[High(Floats)].Column;
    FCarry.Bottom := Floats[High(Floats)].Y + FFloat.Zone;
  end;
  if FCarry.Active and ((FCarry.Page <> Slot) or (FCurY >= FCarry.Bottom)) then FCarry.Active := False;
end;

function TLayout.LineIndexOf(p: TDocPos): Integer;
begin
  Result := ParaFirst[p.Para];
  while (Result < High(Lines)) and (not Lines[Result].Last) and (p.Offset >= Lines[Result].EndOff) do Inc(Result);
end;

function TLayout.XOfPos(const L: TLine; off: Integer): Integer;
var
  n: Integer;
begin
  Result := 0;
  for n := 0 to High(L.Segs) do
    if off <= L.Segs[n].EndOff then
    begin
      if off <= L.Segs[n].StartOff then Exit(L.Segs[n].X);
      if L.Segs[n].IsField then Exit(L.Segs[n].X + L.Segs[n].W);
      Exit(L.Segs[n].X + FMeasure.Width(L.Segs[n].Attrs, Copy(L.Segs[n].Text, 1, off - L.Segs[n].StartOff)));
    end;
  if Length(L.Segs) > 0 then Result := L.Segs[High(L.Segs)].X + L.Segs[High(L.Segs)].W;
end;

function TLayout.LineEndCaret(const L: TLine): Integer;
begin
  Result := L.EndOff;
  if (not L.Last) and (Result > L.StartOff) then Dec(Result);
end;

function TLayout.OffsetAtX(const L: TLine; rel: Integer): Integer;
var
  n, k, w0, w1: Integer;
begin
  Result := L.StartOff;
  if rel <= 0 then Exit;
  for n := 0 to High(L.Segs) do
    with L.Segs[n] do
      if rel < X + W then
      begin
        if IsField then
        begin
          if rel < X + W div 2 then Exit(StartOff) else Exit(EndOff);
        end;
        w0 := 0;
        for k := 1 to Length(Text) do
        begin
          w1 := FMeasure.Width(Attrs, Copy(Text, 1, k));
          if X + (w0 + w1) div 2 > rel then Exit(StartOff + k - 1);
          w0 := w1;
        end;
        Exit(EndOff);
      end;
  Result := LineEndCaret(L);
end;

{ A table: each cell's paragraphs are laid out in the width of the cell and stacked; a row is as tall as its tallest
  cell; rows go on pages whole, and the header rows are repeated at the top of every page the table continues on. }
procedure TLayout.PlaceTable(First, Last: Integer);
const
  CellPad = 80;       { twips between a cell's border and its text }
  TableGap = 4;       { pixels above a table, and below it }
var
  tp: TTableProps;
  cover, ncols, nrows, r, c, k, h, pad, avail, sum, y, hdr, bottom, tableLeft: Integer;
  widths, colX, rowH: array of Integer;
  spans: array of array of Integer;       { per cell: the columns it covers, 0 for a cell that another covers }
  cells: array of array of TLineArray;
  seen: array of Boolean;
  pl: TLineArray;
  st: TParaStyle;
  q: Integer;

  function SpanW(c, n: Integer): Integer;
  var
    j: Integer;
  begin
    Result := 0;
    for j := c to Min(ncols - 1, c + n - 1) do Inc(Result, widths[j]);
  end;

  procedure EmitRow(row: Integer; Rep: Boolean);
  var
    cc, bi, t: Integer;
    L: TLine;
  begin
    for cc := 0 to ncols - 1 do
    begin
      if spans[row][cc] = 0 then Continue;
      SetLength(Boxes, Length(Boxes) + 1);
      bi := High(Boxes);
      Boxes[bi].Page := FPage;
      Boxes[bi].X := tableLeft + colX[cc] + FColOff;
      Boxes[bi].Y := FCurY;
      Boxes[bi].W := SpanW(cc, spans[row][cc]);
      Boxes[bi].H := rowH[row];
      Boxes[bi].Border := tp.Borders;
      Boxes[bi].Shade := 0;
      if Length(cells[row][cc]) > 0 then Boxes[bi].Shade := FDoc.ParaStyle(cells[row][cc][0].Para).Shade;
      Boxes[bi].Col := cc + spans[row][cc] - 1;       { the column whose right border is the cell's }
      Boxes[bi].First := First;
      for t := 0 to High(cells[row][cc]) do
      begin
        L := cells[row][cc][t];
        L.Page := FPage;
        L.Column := FColIdx;
        Inc(L.X0, FColOff);
        Inc(L.BdL, FColOff);
        Inc(L.BdR, FColOff);
        Inc(L.MarkerX, FColOff);
        L.Y := FCurY + pad + L.Y;
        L.InCell := True;
        L.CellBox := bi;
        L.BoxL := Boxes[bi].X + pad;
        L.BoxR := Boxes[bi].X + Boxes[bi].W - pad;
        L.Repeated := Rep;
        if (not Rep) and not seen[L.Para - First] then
        begin
          seen[L.Para - First] := True;
          ParaFirst[L.Para] := Length(Self.Lines);
        end;
        SetLength(Self.Lines, Length(Self.Lines) + 1);
        Self.Lines[High(Self.Lines)] := L;
      end;
    end;
    Inc(FCurY, rowH[row]);
    FHasContent := True;
  end;

begin
  tp := FDoc.ParaAt(First).Tbl;
  ncols := Length(tp.Cols);
  nrows := FDoc.ParaAt(Last).Cell.Row + 1;
  if ncols < 1 then Exit;
  pad := TwipsToPx(CellPad);
  tableLeft := FOrgX;
  avail := FColW;
  SetLength(widths, ncols);
  SetLength(colX, ncols);
  sum := 0;
  for c := 0 to ncols - 1 do
  begin
    widths[c] := TwipsToPx(tp.Cols[c]);
    Inc(sum, widths[c]);
  end;
  if sum > avail then
    for c := 0 to ncols - 1 do widths[c] := widths[c] * avail div sum;
  sum := 0;
  for c := 0 to ncols - 1 do
  begin
    if widths[c] < 2 * pad + 8 then widths[c] := 2 * pad + 8;
    colX[c] := sum;
    Inc(sum, widths[c]);
  end;
  SetLength(seen, Last - First + 1);
  SetLength(cells, nrows);
  SetLength(spans, nrows);
  SetLength(rowH, nrows);
  k := First;
  for r := 0 to nrows - 1 do
  begin
    SetLength(cells[r], ncols);
    SetLength(spans[r], ncols);
    rowH[r] := 0;
    cover := 0;
    for c := 0 to ncols - 1 do
    begin
      cells[r][c] := nil;
      if cover > 0 then begin spans[r][c] := 0; Dec(cover); Continue; end;
      spans[r][c] := 1;
      if (k <= Last) and (FDoc.ParaAt(k).Cell.Row = r) and (FDoc.ParaAt(k).Cell.Col = c) then
        spans[r][c] := Max(1, Min(FDoc.ParaAt(k).Cell.Span, ncols - c));
      cover := spans[r][c] - 1;
      FOrgX := tableLeft + colX[c] + pad;
      FColW := SpanW(c, spans[r][c]) - 2 * pad;
      FillChar(FCount, SizeOf(FCount), 0);
      FillChar(FKind, SizeOf(FKind), 0);
      FillChar(FPrev, SizeOf(FPrev), 0);
      y := 0;
      cells[r][c] := nil;
      while (k <= Last) and (FDoc.ParaAt(k).Cell.Row = r) and (FDoc.ParaAt(k).Cell.Col = c) do
      begin
        st := FDoc.ParaStyle(k);
        LayoutPara(k, pl);
        Inc(y, TwipsToPx(st.SpaceBefore));
        for q := 0 to High(pl) do
        begin
          pl[q].Y := y;
          Inc(y, pl[q].H);
          SetLength(cells[r][c], Length(cells[r][c]) + 1);
          cells[r][c][High(cells[r][c])] := pl[q];
        end;
        Inc(y, TwipsToPx(st.SpaceAfter));
        Inc(k);
      end;
      if y + 2 * pad > rowH[r] then rowH[r] := y + 2 * pad;
    end;
  end;
  FOrgX := tableLeft;
  FColW := avail;
  FillChar(FCount, SizeOf(FCount), 0);
  FillChar(FKind, SizeOf(FKind), 0);
  FillChar(FPrev, SizeOf(FPrev), 0);
  bottom := PageBottom;
  hdr := tp.HeaderRows;
  if (hdr < 0) or (hdr >= nrows) then hdr := 0;
  if FDoc.ParaStyle(First).BreakBefore and FHasContent then NewPageForced
  else if FDoc.ParaStyle(First).ColBreak and FHasContent then NewPage;
  if FHasContent then Inc(FCurY, TableGap);      { air between the text above and the table }
  for r := 0 to nrows - 1 do
  begin
    bottom := PageBottom;
    if (FCurY + rowH[r] > bottom) and FHasContent then
    begin
      NewPage;
      if (hdr > 0) and (r >= hdr) then
        for h := 0 to hdr - 1 do EmitRow(h, True);
    end;
    EmitRow(r, False);
  end;
  Inc(FCurY, TableGap + 2);
end;

{ a point in a table cell goes to the line of that cell nearest to it; elsewhere it is the usual line at y }
function TLayout.LineAtXY(Page, x, y: Integer): Integer;
var
  i, b, best, bd, d, c, first, last: Integer;
begin
  b := -1;
  for i := 0 to High(Boxes) do
    if (Boxes[i].Page = Page) and (x >= Boxes[i].X) and (x < Boxes[i].X + Boxes[i].W) and
       (y >= Boxes[i].Y) and (y < Boxes[i].Y + Boxes[i].H) then
    begin
      b := i;
      Break;
    end;
  if b >= 0 then
  begin
    best := -1;
    bd := MaxInt;
    for i := 0 to High(Lines) do
      if Lines[i].InCell and (Lines[i].CellBox = b) then
      begin
        if y < Lines[i].Y then d := Lines[i].Y - y
        else if y >= Lines[i].Y + Lines[i].H then d := y - (Lines[i].Y + Lines[i].H) + 1
        else d := 0;
        if d < bd then begin bd := d; best := i; end;
      end;
    if best >= 0 then Exit(best);
  end;
  if (Page <= High(PageGeo)) and (PageGeo[Page].Cols > 1) then
  begin
    { the column under x, then the line of that column at y }
    c := (x - MarginL) div (PageGeo[Page].ColW + PageGeo[Page].Gap);
    if c < 0 then c := 0;
    if c > PageGeo[Page].Cols - 1 then c := PageGeo[Page].Cols - 1;
    first := -1;
    last := -1;
    for i := 0 to High(Lines) do
      if (Lines[i].Page = Page) and (Lines[i].Column = c) then
      begin
        if first < 0 then first := i;
        last := i;
        if y < Lines[i].Y + Lines[i].H then Exit(i);
      end;
    if last >= 0 then Exit(last);
  end;
  Result := LineAtY(Page, y);
end;

function TLayout.LineAtY(Page, y: Integer): Integer;
var
  i, first, last: Integer;
begin
  first := -1;
  last := -1;
  for i := 0 to High(Lines) do
    if Lines[i].Page = Page then
    begin
      if first < 0 then first := i;
      last := i;
      if y < Lines[i].Y + Lines[i].H then Exit(i);
    end;
  if last >= 0 then Result := last
  else if Page > 0 then Result := High(Lines)
  else Result := 0;
end;

end.
