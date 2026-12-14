program smart_test;
{$mode objfpc}{$H+}
uses {$IFDEF UNIX}cwstring,{$ENDIF} SysUtils, uSmart;

var
  fails: Integer = 0;

procedure Check(ok: Boolean; const msg: string);
begin
  if not ok then begin Inc(fails); WriteLn('FAIL: ', msg); end;
end;

function R(const Before: UnicodeString; c: WideChar): UnicodeString;
var
  d: Integer;
  s: UnicodeString;
begin
  if SmartReplace(Before, c, d, s) then Result := IntToStr(d) + ':' + s else Result := '=';
end;

begin
  Check(R('', '"') = '0:' + LeftDouble, 'a quote at the start opens');
  Check(R('He said ', '"') = '0:' + LeftDouble, 'after a space opens');
  Check(R('He said "hi', '"') = '0:' + RightDouble, 'after a letter closes');
  Check(R('hi.', '"') = '0:' + RightDouble, 'after a full stop closes');
  Check(R('(', '"') = '0:' + LeftDouble, 'after a bracket opens');
  Check(R('don', '''') = '0:' + RightSingle, 'an apostrophe is a right single quote');
  Check(R('say ', '''') = '0:' + LeftSingle, 'a single quote after a space opens');
  Check(R('x' + LeftDouble, '''') = '0:' + LeftSingle, 'nested quote opens');
  Check(R('a-', '-') = '1:' + EmDash, 'two hyphens make an em dash');
  Check(R('a', '-') = '=', 'one hyphen stays');
  Check(R('a', 'b') = '=', 'other letters are not touched');
  Check(R('a ' + EmDash, '"') = '0:' + LeftDouble, 'a quote after a dash opens');
  if fails = 0 then WriteLn('all smart typing tests passed') else Halt(1);
end.
