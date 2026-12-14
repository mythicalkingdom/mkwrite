program recovery_test;
{$mode objfpc}{$H+}
uses {$IFDEF UNIX}cwstring,{$ENDIF} SysUtils, Classes, uRich, uOdt, uRecovery;

var
  fails: Integer = 0;
  d, e: TRichDoc;
  r: TRecoveredArray;
  dir: string;
  pid: Integer;

procedure Check(c: Boolean; const msg: string);
begin
  if not c then begin Inc(fails); WriteLn('FAIL: ', msg); end;
end;

begin
  dir := GetTempFileName(GetTempDir, 'mkr');
  RecoveryRoot := dir;
  d := TRichDoc.Create;
  d.SetPlainText('unsaved words');
  Check(RecoveryWrite(d, 1, '/home/x/letter.odt'), 'a copy is written');
  Check(RecoveryWrite(d, 2, ''), 'and another');
  Check(Length(RecoveryLeft) = 0, 'our own copies are not "left" while we run');
  RecoveryRemove(2);
  Check(not FileExists(IncludeTrailingPathDelimiter(dir) + IntToStr(GetProcessID) + '-2.odt'), 'a copy is removed');
  { what a crashed process leaves: files with the number of a process that is gone }
  pid := 4000000;
  RenameFile(IncludeTrailingPathDelimiter(dir) + IntToStr(GetProcessID) + '-1.odt', IncludeTrailingPathDelimiter(dir) + IntToStr(pid) + '-1.odt');
  RenameFile(IncludeTrailingPathDelimiter(dir) + IntToStr(GetProcessID) + '-1.txt', IncludeTrailingPathDelimiter(dir) + IntToStr(pid) + '-1.txt');
  r := RecoveryLeft;
  Check(Length(r) = 1, 'the crashed copy is found: ' + IntToStr(Length(r)));
  if Length(r) = 1 then
  begin
    Check(r[0].Original = '/home/x/letter.odt', 'with the name it came from: ' + r[0].Original);
    e := TRichDoc.Create;
    LoadOdt(e, r[0].FileName);
    Check(e.PlainText = 'unsaved words', 'and its text: ' + string(UTF8Encode(e.PlainText)));
    e.Free;
    RecoveryDelete(r[0]);
  end;
  Check(Length(RecoveryLeft) = 0, 'deleted');
  RecoveryWrite(d, 5, '');
  RecoveryRemoveAll;
  Check(not FileExists(IncludeTrailingPathDelimiter(dir) + IntToStr(GetProcessID) + '-5.odt'), 'a normal exit removes ours');
  d.Free;
  RemoveDir(dir);
  if fails = 0 then WriteLn('all recovery tests passed') else Halt(1);
end.
