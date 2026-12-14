program docx_test;
{$mode objfpc}{$H+}
uses SysUtils, Classes, Zipper, uRich, uDocx, uDocxOut, uToc;

type
  TOnePage = class
    function Page(Para: Integer): Integer;
  end;

function TOnePage.Page(Para: Integer): Integer;
begin
  Result := 2;
end;

var
  fails: Integer = 0;
  d, e: TRichDoc;
  w, w2: TStringList;
  pg: TPageSetup;
  k: Integer;
  pa: TPara;
  tb: TTableProps;
  tpr: TParaProps;
  op: TOnePage;

function LoadPng: RawByteString;
var
  fs: TFileStream;
begin
  fs := TFileStream.Create('tests/data/test.png', fmOpenRead);
  try
    SetLength(Result, fs.Size);
    fs.ReadBuffer(Result[1], fs.Size);
  finally
    fs.Free;
  end;
end;

procedure Check(c: Boolean; const msg: string);
begin
  if not c then begin Inc(fails); WriteLn('FAIL: ', msg); end;
end;

begin
  w := TStringList.Create;
  d := TRichDoc.Create;
  ImportDocx(d, 'tests/data/sample.docx', w);

  Check(d.ParaCount = 19, 'paragraphs: ' + IntToStr(d.ParaCount));
  { defaults and page }
  d.FindStyle('Normal', k);
  Check((d.StyleAt(k).Char.FontName = 'Calibri') and (d.StyleAt(k).Char.SizeHalfPt = 22), 'Normal gets the default font and size');
  Check((d.PageSetup.Width = 11906) and (d.PageSetup.Height = 16838) and (d.PageSetup.MarginLeft = 1200) and d.PageSetup.DifferentFirst, 'page setup');
  { styles }
  Check(d.ParaStyleName(0) = 'Heading 1', 'heading maps to Heading 1');
  Check(not (cfSize in d.ParaAt(0).Runs[0].Fmt.Props.Has), 'a mapped style brings no direct size');
  pa := d.ParaAt(1);
  Check((pa.Runs[0].Text = 'Plain ') and (cfBold in pa.Runs[1].Fmt.Props.Has) and (ffBold in pa.Runs[3].Fmt.Props.Flags), 'bold direct, and from a character style');
  Check((pa.Runs[5].Fmt.Props.SizeHalfPt = 40) and (pa.Runs[5].Fmt.Props.Color = $FF0000), 'size and colour');
  Check(Pos(#9, d.ParaAt(1).Runs[High(d.ParaAt(1).Runs)].Text) > 0, 'a tab');
  { links and bookmarks }
  pa := d.ParaAt(2);
  Check((pa.Runs[1].Fmt.Link = 'http://example.org/') and (pa.Runs[3].Fmt.Link = '#target'), 'links');
  Check(d.ParaAt(3).Bookmark = 'target', 'bookmark');
  { an unknown style is kept as direct formatting }
  Check((d.ParaStyle(4).Align = pgCenter) and (ffItalic in d.ParaAt(4).Runs[0].Fmt.Props.Flags) and (d.ParaAt(4).Runs[0].Fmt.Props.SizeHalfPt = 30), 'unknown style as direct formatting');
  { lists }
  Check((d.ParaStyle(5).ListKind = lkBullet) and (d.ParaStyle(6).ListLevel = 1) and (d.ParaStyle(7).ListKind = lkNumber), 'lists');
  Check(d.ParaStyle(9).ListStart = 1, 'a new list restarts');
  { tracked changes }
  Check(d.PlainText <> '', 'text');
  Check((Length(d.ParaAt(10).Runs) = 1) and (d.ParaAt(10).Runs[0].Text = 'kept inserted'), 'deleted text is gone, inserted text stays');
  { the table: 3 columns, the header cell spans two }
  Check((d.ParaAt(11).Cell.Table > 0) and (d.ParaAt(15).Cell.Col = 2) and (d.ParaAt(16).Cell.Table = 0), 'table cells');
  Check((d.ParaAt(12).Cell.Col = 1) and (d.CellSpan(12) = 2) and (d.CellSpan(11) = 1), 'the header cell that spans two columns is one cell');
  tb := d.TableProps(11);
  Check((Length(tb.Cols) = 3) and (tb.HeaderRows = 1) and (tb.Cols[0] = 3000), 'widths and header row');
  Check(d.ParaAt(13).Runs[0].Text = 'a a2', 'paragraphs of a cell are joined');
  { page break, picture, field link }
  Check(d.ParaStyle(16).BreakBefore, 'page break');
  Check(d.ImageCount = 1, 'picture');
  Check(d.ParaAt(18).Runs[0].Fmt.Link = 'http://field.example/', 'link made by a field');
  { header and footer }
  Check(d.Header.PlainText = 'Running head', 'header');
  Check((d.HeaderFirst <> nil) and (d.HeaderFirst.PlainText = 'First page head'), 'header of the first page');
  Check(d.Footer.ParaAt(0).Runs[1].Fmt.Field = fkPage, 'page number field');
  Check(d.Footer.PlainText = 'Page # of #', 'footer text: ' + string(UTF8Encode(d.Footer.PlainText)));
  Check(w.Count = 0, 'no warnings: ' + w.CommaText);

  { the same document written as .docx and read again }
  tpr := Default(TParaProps);
  Include(tpr.Has, pfTabs);
  SetLength(tpr.V.Tabs, 2);
  tpr.V.Tabs[0].Pos := 2160; tpr.V.Tabs[0].Align := taRight; tpr.V.Tabs[0].Leader := tlLine;
  tpr.V.Tabs[1].Pos := 4320; tpr.V.Tabs[1].Align := taDecimal;
  d.ApplyPara(3, 3, tpr);
  SaveDocx(d, 'build/test/roundtrip.docx');
  e := TRichDoc.Create;
  w.Clear;
  ImportDocx(e, 'build/test/roundtrip.docx', w);
  Check(e.ParaCount = d.ParaCount, 'round trip: same number of paragraphs: ' + IntToStr(e.ParaCount));
  Check((e.CellSpan(12) = 2) and (e.CellSpan(11) = 1), 'round trip: the merged cell');
  Check(e.PlainText = d.PlainText, 'round trip: same text');
  Check(e.ParaStyleName(0) = 'Heading 1', 'round trip: styles');
  Check((e.ParaStyle(6).ListKind = lkBullet) and (e.ParaStyle(6).ListLevel = 1) and (e.ParaStyle(7).ListKind = lkNumber), 'round trip: lists');
  Check(e.ParaStyle(9).ListStart = 1, 'round trip: a list restarts');
  Check((Length(e.ParaStyle(3).Tabs) = 2) and (e.ParaStyle(3).Tabs[0].Pos = 2160) and (e.ParaStyle(3).Tabs[0].Align = taRight) and
        (e.ParaStyle(3).Tabs[1].Align = taDecimal) and (e.ParaStyle(3).Tabs[0].Leader = tlLine) and (Length(e.ParaStyle(2).Tabs) = 0), 'round trip: tab stops');
  Check((e.ParaAt(2).Runs[1].Fmt.Link = 'http://example.org/') and (e.ParaAt(2).Runs[3].Fmt.Link = '#target') and (e.ParaAt(3).Bookmark = 'target'), 'round trip: links and bookmark');
  Check((e.ParaAt(1).Runs[5].Fmt.Props.SizeHalfPt = 40) and (e.ParaAt(1).Runs[5].Fmt.Props.Color = $FF0000), 'round trip: direct formatting');
  Check((e.ParaAt(11).Cell.Table > 0) and (e.TableProps(11).HeaderRows = 1) and (Length(e.TableProps(11).Cols) = 3) and (e.TableProps(11).Cols[1] = 2000), 'round trip: table');
  Check(e.ParaStyle(16).BreakBefore and (e.ImageCount = 1), 'round trip: page break and picture');
  Check((e.PageSetup.Width = 11906) and (e.PageSetup.MarginLeft = 1200) and e.PageSetup.DifferentFirst, 'round trip: page setup');
  Check((e.Header.PlainText = 'Running head') and (e.HeaderFirst.PlainText = 'First page head') and (e.Footer.PlainText = 'Page # of #'), 'round trip: header and footer');
  e.FindStyle('Normal', k);
  Check((e.StyleAt(k).Char.FontName = 'Calibri') or (e.DefaultAttrs.FontName <> ''), 'round trip: default font');
  e.Free;
  DeleteFile('build/test/roundtrip.docx');
  d.Free;
  { a table of contents survives as styled paragraphs that mkwrite knows as one }
  e := TRichDoc.Create;
  e.SetPlainText(''#10'Chapter');
  e.SetParaStyle(1, 1, 'Heading 1');
  op := TOnePage.Create;
  InsertToc(e, 0, 3, True, @op.Page, k);
  SaveDocx(e, 'build/test/toc.docx');
  d := TRichDoc.Create;
  ImportDocx(d, 'build/test/toc.docx', w);
  Check((d.ParaStyleName(0) = 'TOC 1') and (d.StyleRole('TOC 1') = 'toc'), 'table of contents styles come back: ' + d.ParaStyleName(0));
  Check(d.ParaText(0) = 'Chapter'#9'2', 'table of contents text: ' + string(UTF8Encode(d.ParaText(0))));
  Check((Length(d.ParaStyle(0).Tabs) = 1) and (d.ParaStyle(0).Tabs[0].Leader = tlDots), 'with its dotted tab');
  op.Free;

  { a picture bigger than its table cell is written no bigger than the cell (Word does not shrink it as the layout does) }
  d := TRichDoc.Create;
  d.SetPlainText('x');
  d.InsertTable(0, 1, 2);
  tb := d.TableProps(1);
  Check(Length(tb.Cols) >= 2, 'a table with columns');
  k := d.AddImage(LoadPng, 'big');
  d.InsertImage(DocPos(1, 0), k, 9000, 6000, EmptyFormat);
  SaveDocx(d, 'build/test/pic.docx');
  with TUnZipper.Create do
  try
    FileName := 'build/test/pic.docx';
    OutputPath := 'build/test';
    Files.Add('word/document.xml');
    UnZipAllFiles;
  finally
    Free;
  end;
  w2 := TStringList.Create;
  w2.LoadFromFile('build/test/word/document.xml');
  k := Pos('<wp:extent cx="', w2.Text);
  Check(k > 0, 'the picture is written');
  if k > 0 then
    Check(StrToIntDef(Copy(w2.Text, k + 15, Pos('"', Copy(w2.Text, k + 15, 20)) - 1), 0) <= (tb.Cols[0] - 216) * 635,
      'the picture fits its cell: ' + Copy(w2.Text, k, 40));
  w2.Free;
  d.Free;

  { text columns go through DOCX }
  d := TRichDoc.Create;
  d.SetPlainText('cols');
  pg := d.PageSetup;
  pg.Columns := 3;
  pg.ColumnGap := 500;
  d.PageSetup := pg;
  SaveDocx(d, 'build/test/cols.docx');
  e := TRichDoc.Create;
  ImportDocx(e, 'build/test/cols.docx', w);
  Check((e.PageSetup.Columns = 3) and (e.PageSetup.ColumnGap = 500), 'columns and their gap come back: ' + IntToStr(e.PageSetup.Columns) + ', ' + IntToStr(e.PageSetup.ColumnGap));
  d.Free;
  e.Free;
  d := TRichDoc.Create;
  d.SetPlainText('one'#10'two');
  tpr := Default(TParaProps);
  tpr.Has := [pfColBreak];
  tpr.V.ColBreak := True;
  d.ApplyPara(1, 1, tpr);
  SaveDocx(d, 'build/test/cb.docx');
  e := TRichDoc.Create;
  ImportDocx(e, 'build/test/cb.docx', w);
  Check(e.ParaStyle(1).ColBreak and not e.ParaStyle(0).ColBreak, 'a column break comes back from DOCX');
  Check(e.ParaText(1) = 'two', 'without extra text: ' + string(UTF8Encode(e.ParaText(1))));
  d.Free;
  e.Free;

  { borders and shading }
  d := TRichDoc.Create;
  d.SetPlainText('boxed'#10'plain');
  tpr := Default(TParaProps);
  tpr.Has := [pfBorder, pfShade];
  tpr.V.Borders := [bsTop, bsBottom, bsRight];
  tpr.V.BorderColor := $C00000;
  tpr.V.Shade := HighlightOn or $FFF8C8;
  d.ApplyPara(0, 0, tpr);
  SaveDocx(d, 'build/test/bd.docx');
  e := TRichDoc.Create;
  ImportDocx(e, 'build/test/bd.docx', w);
  Check(e.ParaStyle(0).Borders = [bsTop, bsBottom, bsRight], 'borders come back from DOCX');
  Check(e.ParaStyle(0).BorderColor = $C00000, 'and their colour');
  Check((e.ParaStyle(0).Shade and $FFFFFF) = $FFF8C8, 'and the shading');
  Check((e.ParaStyle(1).Borders = []) and (e.ParaStyle(1).Shade = 0), 'the other paragraph has none');
  d.Free;
  e.Free;

  { sections with their own columns }
  d := TRichDoc.Create;
  d.SetPlainText('one'#10'two'#10'three'#10'four');
  tpr := Default(TParaProps);
  tpr.Has := [pfSection];
  tpr.V.SectCols := 2;
  d.ApplyPara(1, 1, tpr);
  tpr.V.SectCols := 1;
  d.ApplyPara(3, 3, tpr);
  SaveDocx(d, 'build/test/sec.docx');
  e := TRichDoc.Create;
  ImportDocx(e, 'build/test/sec.docx', w);
  Check((e.ParaStyle(0).SectCols = 0) and (e.ParaStyle(1).SectCols = 2) and (e.ParaStyle(2).SectCols = 0) and (e.ParaStyle(3).SectCols = 1), 'sections come back from DOCX');
  Check(e.ParaCount = 4, 'and no paragraph is added');
  d.Free;
  e.Free;

  { footnotes }
  d := TRichDoc.Create;
  d.SetPlainText('one'#10'two');
  d.InsertNote(DocPos(0, 3), 'First note');
  d.InsertNote(DocPos(1, 3), 'Second & <last>');
  SaveDocx(d, 'build/test/fn.docx');
  e := TRichDoc.Create;
  ImportDocx(e, 'build/test/fn.docx', w);
  Check((e.Run(0, 1).Fmt.Field = fkNote) and (e.Run(0, 1).Fmt.Note = 'First note'), 'a footnote comes back from DOCX');
  Check(e.Run(1, 1).Fmt.Note = 'Second & <last>', 'with its text, characters escaped');
  Check(e.ParaText(0) = 'one#', 'one character for the marker');
  d.Free;
  e.Free;

  w.Free;
  if fails = 0 then WriteLn('all docx tests passed') else Halt(1);
end.
