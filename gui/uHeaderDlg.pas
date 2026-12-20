unit uHeaderDlg;
{$mode objfpc}{$H+}
{ Edit the header and footer: two small editors, with buttons for the page number and page count fields. The window stays open beside
  the document (it is not modal): the formatting buttons and lists of the main window act on the editor that has the caret, which the
  main window learns of by OnPaneEnter and OnPaneState. }

interface

uses
  Classes, Math, StrUtils, SysUtils, Forms, Controls, StdCtrls, ExtCtrls, Graphics, uRich, uRichView, uTheme, uFlat;

type
  THeaderForm = class(TForm)
  private
    FDoc: TRichDoc;
    FHead, FFoot, FActive: TRichView;
    FWhich: TFlatCombo;
    FFirst, FEven: TFlatTool;
    FHeadCap, FFootCap: TLabel;
    FOnPaneEnter, FOnPaneState, FOnChanged: TNotifyEvent;
    procedure Enter(Sender: TObject);
    procedure PaneState(Sender: TObject);
    procedure PaneModified(Sender: TObject);
    procedure PageClick(Sender: TObject);
    procedure CountClick(Sender: TObject);
    procedure AlignClick(Sender: TObject);
    procedure FirstClick(Sender: TObject);
    procedure EvenClick(Sender: TObject);
    procedure CloseClick(Sender: TObject);
    procedure WhichSelect(Sender: TObject);
    procedure ShowKind(k: Integer);
    procedure SetFlags;
  protected
    procedure DoClose(var CloseAction: TCloseAction); override;
  public
    constructor Build(AOwner: TComponent; Doc: TRichDoc);
    property ActiveView: TRichView read FActive;     { the header or footer editor that has the caret }
    property OnPaneEnter: TNotifyEvent read FOnPaneEnter write FOnPaneEnter;
    property OnPaneState: TNotifyEvent read FOnPaneState write FOnPaneState;
    property OnChanged: TNotifyEvent read FOnChanged write FOnChanged;   { the text of a header or footer changed }
  end;

{ the window, shown; it frees itself when closed (the owner is told by its OnClose) }
function OpenHeaderFooter(Owner: TComponent; Doc: TRichDoc): THeaderForm;

implementation

constructor THeaderForm.Build(AOwner: TComponent; Doc: TRichDoc);
var
  w, y: Integer;

  function Pane(const cap: string; story: TRichDoc; out Lbl: TLabel): TRichView;
  begin
    Lbl := FlatLabel(Self, cap, S_(20), y, True);
    Inc(y, S_(26));
    Result := TRichView.Create(Self);
    Result.Parent := Self;
    Result.SetBounds(S_(20), y, w, S_(60));
    Result.AttachDoc(story, True);
    Result.OnEnter := @Enter;
    Result.OnState := @PaneState;
    Result.OnModified := @PaneModified;
    Inc(y, S_(74));
  end;

