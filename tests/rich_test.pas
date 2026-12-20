program rich_test;
{$mode objfpc}{$H+}
uses SysUtils, Classes, uRich;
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
function U(const s: UnicodeString): string; begin Result := string(s); end;

type
  TCounter = class
    procedure Hit(Sender: TObject);
  end;

var
  sd: TStyleDef;
  qs: TParaArray;
  changes: Integer;
  counter: TCounter;
  k: Integer;

procedure TCounter.Hit(Sender: TObject);
begin
  Inc(changes);
end;

{ a quote with its reference after it, then a plain paragraph (or a second quote paragraph) }
procedure MakeQ(out q: TParaArray; Italic, Two: Boolean);
begin
  SetLength(q, 2);
  q[0] := Default(TPara);
  q[0].StyleName := 'Bible Quote';
  SetLength(q[0].Runs, 3);
  q[0].Runs[0].Text := 'Seek first the kingdom.';
  q[0].Runs[0].Fmt := EmptyFormat;
  if Italic then q[0].Runs[0].Fmt.Props := PropsFlag(ffItalic, True);
  q[0].Runs[1].Text := ' ';
  q[0].Runs[1].Fmt := EmptyFormat;
  q[0].Runs[2].Text := 'Mt 6:33';
  q[0].Runs[2].Fmt := EmptyFormat;
  q[0].Runs[2].Fmt.Style := 'Bible Reference';
  q[1] := Default(TPara);
  if Two then q[1].StyleName := 'Bible Quote' else q[1].StyleName := 'Normal';
  SetLength(q[1].Runs, 1);
  if Two then q[1].Runs[0].Text := 'More words.' else q[1].Runs[0].Text := 'plain';
  q[1].Runs[0].Fmt := EmptyFormat;
end;

var
  pngData, jpgData: RawByteString;
  sl: TParaArray;
  fa, fb: TDocPos;
  wr: Boolean;
  im, im2: Integer;
  ip: TDocPos;
  tp, wsum: Integer;
  pr_: TTableProps;
  pa, pb: TDocPos;
  before: array[0..9] of TCharAttrs;
  bstyle: TParaStyle;
  quoteParas: TParaProps;
  pm: TParaProps;
  msg: string;
  n: Integer;
  same: Boolean;
  sheet: TStyleDefArray;
  rn: TStyleRenames;
  d: TRichDoc;
  a, bold: TRunFormat;
  e: TDocPos;
  i, j: Integer;
  s: TStyleDef;
  at: TCharAttrs;
