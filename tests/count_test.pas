program count_test;
{$mode objfpc}{$H+}
uses {$IFDEF UNIX}cwstring,{$ENDIF} SysUtils, uCount;

var
  fails: Integer = 0;
  c: TTextCount;

procedure Check(ok: Boolean; const msg: string);
begin
  if not ok then begin Inc(fails); WriteLn('FAIL: ', msg); end;
end;

begin
  c := CountText('');
  Check((c.Words = 0) and (c.Chars = 0) and (c.Paragraphs = 0), 'empty');
  c := CountText('Hello brave  world'#10#10'Second'#9'para.');
  Check(c.Words = 5, 'words: ' + IntToStr(c.Words));
  Check(c.Paragraphs = 2, 'empty paragraphs are not counted: ' + IntToStr(c.Paragraphs));
  Check(c.Chars = Length('Hello brave  world') + Length('Second'#9'para.'), 'characters: ' + IntToStr(c.Chars));
  Check(c.CharsNoSpaces = 5 + 5 + 5 + 6 + 5, 'without spaces: ' + IntToStr(c.CharsNoSpaces));
  if fails = 0 then WriteLn('all count tests passed') else Halt(1);
end.
