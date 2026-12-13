unit uGuiApp;
{$mode objfpc}{$H+}
{ The GUI front end of the editor core (uApp): prompts and questions as dialogs, the system clipboard,
  native file dialogs, key events delivered by the main form. Drawing is done by the main form (uMain). }

interface

uses
  Classes, SysUtils, Forms, Controls, Dialogs, Clipbrd, LCLType, Graphics, Math, {$IFDEF UNIX}BaseUnix, Unix,{$ENDIF}
  uKeyDefs, uText, uDoc, uDefs, uHelpData, uApp, uTheme, uDialogs;

const
  { gui.keymap = cua : the usual desktop shortcuts (Ctrl+C, Ctrl+X, Ctrl+V, Ctrl+Z, Ctrl+S ...) on top of the
    QEdit keys. Ctrl+O, Ctrl+Q and the other prefix keys give up their two-key commands for it. }
  CuaOverlay =
    'key C-c = Copy' + LineEnding +
    'key C-x = Cut' + LineEnding +
    'key C-v = Paste' + LineEnding +
    'key C-z = Undo' + LineEnding +
    'key C-y = Redo' + LineEnding +
    'key C-a = SelectAll' + LineEnding +
    'key C-s = SaveFile' + LineEnding +
    'key C-n = NewFile' + LineEnding +
    'key C-w = Exit' + LineEnding +
    'key C-f = Find' + LineEnding +
    'key C-h = FindReplace' + LineEnding +
    'key F3 = RepeatFind' + LineEnding +
    'key C-g = GotoLine' + LineEnding +
    'key C-p = PrintAll' + LineEnding +
    'key C-d = DupLine' + LineEnding +
    'key C-BS = DelLtWord' + LineEnding +
    'key C-DEL = DelRtWord' + LineEnding +
    'key C-HOME = BegFile' + LineEnding +
    'key C-END = EndFile' + LineEnding +
    'key C-PGUP = PrevFile' + LineEnding +
    'key C-PGDN = NextFile' + LineEnding +
    'key C-TAB = NextFile' + LineEnding +
    'key C-S-TAB = PrevFile' + LineEnding +
    { Ctrl+O opens a file: its two-key window commands go (the Window menu and Ctrl+K O/G/T/I remain) }
    'key C-o c = none' + LineEnding + 'key C-o g = none' + LineEnding + 'key C-o h = none' + LineEnding +
    'key C-o n = none' + LineEnding + 'key C-o o = none' + LineEnding + 'key C-o p = none' + LineEnding +
    'key C-o s = none' + LineEnding + 'key C-o z = none' + LineEnding + 'key C-o m = none' + LineEnding +
    'key C-o w = none' + LineEnding + 'key C-o r = none' + LineEnding +
    'key C-o = EditFile' + LineEnding;

type
  TMenuRequest = procedure(Idx: Integer) of object;

  TGuiApp = class(TApp)
  public
    OwnerForm: TForm;
    Th: TTheme;
    KeyQ: array of TKey;
    Waiting, Busy, AbortFlag, Starting: Boolean;
    OnRefresh: TNotifyEvent;
    OnMenu: TMenuRequest;
    OnColors: TNotifyEvent;
    cmdDoc: TDoc;
    Answers: TStringList;       { canned replies to dialogs (--answer, for tests); '<esc>' cancels }
    { gui.* settings read from the config file }
    gFont: String;
    gSize: Integer;
    gDark, gLineNums, gSessionOn: Boolean;
    gKeymap: String;
    gWinW, gWinH: Integer;
    gColors: TStringList;        { 'dark.text=#RRGGBB' }
    gSession: TStringList;       { 'path|line' }
    constructor Create;
    destructor Destroy; override;
    procedure PushKey(const K: TKey);
    function Canned(out A: String): Boolean;
    function Prompt(const title, initial: string; out res: string): Boolean; override;
    function AskKey(const text, valid: string): Char; override;
    function PickFile(const spec: string; out res: string): Boolean; override;
    procedure ShowHelp; override;
    procedure RunMenu(startIdx: Integer); override;
    procedure ShowColors; override;
    procedure Refresh; override;
    function WaitKey: TKey; override;
    function AbortRequested: Boolean; override;
    procedure RunShell; override;
    procedure RunCommandUI(const cmd: string); override;
    function PromptFile(const title, initial: string; forSave: Boolean; out res: string): Boolean; override;
    function ChooseFiles(out spec: string): Boolean; override;
    function FindDialog(replace: Boolean; var pat, repl, opts: string): Boolean; override;
    function ConfigLine(const k, v: string): Boolean; override;
    procedure ClipboardSet(const s: string); override;
    function ClipboardGet(out s: string): Boolean; override;
    function KeepEmptyWindow: Boolean; override;
    procedure HelpLines(L: TStrings);
  end;

