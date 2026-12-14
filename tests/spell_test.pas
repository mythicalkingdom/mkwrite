program spell_test;
{$mode objfpc}{$H+}
uses {$IFDEF UNIX}cwstring,{$ENDIF} SysUtils, Classes, uSpell;

var
  fails: Integer = 0;
  l, s: TStringList;
  r: TSpellRanges;
  w: UnicodeString;

procedure Check(c: Boolean; const msg: string);
begin
  if not c then begin Inc(fails); WriteLn('FAIL: ', msg); end;
end;

begin
  if not SpellAvailable then begin WriteLn('Hunspell is not installed: spell tests skipped'); Exit; end;
  l := TStringList.Create;
  ListDictionaries(l);
  if l.Count = 0 then begin WriteLn('no dictionary installed: spell tests skipped'); Exit; end;
  Check(SpellLoad(SpellDefaultLanguage('en_US')), 'a dictionary loads');
  Check(SpellOk('hello') and SpellOk('Hello') and SpellOk('don''t'), 'words are right');
  Check(not SpellOk('helo') and not SpellOk('speling'), 'mistakes are found');
  s := TStringList.Create;
  SpellSuggest('speling', 5, s);
  Check(s.IndexOf('spelling') >= 0, 'suggestion: ' + s.CommaText);
  w := 'This is a speling mistake, NASA, abc123, http://exmple.org/x and don''t, wrongg.';
  SpellRanges(w, r);
  Check(Length(r) = 2, 'two mistakes: ' + IntToStr(Length(r)));
  if Length(r) = 2 then
    Check((Copy(w, r[0].First, r[0].Last - r[0].First + 1) = 'speling') and (Copy(w, r[1].First, r[1].Last - r[1].First + 1) = 'wrongg'), 'where they are');
  SpellSetPersonalFile(GetTempFileName(GetTempDir, 'mkd'));
  SpellAdd('speling');
  Check(SpellOk('speling'), 'an added word is right');
  s.Free;
  l.Free;
  if fails = 0 then WriteLn('all spelling tests passed') else Halt(1);
end.
