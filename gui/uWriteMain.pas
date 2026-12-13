unit uWriteMain;
{$mode objfpc}{$H+}
{ The mkwrite main window: menu, formatting toolbar, the page view and a status bar. }

interface

uses
  Classes, SysUtils, Forms, Controls, Graphics, Dialogs, Menus, ExtCtrls, StdCtrls, Buttons, ComCtrls, LCLType,
  Math, uRich, uOdt, uRichView, uPageDlg, uHeaderDlg;

type
  TCommand = (cmNew, cmOpen, cmSave, cmSaveAs, cmPageSetup, cmHeaderFooter, cmQuit, cmUndo, cmRedo, cmCut, cmCopy, cmPaste, cmSelectAll,
    cmBold, cmItalic, cmUnderline, cmStrike, cmLeft, cmCenter, cmRight, cmIndent, cmOutdent, cmNormal, cmH1, cmH2, cmH3, cmPageBreak);

  TMainForm = class(TForm)
  private
    FView: TRichView;
    FBar: TPanel;
    FFont: TComboBox;
    FSize: TComboBox;
    FStyle: TComboBox;
    FCharStyle: TComboBox;
    FStatus: TStatusBar;
    FBtn: array[TCommand] of TSpeedButton;
    FFileName: string;
    FModified: Boolean;
    FSyncing: Boolean;
    procedure AddMenu(Menu0: TMenuItem; const Cap: string; Cmd: TCommand; Key: Word; Shift: TShiftState);
    procedure BuildMenus;
    procedure BuildToolbar;
    function AddButton(const Cap, Tip: string; Cmd: TCommand; Toggle: Boolean; Group: Integer): TSpeedButton;
    procedure MenuClick(Sender: TObject);
    procedure ButtonClick(Sender: TObject);
    procedure Run(Cmd: TCommand);
    procedure FontSelect(Sender: TObject);
    procedure SizeSelect(Sender: TObject);
    procedure StyleSelect(Sender: TObject);
    procedure CharStyleSelect(Sender: TObject);
    procedure RefreshStyles;
    procedure ViewState(Sender: TObject);
    procedure HeaderFooterRequest(Sender: TObject);
    procedure ViewModified(Sender: TObject);
    procedure UpdateTitle;
    function ConfirmDiscard: Boolean;
    procedure OpenFile(const Fn: string);
    function SaveFile(const Fn: string): Boolean;
    function DoSave(AsNew: Boolean): Boolean;
    procedure DoClose(Sender: TObject; var CanClose: Boolean);
    procedure LoadDemo;
  public
    constructor Create(AOwner: TComponent); override;
  end;

implementation


constructor TMainForm.Create(AOwner: TComponent);
begin
  inherited CreateNew(AOwner);
  Caption := 'mkwrite';
  Width := 1000;
  Height := 760;
  Position := poScreenCenter;
  KeyPreview := False;
  FStatus := TStatusBar.Create(Self);
  FStatus.Parent := Self;
  FStatus.SimplePanel := True;
  BuildToolbar;
  FView := TRichView.Create(Self);
  FView.Parent := Self;
  FView.Align := alClient;
  FView.OnState := @ViewState;
  FView.OnModified := @ViewModified;
  FView.OnHeaderFooter := @HeaderFooterRequest;
  BuildMenus;
  OnCloseQuery := @DoClose;
  if (ParamCount >= 1) and (ParamStr(1) = '--demo') then LoadDemo
  else if ParamCount >= 1 then OpenFile(ParamStr(1));
  FModified := False;
  UpdateTitle;
  ViewState(nil);
  ActiveControl := FView;
end;

{ ----- menus }

procedure TMainForm.AddMenu(Menu0: TMenuItem; const Cap: string; Cmd: TCommand; Key: Word; Shift: TShiftState);
var
  mi: TMenuItem;
begin
  mi := TMenuItem.Create(Self);
  mi.Caption := Cap;
  mi.Tag := Ord(Cmd);
  if Key <> 0 then mi.ShortCut := ShortCut(Key, Shift);
  mi.OnClick := @MenuClick;
  Menu0.Add(mi);
end;