implementation

{ the QEdit prompts end in "<Esc = abort>" and a colon: a dialog has its own buttons }
function CleanTitle(const T: String): String;
var
  P: Integer;
begin
  Result := T;
  P := Pos('<Esc', Result);
  if P > 0 then Result := Trim(Copy(Result, 1, P - 1));
  if (Result <> '') and (Result[Length(Result)] = ':') then SetLength(Result, Length(Result) - 1);
end;

constructor TGuiApp.Create;
begin
  inherited Create;
  optShiftSelect := True;
  optLastPrompt := True;      { closing the last file leaves an empty window (KeepEmptyWindow) instead of quitting }
  gSize := 15;
  gKeymap := 'qedit';
  Answers := TStringList.Create;
  gColors := TStringList.Create;
  gSession := TStringList.Create;
  gSessionOn := True;
end;

destructor TGuiApp.Destroy;
begin
  Answers.Free;
  gColors.Free;
  gSession.Free;
  inherited Destroy;
end;

function TGuiApp.Canned(out A: String): Boolean;
begin
  Result := Answers.Count > 0;
  if Result then begin A := Answers[0]; Answers.Delete(0); end else A := '';
end;

procedure TGuiApp.PushKey(const K: TKey);
begin
  SetLength(KeyQ, Length(KeyQ) + 1);
  KeyQ[High(KeyQ)] := K;
end;

{ A command that wants another key (Literal, assigning a macro, resizing a window ...) waits here while
  the form goes on handling events. }
function TGuiApp.WaitKey: TKey;
begin
  Waiting := True;
  try
    repeat
      if Length(KeyQ) > 0 then
        begin
        Result := KeyQ[0];
        if Length(KeyQ) > 1 then Move(KeyQ[1], KeyQ[0], (Length(KeyQ) - 1) * SizeOf(TKey));
        SetLength(KeyQ, Length(KeyQ) - 1);
        Exit;
        end;
      Application.ProcessMessages;
      if Application.Terminated then raise EHangup.Create('closed');
      if Length(KeyQ) = 0 then Sleep(8);
    until False;
  finally
    Waiting := False;
  end;
end;

function TGuiApp.AbortRequested: Boolean;
begin
  Application.ProcessMessages;
  Result := AbortFlag;
  AbortFlag := False;
end;

procedure TGuiApp.Refresh;
begin
  if Assigned(OnRefresh) then OnRefresh(Self);
end;

function TGuiApp.Prompt(const title, initial: string; out res: string): Boolean;
begin
  if Canned(res) then begin Result := res <> '<esc>'; if not Result then res := ''; Exit; end;
  Result := InputDialog(OwnerForm, Th, CleanTitle(title), initial, res);
end;

function TGuiApp.AskKey(const text, valid: string): Char;
var
  A: String;
begin
  if Canned(A) then begin if (A = '') or (A = '<esc>') then Result := #27 else Result := UpCase(A[1]); Exit; end;
  Result := AskDialog(OwnerForm, Th, text, valid);
