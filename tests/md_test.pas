program md_test;
{$mode objfpc}{$H+}
uses SysUtils, Classes, uRich, uMarkdown;

var
  fails: Integer = 0;
  d: TRichDoc;
  w: TStringList;
  pos_: Integer;

procedure Check(c: Boolean; const msg: string);
begin
  if not c then begin WriteLn('FAIL: ', msg); Inc(fails); end;
end;

function Imp(const s: UnicodeString): TRichDoc;
begin
  w.Clear;
  d.Free;
  d := TRichDoc.Create;
  ImportMarkdown(d, s, w);
  Result := d;
end;

{ style of the run of paragraph p that contains offset o }
function RunStyle(p, o: Integer): string;
var
  i, pos: Integer;
begin
  Result := '?';
  pos := 0;
  for i := 0 to d.RunCount(p) - 1 do
  begin
    if (o >= pos) and (o < pos + Length(d.Run(p, i).Text)) then Exit(d.Run(p, i).Fmt.Style);
    Inc(pos, Length(d.Run(p, i).Text));
  end;
end;

begin
  w := TStringList.Create;
  d := nil;

  Imp('# Title'#10#10'Some *italic*, **bold**, ***both***, `code` and ~~gone~~ text.'#10'second line'#10#10'## Sub');
  Check(d.ParaCount = 3, 'three paragraphs, got ' + IntToStr(d.ParaCount));
  Check((d.ParaAt(0).StyleName = 'Heading 1') and (d.ParaText(0) = 'Title'), 'heading 1');
  Check(d.ParaAt(1).StyleName = 'Normal', 'paragraph');
  Check(Pos('text. second line', d.ParaText(1)) > 0, 'lines are joined: ' + d.ParaText(1));
  Check(Pos('*', d.ParaText(1)) = 0, 'no markers left: ' + d.ParaText(1));
  Check(RunStyle(1, Pos('italic', d.ParaText(1)) - 1) = 'Emphasis', 'italic -> Emphasis');
  Check(RunStyle(1, Pos('bold,', d.ParaText(1)) - 1) = 'Strong', 'bold -> Strong');
  Check((RunStyle(1, Pos('both', d.ParaText(1)) - 1) = 'Strong') and
        (ffItalic in d.Run(1, 5).Fmt.Props.Flags), 'both -> Strong plus italic');
  Check(RunStyle(1, Pos('code', d.ParaText(1)) - 1) = 'Code', 'code span');
  Check(d.ParaAt(2).StyleName = 'Heading 2', 'heading 2');
  Check(d.FindStyle('Code', pos_) , 'Code style defined');

  Imp('Setext'#10'======'#10#10'Sub'#10'---'#10);
  Check((d.ParaAt(0).StyleName = 'Heading 1') and (d.ParaAt(1).StyleName = 'Heading 2') and (d.ParaCount = 2), 'setext headings');

  Imp('> quoted *text*'#10'> more'#10#10'after');
  Check((d.ParaAt(0).StyleName = 'Quote') and (d.ParaText(0) = 'quoted text more'), 'quote: ' + d.ParaText(0));
  Check(d.ParaAt(1).StyleName = 'Normal', 'after the quote');

  Imp('```pascal'#10'begin'#10'  x := *2*;'#10'end'#10'```'#10'text'#10#10'    indented'#10'    code');
  Check((d.ParaCount = 6) and (d.ParaAt(0).StyleName = 'Preformatted') and (d.ParaText(1) = '  x := *2*;'), 'fenced code is kept verbatim');
  Check((d.ParaAt(3).StyleName = 'Normal') and (d.ParaAt(4).StyleName = 'Preformatted') and (d.ParaText(5) = 'code'), 'indented code');

  Imp('- one'#10'- two'#10'  - nested'#10'1. first'#10'2. second'#10#10'plain');
  Check(d.ParaCount = 6, 'six paragraphs, got ' + IntToStr(d.ParaCount));
  Check((d.ParaAt(0).StyleName = 'List Bullet') and (d.ParaText(0) = 'one') and (d.ParaStyle(0).ListKind = lkBullet), 'bullet item is a real list item');
  Check((d.ParaStyle(1).ListLevel = 0) and (d.ParaStyle(2).ListLevel = 1) and (d.ParaStyle(2).ListKind = lkBullet), 'nested item is one level in');
  Check((d.ParaAt(3).StyleName = 'List Number') and (d.ParaText(3) = 'first') and (d.ParaStyle(4).ListKind = lkNumber), 'numbered items');
  Check(d.ParaStyle(5).ListKind = lkNone, 'the list ends');

  Imp('See [the site](http://x.org/a_b_c) and ![logo](l.png) and <http://y.org>.'#10#10'snake_case_name and a*b*c.');
  Check(d.ParaText(0) = 'See the site and logo and http://y.org.', 'links, images, autolinks: ' + d.ParaText(0));
  Check(d.ParaText(1) = 'snake_case_name and abc.', 'underscores inside words are text, * inside words is emphasis: ' + d.ParaText(1));
  Check((d.LinkAt(DocPos(0, 6)) = 'http://x.org/a_b_c') and (d.LinkAt(DocPos(0, 0)) = ''), 'a link has its address');
  Check((d.ParaAt(0).Runs[1].Text = 'the site') and (d.ParaAt(0).Runs[1].Fmt.Style = 'Hyperlink'), 'and the Hyperlink style');
  Check(d.LinkAt(DocPos(0, Pos('logo', d.ParaText(0)))) = '', 'an image is no link');
  Check(d.LinkAt(DocPos(0, Length(d.ParaText(0)) - 3)) = 'http://y.org', 'an autolink');
  Check(w.Count = 1, 'warns only about the image: ' + w.Text);

  w.Clear;
  ImportMarkdown(d, 'A ![the gradient](test.png "title") here, ![gone](nofile.png) and ![web](http://x.org/a.png).', w, 'tests/data');
  Check((d.ImageCount = 1) and (d.ImageAt(1).Alt = 'the gradient') and (d.ImageAt(1).PxW = 200), 'a local picture is loaded');
  Check((d.Run(0, 1).Fmt.Image = 1) and (d.ParaText(0)[3] = ImageChar), 'and put in the text');
  Check(Pos('gone and web', d.ParaText(0)) > 0, 'missing and web pictures become their description: ' + d.ParaText(0));
  Check(w.Count = 1, 'one warning for those: ' + w.Text);
  ImportMarkdown(d, '![x](tests/data/test.jpg)', w, '');
  Check((d.ImageCount = 1) and (d.ImageAt(1).Mime = 'image/jpeg'), 'a path from the working folder, a JPEG');

  Imp('a \*literal\* star'#10#10'| a | b |'#10'|---|---|'#10'| 1 | 2 |'#10#10'---'#10'end');
  Check(d.ParaText(0) = 'a *literal* star', 'escapes');
  Check(d.InTable(1) and (d.TableRows(1) = 2) and (Length(d.TableProps(1).Cols) = 2) and (d.TableProps(1).HeaderRows = 1), 'a real table with a header row');
  Check((d.ParaText(1) = 'a') and (d.ParaText(2) = 'b') and (d.ParaText(3) = '1') and (d.ParaText(4) = '2'), 'its cells');
  Check((d.ParaAt(3).Cell.Row = 1) and (d.ParaAt(3).Cell.Col = 0), 'row by row');
  Check(not d.InTable(5) and (d.ParaText(5) = 'end'), 'the rule is dropped and a paragraph follows the table: ' + d.ParaText(5));
  Check(w.Count = 1, 'warns only about the rule: ' + w.Text);
  Imp('| x | y | z |'#10'|---|---|---|'#10'| only one |'#10'| **b** | [l](http://a.org) | q | extra |');
  Check((d.TableRows(0) = 3) and (Length(d.TableProps(0).Cols) = 3), 'ragged rows are made even');
  Check((d.ParaText(3) = 'only one') and (d.ParaText(4) = '') and (d.ParaText(6) = 'b') and (d.ParaText(8) = 'q'), 'short rows are filled, long ones cut');
  Check(d.LinkAt(DocPos(7, 0)) = 'http://a.org', 'inline formatting in cells');
  Check(d.ParaCount = 10, 'with a paragraph at the end: ' + IntToStr(d.ParaCount));
  Imp('| a |'#10'|---|'#10'| 1 |'#10#10'| b |'#10'|---|'#10'| 2 |');
  Check(d.ParaCount = 6, 'two tables are told apart by a paragraph: ' + IntToStr(d.ParaCount));
  Imp('> | a | b |'#10'> |---|---|'#10'> | 1 | 2 |');
  Check(not d.InTable(0) and (d.ParaText(0) = 'a | b'), 'in a quote a table stays rows');

  Imp('Empty'#13#10#13#10'CRLF text');
  Check(d.ParaCount = 2, 'CRLF');
  Imp('');
  Check(d.ParaCount = 1, 'empty input gives an empty document');
  Check(not d.CanUndo, 'no undo history after an import');

  { a numbered list that starts at another number }
  Imp('3. three'#10'4. four'#10#10'text'#10#10'1. one'#10'2. two'#10);
  Check((d.ParaStyle(0).ListStart = 3) and (d.ParaStyle(1).ListStart = 0) and (d.ParaStyle(3).ListStart = 0) , 'a list starting at 3 keeps its number');
  d.Free;
  w.Free;
  if fails = 0 then WriteLn('all markdown tests passed') else begin WriteLn(fails, ' failed'); Halt(1); end;
end.
