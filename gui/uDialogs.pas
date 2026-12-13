unit uDialogs;
{$mode objfpc}{$H+}
{ small themed dialogs: text input, a question with buttons, find / replace, editor font, colors, the key
  list and plain information }

interface

uses
  Classes, SysUtils, Types, Graphics, Forms, Controls, StdCtrls, ExtCtrls, Dialogs, Math, LCLType, BCButton,
  BGRABitmap, BGRABitmapTypes, uTheme;

function InputDialog(Owner: TForm; const Th: TTheme; const Title, Initial: String; out Res: String): Boolean;
function AskDialog(Owner: TForm; const Th: TTheme; const Text, Valid: String): Char;
  { the letters of Valid become buttons; #27 if the dialog was cancelled }
function FindReplaceDialog(Owner: TForm; const Th: TTheme; Replace: Boolean; var Pat, Repl, Opts: String): Boolean;
function FontDialog(Owner: TForm; const Th: TTheme; var FontName: String; var FontSize: Integer): Boolean;
function ColorsDialog(Owner: TForm; var Light, Dark: TTheme; var UseDark: Boolean): Boolean;
procedure KeysDialog(Owner: TForm; const Th: TTheme; Lines: TStrings);
procedure InfoDialog(Owner: TForm; const Th: TTheme; const Title, Text: String);

implementation

type
  TDlg = class(TForm)
  public
    Th: TTheme;
    Edit1, Edit2: TEdit;
    List: TListBox;
    Filter: TEdit;
    Preview: TLabel;
    SizeLbl: TLabel;
    Size: Integer;
    Chosen: Char;
    CkI, CkW, CkB, CkN: TCheckBox;
    Fonts, Shown: TStringList;
    Light, Dark: TTheme;
    UseDark: Boolean;
    Lines: TStrings;
    procedure OkClick(Sender: TObject);
    procedure CancelClick(Sender: TObject);
    procedure LetterClick(Sender: TObject);
    procedure DlgKey(Sender: TObject; var Key: Word; Shift: TShiftState);
    procedure AskKeyPress(Sender: TObject; var Key: Char);
    procedure FontListDraw(Control: TWinControl; Index: Integer; ARect: TRect; State: TOwnerDrawState);
    procedure FontFilter(Sender: TObject);
    procedure FontPick(Sender: TObject);
    procedure SmallerClick(Sender: TObject);
    procedure BiggerClick(Sender: TObject);
    procedure UpdatePreview;
    procedure ColorListDraw(Control: TWinControl; Index: Integer; ARect: TRect; State: TOwnerDrawState);
    procedure ColorPick(Sender: TObject);
    procedure ThemeSwitch(Sender: TObject);
    procedure ThemeReset(Sender: TObject);
    procedure KeyListDraw(Control: TWinControl; Index: Integer; ARect: TRect; State: TOwnerDrawState);
    procedure KeyFilter(Sender: TObject);
  end;

function NewDlg(Owner: TForm; const Th: TTheme; const Title: String; W, H: Integer): TDlg;
begin
  Result := TDlg.CreateNew(Owner);
  Result.Th := Th;
  Result.Caption := Title;
  Result.BorderStyle := bsDialog;
  Result.Position := poOwnerFormCenter;
  Result.Scaled := False;
  Result.KeyPreview := True;
  Result.ClientWidth := S_(W);
  Result.ClientHeight := S_(H);
  Result.Color := Th.Bg;
  Result.Font.Name := Th.SansName;
  Result.Font.Color := Th.Text;
  Result.OnKeyDown := @Result.DlgKey;
end;

function MakeBtn(D: TDlg; const Cap: String; X, Y, W: Integer; Accent: Boolean; Click: TNotifyEvent): TBCButton;
begin
  Result := TBCButton.Create(D);
  Result.Parent := D;
  Result.Caption := Cap;
  Result.SetBounds(S_(X), S_(Y), S_(W), S_(34));
  StyleBtn(Result, D.Th, Accent);
  Result.OnClick := Click;
end;

function MakeLabel(D: TDlg; const Cap: String; X, Y, Size: Integer; Bold: Boolean; C: TColor): TLabel;
begin
  Result := TLabel.Create(D);
  Result.Parent := D;
  Result.Caption := Cap;
  Result.Left := S_(X);
  Result.Top := S_(Y);
  Result.Font.Name := D.Th.SansName;
  Result.Font.Size := Size;
  Result.Font.Color := C;
  if Bold then Result.Font.Style := [fsBold];
end;

function MakeEdit(D: TDlg; X, Y, W: Integer; const Txt: String): TEdit;
begin
  Result := TEdit.Create(D);
  Result.Parent := D;
  Result.SetBounds(S_(X), S_(Y), S_(W), S_(30));
  Result.Text := Txt;
  Result.Font.Name := D.Th.MonoName;
  Result.Font.Size := 11;
  Result.Color := D.Th.Panel;
  Result.Font.Color := D.Th.Text;
  Result.BorderStyle := bsNone;
end;

function MakeCheck(D: TDlg; const Cap: String; X, Y, W: Integer; Checked: Boolean): TCheckBox;
begin
  Result := TCheckBox.Create(D);
  Result.Parent := D;
  Result.Caption := Cap;
  Result.SetBounds(S_(X), S_(Y), S_(W), S_(24));
  Result.Checked := Checked;
  Result.Font.Name := D.Th.SansName;
  Result.Font.Color := D.Th.Text;
end;

procedure TDlg.OkClick(Sender: TObject);
begin
  ModalResult := mrOK;
end;

procedure TDlg.CancelClick(Sender: TObject);
begin
  ModalResult := mrCancel;
end;

procedure TDlg.LetterClick(Sender: TObject);
begin
  Chosen := Char((Sender as TComponent).Tag);
  ModalResult := mrOK;
end;

procedure TDlg.DlgKey(Sender: TObject; var Key: Word; Shift: TShiftState);
begin
  if Key = VK_ESCAPE then begin Key := 0; ModalResult := mrCancel; end;
end;

procedure TDlg.AskKeyPress(Sender: TObject; var Key: Char);
var
  I: Integer;
  C: Char;
begin
  C := UpCase(Key);
  for I := 0 to ComponentCount - 1 do
    if (Components[I] is TBCButton) and (Components[I].Tag = Ord(C)) then
      begin Chosen := C; ModalResult := mrOK; Key := #0; Exit; end;
end;

{ ------------------------------------------------------------------ input }

function InputDialog(Owner: TForm; const Th: TTheme; const Title, Initial: String; out Res: String): Boolean;
var
  D: TDlg;
begin
  D := NewDlg(Owner, Th, 'mkwrite', 520, 150);
  try
    MakeLabel(D, Title, 20, 16, 10, False, Th.Text);
    D.Edit1 := MakeEdit(D, 20, 48, 480, Initial);
    D.Edit1.SelectAll;
    MakeBtn(D, 'OK', 290, 96, 100, True, @D.OkClick);
    MakeBtn(D, 'Cancel', 400, 96, 100, False, @D.CancelClick);
    D.ActiveControl := D.Edit1;
    D.Edit1.OnKeyDown := @D.DlgKey;
    Result := D.ShowModal = mrOK;
    Res := D.Edit1.Text;
  finally
    D.Free;
  end;
end;

{ ------------------------------------------------------------------ a question }

function AskDialog(Owner: TForm; const Th: TTheme; const Text, Valid: String): Char;
var
  D: TDlg;
  I, X, W, Total: Integer;
  B: TBCButton;
  Cap: String;
  HasQuit: Boolean;
  Letters: String;
  P: Integer;
  Msg: String;
begin
  Msg := Text;
  { "Save changes to x? (Y/N, Esc = cancel)": the hint in brackets is what the buttons are for }
  P := Pos('(Y/N', Msg);
  if P > 1 then Msg := Trim(Copy(Msg, 1, P - 1));
  Letters := UpperCase(Valid);
  HasQuit := Pos('Q', Letters) > 0;
  Total := Length(Letters) + Ord(not HasQuit);
  W := 96;
  D := NewDlg(Owner, Th, 'mkwrite', Max(380, Total * (W + 8) + 32), 130);
  try
    D.KeyPreview := True;
    D.OnKeyPress := @D.AskKeyPress;
    MakeLabel(D, Msg, 20, 18, 10, False, Th.Text);
    X := 16;
    for I := 1 to Length(Letters) do
      begin
      case Letters[I] of
        'Y': Cap := 'Yes';
        'N': Cap := 'No';
        'O': Cap := 'Only this one';
        'G': Cap := 'All';
        'Q': Cap := 'Stop';
      else Cap := Letters[I];
      end;
      B := MakeBtn(D, Cap, X, 78, W, Letters[I] in ['Y', 'O'], @D.LetterClick);
      B.Tag := Ord(Letters[I]);
      X := X + W + 8;
      end;
    if not HasQuit then MakeBtn(D, 'Cancel', X, 78, W, False, @D.CancelClick);
    D.Chosen := #27;
    if D.ShowModal = mrOK then Result := D.Chosen else Result := #27;
  finally
    D.Free;
  end;
end;

{ ------------------------------------------------------------------ find and replace }

function FindReplaceDialog(Owner: TForm; const Th: TTheme; Replace: Boolean; var Pat, Repl, Opts: String): Boolean;
var
  D: TDlg;
  Y, H: Integer;
  U: String;
begin
  U := UpperCase(Opts);
  if Replace then H := 270 else H := 220;
  if Replace then D := NewDlg(Owner, Th, 'Find and replace', 520, H) else D := NewDlg(Owner, Th, 'Find', 520, H);
  try
    MakeLabel(D, 'Find', 20, 14, 10, False, Th.Muted);
    D.Edit1 := MakeEdit(D, 20, 36, 480, Pat);
    D.Edit1.SelectAll;
    Y := 76;
    if Replace then
      begin
      MakeLabel(D, 'Replace with', 20, 76, 10, False, Th.Muted);
      D.Edit2 := MakeEdit(D, 20, 98, 480, Repl);
      Y := 138;
      end;
    D.CkI := MakeCheck(D, 'Ignore case', 20, Y, 150, Pos('I', U) > 0);
    D.CkW := MakeCheck(D, 'Whole words only', 180, Y, 170, Pos('W', U) > 0);
    D.CkB := MakeCheck(D, 'Search backward', 360, Y, 150, Pos('B', U) > 0);
    if Replace then D.CkN := MakeCheck(D, 'Replace all without asking', 20, Y + 30, 300, Pos('N', U) > 0);
    MakeBtn(D, 'Find', 290, H - 52, 100, True, @D.OkClick).Caption := 'OK';
    MakeBtn(D, 'Cancel', 400, H - 52, 100, False, @D.CancelClick);
    D.ActiveControl := D.Edit1;
    D.Edit1.OnKeyDown := @D.DlgKey;
    Result := (D.ShowModal = mrOK) and (D.Edit1.Text <> '');
    if Result then
      begin
      Pat := D.Edit1.Text;
      if Replace then Repl := D.Edit2.Text;
      Opts := '';
      if D.CkI.Checked then Opts := Opts + 'I';
      if D.CkW.Checked then Opts := Opts + 'W';
      if D.CkB.Checked then Opts := Opts + 'B';
      if Replace and D.CkN.Checked then Opts := Opts + 'N';
      end;
  finally
    D.Free;
  end;
end;

{ ------------------------------------------------------------------ editor font }

procedure TDlg.FontListDraw(Control: TWinControl; Index: Integer; ARect: TRect; State: TOwnerDrawState);
var
  C: TCanvas;
begin
  C := List.Canvas;
  if odSelected in State then C.Brush.Color := Th.AccentSoft else C.Brush.Color := Th.Bg;
  C.FillRect(ARect);
  C.Font.Name := Th.SansName;
  C.Font.Color := Th.Text;
  C.Font.Size := 11;
  C.TextOut(ARect.Left + S_(10), ARect.Top + S_(4), Shown[Index]);
end;

procedure TDlg.FontFilter(Sender: TObject);
var
  I: Integer;
  F: String;
begin
  F := LowerCase(Filter.Text);
  Shown.Clear;
  for I := 0 to Fonts.Count - 1 do
    if (F = '') or (Pos(F, LowerCase(Fonts[I])) > 0) then Shown.Add(Fonts[I]);
  List.Items.Assign(Shown);
  List.Invalidate;
end;

procedure TDlg.UpdatePreview;
begin
  if List.ItemIndex >= 0 then Preview.Font.Name := Shown[List.ItemIndex];
  Preview.Font.Size := Max(6, Round(Size * 72 / 96));
  SizeLbl.Caption := IntToStr(Size) + ' px';
end;

procedure TDlg.FontPick(Sender: TObject);
begin
  UpdatePreview;
end;

procedure TDlg.SmallerClick(Sender: TObject);
begin
  if Size > 9 then Dec(Size);
  UpdatePreview;
end;

procedure TDlg.BiggerClick(Sender: TObject);
begin
  if Size < 40 then Inc(Size);
  UpdatePreview;
end;

var
  PitchBmp: TBitmap;

function IsFixedPitch(const Name: String): Boolean;
begin
  if PitchBmp = nil then PitchBmp := TBitmap.Create;
  PitchBmp.Canvas.Font.Name := Name;
  PitchBmp.Canvas.Font.Size := 12;
  Result := PitchBmp.Canvas.TextWidth('iiiiiiiiii') = PitchBmp.Canvas.TextWidth('MMMMMMMMMM');
end;

function FontDialog(Owner: TForm; const Th: TTheme; var FontName: String; var FontSize: Integer): Boolean;
var
  D: TDlg;
  I: Integer;
begin
  D := NewDlg(Owner, Th, 'Editor font', 560, 470);
  D.Fonts := TStringList.Create;
  D.Shown := TStringList.Create;
  try
    for I := 0 to Screen.Fonts.Count - 1 do
      if (Screen.Fonts[I] <> '') and (Screen.Fonts[I][1] <> '@') and IsFixedPitch(Screen.Fonts[I]) then
        D.Fonts.Add(Screen.Fonts[I]);
    D.Fonts.Sort;
    D.Size := FontSize;
    MakeLabel(D, 'Fixed width fonts (the editor needs one)', 20, 14, 10, False, Th.Muted);
    D.Filter := TEdit.Create(D);
    D.Filter.Parent := D;
    D.Filter.SetBounds(S_(20), S_(38), S_(520), S_(28));
    D.Filter.TextHint := 'Type to narrow the list';
    D.Filter.OnChange := @D.FontFilter;
    D.List := TListBox.Create(D);
    D.List.Parent := D;
    D.List.SetBounds(S_(20), S_(74), S_(520), S_(220));
    D.List.Style := lbOwnerDrawFixed;
    D.List.ItemHeight := S_(28);
    D.List.OnDrawItem := @D.FontListDraw;
    D.List.OnSelectionChange := nil;
    D.List.OnClick := @D.FontPick;
    D.List.Color := Th.Bg;
    D.List.BorderStyle := bsNone;
    D.Preview := MakeLabel(D, 'The quick brown fox jumps over the lazy dog 0123456789 {}[]()', 20, 310, 11, False, Th.Text);
    D.SizeLbl := MakeLabel(D, '', 20, 396, 10, False, Th.Text);
    MakeBtn(D, 'Smaller', 100, 388, 90, False, @D.SmallerClick);
    MakeBtn(D, 'Larger', 198, 388, 90, False, @D.BiggerClick);
    MakeBtn(D, 'OK', 330, 420, 100, True, @D.OkClick);
    MakeBtn(D, 'Cancel', 440, 420, 100, False, @D.CancelClick);
    D.FontFilter(nil);
    for I := 0 to D.Shown.Count - 1 do
      if SameText(D.Shown[I], FontName) then D.List.ItemIndex := I;
    D.UpdatePreview;
    Result := (D.ShowModal = mrOK) and (D.List.ItemIndex >= 0);
    if Result then begin FontName := D.Shown[D.List.ItemIndex]; FontSize := D.Size; end;
  finally
    D.Fonts.Free;
    D.Shown.Free;
    D.Free;
  end;
end;

{ ------------------------------------------------------------------ colors }

procedure TDlg.ColorListDraw(Control: TWinControl; Index: Integer; ARect: TRect; State: TOwnerDrawState);
var
  C: TCanvas;
  Cur: TTheme;
begin
  if UseDark then Cur := Dark else Cur := Light;
  C := List.Canvas;
  if odSelected in State then C.Brush.Color := Th.AccentSoft else C.Brush.Color := Th.Bg;
  C.FillRect(ARect);
  C.Font.Name := Th.SansName;
  C.Font.Size := 11;
  C.Font.Color := Th.Text;
  C.TextOut(ARect.Left + S_(10), ARect.Top + S_(6), ThemeColorNames[Index]);
  C.Brush.Color := ThemeColorGet(Cur, Index);
  C.Pen.Color := Th.Muted;
  C.Rectangle(ARect.Right - S_(110), ARect.Top + S_(5), ARect.Right - S_(60), ARect.Bottom - S_(5));
  C.Brush.Color := Th.Bg;
  C.Font.Color := Th.Muted;
  C.TextOut(ARect.Right - S_(54), ARect.Top + S_(6), ColorToHex(ThemeColorGet(Cur, Index)));
end;

procedure TDlg.ColorPick(Sender: TObject);
var
  CD: TColorDialog;
  Idx: Integer;
begin
  Idx := List.ItemIndex;
  if Idx < 0 then Exit;
  CD := TColorDialog.Create(Self);
  try
    if UseDark then CD.Color := ThemeColorGet(Dark, Idx) else CD.Color := ThemeColorGet(Light, Idx);
    if CD.Execute then
      begin
      if UseDark then ThemeColorSet(Dark, Idx, CD.Color) else ThemeColorSet(Light, Idx, CD.Color);
      List.Invalidate;
      end;
  finally
    CD.Free;
  end;
end;

procedure TDlg.ThemeSwitch(Sender: TObject);
begin
  UseDark := not UseDark;
  if UseDark then Preview.Caption := 'Editing the dark theme (click a color to change it)'
  else Preview.Caption := 'Editing the light theme (click a color to change it)';
  List.Invalidate;
end;

procedure TDlg.ThemeReset(Sender: TObject);
begin
  if UseDark then Dark := DarkTheme else Light := LightTheme;
  List.Invalidate;
end;

function ColorsDialog(Owner: TForm; var Light, Dark: TTheme; var UseDark: Boolean): Boolean;
var
  D: TDlg;
  I: Integer;
begin
  D := NewDlg(Owner, Light, 'Colors', 460, 560);
  if UseDark then D.Th := Dark;
  D.Color := D.Th.Bg;
  try
    D.Light := Light; D.Dark := Dark; D.UseDark := UseDark;
    D.Preview := MakeLabel(D, '', 20, 14, 10, False, D.Th.Muted);
    D.List := TListBox.Create(D);
    D.List.Parent := D;
    D.List.SetBounds(S_(20), S_(44), S_(420), S_(410));
    D.List.Style := lbOwnerDrawFixed;
    D.List.ItemHeight := S_(32);
    D.List.OnDrawItem := @D.ColorListDraw;
    D.List.OnClick := @D.ColorPick;
    D.List.Color := D.Th.Bg;
    D.List.BorderStyle := bsNone;
    for I := 0 to High(ThemeColorNames) do D.List.Items.Add(ThemeColorNames[I]);
    D.ThemeSwitch(nil);
    D.ThemeSwitch(nil);
    D.ThemeSwitch(nil);
    D.ThemeSwitch(nil);
    MakeBtn(D, 'Light / dark', 20, 464, 120, False, @D.ThemeSwitch);
    MakeBtn(D, 'Reset this theme', 150, 464, 140, False, @D.ThemeReset);
    MakeBtn(D, 'OK', 230, 514, 100, True, @D.OkClick);
    MakeBtn(D, 'Cancel', 340, 514, 100, False, @D.CancelClick);
    Result := D.ShowModal = mrOK;
    if Result then begin Light := D.Light; Dark := D.Dark; UseDark := D.UseDark; end;
  finally
    D.Free;
  end;
end;

{ ------------------------------------------------------------------ the key list }

procedure TDlg.KeyListDraw(Control: TWinControl; Index: Integer; ARect: TRect; State: TOwnerDrawState);
var
  C: TCanvas;
  T: String;
  P: Integer;
begin
  C := List.Canvas;
  C.Brush.Color := Th.Bg;
  C.FillRect(ARect);
  T := Shown[Index];
  C.Font.Size := 11;
  if (T <> '') and (T[1] = '=') then
    begin
    C.Font.Name := Th.SansName;
    C.Font.Style := [fsBold];
    C.Font.Color := Th.Accent;
    C.TextOut(ARect.Left + S_(10), ARect.Top + S_(5), Copy(T, 2, MaxInt));
    C.Font.Style := [];
    Exit;
    end;
  C.Font.Style := [];
  C.Font.Name := Th.MonoName;
  C.Font.Color := Th.Text;
  C.TextOut(ARect.Left + S_(20), ARect.Top + S_(5), Copy(T, 1, 20));
  C.Font.Color := Th.Accent;
  C.TextOut(ARect.Left + S_(190), ARect.Top + S_(5), Copy(T, 21, 34));
  C.Font.Color := Th.Muted;
  P := 55;
  C.TextOut(ARect.Left + S_(470), ARect.Top + S_(5), Copy(T, P, MaxInt));
end;

procedure TDlg.KeyFilter(Sender: TObject);
var
  I: Integer;
  F: String;
begin
  F := LowerCase(Filter.Text);
  Shown.Clear;
  for I := 0 to Lines.Count - 1 do
    if (F = '') or (Pos(F, LowerCase(Lines[I])) > 0) or ((Lines[I] <> '') and (Lines[I][1] = '=') and (F = '')) then
      Shown.Add(Lines[I]);
  List.Items.Assign(Shown);
  List.Invalidate;
end;

procedure KeysDialog(Owner: TForm; const Th: TTheme; Lines: TStrings);
var
  D: TDlg;
begin
  D := NewDlg(Owner, Th, 'Keys and commands', 760, 620);
  D.Shown := TStringList.Create;
  D.Lines := Lines;
  try
    MakeLabel(D, '^ = Ctrl   @ = Alt   # = Shift     ^K B means Ctrl-K, then B     Esc F S: the menu F, item S', 20, 12, 9, False, Th.Muted);
    D.Filter := TEdit.Create(D);
    D.Filter.Parent := D;
    D.Filter.SetBounds(S_(20), S_(38), S_(720), S_(28));
    D.Filter.TextHint := 'Search the commands and keys';
    D.Filter.OnChange := @D.KeyFilter;
    D.List := TListBox.Create(D);
    D.List.Parent := D;
    D.List.SetBounds(S_(20), S_(74), S_(720), S_(480));
    D.List.Style := lbOwnerDrawFixed;
    D.List.ItemHeight := S_(26);
    D.List.OnDrawItem := @D.KeyListDraw;
    D.List.Color := Th.Bg;
    D.List.BorderStyle := bsNone;
    D.KeyFilter(nil);
    MakeBtn(D, 'Close', 640, 568, 100, True, @D.OkClick);
    D.ActiveControl := D.Filter;
    D.ShowModal;
  finally
    D.Shown.Free;
    D.Free;
  end;
end;

{ ------------------------------------------------------------------ information }

procedure InfoDialog(Owner: TForm; const Th: TTheme; const Title, Text: String);
var
  D: TDlg;
  L: TLabel;
begin
  D := NewDlg(Owner, Th, Title, 520, 270);
  try
    L := MakeLabel(D, Text, 24, 20, 11, False, Th.Text);
    L.AutoSize := False;
    L.WordWrap := True;
    L.SetBounds(S_(24), S_(20), S_(472), S_(190));
    MakeBtn(D, 'Close', 396, 218, 100, True, @D.OkClick);
    D.ShowModal;
  finally
    D.Free;
  end;
end;

finalization
  PitchBmp.Free;

end.
