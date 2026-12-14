unit uCount;
{$mode objfpc}{$H+}
{ Counting the words, characters and paragraphs of a text, for the Word Count dialog and the status bar. Pictures (ImageChar) are not
  text; paragraph ends are #10. }

interface

type
  TTextCount = record
    Words, Chars, CharsNoSpaces, Paragraphs: Integer;
  end;

function CountText(const T: UnicodeString): TTextCount;

implementation

uses uRich;

function CountText(const T: UnicodeString): TTextCount;
var
  i: Integer;
  inWord, blank: Boolean;
  paraHasText: Boolean;
begin
  Result := Default(TTextCount);
  inWord := False;
  paraHasText := False;
  for i := 1 to Length(T) do
  begin
    if T[i] = #10 then
    begin
      if paraHasText then Inc(Result.Paragraphs);
      paraHasText := False;
      inWord := False;
      Continue;
    end;
    if T[i] = ImageChar then begin inWord := False; Continue; end;
    Inc(Result.Chars);
    blank := (T[i] = ' ') or (T[i] = #9) or (T[i] = #160);
    if blank then inWord := False
    else
    begin
      Inc(Result.CharsNoSpaces);
      paraHasText := True;
      if not inWord then begin inWord := True; Inc(Result.Words); end;
    end;
  end;
  if paraHasText then Inc(Result.Paragraphs);
end;

end.