begin
  counter := TCounter.Create;
  d := TRichDoc.Create;
  a := EmptyFormat;
  bold := EmptyFormat;
  bold.Props := PropsFlag(ffBold, True);

  { insert, paragraph split }
  e := d.InsertText(DocPos(0, 0), 'hello world', a);
  Check((e.Para = 0) and (e.Offset = 11), 'insert end pos');
  e := d.InsertText(DocPos(0, 5), #10, a);
  Check(d.ParaCount = 2, 'split gives 2 paras');
  Check((U(d.ParaText(0)) = 'hello') and (U(d.ParaText(1)) = ' world'), 'split text');
  e := d.InsertText(DocPos(1, 0), 'a'#10'b'#10'c', a);
  Check(d.ParaCount = 4, 'multi-line insert');
  Check((e.Para = 3) and (e.Offset = 1), 'multi-line end pos');
  Check(U(d.PlainText) = 'hello'#10'a'#10'b'#10'c world', 'plain text: ' + U(d.PlainText));

  { delete across paragraphs joins them }
  d.DeleteRange(DocPos(0, 3), DocPos(2, 1));
  Check(U(d.PlainText) = 'hel'#10'c world', 'delete across: ' + U(d.PlainText));
  Check(d.ParaCount = 2, 'delete leaves 2 paras');

  { undo / redo restore exactly }
  d.Undo;
  Check(U(d.PlainText) = 'hello'#10'a'#10'b'#10'c world', 'undo delete');
  d.Redo;
  Check(U(d.PlainText) = 'hel'#10'c world', 'redo delete');
  while d.CanUndo do d.Undo;
  Check(U(d.PlainText) = '', 'undo everything');
  while d.CanRedo do d.Redo;
  Check(U(d.PlainText) = 'hel'#10'c world', 'redo everything');

  { reversed arguments work like ordered ones }
  d.SetPlainText('abc'#10'def');
  d.DeleteRange(DocPos(1, 1), DocPos(0, 2));
  Check(U(d.PlainText) = 'abef', 'reversed delete: ' + U(d.PlainText));

  { direct character formatting: runs split and merge }
  d.SetPlainText('abcdef');
  d.ApplyChar(DocPos(0, 2), DocPos(0, 4), PropsFlag(ffBold, True));
  Check(d.RunCount(0) = 3, 'bold splits into 3 runs');
  Check((U(d.Run(0, 1).Text) = 'cd') and (ffBold in d.ResolveRun(0, 1).Flags), 'middle run bold');
  Check(ffBold in d.EffectiveAt(DocPos(0, 3)).Flags, 'attrs at inside');
  Check(not (ffBold in d.EffectiveAt(DocPos(0, 5)).Flags), 'attrs after');
  d.ApplyChar(DocPos(0, 0), DocPos(0, 6), PropsFlag(ffBold, True));
  Check(d.RunCount(0) = 1, 'all bold merges to 1 run');
  d.ApplyChar(DocPos(0, 0), DocPos(0, 6), PropsFlag(ffBold, False));
  Check((d.RunCount(0) = 1) and not (ffBold in d.ResolveRun(0, 0).Flags), 'unbold');
  d.ApplyChar(DocPos(0, 0), DocPos(0, 6), Default(TCharProps), [cfBold]);
  Check((d.RunCount(0) = 1) and (d.Run(0, 0).Fmt.Props.Has = []), 'clearing a field drops the override');
  d.ApplyChar(DocPos(0, 1), DocPos(0, 3), PropsSize(48));
  Check(d.ResolveRun(0, 1).SizeHalfPt = 48, 'size applied');
  d.Undo;
  Check(d.RunCount(0) = 1, 'undo format');

  { insert inherits format; same format merges }
  d.SetPlainText('');
  e := d.InsertText(DocPos(0, 0), 'ab', bold);
  e := d.InsertText(e, 'cd', bold);
  Check(d.RunCount(0) = 1, 'same format merges on insert');
  e := d.InsertText(DocPos(0, 2), 'X', a);
  Check((d.RunCount(0) = 3) and (U(d.PlainText) = 'abXcd'), 'insert plain inside bold');

  { empty paragraph remembers format; split keeps it }
  d.SetPlainText('');
  d.InsertText(DocPos(0, 0), 'x', bold);
  d.InsertText(DocPos(0, 1), #10, bold);
  Check(d.ParaCount = 2, 'new para');
  Check(ffBold in d.EffectiveAt(DocPos(1, 0)).Flags, 'empty para keeps bold');
  d.DeleteRange(DocPos(0, 0), DocPos(0, 1));
  Check(ffBold in d.EffectiveAt(DocPos(0, 0)).Flags, 'emptied para keeps bold');

  { formatting an empty paragraph sets what typing there gets }
  d.SetPlainText('');
  d.ApplyChar(DocPos(0, 0), DocPos(0, 0), PropsFlag(ffBold, True));
  Check(ffBold in d.EffectiveAt(DocPos(0, 0)).Flags, 'empty paragraph takes the format');

  { ---- styles ---- }
  d.SetPlainText('one'#10'two'#10'three');
  Check(d.ParaStyleName(0) = 'Normal', 'default style is Normal');
  d.SetParaStyle(0, 0, 'Heading 1');
  Check(d.ParaRole(0) = 'heading', 'heading role');
  Check(d.StyleOutline('Heading 1') = 1, 'outline level');
  Check(d.ParaRole(1) = 'body', 'normal role');
  at := d.EffectiveAt(DocPos(0, 1));
  Check((ffBold in at.Flags) and (at.SizeHalfPt = 40), 'heading resolves bold 20pt');
  Check(d.ParaStyle(0).SpaceBefore = 240, 'heading paragraph spacing from style');

  { restyling a style changes all text that uses it, text keeps its style }
  d.SetParaStyle(2, 2, 'Heading 1');
  d.FindStyle('Heading 1', i);
  s := d.StyleAt(i);
  s.Char.SizeHalfPt := 60;
  d.DefineStyle(s);
  Check((d.EffectiveAt(DocPos(0, 1)).SizeHalfPt = 60) and (d.EffectiveAt(DocPos(2, 1)).SizeHalfPt = 60), 'restyle reaches all');
  Check(d.ParaStyleName(2) = 'Heading 1', 'paragraph still says Heading 1');

  { direct formatting overrides style, and survives restyle }
  d.ApplyChar(DocPos(0, 0), DocPos(0, 3), PropsSize(20));
  Check(d.EffectiveAt(DocPos(0, 1)).SizeHalfPt = 20, 'direct size beats style');
  d.ApplyPara(0, 0, ParaAlign(pgRight));
  Check(d.ParaStyle(0).Align = pgRight, 'direct align');
  d.SetParaStyle(0, 0, 'Normal');
  Check(d.ParaStyle(0).Align = pgLeft, 'restyle clears direct paragraph props by default');

  { Enter at the end of a heading starts the next style }
  d.SetPlainText('');
  d.SetParaStyle(0, 0, 'Heading 2');
  d.InsertText(DocPos(0, 0), 'Title', a);
  d.InsertText(DocPos(0, 5), #10, a);
  Check((d.ParaStyleName(0) = 'Heading 2') and (d.ParaStyleName(1) = 'Normal'), 'next style after Enter');
  d.InsertText(DocPos(0, 2), #10, a);
  Check(d.ParaStyleName(1) = 'Heading 2', 'Enter in the middle keeps the style');

  { custom styles: a Bible quote with a reference character style }
  d.SetPlainText('For God so loved the world. John 3:16 KJV');
  s := Default(TStyleDef);
  s.Name := 'Bible Quote'; s.BasedOn := 'Quote'; s.NextStyle := 'Normal'; s.Role := 'bible-quote';
  SetLength(s.Extra, 1); s.Extra[0].Key := 'mkw:source'; s.Extra[0].Value := 'scripture';
  d.DefineStyle(s);
  s := Default(TStyleDef);
  s.Name := 'Bible Reference'; s.Kind := skCharacter; s.Role := 'bible-reference';
  s.Char.Has := [cfBold, cfColor]; s.Char.Flags := [ffBold]; s.Char.Color := $800000;
  d.DefineStyle(s);
  d.SetParaStyle(0, 0, 'Bible Quote');
  d.SetCharStyle(DocPos(0, 27), DocPos(0, 42), 'Bible Reference');
  Check(d.ParaRole(0) = 'bible-quote', 'custom role');
  Check(d.ParaStyle(0).LeftIndent = 720, 'inherits indent from Quote');
  Check(d.RunCount(0) = 2, 'reference is its own run');
  Check(d.Run(0, 1).Fmt.Style = 'Bible Reference', 'run knows its character style');
  Check(d.StyleRole('Bible Reference') = 'bible-reference', 'char style role');
  at := d.ResolveRun(0, 1);
  Check((ffBold in at.Flags) and (ffItalic in at.Flags) and (at.Color = $800000), 'reference bold+colored, italic from the quote');
  Check(not (ffBold in d.ResolveRun(0, 0).Flags) and (ffItalic in d.ResolveRun(0, 0).Flags), 'quote text italic only');
  d.StyleAt(0);
  d.Undo;
  Check(d.RunCount(0) = 1, 'undo char style');

  { a style that does not exist keeps its name and resolves to the defaults }
  d.SetParaStyle(0, 0, 'Dictionary Entry');
  Check((d.ParaStyleName(0) = 'Dictionary Entry') and (d.ParaStyle(0).LeftIndent = 0), 'unknown style tolerated');
  s := Default(TStyleDef);
  s.Name := 'Dictionary Entry'; s.Role := 'dictionary-entry'; s.Para.Has := [pfFirst, pfLeft];
  s.Para.V.LeftIndent := 360; s.Para.V.FirstIndent := -360;
  d.DefineStyle(s);
  Check((d.ParaRole(0) = 'dictionary-entry') and (d.ParaStyle(0).FirstIndent = -360), 'defining it later applies to existing text');

  { styles define parts; the model reports the required ones a paragraph lacks }
  s := Default(TStyleDef);
  s.Name := 'Headword'; s.Kind := skCharacter; s.Role := 'headword'; d.DefineStyle(s);
  s.Name := 'Definition'; s.Role := 'definition'; d.DefineStyle(s);
  s.Name := 'Sense Definition'; s.BasedOn := 'Definition'; d.DefineStyle(s);
  s := Default(TStyleDef);
  s.Name := 'Dictionary Entry'; s.Role := 'dictionary-entry';
  SetLength(s.Parts, 3);
  s.Parts[0].Name := 'headword'; s.Parts[0].CharStyle := 'Headword'; s.Parts[0].Required := True;
  s.Parts[1].Name := 'part of speech'; s.Parts[1].CharStyle := 'Pos';
  s.Parts[2].Name := 'definition'; s.Parts[2].CharStyle := 'Definition'; s.Parts[2].Required := True;
  d.DefineStyle(s);
  s := Default(TStyleDef);
  s.Name := 'Compact Entry'; s.BasedOn := 'Dictionary Entry'; d.DefineStyle(s);
  d.SetPlainText('serendipity: chance luck');
  d.SetParaStyle(0, 0, 'Dictionary Entry');
  Check(Length(d.ParaMissingParts(0)) = 2, 'both required parts missing');
  d.SetCharStyle(DocPos(0, 0), DocPos(0, 11), 'Headword');
  Check((Length(d.ParaMissingParts(0)) = 1) and (d.ParaMissingParts(0)[0] = 'definition'), 'definition still missing');
  d.SetCharStyle(DocPos(0, 13), DocPos(0, 24), 'Sense Definition');
  Check(Length(d.ParaMissingParts(0)) = 0, 'a style based on the part style counts');
  d.SetParaStyle(0, 0, 'Compact Entry');
  Check(Length(d.StyleParts('Compact Entry')) = 3, 'parts are inherited from the base style');
  d.SetPlainText('x');
  d.SetParaStyle(0, 0, 'Normal');
  Check(Length(d.ParaMissingParts(0)) = 0, 'a style without parts needs none');

  { cyclic basedOn terminates }
  s := Default(TStyleDef);
  s.Name := 'Loop A'; s.BasedOn := 'Loop B'; d.DefineStyle(s);
  s.Name := 'Loop B'; s.BasedOn := 'Loop A'; d.DefineStyle(s);
  d.SetParaStyle(0, 0, 'Loop A');
  Check(d.ParaStyle(0).LinePercent = d.DefaultStyle.LinePercent, 'cycle does not hang');

  { GetText of a range }
  d.SetPlainText('abc'#10'def'#10'ghi');
  Check(U(d.GetText(DocPos(0, 1), DocPos(2, 2))) = 'bc'#10'def'#10'gh', 'range text');
  Check(U(d.GetText(DocPos(2, 2), DocPos(0, 1))) = 'bc'#10'def'#10'gh', 'range text reversed');

  { coalesced typing undoes as one step }
  d.SetPlainText('');
  d.Coalesce := True;
  e := DocPos(0, 0);
  for i := 1 to 5 do e := d.InsertText(e, 'x', a);
  d.Coalesce := False;
  Check(U(d.PlainText) = 'xxxxx', 'typed');
  d.Undo;
  Check((U(d.PlainText) = '') and not d.CanUndo, 'typing was one undo step');
  d.Redo;
  Check(U(d.PlainText) = 'xxxxx', 'redo typing');

  { ---- header, footer and fields ---- }
  d.SetPlainText('body');
  Check(not d.HasHeader and not d.HasFooter, 'no header yet');
  Check(d.Header.ParaStyleName(0) = 'Header', 'header paragraphs use the Header style');
  Check(d.Footer.ParaStyleName(0) = 'Footer', 'footer paragraphs use the Footer style');
  Check(d.Header.EffectiveAt(DocPos(0, 0)).SizeHalfPt = 20, 'header text is 10 pt through the shared styles');
  Check(d.Header.PageSetup.Width = d.PageSetup.Width, 'the page setup is shared');
  Check(not d.HasHeader, 'an empty header is no header');
  e := d.Footer.InsertText(DocPos(0, 0), 'Page ', a);
  e := d.Footer.InsertField(e, fkPage, a);
  e := d.Footer.InsertText(e, ' of ', a);
  e := d.Footer.InsertField(e, fkPages, a);
  Check(d.HasFooter, 'a footer with text');
  Check(d.Footer.RunCount(0) = 4, 'text and fields are separate runs: ' + IntToStr(d.Footer.RunCount(0)));
  Check((d.Footer.Run(0, 1).Fmt.Field = fkPage) and (d.Footer.Run(0, 3).Fmt.Field = fkPages), 'field kinds');
  Check(Length(d.Footer.Run(0, 1).Text) = 1, 'a field is one character');
  e := d.Footer.InsertText(DocPos(0, 6), 'x', d.Footer.FormatAt(DocPos(0, 6)));
  Check(d.Footer.Run(0, 1).Fmt.Field = fkPage, 'typing after a field does not become part of it');
  Check(d.Footer.Run(0, 2).Fmt.Field = fkNone, 'the typed text is plain');
  d.Footer.InsertField(DocPos(0, 7), fkPage, a);
  d.Footer.InsertField(DocPos(0, 8), fkPage, a);
  Check((d.Footer.Run(0, 3).Fmt.Field = fkPage) and (d.Footer.Run(0, 4).Fmt.Field = fkPage), 'two page fields side by side stay two fields');
  d.FindStyle('Footer', i);
  s := d.StyleAt(i);
  s.Char.SizeHalfPt := 30;
  d.DefineStyle(s);
  Check(d.Footer.EffectiveAt(DocPos(0, 1)).SizeHalfPt = 30, 'restyling reaches the footer');
  changes := 0;
  d.OnChange := @counter.Hit;
  d.Footer.InsertText(DocPos(0, 0), 'z', a);
  Check(changes > 0, 'the document hears about footer edits');
  d.OnChange := nil;
  d.Clear;
  Check(not d.HasFooter, 'a new document has no footer');

  { ---- editing the style sheet ---- }
  d.Clear;
  d.SetPlainText('one'#10'two'#10'three');
  d.SetParaStyle(0, 0, 'Heading 1');
  d.SetParaStyle(1, 1, 'Quote');
  d.ApplyChar(DocPos(2, 0), DocPos(2, 3), PropsFlag(ffBold, True));
  d.SetCharStyle(DocPos(2, 0), DocPos(2, 2), 'Emphasis');
  d.Header.InsertText(DocPos(0, 0), 'head', a);
  d.Header.SetParaStyle(0, 0, 'Quote');
  d.ClearUndo;
  sheet := d.StyleSheet;
  Check(Length(sheet) = d.StyleCount, 'the sheet copy');
  { rename Heading 1 -> Chapter, Emphasis -> Stress, delete Quote; Title's next style pointed at Normal }
  for i := 0 to High(sheet) do
  begin
    if sheet[i].Name = 'Heading 1' then sheet[i].Name := 'Chapter';
    if sheet[i].Name = 'Emphasis' then sheet[i].Name := 'Stress';
    if sheet[i].Name = 'Heading 2' then sheet[i].BasedOn := 'Heading 1';
  end;
  j := -1;
  for i := 0 to High(sheet) do if sheet[i].Name = 'Quote' then j := i;
  for i := j to High(sheet) - 1 do sheet[i] := sheet[i + 1];
  SetLength(sheet, Length(sheet) - 1);
  SetLength(rn, 2);
  rn[0].OldName := 'Heading 1'; rn[0].NewName := 'Chapter';
  rn[1].OldName := 'Emphasis'; rn[1].NewName := 'Stress';
  d.ApplyStyleSheet(sheet, rn);
  Check(d.ParaStyleName(0) = 'Chapter', 'the paragraph follows the rename: ' + d.ParaStyleName(0));
  Check(d.ParaStyleName(1) = 'Normal', 'a deleted style falls back to Normal: ' + d.ParaStyleName(1));
  Check(d.Header.ParaStyleName(0) = 'Normal', 'also in the header');
  Check(d.Run(2, 0).Fmt.Style = 'Stress', 'runs follow a renamed character style');
  Check(d.FindStyle('Heading 2', i) and (d.StyleAt(i).BasedOn = 'Chapter'), 'styles based on a renamed style follow it');
  Check(d.StyleOutline('Chapter') = 1, 'the renamed style keeps its outline level');
  Check(not d.FindStyle('Quote', i), 'the style is gone');
  Check(d.CanUndo, 'a sheet change is an undo step');
  d.Undo;
  Check(d.ParaStyleName(0) = 'Heading 1', 'undo restores the name');
  Check(d.ParaStyleName(1) = 'Quote', 'undo restores a deleted style on the paragraph: ' + d.ParaStyleName(1));
  Check(d.Header.ParaStyleName(0) = 'Quote', 'and in the header');
  Check(d.FindStyle('Quote', i) and d.FindStyle('Emphasis', i) and not d.FindStyle('Chapter', i), 'undo restores the sheet');
  Check(d.Run(2, 0).Fmt.Style = 'Emphasis', 'and the character styles of runs');
  d.Redo;
  Check((d.ParaStyleName(0) = 'Chapter') and (d.ParaStyleName(1) = 'Normal'), 'redo');
  d.Undo;
  { typing after a sheet change is a separate step, not merged into it }
  d.Coalesce := True;
  d.InsertText(DocPos(0, 3), 'x', a);
  d.Coalesce := True;
  d.InsertText(DocPos(0, 4), 'y', a);
  d.Coalesce := False;
  d.Undo;
  Check(d.ParaText(0) = 'one', 'typing undoes on its own: ' + d.ParaText(0));
  Check(d.FindStyle('Quote', i), 'and the sheet is still as it was');

  { ---- update style from selection ---- }
  d.Clear;
  s := Default(TStyleDef); s.Name := 'Bible Reference'; s.Kind := skCharacter; d.DefineStyle(s);
  s := Default(TStyleDef); s.Name := 'Bible Quote'; s.BasedOn := 'Quote';
  SetLength(s.Parts, 1);
  s.Parts[0].Name := 'Reference'; s.Parts[0].CharStyle := 'Bible Reference'; s.Parts[0].Required := True;
  d.DefineStyle(s);
  a := EmptyFormat;
  e := d.InsertText(DocPos(0, 0), 'Seek ye first ', a);
  bold := EmptyFormat; bold.Style := 'Bible Reference';
  e := d.InsertText(e, 'Matthew 6:33', bold);
  bold.Style := 'Emphasis';
  d.InsertText(e, ' KJV', bold);
  d.SetParaStyle(0, 0, 'Bible Quote');
  pm := Default(TParaProps); pm.Has := [pfLeft, pfAlign]; pm.V.LeftIndent := 1440; pm.V.Align := pgJustify;
  d.ApplyPara(0, 0, pm);
  d.ApplyChar(DocPos(0, 0), DocPos(0, 14), PropsFlag(ffItalic, True));
  d.ApplyChar(DocPos(0, 0), DocPos(0, 14), PropsSize(26));
  d.ApplyChar(DocPos(0, 0), DocPos(0, 4), PropsFlag(ffBold, True));
  d.ApplyChar(DocPos(0, 14), DocPos(0, 26), PropsColor($CC0000));
  d.ApplyChar(DocPos(0, 14), DocPos(0, 26), PropsFlag(ffUnderline, True));
  d.ApplyChar(DocPos(0, 26), DocPos(0, 30), PropsColor($00AA00));
  d.ClearUndo;
  n := d.RunCount(0);
  for i := 0 to n - 1 do before[i] := d.ResolveRun(0, i);
  bstyle := d.ParaStyle(0);
  Check(d.UpdateStyleFromSelection(DocPos(0, 3), DocPos(0, 3), msg), 'there is something to update');
  Check((Pos('Bible Quote', msg) > 0) and (Pos('Bible Reference', msg) > 0), 'the summary names both: ' + msg);
  d.FindStyle('Bible Quote', i);
  Check(([pfLeft, pfAlign] <= d.StyleAt(i).Para.Has) and (d.StyleAt(i).Para.V.LeftIndent = 1440), 'paragraph properties went into the style');
  Check((cfItalic in d.StyleAt(i).Char.Has) and (cfSize in d.StyleAt(i).Char.Has), 'what the plain text has in common went into the style');
  Check(not (cfBold in d.StyleAt(i).Char.Has), 'bold on one word is not common: it stays direct');
  d.FindStyle('Bible Reference', i);
  Check((cfColor in d.StyleAt(i).Char.Has) and (cfUnderline in d.StyleAt(i).Char.Has) and (d.StyleAt(i).Char.Color = $CC0000),
    'the part (the reference) took its formatting');
  d.FindStyle('Emphasis', i);
  Check(not (cfColor in d.StyleAt(i).Char.Has), 'a character style that is not a part is left alone');
  Check(d.Run(0, 3).Fmt.Props.Has = [cfColor], 'and its run keeps its direct formatting');
  Check(d.ParaAt(0).Direct.Has = [], 'the paragraph has no direct properties left');
  Check(d.Run(0, 0).Fmt.Props.Has = [cfBold], 'the bold word keeps only bold: ');
  Check(d.RunCount(0) = n, 'same runs');
  same := True;
  for i := 0 to 1 do if not AttrsEqual(before[i], d.ResolveRun(0, i)) then same := False;
  Check(same, 'the plain text looks the same afterwards');
  Check((d.ResolveRun(0, 2).SizeHalfPt = 26) and (ffItalic in d.ResolveRun(0, 2).Flags), 'the part now inherits the paragraph style''s formatting');
  Check((d.ResolveRun(0, 2).Color = $CC0000) and (ffUnderline in d.ResolveRun(0, 2).Flags), 'and keeps its own');
  Check((d.ParaStyle(0).LeftIndent = bstyle.LeftIndent) and (d.ParaStyle(0).Align = bstyle.Align), 'the paragraph looks the same');
  Check(not d.UpdateStyleFromSelection(DocPos(0, 3), DocPos(0, 3), msg), 'a second time there is nothing to do');
  d.Undo;
  d.FindStyle('Bible Quote', i);
  Check((d.StyleAt(i).Para.Has = []) and (d.ParaAt(0).Direct.Has = [pfLeft, pfAlign]), 'undo: style and paragraph as before');
  d.Redo;
  { a selection inside one character style: only that style }
  d.ApplyChar(DocPos(0, 16), DocPos(0, 20), PropsFlag(ffStrike, True));
  d.FindStyle('Bible Quote', i);
  quoteParas := d.StyleAt(i).Para;
  Check(d.UpdateStyleFromSelection(DocPos(0, 16), DocPos(0, 20), msg), 'character mode');
  Check((Pos('Bible Reference', msg) > 0) and (Pos('Bible Quote', msg) = 0), 'only the character style is named: ' + msg);
  d.FindStyle('Bible Reference', i);
  Check(cfStrike in d.StyleAt(i).Char.Has, 'the character style took the strikethrough');
  d.FindStyle('Bible Quote', i);
  Check(ParaPropsEqual(d.StyleAt(i).Para, quoteParas), 'and the paragraph style was not touched');

  { ---- does a style say what the font is? ---- }
  d.Clear;
  d.DefineSampleStyles;
  sd := Default(TStyleDef);
  sd.Name := 'Serif Quote'; sd.BasedOn := 'Normal'; sd.Char.Has := [cfName]; sd.Char.FontName := 'Georgia';
  d.DefineStyle(sd);
  sd := Default(TStyleDef);
  sd.Name := 'Sub Quote'; sd.BasedOn := 'Serif Quote';
  d.DefineStyle(sd);
  Check(not d.StyleSetsFont('Normal', ''), 'Normal does not set a font');
  Check(d.StyleSetsFont('Serif Quote', ''), 'a style with a font sets it');
  Check(d.StyleSetsFont('Sub Quote', ''), 'and one that is based on it');
  Check(not d.StyleSetsFont('Bible Quote', ''), 'the sample Bible Quote has no font');

  { ---- the sample styles: nested parts ---- }
  d.Clear;
  d.DefineSampleStyles;
  Check(d.FindStyle('Bible Quote', i) and (Length(d.StyleAt(i).Parts) = 1) and d.StyleAt(i).Parts[0].Required, 'Bible Quote has a required Reference part');
  Check(d.FindStyle('Dictionary Entry', i) and (Length(d.StyleAt(i).Parts) = 4) and (d.StyleAt(i).Parts[1].CharStyle = 'Strong''s Number') and not d.StyleAt(i).Parts[1].Required, 'Dictionary Entry has four parts, the Strong''s number among them');
  Check(d.StyleRole('Bible Reference') = 'bible-reference', 'roles of the part styles');
  d.SetPlainText('serendipity noun'#10'a quote');
  d.SetParaStyle(0, 0, 'Dictionary Entry');
  d.SetParaStyle(1, 1, 'Bible Quote');
  Check((Length(d.ParaMissingParts(0)) = 1) and (d.ParaMissingParts(0)[0] = 'Headword'), 'only the headword is missing (a Strong''s entry has no part of speech)');
  Check(Length(d.ParaMissingParts(1)) = 1, 'the reference is missing');
  d.SetCharStyle(DocPos(0, 0), DocPos(0, 11), 'Headword');
  d.SetCharStyle(DocPos(0, 12), DocPos(0, 16), 'Part of Speech');
  Check(Length(d.ParaMissingParts(0)) = 0, 'the entry is complete (pronunciation is optional)');
  Check(ffItalic in d.ResolveRun(0, 2).Flags, 'the part of speech is italic');

  { ---- lists ---- }
  d.Clear;
  d.SetPlainText('a'#10'b'#10'c');
  Check(d.ParaStyle(0).ListKind = lkNone, 'paragraphs are no list items by default');
  d.SetParaStyle(1, 1, 'List Number');
  Check((d.ParaStyle(1).ListKind = lkNumber) and (d.ParaStyle(1).ListLevel = 0), 'a list style makes list items');
  pm := Default(TParaProps); pm.Has := [pfList]; pm.V.ListKind := lkBullet; pm.V.ListLevel := 2;
  d.ApplyPara(1, 1, pm);
  Check((d.ParaStyle(1).ListKind = lkBullet) and (d.ParaStyle(1).ListLevel = 2), 'direct list formatting overrides the style');
  pm.V.ListKind := lkNone;
  d.ApplyPara(1, 1, pm);
  Check(d.ParaStyle(1).ListKind = lkNone, 'and can remove it');
  d.Undo; d.Undo;
  Check(d.ParaStyle(1).ListKind = lkNumber, 'undo');
  d.ApplyPara(1, 1, pm);
  d.SetPlainText('');
  d.ClearUndo;
  d.SetPlainText('item');
  pm.V.ListKind := lkBullet;
  d.ApplyPara(0, 0, pm);
  d.InsertText(DocPos(0, 4), #10'next', EmptyFormat);
  Check((d.ParaCount = 2) and (d.ParaStyle(1).ListKind = lkBullet) and (d.ParaStyle(1).ListLevel = 2), 'Enter in an item makes another item');
  Check(not ParaPropsEqual(pm, Default(TParaProps)), 'list fields take part in comparisons');

  { ---- tables ---- }
  d.Clear;
  d.SetPlainText('before'#10'after');
  d.ClearUndo;
  tp := d.InsertTable(0, 2, 3);
  Check(tp = 1, 'the table starts after the paragraph');
  Check(d.ParaCount = 8, 'six cells between the two paragraphs: ' + IntToStr(d.ParaCount));
  Check((d.ParaText(0) = 'before') and (d.ParaText(7) = 'after') and not d.InTable(0) and not d.InTable(7), 'the text around it is untouched');
  Check((d.ParaAt(1).Cell.Row = 0) and (d.ParaAt(1).Cell.Col = 0) and (d.ParaAt(6).Cell.Row = 1) and (d.ParaAt(6).Cell.Col = 2), 'cells are numbered row by row');
  Check((Length(d.TableProps(3).Cols) = 3) and d.TableProps(3).Borders and (d.TableRows(5) = 2), 'properties');
  Check(d.TableExtent(4, i, j) and (i = 1) and (j = 6), 'extent');
  Check((d.NextCell(1, True) = 2) and (d.NextCell(6, True) = -1) and (d.NextCell(2, False) = 1) and (d.NextCell(1, False) = -1), 'cell neighbours');
  d.InsertTable(7, 1, 1);
  Check(d.ParaCount = 10, 'a table at the end gets a paragraph after it');
  d.Undo; d.Undo;
  Check(d.ParaCount = 2, 'undo takes the tables away');
  d.Redo;
  Check(d.ParaCount = 8, 'redo');
  Check(d.InsertTable(2, 1, 1) = -1, 'no table inside a table');
  { editing inside a cell }
  d.InsertText(DocPos(2, 0), 'cell text', EmptyFormat);
  d.InsertText(DocPos(2, 4), #10'second', EmptyFormat);
  Check(d.ParaCount = 9, 'Enter in a cell adds a paragraph');
  Check((d.ParaText(2) = 'cell') and (d.ParaText(3) = 'second text') and SameCell(d.ParaAt(2).Cell, d.ParaAt(3).Cell), 'the same cell');
  Check(d.CellStart(3) = 2, 'start of a cell');
  { deleting does not cross cells }
  d.DeleteRange(DocPos(3, 3), DocPos(4, 0));
  Check((d.ParaText(3) = 'sec') and (d.ParaCount = 9) and (d.ParaAt(4).Cell.Col = 2), 'delete stops at the end of the cell');
  d.DeleteRange(DocPos(0, 3), DocPos(2, 2));
  Check((d.ParaCount = 9) and (d.ParaText(0) = 'bef'), 'delete from outside stops at the table: ' + d.ParaText(0));
  d.DeleteRange(DocPos(2, 1), DocPos(3, 3));
  Check((d.ParaCount = 8) and (d.ParaText(2) = 'c'), 'paragraphs of one cell can be joined: ' + d.ParaText(2));
  d.DeleteRange(DocPos(0, 1), DocPos(7, 2));
  Check(not d.InTable(0) and (d.ParaCount = 1), 'a range that passes the whole table deletes it');
  d.Undo;
  Check(d.ParaCount = 8, 'and undo brings it back');
  { rows and columns }
  d.InsertText(DocPos(1, 0), 'a1', EmptyFormat);
  d.InsertText(DocPos(2, 0), 'b1', EmptyFormat);
  d.InsertText(DocPos(4, 0), 'a2', EmptyFormat);
  tp := d.TableInsertRow(1, True);
  Check((d.TableRows(1) = 3) and (d.ParaText(tp) = '') and (d.ParaAt(tp).Cell.Row = 1) and (d.ParaText(tp + 3) = 'a2'), 'a row below: ' + IntToStr(tp));
  d.TableInsertRow(1, False);
  Check((d.TableRows(1) = 4) and (d.ParaText(1) = '') and (d.ParaText(4) = 'a1') , 'a row above');
  d.TableDeleteRow(1);
  Check((d.TableRows(1) = 3) and (d.ParaText(1) = 'a1'), 'delete a row');
  wsum := d.TableProps(1).Cols[0];
  tp := d.TableInsertColumn(1, True);
  Check((Length(d.TableProps(1).Cols) = 4) and (d.ParaText(1) = 'a1') and (d.ParaText(2) = '') and (d.ParaText(3) = 'b1c'), 'a column right of the first');
  Check(d.TableProps(1).Cols[0] + d.TableProps(1).Cols[1] = wsum, 'the new column shares the width of its neighbour');
  d.TableDeleteColumn(2);
  Check((Length(d.TableProps(1).Cols) = 3) and (d.ParaText(2) = 'b1c'), 'delete a column');
  pr_ := d.TableProps(1);
  pr_.HeaderRows := 1; pr_.Borders := False;
  d.SetTableProps(1, pr_);
  Check((d.TableProps(1).HeaderRows = 1) and not d.TableProps(1).Borders, 'table properties');
  d.TableDelete(2);
  Check((d.ParaCount = 2) and (d.ParaText(0) = 'bef'), 'delete the table');
  d.Undo;
  Check(d.InTable(2), 'undo');

  { ---- images ---- }
  d.Clear;
  d.SetPlainText('one two');
  pngData := LoadFile('tests/data/test.png');
  jpgData := LoadFile('tests/data/test.jpg');
  Check(pngData <> '', 'test picture present');
  im := d.AddImage(pngData, 'a gradient');
  Check((im = 1) and (d.ImageAt(1).PxW = 200) and (d.ImageAt(1).PxH = 100) and (d.ImageAt(1).Mime = 'image/png'), 'a PNG is recognised');
  im2 := d.AddImage(jpgData, '');
  Check((im2 = 2) and (d.ImageAt(2).PxW = 120) and (d.ImageAt(2).PxH = 160) and (d.ImageAt(2).Mime = 'image/jpeg'), 'a JPEG too');
  Check(d.AddImage('not a picture at all, just text', '') = 0, 'other data is refused');
  d.ClearUndo;
  ip := d.InsertImage(DocPos(0, 3), 1, 0, 0, EmptyFormat);
  Check((ip.Offset = 4) and (d.ParaLength(0) = 8) and (d.ParaText(0)[4] = ImageChar), 'a picture is one character');
  Check((d.Run(0, 1).Fmt.Image = 1) and (d.Run(0, 1).Fmt.ImgW = 3000) and (d.Run(0, 1).Fmt.ImgH = 1500), 'at its natural size: 200 px = 3000 twips');
  Check(d.RunCount(0) = 3, 'text, picture, text');
  d.InsertText(DocPos(0, 4), 'typed', EmptyFormat);
  Check((d.RunCount(0) = 3) and (d.Run(0, 2).Fmt.Image = 0) and (d.Run(0, 2).Text = 'typed two'), 'typing next to a picture is text');
  d.InsertText(DocPos(0, 0), 'x' + ImageChar + 'y', EmptyFormat);
  Check(d.ParaText(0)[1] = 'x', 'a picture character in typed text is dropped');
  Check(d.PlainText <> '', 'plain text');
  d.Undo; d.Undo;
  Check(d.ParaLength(0) = 8, 'undo');
  d.ResizeImage(DocPos(0, 3), 1500, 750);
  Check((d.Run(0, 1).Fmt.ImgW = 1500) and (d.Run(0, 1).Fmt.ImgH = 750), 'a new size');

  d.Undo;
  Check(d.Run(0, 1).Fmt.ImgW = 3000, 'undo of the size');
  d.DeleteRange(DocPos(0, 3), DocPos(0, 4));
  Check((d.ParaText(0) = 'one two') and (d.RunCount(0) = 1), 'delete the picture');
  d.Clear;
  Check(d.ImageCount = 0, 'a cleared document has no pictures');

  { ---- block copy: slices, groups of edits, taking paragraphs away ---- }
  d.Clear;
  d.SetPlainText('alpha beta'#10'gamma delta'#10'epsilon');
  d.ApplyChar(DocPos(0, 6), DocPos(0, 10), PropsFlag(ffBold, True));
  d.SetParaStyle(1, 1, 'Heading 2');
  d.ClearUndo;
  sl := d.Slice(DocPos(0, 6), DocPos(1, 5));
  Check((Length(sl) = 2) and (sl[0].Runs[0].Text = 'beta') and (sl[1].Runs[0].Text = 'gamma') and (sl[1].StyleName = 'Heading 2'), 'a slice keeps text and styles');
  Check(ffBold in sl[0].Runs[0].Fmt.Props.Flags, 'and formats');
  d.BeginGroup;
  ip := d.InsertParas(DocPos(2, 3), sl);
  d.DeleteRange(DocPos(0, 5), DocPos(0, 10));
  d.EndGroup;
  Check((d.ParaText(2) = 'epsbeta') and (d.ParaText(3) = 'gammailon') and (d.ParaAt(3).StyleName = 'Heading 2') and (d.ParaText(0) = 'alpha'), 'copied in, and deleted from where it was: ' + d.ParaText(2) + '/' + d.ParaText(3));
  Check(ffBold in d.Run(2, 1).Fmt.Props.Flags, 'copied text is still bold');
  d.Undo;
  Check((d.ParaCount = 3) and (d.ParaText(0) = 'alpha beta') and (d.ParaText(2) = 'epsilon'), 'a group is one step of undo');
  d.Redo;
  Check(d.ParaCount = 4, 'and one step of redo');
  d.Undo;
  Check(d.DeleteParas(1, 1) and (d.ParaCount = 2) and (d.ParaText(1) = 'epsilon'), 'a paragraph taken away');
  Check(not d.DeleteParas(0, 2), 'not all of them');
  d.Undo;
  Check(d.ParaCount = 3, 'undo');
  d.InsertTable(2, 1, 1);
  Check(not d.DeleteParas(3, 1), 'not those of a table');

  { ---- find and replace ---- }
  d.Clear;
  d.SetPlainText('The cat sat. Cat food'#10'concatenate'#10'the end of the CAT');
  d.ApplyChar(DocPos(0, 4), DocPos(0, 7), PropsFlag(ffBold, True));
  d.ClearUndo;
  Check(d.FindText('cat', DocPos(0, 0), False, False, False, fa, fb, wr) and (fa.Offset = 4) and (fb.Offset = 7) and not wr, 'find, ignoring case');
  Check(d.FindText('cat', fb, False, False, False, fa, fb, wr) and (fa.Offset = 13), 'find the next one');
  Check(d.FindText('cat', fb, False, True, False, fa, fb, wr) and (fa.Para = 1) and (fa.Offset = 3), 'matching case skips Cat');
  Check(d.FindText('cat', DocPos(0, 0), False, False, True, fa, fb, wr) and (fa.Offset = 4), 'whole word');
  Check(d.FindText('cat', DocPos(0, 8), False, False, True, fa, fb, wr) and (fa.Offset = 13), 'whole word skips concatenate');
  Check(d.FindText('cat', DocPos(1, 0), False, False, True, fa, fb, wr) and (fa.Para = 2) and (fa.Offset = 15), 'whole word in the last paragraph');
  Check(d.FindText('cat', DocPos(2, 18), False, False, True, fa, fb, wr) and wr and (fa.Offset = 4), 'wraps round the end');
  Check(d.FindText('cat', DocPos(2, 15), True, False, True, fa, fb, wr) and (fa.Para = 0) and (fa.Offset = 13) and not wr, 'backwards');
  Check(d.FindText('cat', DocPos(0, 4), True, False, True, fa, fb, wr) and wr and (fa.Para = 2) and (fa.Offset = 15), 'backwards wraps to the end');
  Check(not d.FindText('dog', DocPos(0, 0), False, False, False, fa, fb, wr), 'no match');
  Check(d.FindText('x', DocPos(0, 0), False, False, False, fa, fb, wr) = False, 'x is not there either');
  fb := d.ReplaceMatch(DocPos(0, 4), DocPos(0, 7), 'dog');
  Check((d.ParaText(0) = 'The dog sat. Cat food') and (fb.Offset = 7) and (ffBold in d.Run(0, 1).Fmt.Props.Flags), 'replace keeps the format');
  d.Undo;
  Check(d.ParaText(0) = 'The cat sat. Cat food', 'undo');
  Check(d.ReplaceAll('cat', 'tiger', False, True) = 3, 'replace all whole words: 3');
  Check((d.ParaText(0) = 'The tiger sat. tiger food') and (d.ParaText(1) = 'concatenate') and (d.ParaText(2) = 'the end of the tiger'), 'replaced: ' + d.ParaText(0));
  d.Undo;
  Check(d.ParaText(0) = 'The cat sat. Cat food', 'replace all is one step of undo');
  Check(d.ReplaceAll('a', '', True, False) = 5, 'replace with nothing');
  d.Undo;
  Check(d.ReplaceAll('at', 'at at', True, False) = 5, 'a replacement that holds the needle ends');
  d.Undo;
  Check(d.ReplaceAll('sat', 'sat'#10'down', False, False) = 1, 'a replacement with a paragraph break');
  Check((d.ParaCount = 4) and (d.ParaText(1) = 'down. Cat food'), 'which splits the paragraph');
  d.Undo;

  { ---- links ---- }
  d.Clear;
  d.SetPlainText('see the site now');
  d.ClearUndo;
  d.SetLink(DocPos(0, 4), DocPos(0, 12), 'http://example.org/');
  Check((d.LinkAt(DocPos(0, 6)) = 'http://example.org/') and (d.LinkAt(DocPos(0, 1)) = ''), 'text becomes a link');
  Check((d.Run(0, 1).Text = 'the site') and (d.Run(0, 1).Fmt.Style = 'Hyperlink'), 'it gets the Hyperlink style');
  Check(ffUnderline in d.ResolveRun(0, 1).Flags, 'which makes it look like a link');
  Check(d.LinkRange(DocPos(0, 7), pa, pb) and (pa.Offset = 4) and (pb.Offset = 12), 'the extent of the link');
  Check(d.LinkInside(DocPos(0, 7)) and not d.LinkInside(DocPos(0, 4)) and not d.LinkInside(DocPos(0, 12)), 'inside a link, not at its edges');
  d.SetLink(DocPos(0, 8), DocPos(0, 10), 'http://other/');
  Check((d.LinkAt(DocPos(0, 9)) = 'http://other/') and (d.LinkAt(DocPos(0, 5)) = 'http://example.org/'), 'a link can be split');
  d.SetLink(DocPos(0, 8), DocPos(0, 10), 'http://example.org/');
  Check(d.RunCount(0) = 3, 'equal neighbours merge again');
  d.SetLink(DocPos(0, 0), DocPos(0, 16), '');
  Check((d.LinkAt(DocPos(0, 6)) = '') and (d.RunCount(0) = 1) and (d.Run(0, 0).Fmt.Style = ''), 'removing the link removes its look');
  d.Undo;
  Check(d.LinkAt(DocPos(0, 6)) <> '', 'undo');
  d.Undo; d.Undo; d.Undo;
  Check(d.LinkAt(DocPos(0, 6)) = '', 'undo all');
  d.SetLink(DocPos(0, 4), DocPos(0, 12), 'x');
  d.SetCharStyle(DocPos(0, 5), DocPos(0, 7), 'Strong');
  Check(d.LinkAt(DocPos(0, 6)) = 'x', 'a character style leaves the link alone');

  { ---- the order of the parts of text that a helper brings ---- }
  d.Clear;
  d.DefineSampleStyles;
  begin
    d.FindStyle('Bible Quote', i);
    sd := d.StyleAt(i);
    MakeQ(qs, False, False);
    d.ArrangeParts(qs);
    Check((Length(qs[0].Runs) = 3) and (qs[0].Runs[2].Text = 'Mt 6:33'), 'as inserted: left alone');
    sd.Arrange := True;
    sd.BodyIndex := 1;                       { the reference first, then the text }
    sd.Parts[0].Separator := ' - ';
    d.DefineStyle(sd);
    MakeQ(qs, False, False);
    d.ArrangeParts(qs);
    Check((Length(qs[0].Runs) = 3) and (qs[0].Runs[0].Text = 'Mt 6:33') and (qs[0].Runs[0].Fmt.Style = 'Bible Reference') and
          (qs[0].Runs[1].Text = ' - ') and (qs[0].Runs[2].Text = 'Seek first the kingdom.'), 'the reference goes first, with the separator');
    Check(qs[1].Runs[0].Text = 'plain', 'other styles are not touched');
    sd.BodyIndex := 0;                       { the text first, then the reference }
    sd.BodySeparator := '';
    d.DefineStyle(sd);
    MakeQ(qs, True, False);
    d.ArrangeParts(qs);
    Check((Length(qs[0].Runs) = 3) and (qs[0].Runs[0].Text = 'Seek first the kingdom.') and (qs[0].Runs[1].Text = ' ') and
          (qs[0].Runs[2].Text = 'Mt 6:33') and (ffItalic in qs[0].Runs[0].Fmt.Props.Flags), 'at the end: one blank for an empty separator, other runs keep their look');
    MakeQ(qs, False, True);
    d.ArrangeParts(qs);
    Check((Length(qs[0].Runs) = 1) and (Length(qs[1].Runs) = 3) and (qs[1].Runs[2].Text = 'Mt 6:33'), 'in a passage of several paragraphs the part moves to the last (or first)');
  end;

  { ---- three parts and the text in any order: a dictionary entry ---- }
  begin
    d.FindStyle('Dictionary Entry', i);
    sd := d.StyleAt(i);
    sd.Arrange := True;
    sd.BodyIndex := 4;      { Headword, Strong's number, Pronunciation, Part of speech, text }
    sd.Parts[0].Separator := ' ';
    sd.Parts[1].Separator := ' ';
    sd.Parts[2].Separator := ' ';
    sd.Parts[3].Separator := ': ';
    d.DefineStyle(sd);
    SetLength(qs, 1);
    qs[0] := Default(TPara);
    qs[0].StyleName := 'Dictionary Entry';
    SetLength(qs[0].Runs, 4);
    qs[0].Runs[0].Text := 'a fruit.'; qs[0].Runs[0].Fmt := EmptyFormat;
    qs[0].Runs[1].Text := 'noun'; qs[0].Runs[1].Fmt := EmptyFormat; qs[0].Runs[1].Fmt.Style := 'Part of Speech';
    qs[0].Runs[2].Text := 'apple'; qs[0].Runs[2].Fmt := EmptyFormat; qs[0].Runs[2].Fmt.Style := 'Headword';
    qs[0].Runs[3].Text := '/ap-ul/'; qs[0].Runs[3].Fmt := EmptyFormat; qs[0].Runs[3].Fmt.Style := 'Pronunciation';
    d.ArrangeParts(qs);
    Check((Length(qs[0].Runs) = 7) and (qs[0].Runs[0].Text = 'apple') and (qs[0].Runs[2].Text = '/ap-ul/') and (qs[0].Runs[4].Text = 'noun') and
          (qs[0].Runs[3].Text = ' ') and (qs[0].Runs[5].Text = ': ') and (qs[0].Runs[6].Text = 'a fruit.'), 'three parts in the order of the list, then the text: ' + IntToStr(Length(qs[0].Runs)));
    { the text in the middle, and a part that is missing }
    sd.BodyIndex := 1;
    d.DefineStyle(sd);
    qs[0].Runs := nil;
    SetLength(qs[0].Runs, 3);
    qs[0].Runs[0].Text := 'a fruit.'; qs[0].Runs[0].Fmt := EmptyFormat;
    qs[0].Runs[1].Text := 'noun'; qs[0].Runs[1].Fmt := EmptyFormat; qs[0].Runs[1].Fmt.Style := 'Part of Speech';
    qs[0].Runs[2].Text := 'apple'; qs[0].Runs[2].Fmt := EmptyFormat; qs[0].Runs[2].Fmt.Style := 'Headword';
    d.ArrangeParts(qs);
    Check((qs[0].Runs[0].Text = 'apple') and (qs[0].Runs[2].Text = 'a fruit.') and (qs[0].Runs[High(qs[0].Runs)].Text = 'noun'), 'the text in the middle, an absent part skipped');
  end;

  { merged cells: a 2 x 4 table, the first two cells of the first row merged }
  d.SetPlainText('x');
  tp := d.InsertTable(0, 2, 4);
  k := d.ParaCount;
  d.InsertText(DocPos(tp, 0), 'one', EmptyFormat);
  d.InsertText(DocPos(tp + 1, 0), 'two', EmptyFormat);
  Check(d.TableMerge(tp, tp) = tp, 'merging with the next cell');
  Check(d.CellSpan(tp) = 2, 'the cell covers two columns');
  Check((d.ParaCount = k) and (d.ParaText(tp) = 'one') and (d.ParaText(tp + 1) = 'two'), 'the text of both cells is in it');
  Check((d.ParaAt(tp + 1).Cell.Col = 0) and (d.ParaAt(tp + 2).Cell.Col = 2), 'the covered column has no paragraphs');
  d.TableInsertColumn(tp, True);
  Check(Length(d.TableProps(tp).Cols) = 5, 'a column at the right of the merged cell');
  Check((d.CellSpan(tp) = 2) and (d.ParaAt(tp + 2).Cell.Col = 2), 'it is beside the merged cell, not in it');
  k := d.TableInsertColumn(tp, False);
  Check((d.CellSpan(k) = 1) and (d.ParaAt(k).Cell.Col = 0) and (d.ParaAt(k + 1).Cell.Col = 1) and (d.CellSpan(k + 1) = 2), 'one at its left');
  d.TableDeleteColumn(k);
  Check((Length(d.TableProps(tp).Cols) = 5) and (d.CellSpan(tp) = 2) and (d.ParaAt(tp).Cell.Col = 0), 'and deleted again');
  { a column the merged cell covers: the cell is one column narrower and keeps its text }
  for k := tp to d.ParaCount - 1 do
    if (d.ParaAt(k).Cell.Row = 1) and (d.ParaAt(k).Cell.Col = 1) then Break;
  d.TableDeleteColumn(k);
  Check((Length(d.TableProps(tp).Cols) = 4) and (d.CellSpan(tp) = 1) and (d.ParaText(tp) = 'one') and (d.ParaText(tp + 1) = 'two'), 'a merged cell loses a column with it');
  Check(d.TableSplit(tp) = -1, 'only a merged cell can be split');
  d.TableMerge(tp, tp);
  Check(d.CellSpan(tp) = 2, 'merged again');
  Check((d.TableSplit(tp) = tp) and (d.CellSpan(tp) = 1), 'and split');

  d.SetPlainText('a'#13#10'b');
  Check(d.ParaCount = 2, 'CRLF is one break');

  d.Free;
  if fails = 0 then WriteLn('all rich tests passed') else begin WriteLn(fails, ' failed'); Halt(1); end;
end.
