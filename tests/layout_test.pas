program layout_test;
{$mode objfpc}{$H+}
uses Classes, SysUtils, uRich, uLayout;

type
  { 6 px per character at 12 pt (scaled with the size), line height 16 px at 12 pt }
  TFake = class(TTextMeasurer)
    function Width(const a: TCharAttrs; const s: UnicodeString): Integer; override;
    procedure Metrics(const a: TCharAttrs; out Asc, Desc: Integer); override;
  end;

function TFake.Width(const a: TCharAttrs; const s: UnicodeString): Integer;
begin
  Result := Length(s) * a.SizeHalfPt div 4;
end;

procedure TFake.Metrics(const a: TCharAttrs; out Asc, Desc: Integer);
begin
  Asc := a.SizeHalfPt * 13 div 24;
  Desc := a.SizeHalfPt * 3 div 24;
end;

var
  fails: Integer = 0;
function LoadFile(const fn: string): RawByteString;
var
  fs: TFileStream;
begin
  Result := '';
  if not FileExists(fn) then Exit;
  fs := TFileStream.Create(fn, fmOpenRead);
  try
    SetLength(Result, fs.Size);
    if fs.Size > 0 then fs.ReadBuffer(Result[1], fs.Size);
  finally
    fs.Free;
  end;
end;

procedure Check(c: Boolean; const msg: string);
begin
  if not c then begin WriteLn('FAIL: ', msg); Inc(fails); end;
end;

function Words(n: Integer): UnicodeString;
var
  i: Integer;
begin
  Result := '';
  for i := 1 to n do Result := Result + 'word ';
end;

var
  d: TRichDoc;
  L: TLayout;
  m: TFake;
  ps: TPageSetup;
  i, k, onp, nl: Integer;
  e: TDocPos;
  fmt0: TRunFormat;
  longTxt: UnicodeString;
  pr, tp: TParaProps;
  fl: TLineArray;
  fh: Integer;
  dst: TParaStyle;
  tpr: TTableProps;
  im, split, movedHeading: Integer;
  mk: TParaProps;
  bx: array of TBox;
  ok: Boolean;
