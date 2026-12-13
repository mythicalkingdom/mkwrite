unit uGotoDlg;
{$mode objfpc}{$H+}
{ The Go To dialog: a paragraph number. }

interface

uses
  Classes, SysUtils, Forms, Controls, StdCtrls, LCLType, uTheme, uFlat;

{ N is the suggestion and the answer (1 .. Count); False when cancelled }
function GotoDialog(Owner: TComponent; var N: Integer; Count: Integer): Boolean;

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

function GotoDialog(Owner: TComponent; var N: Integer; Count: Integer): Boolean;
var
  f: TForm;
  e: TEdit;
  v: Integer;
begin
  Result := False;
  f := TForm.CreateNew(Owner);
  try
    f.Scaled := False;
    f.Caption := 'Go To';
    f.BorderStyle := bsDialog;
    f.Position := poOwnerFormCenter;
    f.ClientWidth := S_(320);
    f.ClientHeight := S_(120);
    ThemeDialog(f);
    FlatLabel(f, 'Paragraph (1 - ' + IntToStr(Count) + ')', S_(20), S_(26));
    e := FlatField(f, S_(210), S_(20), S_(90));
    e.Text := IntToStr(N);
    e.OnKeyDown := @EnterKey.KeyDown;
    FlatButton(f, 'OK', S_(130), S_(72), S_(86), True, mrOk);
    FlatButton(f, 'Cancel', S_(224), S_(72), S_(86), False, mrCancel);
    f.ActiveControl := e;
    if f.ShowModal = mrOk then
    begin
      CloseFlatPopups;
      v := StrToIntDef(Trim(e.Text), 0);
      if v >= 1 then begin N := v; Result := True; end;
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
