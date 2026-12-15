unit uSpell;
{$mode objfpc}{$H+}
{ Spell checking with Hunspell, loaded when the program starts if the library is there (libhunspell on Linux,
  libhunspell.dll or hunspell.dll next to the program on Windows) so that nothing is needed to run without it: then
  SpellAvailable is False and nothing is checked. The dictionaries are Hunspell's own .dic and .aff files, looked for in
  the system folders (/usr/share/hunspell, /usr/share/myspell, ...) and in a "dict" folder next to the program.
  Words you add are kept in a file of their own, one word to a line. }

interface

uses
  Classes, SysUtils, dynlibs, uSpellPack;

type
  TSpellRange = record
    First, Last: Integer;      { 1-based offsets in the text: the word is First..Last }
  end;
  TSpellRanges = array of TSpellRange;

function SpellAvailable: Boolean;                 { the library was found }
{ look for the library again (after the pack was installed) }
procedure SpellRetry;
procedure ListDictionaries(Langs: TStrings);      { the names of the dictionaries that are installed: en_US, de_DE, ... }
function SpellLoad(const ALang: string): Boolean;  { False: no such dictionary }
function SpellLanguage: string;                   { the dictionary in use, '' = none }
{ the language to start with: Wanted if it is installed, else the one of the LANG variable, else English, else the first }
function SpellDefaultLanguage(const Wanted: string): string;
procedure SpellSetPersonalFile(const FileName: string);

function SpellOk(const Word: UnicodeString): Boolean;
procedure SpellSuggest(const Word: UnicodeString; Max: Integer; Items: TStrings);   { UTF-8 }
procedure SpellAdd(const Word: UnicodeString);         { to the personal dictionary }
procedure SpellIgnore(const Word: UnicodeString);      { until the program ends }
{ the misspelled words of a text; the words of numbers, addresses, CAPITALS and one letters are not checked }
procedure SpellRanges(const Text: UnicodeString; out R: TSpellRanges);

implementation

{$IFDEF WINDOWS}
function SetDllDirectoryW(Path: PWideChar): LongBool; stdcall; external 'kernel32' name 'SetDllDirectoryW';
{$ENDIF}

type
  THunCreate = function(Aff, Dic: PChar): Pointer; cdecl;
  THunDestroy = procedure(H: Pointer); cdecl;
  THunSpell = function(H: Pointer; Word: PChar): Integer; cdecl;
  THunSuggest = function(H: Pointer; var List: PPChar; Word: PChar): Integer; cdecl;
  THunFree = procedure(H: Pointer; var List: PPChar; N: Integer); cdecl;
  THunAdd = function(H: Pointer; Word: PChar): Integer; cdecl;

var
  Lib: TLibHandle = NilHandle;
  hCreate: THunCreate;
  hDestroy: THunDestroy;
  hSpell: THunSpell;
  hSuggest: THunSuggest;
  hFree: THunFree;
  hAdd: THunAdd;
  Engine: Pointer = nil;
  Lang: string = '';
  Known: TStringList;         { words already asked: the answer is in Objects (1 = right) }
  Personal: string = '';
  Tried: Boolean = False;

procedure LoadLib;
const
  {$IFDEF WINDOWS}
  Names: array[0..2] of string = ('libhunspell.dll', 'hunspell.dll', 'libhunspell-1.7-0.dll');
  {$ELSE}
  Names: array[0..4] of string = ('libhunspell-1.7.so.0', 'libhunspell-1.6.so.0', 'libhunspell-1.7.so', 'libhunspell.so.1', 'libhunspell.so');
  {$ENDIF}
var
  i: Integer;
begin
  if Tried then Exit;
  Tried := True;
  for i := 0 to High(Names) do
  begin
    Lib := LoadLibrary(ExtractFilePath(ParamStr(0)) + Names[i]);
    {$IFDEF WINDOWS}
    { the pack of one user (uSpellPack): the libraries it needs are looked for beside it }
    if Lib = NilHandle then
    begin
      SetDllDirectoryW(PWideChar(UnicodeString(SpellPackDir)));
      Lib := LoadLibrary(SpellPackDir + Names[i]);
    end;
    {$ENDIF}
    if Lib = NilHandle then Lib := LoadLibrary(Names[i]);
    if Lib <> NilHandle then Break;
  end;
  if Lib = NilHandle then Exit;
  Pointer(hCreate) := GetProcedureAddress(Lib, 'Hunspell_create');
  Pointer(hDestroy) := GetProcedureAddress(Lib, 'Hunspell_destroy');
  Pointer(hSpell) := GetProcedureAddress(Lib, 'Hunspell_spell');
  Pointer(hSuggest) := GetProcedureAddress(Lib, 'Hunspell_suggest');
  Pointer(hFree) := GetProcedureAddress(Lib, 'Hunspell_free_list');
  Pointer(hAdd) := GetProcedureAddress(Lib, 'Hunspell_add');
  if not (Assigned(hCreate) and Assigned(hDestroy) and Assigned(hSpell) and Assigned(hSuggest) and Assigned(hFree) and Assigned(hAdd)) then
  begin
    UnloadLibrary(Lib);
    Lib := NilHandle;
  end;
