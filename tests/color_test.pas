program color_test;
{$mode objfpc}{$H+}
{ text color and highlight: in the model, and through every file format that has them }
uses {$IFDEF UNIX}cwstring,{$ENDIF} SysUtils, Classes, uRich, uOdt, uDocx, uDocxOut, uRtf, uRtfOut, uHtml, uHtmlIn;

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
  if fails = 0 then WriteLn('all color tests passed') else Halt(1);
end.
