unit uPrintDlg;
{$mode objfpc}{$H+}
{ The Print dialog: which printer, how many copies, which pages. }

interface

uses
  Classes, SysUtils, Forms, Controls, StdCtrls, Dialogs, LCLType, uTheme, uFlat;

{ pick one of Items (a list of languages, say) }
function ChooseDialog(Owner: TComponent; const Title, Prompt: string; Items: TStrings; var Idx: Integer): Boolean;

{ Printers are the names to choose from; the other arguments are the suggestion and the answer (pages from 1 to PageCount) }
function PrintDialog(Owner: TComponent; Printers: TStrings; var PrinterIdx, Copies, FromPage, ToPage: Integer; PageCount: Integer): Boolean;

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

function PrintDialog(Owner: TComponent; Printers: TStrings; var PrinterIdx, Copies, FromPage, ToPage: Integer; PageCount: Integer): Boolean;
var
  f: TForm;
  cb: TFlatCombo;
  eCop, eFrom, eTo: TEdit;
  c, a, b: Integer;
begin
  Result := False;
  f := TForm.CreateNew(Owner);
  try
    f.Scaled := False;
    f.Caption := 'Print';
    f.BorderStyle := bsDialog;
    f.Position := poOwnerFormCenter;
    f.ClientWidth := S_(420);
    f.ClientHeight := S_(240);
    ThemeDialog(f);
    FlatLabel(f, 'Printer', S_(20), S_(26));
    cb := TFlatCombo.Create(f);
    cb.Parent := f;
    cb.SetBounds(S_(110), S_(20), S_(290), S_(32));
    cb.Items.AddStrings(Printers);
    cb.ItemIndex := PrinterIdx;
    FlatLabel(f, 'Copies', S_(20), S_(76));
    eCop := FlatField(f, S_(110), S_(70), S_(70));
    eCop.Text := IntToStr(Copies);
    eCop.OnKeyDown := @EnterKey.KeyDown;
    FlatLabel(f, 'Pages', S_(20), S_(122));
    eFrom := FlatField(f, S_(110), S_(116), S_(70));
    eFrom.Text := IntToStr(FromPage);
    eFrom.OnKeyDown := @EnterKey.KeyDown;
    FlatLabel(f, 'to', S_(190), S_(122));
    eTo := FlatField(f, S_(214), S_(116), S_(70));
    eTo.Text := IntToStr(ToPage);
    eTo.OnKeyDown := @EnterKey.KeyDown;
    FlatLabel(f, 'of ' + IntToStr(PageCount), S_(296), S_(122));
    FlatButton(f, 'Print', S_(210), S_(184), S_(86), True, mrOk);
    FlatButton(f, 'Cancel', S_(304), S_(184), S_(86), False, mrCancel);
    f.ActiveControl := eCop;
    if f.ShowModal = mrOk then
    begin
      CloseFlatPopups;
      c := StrToIntDef(Trim(eCop.Text), 0);
      a := StrToIntDef(Trim(eFrom.Text), 0);
      b := StrToIntDef(Trim(eTo.Text), 0);
      if (c >= 1) and (c <= 99) and (a >= 1) and (b >= a) and (b <= PageCount) and (cb.ItemIndex >= 0) then
      begin
        PrinterIdx := cb.ItemIndex;
        Copies := c;
        FromPage := a;
        ToPage := b;
        Result := True;
      end
      else MessageDlg('Print', 'Check the number of copies and the page numbers (1 to ' + IntToStr(PageCount) + ').', mtWarning, [mbOK], 0);
    end
    else CloseFlatPopups;
  finally
    f.Free;
  end;
end;

function ChooseDialog(Owner: TComponent; const Title, Prompt: string; Items: TStrings; var Idx: Integer): Boolean;
var
  f: TForm;
  cb: TFlatCombo;
begin
  Result := False;
  f := TForm.CreateNew(Owner);
  try
    f.Scaled := False;
    f.Caption := Title;
    f.BorderStyle := bsDialog;
    f.Position := poOwnerFormCenter;
    f.ClientWidth := S_(380);
    f.ClientHeight := S_(150);
    ThemeDialog(f);
    FlatLabel(f, Prompt, S_(20), S_(26));
    cb := TFlatCombo.Create(f);
    cb.Parent := f;
    cb.SetBounds(S_(130), S_(20), S_(230), S_(32));
    cb.Items.AddStrings(Items);
    cb.ItemIndex := Idx;
    FlatButton(f, 'OK', S_(170), S_(94), S_(86), True, mrOk);
    FlatButton(f, 'Cancel', S_(264), S_(94), S_(86), False, mrCancel);
    if f.ShowModal = mrOk then
    begin
      CloseFlatPopups;
      if cb.ItemIndex >= 0 then begin Idx := cb.ItemIndex; Result := True; end;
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
