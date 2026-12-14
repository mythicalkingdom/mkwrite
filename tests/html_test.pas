program html_test;
{$mode objfpc}{$H+}
uses SysUtils, Classes, StrUtils, uRich, uMarkdown, uHtml;

var
  fails: Integer = 0;
  d: TRichDoc;
  w: TStringList;
  h: string;

procedure Check(c: Boolean; const msg: string);
begin
  if not c then begin WriteLn('FAIL: ', msg); Inc(fails); end;
end;

function Has(const s: string): Boolean;
begin
  Result := Pos(s, h) > 0;
end;

function Count(const sub: string): Integer;
var
  p: Integer;
begin
  Result := 0;
  p := Pos(sub, h);
  while p > 0 do
  begin
    Inc(Result);
    p := PosEx(sub, h, p + 1);
  end;
end;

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

var
  im, i: Integer;
  pr: TParaProps;
  fmt: TRunFormat;
begin
  w := TStringList.Create;
  d := TRichDoc.Create;
  ImportMarkdown(d, '# Heading One'#10#10'Some *italic* and **bold** text with a [link](http://example.com/a?b=1&c=2) & <tags>.'#10#10 +
    '- one'#10'  - nested'#10'- two'#10#10'1. first'#10'2. second'#10#10'| Name | Age |'#10'|---|---|'#10'| Ann | 31 |'#10#10'> quoted'#10, w);
  h := HtmlFromDoc(d, True, 'T & T');
  Check(Has('<!DOCTYPE html>') and Has('<meta charset="utf-8">') and Has('<title>T &amp; T</title>'), 'a page with a title');
  Check(Has('<h1 class="heading-1"'), 'a heading is h1 with its style as class: ' + h);
  Check(Has('<em class="emphasis">italic</em>') and Has('<strong class="strong">bold</strong>'), 'emphasis and strong are em and strong with their classes');
  Check(Has('<a href="http://example.com/a?b=1&amp;c=2">link</a>'), 'a link, escaped');
  Check(Has('&amp; &lt;tags&gt;.'), 'text is escaped');
  Check(Has('<ul><li class="list-bullet" data-role="list-bullet">one<ul><li class="list-bullet" data-role="list-bullet">nested</li></ul></li>'#10'<li'), 'a nested list: ' + h);
  Check(Has('<ol>') and Has('>second</li>'), 'a numbered list');
  Check(Has('<table class="table bordered"') and Has('<thead>') and Has('<th>') and Has('Ann') and Has('</tbody>'), 'a table with a header row');
  Check(Has('<colgroup>') , 'column widths');
  Check(Has('<blockquote'), 'a quote');
  Check(Has('<style>') and Has('.heading-1{') and Has('font-size:'), 'the style sheet is in the page');
  { balanced tags: every list and table closes }
  Check((Count('<ul>') = Count('</ul>')) and (Count('<ol>') = Count('</ol>')) and (Count('<li') = Count('</li>')) and
    (Count('<table') = Count('</table>')) and (Count('<tr>') = Count('</tr>')) and (Count('<p ') = Count('</p>')), 'tags are balanced');
  h := HtmlFromDoc(d, False, 'x');
  Check(not Has('<style') and not Has('style="'), 'no style sheet and no style attributes without CSS');
  Check(Has('class="heading-1"'), 'but the classes are there');

  { nested styles: a Bible quote with its reference }
  d.Free;
  d := TRichDoc.Create;
  d.DefineSampleStyles;
  d.SetPlainText('Seek ye first the kingdom - Matthew 6:33 KJV'#10'second');
  d.SetParaStyle(0, 0, 'Bible Quote');
  d.SetCharStyle(DocPos(0, 28), DocPos(0, 45), 'Bible Reference');
  h := HtmlFromDoc(d, True, 'q');
  Check(Has('<blockquote class="bible-quote" data-role="bible-quote">'), 'a Bible quote is a blockquote with its class and role: ' + h);
  Check(Has('<span class="bible-reference">Matthew 6:33 KJV</span>'), 'the reference is a span with its character style');
  Check(Has('.bible-quote{') and Has('.bible-reference{'), 'both styles are in the CSS');

  { direct formatting; a picture with its caption; empty paragraphs }
  d.Free;
  d := TRichDoc.Create;
  d.SetPlainText('red text'#10#10'x'#10'A caption');
  d.ApplyChar(DocPos(0, 0), DocPos(0, 3), PropsColor($FF0000));
  d.ApplyChar(DocPos(0, 4), DocPos(0, 8), PropsFlag(ffUnderline, True));
  im := d.AddImage(LoadFile('tests/data/test.png'), 'a <test> picture');
  d.InsertImage(DocPos(2, 0), im, 3000, 1500, EmptyFormat);
  d.DeleteRange(DocPos(2, 1), DocPos(2, 2));
  d.SetParaStyle(2, 2, 'Figure');
  d.SetParaStyle(3, 3, 'Caption');
  h := HtmlFromDoc(d, True, 'p');
  Check(Has('<span style="color:#ff0000;">red</span>'), 'a direct colour is a style attribute: ' + h);
  Check(Has('<u> text</u>') or Has('<u>text</u>'), 'direct underline');
  Check(Has('<p class="normal" data-role="body"><br></p>'), 'an empty paragraph keeps its place');
  Check(Has('<figure class="figure" data-role="figure"><img src="data:image/png;base64,') and Has('alt="a &lt;test&gt; picture"'), 'a figure with the picture inside');
  Check(Has('width="200"') and Has('height="100"'), 'its size');
  Check(Has('<figcaption class="caption" data-role="caption">A caption</figcaption>'#10'</figure>'), 'the caption is in the figure');
  h := HtmlFromDoc(d, False, 'p');
  Check(not Has('style='), 'no inline style without CSS');

  { list numbering options }
  d.Free;
  d := TRichDoc.Create;
  d.SetPlainText('one'#10'two'#10'three'#10'bul');
  pr := Default(TParaProps);
  pr.Has := [pfList, pfListFmt]; pr.V.ListKind := lkNumber; pr.V.ListFormat := lfUpperRoman;
  d.ApplyPara(0, 1, pr);
  pr.V.ListFormat := lfLowerAlpha;
  d.ApplyPara(2, 2, pr);
  pr.V.ListKind := lkBullet; pr.V.ListFormat := lfAuto; pr.V.ListBullet := #$27A2;
  d.ApplyPara(3, 3, pr);
  pr := Default(TParaProps);
  pr.Has := [pfListStart]; pr.V.ListStart := 5;
  d.ApplyPara(0, 0, pr);
  h := HtmlFromDoc(d, True, 'l');
  Check(Has('<ol type="I" start="5"><li class="normal" data-role="body">one</li>'#10'<li class="normal" data-role="body">two</li></ol>'), 'roman numbers that start at 5: ' + h);
  Check(Has('<ol type="a"><li class="normal" data-role="body">three</li></ol>'), 'a different format is another list');
  Check(Has('<ul data-bullet="' + UTF8Encode(UnicodeString(#$27A2)) + '" style="list-style-type:''' + UTF8Encode(UnicodeString(#$27A2)) + ' ''">'), 'a bullet of its own');

  { bookmarks }
  d.Free;
  d := TRichDoc.Create;
  d.SetPlainText('see here'#10'target');
  d.SetLink(DocPos(0, 4), DocPos(0, 8), '#my mark');
  d.SetBookmark(1, 'my mark');
  h := HtmlFromDoc(d, False, 'b');
  Check(Has('<a href="#my_mark">') and Has(' id="my_mark">target'), 'a bookmark is an id and a link to it points there: ' + h);

  d.Free;
  w.Free;
  if fails = 0 then WriteLn('all html tests passed') else begin WriteLn(fails, ' failed'); Halt(1); end;
end.