begin
  d := TRichDoc.Create;
  { the tests count lines of the font's own height }
  dst := d.DefaultStyle;
  dst.LinePercent := 100;
  d.DefaultStyle := dst;
  m := TFake.Create;
  L := TLayout.Create(d, m);

  { Letter, 1 inch margins: 816 x 1056 px, content width 624, 6 px per char }
  d.SetPlainText('hello');
  L.Run;
  Check((L.PageW = 816) and (L.PageH = 1056) and (L.MarginL = 96), 'page geometry');
  Check((L.PageCount = 1) and (Length(L.Lines) = 1), 'one line one page');
  Check((L.Lines[0].Y = 96) and (L.Lines[0].X0 = 96), 'first line at the margins');

  { wrapping: 624 px = 104 characters per line }
  d.SetPlainText(string(Words(60)));       { 300 chars, wraps onto 3 lines }
  L.Run;
  Check(Length(L.Lines) = 3, 'wraps to 3 lines, got ' + IntToStr(Length(L.Lines)));
  Check((L.Lines[0].StartOff = 0) and (L.Lines[1].StartOff = L.Lines[0].EndOff), 'lines are contiguous');
  Check(not L.Lines[0].Last and L.Lines[2].Last, 'last line flagged');

  { caret mapping }
  Check(L.LineIndexOf(DocPos(0, 0)) = 0, 'start is on line 0');
  Check(L.LineIndexOf(DocPos(0, L.Lines[1].StartOff)) = 1, 'wrap point belongs to the next line');
  Check(L.XOfPos(L.Lines[0], 10) = 60, 'x of 10 chars at 6 px');
  Check(L.OffsetAtX(L.Lines[0], 61) = 10, 'offset at x');

  { pagination: 16 px lines, content height 864 -> 54 lines per page }
  d.SetPlainText('');
  for i := 1 to 70 do d.InsertText(d.DocEnd, 'line ' + IntToStr(i) + #10, EmptyFormat);
  L.Run;
  Check(L.PageCount = 2, 'pages: ' + IntToStr(L.PageCount));
  onp := 0;
  for i := 0 to High(L.Lines) do if L.Lines[i].Page = 0 then Inc(onp);
  Check(onp = 54, 'lines on page 1: ' + IntToStr(onp));
  Check(L.Lines[onp].Y = 96, 'page 2 starts at the top margin');
  Check(L.LineAtY(1, 0) = onp, 'line at the top of page 2');

  { a smaller page, other margins, from the document }
  ps := d.PageSetup;
  ps.Height := 7200; ps.MarginTop := 720; ps.MarginBottom := 720;   { 480 px, margins 48 px: 24 lines }
  d.PageSetup := ps;
  L.Run;
  onp := 0;
  for i := 0 to High(L.Lines) do if L.Lines[i].Page = 0 then Inc(onp);
  Check(onp = 24, 'lines on a short page: ' + IntToStr(onp));
  d.PageSetup := LetterPage;

  { page break before }
  d.SetPlainText('one'#10'two'#10'three');
  pr := Default(TParaProps); pr.Has := [pfBreak]; pr.V.BreakBefore := True;
  d.ApplyPara(1, 1, pr);
  L.Run;
  Check(L.PageCount = 2, 'break before makes a second page');
  Check((L.Lines[0].Page = 0) and (L.Lines[1].Page = 1) and (L.Lines[2].Page = 1), 'two and three are on page 2');
  Check(L.Lines[1].Y = 96, 'page break paragraph at the top');
  { a break before the first paragraph does not make an empty page }
  d.ApplyPara(0, 0, pr);
  L.Run;
  Check(L.Lines[0].Page = 0, 'no empty first page');

  { orphan and widow control: a 4 line paragraph that would leave 1 line on a page moves whole or splits 2/2 }
  d.SetPlainText('');
  for i := 1 to 52 do d.InsertText(d.DocEnd, 'line ' + IntToStr(i) + #10, EmptyFormat);
  d.InsertText(d.DocEnd, string(Words(80)), EmptyFormat);      { 400 chars = 4 lines, starts at line 53 (2 fit) }
  L.Run;
  onp := 0;
  for i := 0 to High(L.Lines) do if (L.Lines[i].Page = 0) and (L.Lines[i].Para = 52) then Inc(onp);
  Check((onp = 0) or (onp = 2), '4 lines with room for 2 split 2/2 or move, never 1/3: ' + IntToStr(onp) + ' on page 1');
  d.SetPlainText('');
  for i := 1 to 50 do d.InsertText(d.DocEnd, 'line ' + IntToStr(i) + #10, EmptyFormat);
  d.InsertText(d.DocEnd, string(Words(100)), EmptyFormat);     { 500 chars = 5 lines, 4 fit: widow rule leaves 3 }
  L.Run;
  onp := 0;
  for i := 0 to High(L.Lines) do if (L.Lines[i].Page = 0) and (L.Lines[i].Para = 50) then Inc(onp);
  Check(onp = 3, '5 lines with room for 4: 3 stay, 2 go on, got ' + IntToStr(onp));
  d.SetPlainText('');
  for i := 1 to 52 do d.InsertText(d.DocEnd, 'line ' + IntToStr(i) + #10, EmptyFormat);
  d.InsertText(d.DocEnd, string(Words(50)), EmptyFormat);      { 250 chars = 3 lines, 2 would fit: widow rule }
  L.Run;
  onp := 0;
  for i := 0 to High(L.Lines) do if (L.Lines[i].Page = 0) and (L.Lines[i].Para = 52) then Inc(onp);
  Check(onp = 0, '3 lines with room for 2: all go to the next page, got ' + IntToStr(onp) + ' on page 1');

  { paragraph styles: indent and alignment move the line }
  d.SetPlainText('indented');
  d.SetParaStyle(0, 0, 'Quote');
  L.Run;
  Check(L.Lines[0].X0 = 96 + 48, 'quote is indented 0.5 inch: ' + IntToStr(L.Lines[0].X0));
  d.SetParaStyle(0, 0, 'Normal');
  d.ApplyPara(0, 0, ParaAlign(pgRight));
  L.Run;
  Check(L.Lines[0].X0 = 96 + 624 - 8 * 6, 'right aligned: ' + IntToStr(L.Lines[0].X0));

  { a document never has zero pages, an empty paragraph has a line }
  d.SetPlainText('');
  L.Run;
  Check((L.PageCount = 1) and (Length(L.Lines) = 1), 'empty document');

  { ---- headers, footers, page numbers ---- }
  d.SetPlainText('body');
  L.Run;
  Check((L.HeaderH = 0) and (L.FooterH = 0) and (L.Lines[0].Y = 96), 'no header or footer: margins as set');
  d.Header.InsertText(DocPos(0, 0), 'Title', EmptyFormat);
  d.Header.InsertText(d.Header.DocEnd, #10'2'#10'3'#10'4'#10'5'#10'6', EmptyFormat);     { 6 lines of 12 px = 72 }
  L.Run;
  Check(L.HeaderH = 72, 'header height: ' + IntToStr(L.HeaderH));
  Check(L.MarginT = 48 + 72, 'the text starts below the header: ' + IntToStr(L.MarginT));
  Check(L.Lines[0].Y = 120, 'body moved down');
  d.Footer.InsertText(DocPos(0, 0), 'Page ', EmptyFormat);
  d.Footer.InsertField(d.Footer.DocEnd, fkPage, EmptyFormat);
  d.Footer.InsertText(d.Footer.DocEnd, ' of ', EmptyFormat);
  d.Footer.InsertField(d.Footer.DocEnd, fkPages, EmptyFormat);
  L.Run;
  Check(L.FooterH = 12, 'footer height: ' + IntToStr(L.FooterH));
  Check(L.MarginB = 96, 'a one line footer fits in the bottom margin');
  L.FooterLines(3, 12, fl, fh);
  Check((Length(fl) = 1) and (fh = 12), 'footer lines');
  Check((fl[0].Segs[0].Text = 'Page ') and (fl[0].Segs[1].Text = '3') and (fl[0].Segs[3].Text = '12'), 'fields show the page number and count');
  Check(fl[0].Segs[1].IsField and (fl[0].Segs[1].EndOff = fl[0].Segs[1].StartOff + 1), 'a field stands for one source character');
  Check(L.XOfPos(fl[0], 5) = 25, 'x before the field (5 px per character at 10 pt)');
  Check(L.XOfPos(fl[0], 6) = 30, 'x after the field is after its value');
  L.FooterLines(0, 0, fl, fh);
  Check(fl[0].Segs[1].Text = '#', 'no page context shows the placeholder');
  { fields are laid out per page: a long number is wider }
  L.FooterLines(100, 100, fl, fh);
  Check(fl[0].Segs[1].W = 15, 'three digits are three characters wide: ' + IntToStr(fl[0].Segs[1].W));
  { a different first page and even pages: their own headers, the same room on every page }
  ps := d.PageSetup;
  ps.DifferentFirst := True;
  ps.OddEven := True;
  d.PageSetup := ps;
  d.HeaderFirst.InsertText(DocPos(0, 0), 'First', EmptyFormat);
  d.HeaderEven.InsertText(DocPos(0, 0), 'Even', EmptyFormat);
  L.Run;
  Check(L.HeaderH = 72, 'the room of the tallest header: ' + IntToStr(L.HeaderH));
  L.HeaderLines(1, 4, fl, fh);
  Check(fl[0].Segs[0].Text = 'First', 'page 1 has its own header');
  L.HeaderLines(2, 4, fl, fh);
  Check(fl[0].Segs[0].Text = 'Even', 'even pages have theirs');
  L.HeaderLines(3, 4, fl, fh);
  Check(fl[0].Segs[0].Text = 'Title', 'odd pages have the usual one');
  L.FooterLines(1, 4, fl, fh);
  Check(Length(fl) = 0, 'a first page without a footer of its own has none');
  Check(d.FooterFor(2) = nil, 'and so do the even pages');
  ps.DifferentFirst := False;
  ps.OddEven := False;
  d.PageSetup := ps;
  Check((d.HeaderFor(1) = d.Header) and (d.FooterFor(2) = d.Footer), 'with both off every page has the same');

  { the header and footer do not change the pages of a long body, except through the margins }
  d.SetPlainText('');
  for i := 1 to 70 do d.InsertText(d.DocEnd, 'line ' + IntToStr(i) + #10, EmptyFormat);
  L.Run;
  onp := 0;
  for i := 0 to High(L.Lines) do if L.Lines[i].Page = 0 then Inc(onp);
  Check(onp = (1056 - 120 - 96) div 16, 'lines per page with a tall header: ' + IntToStr(onp));
  d.Clear;
  L.Run;
  Check(L.HeaderH = 0, 'a new document has no header');

  { ---- lists ---- }
  d.SetPlainText('a'#10'b'#10'c'#10'd'#10'e'#10'plain'#10'f'#10'g');
  pr := Default(TParaProps);
  pr.Has := [pfList]; pr.V.ListKind := lkNumber;
  d.ApplyPara(0, 1, pr);
  pr.V.ListLevel := 1;
  d.ApplyPara(2, 3, pr);
  pr.V.ListLevel := 0;
  d.ApplyPara(4, 4, pr);
  pr.V.ListKind := lkBullet;
  d.ApplyPara(6, 7, pr);
  L.Run;
  Check((L.Lines[0].Marker = '1.') and (L.Lines[1].Marker = '2.'), 'numbered items count');
  Check((L.Lines[0].X0 = 120) and (L.Lines[0].MarkerX = 96), 'the text is indented one level, the marker hangs in front of it');
  Check((L.Lines[2].Marker = 'a.') and (L.Lines[3].Marker = 'b.'), 'a nested list numbers with letters from 1');
  Check((L.Lines[2].X0 = 144) and (L.Lines[2].MarkerX = 120), 'nested items are indented further');
  Check(L.Lines[4].Marker = '3.', 'the outer list goes on after the nested items');
  Check((L.Lines[5].Marker = '') and (L.Lines[5].X0 = 96), 'a paragraph that is not an item has no marker');
  Check((L.Lines[6].Marker = #$2022) and (L.Lines[7].Marker = #$2022), 'bullets');
  d.SetPlainText('x'#10'y'#10'z');
  pr.V.ListKind := lkNumber;
  d.ApplyPara(0, 0, pr);
  d.ApplyPara(2, 2, pr);
  L.Run;
  Check((L.Lines[0].Marker = '1.') and (L.Lines[2].Marker = '1.'), 'numbering starts again after a paragraph that is not an item');
  d.SetPlainText('item one that is long ' + string(Words(60)));
  pr.V.ListLevel := 0;
  d.ApplyPara(0, 0, pr);
  L.Run;
  Check((L.Lines[0].Marker <> '') and (L.Lines[1].Marker = '') and (L.Lines[1].X0 = 120), 'only the first line has the marker; the others line up with the text');
  Check(ListMarkerText(lkNumber, 2, 4) = 'iv.', 'roman numbers');
  Check(ListMarkerText(lkNumber, 1, 27) = 'aa.', 'letters go on after z');

  { ---- tables ---- }
  d.SetPlainText('before'#10'after');
  d.InsertTable(0, 2, 3);
  d.InsertText(DocPos(1, 0), 'a', EmptyFormat);
  d.InsertText(DocPos(2, 0), 'b', EmptyFormat);
  d.InsertText(DocPos(3, 0), 'two words that are too long for one line in a cell of 198 pixels, so this cell is taller than the rest of the row', EmptyFormat);
  L.Run;
  Check(Length(L.Boxes) = 6, 'one box per cell');
  Check((L.Boxes[0].X = 96) and (L.Boxes[0].W = 208) and (L.Boxes[1].X = 304) and (L.Boxes[0].Y = 116), 'cells are side by side below the paragraph');
  i := L.ParaFirst[1];
  Check((L.Lines[i].X0 = 101) and (L.Lines[i].Y = 121) and L.Lines[i].InCell, 'text starts a padding inside its cell');
  Check(L.Boxes[0].H = L.Boxes[2].H, 'cells of a row are as tall as the tallest');
  Check((L.Boxes[0].Col = 0) and (L.Boxes[1].Col = 1) and (L.Boxes[2].Col = 2) and (L.Boxes[4].Col = 1) and (L.Boxes[5].First = 1), 'a cell knows its column and its table');
  Check(L.Boxes[2].H > 26, 'which has several lines: ' + IntToStr(L.Boxes[2].H));
  Check(L.Boxes[3].Y = L.Boxes[0].Y + L.Boxes[0].H, 'the next row follows');
  Check(L.Lines[L.ParaFirst[7]].Y = L.Boxes[5].Y + L.Boxes[5].H + 6, 'the paragraph after the table follows it');
  Check(L.Lines[L.LineAtXY(0, 110, 120)].Para = 1, 'a point in the first cell');
  Check(L.Lines[L.LineAtXY(0, 320, 120)].Para = 2, 'in the second');
  Check(L.Lines[L.LineAtXY(0, 110, L.Boxes[0].Y + L.Boxes[0].H - 2)].Para = 1, 'below its last line it is still that cell');
  Check(L.Lines[L.LineAtXY(0, 520, L.Boxes[2].Y + 40)].Para = 3, 'the tall cell');
  { stability: the same layout twice, and text typed after a table does not move it }
  SetLength(bx, Length(L.Boxes));
  for i := 0 to High(bx) do bx[i] := L.Boxes[i];
  L.Run;
  ok := Length(bx) = Length(L.Boxes);
  for i := 0 to High(bx) do
    if ok and ((bx[i].X <> L.Boxes[i].X) or (bx[i].Y <> L.Boxes[i].Y) or (bx[i].W <> L.Boxes[i].W) or (bx[i].H <> L.Boxes[i].H) or (bx[i].Page <> L.Boxes[i].Page)) then ok := False;
  Check(ok, 'laying out twice gives the same cells');
  d.InsertText(DocPos(7, 0), 'text after the table, which could be long enough to need several lines, but should not touch the cells above it. ', EmptyFormat);
  d.InsertText(DocPos(0, 0), '', EmptyFormat);
  L.Run;
  ok := Length(bx) = Length(L.Boxes);
  for i := 0 to High(bx) do
    if ok and ((bx[i].X <> L.Boxes[i].X) or (bx[i].Y <> L.Boxes[i].Y) or (bx[i].H <> L.Boxes[i].H) or (bx[i].Page <> L.Boxes[i].Page)) then ok := False;
  Check(ok, 'text after a table does not move it');
  { a long table with a header row }
  d.SetPlainText('before');
  d.InsertTable(0, 80, 2);
  for i := 0 to 79 do d.InsertText(DocPos(1 + i * 2, 0), 'row ' + IntToStr(i), EmptyFormat);
  tpr := d.TableProps(1);
  tpr.HeaderRows := 1;
  d.SetTableProps(1, tpr);
  L.Run;
  Check(L.PageCount >= 3, 'the table runs onto more pages: ' + IntToStr(L.PageCount));
  k := -1;
  for i := 0 to High(L.Lines) do
    if (L.Lines[i].Page = 1) and L.Lines[i].InCell then begin k := i; Break; end;
  Check((k >= 0) and L.Lines[k].Repeated and (L.Lines[k].Segs[0].Text = 'row 0'), 'a page the table continues on starts with the header row');
  Check(not L.Lines[L.ParaFirst[1]].Repeated and (L.Lines[L.ParaFirst[1]].Page = 0), 'the real header row is on the first page');
  Check(L.Lines[L.ParaFirst[1 + 40 * 2]].Para = 1 + 40 * 2, 'ParaFirst points at the real lines');
  tpr.HeaderRows := 0;
  d.SetTableProps(1, tpr);
  L.Run;
  k := -1;
  for i := 0 to High(L.Lines) do
    if (L.Lines[i].Page = 1) and L.Lines[i].InCell then begin k := i; Break; end;
  Check(not L.Lines[k].Repeated, 'without a header row nothing is repeated');

  { ---- images ---- }
  d.SetPlainText('before'#10#10'after');
  im := d.AddImage(LoadFile('tests/data/test.png'), 'x');
  d.InsertImage(DocPos(1, 0), im, 1500, 750, EmptyFormat);       { 100 x 50 px }
  d.SetParaStyle(1, 1, 'Normal');
  L.Run;
  i := L.ParaFirst[1];
  Check((L.Lines[i].Segs[0].Image = im) and (L.Lines[i].Segs[0].W = 100) and (L.Lines[i].Segs[0].ImgH = 50), 'a picture is a segment of its size');
  Check(L.Lines[i].H >= 50, 'the line is as tall as the picture: ' + IntToStr(L.Lines[i].H));
  Check(L.Lines[i].Asc >= 50, 'it stands on the baseline');
  Check(L.Lines[L.ParaFirst[2]].Y >= L.Lines[i].Y + 50, 'the next paragraph follows it');
  d.ResizeImage(DocPos(1, 0), 30000, 15000);
  L.Run;
  i := L.ParaFirst[1];
  Check((L.Lines[i].Segs[0].W = 624) and (L.Lines[i].Segs[0].ImgH = 312), 'wider than the line: made smaller, same shape: ' + IntToStr(L.Lines[i].Segs[0].W));
  d.ResizeImage(DocPos(1, 0), 3000, 60000);
  L.Run;
  i := L.ParaFirst[1];
  Check(L.Lines[i].Segs[0].ImgH <= L.PageH - L.MarginT - L.MarginB, 'taller than the page: made smaller');
  { several pictures: whole lines move to the next page, nothing splits }
  d.ResizeImage(DocPos(1, 0), 3000, 1500);
  for k := 1 to 12 do
  begin
    d.InsertText(DocPos(d.ParaCount - 1, 0), #10, EmptyFormat);
    d.InsertImage(DocPos(d.ParaCount - 1, 0), im, 6000, 3000, EmptyFormat);
  end;
  L.Run;
  Check(L.PageCount >= 2, 'pictures run onto a second page');
  ok := True;
  for i := 0 to High(L.Lines) do
    if (L.Lines[i].Y + L.Lines[i].H > L.PageH - L.MarginB) and (i > 0) and (L.Lines[i].Page = L.Lines[i - 1].Page) then ok := False;
  Check(ok, 'no line runs below the bottom margin');
  { text typed before a picture on another paragraph leaves it where it is relative to its own paragraph }
  d.SetPlainText('a'#10 + UnicodeString(ImageChar));
  Check(d.ParaCount = 2, 'a plain character, not a picture');
  { ---- keep with next ---- }
  split := 0;
  movedHeading := 0;
  for k := 30 to 60 do
  begin
    d.SetPlainText('');
    for i := 1 to k do d.InsertText(DocPos(d.ParaCount - 1, 0), 'filler line ' + IntToStr(i) + #10, EmptyFormat);
    d.InsertText(DocPos(d.ParaCount - 1, 0), 'The heading'#10'The text after the heading', EmptyFormat);
    d.SetParaStyle(k, k, 'Heading 1');
    { without keep-with-next the heading can be left alone at the bottom of a page }
    mk := Default(TParaProps);
    mk.Has := [pfKeep];
    d.ApplyPara(k, k, mk);
    L.Run;
    if L.Lines[L.ParaFirst[k]].Page <> L.Lines[L.ParaFirst[k + 1]].Page then Inc(split);
    mk.V.KeepNext := True;
    d.ApplyPara(k, k, mk);
    mk.Has := [];
    L.Run;
    Check(L.Lines[L.ParaFirst[k]].Page = L.Lines[L.ParaFirst[k + 1]].Page, 'heading stays with its text, ' + IntToStr(k) + ' lines before it');
    if L.Lines[L.ParaFirst[k]].Page <> L.Lines[L.ParaFirst[k - 1]].Page then Inc(movedHeading);
    Check(L.Lines[L.ParaFirst[k]].Y + L.Lines[L.ParaFirst[k]].H <= L.PageH - L.MarginB, 'and above the bottom margin');
  end;
  Check(split > 0, 'the test does reach the case where a heading is alone at the bottom: ' + IntToStr(split));
  Check(movedHeading > 0, 'and then the heading moves to the next page');
  { a chain: heading, picture line, caption stay together; laying out twice is the same }
  d.SetPlainText('');
  for i := 1 to 40 do d.InsertText(DocPos(d.ParaCount - 1, 0), 'filler ' + IntToStr(i) + #10, EmptyFormat);
  d.InsertText(DocPos(d.ParaCount - 1, 0), 'A title'#10'x'#10'Caption of it'#10'after', EmptyFormat);
  d.SetParaStyle(40, 40, 'Heading 1');
  d.InsertImage(DocPos(41, 0), im, 3000, 3000, EmptyFormat);
  d.DeleteRange(DocPos(41, 1), DocPos(41, 2));
  mk := Default(TParaProps);
  mk.Has := [pfKeep];
  mk.V.KeepNext := True;
  d.ApplyPara(41, 41, mk);
  L.Run;
  Check((L.Lines[L.ParaFirst[40]].Page = L.Lines[L.ParaFirst[41]].Page) and (L.Lines[L.ParaFirst[41]].Page = L.Lines[L.ParaFirst[42]].Page), 'a title, a picture and its caption share a page');
  { keep-with-next before a table keeps the paragraph with the table's first row }
  d.SetPlainText('');
  for i := 1 to 45 do d.InsertText(DocPos(d.ParaCount - 1, 0), 'filler ' + IntToStr(i) + #10, EmptyFormat);
  d.InsertText(DocPos(d.ParaCount - 1, 0), 'Table title', EmptyFormat);
  d.InsertTable(d.ParaCount - 1, 3, 2);
  d.SetParaStyle(45, 45, 'Heading 2');
  L.Run;
  Check(L.Lines[L.ParaFirst[45]].Page = L.Lines[L.ParaFirst[46]].Page, 'a heading stays with the table after it');

  { a picture alone in a paragraph is a block: aligned by the paragraph, centred by the Figure style }
  d.SetPlainText('before'#10#10'after');
  d.InsertImage(DocPos(1, 0), im, 3000, 1500, EmptyFormat);       { 200 x 100 px }
  d.SetParaStyle(1, 1, 'Figure');
  L.Run;
  i := L.ParaFirst[1];
  Check(L.Lines[i].X0 + L.Lines[i].Segs[0].X = L.MarginL + (L.PageW - L.MarginL - L.MarginR - 200) div 2, 'a Figure picture is centred: ' + IntToStr(L.Lines[i].X0));
  d.SetParaStyle(1, 1, 'Normal');
  d.ApplyPara(1, 1, ParaAlign(pgRight));
  L.Run;
  i := L.ParaFirst[1];
  Check(L.Lines[i].X0 + L.Lines[i].Segs[0].X + 200 = L.PageW - L.MarginR, 'right aligned: ends at the margin');
  Check(L.Lines[L.ParaFirst[2]].Y >= L.Lines[i].Y + 100, 'the next paragraph is below it');
  { list numbering options: restart at a number, continue after text, formats and bullets }
  d.SetPlainText('a'#10'b'#10'c'#10'text'#10'd'#10'e');
  pr := Default(TParaProps);
  pr.Has := [pfList];
  pr.V.ListKind := lkNumber;
  d.ApplyPara(0, 2, pr);
  d.ApplyPara(4, 5, pr);
  L.Run;
  Check((L.Lines[L.ParaFirst[0]].Marker = '1.') and (L.Lines[L.ParaFirst[2]].Marker = '3.') and (L.Lines[L.ParaFirst[4]].Marker = '1.'), 'numbering starts again after text');
  pr := Default(TParaProps);
  pr.Has := [pfListStart];
  pr.V.ListStart := -1;
  d.ApplyPara(4, 4, pr);
  L.Run;
  Check((L.Lines[L.ParaFirst[4]].Marker = '4.') and (L.Lines[L.ParaFirst[5]].Marker = '5.'), 'a list can go on after text: ' + L.Lines[L.ParaFirst[4]].Marker);
  pr.V.ListStart := 10;
  d.ApplyPara(1, 1, pr);
  L.Run;
  Check((L.Lines[L.ParaFirst[0]].Marker = '1.') and (L.Lines[L.ParaFirst[1]].Marker = '10.') and (L.Lines[L.ParaFirst[2]].Marker = '11.'), 'restart at 10');
  Check(L.Lines[L.ParaFirst[4]].Marker = '12.', 'and a list that goes on after text follows it: ' + L.Lines[L.ParaFirst[4]].Marker);
  pr := Default(TParaProps);
  pr.Has := [pfListFmt];
  pr.V.ListFormat := lfUpperRoman;
  d.ApplyPara(0, 2, pr);
  pr.V.ListFormat := lfLowerAlphaParen;
  d.ApplyPara(4, 5, pr);
  L.Run;
  Check((L.Lines[L.ParaFirst[0]].Marker = 'I.') and (L.Lines[L.ParaFirst[1]].Marker = 'X.') and (L.Lines[L.ParaFirst[2]].Marker = 'XI.'), 'roman numbers: ' + L.Lines[L.ParaFirst[1]].Marker);
  Check((L.Lines[L.ParaFirst[4]].Marker = 'l)') and (L.Lines[L.ParaFirst[5]].Marker = 'm)'), 'lower letters with a parenthesis: ' + L.Lines[L.ParaFirst[4]].Marker);
  pr := Default(TParaProps);
  pr.Has := [pfList, pfListFmt];
  pr.V.ListKind := lkBullet;
  pr.V.ListBullet := #$27A2;
  d.ApplyPara(0, 0, pr);
  L.Run;
  Check(L.Lines[L.ParaFirst[0]].Marker = #$27A2, 'a bullet of its own');
  d.Undo;
  d.Undo;
  d.Undo;
  d.Undo;
  d.Undo;
  d.Undo;
  d.Undo;
  d.Undo;
  d.SetPlainText('');

  { justified text: the room on each line but the last is shared out among its gaps }
  d.SetPlainText('');
  d.InsertText(DocPos(0, 0), 'the quick brown fox jumps over the lazy dog and then it ran away from the farm and back again '
    + 'to see if anyone had noticed that it was gone for such a very long time indeed', EmptyFormat);
  d.ApplyPara(0, 0, ParaAlign(pgJustify));
  d.ApplyChar(DocPos(0, 4), DocPos(0, 9), PropsFlag(ffBold, True));
  L.Run;
  k := L.ParaFirst[0];
  Check(not L.Lines[k].Last, 'several lines');
  onp := 0;
  while True do
  begin
    i := k + onp;
    if L.Lines[i].Last then Break;
    { the last word ends at the right margin: its piece starts at X, and the width of the word is W less its spaces }
    Check(L.Lines[i].X0 = L.MarginL, 'a justified line starts at the margin');
    Check(L.Lines[i].Segs[High(L.Lines[i].Segs)].X + Length(TrimRight(string(L.Lines[i].Segs[High(L.Lines[i].Segs)].Text))) * 6
      = L.PageW - L.MarginL - L.MarginR, 'the line is full: line ' + IntToStr(onp) + ' ends at '
      + IntToStr(L.Lines[i].Segs[High(L.Lines[i].Segs)].X + Length(TrimRight(string(L.Lines[i].Segs[High(L.Lines[i].Segs)].Text))) * 6));
    Inc(onp);
  end;
  Check(onp >= 1, 'at least two lines');
  Check(L.Lines[k + onp].Segs[0].X = 0, 'the last line is left aligned');
  nl := onp;
  { the pieces still cover the text exactly, in order }
  e.Para := 0;
  e.Offset := 0;
  for i := k to k + nl do
    for onp := 0 to High(L.Lines[i].Segs) do
    begin
      Check(L.Lines[i].Segs[onp].StartOff = e.Offset, 'pieces follow one another');
      e.Offset := L.Lines[i].Segs[onp].EndOff;
    end;
  Check(e.Offset = d.ParaLength(0), 'and cover the paragraph');
  d.ApplyPara(0, 0, ParaAlign(pgLeft));

  { ---- floating pictures ---- }
  d.SetPlainText(Words(150) + #10 + 'next paragraph');
  d.PageSetup := LetterPage;
  im := d.AddImage(LoadFile('tests/data/test.png'), 'x');
  e := DocPos(0, 0);
  fmt0 := EmptyFormat;
  fmt0.Wrap := iwLeft;
  d.InsertImage(e, im, 2400, 1200, fmt0);                      { 160 x 80 px, to the left }
  L.Run;
  Check(Length(L.Floats) = 1, 'one floating picture');
  Check((L.Floats[0].X = L.MarginL) and (L.Floats[0].Y = L.Lines[0].Y) and (L.Floats[0].W = 160) and (L.Floats[0].H = 80), 'it sits at the top left of its paragraph');
  Check(L.Lines[0].X0 >= L.MarginL + 160, 'the first line starts beside it: ' + IntToStr(L.Lines[0].X0));
  Check(L.Lines[0].Segs[0].Image = 0, 'the anchor takes no room in the line');
  k := 0;
  while (k < L.ParaFirst[1]) and (L.Lines[k].Y < L.Floats[0].Y + 80) do Inc(k);
  Check((k > 1) and (k < L.ParaFirst[1]), 'the text goes on beside it for several lines');
  Check(L.Lines[k + 2].X0 = L.MarginL, 'and goes under it after: ' + IntToStr(L.Lines[k + 2].X0));
  Check(L.Lines[L.ParaFirst[1]].Y >= L.Floats[0].Y + 80, 'the next paragraph starts below the picture');
  fmt0.Wrap := iwRight;
  d.SetImageWrap(DocPos(0, 0), iwRight);
  L.Run;
  Check((L.Floats[0].Side = iwRight) and (L.Floats[0].X + L.Floats[0].W = L.MarginL + (L.PageW - L.MarginL - L.MarginR)), 'to the right it ends at the margin');
  Check(L.Lines[0].X0 = L.MarginL, 'the text starts at the margin, and stops short of the picture');
  d.SetImageWrap(DocPos(0, 0), iwInline);
  L.Run;
  Check(Length(L.Floats) = 0, 'in the line again it is no float');
  Check(L.Lines[0].Segs[0].Image = im, 'and a segment of the line');
  { a short paragraph is made as tall as the picture, and stays on one page with it }
  d.SetPlainText('short'#10'next');
  d.InsertImage(DocPos(0, 0), im, 2400, 1200, fmt0);
  d.SetImageWrap(DocPos(0, 0), iwLeft);
  L.Run;
  Check((L.Lines[L.ParaFirst[1]].Y < L.Floats[0].Y + 80) and (L.Lines[L.ParaFirst[1]].X0 >= L.MarginL + 160), 'the next ordinary paragraph wraps beside the picture too');
  d.SetPlainText('short'#10'next');
  d.InsertImage(DocPos(0, 0), im, 2400, 1200, fmt0);
  d.SetImageWrap(DocPos(0, 0), iwLeft);
  d.SetParaStyle(1, 1, 'Heading 1');
  L.Run;
  Check(L.Lines[L.ParaFirst[1]].Y >= L.Floats[0].Y + 80, 'a heading starts below the picture');
  d.SetParaStyle(1, 1, 'Normal');
  d.SetPlainText('short'#10 + Words(100) + #10 + Words(100));
  d.InsertImage(DocPos(0, 0), im, 2400, 1200, fmt0);
  d.SetImageWrap(DocPos(0, 0), iwLeft);
  L.Run;
  k := L.ParaFirst[1];
  Check((L.Lines[k].X0 >= L.MarginL + 160) and (L.Lines[k + 6].X0 = L.MarginL), 'a long following paragraph goes under the picture');
  Check(L.Lines[L.ParaFirst[2]].X0 = L.MarginL, 'and the one after it is not narrowed');
  d.Free;
  d := TRichDoc.Create;
  L.Free;
  L := TLayout.Create(d, m);
  longTxt := '';
  for i := 1 to 46 do longTxt := longTxt + 'line'#10;
  d.SetPlainText(longTxt + 'anchor text');
  im := d.AddImage(LoadFile('tests/data/test.png'), 'x');
  d.InsertImage(DocPos(d.ParaCount - 1, 0), im, 3000, 3000, fmt0);
  d.SetImageWrap(DocPos(d.ParaCount - 1, 0), iwLeft);
  L.Run;
  Check((Length(L.Floats) = 1) and (L.Floats[0].Page = L.Lines[L.ParaFirst[d.ParaCount - 1]].Page) and
        (L.Floats[0].Y + L.Floats[0].H <= L.PageH - L.MarginB), 'a picture that does not fit the rest of a page moves with its paragraph to the next');


  { ---- tabs ---- }
  d.Free;
  d := TRichDoc.Create;
  L.Free;
  L := TLayout.Create(d, m);
  d.SetPlainText('ab'#9'c');
  L.Run;
  Check((Length(L.Lines[0].Segs) = 3) and L.Lines[0].Segs[1].IsTab and (L.Lines[0].Segs[1].X = 12) and (L.Lines[0].Segs[2].X = 48),
        'a tab goes to the next default stop (48 px): ' + IntToStr(L.Lines[0].Segs[2].X));
  d.SetPlainText('ab'#9'c'#9'd');
  L.Run;
  Check(L.Lines[0].Segs[4].X = 96, 'and the next to the one after');
  { custom stops: right at 200 px, center at 100 px, decimal at 300 px }
  d.SetPlainText('x'#9'y');
  tp := Default(TParaProps);
  tp.Has := [pfTabs];
  SetLength(tp.V.Tabs, 1);
  tp.V.Tabs[0].Pos := 3000;
  tp.V.Tabs[0].Align := taRight;
  d.ApplyPara(0, 0, tp);
  L.Run;
  Check((L.Lines[0].Segs[2].X + L.Lines[0].Segs[2].W = 200) and (Length(L.Lines) = 1), 'text after a right tab ends at the stop');
  Check(L.Lines[0].Segs[1].Leader = '', 'no leader: nothing drawn in the tab');
  tp.V.Tabs[0].Leader := tlDots;
  d.ApplyPara(0, 0, tp);
  L.Run;
  Check((L.Lines[0].Segs[1].Leader <> '') and (L.Lines[0].Segs[1].Leader[1] = '.') and
        (L.Lines[0].Segs[1].LeaderX + Length(L.Lines[0].Segs[1].Leader) * 6 = L.Lines[0].Segs[1].W), 'a dotted leader fills the tab: ' + IntToStr(Length(L.Lines[0].Segs[1].Leader)));
  tp.V.Tabs[0].Leader := tlNone;
  SetLength(tp.V.Tabs, 1);
  tp.V.Tabs[0].Pos := 1500;
  tp.V.Tabs[0].Align := taCenter;
  d.SetPlainText('x'#9'abcd');
  d.ApplyPara(0, 0, tp);
  L.Run;
  Check(L.Lines[0].Segs[2].X = 100 - 12, 'text after a center tab is centred on the stop (4 chars = 24 px)');
  tp.V.Tabs[0].Pos := 4500;
  tp.V.Tabs[0].Align := taDecimal;
  d.SetPlainText('x'#9'12.50');
  d.ApplyPara(0, 0, tp);
  L.Run;
  Check(L.Lines[0].Segs[2].X + 12 = 300, 'the decimal point of the text after a decimal tab is at the stop');
  { a right tab at the right edge of the text does not make the line wrap }
  tp.V.Tabs[0].Pos := 9360;
  tp.V.Tabs[0].Align := taRight;
  d.SetPlainText('Chapter one'#9'12');
  d.ApplyPara(0, 0, tp);
  L.Run;
  Check(Length(L.Lines) = 1, 'a page number at a right tab at the margin stays on the line');
  { a tab stop before the end of a text that is already beyond: the next default stop after the last one }
  d.SetPlainText('0123456789012345678901234567890123456789'#9'z');
  SetLength(tp.V.Tabs, 1);
  tp.V.Tabs[0].Pos := 720;
  tp.V.Tabs[0].Align := taLeft;
  d.ApplyPara(0, 0, tp);
  L.Run;
  Check(L.Lines[0].Segs[2].X = 288, 'a tab beyond the custom stops goes to the next default stop: ' + IntToStr(L.Lines[0].Segs[2].X));
  { the caret sits after the tab }
  Check(L.XOfPos(L.Lines[0], 41) = L.Lines[0].Segs[2].X, 'the position after a tab is where the text after it starts');

  { a paragraph with a border and shading: its lines know the box; the first and last are taller by the room inside }
  d.SetPlainText('plain'#10'boxed'#10'after');
  tp := Default(TParaProps);
  tp.Has := [pfBorder, pfShade];
  tp.V.Borders := [bsTop, bsBottom, bsLeft];
  tp.V.BorderColor := $FF0000;
  tp.V.Shade := HighlightOn or $EEEEEE;
  d.ApplyPara(1, 1, tp);
  L.Run;
  Check((L.Lines[1].Bd = [bsTop, bsBottom, bsLeft]) and (L.Lines[1].Shade <> 0), 'a one line paragraph has all its lines');
  Check(L.Lines[1].H > L.Lines[0].H + 6, 'and is taller than a plain line: ' + IntToStr(L.Lines[1].H) + ' / ' + IntToStr(L.Lines[0].H));
  Check((L.Lines[0].Bd = []) and (L.Lines[2].Bd = []) and (L.Lines[2].Shade = 0), 'the others have none');
  Check((L.Lines[1].BdL = L.MarginL) and (L.Lines[1].X0 > L.Lines[1].BdL), 'the text is inside the box');
  d.ApplyPara(1, 1, Default(TParaProps), [pfBorder, pfShade]);

  { footnotes: the notes are at the foot of the page their marker is on, and the text leaves room for them }
  d.SetPlainText(Words(60));
  for k := 1 to 40 do
  begin
    d.InsertText(DocPos(d.ParaCount - 1, d.ParaLength(d.ParaCount - 1)), #10 + Words(60), EmptyFormat);
  end;
  k := 0;
  for i := 0 to d.ParaCount - 1 do
    if i mod 3 = 0 then
    begin
      d.InsertNote(DocPos(i, d.ParaLength(i)), 'Note number ' + IntToStr(i));
      Inc(k);
    end;
  L.Run;
  Check(Length(L.Notes) = k, 'every footnote is placed: ' + IntToStr(Length(L.Notes)) + ' of ' + IntToStr(k));
  Check(L.PageCount > 1, 'several pages');
  nl := 0;
  for i := 0 to High(L.Notes) do
  begin
    if L.Notes[i].No <> i + 1 then Inc(nl);
    onp := -1;
    for k := 0 to High(L.Lines) do
      if (L.Lines[k].Para = L.Notes[i].Para) and L.Lines[k].Last then onp := L.Lines[k].Page;
    if onp <> L.Notes[i].Page then Inc(nl);
  end;
  Check(nl = 0, 'numbered in order, each on the page of its marker');
  nl := 0;
  for i := 0 to High(L.Lines) do
    if (L.Lines[i].Page <= High(L.NoteSep)) and (L.NoteSep[L.Lines[i].Page] > 0) and
       (L.Lines[i].Y + L.Lines[i].H > L.NoteSep[L.Lines[i].Page]) then Inc(nl);
  Check(nl = 0, 'no text runs into the notes');
  Check(L.Notes[0].Top + L.Notes[0].H <= L.PageH - L.MarginB, 'the notes are inside the page');
  d.SetPlainText('plain');
  L.Run;
  Check((Length(L.Notes) = 0), 'no notes after the notes are gone');

  { a shade on the paragraphs of a table cell is the background of the cell and adds no room }
  d.SetPlainText('before');
  k := d.InsertTable(0, 2, 2);
  L.Run;
  nl := L.Lines[1].H;
  tp := Default(TParaProps);
  tp.Has := [pfShade];
  tp.V.Shade := HighlightOn or $FFF8C8;
  d.ApplyPara(k, k, tp);
  L.Run;
  Check((L.Boxes[0].Shade <> 0) and (L.Boxes[1].Shade = 0), 'the cell has the shade, the next one does not');
  Check(L.Lines[1].H = nl, 'and the line is as tall as before: ' + IntToStr(L.Lines[1].H) + ' / ' + IntToStr(nl));
  d.SetPlainText('x');

  { a merged cell is one box as wide as the columns it covers }
  d.SetPlainText('before');
  k := d.InsertTable(0, 2, 3);
  L.Run;
  nl := Length(L.Boxes);
  d.TableMerge(k, k);
  L.Run;
  Check(Length(L.Boxes) = nl - 1, 'one box less for a merged cell: ' + IntToStr(Length(L.Boxes)));
  Check((L.Boxes[0].W = L.Boxes[1].W * 0 + L.Boxes[0].W) and (L.Boxes[0].W > L.Boxes[1].W) and (L.Boxes[0].X + L.Boxes[0].W = L.Boxes[1].X), 'it is wider and the next box follows it');
  Check(L.Boxes[0].Col = 1, 'its right border is that of the second column');
  d.SetPlainText('x');

  { a section: new page, its own number of columns, and the next one can go back to one }
  d.SetPlainText('one'#10 + Words(1500) + #10'three'#10'four');
  tp := Default(TParaProps);
  tp.Has := [pfSection];
  tp.V.SectCols := 2;
  d.ApplyPara(1, 1, tp);
  tp.V.SectCols := 1;
  d.ApplyPara(3, 3, tp);
  L.Run;
  Check(L.Lines[0].Page = 0, 'text before the section is on the first page');
  Check(L.Lines[L.ParaFirst[1]].Page = 1, 'the section starts on a new page');
  nl := 0;
  for i := 0 to High(L.Lines) do
    if (L.Lines[i].Para = 1) and (L.Lines[i].Column = 1) then Inc(nl);
  Check(nl > 10, 'the section has two columns: ' + IntToStr(nl));
  Check((L.PageGeo[0].Cols = 1) and (L.PageGeo[1].Cols = 2), 'each page knows its columns');
  Check((L.Lines[L.ParaFirst[2]].Column = 0) and (L.Lines[L.ParaFirst[3]].Page = L.Lines[L.ParaFirst[2]].Page + 0) or (L.Lines[L.ParaFirst[3]].Page > 1), 'after the section: one column again');
  Check(L.PageGeo[L.Lines[L.ParaFirst[3]].Page].Cols = 1, 'on a page of its own columns: ' + IntToStr(L.PageGeo[L.Lines[L.ParaFirst[3]].Page].Cols));
  d.SetPlainText('x');

  { text columns: the text fills the first column to the bottom, then the second, then the next page }
  d.SetPlainText(Words(3000));
  d.ApplyPara(0, 0, ParaAlign(pgLeft));
  L.Run;
  k := L.PageCount;
  ps := d.PageSetup;
  ps.Columns := 2;
  ps.ColumnGap := 720;
  d.PageSetup := ps;
  L.Run;
  nl := 0;
  for i := 0 to High(L.Lines) do if (L.Lines[i].Page = 0) and (L.Lines[i].Column = 0) then Inc(nl);
  onp := 0;
  for i := 0 to High(L.Lines) do if (L.Lines[i].Page = 0) and (L.Lines[i].Column = 1) then Inc(onp);
  Check((nl > 40) and (nl = onp), 'both columns of a page are filled alike: ' + IntToStr(nl) + ' and ' + IntToStr(onp));
  Check(L.Lines[High(L.Lines)].Column >= 0, 'lines have a column');
  { the first line of column 2 is at the top of the page and to the right of column 1 }
  k := 0;
  while (k < High(L.Lines)) and (L.Lines[k].Column = 0) do Inc(k);
  Check((L.Lines[k].Column = 1) and (L.Lines[k].Page = 0), 'column 2 follows column 1 on the same page');
  Check(L.Lines[k].Y = L.Lines[0].Y, 'at the same top: ' + IntToStr(L.Lines[k].Y));
  Check(L.Lines[k].X0 = L.Lines[0].X0 + L.Lines[0].BoxR - L.Lines[0].BoxL + 48, 'one column and a gap to the right: ' + IntToStr(L.Lines[k].X0));
  Check(L.Lines[k].BoxR <= L.PageW - L.MarginR, 'inside the right margin');
  Check(L.LineAtXY(0, L.Lines[k].X0 + 5, L.Lines[k].Y + 2) = k, 'a point in column 2 finds its line');
  { a column break sends the paragraph to the top of the next column }
  d.SetPlainText('first'#10'second'#10'third');
  tp := Default(TParaProps);
  tp.Has := [pfColBreak];
  tp.V.ColBreak := True;
  d.ApplyPara(1, 1, tp);
  L.Run;
  Check((L.Lines[0].Column = 0) and (L.Lines[1].Column = 1) and (L.Lines[1].Y = L.Lines[0].Y), 'a column break starts the next column');
  Check(L.Lines[2].Column = 1, 'and the text after it stays there');
  tp.V.ColBreak := False;
  d.ApplyPara(2, 2, tp);
  d.ApplyPara(1, 1, tp);
  tp.V.ColBreak := True;
  d.ApplyPara(1, 1, tp);
  d.ApplyPara(2, 2, tp);
  L.Run;
  Check((L.Lines[1].Column = 1) and (L.Lines[2].Column = 0) and (L.Lines[2].Page = 1), 'a column break in the last column goes to the next page');
  ps.Columns := 1;
  d.PageSetup := ps;

  L.Free; m.Free; d.Free;
  if fails = 0 then WriteLn('all layout tests passed') else begin WriteLn(fails, ' failed'); Halt(1); end;
end.
