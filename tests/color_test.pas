program color_test;
{$mode objfpc}{$H+}
{ text color and highlight: in the model, and through every file format that has them }
uses {$IFDEF UNIX}cwstring,{$ENDIF} SysUtils, Classes, uRich, uLayout, uOdt, uDocx, uDocxOut, uRtf, uRtfOut, uHtml, uHtmlIn;

type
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
  d, e: TRichDoc;
  tmp: string;

procedure Check(c: Boolean; const msg: string);
begin
  if not c then begin Inc(fails); WriteLn('FAIL: ', msg); end;
end;

function Make: TRichDoc;
begin
  Result := TRichDoc.Create;
  Result.SetPlainText('plain marked red both');
  Result.ApplyChar(DocPos(0, 6), DocPos(0, 12), PropsHighlight($FFFF00));
  Result.ApplyChar(DocPos(0, 13), DocPos(0, 16), PropsColor($C00000));
  Result.ApplyChar(DocPos(0, 17), DocPos(0, 21), PropsColor($0000FF));
  Result.ApplyChar(DocPos(0, 17), DocPos(0, 21), PropsHighlight($00FF00));
end;

procedure Verify(e: TRichDoc; const What: string);
begin
  Check(e.EffectiveAt(DocPos(0, 2)).Highlight = 0, What + ': no highlight on plain');
  Check(e.EffectiveAt(DocPos(0, 8)).Highlight = (HighlightOn or $FFFF00), What + ': highlight: ' + IntToHex(e.EffectiveAt(DocPos(0, 8)).Highlight, 8));
  Check(e.EffectiveAt(DocPos(0, 14)).Color = $C00000, What + ': color');
  Check(e.EffectiveAt(DocPos(0, 14)).Highlight = 0, What + ': no highlight on the red');
  Check((e.EffectiveAt(DocPos(0, 19)).Color = $0000FF) and (e.EffectiveAt(DocPos(0, 19)).Highlight = (HighlightOn or $00FF00)), What + ': both');
end;

function MakeScript: TRichDoc;
begin
  Result := TRichDoc.Create;
  Result.SetPlainText('x2 and H2O');
  Result.ApplyChar(DocPos(0, 1), DocPos(0, 2), PropsFlag(ffSuper, True));
  Result.ApplyChar(DocPos(0, 8), DocPos(0, 9), PropsFlag(ffSub, True));
end;

procedure VerifyScript(e: TRichDoc; const What: string);
begin
  Check(ffSuper in e.EffectiveAt(DocPos(0, 2)).Flags, What + ': superscript');
  Check(not (ffSuper in e.EffectiveAt(DocPos(0, 4)).Flags) and not (ffSub in e.EffectiveAt(DocPos(0, 4)).Flags), What + ': normal between');
  Check(ffSub in e.EffectiveAt(DocPos(0, 9)).Flags, What + ': subscript');
  Check(not (ffSuper in e.EffectiveAt(DocPos(0, 9)).Flags), What + ': not both');
end;

procedure ScriptTests;
var
  e, g: TRichDoc;
  m: TFake;
  L: TLayout;
  i: Integer;
  up, down, norm: Boolean;
begin
  g := MakeScript;
  VerifyScript(g, 'model');
  { the layout makes them smaller and moves them }
  m := TFake.Create;
  L := TLayout.Create(g, m);
  L.Run;
  up := False; down := False; norm := False;
  for i := 0 to High(L.Lines[0].Segs) do
    with L.Lines[0].Segs[i] do
    begin
      if ffSuper in Attrs.Flags then up := (Attrs.Rise > 0) and (Attrs.SizeHalfPt < 24);
      if ffSub in Attrs.Flags then down := (Attrs.Rise < 0) and (Attrs.SizeHalfPt < 24);
      if Attrs.Flags = [] then norm := Attrs.Rise = 0;
    end;
  Check(up, 'superscript is smaller and raised');
  Check(down, 'subscript is smaller and lowered');
  Check(norm, 'the rest is untouched');
  L.Free;
  m.Free;
  SaveOdt(g, tmp + '.odt');
  e := TRichDoc.Create; LoadOdt(e, tmp + '.odt'); VerifyScript(e, 'odt'); e.Free;
  SaveDocx(g, tmp + '.docx');
  e := TRichDoc.Create; ImportDocx(e, tmp + '.docx'); VerifyScript(e, 'docx'); e.Free;
  e := TRichDoc.Create; ImportRtf(e, RtfFromDoc(g), nil); VerifyScript(e, 'rtf'); e.Free;
  ExportHtml(g, tmp + '.html', False);
  with TStringList.Create do
  try
    LoadFromFile(tmp + '.html');
    Check((Pos('<sup>', Text) > 0) and (Pos('<sub>', Text) > 0), 'html has sup and sub');
    e := TRichDoc.Create;
    ImportHtml(e, Text);
    VerifyScript(e, 'html');
    e.Free;
  finally
    Free;
  end;
  DeleteFile(tmp + '.odt'); DeleteFile(tmp + '.docx'); DeleteFile(tmp + '.html');
  g.Free;
end;

begin
  tmp := GetTempFileName(GetTempDir, 'mkc');
  d := Make;
  Verify(d, 'model');
  { dropping: a highlight taken away }
  d.ApplyChar(DocPos(0, 17), DocPos(0, 21), Default(TCharProps), [cfHighlight]);
  Check(d.EffectiveAt(DocPos(0, 19)).Highlight = 0, 'highlight dropped');
  Check(d.EffectiveAt(DocPos(0, 19)).Color = $0000FF, 'and the color kept');
  d.Free;

  d := Make; SaveOdt(d, tmp + '.odt'); d.Free;
  d := TRichDoc.Create; LoadOdt(d, tmp + '.odt'); Verify(d, 'odt'); d.Free;
  d := Make; SaveDocx(d, tmp + '.docx'); d.Free;
  d := TRichDoc.Create; ImportDocx(d, tmp + '.docx'); Verify(d, 'docx'); d.Free;
  d := Make; tmp := tmp; ExportHtml(d, tmp + '.html', True);
  with TStringList.Create do
  try
    LoadFromFile(tmp + '.html');
    Check(Pos('background-color:#ffff00', Text) > 0, 'html has the background');
    d.Free;
    d := TRichDoc.Create;
    ImportHtml(d, Text);
    Verify(d, 'html');
  finally
    Free;
  end;
  d.Free;
  d := Make;
  e := TRichDoc.Create;
  ImportRtf(e, RtfFromDoc(d), nil);
  Verify(e, 'rtf');
  e.Free;
  DeleteFile(tmp + '.odt'); DeleteFile(tmp + '.docx'); DeleteFile(tmp + '.html');
  d.Free;
  ScriptTests;
  if fails = 0 then WriteLn('all color tests passed') else Halt(1);
end.