end;

function TGuiApp.PickFile(const spec: string; out res: string): Boolean;
var
  Dlg: TOpenDialog;
  Dir, Mask: String;
begin
  if Canned(res) then begin Result := res <> '<esc>'; Exit; end;
  Dir := ExtractFilePath(spec);
  Mask := ExtractFileName(spec);
  if Mask = '' then Mask := '*';
  Dlg := TOpenDialog.Create(OwnerForm);
  try
    if Dir <> '' then Dlg.InitialDir := Dir else Dlg.InitialDir := GetCurrentDir;
    Dlg.Filter := 'Matching ' + Mask + '|' + Mask + '|All files|*';
    Result := Dlg.Execute;
    if Result then res := Dlg.FileName else res := '';
  finally
    Dlg.Free;
  end;
end;

function TGuiApp.PromptFile(const title, initial: string; forSave: Boolean; out res: string): Boolean;
var
  OD: TOpenDialog;
  SD: TSaveDialog;
begin
  res := '';
  if Canned(res) then begin Result := res <> '<esc>'; if not Result then res := ''; Exit; end;
  if forSave then
    begin
    SD := TSaveDialog.Create(OwnerForm);
    try
      SD.Title := CleanTitle(title);
      SD.Options := SD.Options + [ofOverwritePrompt];
      if initial <> '' then
        begin
        SD.InitialDir := ExtractFilePath(initial);
        SD.FileName := ExtractFileName(initial);
        end;
      Result := SD.Execute;
      if Result then res := SD.FileName;
    finally
      SD.Free;
    end;
    end
  else
    begin
    OD := TOpenDialog.Create(OwnerForm);
    try
      OD.Title := CleanTitle(title);
      Result := OD.Execute;
      if Result then res := OD.FileName;
    finally
      OD.Free;
    end;
    end;
end;

function TGuiApp.ChooseFiles(out spec: string): Boolean;
var
  OD: TOpenDialog;
  I: Integer;
begin
  spec := '';
  if Starting then begin Result := False; Exit; end;     { no files named: an empty window, not a dialog }
  if Canned(spec) then begin Result := spec <> '<esc>'; Exit; end;
  OD := TOpenDialog.Create(OwnerForm);
  try
    OD.Title := 'Open files';
    OD.Options := OD.Options + [ofAllowMultiSelect];
    Result := OD.Execute;
    if Result then
      for I := 0 to OD.Files.Count - 1 do spec := spec + '"' + OD.Files[I] + '" ';
  finally
    OD.Free;
  end;
end;

function TGuiApp.FindDialog(replace: Boolean; var pat, repl, opts: string): Boolean;
var
  A: String;
  P: Integer;
begin
  if Canned(A) then
    begin
    { pattern^replacement^options }
    Result := A <> '<esc>';
    if not Result then Exit;
    P := Pos('^', A);
    if P = 0 then begin pat := A; Exit; end;
    pat := Copy(A, 1, P - 1);
    Delete(A, 1, P);
    P := Pos('^', A);
    if P = 0 then repl := A else begin repl := Copy(A, 1, P - 1); opts := UpperCase(Copy(A, P + 1, MaxInt)); end;
    Exit;
    end;
  Result := FindReplaceDialog(OwnerForm, Th, replace, pat, repl, opts);
end;

procedure TGuiApp.HelpLines(L: TStrings);
var
  ci: Integer;
  c: TCmd;
  keys, path: String;
begin
  for ci := 0 to High(HelpCats) do
    begin
    L.Add('=' + HelpCats[ci].title);
    for c := HelpCats[ci].first to HelpCats[ci].last do
      begin
      keys := KeysFor(bindMap, c);
      path := MenuPathFor(c);
      if (keys = '') and (path = '') then keys := '(no key)';
      L.Add(Format('%-20s', [CmdNames[c]]) + Format('%-34s', [keys]) + path);
      end;
    L.Add('');
    end;
