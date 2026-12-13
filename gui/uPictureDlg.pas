unit uPictureDlg;
{$mode objfpc}{$H+}
{ Picture properties: the width (the height follows, the shape is kept) and the description. }

interface

uses
  Classes, SysUtils, Forms, Controls, StdCtrls, LCLType, uTheme, uFlat;

{ WTw, HTw: the size in twips; Alt: the description (UTF-8) }
function PictureDialog(Owner: TComponent; var WTw, HTw: Integer; var Alt: string): Boolean;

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
  FS: TFormatSettings;

function PictureDialog(Owner: TComponent; var WTw, HTw: Integer; var Alt: string): Boolean;
var
  f: TForm;
  eW, eAlt: TEdit;
  v: Double;
begin
  Result := False;
  f := TForm.CreateNew(Owner);
  try
    f.Scaled := False;
    f.Caption := 'Picture';
    f.BorderStyle := bsDialog;
    f.Position := poOwnerFormCenter;
    f.ClientWidth := S_(460);
    f.ClientHeight := S_(170);
    ThemeDialog(f);
    FlatLabel(f, 'Width (inches)', S_(20), S_(26));
    eW := FlatField(f, S_(150), S_(20), S_(90));
    eW.Text := FormatFloat('0.##', WTw / 1440, FS);
    eW.OnKeyDown := @EnterKey.KeyDown;
    FlatLabel(f, 'Description', S_(20), S_(72));
    eAlt := FlatField(f, S_(150), S_(66), S_(290));
    eAlt.Text := Alt;
    eAlt.OnKeyDown := @EnterKey.KeyDown;
    FlatButton(f, 'OK', S_(260), S_(124), S_(86), True, mrOk);
    FlatButton(f, 'Cancel', S_(354), S_(124), S_(86), False, mrCancel);
    f.ActiveControl := eW;
    if f.ShowModal = mrOk then
    begin
      CloseFlatPopups;
      if TryStrToFloat(Trim(eW.Text), v, FS) and (v >= 0.05) and (v <= 40) then
      begin
        HTw := Round(HTw * (v * 1440) / WTw);
        WTw := Round(v * 1440);
        Alt := eAlt.Text;
        Result := True;
      end;
    end
    else CloseFlatPopups;
  finally
    f.Free;
  end;
end;

initialization
  EnterKey := TEnterKey.Create;
  FS := DefaultFormatSettings;
  FS.DecimalSeparator := '.';
finalization
  EnterKey.Free;
end.
