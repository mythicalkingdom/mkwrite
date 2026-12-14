program pdf_test;
{$mode objfpc}{$H+}
{ Writes a PDF of a small two-page document and checks it. With poppler's pdfinfo / pdftotext installed the result is
  also read back: page count, page size and the text of both pages including the header and footer fields. }
uses SysUtils, Classes, uRich, uPdf;

var
  fails: Integer = 0;
  im, im2: Integer;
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

function Sh(const cmd, outFile: string): string;
var
  sl: TStringList;
begin
  Result := '';
  if ExecuteProcess('/bin/sh', ['-c', cmd + ' > ' + outFile + ' 2>&1']) <> 0 then Exit;
  sl := TStringList.Create;
  try
    sl.LoadFromFile(outFile);
    Result := sl.Text;
  finally
    sl.Free;
  end;
end;

var
  d: TRichDoc;
  a, f: TRunFormat;
  e: TDocPos;
  i: Integer;
  fn, info, txt: string;
  fs: TFileStream;
  head: array[0..4] of Char;
begin
  d := TRichDoc.Create;
  d.DefineSampleStyles;
  a := EmptyFormat;
  e := d.InsertText(DocPos(0, 0), 'Export test'#10, a);
  f := a; f.Style := 'Strong';
  e := d.InsertText(e, 'Some strong text', f);
  e := d.InsertText(e, ' and ordinary text with a caf'#$E9' and an umlaut '#$FC'.'#10, a);
  f := a; f.Props := PropsFlag(ffUnderline, True);
  e := d.InsertText(e, 'Underlined and coloured', f);
  e := d.InsertText(e, #10, a);
  for i := 1 to 60 do
    e := d.InsertText(e, 'Line number ' + IntToStr(i) + ' of the long list that must run onto a second page.'#10, a);
  d.SetParaStyle(0, 0, 'Title');
  d.SetLink(DocPos(1, 0), DocPos(1, 4), 'http://example.org/page');
  d.InsertText(d.DocEnd, 'bullet item'#10'numbered item'#10'nested item', a);
  d.SetParaStyle(d.ParaCount - 3, d.ParaCount - 3, 'List Bullet');
  d.SetParaStyle(d.ParaCount - 2, d.ParaCount - 1, 'List Number');
  d.Header.InsertText(DocPos(0, 0), 'Running header', EmptyFormat);
  d.Footer.InsertText(DocPos(0, 0), 'Page ', EmptyFormat);
  d.Footer.InsertField(DocPos(0, 5), fkPage, EmptyFormat);
  d.Footer.InsertText(DocPos(0, 6), ' of ', EmptyFormat);
  d.Footer.InsertField(DocPos(0, 10), fkPages, EmptyFormat);

  ForceDirectories('build/test');
  fn := 'build/test/out.pdf';
  ExportPdf(d, fn);
  fs := TFileStream.Create(fn, fmOpenRead);
  try
    FillChar(head, SizeOf(head), 0);
    fs.Read(head, 5);
    Check(head = '%PDF-', 'the file is a PDF');
    Check(fs.Size > 2000, 'and not empty');
  finally
    fs.Free;
  end;
  info := Sh('pdfinfo ' + fn, 'build/test/info.txt');
  if info = '' then
    WriteLn('(pdfinfo not available: the PDF was not read back)')
  else
  begin
    Check(Pos('Pages:           2', info) > 0, 'two pages: ' + info);
    Check(Pos('612 x 792', info) > 0, 'Letter size: ' + info);
    txt := Sh('pdftotext -layout ' + fn + ' -', 'build/test/out.txt');
    Check(Pos('Export test', txt) > 0, 'the title is in the PDF');
    Check(Pos('caf'#$C3#$A9, txt) > 0, 'accented letters survive');
    Check(Pos('Line number 1 ', txt) > 0, 'the text is there');
    Check(Pos('Running header', txt) > 0, 'header');
    Check(Pos('http://example.org/page', Sh('pdfinfo -url ' + fn, 'build/test/url.txt')) > 0, 'the link is in the PDF');
    Check((Pos(#$E2#$80#$A2' bullet item', txt) > 0) and (Pos('1. numbered item', txt) > 0) and (Pos('2. nested item', txt) > 0),
      'list markers: ' + txt);
    Check(Pos('Page 1 of 2', txt) > 0, 'footer of page 1: ' + txt);
    Check(Pos('Page 2 of 2', txt) > 0, 'footer of page 2');
  end;
  d.Free;
  { a table }
  d := TRichDoc.Create;
  d.SetPlainText('Above');
  d.InsertTable(0, 2, 2);
  d.InsertText(DocPos(1, 0), 'cellone', EmptyFormat);
  d.InsertText(DocPos(2, 0), 'celltwo', EmptyFormat);
  d.InsertText(DocPos(3, 0), 'cellthree', EmptyFormat);
  d.InsertText(DocPos(4, 0), 'cellfour', EmptyFormat);
  d.InsertText(DocPos(5, 0), 'Below', EmptyFormat);
  fn := 'build/test/table.pdf';
  ExportPdf(d, fn);
  if Sh('pdfinfo ' + fn, 'build/test/info2.txt') <> '' then
  begin
    txt := Sh('pdftotext -layout ' + fn + ' -', 'build/test/out2.txt');
    Check((Pos('cellone', txt) > 0) and (Pos('cellfour', txt) > 0) and (Pos('Below', txt) > 0), 'table text is in the PDF: ' + txt);
    Check((Pos('cellone', txt) < Pos('celltwo', txt)) and (Pos('celltwo', txt) < Pos('cellfour', txt)), 'in reading order');
    Check(Pos('cellone', txt) < Pos('cellthree', txt), 'row by row');
  end;
  d.Free;
  { pictures }
  d := TRichDoc.Create;
  d.SetPlainText('Before the picture'#10'x'#10'After the pictures');
  im := d.AddImage(LoadFile('tests/data/test.png'), 'png');
  im2 := d.AddImage(LoadFile('tests/data/test.jpg'), 'jpg');
  d.InsertImage(DocPos(1, 0), im, 3000, 1500, EmptyFormat);
  d.InsertImage(DocPos(1, 1), im2, 1500, 2000, EmptyFormat);
  d.DeleteRange(DocPos(1, 2), DocPos(1, 3));
  fn := 'build/test/pics.pdf';
  ExportPdf(d, fn);
  if Sh('pdfinfo ' + fn, 'build/test/info3.txt') <> '' then
  begin
    txt := Sh('pdfimages -list ' + fn, 'build/test/img.txt');
    if txt <> '' then Check((Pos(' 200   100 ', txt) > 0) and (Pos(' 120   160 ', txt) > 0), 'both pictures are in the PDF: ' + txt);
  end;
  d.Free;
  { justified text: the words are all there (the straight right edge is checked in the layout test) }
  d := TRichDoc.Create;
  d.SetPlainText('alpha beta gamma delta epsilon zeta eta theta iota kappa lambda mu nu xi omicron pi rho sigma tau upsilon phi chi psi omega alpha beta gamma delta epsilon zeta eta theta iota kappa lambda mu nu xi omicron pi rho sigma tau upsilon phi chi psi omega');
  d.ApplyPara(0, 0, ParaAlign(pgJustify));
  fn := 'build/test/just.pdf';
  ExportPdf(d, fn);
  if Sh('pdfinfo ' + fn, 'build/test/info4.txt') <> '' then
  begin
    txt := Sh('pdftotext -layout ' + fn + ' -', 'build/test/out4.txt');
    Check((Pos('alpha', txt) > 0) and (Pos('omega', txt) > 0) and (Pos('upsilon', txt) > 0), 'justified text is in the PDF: ' + txt);
  end;
  d.Free;
  { a link to a bookmark on another page is a jump }
  d := TRichDoc.Create;
  txt := 'go to the end'#10;
  for i := 1 to 120 do txt := txt + 'filler line ' + IntToStr(i) + #10;
  d.SetPlainText(UTF8Decode(txt) + 'the target');
  d.SetLink(DocPos(0, 6), DocPos(0, 13), '#the end');
  d.SetBookmark(d.ParaCount - 1, 'the end');
  fn := 'build/test/goto.pdf';
  ExportPdf(d, fn);
  txt := LoadFile(fn);
  Check((Pos('/S /GoTo', txt) > 0) and (Pos('mkwrite-goto', txt) = 0), 'a link to a bookmark became a GoTo action');
  if Sh('pdfinfo ' + fn, 'build/test/info5.txt') <> '' then
    Check(Pos('3', Copy(Sh('pdfinfo ' + fn, 'build/test/info6.txt'), Pos('Pages:', Sh('pdfinfo ' + fn, 'build/test/info6.txt')) + 6, 14)) > 0, 'the PDF still has its pages');
  d.Free;
  if fails = 0 then WriteLn('all pdf tests passed') else begin WriteLn(fails, ' failed'); Halt(1); end;
end.
