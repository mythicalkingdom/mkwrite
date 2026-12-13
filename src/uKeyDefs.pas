unit uKeyDefs;
{$mode objfpc}{$H+}
{ Key events as the editor sees them, independent of where they come from (terminal escape sequences in
  uKeys, LCL key events in the GUI). Keys have canonical names such as 'C-K', 'A-x', 'F5', 'S-F5',
  'C-PGUP', which the key binding table, the config file and the macro files use. }

interface

type
  TKeyCode = (kcNone, kcChar, kcUp, kcDown, kcLeft, kcRight, kcPgUp, kcPgDn, kcHome, kcEnd,
              kcIns, kcDel, kcEnter, kcEsc, kcBack, kcTab, kcF, kcPasteBegin, kcPasteEnd);
  TMod = (mShift, mCtrl, mAlt);
  TMods = set of TMod;
  TKey = record
    code: TKeyCode;
    mods: TMods;
    ch: string;      { kcChar: the UTF-8 character; with mCtrl: the lower-case letter or symbol }
    n: Integer;      { kcF: the function key number }
  end;

{ Canonical name of a key, e.g. 'C-K', 'A-x', 'S-F5', 'UP', 'ENTER'; '' for none. }
function KeyName(const k: TKey): string;
{ Inverse of KeyName; code = kcNone if the name is not understood. }
function KeyFromName(const nm: string): TKey;
{ Human readable form in QEdit's style: ^K, @F, #F5 ... }
function KeyLabel(const nm: string): string;

implementation

uses SysUtils;

function KeyName(const k: TKey): string;
var
  p, base: string;
begin
  p := '';
  if mCtrl in k.mods then p := p + 'C-';
  if mAlt in k.mods then p := p + 'A-';
  if mShift in k.mods then p := p + 'S-';
  case k.code of
    kcChar: begin
      if k.ch = ' ' then base := 'SPACE' else base := k.ch;
    end;
    kcUp: base := 'UP';
    kcDown: base := 'DOWN';
    kcLeft: base := 'LEFT';
    kcRight: base := 'RIGHT';
    kcPgUp: base := 'PGUP';
    kcPgDn: base := 'PGDN';
    kcHome: base := 'HOME';
    kcEnd: base := 'END';
    kcIns: base := 'INS';
    kcDel: base := 'DEL';
    kcEnter: base := 'ENTER';
    kcEsc: base := 'ESC';
    kcBack: base := 'BS';
    kcTab: base := 'TAB';
    kcF: base := 'F' + IntToStr(k.n);
  else
    Exit('');
  end;
  { Shift on a plain character is already in the character itself }
  if (k.code = kcChar) and (mShift in k.mods) then Delete(p, Length(p) - 1, 2);
  { C-S- order is fixed: C-, A-, S- }
  Result := p + base;
end;

function KeyFromName(const nm: string): TKey;
var
  s, u: string;
  i: Integer;
begin
  Result.code := kcNone; Result.mods := []; Result.ch := ''; Result.n := 0;
  s := nm;
  while (Length(s) > 2) and (s[2] = '-') and (s[1] in ['C', 'A', 'S']) do begin
    case s[1] of
      'C': Include(Result.mods, mCtrl);
      'A': Include(Result.mods, mAlt);
      'S': Include(Result.mods, mShift);
    end;
    Delete(s, 1, 2);
  end;
  u := UpperCase(s);
  if u = 'UP' then Result.code := kcUp
  else if u = 'DOWN' then Result.code := kcDown
  else if u = 'LEFT' then Result.code := kcLeft
  else if u = 'RIGHT' then Result.code := kcRight
  else if u = 'PGUP' then Result.code := kcPgUp
  else if u = 'PGDN' then Result.code := kcPgDn
  else if u = 'HOME' then Result.code := kcHome
  else if u = 'END' then Result.code := kcEnd
  else if u = 'INS' then Result.code := kcIns
  else if u = 'DEL' then Result.code := kcDel
  else if u = 'ENTER' then Result.code := kcEnter
  else if u = 'ESC' then Result.code := kcEsc
  else if u = 'BS' then Result.code := kcBack
  else if u = 'TAB' then Result.code := kcTab
  else if u = 'SPACE' then begin Result.code := kcChar; Result.ch := ' '; end
  else if (Length(u) >= 2) and (u[1] = 'F') and (Length(u) <= 3) then begin
    i := StrToIntDef(Copy(u, 2, 2), 0);
    if i > 0 then begin Result.code := kcF; Result.n := i; end;
  end;
  if (Result.code = kcNone) and (Length(s) > 0) then begin
    Result.code := kcChar;
    Result.ch := s;
  end;
end;

function KeyLabel(const nm: string): string;
var
  k: TKey;
  b: string;
begin
  k := KeyFromName(nm);
  if k.code = kcNone then Exit(nm);
  case k.code of
    kcChar: b := UpperCase(k.ch);
    kcF: b := 'F' + IntToStr(k.n);
    kcEnter: b := 'Enter';
    kcEsc: b := 'Esc';
    kcBack: b := 'Bksp';
    kcTab: b := 'Tab';
    kcUp: b := 'Up';
    kcDown: b := 'Down';
    kcLeft: b := 'Left';
    kcRight: b := 'Right';
    kcPgUp: b := 'PgUp';
    kcPgDn: b := 'PgDn';
    kcHome: b := 'Home';
    kcEnd: b := 'End';
    kcIns: b := 'Ins';
    kcDel: b := 'Del';
  else
    b := nm;
  end;
  if (mCtrl in k.mods) and (k.code = kcChar) then Exit('^' + b);
  Result := '';
  if mCtrl in k.mods then Result := Result + '^';
  if mAlt in k.mods then Result := Result + '@';
  if mShift in k.mods then Result := Result + '#';
  Result := Result + b;
end;

end.
