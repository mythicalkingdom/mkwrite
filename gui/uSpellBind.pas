unit uSpellBind;
{$mode objfpc}{$H+}
{ Gives the rich text view (mkgui's uRichView) the spell checker of this program (uSpell, Hunspell). }

interface

implementation

uses
  Classes, uSpell, uViewSpell;

procedure Ranges(const Text: UnicodeString; out R: TViewSpellRanges);
var
  a: TSpellRanges;
  i: Integer;
begin
  SpellRanges(Text, a);
  SetLength(R, Length(a));
  for i := 0 to High(a) do begin R[i].First := a[i].First; R[i].Last := a[i].Last; end;
end;

function Language: string;
begin
  Result := SpellLanguage;
end;

initialization
  ViewSpellLanguage := @Language;
  ViewSpellRanges := @Ranges;
  ViewSpellSuggest := @SpellSuggest;
  ViewSpellAdd := @SpellAdd;
  ViewSpellIgnore := @SpellIgnore;
end.
