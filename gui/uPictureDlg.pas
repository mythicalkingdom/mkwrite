unit uPictureDlg;
{$mode objfpc}{$H+}
{ Picture properties: the width (the height follows, the shape is kept) and the description. }

interface

uses
  Classes, SysUtils, Forms, Controls, StdCtrls, LCLType, uRich, uTheme, uFlat;

{ WTw, HTw: the size in twips; Alt: the description (UTF-8) }
{ TextWTw: the width of the text on the page, which a width given in percent refers to }
{ Wrap: in the line, or floating left or right (text of the paragraph runs beside it) }
function PictureDialog(Owner: TComponent; var WTw, HTw: Integer; var Alt: string; TextWTw: Integer; var Wrap: TImageWrap): Boolean;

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

function PictureDialog(Owner: TComponent; var WTw, HTw: Integer; var Alt: string; TextWTw: Integer; var Wrap: TImageWrap): Boolean;
var
  f: TForm;
  cWrap: TFlatCombo;
  eW, eAlt: TEdit;
  v: Double;
  t: string;
  pct: Boolean;
  L: TLabel;
begin
  Result := False;
  f := TForm.CreateNew(Owner);
  try
    f.Scaled := False;
    f.Caption := 'Picture';
    f.BorderStyle := bsDialog;
    f.Position := poOwnerFormCenter;
    f.ClientWidth := S_(460);
    f.ClientHeight := S_(218);
    ThemeDialog(f);
    FlatLabel(f, 'Width', S_(20), S_(26));
    L := FlatLabel(f, 'inches, or % of the text width (like 60%)', S_(250), S_(28));
    L.Font.Height := -S_(12);
    L.Font.Color := Theme.Muted;
    eW := FlatField(f, S_(150), S_(20), S_(90));
    eW.Text := FormatFloat('0.##', WTw / 1440, FS) + ' in';
    eW.OnKeyDown := @EnterKey.KeyDown;
    FlatLabel(f, 'Description', S_(20), S_(72));
    eAlt := FlatField(f, S_(150), S_(66), S_(290));
    eAlt.Text := Alt;
    eAlt.OnKeyDown := @EnterKey.KeyDown;
    FlatLabel(f, 'Position', S_(20), S_(122));
    cWrap := TFlatCombo.Create(f);
    cWrap.Parent := f;
    cWrap.SetBounds(S_(150), S_(116), S_(290), S_(32));
    cWrap.Items.Add('In the line');
    cWrap.Items.Add('Floating left, text wraps');
    cWrap.Items.Add('Floating right, text wraps');
    cWrap.ItemIndex := Ord(Wrap);
    FlatButton(f, 'OK', S_(260), S_(170), S_(86), True, mrOk);
    FlatButton(f, 'Cancel', S_(354), S_(170), S_(86), False, mrCancel);
    f.ActiveControl := eW;
    if f.ShowModal = mrOk then
    begin
      CloseFlatPopups;
      t := LowerCase(Trim(eW.Text));
      pct := (t <> '') and (t[Length(t)] = '%');
      if pct then Delete(t, Length(t), 1)
      else if Copy(t, Length(t) - 1, 2) = 'in' then t := Trim(Copy(t, 1, Length(t) - 2));
      if TryStrToFloat(Trim(t), v, FS) and (v > 0) then
      begin
        if pct then v := v / 100 * TextWTw / 1440;
        if (v < 0.05) or (v > 40) then Exit;
        HTw := Round(HTw * (v * 1440) / WTw);
        WTw := Round(v * 1440);
        Alt := eAlt.Text;
        if cWrap.ItemIndex >= 0 then Wrap := TImageWrap(cWrap.ItemIndex);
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
