unit uSpellPack;
{$mode objfpc}{$H+}
{ The spell checking pack for Windows (mkwrite-spell-win64.zip from the releases page): Hunspell and the English dictionary.
  It is fetched by the program itself and unzipped into the folder of the user's settings (SpellPackDir), where uSpell
  looks for it, so no administrator is needed and the program folder is left alone. }

interface

uses
  Classes, SysUtils;

const
  SpellPackUrl = 'https://github.com/mythicalkingdom/mkwrite/releases/latest/download/mkwrite-spell-win64.zip';

{ where the pack is unzipped: the library is in it, and the dictionaries in dict }
function SpellPackDir: string;
{ unzip ZipFile into Dest (SpellPackDir if empty); '' when it worked, else what was wrong }
function SpellPackInstall(const ZipFile: string; const Dest: string = ''): string;
{ fetch the pack from the releases page into File (Windows only); '' when it worked, else what was wrong }
function SpellPackDownload(const AFile: string): string;

implementation

uses
  Zipper {$IFDEF WINDOWS}, Windows{$ENDIF};

function SpellPackDir: string;
begin
  Result := GetAppConfigDir(False) + 'spell' + DirectorySeparator;
end;

function SpellPackInstall(const ZipFile: string; const Dest: string): string;
var
  uz: TUnZipper;
  dir: string;
  sr: TSearchRec;
  haveLib, haveDic: Boolean;
begin
  Result := '';
  dir := Dest;
  if dir = '' then dir := SpellPackDir;
  dir := IncludeTrailingPathDelimiter(dir);
  if not FileExists(ZipFile) then Exit('The downloaded file is missing.');
  if not ForceDirectories(dir) then Exit('The folder ' + dir + ' could not be made.');
  uz := TUnZipper.Create;
  try
    try
      uz.FileName := ZipFile;
      uz.OutputPath := dir;
      uz.UnZipAllFiles;
    except
      on E: Exception do Exit('The file could not be unzipped: ' + E.Message);
    end;
  finally
    uz.Free;
  end;
  { what a good pack has: the library and a dictionary }
  haveLib := FileExists(dir + 'libhunspell-1.7-0.dll') or FileExists(dir + 'libhunspell.dll') or FileExists(dir + 'hunspell.dll');
  haveDic := False;
  if SysUtils.FindFirst(dir + 'dict' + DirectorySeparator + '*.dic', faAnyFile, sr) = 0 then
  begin
    haveDic := True;
    SysUtils.FindClose(sr);
  end;
  if not (haveLib and haveDic) then Result := 'The file does not look like the spell checking pack.';
end;

{$IFDEF WINDOWS}
function URLDownloadToFileW(Caller: Pointer; URL, FileName: PWideChar; Reserved: DWORD; Callback: Pointer): LongInt; stdcall; external 'urlmon.dll' name 'URLDownloadToFileW';

function SpellPackDownload(const AFile: string): string;
var
  r: LongInt;
begin
  Result := '';
  SysUtils.DeleteFile(AFile);
  r := URLDownloadToFileW(nil, PWideChar(UnicodeString(SpellPackUrl)), PWideChar(UnicodeString(AFile)), 0, nil);
  if (r <> 0) or not FileExists(AFile) then Result := 'The download did not work (error ' + IntToHex(r, 8) + '). Is the computer online?';
end;
{$ELSE}
function SpellPackDownload(const AFile: string): string;
begin
  Result := 'Downloading is only done on Windows.';
end;
{$ENDIF}

end.
