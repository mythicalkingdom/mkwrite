unit uBorderDlg;
{$mode objfpc}{$H+}
{ The Borders and Shading dialog: which sides of a paragraph have a line, the colour of the line, and the background. }

interface

uses
  Classes, SysUtils, Forms, Controls, StdCtrls, Dialogs, BCButton, uRich, uTheme, uFlat;

const
  LineColorNames: array[0..5] of string = ('Black', 'Dark gray', 'Gray', 'Red', 'Blue', 'Green');
  LineColors: array[0..5] of Cardinal = ($000000, $404040, $909090, $C00000, $2040C0, $208040);
  ShadeNames: array[0..6] of string = ('None', 'Light gray', 'Gray', 'Light yellow', 'Light blue', 'Light green', 'Light red');
  ShadeColors: array[0..6] of Cardinal = (0, $F0F0F0, $D8D8D8, $FFF8C8, $DCE8FA, $DDF2DD, $FADCDC);

{ the sides, line colour and background (0 = none) are the suggestion and the answer; False when cancelled }
function BorderDialog(Owner: TComponent; var Sides: TBorderSides; var LineColor, Shade: Cardinal): Boolean;

{ Scope: 0 the cell, 1 its row, 2 its column, 3 the whole table; Shade as for BorderDialog }
function ShadeDialog(Owner: TComponent; var Scope: Integer; var Shade: Cardinal): Boolean;

implementation

function BorderDialog(Owner: TComponent; var Sides: TBorderSides; var LineColor, Shade: Cardinal): Boolean;
var
  f: TForm;
  cs: array[TBorderSide] of TCheckBox;
  cLine, cShade: TFlatCombo;
  s: TBorderSide;
  i, k: Integer;
  names: array[TBorderSide] of string = ('Top', 'Bottom', 'Left', 'Right');
begin
  Result := False;
  f := TForm.CreateNew(Owner);
  try
    f.Scaled := False;
    f.Caption := 'Borders and Shading';
    f.BorderStyle := bsDialog;
    f.Position := poOwnerFormCenter;
    f.ClientWidth := S_(400);
    f.ClientHeight := S_(290);
    ThemeDialog(f);
    FlatLabel(f, 'Lines', S_(20), S_(24), True);
    for s := Low(TBorderSide) to High(TBorderSide) do
    begin
      cs[s] := TCheckBox.Create(f);
      cs[s].Parent := f;
      cs[s].Caption := names[s];
      cs[s].Font.Height := -S_(15);
      cs[s].Checked := s in Sides;
      cs[s].SetBounds(S_(110) + (Ord(s) mod 2) * S_(120), S_(22) + (Ord(s) div 2) * S_(30), S_(110), S_(24));
    end;
    FlatLabel(f, 'Line color', S_(20), S_(104));
    cLine := TFlatCombo.Create(f);
    cLine.Parent := f;
    cLine.SetBounds(S_(110), S_(98), S_(270), S_(32));
    k := 0;
    for i := 0 to High(LineColorNames) do
    begin
      cLine.Items.Add(LineColorNames[i]);
      if LineColors[i] = (LineColor and $FFFFFF) then k := i;
    end;
    cLine.ItemIndex := k;
    FlatLabel(f, 'Shading', S_(20), S_(154));
    cShade := TFlatCombo.Create(f);
    cShade.Parent := f;
    cShade.SetBounds(S_(110), S_(148), S_(270), S_(32));
    k := 0;
    for i := 0 to High(ShadeNames) do
    begin
      cShade.Items.Add(ShadeNames[i]);
      if (Shade <> 0) and (ShadeColors[i] = (Shade and $FFFFFF)) then k := i;
    end;
    cShade.ItemIndex := k;
    FlatButton(f, 'OK', S_(200), S_(232), S_(86), True, mrOk);
    FlatButton(f, 'Cancel', S_(294), S_(232), S_(86), False, mrCancel);
    if f.ShowModal = mrOk then
    begin
      CloseFlatPopups;
      Sides := [];
      for s := Low(TBorderSide) to High(TBorderSide) do
        if cs[s].Checked then Include(Sides, s);
      LineColor := LineColors[cLine.ItemIndex];
      if cShade.ItemIndex = 0 then Shade := 0 else Shade := HighlightOn or ShadeColors[cShade.ItemIndex];
      Result := True;
    end
    else CloseFlatPopups;
  finally
    f.Free;
  end;
end;

function ShadeDialog(Owner: TComponent; var Scope: Integer; var Shade: Cardinal): Boolean;
var
  f: TForm;
  cScope, cShade: TFlatCombo;
  i: Integer;
begin
  Result := False;
  f := TForm.CreateNew(Owner);
  try
    f.Scaled := False;
    f.Caption := 'Cell Shading';
    f.BorderStyle := bsDialog;
    f.Position := poOwnerFormCenter;
    f.ClientWidth := S_(400);
    f.ClientHeight := S_(220);
    ThemeDialog(f);
    FlatLabel(f, 'Shade', S_(20), S_(34));
    cScope := TFlatCombo.Create(f);
    cScope.Parent := f;
    cScope.SetBounds(S_(110), S_(28), S_(270), S_(32));
    cScope.Items.Add('This cell');
    cScope.Items.Add('This row');
    cScope.Items.Add('This column');
    cScope.Items.Add('The whole table');
    cScope.ItemIndex := Scope;
    FlatLabel(f, 'Color', S_(20), S_(84));
    cShade := TFlatCombo.Create(f);
    cShade.Parent := f;
    cShade.SetBounds(S_(110), S_(78), S_(270), S_(32));
    for i := 0 to High(ShadeNames) do cShade.Items.Add(ShadeNames[i]);
    cShade.ItemIndex := 1;
    FlatButton(f, 'OK', S_(200), S_(162), S_(86), True, mrOk);
    FlatButton(f, 'Cancel', S_(294), S_(162), S_(86), False, mrCancel);
    if f.ShowModal = mrOk then
    begin
      CloseFlatPopups;
      Scope := cScope.ItemIndex;
      if cShade.ItemIndex = 0 then Shade := 0 else Shade := HighlightOn or ShadeColors[cShade.ItemIndex];
      Result := True;
    end
    else CloseFlatPopups;
  finally
    f.Free;
  end;
end;

end.
