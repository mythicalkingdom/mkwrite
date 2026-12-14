unit uPrintDlg;
{$mode objfpc}{$H+}
{ The Print dialog: which printer, how many copies, which pages. }

interface

uses
  Classes, SysUtils, Forms, Controls, StdCtrls, Dialogs, LCLType, BCButton, uRich, uPrint, uPreviewDlg, uTheme, uFlat;

{ pick one of Items (a list of languages, say) }
function ChooseDialog(Owner: TComponent; const Title, Prompt: string; Items: TStrings; var Idx: Integer): Boolean;

{ ask for a line of text (a name) }
function NameDialog(Owner: TComponent; const Title, Prompt: string; var Value: string): Boolean;

{ Printers are the names to choose from; the other arguments are the suggestion and the answer (pages from 1 to PageCount) }
{ SelDoc: the selected text as a document, or nil; with it the dialog offers to print just that (SelOnly) }
function PrintDialog(Owner: TComponent; Doc, SelDoc: TRichDoc; Printers: TStrings; var PrinterIdx, Copies, FromPage, ToPage, Paper, Orient: Integer;
  PageCount: Integer; var SelOnly: Boolean): Boolean;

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

type
  { the Preview button of the dialog }
  TPreviewHook = class
    Doc, SelDoc: TRichDoc;
    Sel: TCheckBox;
    Paper, Orient: TFlatCombo;
    procedure Click(Sender: TObject);
  end;

procedure TPreviewHook.Click(Sender: TObject);
var
  p, o: Integer;
begin
  p := Paper.ItemIndex;
  o := Orient.ItemIndex;
  if (Sel <> nil) and Sel.Checked then PreviewDialog(GetParentForm(Sender as TControl), SelDoc, p, o)
  else PreviewDialog(GetParentForm(Sender as TControl), Doc, p, o);
  Paper.ItemIndex := p;
  Orient.ItemIndex := o;
end;

function PrintDialog(Owner: TComponent; Doc, SelDoc: TRichDoc; Printers: TStrings; var PrinterIdx, Copies, FromPage, ToPage, Paper, Orient: Integer;
  PageCount: Integer; var SelOnly: Boolean): Boolean;
var
  cSel: TCheckBox;
  ofs: Integer;
  f: TForm;
  cb, cPaper, cOrient: TFlatCombo;
  hook: TPreviewHook;
  bPrev: TBCButton;
  i, total: Integer;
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
    ofs := 0;
    if SelDoc <> nil then ofs := S_(34);
    f.ClientHeight := S_(330) + ofs;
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
    FlatLabel(f, 'Paper', S_(20), S_(168));
    cPaper := TFlatCombo.Create(f);
    cPaper.Parent := f;
    cPaper.SetBounds(S_(110), S_(162), S_(290), S_(32));
    for i := 0 to High(PaperNames) do cPaper.Items.Add(PaperNames[i]);
    cPaper.ItemIndex := Paper;
    FlatLabel(f, 'Orientation', S_(20), S_(214));
    cOrient := TFlatCombo.Create(f);
    cOrient.Parent := f;
    cOrient.SetBounds(S_(110), S_(208), S_(290), S_(32));
    for i := 0 to High(OrientNames) do cOrient.Items.Add(OrientNames[i]);
    cOrient.ItemIndex := Orient;
    hook := TPreviewHook.Create;
    hook.Doc := Doc;
    hook.Paper := cPaper;
    hook.Orient := cOrient;
    hook.SelDoc := SelDoc;
    cSel := nil;
    if SelDoc <> nil then
    begin
      cSel := TCheckBox.Create(f);
      cSel.Parent := f;
      cSel.Caption := 'Print only the selected text';
      cSel.Font.Height := -S_(15);
      cSel.SetBounds(S_(110), S_(252), S_(290), S_(24));
      cSel.Checked := SelOnly;
    end;
    hook.Sel := cSel;
    bPrev := FlatButton(f, 'Preview...', S_(20), S_(274) + ofs, S_(110), False);
    bPrev.OnClick := @hook.Click;
    FlatButton(f, 'Print', S_(210), S_(274) + ofs, S_(86), True, mrOk);
    FlatButton(f, 'Cancel', S_(304), S_(274) + ofs, S_(86), False, mrCancel);
    f.ActiveControl := eCop;
    if f.ShowModal = mrOk then
    begin
      CloseFlatPopups;
      c := StrToIntDef(Trim(eCop.Text), 0);
      a := StrToIntDef(Trim(eFrom.Text), 0);
      b := StrToIntDef(Trim(eTo.Text), 0);
      { other paper may make another number of pages: a range left as it was follows it }
      total := PageCount;
      SelOnly := (cSel <> nil) and cSel.Checked;
      if SelOnly then begin a := 1; b := 1; total := 1; end      { the range is not used: all the pages of the selection }
      else if (cPaper.ItemIndex <> Paper) or (cOrient.ItemIndex <> Orient) then
      begin
        total := PageCountOn(Doc, PageSetupFor(Doc.PageSetup, cPaper.ItemIndex, cOrient.ItemIndex));
        if (a = FromPage) and (b = ToPage) and (ToPage = PageCount) then b := total;
      end;
      if (c >= 1) and (c <= 99) and (a >= 1) and (b >= a) and (b <= total) and (cb.ItemIndex >= 0) then
      begin
        Paper := cPaper.ItemIndex;
        Orient := cOrient.ItemIndex;
        PrinterIdx := cb.ItemIndex;
        Copies := c;
        FromPage := a;
        ToPage := b;
        Result := True;
      end
      else MessageDlg('Print', 'Check the number of copies and the page numbers (1 to ' + IntToStr(total) + ').', mtWarning, [mbOK], 0);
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

function NameDialog(Owner: TComponent; const Title, Prompt: string; var Value: string): Boolean;
var
  f: TForm;
  e: TEdit;
begin
  Result := False;
  f := TForm.CreateNew(Owner);
  try
    f.Scaled := False;
    f.Caption := Title;
    f.BorderStyle := bsDialog;
    f.Position := poOwnerFormCenter;
    f.ClientWidth := S_(400);
    f.ClientHeight := S_(150);
    ThemeDialog(f);
    FlatLabel(f, Prompt, S_(20), S_(26));
    e := FlatField(f, S_(20), S_(52), S_(360));
    e.Text := Value;
    e.OnKeyDown := @EnterKey.KeyDown;
    FlatButton(f, 'OK', S_(190), S_(100), S_(86), True, mrOk);
    FlatButton(f, 'Cancel', S_(284), S_(100), S_(86), False, mrCancel);
    f.ActiveControl := e;
    if f.ShowModal = mrOk then
    begin
      CloseFlatPopups;
      Value := Trim(e.Text);
      Result := Value <> '';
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
