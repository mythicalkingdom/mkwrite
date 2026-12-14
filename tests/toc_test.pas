program toc_test;
{$mode objfpc}{$H+}
uses SysUtils, Classes, uRich, uToc, uOdt;

type
  TPager = class
    function Page(Para: Integer): Integer;
  end;

var
  fails: Integer = 0;
  d: TRichDoc;
  pg: TPager;
  n, first, count: Integer;
  s: TStyleDef;
  e: TRichDoc;
  extra: TParaArray;

function TPager.Page(Para: Integer): Integer;
begin
  Result := Para div 4 + 1;       { four paragraphs to a page }
end;

procedure Check(c: Boolean; const msg: string);
begin
  if not c then begin Inc(fails); WriteLn('FAIL: ', msg); end;
end;

begin
  pg := TPager.Create;
  d := TRichDoc.Create;
  d.SetPlainText(''#10'Intro'#10'text a'#10'Details'#10'text b'#10'text c'#10'Summary'#10'text d');
  d.SetParaStyle(1, 1, 'Heading 1');
  d.SetParaStyle(3, 3, 'Heading 2');
  d.SetParaStyle(6, 6, 'Heading 1');
  { a style of the user's own with an outline level counts too }
  s := Default(TStyleDef);
  s.Name := 'Chapter';
  s.BasedOn := 'Normal';
  s.OutlineLevel := 1;
  d.DefineStyle(s);
  d.SetParaStyle(7, 7, 'Chapter');

  first := InsertToc(d, 0, 3, True, @pg.Page, n);
  Check((first = 0) and (n = 4), 'four entries, in the empty paragraph: ' + IntToStr(n));
  Check(d.ParaCount = 11, 'the empty paragraph became the table: ' + IntToStr(d.ParaCount));
  Check(d.ParaStyleName(0) = 'TOC 1', 'level 1 style: ' + d.ParaStyleName(0));
  Check(d.ParaStyleName(1) = 'TOC 2', 'level 2 style');
  Check(d.ParaStyleName(3) = 'TOC 1', 'a style with an outline level is an entry');
  { the headings are now at 4, 6, 9 and 10: pages 2, 2, 3 and 3 }
  Check(d.ParaText(0) = 'Intro'#9'2', 'entry with its page: ' + string(UTF8Encode(d.ParaText(0))));
  Check(d.ParaText(1) = 'Details'#9'2', 'page of the second: ' + string(UTF8Encode(d.ParaText(1))));
  Check(d.ParaText(2) = 'Summary'#9'3', 'page of the third');
  Check(d.ParaText(3) = 'text d'#9'3', 'a chapter');
  Check(d.StyleRole('TOC 2') = 'toc', 'role');
  Check((Length(d.ParaStyle(0).Tabs) = 1) and (d.ParaStyle(0).Tabs[0].Align = taRight) and (d.ParaStyle(0).Tabs[0].Leader = tlDots), 'right tab with dots');
  Check(d.ParaStyle(1).LeftIndent > d.ParaStyle(0).LeftIndent, 'level 2 is indented');
  Check(d.ParaAt(0).Runs[0].Fmt.Link <> '', 'entries are links');
  Check(d.FindBookmark(Copy(d.ParaAt(0).Runs[0].Fmt.Link, 2, 100)) = 4, 'the link goes to the heading');
  Check(FindToc(d, 8, first, count) and (first = 0) and (count = 4), 'the table is found');

  { more text before the headings, then update: the numbers follow }
  SetLength(extra, 1);
  extra[0] := Default(TPara);
  extra[0].StyleName := 'Normal';
  d.ReplaceBlock(0, 0, extra);
  Check(UpdateToc(d, 0, @pg.Page, n) and (n = 4), 'update');
  Check(d.ParaCount = 12, 'the table was replaced, not added to: ' + IntToStr(d.ParaCount));
  Check(FindToc(d, 0, first, count) and (count = 4), 'still four entries');

  { only the first level: Details goes }
  d.Free;
  d := TRichDoc.Create;
  d.SetPlainText(''#10'A'#10'b'#10'B'#10'c');
  d.SetParaStyle(1, 1, 'Heading 1');
  d.SetParaStyle(3, 3, 'Heading 2');
  InsertToc(d, 0, 1, False, @pg.Page, n);
  Check((n = 1) and (d.ParaText(0) = 'A'), 'one level, no page numbers: ' + string(UTF8Encode(d.ParaText(0))));
  d.SetParaStyle(4, 4, 'Heading 1');
  UpdateToc(d, 0, @pg.Page, n);
  Check((n = 2) and (d.ParaText(1) = 'c'), 'update keeps the settings: ' + IntToStr(n));

  { no headings }
  d.Free;
  d := TRichDoc.Create;
  d.SetPlainText('just text');
  first := InsertToc(d, 0, 3, True, @pg.Page, n);
  Check((n = 0) and (d.ParaText(first) = 'No headings found'), 'no headings');

  { undo is one step }
  d.Free;
  d := TRichDoc.Create;
  d.SetPlainText(''#10'H'#10'x');
  d.SetParaStyle(1, 1, 'Heading 1');
  d.ClearUndo;
  InsertToc(d, 0, 3, True, @pg.Page, n);
  d.Undo;
  Check((d.ParaCount = 3) and (d.ParaText(0) = '') and (d.ParaBookmark(1) = ''), 'undo takes it all back: ' + IntToStr(d.ParaCount));

  { saved and loaded, it is still a table of contents that can be updated }
  d.Free;
  d := TRichDoc.Create;
  d.SetPlainText(''#10'H'#10'x');
  d.SetParaStyle(1, 1, 'Heading 1');
  InsertToc(d, 0, 3, True, @pg.Page, n);
  SaveOdt(d, 'build/test/toc.odt');
  e := TRichDoc.Create;
  LoadOdt(e, 'build/test/toc.odt');
  Check(FindToc(e, 0, first, count) and (count = 1), 'ODT keeps the table of contents');
  Check(UpdateToc(e, 0, @pg.Page, n), 'and it can be updated');
  e.Free;
  d.Free;
  pg.Free;
  if fails = 0 then WriteLn('all table of contents tests passed') else Halt(1);
end.
