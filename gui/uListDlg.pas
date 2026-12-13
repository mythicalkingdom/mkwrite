unit uListDlg;
{$mode objfpc}{$H+}
{ The list options dialog: bullets or numbers, how the numbers look, the bullet, and where numbering starts. }

interface

uses
  Classes, SysUtils, Forms, Controls, StdCtrls, LCLType, uRich, uTheme, uFlat;

type
  TListOptions = record
    Kind: TListKind;           { lkBullet or lkNumber }
    Fmt: TListFormat;
    Bullet: WideChar;          { #0 = by level }
    Start: Integer;            { 0 follow the list above, N restart at N, -1 go on from the last list }
  end;

{ False when cancelled }
function ListDialog(Owner: TComponent; var Opt: TListOptions): Boolean;

implementation

const
  FmtNames: array[TListFormat] of string = ('By level  (1.  a.  i.)', '1.  2.  3.', '1)  2)  3)', 'a.  b.  c.', 'a)  b)  c)', 'A.  B.  C.', 'I.  II.  III.', 'i.  ii.  iii.');
  Bullets: array[0..9] of WideChar = (#0, #$2022, #$25E6, #$25AA, #$2013, #$27A2, #$2713, #$2605, #$25A0, #$2192);

type
  TDlg = class(TForm)
  private
    FKind, FFmt, FBullet, FStart: TFlatCombo;
    FNum: TEdit;
    FLblFmt, FLblBullet, FLblStart: TLabel;
    FNumPanel: TWinControl;
    procedure KindChanged(Sender: TObject);
    procedure StartChanged(Sender: TObject);
    procedure EnterKey(Sender: TObject; var Key: Word; Shift: TShiftState);
  public
    constructor Create(AOwner: TComponent); override;
    procedure Load(const Opt: TListOptions);
    function Save(var Opt: TListOptions): Boolean;
  end;

constructor TDlg.Create(AOwner: TComponent);
var
  f: TListFormat;
  i: Integer;

  function Cmb(x, y, w: Integer): TFlatCombo;
  begin
    Result := TFlatCombo.Create(Self);
    Result.Parent := Self;
    Result.SetBounds(S_(x), S_(y), S_(w), S_(32));
  end;

begin
  inherited CreateNew(AOwner);
  Scaled := False;
  Caption := 'List Options';
  BorderStyle := bsDialog;
  Position := poOwnerFormCenter;
  ClientWidth := S_(420);
  ClientHeight := S_(250);
  ThemeDialog(Self);
  FlatLabel(Self, 'List type', S_(20), S_(26));
  FKind := Cmb(150, 20, 250);
  FKind.Items.Add('Bullets');
  FKind.Items.Add('Numbers');
  FKind.OnSelect := @KindChanged;
  FLblFmt := FlatLabel(Self, 'Numbers look like', S_(20), S_(70));
  FFmt := Cmb(150, 64, 250);
  for f := Low(TListFormat) to High(TListFormat) do FFmt.Items.Add(FmtNames[f]);
  FLblBullet := FlatLabel(Self, 'Bullet', S_(20), S_(70));
  FBullet := Cmb(150, 64, 250);
  for i := 0 to High(Bullets) do
    if Bullets[i] = #0 then FBullet.Items.Add('By level') else FBullet.Items.Add(UTF8Encode(UnicodeString(Bullets[i])));
  FLblStart := FlatLabel(Self, 'Numbering', S_(20), S_(114));
  FStart := Cmb(150, 108, 250);
  FStart.Items.Add('Follow the list above');
  FStart.Items.Add('Start again at...');
  FStart.Items.Add('Go on from the last list');
  FStart.OnSelect := @StartChanged;
  FNum := FlatField(Self, S_(150), S_(150), S_(80));
  FNum.Text := '1';
  FNum.OnKeyDown := @EnterKey;
  FlatButton(Self, 'OK', S_(220), S_(200), S_(86), True, mrOk);
  FlatButton(Self, 'Cancel', S_(314), S_(200), S_(86), False, mrCancel);
end;

procedure TDlg.EnterKey(Sender: TObject; var Key: Word; Shift: TShiftState);
begin
  if Key = VK_RETURN then begin ModalResult := mrOk; Key := 0; end;
end;

procedure TDlg.KindChanged(Sender: TObject);
var
  num: Boolean;
begin
  num := FKind.ItemIndex = 1;
  FLblFmt.Visible := num;
  FFmt.Visible := num;
  FLblBullet.Visible := not num;
  FBullet.Visible := not num;
  FLblStart.Visible := num;
  FStart.Visible := num;
  StartChanged(nil);
end;

procedure TDlg.StartChanged(Sender: TObject);
begin
  FNum.Parent.Visible := (FKind.ItemIndex = 1) and (FStart.ItemIndex = 1);
end;

procedure TDlg.Load(const Opt: TListOptions);
var
  i: Integer;
begin
  if Opt.Kind = lkNumber then FKind.ItemIndex := 1 else FKind.ItemIndex := 0;
  FFmt.ItemIndex := Ord(Opt.Fmt);
  FBullet.ItemIndex := 0;
  for i := 0 to High(Bullets) do if Bullets[i] = Opt.Bullet then FBullet.ItemIndex := i;
  if Opt.Start > 0 then begin FStart.ItemIndex := 1; FNum.Text := IntToStr(Opt.Start); end
  else if Opt.Start < 0 then FStart.ItemIndex := 2
  else FStart.ItemIndex := 0;
  KindChanged(nil);
end;

function TDlg.Save(var Opt: TListOptions): Boolean;
var
  n: Integer;
begin
  Result := True;
  if FKind.ItemIndex = 1 then Opt.Kind := lkNumber else Opt.Kind := lkBullet;
  if FFmt.ItemIndex >= 0 then Opt.Fmt := TListFormat(FFmt.ItemIndex);
  if FBullet.ItemIndex >= 0 then Opt.Bullet := Bullets[FBullet.ItemIndex];
  Opt.Start := 0;
  if Opt.Kind = lkNumber then
    case FStart.ItemIndex of
      1:
        begin
          n := StrToIntDef(Trim(FNum.Text), 0);
          if (n < 1) or (n > 99999) then Exit(False);
          Opt.Start := n;
        end;
      2: Opt.Start := -1;
    end;
end;

function ListDialog(Owner: TComponent; var Opt: TListOptions): Boolean;
var
  f: TDlg;
  o: TListOptions;
begin
  Result := False;
  f := TDlg.Create(Owner);
  try
    f.Load(Opt);
    if f.ShowModal = mrOk then
    begin
      CloseFlatPopups;
      o := Opt;
      if f.Save(o) then begin Opt := o; Result := True; end;
    end
    else CloseFlatPopups;
  finally
    f.Free;
  end;
end;

end.