end;

procedure SpellRetry;
begin
  if Lib = NilHandle then Tried := False;
end;

function SpellAvailable: Boolean;
begin
  LoadLib;
  Result := Lib <> NilHandle;
end;

function DictDirs: TStringList;
begin
  Result := TStringList.Create;
  Result.Add(ExtractFilePath(ParamStr(0)) + 'dict');
  Result.Add(ExtractFilePath(ParamStr(0)) + 'dict' + DirectorySeparator + 'hunspell');
  Result.Add(GetAppConfigDir(False) + 'dict');          { dictionaries of one user, no administrator needed }
  Result.Add(SpellPackDir + 'dict');                     { the pack that the program fetched itself }
  {$IFNDEF WINDOWS}
  Result.Add('/usr/share/hunspell');
  Result.Add('/usr/share/myspell');
  Result.Add('/usr/share/myspell/dicts');
  Result.Add('/usr/local/share/hunspell');
  {$ENDIF}
end;

function FindDic(const L: string; out Aff, Dic: string): Boolean;
var
  d: TStringList;
  i: Integer;
begin
  Result := False;
  d := DictDirs;
  try
    for i := 0 to d.Count - 1 do
    begin
      Dic := IncludeTrailingPathDelimiter(d[i]) + L + '.dic';
      Aff := IncludeTrailingPathDelimiter(d[i]) + L + '.aff';
      if FileExists(Dic) and FileExists(Aff) then Exit(True);
    end;
  finally
    d.Free;
  end;
end;

procedure ListDictionaries(Langs: TStrings);
var
  d: TStringList;
  i: Integer;
  sr: TSearchRec;
  n: string;
  aff, dic: string;
begin
  Langs.Clear;
  d := DictDirs;
  try
    for i := 0 to d.Count - 1 do
      if FindFirst(IncludeTrailingPathDelimiter(d[i]) + '*.dic', faAnyFile, sr) = 0 then
      begin
        repeat
          n := ChangeFileExt(sr.Name, '');
          if (Langs.IndexOf(n) < 0) and FindDic(n, aff, dic) then Langs.Add(n);
        until FindNext(sr) <> 0;
        FindClose(sr);
      end;
  finally
    d.Free;
  end;
  TStringList(Langs).Sort;
end;

function SpellDefaultLanguage(const Wanted: string): string;
var
  l: TStringList;
  e, s: string;
  i: Integer;
begin
  Result := '';
  l := TStringList.Create;
  try
    ListDictionaries(l);
    if l.Count = 0 then Exit;
    if (Wanted <> '') and (l.IndexOf(Wanted) >= 0) then Exit(Wanted);
    e := GetEnvironmentVariable('LANG');
    if e = '' then e := GetEnvironmentVariable('LC_ALL');
    i := Pos('.', e);
    if i > 0 then e := Copy(e, 1, i - 1);
    if l.IndexOf(e) >= 0 then Exit(e);
    for i := 0 to l.Count - 1 do
    begin
      s := l[i];
      if (Length(e) >= 2) and (Copy(s, 1, 2) = Copy(e, 1, 2)) then Exit(s);
    end;
    if l.IndexOf('en_US') >= 0 then Exit('en_US');
    Result := l[0];
  finally
    l.Free;
  end;
end;

