program odt_test;
{$mode objfpc}{$H+}
uses SysUtils, Classes, Math, uRich, uOdt;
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

function CP(const p: TCharProps): string;
begin
  Result := '';
  if cfName in p.Has then Result += ' font=' + p.FontName;
  if cfSize in p.Has then Result += ' size=' + IntToStr(p.SizeHalfPt);
  if cfColor in p.Has then Result += ' color=' + IntToHex(p.Color, 6);
  if cfBold in p.Has then Result += ' bold=' + BoolToStr(ffBold in p.Flags, True);
  if cfItalic in p.Has then Result += ' italic=' + BoolToStr(ffItalic in p.Flags, True);
  if cfUnderline in p.Has then Result += ' ul=' + BoolToStr(ffUnderline in p.Flags, True);
  if cfStrike in p.Has then Result += ' strike=' + BoolToStr(ffStrike in p.Flags, True);
end;

function PP(const p: TParaProps): string;
begin
  Result := '';
  if pfAlign in p.Has then Result += ' align=' + IntToStr(Ord(p.V.Align));
  if pfLeft in p.Has then Result += ' left=' + IntToStr(p.V.LeftIndent);
  if pfFirst in p.Has then Result += ' first=' + IntToStr(p.V.FirstIndent);
  if pfRight in p.Has then Result += ' right=' + IntToStr(p.V.RightIndent);
  if pfBefore in p.Has then Result += ' before=' + IntToStr(p.V.SpaceBefore);
  if pfAfter in p.Has then Result += ' after=' + IntToStr(p.V.SpaceAfter);
  if pfLine in p.Has then Result += ' line=' + IntToStr(p.V.LinePercent);
  if pfBreak in p.Has then Result += ' break=' + BoolToStr(p.V.BreakBefore, True);
  if pfColBreak in p.Has then Result += ' colbreak=' + BoolToStr(p.V.ColBreak, True);
  if pfBorder in p.Has then Result += ' border=' + BoolToStr(bsTop in p.V.Borders, True) + BoolToStr(bsBottom in p.V.Borders, True) + BoolToStr(bsLeft in p.V.Borders, True) + BoolToStr(bsRight in p.V.Borders, True) + '/' + IntToHex(p.V.BorderColor, 6);
  if pfShade in p.Has then Result += ' shade=' + IntToHex(p.V.Shade, 8);
  if pfKeep in p.Has then Result += ' keep=' + BoolToStr(p.V.KeepNext, True);
  if pfList in p.Has then Result += ' list=' + IntToStr(Ord(p.V.ListKind)) + '/' + IntToStr(p.V.ListLevel);
  if pfListFmt in p.Has then Result += ' fmt=' + IntToStr(Ord(p.V.ListFormat)) + '/' + IntToHex(Ord(p.V.ListBullet), 4);
  if pfListStart in p.Has then Result += ' start=' + IntToStr(p.V.ListStart);
end;

{ everything the model holds, as text, to compare two documents }
function Dump(d: TRichDoc): string;
var
  i, j: Integer;
  s: TStyleDef;
  r: TRun;
begin
  Result := 'default: ' + d.DefaultAttrs.FontName + ' ' + IntToStr(d.DefaultAttrs.SizeHalfPt) + LineEnding;
  with d.PageSetup do
    Result += 'page ' + IntToStr(Width) + 'x' + IntToStr(Height) + ' margins ' + IntToStr(MarginTop) + ',' + IntToStr(MarginBottom) + ',' + IntToStr(MarginLeft) + ',' + IntToStr(MarginRight) + ' columns ' + IntToStr(Max(1, Columns)) + LineEnding;
  for i := 0 to d.StyleCount - 1 do
  begin
    s := d.StyleAt(i);
    Result += 'style ' + s.Name + ' kind=' + IntToStr(Ord(s.Kind)) + ' based=' + s.BasedOn + ' next=' + s.NextStyle +
      ' role=' + s.Role + ' outline=' + IntToStr(s.OutlineLevel) + ' char:' + CP(s.Char) + ' para:' + PP(s.Para);
    for j := 0 to High(s.Parts) do
      Result += ' part(' + s.Parts[j].Name + '/' + s.Parts[j].CharStyle + '/' + BoolToStr(s.Parts[j].Required, True) + ')';
    for j := 0 to High(s.Extra) do
      Result += ' extra(' + s.Extra[j].Key + '=' + s.Extra[j].Value + ')';
    Result += LineEnding;
  end;
  for i := 0 to d.ParaCount - 1 do
  begin
    Result += 'para ' + d.ParaStyleName(i) + ' direct:' + PP(d.ParaDirect(i));
    if d.InTable(i) then
    begin
      Result += ' cell=' + IntToStr(d.ParaAt(i).Cell.Table) + '.' + IntToStr(d.ParaAt(i).Cell.Row) + '.' + IntToStr(d.ParaAt(i).Cell.Col);
      if Length(d.ParaAt(i).Tbl.Cols) > 0 then
      begin
        Result += ' table(hdr=' + IntToStr(d.ParaAt(i).Tbl.HeaderRows) + ' borders=' + BoolToStr(d.ParaAt(i).Tbl.Borders, True);
        for j := 0 to High(d.ParaAt(i).Tbl.Cols) do Result += ' ' + IntToStr(d.ParaAt(i).Tbl.Cols[j]);
        Result += ')';
      end;
    end;
    Result += LineEnding;
    for j := 0 to d.RunCount(i) - 1 do
    begin
      r := d.Run(i, j);
      Result += '  run [' + string(UTF8Encode(r.Text)) + '] cs=' + r.Fmt.Style + ' link=' + r.Fmt.Link + ' img=' + IntToStr(r.Fmt.Image) + 'x' + IntToStr(r.Fmt.ImgW) + 'x' + IntToStr(r.Fmt.ImgH) + ' props:' + CP(r.Fmt.Props) + LineEnding;
    end;
  end;
  for i := 1 to d.ImageCount do
    Result += 'image ' + IntToStr(i) + ' ' + d.ImageAt(i).Mime + ' ' + IntToStr(Length(d.ImageAt(i).Data)) + ' ' +
      IntToStr(d.ImageAt(i).PxW) + 'x' + IntToStr(d.ImageAt(i).PxH) + ' alt=' + d.ImageAt(i).Alt + LineEnding;