end;

procedure TGuiApp.ShowHelp;
var
  L: TStringList;
begin
  L := TStringList.Create;
  try
    HelpLines(L);
    KeysDialog(OwnerForm, Th, L);
  finally
    L.Free;
  end;
end;

procedure TGuiApp.RunMenu(startIdx: Integer);
begin
  if Assigned(OnMenu) then OnMenu(startIdx);
end;

procedure TGuiApp.ShowColors;
begin
  if Assigned(OnColors) then OnColors(Self);
end;

{ F9: a terminal window next to the editor (the editor itself has no shell to suspend to) }
procedure TGuiApp.RunShell;
{$IFDEF UNIX}
var
  T: String;
  I: Integer;
const
  Cands: array[0..6] of String = ('x-terminal-emulator', 'gnome-terminal', 'konsole', 'xfce4-terminal',
                                  'mate-terminal', 'alacritty', 'xterm');
begin
  T := GetEnvironmentVariable('TERMINAL');
  if T <> '' then begin fpSystem(T + ' >/dev/null 2>&1 &'); Exit; end;
  for I := 0 to High(Cands) do
    if FileSearch(Cands[I], GetEnvironmentVariable('PATH')) <> '' then
      begin
      fpSystem(Cands[I] + ' >/dev/null 2>&1 &');
      Exit;
      end;
  Msg('No terminal program found (set TERMINAL)');
end;
{$ELSE}
begin
  ExecuteProcess('cmd.exe', '/c start cmd.exe');
end;
{$ENDIF}

{ Alt+F9: the command runs and its output goes to a log window, like Compile }
procedure TGuiApp.RunCommandUI(const cmd: string);
var
  St: Integer;
begin
  RunToLog(cmd, cmdDoc, '* Command Output *', St);
  Msg('Finished with status ' + IntToStr(St));
end;

procedure TGuiApp.ClipboardSet(const s: string);
begin
  try
    Clipboard.AsText := s;
  except
  end;
end;

function TGuiApp.ClipboardGet(out s: string): Boolean;
begin
  s := '';
  try
    if Clipboard.HasFormat(CF_TEXT) then s := Clipboard.AsText;
  except
    s := '';
  end;
  Result := s <> '';
end;

function TGuiApp.KeepEmptyWindow: Boolean;
begin
  Result := True;
end;

{ gui.font, gui.fontsize, gui.theme, gui.linenumbers, gui.keymap, gui.width, gui.height,
  gui.light.NAME / gui.dark.NAME = #RRGGBB, gui.session.N = path|line }
function TGuiApp.ConfigLine(const k, v: string): Boolean;
var
  N: Integer;
begin
  Result := False;
  if Copy(k, 1, 4) <> 'gui.' then Exit;
  Result := True;
  N := StrToIntDef(v, -1);
  if k = 'gui.font' then gFont := v
  else if (k = 'gui.fontsize') and (N >= 8) and (N <= 60) then gSize := N
  else if k = 'gui.theme' then gDark := SameText(v, 'dark')
  else if k = 'gui.linenumbers' then gLineNums := (v = '1') or SameText(v, 'on')
  else if k = 'gui.session' then gSessionOn := not ((v = '0') or SameText(v, 'off'))
  else if k = 'gui.keymap' then
    begin
    gKeymap := LowerCase(v);
    if gKeymap = 'cua' then ApplyBindings(CuaOverlay);
    end
  else if (k = 'gui.width') and (N > 300) then gWinW := N
  else if (k = 'gui.height') and (N > 200) then gWinH := N
  else if (Copy(k, 1, 10) = 'gui.light.') or (Copy(k, 1, 9) = 'gui.dark.') then gColors.Values[Copy(k, 5, MaxInt)] := v
  else if Copy(k, 1, 12) = 'gui.session.' then gSession.Values[Copy(k, 13, MaxInt)] := v
  else Result := False;
end;

end.