procedure TMainForm.BuildMenus;
var
  mm: TMainMenu;
  m: TMenuItem;

  function Top(const Cap: string): TMenuItem;
  begin
    Result := TMenuItem.Create(Self);
    Result.Caption := Cap;
    mm.Items.Add(Result);
  end;

  procedure Sep(Menu0: TMenuItem);
  var s: TMenuItem;
  begin
    s := TMenuItem.Create(Self);
    s.Caption := '-';
    Menu0.Add(s);
  end;

begin
  mm := TMainMenu.Create(Self);
  Menu := mm;
  m := Top('&File');
  AddMenu(m, '&New', cmNew, VK_N, [ssCtrl]);
  AddMenu(m, '&Open...', cmOpen, VK_O, [ssCtrl]);
  AddMenu(m, '&Save', cmSave, VK_S, [ssCtrl]);
  AddMenu(m, 'Save &As...', cmSaveAs, VK_S, [ssCtrl, ssShift]);
  Sep(m);
  AddMenu(m, 'Page Se&tup...', cmPageSetup, 0, []);
  AddMenu(m, '&Header and Footer...', cmHeaderFooter, 0, []);
  Sep(m);
  AddMenu(m, '&Quit', cmQuit, VK_Q, [ssCtrl]);
  m := Top('&Edit');
  AddMenu(m, '&Undo', cmUndo, VK_Z, [ssCtrl]);
  AddMenu(m, '&Redo', cmRedo, VK_Y, [ssCtrl]);
  Sep(m);
  AddMenu(m, 'Cu&t', cmCut, VK_X, [ssCtrl]);
  AddMenu(m, '&Copy', cmCopy, VK_C, [ssCtrl]);
  AddMenu(m, '&Paste', cmPaste, VK_V, [ssCtrl]);
  Sep(m);
  AddMenu(m, 'Select &All', cmSelectAll, VK_A, [ssCtrl]);
  m := Top('F&ormat');
  AddMenu(m, '&Bold', cmBold, VK_B, [ssCtrl]);
  AddMenu(m, '&Italic', cmItalic, VK_I, [ssCtrl]);
  AddMenu(m, '&Underline', cmUnderline, VK_U, [ssCtrl]);
  AddMenu(m, '&Strikethrough', cmStrike, VK_5, [ssCtrl]);
  Sep(m);
  AddMenu(m, 'Align &Left', cmLeft, VK_L, [ssCtrl]);
  AddMenu(m, 'Align &Center', cmCenter, VK_E, [ssCtrl]);
  AddMenu(m, 'Align &Right', cmRight, VK_R, [ssCtrl]);
  Sep(m);
  AddMenu(m, 'Increase Indent', cmIndent, VK_M, [ssCtrl]);
  AddMenu(m, 'Decrease Indent', cmOutdent, VK_M, [ssCtrl, ssShift]);
  Sep(m);
  AddMenu(m, 'Normal Text', cmNormal, VK_0, [ssCtrl, ssAlt]);
  AddMenu(m, 'Heading 1', cmH1, VK_1, [ssCtrl, ssAlt]);
  AddMenu(m, 'Heading 2', cmH2, VK_2, [ssCtrl, ssAlt]);
  AddMenu(m, 'Heading 3', cmH3, VK_3, [ssCtrl, ssAlt]);
  Sep(m);
  AddMenu(m, 'Page Break Before', cmPageBreak, VK_RETURN, [ssCtrl]);
end;

procedure TMainForm.MenuClick(Sender: TObject);
begin
  Run(TCommand((Sender as TMenuItem).Tag));
end;

procedure TMainForm.ButtonClick(Sender: TObject);
begin
  Run(TCommand((Sender as TSpeedButton).Tag));
  FView.SetFocus;
end;

procedure TMainForm.Run(Cmd: TCommand);
var
  ps: TPageSetup;
