unit uRecovery;
{$mode objfpc}{$H+}
{ Recovery copies: while a document has unsaved changes a copy of it is kept in the settings folder (ODT, plus a small text
  file with the name it was opened from), so that after a crash or a power cut it can be offered again. The files are named
  <process id>-<number>: those of a program that is still running are not touched by another one; those of a process that is
  gone are what is left of a crash. A normal exit removes its own. }

interface

uses
  Classes, SysUtils, uRich, uOdt;

type
  TRecovered = record
    FileName: string;        { the ODT copy }
    Original: string;        { the file it was opened from, '' = it was never saved }
  end;
  TRecoveredArray = array of TRecovered;

var
  RecoveryRoot: string = '';       { the folder; '' = "recovery" in the settings folder }

function RecoveryDir: string;
{ writes (or rewrites) the copy of one document; False if it could not be written }
function RecoveryWrite(Doc: TRichDoc; Id: Integer; const Original: string): Boolean;
procedure RecoveryRemove(Id: Integer);
procedure RecoveryRemoveAll;                       { the copies of this process }
{ copies left by processes that are gone }
function RecoveryLeft: TRecoveredArray;
{ deletes a copy found by RecoveryLeft }
procedure RecoveryDelete(const R: TRecovered);

implementation

{$IFDEF WINDOWS}
uses Windows;
{$ENDIF}

function RecoveryDir: string;
begin
  if RecoveryRoot <> '' then Result := IncludeTrailingPathDelimiter(RecoveryRoot)
  else Result := GetAppConfigDir(False) + 'recovery' + DirectorySeparator;
end;

function Base(Pid, Id: Integer): string;
begin
  Result := RecoveryDir + IntToStr(Pid) + '-' + IntToStr(Id);
end;

function MyPid: Integer;
begin
  Result := Integer(GetProcessID);
end;

function PidAlive(Pid: Integer): Boolean;
{$IFDEF WINDOWS}
var
  h: THandle;
begin
  h := OpenProcess(PROCESS_QUERY_INFORMATION, False, Pid);
  Result := h <> 0;
  if Result then CloseHandle(h);
end;
{$ELSE}
begin
  Result := SysUtils.DirectoryExists('/proc/' + IntToStr(Pid));
end;
{$ENDIF}

function RecoveryWrite(Doc: TRichDoc; Id: Integer; const Original: string): Boolean;
var
  b: string;
  sl: TStringList;
begin
  Result := False;
  try
    if not SysUtils.ForceDirectories(RecoveryDir) then Exit;
    b := Base(MyPid, Id);
    { written under another name first, so that a crash in the middle leaves the older copy }
    SaveOdt(Doc, b + '.tmp');
    sl := TStringList.Create;
    try
      sl.Text := Original;
      sl.SaveToFile(b + '.txt');
    finally
      sl.Free;
    end;
    SysUtils.DeleteFile(b + '.odt');
    Result := SysUtils.RenameFile(b + '.tmp', b + '.odt');
  except
    Result := False;
  end;
end;

procedure RecoveryRemove(Id: Integer);
var
  b: string;
begin
  b := Base(MyPid, Id);
  SysUtils.DeleteFile(b + '.odt');
  SysUtils.DeleteFile(b + '.txt');
  SysUtils.DeleteFile(b + '.tmp');
end;

procedure RecoveryRemoveAll;
var
  sr: TSearchRec;
  prefix: string;
  names: TStringList;
  i: Integer;
begin
  prefix := IntToStr(MyPid) + '-';
  names := TStringList.Create;
  try
    if SysUtils.FindFirst(RecoveryDir + prefix + '*', faAnyFile, sr) = 0 then
    begin
      repeat
        names.Add(RecoveryDir + sr.Name);
      until SysUtils.FindNext(sr) <> 0;
      SysUtils.FindClose(sr);
    end;
    for i := 0 to names.Count - 1 do SysUtils.DeleteFile(names[i]);
  finally
    names.Free;
  end;
end;

function RecoveryLeft: TRecoveredArray;
var
  sr: TSearchRec;
  n, pid, dash: Integer;
  sl: TStringList;
  r: TRecovered;
begin
  Result := nil;
  if SysUtils.FindFirst(RecoveryDir + '*.odt', faAnyFile, sr) = 0 then
  begin
    repeat
      n := Length(sr.Name) - 4;
      dash := Pos('-', sr.Name);
      pid := StrToIntDef(Copy(sr.Name, 1, dash - 1), 0);
      if (dash > 1) and (pid > 0) and (pid <> MyPid) and not PidAlive(pid) then
      begin
        r.FileName := RecoveryDir + sr.Name;
        r.Original := '';
        if SysUtils.FileExists(RecoveryDir + Copy(sr.Name, 1, n) + '.txt') then
        begin
          sl := TStringList.Create;
          try
            sl.LoadFromFile(RecoveryDir + Copy(sr.Name, 1, n) + '.txt');
            if sl.Count > 0 then r.Original := sl[0];
          finally
            sl.Free;
          end;
        end;
        SetLength(Result, Length(Result) + 1);
        Result[High(Result)] := r;
      end;
    until SysUtils.FindNext(sr) <> 0;
    SysUtils.FindClose(sr);
  end;
end;

procedure RecoveryDelete(const R: TRecovered);
begin
  SysUtils.DeleteFile(R.FileName);
  SysUtils.DeleteFile(ChangeFileExt(R.FileName, '.txt'));
  SysUtils.DeleteFile(ChangeFileExt(R.FileName, '.tmp'));
end;

end.
