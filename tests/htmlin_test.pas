program htmlin_test;
{$mode objfpc}{$H+}
uses SysUtils, Classes, uRich, uHtmlIn, uRtf, uRtfOut;

var
  fails: Integer = 0;
  d, e: TRichDoc;
  w: TStringList;
  rtf: string;

procedure Check(c: Boolean; const msg: string);
begin
  if not c then begin Inc(fails); WriteLn('FAIL: ', msg); end;
end;

function T(i: Integer): string;
begin
  Result := UTF8Encode(d.ParaText(i));
end;

begin
  w := TStringList.Create;
  { ---- HTML in }
  d := TRichDoc.Create;
  ImportHtml(d, '<html><head><title>x</title><style>p{color:red}</style></head><body><h1>Title &amp; more</h1>' +
    '<p>Some <b>bold</b> and <i>italic</i> text with a <a href="http://example.org/">link</a>.</p>' +
    '<ul><li>one</li><li>two<ul><li>deep</li></ul></li></ul><ol><li>first</li></ol>' +
    '<p style="color:#ff0000">red <span style="font-weight:bold">strong</span> plain</p>' +
    '<table><tr><td>a</td><td>b</td></tr></table></body></html>');
  Check(d.ParaCount = 8, 'paragraphs: ' + IntToStr(d.ParaCount));
  Check((T(0) = 'Title & more') and (d.ParaStyleName(0) = 'Heading 1'), 'heading: ' + T(0));
  Check(T(1) = 'Some bold and italic text with a link.', 'text: ' + T(1));
  Check((ffBold in d.EffectiveAt(DocPos(1, 7)).Flags) and not (ffBold in d.EffectiveAt(DocPos(1, 2)).Flags), 'bold only where it is');
  Check(ffItalic in d.EffectiveAt(DocPos(1, 15)).Flags, 'italic');
  Check(d.LinkAt(DocPos(1, 32)) = '', 'the space before a link is not in it');
  Check(d.LinkAt(DocPos(1, 35)) = 'http://example.org/', 'link: ' + d.LinkAt(DocPos(1, 35)));
  Check((d.ParaStyle(2).ListKind = lkBullet) and (d.ParaStyle(4).ListLevel = 1) and (d.ParaStyle(5).ListKind = lkNumber), 'lists');
  Check(T(6) = 'red strong plain', 'a span: ' + T(6));
  Check(d.EffectiveAt(DocPos(6, 5)).Color = $FF0000, 'colour from the style: ' + IntToHex(d.EffectiveAt(DocPos(6, 1)).Color, 6));
  Check(T(7) = 'a'#9'b', 'table cells with a tab: ' + T(7));
  d.Free;

  { a fragment from Windows: only what is between the markers }
  d := TRichDoc.Create;
  ImportHtml(d, 'Version:0.9'#13#10'<html><body><!--StartFragment--><p>inside</p><!--EndFragment--></body></html>');
  Check((d.ParaCount = 1) and (T(0) = 'inside'), 'fragment');
  d.Free;

  { ---- RTF out, read back by our own reader }
  d := TRichDoc.Create;
  d.SetPlainText('Heading'#10'Plain bold text'#10'item');
  d.SetParaStyle(0, 0, 'Heading 1');
  d.ApplyChar(DocPos(1, 6), DocPos(1, 10), PropsFlag(ffBold, True));
  d.ApplyChar(DocPos(1, 11), DocPos(1, 15), PropsColor($FF0000));
  d.SetParaStyle(2, 2, 'List Bullet');
  d.SetLink(DocPos(1, 0), DocPos(1, 5), 'http://example.org/');
  d.ApplyPara(1, 1, ParaAlign(pgCenter));
  rtf := RtfFromDoc(d);
  Check(Pos('\rtf1', rtf) = 2, 'an RTF document');
  e := TRichDoc.Create;
  ImportRtf(e, rtf, w);
  Check(e.ParaCount = 3, 'paragraphs: ' + IntToStr(e.ParaCount));
  Check(e.ParaText(1) = 'Plain bold text', 'text back: ' + string(UTF8Encode(e.ParaText(1))));
  Check(ffBold in e.EffectiveAt(DocPos(1, 8)).Flags, 'bold comes back');
  Check(not (ffBold in e.EffectiveAt(DocPos(1, 2)).Flags), 'and only where it was');
  Check(e.EffectiveAt(DocPos(1, 13)).Color = $FF0000, 'colour comes back');
  Check(e.ParaStyle(1).Align = pgCenter, 'alignment comes back');
  Check(e.ParaStyle(0).Align = pgLeft, 'and not elsewhere');
  Check(e.EffectiveAt(DocPos(0, 1)).SizeHalfPt = 40, 'the heading is big: ' + IntToStr(e.EffectiveAt(DocPos(0, 1)).SizeHalfPt));
  Check(Pos('item', string(UTF8Encode(e.ParaText(2)))) > 0, 'list item text');
  Check(Pos('HYPERLINK "http://example.org/"', rtf) > 0, 'the link is a field');
  e.Free;
  d.Free;
  w.Free;
  if fails = 0 then WriteLn('all HTML and RTF clipboard tests passed') else Halt(1);
end.
