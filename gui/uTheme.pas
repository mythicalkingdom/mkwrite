unit uTheme;
{$mode objfpc}{$H+}
{ colors, the screen scale and the flat button style shared by the main window and the dialogs }

interface

uses
  Classes, SysUtils, Graphics, Forms, Math, BGRABitmapTypes, BCButton, BCTypes;

type
  TTheme = record
    Bg, Panel, Text, Muted, Accent, AccentSoft, Line, Hover: TColor;
    Sel, Find, CurLine, GutterText, Eof, Caret, Warn: TColor;
    SansName, MonoName: String;
  end;

const
  { the names of the colors a user can change (gui.light.NAME / gui.dark.NAME in the config file) }
  ThemeColorNames: array[0..11] of String = (
    'background', 'panel', 'text', 'muted', 'accent', 'accentsoft', 'line', 'hover', 'selection', 'found',
    'currentline', 'gutter');

var
  Sc: Double = 1.0;          { screen scale: PixelsPerInch / 96 (HiDPI) }

function S_(N: Integer): Integer;          { a size in 96 dpi pixels, scaled to this screen }
function Pix(C: TColor): TBGRAPixel;
function LightTheme: TTheme;
function DarkTheme: TTheme;
function ThemeColorGet(const Th: TTheme; Idx: Integer): TColor;
procedure ThemeColorSet(var Th: TTheme; Idx: Integer; C: TColor);
function ColorToHex(C: TColor): String;
function HexToColor(const S: String; Def: TColor): TColor;
procedure StyleBtn(B: TBCButton; const Th: TTheme; Accent: Boolean);

implementation

function S_(N: Integer): Integer;
begin
  Result := Round(N * Sc);
end;

function Pix(C: TColor): TBGRAPixel;
begin
  Result := ColorToBGRA(ColorToRGB(C));
end;

function LightTheme: TTheme;
begin
  Result.Bg := RGBToColor($FD, $FC, $F9);
  Result.Panel := RGBToColor($F3, $F1, $EC);
  Result.Text := RGBToColor($26, $26, $2B);
  Result.Muted := RGBToColor($8B, $87, $7E);
  Result.Accent := RGBToColor($3B, $5B, $C9);
  Result.AccentSoft := RGBToColor($E3, $E9, $FB);
  Result.Line := RGBToColor($E4, $E0, $D8);
  Result.Hover := RGBToColor($EA, $E7, $E0);
  Result.Sel := RGBToColor($C9, $D8, $FA);
  Result.Find := RGBToColor($FF, $E8, $8A);
  Result.CurLine := RGBToColor($F6, $F4, $EE);
  Result.GutterText := RGBToColor($B0, $AB, $A0);
  Result.Eof := RGBToColor($B0, $AB, $A0);
  Result.Caret := RGBToColor($26, $26, $2B);
  Result.Warn := RGBToColor($B0, $2A, $2A);
  Result.SansName := 'sans';
  Result.MonoName := 'monospace';
end;

function DarkTheme: TTheme;
begin
  Result.Bg := RGBToColor($1B, $1C, $20);
  Result.Panel := RGBToColor($23, $24, $29);
  Result.Text := RGBToColor($DC, $DA, $D3);
  Result.Muted := RGBToColor($86, $85, $80);
  Result.Accent := RGBToColor($8C, $A8, $FF);
  Result.AccentSoft := RGBToColor($2C, $34, $52);
  Result.Line := RGBToColor($33, $34, $3A);
  Result.Hover := RGBToColor($2C, $2D, $33);
  Result.Sel := RGBToColor($34, $42, $6E);
  Result.Find := RGBToColor($6B, $5A, $10);
  Result.CurLine := RGBToColor($21, $22, $27);
  Result.GutterText := RGBToColor($5C, $5B, $57);
  Result.Eof := RGBToColor($5C, $5B, $57);
  Result.Caret := RGBToColor($DC, $DA, $D3);
  Result.Warn := RGBToColor($FF, $8A, $80);
  Result.SansName := 'sans';
  Result.MonoName := 'monospace';
end;

function ThemeColorGet(const Th: TTheme; Idx: Integer): TColor;
begin
  case Idx of
    0: Result := Th.Bg;
    1: Result := Th.Panel;
    2: Result := Th.Text;
    3: Result := Th.Muted;
    4: Result := Th.Accent;
    5: Result := Th.AccentSoft;
    6: Result := Th.Line;
    7: Result := Th.Hover;
    8: Result := Th.Sel;
    9: Result := Th.Find;
    10: Result := Th.CurLine;
    11: Result := Th.GutterText;
  else
    Result := clBlack;
  end;
end;

procedure ThemeColorSet(var Th: TTheme; Idx: Integer; C: TColor);
begin
  case Idx of
    0: Th.Bg := C;
    1: Th.Panel := C;
    2: begin Th.Text := C; Th.Caret := C; end;
    3: Th.Muted := C;
    4: Th.Accent := C;
    5: Th.AccentSoft := C;
    6: Th.Line := C;
    7: Th.Hover := C;
    8: Th.Sel := C;
    9: Th.Find := C;
    10: Th.CurLine := C;
    11: begin Th.GutterText := C; Th.Eof := C; end;
  end;
end;

function ColorToHex(C: TColor): String;
var
  R: LongInt;
begin
  R := ColorToRGB(C);
  Result := '#' + IntToHex(Red(R), 2) + IntToHex(Green(R), 2) + IntToHex(Blue(R), 2);
end;

function HexToColor(const S: String; Def: TColor): TColor;
var
  V: LongInt;
begin
  Result := Def;
  if (Length(S) = 7) and (S[1] = '#') then
    begin
    V := StrToIntDef('$' + Copy(S, 2, 6), -1);
    if V >= 0 then Result := RGBToColor((V shr 16) and $FF, (V shr 8) and $FF, V and $FF);
    end;
end;

procedure StyleBtn(B: TBCButton; const Th: TTheme; Accent: Boolean);
begin
  B.Rounding.RoundX := S_(10);
  B.Rounding.RoundY := S_(10);
  B.StateNormal.Border.Style := bboNone;
  B.StateHover.Border.Style := bboNone;
  B.StateClicked.Border.Style := bboNone;
  B.StateNormal.Background.Style := bbsColor;
  B.StateHover.Background.Style := bbsColor;
  B.StateClicked.Background.Style := bbsColor;
  if Accent then B.StateNormal.Background.Color := Th.AccentSoft else B.StateNormal.Background.Color := Th.Panel;
  B.StateHover.Background.Color := Th.Hover;
  B.StateClicked.Background.Color := Th.Line;
  B.StateNormal.FontEx.Color := Th.Text;
  B.StateHover.FontEx.Color := Th.Text;
  B.StateClicked.FontEx.Color := Th.Text;
  B.StateNormal.FontEx.Name := Th.SansName;
  B.StateHover.FontEx.Name := Th.SansName;
  B.StateClicked.FontEx.Name := Th.SansName;
  B.StateNormal.FontEx.Shadow := False;
  B.StateHover.FontEx.Shadow := False;
  B.StateClicked.FontEx.Shadow := False;
  B.StateNormal.FontEx.Height := S_(15);
  B.StateHover.FontEx.Height := S_(15);
  B.StateClicked.FontEx.Height := S_(15);
  B.Invalidate;
end;

end.