begin
  case Cmd of
    cmNew: if ConfirmDiscard then begin FView.NewDocument; FFileName := ''; FModified := False; UpdateTitle; end;
    cmOpen:
      if ConfirmDiscard then
        with TOpenDialog.Create(Self) do
        try
          Filter := 'OpenDocument text|*.odt|Text files|*.txt;*.text|All files|*';
          if Execute then OpenFile(FileName);
        finally
          Free;
        end;
    cmSave: DoSave(False);
    cmSaveAs: DoSave(True);
    cmPageSetup:
      begin
        ps := FView.Doc.PageSetup;
        if PageSetupDialog(Self, ps) then
        begin
          FView.Doc.PageSetup := ps;
          FView.PageSetupChanged;
        end;
      end;
    cmHeaderFooter: EditHeaderFooter(Self, FView.Doc);
    cmQuit: Close;
    cmUndo: FView.Undo;
    cmRedo: FView.Redo;
    cmCut: FView.CutToClipboard;
    cmCopy: FView.CopyToClipboard;
    cmPaste: FView.PasteFromClipboard;
    cmSelectAll: FView.SelectAll;
    cmBold: FView.ToggleFlag(ffBold);
    cmItalic: FView.ToggleFlag(ffItalic);
    cmUnderline: FView.ToggleFlag(ffUnderline);
    cmStrike: FView.ToggleFlag(ffStrike);
    cmLeft: FView.SetAlign(pgLeft);
    cmCenter: FView.SetAlign(pgCenter);
    cmRight: FView.SetAlign(pgRight);
    cmIndent: FView.ChangeIndent(720);
    cmOutdent: FView.ChangeIndent(-720);
    cmNormal: FView.SetParaStyleName('Normal');
    cmH1: FView.SetParaStyleName('Heading 1');
    cmH2: FView.SetParaStyleName('Heading 2');
    cmH3: FView.SetParaStyleName('Heading 3');
    cmPageBreak: FView.TogglePageBreakBefore;
  end;
  ViewState(nil);
end;

{ ----- toolbar }

function TMainForm.AddButton(const Cap, Tip: string; Cmd: TCommand; Toggle: Boolean; Group: Integer): TSpeedButton;
var
  x: Integer;
begin
  Result := TSpeedButton.Create(Self);
  Result.Parent := FBar;
  x := 0;
  if FBar.ControlCount > 1 then x := FBar.Controls[FBar.ControlCount - 2].Left + FBar.Controls[FBar.ControlCount - 2].Width;
  Result.SetBounds(Max(x + 2, 4), 4, 28, 26);
  Result.Caption := Cap;
  Result.Hint := Tip;
  Result.ShowHint := True;
  Result.Flat := True;
  Result.Tag := Ord(Cmd);
  if Toggle then begin Result.GroupIndex := Group; Result.AllowAllUp := True; end;
  Result.OnClick := @ButtonClick;
  FBtn[Cmd] := Result;
end;

procedure TMainForm.BuildToolbar;
var
  i, x: Integer;
  b: TSpeedButton;
begin
  FBar := TPanel.Create(Self);
  FBar.Parent := Self;
  FBar.Align := alTop;
  FBar.Height := 36;
  FBar.BevelOuter := bvNone;
  x := 6;
  FStyle := TComboBox.Create(Self);
  FStyle.Parent := FBar;
  FStyle.SetBounds(x, 5, 130, 26);
  FStyle.Style := csDropDownList;
  FStyle.OnSelect := @StyleSelect;
  Inc(x, 136);
  FCharStyle := TComboBox.Create(Self);
  FCharStyle.Parent := FBar;
  FCharStyle.SetBounds(x, 5, 130, 26);
  FCharStyle.Style := csDropDownList;
  FCharStyle.OnSelect := @CharStyleSelect;
  Inc(x, 136);
  FFont := TComboBox.Create(Self);
  FFont.Parent := FBar;
  FFont.SetBounds(x, 5, 200, 26);
  FFont.Style := csDropDown;
  FFont.Items.Assign(Screen.Fonts);
  FFont.OnSelect := @FontSelect;
  Inc(x, 206);
  FSize := TComboBox.Create(Self);
  FSize.Parent := FBar;
  FSize.SetBounds(x, 5, 84, 26);
  FSize.Items.CommaText := '8,9,10,11,12,14,16,18,20,24,28,36,48,72';
  FSize.OnSelect := @SizeSelect;
  FSize.OnEditingDone := @SizeSelect;
  Inc(x, 94);
  b := AddButton('B', 'Bold (Ctrl+B)', cmBold, True, 1);   b.Left := x; b.Font.Style := [fsBold];      Inc(x, 30);
  b := AddButton('I', 'Italic (Ctrl+I)', cmItalic, True, 2); b.Left := x; b.Font.Style := [fsItalic];   Inc(x, 30);
  b := AddButton('U', 'Underline (Ctrl+U)', cmUnderline, True, 3); b.Left := x; b.Font.Style := [fsUnderline]; Inc(x, 30);
  b := AddButton('S', 'Strikethrough (Ctrl+5)', cmStrike, True, 4); b.Left := x; b.Font.Style := [fsStrikeOut]; Inc(x, 38);
  b := AddButton('L', 'Align left (Ctrl+L)', cmLeft, True, 5);   b.Left := x; Inc(x, 30);
  b := AddButton('C', 'Center (Ctrl+E)', cmCenter, True, 5);     b.Left := x; Inc(x, 30);
  b := AddButton('R', 'Align right (Ctrl+R)', cmRight, True, 5); b.Left := x;
  for i := 0 to FBar.ControlCount - 1 do FBar.Controls[i].Top := 5;
