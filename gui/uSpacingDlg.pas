unit uSpacingDlg;
{$mode objfpc}{$H+}
{ The Line and Paragraph Spacing dialog: the space between lines (a multiple of the single spacing) and the space above and below a paragraph. }

interface

uses
  Classes, SysUtils, Forms, Controls, StdCtrls, Dialogs, LCLType, uTheme, uFlat;

{ Percent: 100 = single; BeforeTw, AfterTw in twips; the suggestion and the answer; False when cancelled }
function SpacingDialog(Owner: TComponent; var Percent, BeforeTw, AfterTw: Integer): Boolean;

implementation

type
  TEnterKey = class
    procedure KeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
  end;

procedure TEnterKey.KeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
begin
  if Key = VK_RETURN then
  begin
    (GetParentForm(Sender as TControl)).ModalResult := mrOk;
    Key := 0;
  end;
end;

var
  EnterKey: TEnterKey;

function Num(const s: string; out v: Double): Boolean;
var
  fs: TFormatSettings;
begin
  fs := DefaultFormatSettings;
  fs.DecimalSeparator := '.';
  Result := TryStrToFloat(StringReplace(Trim(s), ',', '.', []), v, fs);
end;

function Fmt(v: Double): string;
var
  fs: TFormatSettings;
begin
  fs := DefaultFormatSettings;
  fs.DecimalSeparator := '.';
  Result := FormatFloat('0.##', v, fs);
end;

function SpacingDialog(Owner: TComponent; var Percent, BeforeTw, AfterTw: Integer): Boolean;
var
  f: TForm;
  eLine, eBefore, eAfter: TEdit;
  l, b, a: Double;
begin
  Result := False;
  f := TForm.CreateNew(Owner);
  try
    f.Scaled := False;
    f.Caption := 'Line and Paragraph Spacing';
    f.BorderStyle := bsDialog;
    f.Position := poOwnerFormCenter;
    f.ClientWidth := S_(380);
    f.ClientHeight := S_(250);
    ThemeDialog(f);
    FlatLabel(f, 'Line spacing', S_(20), S_(26));
    eLine := FlatField(f, S_(250), S_(20), S_(110));
    eLine.Text := Fmt(Percent / 100);
    eLine.OnKeyDown := @EnterKey.KeyDown;
    FlatLabel(f, 'Space above (points)', S_(20), S_(76));
    eBefore := FlatField(f, S_(250), S_(70), S_(110));
    eBefore.Text := Fmt(BeforeTw / 20);
    eBefore.OnKeyDown := @EnterKey.KeyDown;
    FlatLabel(f, 'Space below (points)', S_(20), S_(126));
    eAfter := FlatField(f, S_(250), S_(120), S_(110));
    eAfter.Text := Fmt(AfterTw / 20);
    eAfter.OnKeyDown := @EnterKey.KeyDown;
    FlatLabel(f, '1 is single spacing, 1.5 one and a half, 2 double.', S_(20), S_(170));
    FlatButton(f, 'OK', S_(190), S_(200), S_(86), True, mrOk);
    FlatButton(f, 'Cancel', S_(284), S_(200), S_(86), False, mrCancel);
    f.ActiveControl := eLine;
    if f.ShowModal = mrOk then
    begin
      CloseFlatPopups;
      if Num(eLine.Text, l) and Num(eBefore.Text, b) and Num(eAfter.Text, a) and
         (l >= 0.5) and (l <= 5) and (b >= 0) and (b <= 200) and (a >= 0) and (a <= 200) then
      begin
        Percent := Round(l * 100);
        BeforeTw := Round(b * 20);
        AfterTw := Round(a * 20);
        Result := True;
      end
      else MessageDlg('Spacing', 'Line spacing is from 0.5 to 5; the space above and below from 0 to 200 points.', mtInformation, [mbOK], 0);
    end
    else CloseFlatPopups;
  finally
    f.Free;
  end;
end;

initialization
  EnterKey := TEnterKey.Create;
finalization
  EnterKey.Free;
end.