end;

procedure FirstDiff(const a, b: string);
var
  i: Integer;
begin
  for i := 1 to Min(Length(a), Length(b)) do
    if a[i] <> b[i] then
    begin
      WriteLn('first difference near: ...', Copy(a, Max(1, i - 60), 120));
      WriteLn('                  vs: ...', Copy(b, Max(1, i - 60), 120));
      Exit;
    end;
  WriteLn('lengths differ: ', Length(a), ' vs ', Length(b));
end;

var
  d, e: TRichDoc;
  k: Integer;
  sdef: TStyleDef;
  fm: TRunFormat;
  pgs: TPageSetup;
  f, fmt: TRunFormat;
  s: TStyleDef;
  at: TDocPos;
  fn, a, b: string;
  tpr: TTableProps;
  im1, im2: Integer;
  tpr2: TParaProps;
  warns: TStringList;
  pg: TPageSetup;
  pr: TParaProps;
begin
  fn := GetTempDir(False) + 'mkwrite_odt_test.odt';
  d := TRichDoc.Create;
  f := EmptyFormat;

  s := Default(TStyleDef);
  s.Name := 'Headword'; s.Kind := skCharacter; s.Role := 'headword';
  s.Char.Has := [cfBold]; s.Char.Flags := [ffBold]; d.DefineStyle(s);
  s := Default(TStyleDef);
  s.Name := 'Definition'; s.Kind := skCharacter; s.Role := 'definition'; d.DefineStyle(s);
  s := Default(TStyleDef);
  s.Name := 'Dictionary Entry'; s.BasedOn := 'Normal'; s.NextStyle := 'Dictionary Entry'; s.Role := 'dictionary-entry';
  s.Para.Has := [pfLeft, pfFirst]; s.Para.V.LeftIndent := 360; s.Para.V.FirstIndent := -360;
  SetLength(s.Parts, 2);
  s.Parts[0].Name := 'headword'; s.Parts[0].CharStyle := 'Headword'; s.Parts[0].Required := True;
  s.Parts[1].Name := 'definition & sense'; s.Parts[1].CharStyle := 'Definition';
  SetLength(s.Extra, 2);
  s.Extra[0].Key := 'mkw:source'; s.Extra[0].Value := 'a "dictionary" <1>';
  s.Extra[1].Key := 'x'; s.Extra[1].Value := 'y';
  d.DefineStyle(s);
  s := Default(TStyleDef);
  s.Name := 'Bible Quote'; s.BasedOn := 'Quote'; s.NextStyle := 'Normal'; s.Role := 'bible-quote'; d.DefineStyle(s);
  s := Default(TStyleDef);
  s.Name := '2nd Style: odd/name'; s.BasedOn := 'Normal'; s.Role := 'x'; d.DefineStyle(s);

  d.SetPlainText('');
  at := DocPos(0, 0);
  at := d.InsertText(at, 'My Title'#10, f);
  at := d.InsertText(at, 'Plain, ', f);
  fmt := f; fmt.Style := 'Strong';
  at := d.InsertText(at, 'strong', fmt);
  fmt := f; fmt.Props := OverlayChar(PropsSize(31), PropsColor($C00000), []);
  fmt.Props := OverlayChar(fmt.Props, PropsFlag(ffUnderline, True), []);
  at := d.InsertText(at, ' big red underlined', fmt);
  fmt := f; fmt.Style := 'Emphasis'; fmt.Props := PropsFlag(ffItalic, False);
  at := d.InsertText(at, ' not italic emphasis', fmt);
  at := d.InsertText(at, '  two  spaces,  leading and trailing   '#10, f);
  at := d.InsertText(at, '   leading spaces and'#9'a tab & <angle> "quotes"'#10, f);
  at := d.InsertText(at, 'Unicode: caf'#$00E9' '#$65E5#$672C#$8A9E' '#$D83D#$DE00' end'#10, f);
  at := d.InsertText(at, 'headword: the definition'#10, f);
  at := d.InsertText(at, 'Seek ye first the kingdom. Matthew 6:33'#10, f);
  at := d.InsertText(at, ''#10, f);
  at := d.InsertText(at, 'right aligned, spaced', f);
  d.SetParaStyle(0, 0, 'Title');
  d.SetParaStyle(2, 2, 'Heading 2');
  d.SetParaStyle(4, 4, 'Dictionary Entry');
  d.SetCharStyle(DocPos(4, 0), DocPos(4, 8), 'Headword');
  d.SetCharStyle(DocPos(4, 10), DocPos(4, 24), 'Definition');
  d.SetParaStyle(5, 5, 'Bible Quote');
  d.SetParaStyle(6, 6, '2nd Style: odd/name');
  d.ApplyPara(7, 7, ParaAlign(pgRight));
  d.ApplyPara(40, 41, ParaAlign(pgRight));   { out of range is ignored }
  begin
    pg := A4Page;
    pg.MarginLeft := 1134; pg.MarginTop := 720;
    d.PageSetup := pg;
    pr := Default(TParaProps); pr.Has := [pfBreak]; pr.V.BreakBefore := True;
    d.ApplyPara(3, 3, pr);
    pr := Default(TParaProps); pr.Has := [pfColBreak]; pr.V.ColBreak := True;
    d.ApplyPara(4, 4, pr);
    pr := Default(TParaProps); pr.Has := [pfBorder, pfShade]; pr.V.Borders := [bsTop, bsLeft]; pr.V.BorderColor := $C00000; pr.V.Shade := HighlightOn or $FFF8C8;
    d.ApplyPara(5, 5, pr);
    pg := d.PageSetup;
    pg.HeaderDistance := 360; pg.FooterDistance := 500; pg.MarginBottom := 1000;
    d.PageSetup := pg;
    d.Header.InsertText(DocPos(0, 0), 'Running head', EmptyFormat);
    d.Header.ApplyPara(0, 0, ParaAlign(pgRight));
    fmt := EmptyFormat;
    fmt.Props := PropsFlag(ffBold, True);
    d.Footer.InsertText(DocPos(0, 0), 'Page ', EmptyFormat);
    d.Footer.InsertField(DocPos(0, 5), fkPage, fmt);
    d.Footer.InsertText(DocPos(0, 6), ' of ', EmptyFormat);
    d.Footer.InsertField(DocPos(0, 10), fkPages, EmptyFormat);
  end;
  fmt := EmptyFormat;
  d.ApplyChar(DocPos(1, 0), DocPos(1, 3), PropsFont('DejaVu Sans'));
  d.DefaultAttrs := d.DefaultAttrs;
  d.ClearUndo;
  pgs := d.PageSetup;
  pgs.Columns := 2;
  pgs.ColumnGap := 600;
  d.PageSetup := pgs;
  d.ClearUndo;

  SaveOdt(d, fn);
  Check(FileExists(fn), 'file written');

  e := TRichDoc.Create;
  warns := TStringList.Create;
  LoadOdt(e, fn, warns);
  Check(warns.Count = 0, 'no warnings on our own file: ' + warns.Text);
  a := Dump(d);
  b := Dump(e);
  Check(a = b, 'round trip equal');
  with TStringList.Create do begin Text := a; SaveToFile(GetTempDir(False) + 'dump_a.txt'); Text := b; SaveToFile(GetTempDir(False) + 'dump_b.txt'); Free; end;
  if a <> b then FirstDiff(a, b);
  Check(Length(e.ParaMissingParts(4)) = 0, 'parts survive and are satisfied');
  Check(e.StyleRole('Bible Quote') = 'bible-quote', 'custom role survives');
  Check(e.ParaStyle(4).FirstIndent = -360, 'hanging indent survives');
  Check((e.PageSetup.Width = 11906) and (e.PageSetup.MarginLeft = 1134) and (e.ParaStyle(3).BreakBefore), 'page setup and page break survive');
  Check(e.HasHeader and e.HasFooter, 'header and footer survive');
  Check(e.Header.PlainText = 'Running head', 'header text: ' + e.Header.PlainText);
  Check(e.Header.ParaStyle(0).Align = pgRight, 'header alignment');
  Check(e.Footer.RunCount(0) = 4, 'footer runs: ' + IntToStr(e.Footer.RunCount(0)));
  Check((e.Footer.Run(0, 1).Fmt.Field = fkPage) and (e.Footer.Run(0, 3).Fmt.Field = fkPages), 'page fields survive');
  Check(ffBold in e.Footer.Run(0, 1).Fmt.Props.Flags, 'the field keeps its formatting');
  Check((e.PageSetup.HeaderDistance = 360) and (e.PageSetup.MarginTop = 720), 'header geometry: ' + IntToStr(e.PageSetup.HeaderDistance) + '/' + IntToStr(e.PageSetup.MarginTop));
  Check((e.PageSetup.FooterDistance = 500) and (e.PageSetup.MarginBottom = 1000), 'footer geometry: ' + IntToStr(e.PageSetup.FooterDistance) + '/' + IntToStr(e.PageSetup.MarginBottom));
  e.Free;

  { loading a file without a header into a document that has one clears it }
  e := TRichDoc.Create;
  e.Header.InsertText(DocPos(0, 0), 'old', EmptyFormat);
  e.Footer.InsertText(DocPos(0, 0), 'old', EmptyFormat);
  SaveOdt(TRichDoc.Create, fn + '3.odt');
  LoadOdt(e, fn + '3.odt');
  Check(not e.HasHeader and not e.HasFooter, 'a file without header clears the old one');
  DeleteFile(fn + '3.odt');
  e.Free;

  { save again from the loaded copy is stable }
  e := TRichDoc.Create;
  LoadOdt(e, fn);
  SaveOdt(e, fn + '2.odt');
  d.Free;
  d := TRichDoc.Create;
  LoadOdt(d, fn + '2.odt');
  Check(Dump(d) = Dump(e), 'second round trip equal');
  DeleteFile(fn + '2.odt');
  { ---- lists ---- }
  d.Free; e.Free;
  d := TRichDoc.Create;
  d.SetPlainText('intro'#10'one'#10'two'#10'two a'#10'two b'#10'deep'#10'three'#10'plain'#10'first'#10'second'#10'style item'#10'no bullet');
  pr := Default(TParaProps);
  pr.Has := [pfList]; pr.V.ListKind := lkBullet;
  d.ApplyPara(1, 2, pr);
  pr.V.ListKind := lkNumber; pr.V.ListLevel := 1;
  d.ApplyPara(3, 4, pr);
  pr.V.ListLevel := 3;
  d.ApplyPara(5, 5, pr);
  pr.V.ListKind := lkBullet; pr.V.ListLevel := 0;
  d.ApplyPara(6, 6, pr);
  pr.V.ListKind := lkNumber;
  d.ApplyPara(8, 9, pr);
  d.SetParaStyle(10, 11, 'List Bullet');
  pr.V.ListKind := lkNone;
  d.ApplyPara(11, 11, pr);
  SaveOdt(d, fn + 'L.odt');
  e := TRichDoc.Create;
  warns.Clear;
  LoadOdt(e, fn + 'L.odt', warns);
  Check(Dump(e) = Dump(d), 'lists survive a round trip');
  if Dump(e) <> Dump(d) then FirstDiff(Dump(d), Dump(e));
  Check((e.ParaStyle(1).ListKind = lkBullet) and (e.ParaStyle(1).ListLevel = 0), 'bullet item');
  Check((e.ParaStyle(4).ListKind = lkNumber) and (e.ParaStyle(4).ListLevel = 1), 'nested numbered item');
  Check(e.ParaStyle(5).ListLevel = 3, 'a level that skips levels');
  Check(e.ParaStyle(7).ListKind = lkNone, 'a paragraph after the list is not an item');
  Check((e.ParaStyle(8).ListKind = lkNumber) and (e.ParaAt(8).StyleName = 'Normal'), 'second list');
  Check((e.ParaAt(10).StyleName = 'List Bullet') and (e.ParaStyle(10).ListKind = lkBullet) and (e.ParaAt(10).Direct.Has = []),
    'a list style needs no direct list setting');
  Check(e.ParaStyle(11).ListKind = lkNone, 'a list style paragraph with the bullet removed');
  Check(warns.Count = 0, 'no warnings: ' + warns.Text);
  DeleteFile(fn + 'L.odt');

  { ---- list numbering options ---- }
  d.Free; e.Free;
  d := TRichDoc.Create;
  d.SetPlainText('a'#10'b'#10'c'#10'text'#10'd'#10'e'#10'bul'#10'bul2'#10'f'#10'g');
  pr := Default(TParaProps);
  pr.Has := [pfList, pfListFmt]; pr.V.ListKind := lkNumber; pr.V.ListFormat := lfUpperRoman;
  d.ApplyPara(0, 2, pr);
  pr.V.ListFormat := lfLowerAlphaParen;
  d.ApplyPara(4, 5, pr);
  pr.V.ListKind := lkBullet; pr.V.ListFormat := lfAuto; pr.V.ListBullet := #$27A2;
  d.ApplyPara(6, 7, pr);
  pr := Default(TParaProps);
  pr.Has := [pfList]; pr.V.ListKind := lkNumber;
  d.ApplyPara(8, 9, pr);
  pr := Default(TParaProps);
  pr.Has := [pfListStart]; pr.V.ListStart := 5;
  d.ApplyPara(1, 1, pr);
  pr.V.ListStart := -1;
  d.ApplyPara(4, 4, pr);
  pr.V.ListStart := 3;
  d.ApplyPara(8, 8, pr);
  SaveOdt(d, fn + 'N.odt');
  e := TRichDoc.Create;
  warns.Clear;
  LoadOdt(e, fn + 'N.odt', warns);
  Check(Dump(e) = Dump(d), 'list formats, bullets and start numbers survive a round trip');
  if Dump(e) <> Dump(d) then FirstDiff(Dump(d), Dump(e));
  Check((e.ParaStyle(1).ListStart = 5) and (e.ParaStyle(4).ListStart = -1) and (e.ParaStyle(0).ListFormat = lfUpperRoman) and
    (e.ParaStyle(6).ListBullet = #$27A2), 'resolved');
  Check(warns.Count = 0, 'no warnings: ' + warns.Text);
  DeleteFile(fn + 'N.odt');

  { ---- links ---- }
  d.Free; e.Free;
  d := TRichDoc.Create;
  d.SetPlainText('go to the site and the other site now'#10'a plain paragraph');
  d.SetLink(DocPos(0, 6), DocPos(0, 18), 'http://example.org/a?b=1&c=2');
  d.ApplyChar(DocPos(0, 10), DocPos(0, 13), PropsFlag(ffBold, True));
  d.SetLink(DocPos(0, 27), DocPos(0, 32), 'mailto:me@example.org');
  SaveOdt(d, fn + 'K.odt');
  e := TRichDoc.Create;
  warns.Clear;
  LoadOdt(e, fn + 'K.odt', warns);
  Check(Dump(e) = Dump(d), 'links survive a round trip');
  if Dump(e) <> Dump(d) then FirstDiff(Dump(d), Dump(e));
  Check((e.LinkAt(DocPos(0, 8)) = 'http://example.org/a?b=1&c=2') and (e.LinkAt(DocPos(0, 12)) = 'http://example.org/a?b=1&c=2'), 'the address, also across a bold part');
  Check((e.LinkAt(DocPos(0, 29)) = 'mailto:me@example.org') and (e.LinkAt(DocPos(0, 20)) = ''), 'a second link');
  Check(warns.Count = 0, 'no warnings for links: ' + warns.Text);
  DeleteFile(fn + 'K.odt');

  { ---- tables ---- }
  d.Free;
  d := TRichDoc.Create;
  d.SetPlainText('before'#10'between'#10'after');
  d.InsertTable(0, 3, 2);
  d.InsertText(DocPos(1, 0), 'head one', EmptyFormat);
  d.InsertText(DocPos(2, 0), 'head two', EmptyFormat);
  d.InsertText(DocPos(3, 0), 'cell A', EmptyFormat);
  d.InsertText(DocPos(3, 6), #10'second paragraph, bold', EmptyFormat);
  d.ApplyChar(DocPos(4, 18), DocPos(4, 22), PropsFlag(ffBold, True));
  d.InsertText(DocPos(5, 0), 'caf'#$E9' & <b>', EmptyFormat);
  d.SetParaStyle(6, 6, 'List Bullet');
  d.InsertText(DocPos(6, 0), 'a list in a cell', EmptyFormat);
  d.InsertText(DocPos(8, 0), 'last cell', EmptyFormat);
  tpr := d.TableProps(1);
  tpr.HeaderRows := 1;
  tpr.Cols[0] := 3000;
  tpr.Cols[1] := 6360;
  d.SetTableProps(1, tpr);
  d.InsertTable(d.ParaCount - 1, 1, 1);
  SaveOdt(d, fn + 'T.odt');
  e := TRichDoc.Create;
  warns.Clear;
  LoadOdt(e, fn + 'T.odt', warns);
  Check(Dump(e) = Dump(d), 'tables survive a round trip');
  if Dump(e) <> Dump(d) then FirstDiff(Dump(d), Dump(e));
  Check(warns.Count = 0, 'no warnings for tables: ' + warns.Text);
  Check(e.InTable(1) and (e.TableRows(1) = 3) and (e.TableProps(1).HeaderRows = 1) and e.TableProps(1).Borders and (e.TableProps(1).Cols[0] = 3000), 'its shape');
  e.Free;
  if ParamStr(1) = 'keep' then WriteLn('(table sample kept: ', fn, 'T.odt)') else DeleteFile(fn + 'T.odt');

  { ---- keep with next, as direct formatting and in the styles (headings have it) ---- }
  d.Free;
  d := TRichDoc.Create;
  d.SetPlainText('one'#10'two'#10'three');
  d.SetParaStyle(0, 0, 'Heading 1');
  tpr2 := Default(TParaProps);
  tpr2.Has := [pfKeep];
  tpr2.V.KeepNext := True;
  d.ApplyPara(1, 1, tpr2);
  tpr2.V.KeepNext := False;
  d.ApplyPara(0, 0, tpr2);
  SaveOdt(d, fn + 'K2.odt');
  e := TRichDoc.Create;
  LoadOdt(e, fn + 'K2.odt', warns);
  Check(Dump(e) = Dump(d), 'keep with next survives a round trip');
  if Dump(e) <> Dump(d) then FirstDiff(Dump(d), Dump(e));
  Check(e.ParaStyle(1).KeepNext and not e.ParaStyle(0).KeepNext and not e.ParaStyle(2).KeepNext, 'direct on, direct off over a heading, and plain text');
  e.Free;
  DeleteFile(fn + 'K2.odt');

  { ---- images ---- }
  d.Free;
  d := TRichDoc.Create;
  d.SetPlainText('A picture here: '#10'and a second one'#10'in a cell');
  im1 := d.AddImage(LoadFile('tests/data/test.png'), 'A red to blue gradient & more <b>');
  im2 := d.AddImage(LoadFile('tests/data/test.jpg'), '');
  d.InsertImage(DocPos(0, 16), im1, 2400, 1200, EmptyFormat);
  d.InsertText(DocPos(0, 17), ' and text after', EmptyFormat);
  d.InsertImage(DocPos(1, 0), im2, 1800, 2400, EmptyFormat);
  d.InsertImage(DocPos(1, 1), im1, 3000, 1500, EmptyFormat);
  d.SetParaStyle(1, 1, 'Normal');
  d.ApplyPara(1, 1, ParaAlign(pgCenter));
  d.InsertTable(2, 1, 1);
  d.InsertImage(DocPos(3, 0), im2, 900, 1200, EmptyFormat);
  SaveOdt(d, fn + 'I.odt');
  e := TRichDoc.Create;
  warns.Clear;
  LoadOdt(e, fn + 'I.odt', warns);
  Check(Dump(e) = Dump(d), 'pictures survive a round trip');
  if Dump(e) <> Dump(d) then FirstDiff(Dump(d), Dump(e));
  Check(warns.Count = 0, 'no warnings for pictures: ' + warns.Text);
  Check((e.ImageCount = 2) and (e.ImageAt(1).Data = d.ImageAt(1).Data) and (e.ImageAt(2).Data = d.ImageAt(2).Data), 'the picture files come back byte for byte');
  e.Free;
  if ParamStr(1) = 'keep' then WriteLn('(picture sample kept: ', fn, 'I.odt)') else DeleteFile(fn + 'I.odt');

  { bookmarks and links to them }
  d.Free;
  d := TRichDoc.Create;
  d.SetPlainText('first'#10'second ä'#10'third');
  d.SetBookmark(1, 'Part ä');
  d.SetBookmark(2, 'end');
  d.SetLink(DocPos(0, 0), DocPos(0, 5), '#Part ä');
  d.SetBookmark(2, 'Part ä');
  Check((d.FindBookmark('Part ä') = 2) and (d.ParaBookmark(1) = '') and (d.FindBookmark('end') = -1), 'a bookmark name is on one paragraph; setting it again moves it');
  d.SetBookmark(1, 'mid');
  d.SetBookmark(0, 'top');
  Check(Length(d.BookmarkNames) = 3, 'three bookmarks');
  d.InsertText(DocPos(1, 2), #10, EmptyFormat);
  Check((d.ParaBookmark(1) = 'mid') and (d.ParaBookmark(2) = ''), 'a split keeps the bookmark on the first part');
  SaveOdt(d, fn + 'B.odt');
  e := TRichDoc.Create;
  LoadOdt(e, fn + 'B.odt', warns);
  Check((e.ParaBookmark(0) = 'top') and (e.ParaBookmark(1) = 'mid') and (e.FindBookmark('Part ä') = 3) and (e.LinkAt(DocPos(0, 2)) = '#Part ä'), 'bookmarks and links to them survive a round trip');
  e.Free;
  DeleteFile(fn + 'B.odt');

  { tab stops: direct (with a left indent) and in a style }
  d.Free;
  d := TRichDoc.Create;
  d.SetPlainText('a'#9'b'#9'1.5');
  tpr2 := Default(TParaProps);
  tpr2.Has := [pfTabs, pfLeft];
  tpr2.V.LeftIndent := 720;
  SetLength(tpr2.V.Tabs, 3);
  tpr2.V.Tabs[0].Pos := 1440; tpr2.V.Tabs[0].Align := taLeft;
  tpr2.V.Tabs[1].Pos := 3000; tpr2.V.Tabs[1].Align := taRight; tpr2.V.Tabs[1].Leader := tlDots;
  tpr2.V.Tabs[2].Pos := 5000; tpr2.V.Tabs[2].Align := taDecimal;
  d.ApplyPara(0, 0, tpr2);
  d.FindStyle('Quote', k);
  sdef := d.StyleAt(k);
  sdef.Para.Has := sdef.Para.Has + [pfTabs];
  SetLength(sdef.Para.V.Tabs, 1);
  sdef.Para.V.Tabs[0].Pos := 2000;
  sdef.Para.V.Tabs[0].Align := taCenter;
  d.DefineStyle(sdef);
  SaveOdt(d, fn + 'T.odt');
  e := TRichDoc.Create;
  LoadOdt(e, fn + 'T.odt', warns);
  Check(e.PlainText = d.PlainText, 'tabs are text');
  Check((Length(e.ParaStyle(0).Tabs) = 3) and (e.ParaStyle(0).Tabs[0].Pos = 1440) and (e.ParaStyle(0).Tabs[1].Align = taRight) and
        (e.ParaStyle(0).Tabs[2].Pos = 5000) and (e.ParaStyle(0).Tabs[2].Align = taDecimal) and
        (e.ParaStyle(0).Tabs[1].Leader = tlDots) and (e.ParaStyle(0).Tabs[0].Leader = tlNone), 'tab stops survive a round trip');
  e.FindStyle('Quote', k);
  Check((Length(e.StyleAt(k).Para.V.Tabs) = 1) and (e.StyleAt(k).Para.V.Tabs[0].Align = taCenter), 'tab stops of a style survive');
  e.Free;
  DeleteFile(fn + 'T.odt');

  { the arrangement of a style's parts }
  d.Free;
  d := TRichDoc.Create;
  d.DefineSampleStyles;
  d.FindStyle('Bible Quote', k);
  sdef := d.StyleAt(k);
  sdef.Arrange := True;
  sdef.BodyIndex := 1;
  sdef.BodySeparator := ' ' + #$E2#$80#$93 + ' ';
  sdef.Parts[0].Separator := ': ';
  d.DefineStyle(sdef);
  SaveOdt(d, fn + 'P.odt');
  e := TRichDoc.Create;
  LoadOdt(e, fn + 'P.odt', warns);
  e.FindStyle('Bible Quote', k);
  Check(e.StyleAt(k).Arrange and (e.StyleAt(k).BodyIndex = 1) and (e.StyleAt(k).BodySeparator = sdef.BodySeparator) and (e.StyleAt(k).Parts[0].Separator = ': '), 'the arrangement of parts survives a round trip');
  e.FindStyle('Dictionary Entry', k);
  Check(not e.StyleAt(k).Arrange, 'a style that was not set up stays as inserted');
  e.Free;
  DeleteFile(fn + 'P.odt');

  { the source a helper program left on a paragraph }
  d.Free;
  d := TRichDoc.Create;
  d.SetPlainText('one'#10'two');
  d.SetParaSource(1, '{"helper":"Bible","data":{"ref":"Mt 6:33 \u00e4 <&>"}}');
  d.InsertText(DocPos(1, 1), #10, EmptyFormat);
  Check((d.ParaSource(1) <> '') and (d.ParaSource(2) = '') and (d.ParaSource(0) = ''), 'a split keeps the source on the first part');
  SaveOdt(d, fn + 'S.odt');
  e := TRichDoc.Create;
  LoadOdt(e, fn + 'S.odt', warns);
  Check((e.ParaSource(1) = d.ParaSource(1)) and (e.ParaSource(0) = '') and (e.ParaSource(2) = ''), 'the source of a paragraph survives a round trip');
  e.Free;
  DeleteFile(fn + 'S.odt');

  { floating pictures }
  d.Free;
  d := TRichDoc.Create;
  d.SetPlainText('one two three'#10'second');
  fm := EmptyFormat;
  fm.Wrap := iwRight;
  d.InsertImage(DocPos(0, 4), d.AddImage(LoadFile('tests/data/test.png'), 'pic'), 1500, 750, fm);
  SaveOdt(d, fn + 'F.odt');
  e := TRichDoc.Create;
  warns.Clear;
  LoadOdt(e, fn + 'F.odt', warns);
  Check((e.Run(0, 1).Fmt.Image <> 0) and (e.Run(0, 1).Fmt.Wrap = iwRight) and (e.Run(0, 1).Fmt.ImgW = 1500), 'a floating picture comes back floating at its place');
  Check(warns.Count = 0, 'without a warning: ' + warns.Text);
  e.Free;
  DeleteFile(fn + 'F.odt');

  { first page and even page headers }
  d.Free;
  d := TRichDoc.Create;
  d.SetPlainText('body');
  pgs := d.PageSetup;
  pgs.DifferentFirst := True;
  pgs.OddEven := True;
  d.PageSetup := pgs;
  d.Header.InsertText(DocPos(0, 0), 'every', EmptyFormat);
  d.HeaderFirst.InsertText(DocPos(0, 0), 'one', EmptyFormat);
  d.HeaderEven.InsertText(DocPos(0, 0), 'two', EmptyFormat);
  d.FooterEven.InsertText(DocPos(0, 0), 'foot two', EmptyFormat);
  SaveOdt(d, fn + 'H.odt');
  e := TRichDoc.Create;
  LoadOdt(e, fn + 'H.odt', warns);
  Check(e.PageSetup.DifferentFirst and e.PageSetup.OddEven, 'the page kinds come back');
  Check((e.HeaderFor(1).PlainText = 'one') and (e.HeaderFor(2).PlainText = 'two') and (e.HeaderFor(3).PlainText = 'every'), 'the headers come back');
  Check((e.FooterFor(2) <> nil) and (e.FooterFor(2).PlainText = 'foot two') and (e.FooterFor(1) = nil), 'and the footers');
  e.Free;
  DeleteFile(fn + 'H.odt');

  { a merged table cell }
  d.SetPlainText('x');
  k := d.InsertTable(0, 2, 3);
  d.InsertText(DocPos(k, 0), 'wide', EmptyFormat);
  d.TableMerge(k, k);
  SaveOdt(d, fn + 'M.odt');
  e := TRichDoc.Create;
  LoadOdt(e, fn + 'M.odt', warns);
  Check((e.CellSpan(k) = 2) and (e.ParaText(k) = 'wide') and (e.ParaAt(k + 1).Cell.Col = 2) and (Length(e.TableProps(k).Cols) = 3), 'a merged cell comes back from ODT');
  e.Free;
  DeleteFile(fn + 'M.odt');

  { sections with their own columns }
  d.SetPlainText('before'#10'two cols'#10'more'#10'one col');
  pr := Default(TParaProps); pr.Has := [pfSection]; pr.V.SectCols := 2;
  d.ApplyPara(1, 1, pr);
  pr.V.SectCols := 1;
  d.ApplyPara(3, 3, pr);
  SaveOdt(d, fn + 'S.odt');
  e := TRichDoc.Create;
  LoadOdt(e, fn + 'S.odt', warns);
  Check((e.ParaStyle(0).SectCols = 0) and (e.ParaStyle(1).SectCols = 2) and (e.ParaStyle(2).SectCols = 0) and (e.ParaStyle(3).SectCols = 1), 'sections come back from ODT');
  Check(e.ParaCount = 4, 'and no paragraph is added');
  e.Free;
  DeleteFile(fn + 'S.odt');

  { footnotes }
  d.SetPlainText('First'#10'Second');
  d.InsertNote(DocPos(0, 5), 'About the first');
  d.InsertNote(DocPos(1, 6), 'Caf'#$C3#$A9' and more');
  SaveOdt(d, fn + 'N.odt');
  e := TRichDoc.Create;
  LoadOdt(e, fn + 'N.odt', warns);
  Check((e.Run(0, 1).Fmt.Field = fkNote) and (e.Run(0, 1).Fmt.Note = 'About the first'), 'a footnote comes back');
  Check(e.Run(1, 1).Fmt.Note = 'Caf'#$C3#$A9' and more', 'with its text');
  Check(e.ParaText(0) = 'First#', 'the marker is one character');
  e.Free;
  DeleteFile(fn + 'N.odt');

  d.Free; warns.Free;

  if ParamStr(1) = 'keep' then WriteLn('(saved sample kept: ', fn, ')') else DeleteFile(fn);
  if fails = 0 then WriteLn('all odt tests passed') else begin WriteLn(fails, ' failed'); Halt(1); end;
end.