begin
  inherited CreateNew(AOwner);
  Scaled := False;
  ThemeDialog(Self);
  Caption := 'Header and Footer';
  BorderStyle := bsDialog;
  Position := poOwnerFormCenter;
  FormStyle := fsStayOnTop;
  w := Doc.PageSetup.Width * 96 div 1440 - (Doc.PageSetup.MarginLeft + Doc.PageSetup.MarginRight) * 96 div 1440 + 40;
  w := Max(S_(700), Min(S_(760), w));
  ClientWidth := w + S_(40);
  FDoc := Doc;
  y := S_(14);
  FFirst := TFlatTool.Create(Self);
  FFirst.Parent := Self;
  FFirst.SetBounds(S_(20), y, S_(190), S_(32));
  FFirst.Text := 'Different first page';
  FFirst.Down := Doc.PageSetup.DifferentFirst;
  FFirst.OnClick := @FirstClick;
  FFirst.Text := IfThen(FFirst.Down, #$2611, #$2610) + ' Different first page';
  FEven := TFlatTool.Create(Self);
  FEven.Parent := Self;
  FEven.SetBounds(S_(218), y, S_(250), S_(32));
  FEven.Text := 'Different odd and even pages';
  FEven.Down := Doc.PageSetup.OddEven;
  FEven.OnClick := @EvenClick;
  FEven.Text := IfThen(FEven.Down, #$2611, #$2610) + ' Different odd and even pages';
  FlatLabel(Self, 'Edit', S_(490), y + S_(5), False);
  FWhich := TFlatCombo.Create(Self);
  FWhich.Parent := Self;
  FWhich.SetBounds(S_(530), y, S_(170), S_(32));
  FWhich.Items.Add('All pages');
  FWhich.Items.Add('First page');
  FWhich.Items.Add('Even pages');
  FWhich.ItemIndex := 0;
  FWhich.OnSelect := @WhichSelect;
  Inc(y, S_(46));
  FHead := Pane('Header', Doc.Header, FHeadCap);
  FFoot := Pane('Footer', Doc.Footer, FFootCap);
  FActive := FHead;
  FlatButton(Self, 'Page number', S_(20), y, S_(120), False).OnClick := @PageClick;
  FlatButton(Self, 'Page count', S_(148), y, S_(110), False).OnClick := @CountClick;
  FlatButton(Self, 'Left', S_(276), y, S_(60), False).OnClick := @AlignClick;
  FlatButton(Self, 'Center', S_(342), y, S_(70), False).OnClick := @AlignClick;
  FlatButton(Self, 'Right', S_(418), y, S_(60), False).OnClick := @AlignClick;
  Controls[ControlCount - 3].Tag := 0;
  Controls[ControlCount - 2].Tag := 1;
  Controls[ControlCount - 1].Tag := 2;
  FlatButton(Self, 'Close', w + S_(40) - S_(106), y, S_(86), True).OnClick := @CloseClick;
  ClientHeight := y + S_(50);
end;

procedure THeaderForm.SetFlags;
var
  ps: TPageSetup;
begin
  { the boxes in front of the captions show whether a kind is on }
  FFirst.Text := IfThen(FFirst.Down, #$2611, #$2610) + ' Different first page';
  FEven.Text := IfThen(FEven.Down, #$2611, #$2610) + ' Different odd and even pages';
  FFirst.Invalidate;
  FEven.Invalidate;
  ps := FDoc.PageSetup;
  ps.DifferentFirst := FFirst.Down;
  ps.OddEven := FEven.Down;
  FDoc.PageSetup := ps;
end;

procedure THeaderForm.ShowKind(k: Integer);
const
  Names: array[0..2] of string = ('', ' (first page)', ' (even pages)');
begin
  case k of
    1: begin FHead.AttachDoc(FDoc.HeaderFirst, True); FFoot.AttachDoc(FDoc.FooterFirst, True); end;
    2: begin FHead.AttachDoc(FDoc.HeaderEven, True); FFoot.AttachDoc(FDoc.FooterEven, True); end;
  else
    FHead.AttachDoc(FDoc.Header, True);
    FFoot.AttachDoc(FDoc.Footer, True);
  end;
  FHeadCap.Caption := 'Header' + Names[k];
  FFootCap.Caption := 'Footer' + Names[k];
  FActive := FFoot;
end;

procedure THeaderForm.FirstClick(Sender: TObject);
begin
  FFirst.Down := not FFirst.Down;
  SetFlags;
  if (not FFirst.Down) and (FWhich.ItemIndex = 1) then begin FWhich.ItemIndex := 0; ShowKind(0); end;
end;

procedure THeaderForm.EvenClick(Sender: TObject);
begin
  FEven.Down := not FEven.Down;
  SetFlags;
  if (not FEven.Down) and (FWhich.ItemIndex = 2) then begin FWhich.ItemIndex := 0; ShowKind(0); end;
end;

{ choosing the first page or the even pages to edit turns that kind on }
procedure THeaderForm.WhichSelect(Sender: TObject);
begin
  if (FWhich.ItemIndex = 1) and not FFirst.Down then begin FFirst.Down := True; SetFlags; end;
  if (FWhich.ItemIndex = 2) and not FEven.Down then begin FEven.Down := True; SetFlags; end;
  ShowKind(Max(0, FWhich.ItemIndex));
end;

procedure THeaderForm.Enter(Sender: TObject);
begin
  FActive := Sender as TRichView;
  if Assigned(FOnPaneEnter) then FOnPaneEnter(Self);
end;

procedure THeaderForm.PaneState(Sender: TObject);
begin
  if Assigned(FOnPaneState) and (Sender = FActive) then FOnPaneState(Self);
end;

procedure THeaderForm.PaneModified(Sender: TObject);
begin
  if Assigned(FOnChanged) then FOnChanged(Self);
end;

procedure THeaderForm.CloseClick(Sender: TObject);
begin
  Close;
end;

procedure THeaderForm.DoClose(var CloseAction: TCloseAction);
begin
  CloseFlatPopups;
  CloseAction := caFree;
  inherited DoClose(CloseAction);
end;

procedure THeaderForm.PageClick(Sender: TObject);
begin
  FActive.InsertField(fkPage);
  FActive.SetFocus;
end;

procedure THeaderForm.CountClick(Sender: TObject);
begin
  FActive.InsertField(fkPages);
  FActive.SetFocus;
end;

procedure THeaderForm.AlignClick(Sender: TObject);
begin
  case (Sender as TControl).Tag of
    0: FActive.SetAlign(pgLeft);
    1: FActive.SetAlign(pgCenter);
    2: FActive.SetAlign(pgRight);
  end;
  FActive.SetFocus;
end;

function OpenHeaderFooter(Owner: TComponent; Doc: TRichDoc): THeaderForm;
var
  ow: TCustomForm;
begin
  Result := THeaderForm.Build(Owner, Doc);
  { at the foot of the main window, so that the lists that drop down from its toolbar (fonts, sizes) are not hidden by it }
  if Owner is TCustomForm then
  begin
    ow := TCustomForm(Owner);
    Result.Position := poDesigned;
    Result.Left := ow.Left + Max(0, (ow.Width - Result.Width) div 2);
    Result.Top := Max(0, ow.Top + ow.Height - Result.Height - S_(36));
  end;
  Result.Show;
  Result.FHead.SetFocus;
end;

end.
