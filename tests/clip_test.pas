program clip_test;
{$mode objfpc}{$H+}
uses SysUtils, Classes, uRich, uClip;

var
  fails: Integer = 0;
  a, b: TRichDoc;
  clip: TRichClip;
  paras: TParaArray;
  s: TStyleDef;
  k: Integer;
  e: TDocPos;
  f: TRunFormat;
  h, r: string;
  clip2: TRichClip;

procedure Check(c: Boolean; const msg: string);
begin
  if not c then begin Inc(fails); WriteLn('FAIL: ', msg); end;
end;

begin
  a := TRichDoc.Create;
  b := TRichDoc.Create;
  { a document with a style of its own, some bold text and a heading }
  s := Default(TStyleDef);
  s.Name := 'Fancy';
  s.BasedOn := 'Normal';
  s.Char.Has := [cfColor];
  s.Char.Color := $336699;
  a.DefineStyle(s);
  a.SetPlainText('Title line'#10'plain bold more'#10'last');
  a.SetParaStyle(0, 0, 'Heading 1');
  a.SetParaStyle(1, 1, 'Fancy');
  a.ApplyChar(DocPos(1, 6), DocPos(1, 10), PropsFlag(ffBold, True));

  ClipCapture(a, DocPos(0, 0), DocPos(1, 15), 'Title line'#10'plain bold more', clip);
  Check(ClipMatches(clip, 'Title line'#13#10'plain bold more'), 'matches the clipboard text, line ends aside');
  Check(not ClipMatches(clip, 'something else'), 'does not match other text');

  { into another document, which has no Fancy style }
  Check(not b.FindStyle('Fancy', k), 'b has no Fancy');
  paras := ClipPrepare(b, clip);
  Check(b.FindStyle('Fancy', k) and (b.StyleAt(k).Char.Color = $336699), 'the style came along');
  b.SetPlainText('');
  e := b.InsertParas(DocPos(0, 0), paras);
  Check(b.PlainText = 'Title line'#10'plain bold more', 'text: ' + string(UTF8Encode(b.PlainText)));
  Check((b.ParaStyleName(1) = 'Fancy'), 'second paragraph keeps its style');
  f := b.FormatAt(DocPos(1, 8));
  Check(ffBold in f.Props.Flags, 'bold is kept');
  f := b.FormatAt(DocPos(1, 3));
  Check(not (ffBold in f.Props.Flags), 'and only where it was');

  { a style the document has already is the document's own }
  b.Free;
  b := TRichDoc.Create;
  s := Default(TStyleDef);
  s.Name := 'Fancy';
  s.BasedOn := 'Normal';
  s.Char.Has := [cfColor];
  s.Char.Color := $112233;
  b.DefineStyle(s);
  ClipPrepare(b, clip);
  b.FindStyle('Fancy', k);
  Check(b.StyleAt(k).Char.Color = $112233, 'an existing style is not replaced');

  { the clip for other programs }
  h := ClipHtml(clip);
  Check((Pos('<h1', h) > 0) and (Pos('<strong>', h) > 0), 'HTML has the heading and the bold');
  r := ClipRtf(clip);
  Check((Pos('\rtf1', r) > 0) and (Pos('\b ', r) > 0), 'RTF has the bold');
  Check(Pos('StartFragment:', WindowsHtml(h)) > 0, 'Windows header');
  Check((Pos('<!--StartFragment-->', WindowsHtml(h)) > 0) and (Pos('<!--EndFragment-->', WindowsHtml(h)) > 0), 'fragment markers');
  { and what other programs give: read back as a clip }
  Check(ClipFromHtml(WindowsHtml(h), clip2) and (Length(clip2.Paras) = 2), 'our own HTML read back: ' + IntToStr(Length(clip2.Paras)));
  Check(ClipFromRtf(r, clip2) and (Length(clip2.Paras) = 2), 'our own RTF read back');
  Check(not ClipFromHtml('<p>   </p>', clip2), 'nothing in it');

  a.Free;
  b.Free;
  if fails = 0 then WriteLn('all clipboard tests passed') else Halt(1);
end.
