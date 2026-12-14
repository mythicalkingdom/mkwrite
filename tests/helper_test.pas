program helper_test;
{$mode objfpc}{$H+}
uses SysUtils, Classes, uRich, uHelper, uOdt;
var
  fails: Integer = 0;
procedure Check(ok: Boolean; const msg: string);
begin
  if not ok then begin Inc(fails); WriteLn('FAIL: ', msg); end;
end;
var
  d, e: TRichDoc;
  info, info2: THelperInfo;
  res: THelperResult;
  err, h, a, data, cmd, fn: string;
  cmds, keys: TStringList;
  f, l, k: Integer;
  sdef: TStyleDef;
begin
  cmd := ExpandFileName('tests/data/fakehelper.sh');
  d := TRichDoc.Create;
  d.DefineSampleStyles;
  Check(DescribeHelper(cmd, info, err), 'describe: ' + err);
  Check((info.Name = 'Fake Verses') and (Length(info.Actions) = 3) and info.Actions[0].CanEdit and (info.Actions[0].Key = 'Ctrl+Alt+V') and (info.Actions[0].Menu = 'Insert'), 'the actions are read');
  Check(not DescribeHelper('/nonexistent/helper', info2, err) and (err <> ''), 'a missing helper is an error, not a crash');

  Check(RunHelper(d, info, 'insert-verse', 'new', '', '', nil, res), 'run: ' + res.Error);
  Check((Length(res.Paras) = 2) and (res.Notice = 'Public domain.'), 'two paragraphs and the notice');
  Check(res.Paras[0].StyleName = 'Bible Quote', 'a known paragraph style is used');
  Check(res.Paras[1].StyleName = 'Normal', 'an unknown paragraph style becomes Normal');
  Check((Length(res.Paras[0].Runs) = 4) and (res.Paras[0].Runs[3].Fmt.Style = 'Bible Reference') and (ffItalic in res.Paras[0].Runs[1].Fmt.Props.Flags), 'runs keep their character style and italic');
  Check(res.Paras[1].Runs[0].Text = (UnicodeString('second ') + WideChar($E4)), 'unicode text');
  Check(ParseSource(res.Paras[0].Source, h, a, data) and (h = 'Fake Verses') and (a = 'insert-verse') and (Pos('Matthew 6:33', data) > 0), 'the source holds helper, action and data');

  { the style of the quote decides where its Reference goes }
  d.FindStyle('Bible Quote', k);
  sdef := d.StyleAt(k);
  sdef.Arrange := True;
  sdef.BodyIndex := 1;
  sdef.Parts[0].Separator := ' - ';
  d.DefineStyle(sdef);
  Check(RunHelper(d, info, 'insert-verse', 'new', '', '', nil, res), 'run again: ' + res.Error);
  Check((Length(res.Paras[0].Runs) >= 3) and (res.Paras[0].Runs[0].Fmt.Style = 'Bible Reference') and (res.Paras[0].Runs[1].Text = ' - '), 'the reference comes first');
  sdef.Arrange := False;
  d.DefineStyle(sdef);
  Check(RunHelper(d, info, 'insert-verse', 'new', '', '', nil, res), 'run once more');

  { put the paragraphs in a document, save and load, and edit them again }
  d.SetPlainText('before'#10'after');
  d.ReplaceBlock(1, 0, res.Paras);
  Check(d.ParaCount = 4, 'inserted between');
  fn := GetTempFileName + '.odt';
  SaveOdt(d, fn);
  e := TRichDoc.Create;
  LoadOdt(e, fn);
  DeleteFile(fn);
  SourceRange(e, 2, f, l);
  Check((f = 1) and (l = 2), 'the passage is the paragraphs with the same source');
  Check(RunHelper(e, info, 'insert-verse', 'edit', '', e.ParaSource(1), nil, res) and (Pos('Edited 1:1', res.Paras[0].Source) > 0), 'edit mode hands the stored data back');
  e.Free;

  Check(not RunHelper(d, info, 'fail', 'new', '', '', nil, res) and (res.Error = 'module not found'), 'a failing helper reports its message');
  Check(RunHelper(d, info, 'cancel', 'new', '', '', nil, res) and res.Cancelled, 'cancel is not an error');

  cmds := TStringList.Create;
  keys := TStringList.Create;
  fn := GetTempFileName;
  cmds.Add(cmd);
  keys.Add('Ctrl+Alt+V|Fake Verses/insert-verse');
  WriteHelperConfig(fn, cmds, keys);
  cmds.Clear;
  keys.Clear;
  ReadHelperConfig(fn, cmds, keys);
  DeleteFile(fn);
  Check((cmds.Count = 1) and (cmds[0] = cmd) and (keys.Count = 1) and (keys[0] = 'Ctrl+Alt+V|Fake Verses/insert-verse'), 'the helpers file round trip');
  cmds.Free;
  keys.Free;
  d.Free;
  if fails = 0 then WriteLn('all helper tests passed') else Halt(1);
end.