end;

procedure TMainForm.FontSelect(Sender: TObject);
begin
  if FSyncing or (FFont.Text = '') then Exit;
  FView.ApplyMod(PropsFont(FFont.Text));
  FView.SetFocus;
end;

procedure TMainForm.SizeSelect(Sender: TObject);
var
  v: Double;
begin
  if FSyncing then Exit;
  if TryStrToFloat(StringReplace(FSize.Text, ',', '.', []), v, DefaultFormatSettings) and (v >= 1) and (v <= 400) then
  begin
    FView.ApplyMod(PropsSize(Round(v * 2)));
    if Sender = FSize then if FSize.Focused then FView.SetFocus;
  end;
end;

procedure TMainForm.StyleSelect(Sender: TObject);
begin
  if FSyncing or (FStyle.ItemIndex < 0) then Exit;
  FView.SetParaStyleName(FStyle.Items[FStyle.ItemIndex]);
  FView.SetFocus;
end;

procedure TMainForm.CharStyleSelect(Sender: TObject);
begin
  if FSyncing or (FCharStyle.ItemIndex < 0) then Exit;
  if FCharStyle.ItemIndex = 0 then FView.SetCharStyleName('')
  else FView.SetCharStyleName(FCharStyle.Items[FCharStyle.ItemIndex]);
  FView.SetFocus;
end;

