unit uKeyMap;
{$mode objfpc}{$H+}
{ LCL key events -> the editor's key names (uKeyDefs). Plain printable keys are not handled here: the
  widget gets them as UTF-8 text from OnUTF8KeyPress, which copes with every keyboard layout. }

interface

uses
  Classes, SysUtils, LCLType, uKeyDefs;

{ True if the key is one the editor wants: a special key, or a letter / symbol with Ctrl or Alt }
function KeyFromLCL(Key: Word; Shift: TShiftState; out K: TKey): Boolean;

implementation

function SymbolFor(Key: Word; Shifted: Boolean; out Ch: String): Boolean;
begin
  Result := True;
  case Key of
    VK_OEM_MINUS: if Shifted then Ch := '_' else Ch := '-';
    VK_OEM_PLUS: if Shifted then Ch := '+' else Ch := '=';
    VK_OEM_COMMA: if Shifted then Ch := '<' else Ch := ',';
    VK_OEM_PERIOD: if Shifted then Ch := '>' else Ch := '.';
    VK_OEM_2: if Shifted then Ch := '?' else Ch := '/';
    VK_OEM_1: if Shifted then Ch := ':' else Ch := ';';
    VK_OEM_7: if Shifted then Ch := '"' else Ch := '''';
    VK_OEM_4: if Shifted then Ch := '{' else Ch := '[';
    VK_OEM_6: if Shifted then Ch := '}' else Ch := ']';
    VK_OEM_5: if Shifted then Ch := '|' else Ch := '\';
    VK_OEM_3: if Shifted then Ch := '~' else Ch := '`';
    VK_1: if Shifted then Ch := '!' else Ch := '1';
    VK_2: if Shifted then Ch := '@' else Ch := '2';
    VK_3: if Shifted then Ch := '#' else Ch := '3';
    VK_4: if Shifted then Ch := '$' else Ch := '4';
    VK_5: if Shifted then Ch := '%' else Ch := '5';
    VK_6: if Shifted then Ch := '^' else Ch := '6';
    VK_7: if Shifted then Ch := '&' else Ch := '7';
    VK_8: if Shifted then Ch := '*' else Ch := '8';
    VK_9: if Shifted then Ch := '(' else Ch := '9';
    VK_0: if Shifted then Ch := ')' else Ch := '0';
    VK_SPACE: Ch := ' ';
  else
    Result := False;
  end;
end;

function KeyFromLCL(Key: Word; Shift: TShiftState; out K: TKey): Boolean;
var
  Ch: String;
begin
  Result := False;
  K.code := kcNone; K.mods := []; K.ch := ''; K.n := 0;
  if ssShift in Shift then Include(K.mods, mShift);
  if ssCtrl in Shift then Include(K.mods, mCtrl);
  if ssAlt in Shift then Include(K.mods, mAlt);
  { AltGr composes characters: leave those to the text input }
  if ssAltGr in Shift then Exit;
  case Key of
    VK_UP: K.code := kcUp;
    VK_DOWN: K.code := kcDown;
    VK_LEFT: K.code := kcLeft;
    VK_RIGHT: K.code := kcRight;
    VK_PRIOR: K.code := kcPgUp;
    VK_NEXT: K.code := kcPgDn;
    VK_HOME: K.code := kcHome;
    VK_END: K.code := kcEnd;
    VK_INSERT: K.code := kcIns;
    VK_DELETE: K.code := kcDel;
    VK_RETURN: K.code := kcEnter;
    VK_ESCAPE: K.code := kcEsc;
    VK_BACK: K.code := kcBack;
    VK_TAB: K.code := kcTab;
    VK_F1..VK_F12: begin K.code := kcF; K.n := Key - VK_F1 + 1; end;
    VK_A..VK_Z: begin
      if not ((ssCtrl in Shift) or (ssAlt in Shift)) then Exit;
      K.code := kcChar;
      K.ch := LowerCase(Chr(Key));
      K.mods := K.mods - [mShift];
    end;
    { the grey keypad keys are keys of their own (QEdit's Copy, Cut, Paste): KP+ KP- KP* KP/. Without a command
      they type their character. }
    VK_ADD: begin K.code := kcChar; K.ch := 'KP+'; K.mods := K.mods - [mShift]; end;
    VK_SUBTRACT: begin K.code := kcChar; K.ch := 'KP-'; K.mods := K.mods - [mShift]; end;
    VK_MULTIPLY: begin K.code := kcChar; K.ch := 'KP*'; K.mods := K.mods - [mShift]; end;
    VK_DIVIDE: begin K.code := kcChar; K.ch := 'KP/'; K.mods := K.mods - [mShift]; end;
  else
    { digits and symbols only count with Ctrl or Alt held }
    if not ((ssCtrl in Shift) or (ssAlt in Shift)) then Exit;
    if not SymbolFor(Key, ssShift in Shift, Ch) then Exit;
    K.code := kcChar;
    K.ch := Ch;
    { QEdit's Ctrl-minus (a terminal's ^_) }
    if (Key = VK_OEM_MINUS) and (ssCtrl in Shift) then K.ch := '_';
    K.mods := K.mods - [mShift];
  end;
  Result := K.code <> kcNone;
end;

end.
