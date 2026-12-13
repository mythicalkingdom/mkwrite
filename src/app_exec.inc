{ ===================================================================== prompts (shared) }

function TApp.PromptInt(const title: string; def, lo, hi: Integer; out v: Integer): Boolean;
var
  s: string;
begin
  Result := False;
  if not Prompt(title, IntToStr(def), s) then Exit;
  v := StrToIntDef(Trim(s), lo - 1);
  if (v < lo) or (v > hi) then begin
    Msg('Please enter a number from ' + IntToStr(lo) + ' to ' + IntToStr(hi));
    Exit;
  end;
  Result := True;
end;

{ ===================================================================== command dispatch }

function MenuIdx(hot: Char): Integer;
var
  i: Integer;
begin
  for i := 0 to High(Menus) do
    if Menus[i].hot = hot then Exit(i);
  Result := 0;
end;

procedure TApp.FindCommand(const first: string);
begin
  Msg('Find a command is only in the terminal editor; F1 lists the commands');
end;

procedure TApp.Execute(cmd: TCmd);
var
  v: Integer;
  s: string;
begin
  lastCmd := cmd;
  case cmd of
    { --- cursor --- }
    cmCursorUp: if optBox then DoBoxMove(1) else MoveUp;
    cmCursorDown: if optBox then DoBoxMove(3) else MoveDown;
    cmCursorLeft: if optBox then DoBoxMove(4) else begin if CW.col > 0 then Dec(CW.col); end;
    cmCursorRight: if optBox then DoBoxMove(2) else begin if CW.col < MAXCOL then Inc(CW.col); end;
    cmBegLine: CW.col := 0;
    cmEndLine: CW.col := EndCol(CurText);
    cmBegFile: DoBegEndFile(False);
    cmEndFile: DoBegEndFile(True);
    cmBegScreen: begin CW.line := CW.top; GoLine(CW.line); end;
    cmEndScreen: begin GoLine(CW.top + WinRows(CW) - 1); end;
    cmGotoBlockBeg: DoGotoBlock(False);
    cmGotoBlockEnd: DoGotoBlock(True);
    cmGotoLine: DoGotoLine;
    cmPageDown: MovePage(1, False);
    cmPageUp: MovePage(-1, False);
    cmHalfPgDn: MovePage(1, True);
    cmHalfPgUp: MovePage(-1, True);
    cmLineUp: ScrollView(-1, True);
    cmLineDown: ScrollView(1, True);
    cmScrollUp: ScrollView(-1, False);
    cmScrollDown: ScrollView(1, False);
    cmMakeTopofScreen: PlaceScreen(0);
    cmMakeCtrofScreen: PlaceScreen(1);
    cmMakeBotofScreen: PlaceScreen(2);
    cmScreenLeft: begin Dec(CW.left, scrStep); if CW.left < 0 then CW.left := 0; if CW.col >= CW.left + vCols then CW.col := CW.left + vCols - 1; end;
    cmScreenRight: begin Inc(CW.left, scrStep); if CW.col < CW.left then CW.col := CW.left; end;
    cmWordLeft: DoWordLeft;
    cmWordRight: DoWordRight;
    cmPrevPosition: begin
      if CW.prevValid then begin
        v := CW.col;
        s := '';
        GoLine(CW.prevLine);
        CW.col := CW.prevCol;
        SavePrev;
        CW.prevCol := v;
      end else Msg('No previous position');
    end;
    { --- editing --- }
    cmAddLine: begin CD.InsertLine(CW.line + 1, ''); Inc(CW.line); end;
    cmInsertLine: begin CD.InsertLine(CW.line, ''); Dec(CW.line); end;
    cmAlign: DoAlign;
    cmBackspace: DoBackspace;
    cmDelCh: DoDelCh;
    cmDelLine: begin
      KillText(kkLine, CurText);
      CD.DeleteLine(CW.line);
      GoLine(CW.line);
    end;
    cmDelLtWord: DoDelLtWord;
    cmDelRtWord: DoDelRtWord;
    cmDelToEol: begin
      s := CurText;
      v := 0;
      KillText(kkFrag, Copy(s, CurIdx(s, v), MaxInt));
      if v = 0 then SetCurText(Copy(s, 1, CurIdx(s, v) - 1));
    end;
    cmDupLine: begin CD.InsertLine(CW.line + 1, CurText); Inc(CW.line); end;
    cmGetPrev: DoGetPrev;
    cmJoinLine: DoJoinLine;
    cmLiteral: DoLiteral;
    cmReturn: DoReturn;
    cmSplitLine: DoSplitLine;
    cmUnKill: DoUnKill;
    cmUndoCursorline: DoUndoLine;
    cmTabRt: DoTab(True);
    cmTabLt: DoTab(False);
    cmWrapPara: DoWrapPara;
    cmCenterLine: DoCenterLine;
    cmFilterBlock: DoFilterBlock;
    cmNotModified: begin CD.MarkSaved; CD.Modified := False; Msg('File marked as not modified'); end;
    cmUndo: DoUndoRedo(False);
    cmRedo: DoUndoRedo(True);
    cmCompile: DoCompile;
    cmGrepFind: DoGrep;
    cmNextError: DoNextError(1);
    cmPrevError: DoNextError(-1);
    cmTag: DoTag;
    cmCurrentFilename: TypeText(CD.Name);
    cmInsertDate: TypeText(FormatDateTime('yyyy-mm-dd hh:nn', Now));
    cmInsertTime: TypeText(FormatDateTime('hh:nn:ss', Now));
    cmMatch: DoMatch;
    { --- blocks --- }
    cmDropAnchor: MarkToggle(bkStream, True);
    cmMarkCharacter: MarkToggle(bkStream, False);
    cmMarkLine: MarkToggle(bkLine, False);
    cmMarkColumn: MarkToggle(bkColumn, True);
    cmMarkBlockBegin: MarkBegin;
    cmMarkBlockEnd: MarkEnd;
    cmUnmarkBlock: begin ClearBlock; selByKey := False; end;
    cmSelectAll: DoSelectAll;
    cmCopyBlock: DoCopyMove(False, False);
    cmCopyOverBlock: DoCopyMove(False, True);
    cmMoveBlock: DoCopyMove(True, False);
    cmDeleteBlock: DoDeleteBlock;
    cmCopy: DoCutCopy(False);
    cmCut: DoCutCopy(True);
    cmPaste: DoPaste(False);
    cmPasteOver: DoPaste(True);
    cmShiftLeft: DoShift(False);
    cmShiftRight: DoShift(True);
    cmStoreScrbuff: DoScratch(0);
    cmAppendScrbuff: DoScratch(1);
    cmGetScrbuff: DoScratch(2);
    cmReadBlock: DoReadBlock;
    cmWriteBlock: DoWriteBlock;
    { --- files --- }
    cmEditFile: DoEditFile;
    cmNewFile: DoNewFile;
    cmChangeFilename: DoChangeName;
    cmNextFile: DoNextPrevFile(1);
    cmPrevFile: DoNextPrevFile(-1);
    cmSaveFile: SaveDoc(CD);
    cmExit: DoExit(0);
    cmFile: DoExit(1);
    cmPQuit: DoExit(2);
    cmQuit: DoExit(3);
    cmGExit: DoGlobal(0);
    cmGFile: DoGlobal(1);
    cmGPQuit: DoGlobal(2);
    cmGSave: DoGlobal(3);
    cmKillFile: DoKillFile;
    cmShell: DoShell;
    cmDos: DoDos;
    cmPrintAll: DoPrint(True);
    cmPrintBlock: DoPrint(False);
    cmPrintEject: DoPrintEject;
    cmSetPrintLeftMargin: if PromptInt('Printer left margin [0..80]: <Esc = Abort>', printLeft, 0, 80, v) then printLeft := v;
    cmSetPrintPageSize: if PromptInt('Printer page size [0..400]: <Esc = Abort>', printPage, 0, 400, v) then printPage := v;
    { --- windows --- }
    cmHorizontalWindow: WinSplit;
    cmCloseWindow: WinClose;
    cmOneWindow: WinOne;
    cmNextWindow: WinNext(1);
    cmPrevWindow: WinNext(-1);
    cmGrowWindow: WinResize(True);
    cmShrinkWindow: WinResize(False);
    cmZoomWindow: begin if nwins > 1 then zoomed := not zoomed else Msg('There is only one window'); end;
    { --- macros --- }
    cmMacroRecord: DoMacroRecord;
    cmExecuteScrap: DoMacroPlay('');
    cmMacroRead: DoMacroFile(False);
    cmMacroWrite: DoMacroFile(True);
    { --- search --- }
    cmFind: DoFind(False);
    cmFindReplace: DoFind(True);
    cmRepeatFind: DoRepeatFind;
    { --- options --- }
    cmToggleInsert: begin optInsert := not optInsert; end;
    cmToggleIndent: begin optIndent := not optIndent; if optIndent then Msg('AutoIndent ON') else Msg('AutoIndent OFF'); end;
    cmToggleWordwrap: begin optWrap := not optWrap; if optWrap then Msg('WordWrap ON') else Msg('WordWrap OFF'); end;
    cmToggleBoxDraw: begin optBox := not optBox; if optBox then Msg('Box drawing ON') else Msg('Box drawing OFF'); end;
    cmToggleEnterMatching: begin optMatching := not optMatching; if optMatching then Msg('EnterMatching ON') else Msg('EnterMatching OFF'); end;
    cmToggleSmartTabs: begin optSmart := not optSmart; if optSmart then Msg('Smart tabs ON') else Msg('Smart tabs OFF'); end;
    cmToggleTabsExpand: begin
      Info(CD).expand := not Info(CD).expand;
      if Info(CD).expand then Msg('Tab key inserts blanks') else Msg('Tab key inserts a physical tab');
    end;
    cmToggleTabsOut: begin optTabsOut := not optTabsOut; if optTabsOut then Msg('Tabs out ON: blanks become tabs on save') else Msg('Tabs out OFF'); end;
    cmToggleBakups: begin optBackup := not optBackup; if optBackup then Msg('Backup files ON (.bak)') else Msg('Backup files OFF'); end;
    cmSetRmargin: if PromptInt('right margin [1..300]: <Esc = abort>', rmargin, 1, 300, v) then begin rmargin := v; optWrap := True; end;
    cmSetPtabwidth: if PromptInt('Physical tab width [1..16]: <Esc = abort>', ptab, 1, 16, v) then ptab := v;
    cmSetCtabwidth: if PromptInt('C tab width [1..16]: <Esc = abort>', ctab, 1, 16, v) then ctab := v;
    { --- other --- }
    cmColors: ShowColors;
    cmQuickHelp: ShowHelp;
    cmFindCommand: FindCommand('');
    cmMainMenu: RunMenu(-1);
    cmMenuFile: RunMenu(MenuIdx('F'));
    cmMenuPrint: RunMenu(MenuIdx('P'));
    cmMenuQuit: RunMenu(MenuIdx('Q'));
  end;
end;

procedure TApp.DoGotoBlock(atEnd: Boolean);
var
  l1, l2: Int64;
  c1, c2: Integer;
begin
  if not BlockRange(l1, c1, l2, c2) then begin Msg('No block marked'); Exit; end;
  if bDoc <> CD then ShowDoc(CW, bDoc);
  SavePrev;
  if atEnd then begin
    GoLine(l2);
    if bKind = bkLine then CW.col := 0 else CW.col := c2;
  end else begin
    GoLine(l1);
    if bKind = bkLine then CW.col := 0 else CW.col := c1;
  end;
end;