{ fill the style pickers from the document's style sheet }
procedure TMainForm.RefreshStyles;
var
  i: Integer;
  d: TRichDoc;
  ps, cs: TStringList;
begin
  d := FView.Doc;
  ps := TStringList.Create;
  cs := TStringList.Create;
  try
    cs.Add('(no character style)');
    for i := 0 to d.StyleCount - 1 do
      if d.StyleAt(i).Kind = skParagraph then ps.Add(d.StyleAt(i).Name) else cs.Add(d.StyleAt(i).Name);
    if ps.Text <> FStyle.Items.Text then FStyle.Items.Assign(ps);
    if cs.Text <> FCharStyle.Items.Text then FCharStyle.Items.Assign(cs);
  finally
    ps.Free;
    cs.Free;
  end;
end;

{ ----- state }

procedure TMainForm.ViewState(Sender: TObject);
var
  a: TCharAttrs;
  st: TParaStyle;
  c: TDocPos;
  i, words: Integer;
  t: UnicodeString;
  inWord: Boolean;
begin
  a := FView.CurrentAttrs;
  st := FView.CurrentStyle;
  FSyncing := True;
  try
    FBtn[cmBold].Down := ffBold in a.Flags;
    FBtn[cmItalic].Down := ffItalic in a.Flags;
    FBtn[cmUnderline].Down := ffUnderline in a.Flags;
    FBtn[cmStrike].Down := ffStrike in a.Flags;
    FBtn[cmLeft].Down := st.Align = pgLeft;
    FBtn[cmCenter].Down := st.Align = pgCenter;
    FBtn[cmRight].Down := st.Align = pgRight;
    RefreshStyles;
    FStyle.ItemIndex := FStyle.Items.IndexOf(FView.CurrentStyleName);
    if FView.CurrentCharStyleName = '' then FCharStyle.ItemIndex := 0
    else FCharStyle.ItemIndex := FCharStyle.Items.IndexOf(FView.CurrentCharStyleName);
    if not FFont.Focused then FFont.Text := a.FontName;
    if not FSize.Focused then
      if Odd(a.SizeHalfPt) then FSize.Text := FormatFloat('0.0', a.SizeHalfPt / 2) else FSize.Text := IntToStr(a.SizeHalfPt div 2);
  finally
    FSyncing := False;
  end;
  c := FView.Caret;
  t := FView.Doc.PlainText;
  words := 0;
  inWord := False;
  for i := 1 to Length(t) do
    if (t[i] = ' ') or (t[i] = #10) then inWord := False
    else if not inWord then begin inWord := True; Inc(words); end;
  FStatus.SimpleText := Format('Page %d of %d    Paragraph %d, column %d    %d words', [FView.CaretPage, FView.PageCount, c.Para + 1, c.Offset + 1, words]);
end;

procedure TMainForm.HeaderFooterRequest(Sender: TObject);
begin
  Run(cmHeaderFooter);
end;

procedure TMainForm.ViewModified(Sender: TObject);
begin
  if not FModified then begin FModified := True; UpdateTitle; end;
end;

procedure TMainForm.UpdateTitle;
var
  n: string;
begin
  if FFileName = '' then n := 'Untitled' else n := ExtractFileName(FFileName);
  if FModified then n := n + ' *';
  Caption := n + ' - mkwrite';
end;

{ ----- files (plain text for now) }

function TMainForm.ConfirmDiscard: Boolean;
begin
  Result := True;
  if not FModified then Exit;
  case MessageDlg('mkwrite', 'Save changes first?', mtConfirmation, [mbYes, mbNo, mbCancel], 0) of
    mrYes: Result := DoSave(False);
    mrNo: Result := True;
  else
    Result := False;
  end;
end;

procedure TMainForm.OpenFile(const Fn: string);
var
  sl: TStringList;
  warns: TStringList;
begin
  sl := TStringList.Create;
  warns := TStringList.Create;
  try
    try
      if LowerCase(ExtractFileExt(Fn)) = '.odt' then
      begin
        LoadOdt(FView.Doc, Fn, warns);
        FView.DocumentReplaced;
      end
      else
      begin
        sl.LoadFromFile(Fn);
        FView.Doc.ResetStyles;
        FView.LoadText(UTF8Decode(StringReplace(sl.Text, LineEnding, #10, [rfReplaceAll])));
      end;
    except
      on E: Exception do begin ShowMessage('Cannot open ' + Fn + ': ' + E.Message); Exit; end;
    end;
    if warns.Count > 0 then
      ShowMessage('Opened ' + ExtractFileName(Fn) + ', but not everything could be kept:' + LineEnding + LineEnding + warns.Text);
  finally
    sl.Free;
    warns.Free;
  end;
  FFileName := Fn;
  FModified := False;
  UpdateTitle;
end;

function TMainForm.SaveFile(const Fn: string): Boolean;
var
  sl: TStringList;
begin
  Result := False;
  try
    if LowerCase(ExtractFileExt(Fn)) = '.odt' then SaveOdt(FView.Doc, Fn)
    else
    begin
      sl := TStringList.Create;
      try
        sl.Text := UTF8Encode(FView.Doc.PlainText);
        sl.SaveToFile(Fn);
      finally
        sl.Free;
      end;
    end;
  except
    on E: Exception do begin ShowMessage('Cannot save ' + Fn + ': ' + E.Message); Exit; end;
  end;
  FFileName := Fn;
  FModified := False;
  UpdateTitle;
  Result := True;
end;

function TMainForm.DoSave(AsNew: Boolean): Boolean;
begin
  if AsNew or (FFileName = '') then
    with TSaveDialog.Create(Self) do
    try
      Filter := 'OpenDocument text|*.odt|Plain text (formatting is lost)|*.txt|All files|*';
      DefaultExt := 'odt';
      if not Execute then Exit(False);
      Result := SaveFile(FileName);
    finally
      Free;
    end
  else
    Result := SaveFile(FFileName);
end;

{ a formatted sample document: mkwrite --demo }
procedure TMainForm.LoadDemo;
var
  d: TRichDoc;
  a, f: TRunFormat;
  e: TDocPos;
  s: TStyleDef;
  m: TParaProps;
  q: Integer;
begin
  d := FView.Doc;
  a := EmptyFormat;
  { styles of our own: a Bible quote with a reference part, and a dictionary entry with a headword }
  s := Default(TStyleDef);
  s.Name := 'Bible Quote'; s.BasedOn := 'Quote'; s.NextStyle := 'Normal'; s.Role := 'bible-quote';
  d.DefineStyle(s);
  s := Default(TStyleDef);
  s.Name := 'Bible Reference'; s.Kind := skCharacter; s.Role := 'bible-reference';
  s.Char.Has := [cfBold, cfColor]; s.Char.Flags := [ffBold]; s.Char.Color := $0000A0;
  d.DefineStyle(s);
  s := Default(TStyleDef);
  s.Name := 'Dictionary Entry'; s.BasedOn := 'Normal'; s.Role := 'dictionary-entry';
  s.Para.Has := [pfLeft, pfFirst]; s.Para.V.LeftIndent := 360; s.Para.V.FirstIndent := -360;
  d.DefineStyle(s);
  s := Default(TStyleDef);
  s.Name := 'Headword'; s.Kind := skCharacter; s.Role := 'headword';
  s.Char.Has := [cfBold]; s.Char.Flags := [ffBold];
  d.DefineStyle(s);

  e := d.InsertText(DocPos(0, 0), 'A word processor in Pascal'#10, a);
  e := d.InsertText(e, 'Styles'#10, a);
  e := d.InsertText(e, 'This is plain text, ', a);
  f := a; f.Style := 'Strong';
  e := d.InsertText(e, 'strong text', f);
  f := a; f.Style := 'Emphasis';
  e := d.InsertText(e, ', emphasized text', f);
  f := a; f.Props := PropsFlag(ffUnderline, True);
  e := d.InsertText(e, ', directly underlined text', f);
  f := a; f.Props := OverlayChar(PropsSize(32), PropsColor($0000C0), []);
  e := d.InsertText(e, ', and big red text', f);
  e := d.InsertText(e, ' all wrapped onto the lines of the page. Every paragraph here knows its style, so changing Heading 1 or Quote restyles all of it.'#10, a);
  e := d.InsertText(e, 'Seek ye first the kingdom of God, and his righteousness; and all these things shall be added unto you. Matthew 6:33 KJV'#10, a);
  e := d.InsertText(e, 'serendipity (n.) the occurrence of events by chance in a happy way.'#10, a);
  e := d.InsertText(e, 'A centered line', a);
  d.SetParaStyle(0, 0, 'Title');
  d.SetParaStyle(1, 1, 'Heading 1');
  d.SetParaStyle(3, 3, 'Bible Quote');
  q := Length('Seek ye first the kingdom of God, and his righteousness; and all these things shall be added unto you. ');
  d.SetCharStyle(DocPos(3, q), DocPos(3, d.ParaLength(3)), 'Bible Reference');
  d.SetParaStyle(4, 4, 'Dictionary Entry');
  d.SetCharStyle(DocPos(4, 0), DocPos(4, 11), 'Headword');
  d.ApplyPara(5, 5, ParaAlign(pgCenter));
  m := Default(TParaProps);
  m.Has := [pfBreak];
  m.V.BreakBefore := True;
  d.ApplyPara(5, 5, m);
  d.Header.InsertText(DocPos(0, 0), 'A word processor in Pascal', EmptyFormat);
  d.Header.ApplyPara(0, 0, ParaAlign(pgRight));
  d.Footer.InsertText(DocPos(0, 0), 'Page ', EmptyFormat);
  d.Footer.InsertField(DocPos(0, 5), fkPage, EmptyFormat);
  d.Footer.InsertText(DocPos(0, 6), ' of ', EmptyFormat);
  d.Footer.InsertField(DocPos(0, 10), fkPages, EmptyFormat);
  d.Footer.ApplyPara(0, 0, ParaAlign(pgCenter));
  d.ClearUndo;
end;

procedure TMainForm.DoClose(Sender: TObject; var CanClose: Boolean);
begin
  CanClose := ConfirmDiscard;
end;

end.
