unit uSmart;
{$mode objfpc}{$H+}
{ Smart quotes and dashes while typing: a straight quote becomes a curly one that opens or closes depending on what is before
  it, and two hyphens become an em dash. Pure text logic, so it can be tested without the editor. }

interface

const
  LeftSingle = #$2018;
  RightSingle = #$2019;
  LeftDouble = #$201C;
  RightDouble = #$201D;
  EmDash = #$2014;

{ Before: the text of the paragraph before the caret; Typed: the character typed. Returns True when the typing is to be
  replaced: Delete characters before the caret are removed and Insert is typed instead. }
function SmartReplace(const Before: UnicodeString; Typed: WideChar; out Delete: Integer; out Insert: UnicodeString): Boolean;

implementation

function Opens(const Before: UnicodeString): Boolean;
var
  c: WideChar;
begin
  if Before = '' then Exit(True);
  c := Before[Length(Before)];
  Result := (c = ' ') or (c = #9) or (c = #160) or (c = '(') or (c = '[') or (c = '{') or (c = '<') or
    (c = LeftSingle) or (c = LeftDouble) or (c = EmDash) or (c = #$2013);
end;

function SmartReplace(const Before: UnicodeString; Typed: WideChar; out Delete: Integer; out Insert: UnicodeString): Boolean;
begin
  Delete := 0;
  Insert := '';
  Result := True;
  case Typed of
    '''': if Opens(Before) then Insert := LeftSingle else Insert := RightSingle;
    '"': if Opens(Before) then Insert := LeftDouble else Insert := RightDouble;
    '-':
      if (Before <> '') and (Before[Length(Before)] = '-') then begin Delete := 1; Insert := EmDash; end
      else Result := False;
  else
    Result := False;
  end;
end;

end.