function Utf8Of(const W: UnicodeString): string;
begin
  Result := UTF8Encode(StringReplace(W, #$2019, '''', [rfReplaceAll]));
end;

procedure AddPersonalToEngine;
var
  sl: TStringList;
  i: Integer;
begin
  if (Engine = nil) or (Personal = '') or not FileExists(Personal) then Exit;
  sl := TStringList.Create;
  try
    sl.LoadFromFile(Personal);
    for i := 0 to sl.Count - 1 do
      if Trim(sl[i]) <> '' then hAdd(Engine, PChar(Trim(sl[i])));
  finally
    sl.Free;
  end;
end;

function SpellLoad(const ALang: string): Boolean;
var
  aff, dic: string;
begin
  Result := False;
  if not SpellAvailable then Exit;
  if Engine <> nil then begin hDestroy(Engine); Engine := nil; end;
  Lang := '';
  Known.Clear;
  if not FindDic(ALang, aff, dic) then Exit;
  Engine := hCreate(PChar(aff), PChar(dic));
  if Engine = nil then Exit;
  Lang := ALang;
  AddPersonalToEngine;
  Result := True;
end;

function SpellLanguage: string;
begin
  Result := Lang;
end;

procedure SpellSetPersonalFile(const FileName: string);
begin
  Personal := FileName;
  if Engine <> nil then begin AddPersonalToEngine; Known.Clear; end;
end;

function SpellOk(const Word: UnicodeString): Boolean;
var
  u: string;
  i: Integer;
begin
  if Engine = nil then Exit(True);
  u := Utf8Of(Word);
  i := Known.IndexOf(u);
  if i >= 0 then Exit(Known.Objects[i] <> nil);
  Result := hSpell(Engine, PChar(u)) <> 0;
  if Known.Count > 50000 then Known.Clear;
  Known.AddObject(u, TObject(PtrUInt(Ord(Result))));
end;

procedure SpellSuggest(const Word: UnicodeString; Max: Integer; Items: TStrings);
var
  list: PPChar;
  n, i: Integer;
  u: string;
begin
  Items.Clear;
  if Engine = nil then Exit;
  u := Utf8Of(Word);
  list := nil;
  n := hSuggest(Engine, list, PChar(u));
  for i := 0 to n - 1 do
    if i < Max then Items.Add(string(list[i]));
  if list <> nil then hFree(Engine, list, n);
end;

procedure SpellAdd(const Word: UnicodeString);
var
  sl: TStringList;
  u: string;
begin
  if Engine = nil then Exit;
  u := Utf8Of(Word);
  hAdd(Engine, PChar(u));
  Known.Clear;
  if Personal <> '' then
  begin
    sl := TStringList.Create;
    try
      if FileExists(Personal) then sl.LoadFromFile(Personal);
      if sl.IndexOf(u) < 0 then
      begin
        sl.Add(u);
        ForceDirectories(ExtractFilePath(Personal));
        sl.SaveToFile(Personal);
      end;
    finally
      sl.Free;
    end;
  end;
end;

procedure SpellIgnore(const Word: UnicodeString);
begin
  if Engine = nil then Exit;
  hAdd(Engine, PChar(Utf8Of(Word)));
  Known.Clear;
end;

function IsLetter(c: WideChar): Boolean;
begin
  Result := ((c >= 'a') and (c <= 'z')) or ((c >= 'A') and (c <= 'Z')) or (Ord(c) >= $C0) and (Ord(c) <> $D7) and (Ord(c) <> $F7)
    and not ((Ord(c) >= $2000) and (Ord(c) <= $206F));
end;

procedure SpellRanges(const Text: UnicodeString; out R: TSpellRanges);
var
  i, j, a, b, n: Integer;
  w: UnicodeString;
  digits, caps, skip: Boolean;
  before, after, after2: WideChar;
begin
  R := nil;
  if Engine = nil then Exit;
  n := Length(Text);
  i := 1;
  while i <= n do
  begin
    if not (IsLetter(Text[i]) or ((Text[i] >= '0') and (Text[i] <= '9')) or (Text[i] = '_')) then begin Inc(i); Continue; end;
    j := i;
    digits := False;
    caps := True;
    while (j <= n) and (IsLetter(Text[j]) or ((Text[j] >= '0') and (Text[j] <= '9')) or (Text[j] = '_') or
      (((Text[j] = '''') or (Text[j] = #$2019)) and (j < n) and IsLetter(Text[j + 1]) and (j > i))) do
    begin
      if ((Text[j] >= '0') and (Text[j] <= '9')) or (Text[j] = '_') then digits := True;
      if IsLetter(Text[j]) and (Text[j] <> WideUpperCase(Text[j])[1]) then caps := False;
      Inc(j);
    end;
    a := i;
    b := j - 1;
    i := j;
    w := Copy(Text, a, b - a + 1);
    if digits or (Length(w) < 2) or caps then Continue;
    if a > 1 then before := Text[a - 1] else before := ' ';
    if b < n then after := Text[b + 1] else after := ' ';
    if b + 1 < n then after2 := Text[b + 2] else after2 := ' ';
    skip := (before = '/') or (before = '@') or (before = '\') or (before = '#') or (before = '.') and (a > 2) and IsLetter(Text[a - 2]) or
      (after = '/') or (after = '@') or (after = ':') and (after2 = '/') or (after = '.') and IsLetter(after2);
    if skip then Continue;
    if not SpellOk(w) then
    begin
      SetLength(R, Length(R) + 1);
      R[High(R)].First := a;
      R[High(R)].Last := b;
    end;
  end;
end;

initialization
  Known := TStringList.Create;
  Known.CaseSensitive := True;
finalization
  if Engine <> nil then hDestroy(Engine);
  if Lib <> NilHandle then UnloadLibrary(Lib);
  Known.Free;
end.
