program layout_test;
{$mode objfpc}{$H+}
uses SysUtils, uRich, uLayout;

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
  i, k, onp: Integer;
  e: TDocPos;
  pr: TParaProps;
  fl: TLineArray;
  fh: Integer;
  dst: TParaStyle;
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

  L.Free; m.Free; d.Free;
  if fails = 0 then WriteLn('all layout tests passed') else begin WriteLn(fails, ' failed'); Halt(1); end;
end.
