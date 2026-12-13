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
begin
  d := TRichDoc.Create;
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

  L.Free; m.Free; d.Free;
  if fails = 0 then WriteLn('all layout tests passed') else begin WriteLn(fails, ' failed'); Halt(1); end;
end.
