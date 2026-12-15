program spellpack_test;
{$mode objfpc}{$H+}
uses {$IFDEF UNIX}cwstring,{$ENDIF} SysUtils, Classes, Zipper, uSpellPack;

var
  fails: Integer = 0;

procedure Check(c: Boolean; const msg: string);
begin
  if not c then begin Inc(fails); WriteLn('FAIL: ', msg); end;
end;

procedure PutFile(const Name, Content: string);
var
  fs: TFileStream;
begin
  ForceDirectories(ExtractFilePath(Name));
  fs := TFileStream.Create(Name, fmCreate);
  try
    if Content <> '' then fs.WriteBuffer(Content[1], Length(Content));
  finally
    fs.Free;
  end;
end;

{ a zip with the given files (name in the zip = relative name) }
procedure MakeZip(const Zip, Src: string; const Names: array of string);
var
  z: TZipper;
  i: Integer;
begin
  z := TZipper.Create;
  try
    z.FileName := Zip;
    for i := 0 to High(Names) do z.Entries.AddFileEntry(Src + Names[i], Names[i]);
    z.ZipAllFiles;
  finally
    z.Free;
  end;
end;

procedure RemoveTree(const Dir: string);
var
  sr: TSearchRec;
begin
  if FindFirst(Dir + '*', faAnyFile, sr) = 0 then
  begin
    repeat
      if (sr.Name = '.') or (sr.Name = '..') then Continue;
      if (sr.Attr and faDirectory) <> 0 then RemoveTree(Dir + sr.Name + DirectorySeparator) else DeleteFile(Dir + sr.Name);
    until FindNext(sr) <> 0;
    FindClose(sr);
  end;
  RemoveDir(Dir);
end;

var
  root, src, dest, tmpName: string;
begin
  tmpName := GetTempFileName(GetTempDir, 'mkp');
  DeleteFile(tmpName);
  root := IncludeTrailingPathDelimiter(tmpName);
  src := root + 'src' + DirectorySeparator;
  dest := root + 'out' + DirectorySeparator;
  PutFile(src + 'libhunspell-1.7-0.dll', 'dll');
  PutFile(src + 'dict' + DirectorySeparator + 'en_US.dic', '1'#10'word'#10);
  PutFile(src + 'dict' + DirectorySeparator + 'en_US.aff', 'SET UTF-8'#10);
  PutFile(src + 'other.txt', 'x');
  MakeZip(root + 'good.zip', src, ['libhunspell-1.7-0.dll', 'dict/en_US.dic', 'dict/en_US.aff']);
  Check(SpellPackInstall(root + 'good.zip', dest) = '', 'a good pack is installed');
  Check(FileExists(dest + 'libhunspell-1.7-0.dll') and FileExists(dest + 'dict' + DirectorySeparator + 'en_US.dic'), 'its files are in the folder');
  MakeZip(root + 'bad.zip', src, ['other.txt']);
  Check(SpellPackInstall(root + 'bad.zip', root + 'bad' + DirectorySeparator) <> '', 'a zip that is not the pack is refused');
  Check(SpellPackInstall(root + 'missing.zip', dest) <> '', 'a missing file is refused');
  PutFile(root + 'broken.zip', 'this is not a zip file');
  Check(SpellPackInstall(root + 'broken.zip', root + 'br' + DirectorySeparator) <> '', 'a broken file is refused');
  Check(Pos('spell', SpellPackDir) > 0, 'the pack has a folder of its own');
  RemoveTree(root);
  if fails = 0 then WriteLn('all spell pack tests passed') else begin WriteLn(fails, ' failed'); Halt(1); end;
end.
