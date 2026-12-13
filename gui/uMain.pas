unit uMain;
{$mode objfpc}{$H+}
{ mkwrite - the GUI front end of mkedit: a menu bar, a tab for every file, the editor panes (QEdit's windows) with
  line numbers, scroll bars and the mouse, a status bar. Everything is drawn with BGRABitmap on BGRAVirtualScreen
  controls, like mkbible. The editing itself is the mkedit core (uApp); this unit shows it. }

interface

uses
  Classes, SysUtils, StrUtils, Graphics, Forms, Controls, StdCtrls, ExtCtrls, Menus, Clipbrd, LCLType, Math, Types,
  Dialogs, BGRABitmap, BGRABitmapTypes, BGRAVirtualScreen,
  uTheme, uDialogs, uKeyDefs, uKeyMap, uText, uCP437, uDoc, uDefs, uHelpData, uApp, uGuiApp;

type
  TMenuItemDef = record
    Cap, Hint: String;
    Cmd: TCmd;
    G: Integer;              { a command of this program's own (see DoGuiCmd) when not 0 }
    Hot: Char;
    Sep: Boolean;
  end;
  TMenuDef = record
    Title: String;
    Hot: Char;
    Items: array of TMenuItemDef;
  end;

  TCmdLine = record
    Files: TStringList;
    Dark, Light: Boolean;
    Width, Height: Integer;
    MenuN: Integer;
    Dialog, ScreenShot, DumpFile, Keys, Mouse: String;
    Answers: TStringList;
    SaveSettings: Boolean;
    WaitSec: Integer;
    GotoLine: Int64;
  end;

  TMainForm = class(TForm)
  public
    App: TGuiApp;
    Cmd: TCmdLine;
    Theme, LightT, DarkT: TTheme;
    Dark: Boolean;
    MenuBar, TabBar, Editor, StatusBar, Drop: TBGRAVirtualScreen;
    CaretTimer, ScriptTimer, SaveTimer: TTimer;
    CaretOn: Boolean;
    Mz: TBGRABitmap;
    SansName, MonoName: String;
    FontPx: Integer;
    CharW: Double;
    LineH, GutterW, SbW: Integer;
    { menus }
    MenuDefs: array of TMenuDef;
    NVis: Integer;      { the menus shown in the bar: MenuDefs has more: the hidden Quit and Print menus that only Alt+Q and Alt+P open }
    MenuRects: array of TRect;
    MenuActive: Boolean;
    MenuOpen, MenuItem, MenuHover: Integer;
    DropRects: array of TRect;
    { tabs }
    TabRects, CloseRects: array of TRect;
    TabHover, CloseHover: Integer;
    PlusRect: TRect;
    { mouse }
    SelDragging: Boolean;
    DragPane: Integer;
    SbDrag: Integer;
    LastClickTick: QWord;
    ClickCount: Integer;
    Ctx: TPopupMenu;
    constructor Create(TheOwner: TComponent); override;
    destructor Destroy; override;
    procedure BuildMenus;
    procedure ApplyFont;
    procedure ApplyTheme;
    procedure LoadColors;
    procedure SaveColors;
    procedure SaveSettings;
    procedure UpdateView;
    procedure AfterKey;
    procedure Feed(const K: TKey);
    procedure RedrawAll;
    procedure FormKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
    procedure FormUTF8KeyPress(Sender: TObject; var UTF8Key: TUTF8Char);
    procedure FormCloseQuery(Sender: TObject; var CanClose: Boolean);
    procedure FormShowOnce(Sender: TObject);
    procedure FormResizeEvt(Sender: TObject);
    procedure CaretTick(Sender: TObject);
    procedure ScriptTick(Sender: TObject);
    procedure SaveTick(Sender: TObject);
    procedure EditorRedraw(Sender: TObject; Bitmap: TBGRABitmap);
    procedure DrawPane(Bitmap: TBGRABitmap; I: Integer);
    function DisplayCells(const S: String; ALeft, Cols: Integer): String;
    function PaneAt(Y: Integer): Integer;
    procedure HitText(Pane, X, Y: Integer; out Ln: Int64; out Col: Integer);
    procedure EditorMouseDown(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
    procedure EditorMouseMove(Sender: TObject; Shift: TShiftState; X, Y: Integer);
    procedure EditorMouseUp(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
    procedure EditorWheel(Sender: TObject; Shift: TShiftState; WheelDelta: Integer; MousePos: TPoint; var Handled: Boolean);
    procedure ScrollPane(Pane: Integer; Lines: Int64);
    procedure ScrollTo(Pane: Integer; Frac: Double);
    function SbRect(Pane: Integer): TRect;
    function ThumbRect(Pane: Integer): TRect;
    procedure CtxClick(Sender: TObject);
    procedure TabBarRedraw(Sender: TObject; Bitmap: TBGRABitmap);
    procedure TabMouseMove(Sender: TObject; Shift: TShiftState; X, Y: Integer);
    procedure TabMouseLeave(Sender: TObject);
    procedure TabMouseUp(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
    procedure StatusRedraw(Sender: TObject; Bitmap: TBGRABitmap);
    procedure MenuBarRedraw(Sender: TObject; Bitmap: TBGRABitmap);
    procedure MenuBarMouseMove(Sender: TObject; Shift: TShiftState; X, Y: Integer);
    procedure MenuBarMouseLeave(Sender: TObject);
    procedure MenuBarMouseUp(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
    procedure DropRedraw(Sender: TObject; Bitmap: TBGRABitmap);
    procedure DropMouseMove(Sender: TObject; Shift: TShiftState; X, Y: Integer);
    procedure DropMouseUp(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
    procedure OpenMenu(Idx: Integer);
    procedure CloseMenu;
    procedure MenuExecute(M, I: Integer);
    procedure MenuKey(var Key: Word; Shift: TShiftState);
    procedure CoreMenu(Idx: Integer);
    procedure CoreColors(Sender: TObject);
    procedure CoreRefresh(Sender: TObject);
    procedure DoGuiCmd(G: Integer);
    procedure SetKeymap(const AName: String);
    procedure FontStep(Delta: Integer);
    procedure CloseTab(I: Integer);
    procedure UpdateTitle;
  end;

var
  CmdLineGlobal: TCmdLine;

procedure ParseCommandLine(var C: TCmdLine);

implementation

var
  TimingOn: Boolean = False;
  TimingT0: QWord = 0;

{ MKWRITE_TIMING=1: append the milliseconds since start at the main start-up steps to mkwrite-timing.log in the
  temp folder (to find what makes the start slow) }
procedure Tm(const What: String);
var
  F: TextFile;
  Fn: String;
begin
  if not TimingOn then Exit;
  Fn := IncludeTrailingPathDelimiter(GetTempDir(False)) + 'mkwrite-timing.log';
  try
    AssignFile(F, Fn);
    if FileExists(Fn) then Append(F) else Rewrite(F);
    WriteLn(F, (GetTickCount64 - TimingT0):6, ' ms  ', What);
    CloseFile(F);
  except
  end;
end;

const
  gFontBigger = 1; gFontSmaller = 2; gFontPick = 3; gColorsPick = 4; gTheme = 5; gLineNums = 6;
  gKeymapQ = 7; gKeymapC = 8; gKeys = 9; gAbout = 10; gFullscreen = 12; gFontReset = 13;

function PickFont(const Cands: array of String; const Fallback: String): String;
var
  I: Integer;
begin
  for I := 0 to High(Cands) do
    if Screen.Fonts.IndexOf(Cands[I]) >= 0 then Exit(Cands[I]);
  Result := Fallback;
end;

procedure ParseCommandLine(var C: TCmdLine);
var
  I: Integer;
  A, S: String;
  P: Integer;
begin
  C.Files := TStringList.Create;
  C.Answers := TStringList.Create;
  C.Dark := False; C.Light := False; C.Width := 0; C.Height := 0; C.MenuN := -1;
  C.Dialog := ''; C.ScreenShot := ''; C.DumpFile := ''; C.Keys := ''; C.Mouse := ''; C.SaveSettings := False; C.WaitSec := 0; C.GotoLine := 0;
  I := 1;
  while I <= ParamCount do
    begin
    A := ParamStr(I);
    if A = '--dark' then C.Dark := True
    else if A = '--light' then C.Light := True
    else if (A = '--size') and (I < ParamCount) then
      begin
      Inc(I);
      S := LowerCase(ParamStr(I));
      P := Pos('x', S);
      if P > 0 then begin C.Width := StrToIntDef(Copy(S, 1, P - 1), 0); C.Height := StrToIntDef(Copy(S, P + 1, 9), 0); end;
      end
    else if (A = '--menu') and (I < ParamCount) then begin Inc(I); C.MenuN := StrToIntDef(ParamStr(I), -1); end
    else if (A = '--dialog') and (I < ParamCount) then begin Inc(I); C.Dialog := ParamStr(I); end
    else if (A = '--keys') and (I < ParamCount) then begin Inc(I); C.Keys := ParamStr(I); end
    else if A = '--save-settings' then C.SaveSettings := True
    else if (A = '--wait') and (I < ParamCount) then begin Inc(I); C.WaitSec := StrToIntDef(ParamStr(I), 0); end
    else if (A = '--mouse') and (I < ParamCount) then begin Inc(I); C.Mouse := ParamStr(I); end
    else if (A = '--answer') and (I < ParamCount) then begin Inc(I); C.Answers.Add(ParamStr(I)); end
    else if (A = '--screenshot') and (I < ParamCount) then begin Inc(I); C.ScreenShot := ParamStr(I); end
    else if (A = '--dump') and (I < ParamCount) then begin Inc(I); C.DumpFile := ParamStr(I); end
    else if (Length(A) > 1) and (A[1] = '+') and (StrToInt64Def(Copy(A, 2, MaxInt), -1) >= 0) then
      C.GotoLine := StrToInt64Def(Copy(A, 2, MaxInt), 0)
    else if (A = '--version') or (A = '-V') then begin WriteLn('mkwrite ', VERSION); Halt(0); end
    else if (A = '--help') or (A = '-h') then
      begin
      WriteLn('mkwrite - the graphical mkedit');
      WriteLn('usage: mkwrite [+LINE] [--dark|--light] [--size WxH] [file]...');
      WriteLn('  --keys "C-k s ENTER ..."   feed keys, then --screenshot FILE.png / --dump FILE.txt and quit (for tests)');
      WriteLn('  --answer TEXT              a canned reply for the next dialog (repeatable; find: pattern^replacement^options)');
      WriteLn('  --mouse "p:L:C d:L:C w:L:C l:L"   press, drag, select a word, select a line (line, column from 0; for tests)');
      WriteLn('  --menu N / --dialog find|replace|font|colors|keys|about   show a menu or dialog (for screenshots)');
      Halt(0);
      end
    else C.Files.Add(A);
    Inc(I);
    end;
end;

{ ------------------------------------------------------------------ construction }

constructor TMainForm.Create(TheOwner: TComponent);
var
  I, N, P: Integer;
  Ent: String;
begin
  TimingOn := GetEnvironmentVariable('MKWRITE_TIMING') <> '';
  TimingT0 := GetTickCount64;
  inherited CreateNew(TheOwner);
  Tm('--- start ---');
  Tm('form created');
  Cmd := CmdLineGlobal;
  Scaled := False;
  try
    Application.Icon.LoadFromResourceName(HInstance, 'MAINICON');
    Icon.Assign(Application.Icon);
  except
    { no built-in icon }
  end;
  Caption := 'mkwrite';
  Sc := Max(1.0, Screen.PixelsPerInch / 96);
  KeyPreview := True;
  OnKeyDown := @FormKeyDown;
  OnUTF8KeyPress := @FormUTF8KeyPress;
  OnCloseQuery := @FormCloseQuery;
  OnResize := @FormResizeEvt;
  Mz := TBGRABitmap.Create(1, 1);
  Tm('before fonts');
  SansName := PickFont(['Lato', 'Segoe UI', 'Cantarell', 'Noto Sans', 'DejaVu Sans', 'Arial'], 'sans');
  { the editor core with its GUI front end; the config file is read now }
  App := TGuiApp.Create;
  App.OwnerForm := Self;
  App.OnRefresh := @CoreRefresh;
  App.OnMenu := @CoreMenu;
  App.OnColors := @CoreColors;
  App.Answers.Assign(Cmd.Answers);
  Tm('app created');
  App.LoadConfig;
  Tm('config loaded');
  Dark := App.gDark;
  if Cmd.Dark then Dark := True;
  if Cmd.Light then Dark := False;
  FontPx := S_(Max(9, App.gSize));
  LightT := LightTheme;
  DarkT := DarkTheme;
  LoadColors;
  Width := S_(1180); Height := S_(780);
  if (App.gWinW > 0) and (App.gWinH > 0) then begin Width := App.gWinW; Height := App.gWinH; end;
  if (Cmd.Width > 0) and (Cmd.Height > 0) then begin Width := Cmd.Width; Height := Cmd.Height; end;
  Position := poScreenCenter;
  MenuBar := TBGRAVirtualScreen.Create(Self);
  MenuBar.Parent := Self;
  MenuBar.Align := alTop;
  MenuBar.Height := S_(36);
  MenuBar.OnRedraw := @MenuBarRedraw;
  MenuBar.OnMouseMove := @MenuBarMouseMove;
  MenuBar.OnMouseLeave := @MenuBarMouseLeave;
  MenuBar.OnMouseUp := @MenuBarMouseUp;
  TabBar := TBGRAVirtualScreen.Create(Self);
  TabBar.Parent := Self;
  TabBar.Align := alTop;
  TabBar.Height := S_(36);
  TabBar.OnRedraw := @TabBarRedraw;
  TabBar.OnMouseMove := @TabMouseMove;
  TabBar.OnMouseLeave := @TabMouseLeave;
  TabBar.OnMouseUp := @TabMouseUp;
  StatusBar := TBGRAVirtualScreen.Create(Self);
  StatusBar.Parent := Self;
  StatusBar.Align := alBottom;
  StatusBar.Height := S_(28);
  StatusBar.OnRedraw := @StatusRedraw;
  Editor := TBGRAVirtualScreen.Create(Self);
  Editor.Parent := Self;
  Editor.Align := alClient;
  Editor.OnRedraw := @EditorRedraw;
  Editor.OnMouseDown := @EditorMouseDown;
  Editor.OnMouseMove := @EditorMouseMove;
  Editor.OnMouseUp := @EditorMouseUp;
  Editor.OnMouseWheel := @EditorWheel;
  Drop := TBGRAVirtualScreen.Create(Self);
  Drop.Parent := Self;
  Drop.Visible := False;
  Drop.OnRedraw := @DropRedraw;
  Drop.OnMouseMove := @DropMouseMove;
  Drop.OnMouseUp := @DropMouseUp;
  Ctx := TPopupMenu.Create(Self);
  CaretTimer := TTimer.Create(Self);
  CaretTimer.Interval := 530;
  CaretTimer.OnTimer := @CaretTick;
  SaveTimer := TTimer.Create(Self);
  SaveTimer.Enabled := False;
  SaveTimer.OnTimer := @SaveTick;
  ScriptTimer := TTimer.Create(Self);
  ScriptTimer.Enabled := False;
  ScriptTimer.OnTimer := @ScriptTick;
  MenuOpen := -1; MenuItem := -1; MenuHover := -1; TabHover := -1; CloseHover := -1; SbDrag := -1;
  CaretOn := True;
  Tm('controls built');
  BuildMenus;
  ApplyFont;
  Tm('fonts picked');
  ApplyTheme;
  Tm('theme applied');
  { start: the files on the command line, else the session of last time }
  App.vCols := 100;
  App.vRows := 30;
  UpdateView;
  App.Starting := True;
  App.Start(Cmd.Files, Cmd.GotoLine);
  App.Starting := False;
  Tm('files opened');
  if (Cmd.Files.Count = 0) and App.gSessionOn and (App.docs.Count = 1) and (App.CD.Name = '') then
    begin
    N := StrToIntDef(App.gSession.Values['count'], 0);
    for I := 1 to N do
      begin
      Ent := App.gSession.Values[IntToStr(I)];
      P := LastDelimiter('|', Ent);
      if (P > 0) and FileExists(Copy(Ent, 1, P - 1)) then
        begin
        App.OpenFile(Copy(Ent, 1, P - 1));
        App.GoLine(StrToInt64Def(Copy(Ent, P + 1, 20), 1) - 1);
        end;
      end;
    if App.docs.Count > 1 then App.CloseDoc(TDoc(App.docs[0]));
    end;
  OnShow := @FormShowOnce;
end;

destructor TMainForm.Destroy;
begin
  Mz.Free;
  App.Free;
  Cmd.Files.Free;
  inherited Destroy;
end;

{ ------------------------------------------------------------------ menus }

procedure TMainForm.BuildMenus;
var
  M, I, Q: Integer;
  Defs: array of TMenuDef;

  function NewMenu(const ATitle: String; AHot: Char): Integer;
  begin
    SetLength(Defs, Length(Defs) + 1);
    Result := High(Defs);
    Defs[Result].Title := ATitle;
    Defs[Result].Hot := AHot;
  end;

  procedure AddCmd(Mn: Integer; const ACap: String; C: TCmd; AHot: Char);
  begin
    SetLength(Defs[Mn].Items, Length(Defs[Mn].Items) + 1);
    with Defs[Mn].Items[High(Defs[Mn].Items)] do
      begin
      Cap := ACap;
      Cmd := C; G := 0; Hot := AHot; Sep := False; Hint := KeyHint(App.bindMap, C);
      end;
  end;

  procedure AddG(Mn: Integer; const ACap, AHint: String; AG: Integer);
  begin
    SetLength(Defs[Mn].Items, Length(Defs[Mn].Items) + 1);
    with Defs[Mn].Items[High(Defs[Mn].Items)] do
      begin
      Cap := ACap; Cmd := cmNone; G := AG; Hot := #0; Sep := False; Hint := AHint;
      end;
  end;

begin
  SetLength(Defs, 0);
  { the menus of uDefs (shared with the terminal program); the hidden Quit menu is moved to the end below }
  for M := 0 to High(uDefs.Menus) do
    if (not uDefs.Menus[M].noGui) and (not uDefs.Menus[M].hidden) then
    begin
    Q := NewMenu(uDefs.Menus[M].title, uDefs.Menus[M].hot);
    for I := 0 to High(uDefs.Menus[M].items) do
      AddCmd(Q, uDefs.Menus[M].items[I].text, uDefs.Menus[M].items[I].cmd, uDefs.Menus[M].items[I].hot);
    end;
  { this program's own }
  Q := NewMenu('View', 'V');
  AddG(Q, 'Larger text', 'Ctrl++', gFontBigger);
  AddG(Q, 'Smaller text', 'Ctrl+-', gFontSmaller);
  AddG(Q, 'Reset text size', 'Ctrl+0', gFontReset);
  AddG(Q, 'Full screen', 'Alt+Enter', gFullscreen);
  AddG(Q, 'Editor font…', '', gFontPick);
  AddG(Q, 'Colors…', '', gColorsPick);
  AddG(Q, 'Light / dark theme', 'Ctrl+Shift+D', gTheme);
  AddG(Q, 'Line numbers', '', gLineNums);
  AddG(Q, 'Keys: QEdit (default)', '', gKeymapQ);
  AddG(Q, 'Keys: desktop shortcuts (Ctrl+C, Ctrl+V, Ctrl+S ...)', '', gKeymapC);
  Q := NewMenu('Help', 'H');
  AddG(Q, 'Keys and commands', 'F1', gKeys);
  AddG(Q, 'About mkwrite', '', gAbout);
  NVis := Length(Defs);
  { the hidden menus last, not in the bar: Alt+Q and Alt+P still open them, so their letters keep working }
  for M := 0 to High(uDefs.Menus) do
    if uDefs.Menus[M].hidden and (not uDefs.Menus[M].noGui) then
    begin
    Q := NewMenu(uDefs.Menus[M].title, uDefs.Menus[M].hot);
    for I := 0 to High(uDefs.Menus[M].items) do
      AddCmd(Q, uDefs.Menus[M].items[I].text, uDefs.Menus[M].items[I].cmd, uDefs.Menus[M].items[I].hot);
    end;
  SetLength(MenuDefs, Length(Defs));
  for I := 0 to High(Defs) do MenuDefs[I] := Defs[I];
  SetLength(MenuRects, Length(MenuDefs));
end;

procedure TMainForm.CoreMenu(Idx: Integer);
var
  I: Integer;
begin
  if Idx < 0 then OpenMenu(-1)
  else
    begin
    for I := 0 to High(MenuDefs) do
      if (Idx <= High(uDefs.Menus)) and (MenuDefs[I].Title = uDefs.Menus[Idx].title) then begin OpenMenu(I); Exit; end;
    OpenMenu(-1);
    end;
end;

procedure TMainForm.OpenMenu(Idx: Integer);
var
  I, W, H, Mw: Integer;
begin
  MenuActive := True;
  MenuOpen := Idx;
  MenuItem := 0;
  if Idx < 0 then
    begin
    if Drop.Visible then Drop.Visible := False;
    MenuBar.DiscardBitmap;
    Exit;
    end;
  Mz.FontName := SansName;
  Mz.FontHeight := S_(15);
  W := S_(240);
  for I := 0 to High(MenuDefs[Idx].Items) do
    begin
    Mw := Mz.TextSize(MenuDefs[Idx].Items[I].Cap).cx + Mz.TextSize(MenuDefs[Idx].Items[I].Hint).cx + S_(70);
    if Mw > W then W := Mw;
    end;
  H := S_(10) + Length(MenuDefs[Idx].Items) * S_(32);
  SetLength(DropRects, Length(MenuDefs[Idx].Items));
  for I := 0 to High(DropRects) do
    DropRects[I] := Rect(S_(6), S_(5) + I * S_(32), W - S_(6), S_(5) + (I + 1) * S_(32));
  Drop.SetBounds(Min(MenuRects[Min(Idx, NVis - 1)].Left, Max(0, ClientWidth - W - S_(4))), MenuBar.Top + MenuBar.Height, W, H);
  Drop.Visible := True;
  Drop.BringToFront;
  Drop.DiscardBitmap;
  MenuBar.DiscardBitmap;
end;

procedure TMainForm.CloseMenu;
begin
  MenuActive := False;
  MenuOpen := -1;
  MenuHover := -1;
  if Drop.Visible then Drop.Visible := False;
  MenuBar.DiscardBitmap;
  Editor.SetFocus;
end;

procedure TMainForm.MenuExecute(M, I: Integer);
var
  It: TMenuItemDef;
begin
  if (M < 0) or (I < 0) or (I > High(MenuDefs[M].Items)) then Exit;
  It := MenuDefs[M].Items[I];
  CloseMenu;
  if It.G <> 0 then DoGuiCmd(It.G)
  else if It.Cmd <> cmNone then
    begin
    App.Busy := True;
    try
      try
        App.RunCommand(It.Cmd);
      except
        on E: EHangup do Close;
      end;
    finally
      App.Busy := False;
    end;
    AfterKey;
  end;
end;

procedure TMainForm.MenuKey(var Key: Word; Shift: TShiftState);
var
  C: Char;
  I: Integer;
begin
  case Key of
    VK_ESCAPE: if MenuOpen >= 0 then begin OpenMenu(-1); MenuActive := True; end else CloseMenu;
    VK_LEFT: begin if MenuOpen < 0 then MenuOpen := 0; OpenMenu((Min(MenuOpen, NVis - 1) + NVis - 1) mod NVis); end;
    VK_RIGHT: begin if MenuOpen < 0 then MenuOpen := 0; OpenMenu((Min(MenuOpen, NVis - 1) + 1) mod NVis); end;
    VK_DOWN: if MenuOpen < 0 then OpenMenu(0)
      else begin MenuItem := (MenuItem + 1) mod Length(MenuDefs[MenuOpen].Items); Drop.DiscardBitmap; end;
    VK_UP: if MenuOpen >= 0 then
      begin MenuItem := (MenuItem + Length(MenuDefs[MenuOpen].Items) - 1) mod Length(MenuDefs[MenuOpen].Items); Drop.DiscardBitmap; end;
    VK_RETURN: if MenuOpen >= 0 then MenuExecute(MenuOpen, MenuItem) else OpenMenu(0);
  else
    if (Key >= VK_A) and (Key <= VK_Z) then
      begin
      C := Chr(Key);
      if MenuOpen < 0 then
        begin
        for I := 0 to NVis - 1 do
          if MenuDefs[I].Hot = C then begin OpenMenu(I); Break; end;
        end
      else
        for I := 0 to High(MenuDefs[MenuOpen].Items) do
          if MenuDefs[MenuOpen].Items[I].Hot = C then begin MenuExecute(MenuOpen, I); Break; end;
      end;
  end;
  Key := 0;
end;

procedure TMainForm.MenuBarRedraw(Sender: TObject; Bitmap: TBGRABitmap);
var
  I, X, W: Integer;
begin
  Bitmap.Fill(Pix(Theme.Bg));
  Bitmap.FontQuality := fqFineAntialiasing;
  Bitmap.FontName := SansName;
  Bitmap.FontHeight := S_(15);
  Bitmap.FontStyle := [];
  X := S_(8);
  for I := 0 to NVis - 1 do
    begin
    W := Bitmap.TextSize(MenuDefs[I].Title).cx + S_(24);
    MenuRects[I] := Rect(X, S_(4), X + W, MenuBar.Height - S_(3));
    if (I = MenuOpen) or (I = MenuHover) then
      Bitmap.FillRoundRectAntialias(X, S_(4), X + W, MenuBar.Height - S_(3), S_(8), S_(8), Pix(Theme.Hover));
    Bitmap.TextOut(X + S_(12), S_(8), MenuDefs[I].Title, Pix(Theme.Text));
    X := X + W + S_(2);
    end;
  Bitmap.HorizLine(0, MenuBar.Height - 1, MenuBar.Width, Pix(Theme.Line), dmSet);
end;

procedure TMainForm.MenuBarMouseMove(Sender: TObject; Shift: TShiftState; X, Y: Integer);
var
  I, H: Integer;
begin
  H := -1;
  for I := 0 to NVis - 1 do
    if PtInRect(MenuRects[I], Point(X, Y)) then H := I;
  if H <> MenuHover then begin MenuHover := H; MenuBar.DiscardBitmap; end;
  if (H >= 0) and MenuActive and (MenuOpen >= 0) and (H <> MenuOpen) then OpenMenu(H);
end;

procedure TMainForm.MenuBarMouseLeave(Sender: TObject);
begin
  if MenuHover <> -1 then begin MenuHover := -1; MenuBar.DiscardBitmap; end;
end;

procedure TMainForm.MenuBarMouseUp(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  I: Integer;
begin
  for I := 0 to NVis - 1 do
    if PtInRect(MenuRects[I], Point(X, Y)) then
      begin
      if MenuOpen = I then CloseMenu else OpenMenu(I);
      Exit;
      end;
  CloseMenu;
end;

procedure TMainForm.DropRedraw(Sender: TObject; Bitmap: TBGRABitmap);
var
  I: Integer;
  R: TRect;
  It: TMenuItemDef;
begin
  Bitmap.Fill(Pix(Theme.Panel));
  Bitmap.Rectangle(0, 0, Drop.Width, Drop.Height, Pix(Theme.Line), dmSet);
  if MenuOpen < 0 then Exit;
  Bitmap.FontQuality := fqFineAntialiasing;
  Bitmap.FontName := SansName;
  Bitmap.FontHeight := S_(15);
  Bitmap.FontStyle := [];
  for I := 0 to High(MenuDefs[MenuOpen].Items) do
    begin
    It := MenuDefs[MenuOpen].Items[I];
    R := DropRects[I];
    if I = MenuItem then
      Bitmap.FillRoundRectAntialias(R.Left, R.Top, R.Right, R.Bottom, S_(6), S_(6), Pix(Theme.AccentSoft));
    Bitmap.TextOut(R.Left + S_(12), R.Top + S_(6), It.Cap, Pix(Theme.Text));
    if It.Hint <> '' then
      Bitmap.TextOut(R.Right - Bitmap.TextSize(It.Hint).cx - S_(12), R.Top + S_(6), It.Hint, Pix(Theme.Muted));
    end;
end;

procedure TMainForm.DropMouseMove(Sender: TObject; Shift: TShiftState; X, Y: Integer);
var
  I, H: Integer;
begin
  H := -1;
  for I := 0 to High(DropRects) do
    if PtInRect(DropRects[I], Point(X, Y)) then H := I;
  if (H >= 0) and (H <> MenuItem) then begin MenuItem := H; Drop.DiscardBitmap; end;
end;

procedure TMainForm.DropMouseUp(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  I: Integer;
begin
  for I := 0 to High(DropRects) do
    if PtInRect(DropRects[I], Point(X, Y)) then begin MenuExecute(MenuOpen, I); Exit; end;
end;

{ ------------------------------------------------------------------ font, theme, settings }

procedure TMainForm.ApplyFont;
var
  Pick: String;
begin
  Pick := App.gFont;
  if (Pick = '') or (Screen.Fonts.IndexOf(Pick) < 0) then
    Pick := PickFont(['DejaVu Sans Mono', 'Liberation Mono', 'Noto Sans Mono', 'Ubuntu Mono', 'Cascadia Mono',
                      'Consolas', 'Courier New'], 'monospace');
  MonoName := Pick;
  Mz.FontName := MonoName;
  Mz.FontHeight := FontPx;
  Mz.FontQuality := fqFineAntialiasing;
  CharW := Mz.TextSize('MMMMMMMMMMMMMMMMMMMM').cx / 20.0;
  if CharW < 4 then CharW := 4;
  LineH := Max(Mz.TextSize('Mg').cy, FontPx) + S_(3);
  SbW := S_(12);
  Theme.MonoName := MonoName;
end;

procedure TMainForm.LoadColors;
var
  I: Integer;
  V: String;
begin
  for I := 0 to High(ThemeColorNames) do
    begin
    V := App.gColors.Values['light.' + ThemeColorNames[I]];
    if V <> '' then ThemeColorSet(LightT, I, HexToColor(V, ThemeColorGet(LightT, I)));
    V := App.gColors.Values['dark.' + ThemeColorNames[I]];
    if V <> '' then ThemeColorSet(DarkT, I, HexToColor(V, ThemeColorGet(DarkT, I)));
    end;
end;

procedure TMainForm.SaveColors;
var
  I: Integer;
begin
  for I := 0 to High(ThemeColorNames) do
    begin
    UpdateConfigLine('gui.light.' + ThemeColorNames[I], ColorToHex(ThemeColorGet(LightT, I)));
    UpdateConfigLine('gui.dark.' + ThemeColorNames[I], ColorToHex(ThemeColorGet(DarkT, I)));
    end;
end;

procedure TMainForm.ApplyTheme;
begin
  if Dark then Theme := DarkT else Theme := LightT;
  Theme.SansName := SansName;
  Theme.MonoName := MonoName;
  App.Th := Theme;
  Color := Theme.Bg;
  RedrawAll;
end;

procedure TMainForm.SaveSettings;
var
  I, N: Integer;
  D: TDoc;
begin
  UpdateConfigLine('gui.fontsize', IntToStr(Round(FontPx / Sc)));
  UpdateConfigLine('gui.font', MonoName);
  if Dark then UpdateConfigLine('gui.theme', 'dark') else UpdateConfigLine('gui.theme', 'light');
  if App.gLineNums then UpdateConfigLine('gui.linenumbers', '1') else UpdateConfigLine('gui.linenumbers', '0');
  if WindowState = wsNormal then
    begin
    UpdateConfigLine('gui.width', IntToStr(Width));
    UpdateConfigLine('gui.height', IntToStr(Height));
    end;
  { the files that are open, to come back to }
  if App.gSessionOn then
    begin
    N := 0;
    for I := 0 to App.docs.Count - 1 do
      begin
      D := TDoc(App.docs[I]);
      if (D.Name <> '') and (not App.Info(D).scratch) and FileExists(D.Name) then
        begin
        Inc(N);
        UpdateConfigLine('gui.session.' + IntToStr(N), D.Name + '|' + IntToStr(App.Info(D).svLine + 1));
        end;
      end;
    UpdateConfigLine('gui.session.count', IntToStr(N));
    end;
end;

procedure TMainForm.FontStep(Delta: Integer);
var
  Px: Integer;
begin
  Px := Round(FontPx / Sc) + Delta;
  if (Px < 9) or (Px > 48) then Exit;
  FontPx := S_(Px);
  ApplyFont;
  UpdateView;
  RedrawAll;
  SaveTimer.Enabled := False;
  SaveTimer.Interval := 1500;
  SaveTimer.Enabled := True;
end;

procedure TMainForm.SaveTick(Sender: TObject);
begin
  SaveTimer.Enabled := False;
  UpdateConfigLine('gui.fontsize', IntToStr(Round(FontPx / Sc)));
end;

procedure TMainForm.SetKeymap(const AName: String);
begin
  UpdateConfigLine('gui.keymap', AName);
  App.gKeymap := AName;
  App.ReloadBindings;
  BuildMenus;
  App.Msg('Keys: ' + AName);
  RedrawAll;
end;

procedure TMainForm.DoGuiCmd(G: Integer);
var
  Fnt: String;
  Sz: Integer;
  L: TStringList;
begin
  case G of
    gFontBigger: FontStep(1);
    gFontSmaller: FontStep(-1);
    gFontReset: begin FontPx := S_(15); ApplyFont; UpdateView; RedrawAll; SaveSettings; end;
    gFullscreen: if WindowState = wsFullScreen then WindowState := wsNormal else WindowState := wsFullScreen;
    gFontPick:
      begin
      Fnt := MonoName;
      Sz := Round(FontPx / Sc);
      if FontDialog(Self, Theme, Fnt, Sz) then
        begin
        App.gFont := Fnt;
        FontPx := S_(Sz);
        ApplyFont;
        UpdateView;
        RedrawAll;
        SaveSettings;
        end;
      end;
    gColorsPick: CoreColors(nil);
    gTheme: begin Dark := not Dark; ApplyTheme; SaveSettings; end;
    gLineNums: begin App.gLineNums := not App.gLineNums; UpdateView; RedrawAll; SaveSettings; end;
    gKeymapQ: SetKeymap('qedit');
    gKeymapC: SetKeymap('cua');
    gKeys: App.ShowHelp;
    gAbout: InfoDialog(Self, Theme, 'About mkwrite',
      'mkwrite ' + VERSION + LineEnding + LineEnding +
      'The graphical mkedit: the QEdit style editor on the mkedit core, with a sliding 64K buffer so that files of any ' +
      'size can be edited. Drawn with BGRABitmap and BGRAControls on Lazarus.' + LineEnding + LineEnding +
      'Esc opens the menus, F1 lists every command and key. GPL-3.0-or-later.');
  end;
  AfterKey;
end;

procedure TMainForm.CoreColors(Sender: TObject);
begin
  if ColorsDialog(Self, LightT, DarkT, Dark) then
    begin
    SaveColors;
    ApplyTheme;
    SaveSettings;
    end;
end;

{ ------------------------------------------------------------------ the view of the core }

procedure TMainForm.UpdateView;
var
  Digits: Integer;
  Mx: Int64;
begin
  if (App = nil) or (App.nwins = 0) then Exit;
  Digits := 3;
  if App.gLineNums then
    begin
    Mx := Max(App.CW.line + App.vRows, 100);
    Mx := Max(Mx, App.CD.LastLine);
    Digits := Max(3, Length(IntToStr(Mx)));
    GutterW := Round((Digits + 2) * CharW);
    end
  else GutterW := S_(10);
  App.vCols := Max(10, Trunc((Editor.Width - GutterW - SbW) / CharW));
  App.vRows := Max(4, Editor.Height div LineH);
  App.Relayout;
  if not App.CW.scrolled then App.Adjust(App.CW);
end;

procedure TMainForm.UpdateTitle;
var
  Nm: String;
begin
  if (App = nil) or (App.nwins = 0) then Exit;
  Nm := App.CD.Name;
  if Nm = '' then Nm := '(no name)';
  if App.CD.Modified then Nm := '* ' + Nm;
  Caption := Nm + ' - mkwrite';
end;

procedure TMainForm.RedrawAll;
begin
  if MenuBar = nil then Exit;
  MenuBar.DiscardBitmap;
  TabBar.DiscardBitmap;
  Editor.DiscardBitmap;
  StatusBar.DiscardBitmap;
  if Drop.Visible then Drop.DiscardBitmap;
end;

procedure TMainForm.CoreRefresh(Sender: TObject);
begin
  UpdateView;
  RedrawAll;
  Application.ProcessMessages;
end;

procedure TMainForm.AfterKey;
begin
  if not App.running then begin Close; Exit; end;
  UpdateView;
  UpdateTitle;
  CaretOn := True;
  CaretTimer.Enabled := False;
  CaretTimer.Enabled := True;
  RedrawAll;
end;

procedure TMainForm.FormResizeEvt(Sender: TObject);
begin
  if (App = nil) or (Editor = nil) then Exit;
  UpdateView;
  RedrawAll;
end;

procedure TMainForm.CaretTick(Sender: TObject);
begin
  CaretOn := not CaretOn;
  if Active then Editor.DiscardBitmap;
end;

{ ------------------------------------------------------------------ keys }

procedure TMainForm.Feed(const K: TKey);
begin
  if App.Waiting then begin App.PushKey(K); Exit; end;
  if App.Busy then begin if K.code = kcEsc then App.AbortFlag := True; Exit; end;
  App.Busy := True;
  try
    try
      App.CW.scrolled := False;
      App.ProcessKey(K);
      while App.HasInjected do App.ProcessKey(App.GetKey);
    except
      on E: EHangup do begin App.Busy := False; Close; Exit; end;
    end;
  finally
    App.Busy := False;
  end;
  AfterKey;
end;

procedure TMainForm.FormKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
var
  K: TKey;
begin
  if MenuActive then begin MenuKey(Key, Shift); Exit; end;
  if (Key = VK_D) and (Shift = [ssCtrl, ssShift]) then begin Key := 0; DoGuiCmd(gTheme); Exit; end;
  if (Key = VK_RETURN) and (Shift = [ssAlt]) and (not App.Waiting) then begin Key := 0; DoGuiCmd(gFullscreen); Exit; end;
  if ((Key = VK_0) or (Key = VK_NUMPAD0)) and (Shift = [ssCtrl]) and (not App.Waiting) then begin Key := 0; DoGuiCmd(gFontReset); Exit; end;
  if ((Key = VK_ADD) or ((Key = VK_OEM_PLUS) and (ssShift in Shift))) and (ssCtrl in Shift) and not (ssAlt in Shift) then
    begin Key := 0; FontStep(1); Exit; end;
  if ((Key = VK_SUBTRACT) or (Key = VK_OEM_MINUS)) and (Shift = [ssCtrl]) and (not App.Waiting) then
    begin Key := 0; FontStep(-1); Exit; end;
  if KeyFromLCL(Key, Shift, K) then
    begin
    Key := 0;
    Feed(K);
    end;
end;

procedure TMainForm.FormUTF8KeyPress(Sender: TObject; var UTF8Key: TUTF8Char);
var
  K: TKey;
begin
  if MenuActive then begin UTF8Key := ''; Exit; end;
  if (UTF8Key = '') or (UTF8Key[1] < ' ') or (UTF8Key = #127) then Exit;
  K.code := kcChar; K.mods := []; K.ch := UTF8Key; K.n := 0;
  UTF8Key := '';
  Feed(K);
end;

procedure TMainForm.FormCloseQuery(Sender: TObject; var CanClose: Boolean);
begin
  if App.Busy or App.Waiting then begin CanClose := False; Exit; end;
  CanClose := True;
  if not App.running then Exit;
  { ask about every changed file; Cancel keeps the editor open }
  App.Busy := True;
  try
    try
      App.RunCommand(cmGExit);
    except
      on E: EHangup do ;
    end;
  finally
    App.Busy := False;
  end;
  CanClose := not App.running;
  if CanClose then SaveSettings else AfterKey;
end;

{ ------------------------------------------------------------------ drawing the panes }

{ The cells of a line from column Left on: tabs expanded, control characters as dots }
function TMainForm.DisplayCells(const S: String; ALeft, Cols: Integer): String;
var
  I, C, N, K, J: Integer;
  Ch: String;
  CP: Cardinal;
begin
  Result := '';
  I := 1;
  C := 0;
  while (I <= Length(S)) and (C < ALeft + Cols) do
    begin
    if S[I] = #9 then begin N := App.ptab - (C mod App.ptab); Ch := ' '; K := 1; end
    else
      begin
      N := 1;
      if (Byte(S[I]) < 32) or (Byte(S[I]) = 127) then begin Ch := #$C2#$B7; K := 1; end
      else if Byte(S[I]) < $80 then begin Ch := S[I]; K := 1; end
      else
        begin
        K := Utf8Decode(@S[I], Length(S) - I + 1, CP);
        if K = 0 then begin Ch := '?'; K := 1; end else Ch := Copy(S, I, K);
        end;
      end;
    for J := 0 to N - 1 do
      if C + J >= ALeft then Result := Result + Ch;
    Inc(C, N);
    Inc(I, K);
    end;
end;

function TMainForm.SbRect(Pane: Integer): TRect;
var
  W: TWin;
begin
  W := App.wins[Pane];
  Result := Rect(Editor.Width - SbW, (W.y + App.HdrRows) * LineH, Editor.Width, (W.y + W.h) * LineH);
end;

function TMainForm.ThumbRect(Pane: Integer): TRect;
var
  R: TRect;
  W: TWin;
  Est: Int64;
  Rows, H, Th, Y: Integer;
  F: Double;
begin
  R := SbRect(Pane);
  W := App.wins[Pane];
  Rows := App.WinRows(W);
  Est := Max(W.doc.EstimatedLines, 1);
  H := R.Bottom - R.Top;
  Th := Max(S_(28), Round(H * Min(1.0, Rows / Est)));
  if W.doc.LastLineKnown then F := W.top / Max(1, Est - Rows) else F := W.doc.ByteFraction(W.top);
  if F < 0 then F := 0;
  if F > 1 then F := 1;
  Y := R.Top + Round((H - Th) * F);
  Result := Rect(R.Left + S_(2), Y, R.Right - S_(2), Y + Th);
end;

procedure TMainForm.DrawPane(Bitmap: TBGRABitmap; I: Integer);
var
  W: TWin;
  D: TDoc;
  Py, Rows, R, X0, Cols, X1, X2, C1, C2, LnW, TextTop: Integer;
  Ln: Int64;
  S, Cells, Nm, Pos_: String;
  HasBlk, Cur: Boolean;
  Th: TRect;
  Px, Hdr: Integer;
begin
  W := App.wins[I];
  D := W.doc;
  App.SyncWin(W);
  Py := W.y * LineH;
  Hdr := App.HdrRows;
  Rows := App.WinRows(W);
  X0 := GutterW;
  Cols := App.vCols;
  Cur := I = App.cur;
  Bitmap.ClipRect := Rect(0, Py, Editor.Width, Py + W.h * LineH);
  { several windows: a title row for each; one window has the status bar at the bottom of the screen }
  if Hdr > 0 then
    begin
    Bitmap.FillRect(0, Py, Editor.Width, Py + LineH, Pix(Theme.Panel), dmSet);
    Bitmap.FontName := SansName;
    Bitmap.FontHeight := Max(S_(12), FontPx - S_(2));
    Nm := ExtractFileName(D.Name);
    if Nm = '' then Nm := '(no name)';
    if D.NewFile and (D.Name <> '') then Nm := Nm + '  (new)';
    Bitmap.TextOut(S_(10), Py + (LineH - Bitmap.TextSize('Mg').cy) div 2, Nm, Pix(Theme.Text));
    if D.Modified then
      Bitmap.FillEllipseAntialias(S_(10) + Bitmap.TextSize(Nm).cx + S_(10), Py + LineH div 2, S_(3), S_(3), Pix(Theme.Accent));
    Pos_ := App.StatusPos(W);
    Bitmap.TextOut(Editor.Width - SbW - Bitmap.TextSize(Pos_).cx - S_(10), Py + (LineH - Bitmap.TextSize('Mg').cy) div 2,
                   Pos_, Pix(Theme.Muted));
    if Cur then Bitmap.FillRect(0, Py, S_(3), Py + LineH, Pix(Theme.Accent), dmSet);
    if I > 0 then Bitmap.HorizLine(0, Py, Editor.Width, Pix(Theme.Line), dmSet);
    end;
  { the lines }
  Bitmap.FontName := MonoName;
  Bitmap.FontHeight := FontPx;
  Bitmap.FontQuality := fqFineAntialiasing;
  TextTop := (LineH - Bitmap.TextSize('Mg').cy) div 2;
  for R := 0 to Rows - 1 do
    begin
    Ln := W.top + R;
    Px := Py + (R + Hdr) * LineH;
    if Cur and (Ln = W.line) then
      Bitmap.FillRect(0, Px, Editor.Width - SbW, Px + LineH, Pix(Theme.CurLine), dmSet);
    if D.LastLineKnown and (Ln > D.LastLine) then
      begin
      if (Ln = D.LastLine + 1) and App.optEof then
        Bitmap.TextOut(X0, Px + TextTop, '<*** End of File ***>', Pix(Theme.Eof));
      Continue;
    end;
    if not D.InBuf(Ln) then Continue;
    S := D.Get(Ln);
    { the marked block }
    HasBlk := App.BlockCols(D, Ln, C1, C2);
    if HasBlk then
      begin
      X1 := X0 + Round((Max(C1, W.left) - W.left) * CharW);
      if C2 = MaxInt then
        begin
        if App.bKind = bkLine then X2 := Editor.Width - SbW
        else X2 := X0 + Round((Max(LineWidth(S, App.ptab) + 1, C1 + 1) - W.left) * CharW);
        end
      else X2 := X0 + Round((C2 - W.left) * CharW);
      X2 := Min(X2, Editor.Width - SbW);
      if X2 > X1 then Bitmap.FillRect(X1, Px, X2, Px + LineH, Pix(Theme.Sel), dmSet);
      end;
    { the string that was just found }
    if Cur and (App.hlLen > 0) and (Ln = App.hlLine) then
      Bitmap.FillRect(X0 + Round((App.hlCol - W.left) * CharW), Px, X0 + Round((App.hlCol + App.hlLen - W.left) * CharW),
                      Px + LineH, Pix(Theme.Find), dmSet);
    Cells := DisplayCells(S, W.left, Cols + 1);
    if Cells <> '' then Bitmap.TextOut(X0, Px + TextTop, Cells, Pix(Theme.Text));
  end;
  { line numbers }
  if App.gLineNums then
    for R := 0 to Rows - 1 do
      begin
      Ln := W.top + R;
      if D.LastLineKnown and (Ln > D.LastLine) then Break;
      Px := Py + (R + Hdr) * LineH;
      Bitmap.FontHeight := Max(S_(11), FontPx - S_(2));
      Pos_ := IntToStr(Ln + 1);
      LnW := Bitmap.TextSize(Pos_).cx;
      if Cur and (Ln = W.line) then Bitmap.TextOut(GutterW - LnW - S_(12), Px + TextTop, Pos_, Pix(Theme.Text))
      else Bitmap.TextOut(GutterW - LnW - S_(12), Px + TextTop, Pos_, Pix(Theme.GutterText));
      end;
  Bitmap.FontHeight := FontPx;
  { the scroll bar }
  Th := ThumbRect(I);
  Bitmap.FillRoundRectAntialias(Th.Left, Th.Top, Th.Right, Th.Bottom, S_(4), S_(4), Pix(Theme.Line));
  { the caret }
  if Cur and CaretOn and Self.Active and (W.line >= W.top) and (W.line < W.top + Rows) and (W.col >= W.left) then
    begin
    X1 := X0 + Round((W.col - W.left) * CharW);
    Px := Py + (W.line - W.top + Hdr) * LineH;
    if App.optInsert then Bitmap.FillRect(X1, Px + S_(1), X1 + Max(2, S_(2)), Px + LineH - S_(1), Pix(Theme.Caret), dmSet)
    else Bitmap.Rectangle(X1, Px + S_(1), X1 + Round(CharW), Px + LineH - S_(1), Pix(Theme.Caret), dmSet);
    end;
  Bitmap.NoClip;
end;

procedure TMainForm.EditorRedraw(Sender: TObject; Bitmap: TBGRABitmap);
var
  I: Integer;
begin
  Bitmap.Fill(Pix(Theme.Bg));
  if (App = nil) or (App.nwins = 0) or (Length(MenuDefs) = 0) then Exit;
  for I := 0 to App.nwins - 1 do
    if (not App.zoomed) or (I = App.cur) then DrawPane(Bitmap, I);
end;

{ ------------------------------------------------------------------ the mouse in the editor }

function TMainForm.PaneAt(Y: Integer): Integer;
var
  I: Integer;
begin
  Result := App.cur;
  for I := 0 to App.nwins - 1 do
    if (not App.zoomed) or (I = App.cur) then
      if (Y >= App.wins[I].y * LineH) and (Y < (App.wins[I].y + App.wins[I].h) * LineH) then Exit(I);
end;

procedure TMainForm.HitText(Pane, X, Y: Integer; out Ln: Int64; out Col: Integer);
var
  W: TWin;
  Row: Integer;
begin
  W := App.wins[Pane];
  Row := (Y div LineH) - W.y - App.HdrRows;
  if Row < 0 then Row := 0;
  if Row > App.WinRows(W) - 1 then Row := App.WinRows(W) - 1;
  Ln := W.top + Row;
  Col := W.left + Round((X - GutterW) / CharW);
  if Col < 0 then Col := 0;
  if Col > MAXCOL then Col := MAXCOL;
end;

procedure TMainForm.ScrollPane(Pane: Integer; Lines: Int64);
var
  W: TWin;
  Est, Nt: Int64;
begin
  W := App.wins[Pane];
  Est := Max(W.doc.EstimatedLines, 1);
  Nt := W.top + Lines;
  if Nt < 0 then Nt := 0;
  if Nt > Est - 1 then Nt := Est - 1;
  if W.doc.Seek(Nt) < Nt then Nt := W.doc.Seek(Nt);
  W.top := Max(0, Nt);
  W.scrolled := True;
  App.SyncWin(W);
  Editor.DiscardBitmap;
end;

procedure TMainForm.ScrollTo(Pane: Integer; Frac: Double);
var
  W: TWin;
  Est, Nt: Int64;
begin
  W := App.wins[Pane];
  Est := Max(W.doc.EstimatedLines, 1);
  Nt := Round(Frac * Max(1, Est - App.WinRows(W)));
  ScrollPane(Pane, Nt - W.top);
end;

procedure TMainForm.EditorMouseDown(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  P: Integer;
  Ln: Int64;
  Col: Integer;
  T: String;
begin
  if MenuActive then CloseMenu;
  if App.Busy or App.Waiting then Exit;
  Editor.SetFocus;
  P := PaneAt(Y);
  if (Button = mbLeft) and (X >= Editor.Width - SbW) and (Y >= (App.wins[P].y + App.HdrRows) * LineH) then
    begin
    SbDrag := P;
    ScrollTo(P, Max(0.0, Min(1.0, (Y - SbRect(P).Top) / Max(1, SbRect(P).Bottom - SbRect(P).Top))));
    Exit;
    end;
  HitText(P, X, Y, Ln, Col);
  if Button = mbMiddle then
    begin
    App.MousePress(P, Ln, Col, False);
    try
      T := PrimarySelection.AsText;
    except
      T := '';
    end;
    if T <> '' then begin App.PasteText(T); App.AfterCommand; end;
    AfterKey;
    Exit;
  end;
  if Button = mbRight then
    begin
    if (App.bKind = bkNone) or (P <> App.cur) then App.MousePress(P, Ln, Col, False);
    Ctx.Items.Clear;
    T := 'Cut|Copy|Paste|Select all';
    Ctx.Items.Add(NewItem('Cut', 0, False, True, @CtxClick, 0, 'cut'));
    Ctx.Items.Add(NewItem('Copy', 0, False, True, @CtxClick, 0, 'copy'));
    Ctx.Items.Add(NewItem('Paste', 0, False, True, @CtxClick, 0, 'paste'));
    Ctx.Items.Add(NewItem('Select all', 0, False, True, @CtxClick, 0, 'all'));
    AfterKey;
    Ctx.PopUp;
    Exit;
    end;
  if Button <> mbLeft then Exit;
  { click, double click (a word), triple click (a line) }
  if (GetTickCount64 - LastClickTick < 450) then Inc(ClickCount) else ClickCount := 1;
  LastClickTick := GetTickCount64;
  if (ClickCount = 2) then App.MouseWord(Ln, Col)
  else if ClickCount >= 3 then App.MouseLine(Ln)
  else App.MousePress(P, Ln, Col, ssShift in Shift);
  App.cur := P;
  SelDragging := ClickCount = 1;
  DragPane := P;
  AfterKey;
end;

procedure TMainForm.CtxClick(Sender: TObject);
begin
  case (Sender as Menus.TMenuItem).Name of
    'cut': App.RunCommand(cmCut);
    'copy': App.RunCommand(cmCopy);
    'paste': App.RunCommand(cmPaste);
    'all': App.RunCommand(cmSelectAll);
  end;
  AfterKey;
end;

procedure TMainForm.EditorMouseMove(Sender: TObject; Shift: TShiftState; X, Y: Integer);
var
  Ln: Int64;
  Col: Integer;
  W: TWin;
begin
  if SbDrag >= 0 then
    begin
    ScrollTo(SbDrag, Max(0.0, Min(1.0, (Y - SbRect(SbDrag).Top) / Max(1, SbRect(SbDrag).Bottom - SbRect(SbDrag).Top))));
    Exit;
    end;
  if (not SelDragging) or (not (ssLeft in Shift)) or App.Busy or App.Waiting then Exit;
  W := App.wins[DragPane];
  HitText(DragPane, X, Y, Ln, Col);
  { dragging past the top or bottom scrolls }
  if Y < (W.y + App.HdrRows) * LineH then Ln := Max(0, W.top - 1)
  else if Y >= (W.y + W.h) * LineH then Ln := W.top + App.WinRows(W);
  App.cur := DragPane;
  App.MouseDrag(Ln, Col, ssAlt in Shift);
  W.scrolled := False;
  AfterKey;
end;

procedure TMainForm.EditorMouseUp(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  L1, L2: Int64;
  C1, C2: Integer;
  Sc_: TScrap;
begin
  SbDrag := -1;
  if SelDragging then
    begin
    SelDragging := False;
    { selected text is also the X11 primary selection (middle click pastes it) }
    if App.BlockRange(L1, C1, L2, C2) and (App.bDoc = App.CD) then
      begin
      Sc_ := App.ExtractBlock(App.CD, App.bKind, L1, C1, L2, C2);
      try
        try
          PrimarySelection.AsText := App.ScrapText(Sc_);
        except
        end;
      finally
        Sc_.Free;
      end;
    end;
  end;
end;

procedure TMainForm.EditorWheel(Sender: TObject; Shift: TShiftState; WheelDelta: Integer; MousePos: TPoint;
  var Handled: Boolean);
var
  P: Integer;
begin
  Handled := True;
  if App.Busy or App.Waiting then Exit;
  P := PaneAt(Editor.ScreenToClient(MousePos).Y);
  if ssCtrl in Shift then begin if WheelDelta > 0 then FontStep(1) else FontStep(-1); Exit; end;
  if WheelDelta > 0 then ScrollPane(P, -3) else ScrollPane(P, 3);
end;

{ ------------------------------------------------------------------ the tab bar }

procedure TMainForm.TabBarRedraw(Sender: TObject; Bitmap: TBGRABitmap);
var
  I, X, W, Tw, Avail, N: Integer;
  D: TDoc;
  Nm: String;
  Act: Boolean;
begin
  Bitmap.Fill(Pix(Theme.Bg));
  Bitmap.FontQuality := fqFineAntialiasing;
  Bitmap.FontName := SansName;
  Bitmap.FontHeight := S_(14);
  Bitmap.FontStyle := [];
  N := App.docs.Count;
  SetLength(TabRects, N);
  SetLength(CloseRects, N);
  Avail := TabBar.Width - S_(60);
  Tw := Min(S_(210), Max(S_(90), Avail div Max(1, N)));
  X := S_(8);
  for I := 0 to N - 1 do
    begin
    D := TDoc(App.docs[I]);
    Act := D = App.CD;
    Nm := ExtractFileName(D.Name);
    if Nm = '' then Nm := D.Name;
    if Nm = '' then Nm := '(no name)';
    TabRects[I] := Rect(X, S_(5), X + Tw, TabBar.Height - S_(3));
    CloseRects[I] := Rect(X + Tw - S_(24), S_(10), X + Tw - S_(6), TabBar.Height - S_(8));
    if Act then Bitmap.FillRoundRectAntialias(X, S_(5), X + Tw, TabBar.Height - S_(3), S_(8), S_(8), Pix(Theme.AccentSoft))
    else if I = TabHover then Bitmap.FillRoundRectAntialias(X, S_(5), X + Tw, TabBar.Height - S_(3), S_(8), S_(8), Pix(Theme.Hover));
    { cut the name to fit }
    while (Length(Nm) > 3) and (Bitmap.TextSize(Nm).cx > Tw - S_(46)) do Nm := Copy(Nm, 1, Length(Nm) - 2) + '…';
    Bitmap.TextOut(X + S_(12), S_(9), Nm, Pix(Theme.Text));
    if D.Modified then
      Bitmap.FillEllipseAntialias(X + Tw - S_(15), TabBar.Height div 2, S_(4), S_(4), Pix(Theme.Accent))
    else if Act or (I = TabHover) then
      begin
      if I = CloseHover then
        Bitmap.FillRoundRectAntialias(CloseRects[I].Left, CloseRects[I].Top, CloseRects[I].Right, CloseRects[I].Bottom,
                                      S_(4), S_(4), Pix(Theme.Line));
      Bitmap.TextOut(X + Tw - S_(20), S_(9), '×', Pix(Theme.Muted));
      end;
    X := X + Tw + S_(4);
    end;
  PlusRect := Rect(X, S_(5), X + S_(30), TabBar.Height - S_(3));
  if TabHover = N then Bitmap.FillRoundRectAntialias(PlusRect.Left, PlusRect.Top, PlusRect.Right, PlusRect.Bottom, S_(8), S_(8), Pix(Theme.Hover));
  Bitmap.TextOut(X + S_(9), S_(7), '+', Pix(Theme.Muted));
  Bitmap.HorizLine(0, TabBar.Height - 1, TabBar.Width, Pix(Theme.Line), dmSet);
end;

procedure TMainForm.TabMouseMove(Sender: TObject; Shift: TShiftState; X, Y: Integer);
var
  I, H, C: Integer;
begin
  H := -1; C := -1;
  for I := 0 to High(TabRects) do
    if PtInRect(TabRects[I], Point(X, Y)) then begin H := I; if PtInRect(CloseRects[I], Point(X, Y)) then C := I; end;
  if PtInRect(PlusRect, Point(X, Y)) then H := Length(TabRects);
  if (H <> TabHover) or (C <> CloseHover) then begin TabHover := H; CloseHover := C; TabBar.DiscardBitmap; end;
end;

procedure TMainForm.TabMouseLeave(Sender: TObject);
begin
  TabHover := -1; CloseHover := -1;
  TabBar.DiscardBitmap;
end;

procedure TMainForm.CloseTab(I: Integer);
var
  D: TDoc;
begin
  if (I < 0) or (I >= App.docs.Count) then Exit;
  D := TDoc(App.docs[I]);
  App.ShowDoc(App.CW, D);
  App.Busy := True;
  try
    try
      App.RunCommand(uDefs.cmExit);
    except
      on E: EHangup do ;
    end;
  finally
    App.Busy := False;
  end;
  AfterKey;
end;

procedure TMainForm.TabMouseUp(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  I: Integer;
begin
  if App.Busy or App.Waiting then Exit;
  if PtInRect(PlusRect, Point(X, Y)) then
    begin
    App.RunCommand(cmNewFile);
    AfterKey;
    Exit;
    end;
  for I := 0 to High(TabRects) do
    if PtInRect(TabRects[I], Point(X, Y)) then
      begin
      if (Button = mbMiddle) or ((Button = mbLeft) and PtInRect(CloseRects[I], Point(X, Y)) and
         (not TDoc(App.docs[I]).Modified)) then CloseTab(I)
      else if Button = mbLeft then begin App.ShowDoc(App.CW, TDoc(App.docs[I])); AfterKey; end;
      Exit;
      end;
end;

{ ------------------------------------------------------------------ the status bar }

procedure TMainForm.StatusRedraw(Sender: TObject; Bitmap: TBGRABitmap);
var
  Fixed, Msg, RightS, Nm: String;
  X, Wd, Ty: Integer;
  Col: TBGRAPixel;
begin
  Bitmap.Fill(Pix(Theme.Panel));
  Bitmap.HorizLine(0, 0, StatusBar.Width, Pix(Theme.Line), dmSet);
  if (App = nil) or (App.nwins = 0) then Exit;
  Bitmap.FontQuality := fqFineAntialiasing;
  Bitmap.FontName := SansName;
  Bitmap.FontHeight := S_(14);
  Bitmap.FontStyle := [];
  Ty := S_(5);
  { INS / OVR, line:column, the modes that are on, the file (the folder left off) }
  Fixed := App.StatusMode + '   ' + App.StatusPos(App.CW);
  if App.StatusFlags <> '' then Fixed := Fixed + '   ' + App.StatusFlags;
  X := S_(12);
  Bitmap.TextOut(X, Ty, Fixed, Pix(Theme.Muted));
  Inc(X, Bitmap.TextSize(Fixed).cx + S_(24));
  Nm := App.StatusName(App.CW, 60);
  Bitmap.TextOut(X, Ty, Nm, Pix(Theme.Text));
  Inc(X, Bitmap.TextSize(Nm).cx + S_(24));
  { the right side: the file's kind and size }
  RightS := 'UTF-8';
  if App.CD.Eol = eolCRLF then RightS := RightS + '   CRLF' else RightS := RightS + '   LF';
  RightS := RightS + '   ' + IntToStr(App.CD.WindowBytes div 1024) + 'K';
  Wd := Bitmap.TextSize(RightS).cx;
  Bitmap.TextOut(StatusBar.Width - Wd - S_(12), Ty, RightS, Pix(Theme.Muted));
  { what happened, or help for what was just done; it takes the room that is left }
  if App.msgText <> '' then begin Msg := App.msgText; Col := Pix(Theme.Accent); end
  else begin Msg := App.StatusHint; Col := Pix(Theme.Muted); end;
  if Msg <> '' then
    begin
    Bitmap.ClipRect := Rect(X, 0, StatusBar.Width - Wd - S_(24), StatusBar.Height);
    Bitmap.TextOut(X, Ty, Msg, Col);
    Bitmap.NoClip;
    end;
end;

{ ------------------------------------------------------------------ start up, test hooks }

procedure TMainForm.FormShowOnce(Sender: TObject);
begin
  OnShow := nil;
  Tm('shown');
  UpdateView;
  AfterKey;
  Tm('first view');
  if Cmd.MenuN >= 0 then
    begin
    OpenMenu(Min(Cmd.MenuN, High(MenuDefs)));
    end;
  if (Cmd.Keys <> '') or (Cmd.Mouse <> '') or (Cmd.ScreenShot <> '') or (Cmd.DumpFile <> '') or (Cmd.Dialog <> '') then
    begin
    ScriptTimer.Interval := Max(500, Cmd.WaitSec * 1000);
    ScriptTimer.Enabled := True;
    end;
  Editor.SetFocus;
end;

procedure TMainForm.ScriptTick(Sender: TObject);
var
  Parts: TStringList;
  I: Integer;
  K: TKey;
  Img: TBitmap;
  Png: TPortableNetworkGraphic;
  SL: TStringList;
  Ln: Int64;
  Ev, Fp, Fr: String;
  P1, Cl: Integer;
  Blk: Int64;
  Sc2: TScrap;
  L1, L2: Int64;
  C1, C2: Integer;
begin
  ScriptTimer.Enabled := False;
  if Cmd.Keys <> '' then
    begin
    Parts := TStringList.Create;
    try
      Parts.Delimiter := ' ';
      Parts.StrictDelimiter := True;
      Parts.DelimitedText := Cmd.Keys;
      for I := 0 to Parts.Count - 1 do
        if Parts[I] <> '' then
          begin
          K := KeyFromName(Parts[I]);
          if K.code <> kcNone then Feed(K);
          end;
    finally
      Parts.Free;
    end;
    Cmd.Keys := '';
  end;
  if Cmd.Mouse <> '' then
    begin
    Parts := TStringList.Create;
    try
      Parts.Delimiter := ' ';
      Parts.StrictDelimiter := True;
      Parts.DelimitedText := Cmd.Mouse;
      for I := 0 to Parts.Count - 1 do
        begin
        Ev := Parts[I];
        if Length(Ev) < 3 then Continue;
        P1 := PosEx(':', Ev, 3);
        Ln := StrToInt64Def(Copy(Ev, 3, IfThen(P1 > 0, P1 - 3, 20)), 0);
        if P1 > 0 then Cl := StrToIntDef(Copy(Ev, P1 + 1, 20), 0) else Cl := 0;
        case Ev[1] of
          'p': App.MousePress(App.cur, Ln, Cl, False);
          'e': App.MousePress(App.cur, Ln, Cl, True);
          'd': App.MouseDrag(Ln, Cl, False);
          'c': App.MouseDrag(Ln, Cl, True);
          'w': App.MouseWord(Ln, Cl);
          'l': App.MouseLine(Ln);
        end;
        App.AfterCommand;
        end;
    finally
      Parts.Free;
    end;
    AfterKey;
    Cmd.Mouse := '';
  end;
  if Cmd.Dialog <> '' then
    begin
    case Cmd.Dialog of
      'about': DoGuiCmd(gAbout);
      'keys': DoGuiCmd(gKeys);
      'font': DoGuiCmd(gFontPick);
      'colors': DoGuiCmd(gColorsPick);
      'find': begin Ev := 'IW'; FindReplaceDialog(Self, Theme, False, Fp, Fr, Ev); end;
      'replace': begin Ev := 'I'; Fp := 'foo'; Fr := 'bar'; FindReplaceDialog(Self, Theme, True, Fp, Fr, Ev); end;
      'ask': AskDialog(Self, Theme, 'Replace (Yes/No/Only/Global/Quit):', 'YNOGQ');
      'save': AskDialog(Self, Theme, 'Save changes to notes.txt? (Y/N, Esc = cancel)', 'YN');
      'input': begin Ev := ''; InputDialog(Self, Theme, 'line number', '', Ev); end;
    end;
    Cmd.Dialog := '';
  end;
  Application.ProcessMessages;
  if Cmd.ScreenShot <> '' then
    begin
    Img := GetFormImage;
    Png := TPortableNetworkGraphic.Create;
    try
      Png.Assign(Img);
      Png.SaveToFile(Cmd.ScreenShot);
    finally
      Png.Free;
      Img.Free;
    end;
  end;
  if Cmd.DumpFile <> '' then
    begin
    SL := TStringList.Create;
    try
      SL.Add('file=' + App.CD.Name);
      SL.Add('line=' + IntToStr(App.CW.line + 1));
      SL.Add('col=' + IntToStr(App.CW.col + 1));
      SL.Add('modified=' + IntToStr(Ord(App.CD.Modified)));
      SL.Add('message=' + App.msgText);
      SL.Add('docs=' + IntToStr(App.docs.Count));
      Ev := '';
      for I := 0 to App.docs.Count - 1 do Ev := Ev + ExtractFileName(TDoc(App.docs[I]).Name) + ',';
      SL.Add('names=' + Ev);
      SL.Add('panes=' + IntToStr(App.nwins));
      Ev := '';
      if App.BlockRange(L1, C1, L2, C2) and (App.bDoc = App.CD) then
        begin
        Sc2 := App.ExtractBlock(App.CD, App.bKind, L1, C1, L2, C2);
        try
          Ev := StringReplace(App.ScrapText(Sc2), #10, '\n', [rfReplaceAll]);
        finally
          Sc2.Free;
        end;
        end;
      SL.Add('selection=' + Ev);
      Ln := 0;
      while App.CD.Seek(Ln) = Ln do begin SL.Add('|' + App.CD.Get(Ln)); Inc(Ln); end;
      SL.SaveToFile(Cmd.DumpFile);
    finally
      SL.Free;
    end;
  end;
  if (Cmd.ScreenShot <> '') or (Cmd.DumpFile <> '') then
    begin
    if Cmd.SaveSettings then Self.SaveSettings;
    App.running := False;
    Application.Terminate;
  end;
end;

end.
