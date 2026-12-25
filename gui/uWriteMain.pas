unit uWriteMain;
{$mode objfpc}{$H+}
{ The mkwrite main window: flat menu bar, formatting toolbar, the page view and a status strip. }

interface

uses
  Classes, SysUtils, Forms, Controls, Graphics, Dialogs, ExtCtrls, StdCtrls, LCLType, LCLIntf, Math,
  uRich, uOdt, uPdf, uMarkdown, uRtf, uDocx, uDocxOut, uRuler, uTabs, uTocDlg, uPrint, uPrintDlg, uSpell, uSymbolDlg, uRecovery, uCount, uBorderDlg, uSpacingDlg, uSpellDlg, uSpellBind, uGoogleDlg, uTemplates, uPreviewDlg, uRichView, uPageDlg, uHeaderDlg, uStyleDlg, uLinkDlg, uTableDlg, uPictureDlg, uGotoDlg, uFindDlg, uHtml, uListDlg, uBookmarkDlg, uFontDlg, uAboutDlg, uHelper, uHelperDlg, uVersion, uTheme, uFlat;

const
  HelperCmdBase = 1000;        { menu commands of helper actions: base + helper * 100 + action }

type
  TCommand = (cmNew, cmOpen, cmSave, cmSaveAs, cmClose, cmImportMd, cmExportPdf, cmExportDocx, cmExportHtml, cmExportHtmlBare, cmPageSetup, cmHeaderFooter, cmQuit, cmUndo, cmRedo, cmCut, cmCopy, cmPaste, cmSelectAll,
    cmBold, cmItalic, cmUnderline, cmStrike, cmLeft, cmCenter, cmRight, cmJustify, cmIndent, cmOutdent, cmBullets, cmNumbers, cmNormal, cmH1, cmH2, cmH3, cmPageBreak,
    cmDark, cmStyles, cmUpdateStyle, cmLink, cmUnlink, cmSpace100, cmSpace115, cmSpace150, cmSpace200,
    cmInsertTable, cmRowAbove, cmRowBelow, cmColLeft, cmColRight, cmDelRow, cmDelCol, cmDelTable, cmTableHeader, cmTableBorders, cmInsertPicture, cmPictureProps, cmKeepNext, cmFigure, cmCaption, cmWsKeys, cmWsQ, cmRuler, cmListOptions, cmRestartNumbering, cmBookmarks, cmDefaultFont, cmAbout, cmHelperEdit, cmHelperManage, cmSaveDefaults, cmResetDefaults, cmZoomIn, cmZoomOut, cmZoom100, cmFitWidth, cmFitPage, cmFind, cmReplace, cmFindNext, cmFindPrev, cmNextTab, cmPrevTab, cmInsertToc, cmUpdateToc, cmPrint, cmPasteText, cmSpell, cmSpellLang, cmTextColor, cmHighlight, cmHighlightToggle, cmSuper, cmSub, cmPageNumber, cmDate, cmTime, cmSymbols, cmRecent, cmWordCount, cmColBreak, cmSmart, cmPreview, cmNewTemplate, cmSaveTemplate, cmBorders, cmHLine, cmFootnote, cmCellShade, cmColWidth, cmSelRow, cmSelTable, cmNextSpell, cmPrevSpell, cmSpacing, cmMerge, cmSplit, cmSection, cmSendGoogle, cmGoogleSettings);

  { one open document: its view, and its file name and whether it has unsaved changes while it is not the current one }
  TDocTab = class
    View: TRichView;
    FileName: string;
    Modified: Boolean;
    RecId: Integer;               { the number of its recovery copy, 0 = none yet }
    RecDirty: Boolean;            { changed since the recovery copy was written }
  end;

  TMainForm = class(TForm)
  private
    FMenu: TFlatMenuBar;
    FView: TRichView;             { the view of the current tab }
    FDocs: TList;                 { of TDocTab }
    FCur: Integer;                { index of the current tab }
    FTabBar: TFlatTabs;
    FBar: TPanel;
    FFont: TFlatCombo;
    FHeaderForm: THeaderForm;      { the header and footer window, while it is open }
    FFmtTarget: TRichView;         { the header or footer editor the formatting buttons act on, or nil: the document }
    FSize: TFlatCombo;
    FStyle: TFlatCombo;
    FCharStyle: TFlatCombo;
    FStatus: TFlatStatus;
    FRuler: TFlatRuler;
    FBtn: array[TCommand] of TFlatTool;
    FFileName: string;            { of the current tab }
    FModified: Boolean;
    FFindForm: TFindForm;
    FSpell: Boolean;
    FSmartText: Boolean;
    FPrintPaper, FPrintOrient: Integer;     { the paper and orientation chosen for printing: 0 = as the document }
    FAutosave, FRecTimer: TTimer;
    FRecentList: TFlatList;
    FRecentItems, FRecentPaths: TStringList;
    FRecNext: Integer;
    FPalette: TFlatPalette;
    FPaletteFor: TCommand;
    FWsQ: Boolean;                { ^Q is a prefix too (off by default: Ctrl+Q quits) }
    FWs: Boolean;                 { the WordStar-style keys are on }
    FPrefix: Char;                { #0, or the prefix key pressed: K, Q or P }
    FSyncing: Boolean;
    FNotice: string;              { shown in the status bar until the next change }
    FHelpers: array of THelperInfo;
    FHelperKeys: TStringList;     { 'combo|helper/action' from the helpers file }
    FHelperCmds: TStringList;     { the command lines of the helpers file }
    procedure LoadHelpers;
    function HelpersPath: string;
    procedure AddHelperMenu;
    procedure RunHelperAction(HelperIdx, ActionIdx: Integer; Edit: Boolean);
    procedure EditHelperText;
    procedure ManageHelpers;
    function HelperKeyCheck(const Combo, Who: string): string;
    procedure HelperWait;
    procedure BuildMenus;
    procedure BuildToolbar;
    function AddButton(const Cap, Tip: string; Cmd: TCommand; x: Integer; Style: TFontStyles = []): TFlatTool;
    procedure MenuCommand(Cmd: Integer);
    procedure ButtonClick(Sender: TObject);
    procedure FormKey(Sender: TObject; var Key: Word; Shift: TShiftState);
    procedure ViewMouse(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
    procedure ApplyTheme;
    procedure Run(Cmd: TCommand);
    procedure FontSelect(Sender: TObject);
    procedure SizeSelect(Sender: TObject);
    procedure StyleSelect(Sender: TObject);
    procedure CharStyleSelect(Sender: TObject);
    procedure RefreshStyles(d: TRichDoc);
    procedure ViewState(Sender: TObject);
    procedure UpdateRuler(Sender: TObject);
    procedure RulerIndents(Sender: TObject; ALeft, AFirst, ARight: Integer);
    procedure RulerTabs(Sender: TObject; const Tabs: TTabArray);
    procedure HeaderFooterRequest(Sender: TObject);
    procedure ViewModified(Sender: TObject);
    procedure UpdateTitle;
    function ConfirmDiscard: Boolean;
    function OpenFile(const Fn: string): Boolean;
    function CreateView: TRichView;
    function NewTab: TDocTab;
    procedure SwitchTo(Index: Integer);
    procedure CloseTab(Index: Integer);
    procedure OpenInTab(const Fn: string);
    procedure OpenUser(const Fn: string);
    procedure ShowWordCount;
    procedure AddRecent(const Fn: string);
    procedure ShowRecent;
    procedure RecentPicked(Sender: TObject);
    procedure FilesDropped(Sender: TObject; const FileNames: array of string);
    procedure TabSelected(Sender: TObject; Index: Integer);
    procedure TabClosed(Sender: TObject; Index: Integer);
    procedure TabMoved(Sender: TObject; From, To_: Integer);
    procedure RestoreTabs;
    procedure OfferRecovery;
    procedure RecoveryTimer(Sender: TObject);
    procedure AutosaveTick(Sender: TObject);
    procedure RemoveRecovery(t: TDocTab);
    procedure CycleTab(Delta: Integer);
    function SaveFile(const Fn: string): Boolean;
    function DoSave(AsNew: Boolean): Boolean;
    procedure DoExportPdf;
    procedure DoExportDocx;
    procedure DoExportHtml(Css: Boolean);
    procedure ListOptions;
    procedure DefaultFont;
    procedure SaveDefaults;
    procedure StartDocument;
    function DefaultsPath: string;
    procedure Bookmarks;
    procedure EditLink;
    procedure FindAction(Act: TFindAction; const Find, Repl: string; MatchCase, Whole: Boolean);
    procedure OpenFind(ReplaceMode: Boolean);
    function WsKey(Key: Word; Shift: TShiftState): Boolean;
    function WsCommand(Prefix, C: Char): Boolean;
    procedure WsReadFile;
    procedure WsWriteBlock;
    procedure WsGoto;
    procedure InsertTable;
    procedure InsertToc;
    procedure DoPrint(PreviewFirst: Boolean);
    procedure NewFromTemplate;
    procedure ParaBorders;
    procedure Footnote;
    procedure ColumnWidth;
    procedure SaveClicked(Sender: TObject);
    function Fmt: TRichView;
    procedure FocusFmt;
    procedure SyncToolbar(V: TRichView);
    procedure HeaderPaneEnter(Sender: TObject);
    procedure HeaderPaneState(Sender: TObject);
    procedure HeaderChanged(Sender: TObject);
    procedure HeaderClosed(Sender: TObject);
    procedure InstallAndEnableSpell;
    procedure SectionBreak;
    procedure NextSpell(Forward: Boolean);
    procedure ParaSpacingDialog;
    procedure CellShading;
    procedure SaveAsTemplate;
    procedure DoSendGoogle;
    procedure InsertPageNumber;
    procedure SymbolInserted(const S: UnicodeString);
    procedure ShowPalette(Cmd: TCommand);
    procedure PalettePicked(Sender: TObject);
    procedure ToggleSpell;
    procedure ChooseSpellLanguage;
    procedure ToggleSmart;
    procedure InsertPicture;
    procedure PictureProps;
    procedure LinkClicked(Sender: TObject; const URL: string);
    procedure DoClose(Sender: TObject; var CanClose: Boolean);
    procedure LoadDemo;
  public
    constructor Create(AOwner: TComponent); override;
  end;


implementation

constructor TMainForm.Create(AOwner: TComponent);
begin
  inherited CreateNew(AOwner);
  Scaled := False;
  InitScale;
  ApplyThemeColors(GetSetting('dark', '0') = '1');
  FWs := GetSetting('wskeys', '1') = '1';
  FWsQ := GetSetting('wsq', '0') = '1';
  SpellSetPersonalFile(GetAppConfigDir(False) + 'dictionary.txt');
  if SpellAvailable then SpellLoad(SpellDefaultLanguage(GetSetting('spelllang', '')));
  FSmartText := GetSetting('smart', '1') = '1';
  FSpell := (SpellLanguage <> '') and (GetSetting('spell', '1') = '1');
  FPrefix := #0;
  Caption := 'mkwrite';
  Width := S_(1100);
  Height := S_(800);
  Position := poScreenCenter;
  KeyPreview := True;
  OnKeyDown := @FormKey;
  FMenu := TFlatMenuBar.Create(Self);
  FMenu.Parent := Self;
  FMenu.Align := alTop;
  FMenu.Height := S_(34);
  BuildToolbar;
  FBar.Top := FMenu.Height;
  FStatus := TFlatStatus.Create(Self);
  FStatus.Parent := Self;
  FStatus.Align := alBottom;
  FStatus.Height := S_(26);
  FTabBar := TFlatTabs.Create(Self);
  FTabBar.Parent := Self;
  FTabBar.Align := alTop;
  FTabBar.Height := S_(34);
  FTabBar.Top := FBar.Top + FBar.Height;
  FTabBar.Visible := False;
  FTabBar.OnSelect := @TabSelected;
  FTabBar.OnClose := @TabClosed;
  FTabBar.OnMoved := @TabMoved;
  FRuler := TFlatRuler.Create(Self);
  FRuler.Parent := Self;
  FRuler.Align := alTop;
  FRuler.Height := S_(28);
  FRuler.Top := FTabBar.Top + FTabBar.Height;
  FRuler.OnIndents := @RulerIndents;
  FRuler.OnTabs := @RulerTabs;
  FRuler.Visible := GetSetting('ruler', '1') = '1';
  FDocs := TList.Create;
  FCur := -1;
  NewTab;
  LoadHelpers;
  BuildMenus;
  FMenu.SetChecked(Ord(cmWsKeys), FWs);
  FMenu.SetChecked(Ord(cmWsQ), FWsQ);
  FMenu.SetChecked(Ord(cmRuler), FRuler.Visible);
  FMenu.SetChecked(Ord(cmSpell), FSpell);
  FMenu.SetChecked(Ord(cmSmart), FSmartText);
  ApplyTheme;
  OnCloseQuery := @DoClose;
  if (ParamCount >= 1) and (ParamStr(1) = '--demo') then LoadDemo
  else
  begin
    StartDocument;
    FModified := False;
    UpdateTitle;
    RestoreTabs;
    if ParamCount >= 1 then OpenUser(ParamStr(1));
    { asked once the window is on screen }
    FRecTimer := TTimer.Create(Self);
    FRecTimer.Interval := 500;
    FRecTimer.OnTimer := @RecoveryTimer;
  end;
  AllowDropFiles := True;
  OnDropFiles := @FilesDropped;
  FAutosave := TTimer.Create(Self);
  FAutosave.Interval := 60000;
  FAutosave.OnTimer := @AutosaveTick;
  FModified := False;
  UpdateTitle;
  ViewState(nil);
  ActiveControl := FView;
end;

procedure TMainForm.ApplyTheme;
var
  c: TCommand;
  i: Integer;
begin
  Color := Theme.Bg;
  FBar.Color := Theme.Bg;
  FMenu.ApplyTheme;
  FFont.ApplyTheme;
  FSize.ApplyTheme;
  FStyle.ApplyTheme;
  FCharStyle.ApplyTheme;
  for c := Low(TCommand) to High(TCommand) do
    if FBtn[c] <> nil then FBtn[c].DiscardBitmap;
  FStatus.DiscardBitmap;
  for i := 0 to FDocs.Count - 1 do TDocTab(FDocs[i]).View.ThemeChanged;
  FTabBar.DiscardBitmap;
  FRuler.DiscardBitmap;
  if Dark then FMenu.SetCaption(Ord(cmDark), 'Light Theme') else FMenu.SetCaption(Ord(cmDark), 'Dark Theme');
end;

{ ----- menus }

procedure TMainForm.BuildMenus;

  procedure Item(const Cap: string; Cmd: TCommand; Key: Word = 0; Shift: TShiftState = []);
  begin
    FMenu.AddItem(Cap, Ord(Cmd), Key, Shift);
  end;

begin
  FMenu.OnCommand := @MenuCommand;
  FMenu.OnSave := @SaveClicked;
  FMenu.SaveShown := True;
  FMenu.AddMenu('File');
  Item('New', cmNew, VK_N, [ssCtrl]);
  Item('New from Template...', cmNewTemplate);
  Item('Open...', cmOpen, VK_O, [ssCtrl]);
  Item('Open Recent...', cmRecent);
  Item('Save', cmSave, VK_S, [ssCtrl]);
  Item('Save As...', cmSaveAs, VK_S, [ssCtrl, ssShift]);
  Item('Save as Template...', cmSaveTemplate);
  Item('Close', cmClose, VK_W, [ssCtrl]);
  FMenu.AddSep;
  Item('Import Markdown...', cmImportMd);
  Item('Export as PDF...', cmExportPdf);
  Item('Export as Word (.docx)...', cmExportDocx);
  Item('Export as HTML...', cmExportHtml);
  Item('Export as HTML, Classes Only...', cmExportHtmlBare);
  FMenu.AddSep;
  Item('Send to Google Docs...', cmSendGoogle);
  Item('Google Docs Settings...', cmGoogleSettings);
  Item('Page Setup...', cmPageSetup);
  Item('Header and Footer...', cmHeaderFooter);
  FMenu.AddSep;
  Item('Print Preview...', cmPreview);
  Item('Print...', cmPrint, VK_P, [ssCtrl]);
  FMenu.AddSep;
  Item('Quit', cmQuit, VK_Q, [ssCtrl]);
  FMenu.AddMenu('Edit');
  Item('Undo', cmUndo, VK_Z, [ssCtrl]);
  Item('Redo', cmRedo, VK_Z, [ssCtrl, ssShift]);
  FMenu.AddSep;
  Item('Cut', cmCut, VK_X, [ssCtrl]);
  Item('Copy', cmCopy, VK_C, [ssCtrl]);
  Item('Paste', cmPaste, VK_V, [ssCtrl]);
  Item('Paste as Plain Text', cmPasteText, VK_V, [ssCtrl, ssShift]);
  FMenu.AddSep;
  Item('Select All', cmSelectAll, VK_A, [ssCtrl]);
  FMenu.AddSep;
  Item('Find...', cmFind, VK_F, [ssCtrl]);
  Item('Find Next', cmFindNext, VK_F3, []);
  Item('Find Previous', cmFindPrev, VK_F3, [ssShift]);
  Item('Replace...', cmReplace, VK_H, [ssCtrl]);
  FMenu.AddMenu('Format', 'O');
  Item('Bold', cmBold, VK_B, [ssCtrl]);
  Item('Italic', cmItalic, VK_I, [ssCtrl]);
  Item('Underline', cmUnderline, VK_U, [ssCtrl]);
  Item('Strikethrough', cmStrike, VK_5, [ssCtrl]);
  Item('Superscript', cmSuper, VK_P, [ssCtrl, ssShift]);
  Item('Subscript', cmSub, VK_B, [ssCtrl, ssShift]);
  Item('Text Color...', cmTextColor);
  Item('Highlight', cmHighlightToggle, VK_H, [ssCtrl, ssAlt]);
  Item('Highlight Color...', cmHighlight);
  FMenu.AddSep;
  Item('Align Left', cmLeft, VK_L, [ssCtrl]);
  Item('Align Center', cmCenter, VK_E, [ssCtrl]);
  Item('Align Right', cmRight, VK_R, [ssCtrl]);
  Item('Justify', cmJustify, VK_J, [ssCtrl]);
  FMenu.AddSep;
  Item('Increase Indent', cmIndent, VK_M, [ssCtrl]);
  Item('Decrease Indent', cmOutdent, VK_M, [ssCtrl, ssShift]);
  FMenu.AddSep;
  Item('Bulleted List', cmBullets, VK_L, [ssCtrl, ssShift]);
  Item('Numbered List', cmNumbers, VK_N, [ssCtrl, ssShift]);
  FMenu.AddSep;
  Item('Single Line Spacing', cmSpace100);
  Item('Line Spacing 1.15', cmSpace115);
  Item('Line Spacing 1.5', cmSpace150);
  Item('Double Line Spacing', cmSpace200);
  Item('Line and Paragraph Spacing...', cmSpacing);
  FMenu.AddSep;
  Item('Link...', cmLink, VK_K, [ssCtrl, ssShift]);
  Item('Remove Link', cmUnlink);
  FMenu.AddMenu('Style');
  Item('Normal Text', cmNormal, VK_0, [ssCtrl, ssAlt]);
  Item('Heading 1', cmH1, VK_1, [ssCtrl, ssAlt]);
  Item('Heading 2', cmH2, VK_2, [ssCtrl, ssAlt]);
  Item('Heading 3', cmH3, VK_3, [ssCtrl, ssAlt]);
  Item('Figure (picture line)', cmFigure);
  Item('Caption', cmCaption);
  FMenu.AddSep;
  Item('Page Break Before', cmPageBreak, VK_RETURN, [ssCtrl]);
  Item('Column Break Before', cmColBreak, VK_RETURN, [ssCtrl, ssShift]);
  Item('Keep with Next Paragraph', cmKeepNext);
  Item('Borders and Shading...', cmBorders);
  FMenu.AddSep;
  Item('List Options...', cmListOptions);
  Item('Restart Numbering at 1', cmRestartNumbering);
  FMenu.AddSep;
  Item('Styles...', cmStyles);
  Item('Update Style from Selection', cmUpdateStyle, VK_Y, [ssCtrl, ssShift]);
  FMenu.AddSep;
  Item('Default Font...', cmDefaultFont);
  Item('Save as Startup Defaults', cmSaveDefaults);
  Item('Reset Startup Defaults', cmResetDefaults);
  FMenu.AddMenu('Insert');
  Item('Picture...', cmInsertPicture);
  Item('Picture Size and Description...', cmPictureProps);
  FMenu.AddSep;
  Item('Table...', cmInsertTable);
  Item('Link...', cmLink);
  Item('Bookmarks...', cmBookmarks);
  FMenu.AddSep;
  Item('Table of Contents...', cmInsertToc);
  Item('Update Table of Contents', cmUpdateToc, VK_F9);
  FMenu.AddSep;
  Item('Footnote...', cmFootnote);
  Item('Section Break...', cmSection);
  Item('Horizontal Line', cmHLine);
  Item('Page Number', cmPageNumber);
  Item('Date', cmDate);
  Item('Time', cmTime);
  Item('Special Characters...', cmSymbols);
  FMenu.AddMenu('Table');
  Item('Insert Table...', cmInsertTable);
  FMenu.AddSep;
  Item('Insert Row Above', cmRowAbove);
  Item('Insert Row Below', cmRowBelow);
  Item('Insert Column Left', cmColLeft);
  Item('Insert Column Right', cmColRight);
  FMenu.AddSep;
  Item('Delete Row', cmDelRow);
  Item('Delete Column', cmDelCol);
  Item('Delete Table', cmDelTable);
  FMenu.AddSep;
  Item('Merge Cells', cmMerge);
  Item('Split Cell', cmSplit);
  FMenu.AddSep;
  Item('Select Row', cmSelRow);
  Item('Select Table', cmSelTable);
  FMenu.AddSep;
  Item('Column Width...', cmColWidth);
  Item('Cell Shading...', cmCellShade);
  Item('First Row is a Header', cmTableHeader);
  Item('Cell Borders', cmTableBorders);
  FMenu.AddMenu('View');
  Item('Dark Theme', cmDark, VK_D, [ssCtrl, ssShift]);
  FMenu.AddSep;
  Item('Zoom In', cmZoomIn, VK_OEM_PLUS, [ssCtrl]);
  Item('Zoom Out', cmZoomOut, VK_OEM_MINUS, [ssCtrl]);
  Item('Actual Size', cmZoom100, VK_0, [ssCtrl]);
  Item('Fit Page Width', cmFitWidth);
  Item('Fit Whole Page', cmFitPage);
  FMenu.AddSep;
  FMenu.AddCheck('Ruler', Ord(cmRuler));
  FMenu.AddCheck('Check Spelling', Ord(cmSpell));
  FMenu.AddCheck('Smart Quotes and Dashes', Ord(cmSmart));
  Item('Next Misspelling', cmNextSpell, VK_F7, []);
  Item('Previous Misspelling', cmPrevSpell, VK_F7, [ssShift]);
  Item('Spelling Language...', cmSpellLang);
  Item('Word Count...', cmWordCount);
  Item('Next Tab', cmNextTab, VK_TAB, [ssCtrl]);
  Item('Previous Tab', cmPrevTab, VK_TAB, [ssCtrl, ssShift]);
  FMenu.AddSep;
  FMenu.AddCheck('WordStar Keys', Ord(cmWsKeys));
  FMenu.AddCheck('WordStar ^Q Prefix (replaces Ctrl+Q Quit)', Ord(cmWsQ));
  AddHelperMenu;
  FMenu.AddMenu('Help');
  Item('About mkwrite', cmAbout);
end;

procedure TMainForm.MenuCommand(Cmd: Integer);
begin
  if Cmd >= HelperCmdBase then begin RunHelperAction((Cmd - HelperCmdBase) div 100, (Cmd - HelperCmdBase) mod 100, False); FView.SetFocus; Exit; end;
  Run(TCommand(Cmd));
  FView.SetFocus;
end;

{ the zoom steps of Zoom In and Zoom Out }
function NextZoom(Cur, Dir: Integer): Integer;
const
  Steps: array[0..10] of Integer = (25, 50, 75, 90, 100, 110, 125, 150, 175, 200, 300);
var
  i: Integer;
begin
  Result := Cur;
  if Dir > 0 then
  begin
    for i := 0 to High(Steps) do if Steps[i] > Cur then Exit(Steps[i]);
    Result := 400;
  end
  else
  begin
    for i := High(Steps) downto 0 do if Steps[i] < Cur then Exit(Steps[i]);
    Result := 25;
  end;
end;

procedure TMainForm.FormKey(Sender: TObject; var Key: Word; Shift: TShiftState);
var
  cmd: Integer;
begin
  if (FFmtTarget <> nil) and FView.Focused then FFmtTarget := nil;      { typing in the document }
  if (Key = VK_ESCAPE) and FlatPopupOpen then begin CloseFlatPopups; Key := 0; Exit; end;
  if FMenu.HandleKey(Key, Shift) then begin Key := 0; Exit; end;
  if (ActiveControl is TEdit) then Exit;           { typing in the size or font box: leave the keys to it }
  if WsKey(Key, Shift) then begin Key := 0; Exit; end;
  if (ssCtrl in Shift) and not (ssAlt in Shift) then
    case Key of
      VK_ADD: begin Key := 0; Run(cmZoomIn); Exit; end;          { Ctrl + the keypad's plus and minus }
      VK_SUBTRACT: begin Key := 0; Run(cmZoomOut); Exit; end;
      VK_NUMPAD0: begin Key := 0; Run(cmZoom100); Exit; end;
    end;
  if FMenu.FindShortcut(Key, Shift, cmd) then
  begin
    Key := 0;
    if cmd >= HelperCmdBase then RunHelperAction((cmd - HelperCmdBase) div 100, (cmd - HelperCmdBase) mod 100, False)
    else Run(TCommand(cmd));
  end;
end;

procedure TMainForm.ViewMouse(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  CloseFlatPopups;
  if FFmtTarget <> nil then begin FFmtTarget := nil; ViewState(nil); end;       { a click in the document: the buttons are for it again }
end;

procedure TMainForm.ButtonClick(Sender: TObject);
begin
  CloseFlatPopups;
  Run(TCommand((Sender as TFlatTool).Tag));
  if (FFmtTarget <> nil) and (TCommand((Sender as TFlatTool).Tag) in [cmBold, cmItalic, cmUnderline, cmStrike, cmSuper, cmSub, cmHighlightToggle, cmLeft, cmCenter, cmRight, cmJustify, cmIndent, cmOutdent, cmBullets, cmNumbers, cmNormal, cmH1, cmH2, cmH3]) then FFmtTarget.SetFocus
  else if FFmtTarget = nil then FView.SetFocus;
end;

procedure TMainForm.Run(Cmd: TCommand);
var
  ps: TPageSetup;
  tp: TTableProps;
begin
  case Cmd of
    cmDefaultFont: DefaultFont;
    cmHelperEdit: EditHelperText;
    cmHelperManage: ManageHelpers;
    cmAbout: begin CloseFlatPopups; AboutDialog(Self, VERSION); end;
    cmSaveDefaults: SaveDefaults;
    cmResetDefaults:
      begin
        DeleteFile(DefaultsPath);
        FNotice := 'Startup defaults reset: new documents start with the built-in styles';
      end;
    cmNew:
      begin
        NewTab;
        StartDocument;
        FFileName := '';
        FModified := False;
        UpdateTitle;
        ViewState(nil);
      end;
    cmHLine: FView.InsertHorizontalLine;
    cmFootnote: Footnote;
    cmNextSpell, cmPrevSpell: NextSpell(cmd = cmNextSpell);
    cmSpacing: ParaSpacingDialog;
    cmSection: SectionBreak;
    cmMerge: if not FView.MergeCells then FNotice := 'Select cells in one row to merge them (or put the caret in a cell that has one after it)';
    cmSplit: if not FView.SplitCell then FNotice := 'The cell is not a merged one';
    cmSelRow: FView.SelectRow;
    cmSelTable: FView.SelectTable;
    cmColWidth: ColumnWidth;
    cmCellShade: CellShading;
    cmBorders: ParaBorders;
    cmNewTemplate: NewFromTemplate;
    cmSaveTemplate: SaveAsTemplate;
    cmClose: CloseTab(FCur);
    cmNextTab: CycleTab(1);
    cmPrevTab: CycleTab(-1);
    cmOpen:
      with TOpenDialog.Create(Self) do
      try
        Filter := 'OpenDocument text|*.odt|Word document (imported)|*.docx|Rich Text Format (imported)|*.rtf|Markdown (imported)|*.md;*.markdown|Text files|*.txt;*.text|All files|*';
        if Execute then OpenUser(FileName);
      finally
        Free;
      end;
    cmRecent: ShowRecent;
    cmSave: DoSave(False);
    cmSaveAs: DoSave(True);
    cmImportMd:
      with TOpenDialog.Create(Self) do
      try
        Filter := 'Markdown|*.md;*.markdown|All files|*';
        if Execute then OpenInTab(FileName);
      finally
        Free;
      end;
    cmExportPdf: DoExportPdf;
    cmExportDocx: DoExportDocx;
    cmSendGoogle: DoSendGoogle;
    cmGoogleSettings: GoogleSettingsDialog(Self);
    cmExportHtml: DoExportHtml(True);
    cmExportHtmlBare: DoExportHtml(False);
    cmPageSetup:
      begin
        ps := FView.Doc.PageSetup;
        if PageSetupDialog(Self, ps) then
        begin
          FView.Doc.PageSetup := ps;
          FView.PageSetupChanged;
        end;
      end;
    cmHeaderFooter:
      if FHeaderForm <> nil then FHeaderForm.BringToFront
      else
      begin
        FHeaderForm := OpenHeaderFooter(Self, FView.Doc, FFileName);
        FHeaderForm.OnPaneEnter := @HeaderPaneEnter;
        FHeaderForm.OnPaneState := @HeaderPaneState;
        FHeaderForm.OnChanged := @HeaderChanged;
        FHeaderForm.OnDestroy := @HeaderClosed;
        HeaderPaneEnter(nil);
      end;
    cmQuit: Close;
    cmUndo: Fmt.Undo;
    cmRedo: Fmt.Redo;
    cmCut: Fmt.CutToClipboard;
    cmCopy: Fmt.CopyToClipboard;
    cmPaste: Fmt.PasteFromClipboard;
    cmPasteText: Fmt.PasteAsPlainText;
    cmPreview: DoPrint(True);
    cmSpell: ToggleSpell;
    cmSmart: ToggleSmart;
    cmSpellLang: ChooseSpellLanguage;
    cmWordCount: ShowWordCount;
    cmSelectAll: Fmt.SelectAll;
    cmBold: Fmt.ToggleFlag(ffBold);
    cmItalic: Fmt.ToggleFlag(ffItalic);
    cmUnderline: Fmt.ToggleFlag(ffUnderline);
    cmStrike: Fmt.ToggleFlag(ffStrike);
    cmPageNumber: InsertPageNumber;
    cmDate: FView.InsertText(UTF8Decode(FormatDateTime(DefaultFormatSettings.LongDateFormat, Now)));
    cmTime: FView.InsertText(UTF8Decode(FormatDateTime(DefaultFormatSettings.ShortTimeFormat, Now)));
    cmSymbols:
      begin
        CloseFlatPopups;
        SymbolDialog(Self, @SymbolInserted);
      end;
    cmSuper: Fmt.ToggleScript(ffSuper);
    cmSub: Fmt.ToggleScript(ffSub);
    cmTextColor, cmHighlight: ShowPalette(Cmd);
    cmHighlightToggle:
      if Fmt.CurrentAttrs.Highlight <> 0 then Fmt.SetHighlight(-1)
      else Fmt.SetHighlight(FBtn[cmHighlight].Bar);
    cmLeft: Fmt.SetAlign(pgLeft);
    cmCenter: Fmt.SetAlign(pgCenter);
    cmRight: Fmt.SetAlign(pgRight);
    cmJustify: Fmt.SetAlign(pgJustify);
    cmIndent: Fmt.ChangeIndent(720);
    cmOutdent: Fmt.ChangeIndent(-720);
    cmBullets: Fmt.ToggleList(lkBullet);
    cmNumbers: Fmt.ToggleList(lkNumber);
    cmNormal: Fmt.SetParaStyleName('Normal');
    cmH1: Fmt.SetParaStyleName('Heading 1');
    cmH2: Fmt.SetParaStyleName('Heading 2');
    cmH3: Fmt.SetParaStyleName('Heading 3');
    cmPageBreak: FView.TogglePageBreakBefore;
    cmColBreak: FView.ToggleColumnBreakBefore;
    cmKeepNext: FView.ToggleKeepWithNext;
    cmFigure: FView.SetParaStyleName('Figure');
    cmCaption: FView.SetParaStyleName('Caption');
    cmUpdateStyle: FNotice := FView.UpdateStyleFromSelection;
    cmSpace100: FView.SetLineSpacing(100);
    cmSpace115: FView.SetLineSpacing(115);
    cmSpace150: FView.SetLineSpacing(150);
    cmSpace200: FView.SetLineSpacing(200);
    cmUnlink: FView.SetLinkTarget('', '');
    cmWsKeys:
      begin
        FWs := not FWs;
        FPrefix := #0;
        PutSetting('wskeys', IntToStr(Ord(FWs)));
        FMenu.SetChecked(Ord(cmWsKeys), FWs);
        if FWs then FNotice := 'WordStar keys on: ^K ^Q prefixes, ^Y delete line, ^T delete word'
        else FNotice := 'WordStar keys off: Ctrl+K is Link, Ctrl+Y Redo, Ctrl+Q Quit again';
      end;
    cmRuler:
      begin
        FRuler.Visible := not FRuler.Visible;
        PutSetting('ruler', IntToStr(Ord(FRuler.Visible)));
        FMenu.SetChecked(Ord(cmRuler), FRuler.Visible);
        UpdateRuler(nil);
      end;
    cmZoomIn: FView.Zoom := NextZoom(FView.Zoom, 1);
    cmZoomOut: FView.Zoom := NextZoom(FView.Zoom, -1);
    cmZoom100: FView.Zoom := 100;
    cmFitWidth: FView.ZoomFit(False);
    cmFitPage: FView.ZoomFit(True);
    cmListOptions: ListOptions;
    cmBookmarks: Bookmarks;
    cmRestartNumbering: FView.RestartNumbering;
    cmFind: OpenFind(False);
    cmReplace: OpenFind(True);
    cmFindNext, cmFindPrev:
      if (FFindForm = nil) or (FFindForm.FindText = '') then OpenFind(False)
      else if cmd = cmFindNext then
        FindAction(faNext, FFindForm.FindText, FFindForm.ReplaceText, FFindForm.MatchCase, FFindForm.WholeWord)
      else FindAction(faPrev, FFindForm.FindText, FFindForm.ReplaceText, FFindForm.MatchCase, FFindForm.WholeWord);
    cmWsQ:
      begin
        FWsQ := not FWsQ;
        FPrefix := #0;
        PutSetting('wsq', IntToStr(Ord(FWsQ)));
        FMenu.SetChecked(Ord(cmWsQ), FWsQ);
        if FWsQ then FNotice := '^Q is now a prefix (^QC end, ^QS ^QD line, ^QY...); quit with ^KQ or the menu'
        else FNotice := '^Q quits again; the ^Q commands are off (^KE is the end of the document)';
      end;
    cmInsertTable: InsertTable;
    cmInsertToc: InsertToc;
    cmPrint: DoPrint(False);
    cmUpdateToc: FNotice := FView.UpdateToc;
    cmInsertPicture: InsertPicture;
    cmPictureProps: PictureProps;
    cmRowAbove: FView.TableCommand(toRowAbove);
    cmRowBelow: FView.TableCommand(toRowBelow);
    cmColLeft: FView.TableCommand(toColLeft);
    cmColRight: FView.TableCommand(toColRight);
    cmDelRow: FView.TableCommand(toDelRow);
    cmDelCol: FView.TableCommand(toDelCol);
    cmDelTable: FView.TableCommand(toDelTable);
    cmTableHeader:
      if FView.CurrentTableProps(tp) then
      begin
        if tp.HeaderRows > 0 then tp.HeaderRows := 0 else tp.HeaderRows := 1;
        FView.SetCurrentTableProps(tp);
      end;
    cmTableBorders:
      if FView.CurrentTableProps(tp) then
      begin
        tp.Borders := not tp.Borders;
        FView.SetCurrentTableProps(tp);
      end;
    cmLink: EditLink;
    cmStyles:
      begin
        CloseFlatPopups;
        { an older document does not have the newer sample styles (Verse Number ...) until a helper is run: here they are, so that they can be set up first }
        FView.Doc.EnsureSampleStyles;
        StyleDialog(Self, FView.Doc);
      end;
    cmDark:
      begin
        ApplyThemeColors(not Dark);
        PutSetting('dark', IntToStr(Ord(Dark)));
        ApplyTheme;
      end;
  end;
  ViewState(nil);
end;

{ ----- toolbar }

function TMainForm.AddButton(const Cap, Tip: string; Cmd: TCommand; x: Integer; Style: TFontStyles): TFlatTool;
begin
  Result := TFlatTool.Create(Self);
  Result.Parent := FBar;
  Result.SetBounds(x, S_(5), S_(32), S_(32));
  Result.Text := Cap;
  Result.Hint := Tip;
  Result.ShowHint := True;
  Result.FontStyle := Style;
  Result.Tag := Ord(Cmd);
  Result.OnClick := @ButtonClick;
  FBtn[Cmd] := Result;
end;

procedure TMainForm.BuildToolbar;

  function Combo(x, w: Integer; Edit: Boolean; Sel: TNotifyEvent): TFlatCombo;
  begin
    Result := TFlatCombo.Create(Self);
    Result.Parent := FBar;
    Result.SetBounds(x, S_(5), w, S_(32));
    Result.Editable := Edit;
    Result.OnSelect := Sel;
  end;

var
  x: Integer;
begin
  FBar := TPanel.Create(Self);
  FBar.Parent := Self;
  FBar.Align := alTop;
  FBar.Height := S_(42);
  FBar.BevelOuter := bvNone;
  x := S_(10);
  FStyle := Combo(x, S_(150), False, @StyleSelect);       Inc(x, S_(156));
  FCharStyle := Combo(x, S_(170), False, @CharStyleSelect); Inc(x, S_(176));
  FFont := Combo(x, S_(210), True, @FontSelect);
  FFont.ShowHint := True;
  FFont.Items.Assign(Screen.Fonts);                        Inc(x, S_(216));
  FSize := Combo(x, S_(80), True, @SizeSelect);
  FSize.Items.CommaText := '8,9,10,11,12,14,16,18,20,24,28,36,48,72';
  Inc(x, S_(92));
  AddButton('B', 'Bold (Ctrl+B)', cmBold, x, [fsBold]);              Inc(x, S_(34));
  AddButton('I', 'Italic (Ctrl+I)', cmItalic, x, [fsItalic]);        Inc(x, S_(34));
  AddButton('U', 'Underline (Ctrl+U)', cmUnderline, x, [fsUnderline]); Inc(x, S_(34));
  AddButton('S', 'Strikethrough (Ctrl+5)', cmStrike, x, [fsStrikeOut]); Inc(x, S_(34));
  AddButton('A', 'Text color', cmTextColor, x).Bar := -2;            Inc(x, S_(34));
  AddButton('ab', 'Highlight', cmHighlight, x).Bar := $FFFF00;       Inc(x, S_(44));
  AddButton('', 'Align left (Ctrl+L)', cmLeft, x).Glyph := tgLeft;          Inc(x, S_(34));
  AddButton('', 'Center (Ctrl+E)', cmCenter, x).Glyph := tgCenter;          Inc(x, S_(34));
  AddButton('', 'Align right (Ctrl+R)', cmRight, x).Glyph := tgRight;       Inc(x, S_(34));
  AddButton('', 'Justify (Ctrl+J)', cmJustify, x).Glyph := tgJustify;       Inc(x, S_(44));
  AddButton(#$2022, 'Bulleted list (Ctrl+Shift+L)', cmBullets, x);   Inc(x, S_(34));
  AddButton('1.', 'Numbered list (Ctrl+Shift+N)', cmNumbers, x);
end;

procedure TMainForm.FontSelect(Sender: TObject);
begin
  if FSyncing or (FFont.Text = '') then Exit;
  Fmt.ApplyMod(PropsFont(FFont.Text));
  { the whole text selected: the header and footer are part of the page and get the font too }
  if (Fmt = FView) and FView.AllSelected then
  begin
    if FView.Doc.HasHeader then FView.Doc.Header.ApplyChar(DocPos(0, 0), FView.Doc.Header.DocEnd, PropsFont(FFont.Text));
    if FView.Doc.HasFooter then FView.Doc.Footer.ApplyChar(DocPos(0, 0), FView.Doc.Footer.DocEnd, PropsFont(FFont.Text));
    if FView.Doc.HasHeader or FView.Doc.HasFooter then FView.PageSetupChanged;
    FNotice := 'Font set for the whole text';
    if FView.Doc.HasHeader or FView.Doc.HasFooter then FNotice := FNotice + ', header and footer too';
    FNotice := FNotice + '. Text with no font of its own still uses the default, ' + FView.Doc.DefaultAttrs.FontName + ' (Style > Default Font...)';
  end;
  FocusFmt;
end;

procedure TMainForm.SizeSelect(Sender: TObject);
var
  v: Double;
begin
  if FSyncing then Exit;
  if TryStrToFloat(StringReplace(FSize.Text, ',', '.', []), v, DefaultFormatSettings) and (v >= 1) and (v <= 400) then
  begin
    Fmt.ApplyMod(PropsSize(Round(v * 2)));
    if Sender = FSize then FocusFmt;
  end;
end;

procedure TMainForm.StyleSelect(Sender: TObject);
begin
  if FSyncing or (FStyle.ItemIndex < 0) then Exit;
  Fmt.SetParaStyleName(FStyle.Items[FStyle.ItemIndex]);
  FocusFmt;
end;

procedure TMainForm.CharStyleSelect(Sender: TObject);
begin
  if FSyncing or (FCharStyle.ItemIndex < 0) then Exit;
  if FCharStyle.ItemIndex = 0 then Fmt.SetCharStyleName('')
  else Fmt.SetCharStyleName(FCharStyle.Items[FCharStyle.ItemIndex]);
  FocusFmt;
end;

{ fill the style pickers from the document's style sheet }
procedure TMainForm.RefreshStyles(d: TRichDoc);
var
  i: Integer;
  ps, cs: TStringList;
begin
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

procedure TMainForm.UpdateRuler(Sender: TObject);
var
  o, pl, pr, tw, l, f, r: Integer;
  pp: Double;
  tabs: TTabArray;
  ind: Boolean;
begin
  if (FRuler = nil) or not FRuler.Visible then Exit;
  FView.RulerInfo(o, pp, pl, pr, tw);
  FRuler.SetView(o, pp, pl, pr, tw);
  if FView.RulerPara(l, f, r, tabs, ind) then FRuler.SetPara(True, ind, l, f, r, tabs)
  else FRuler.SetPara(False, False, 0, 0, 0, nil);
end;

procedure TMainForm.RulerIndents(Sender: TObject; ALeft, AFirst, ARight: Integer);
begin
  FView.SetIndents(ALeft, AFirst, ARight);
  FView.SetFocus;
end;

procedure TMainForm.RulerTabs(Sender: TObject; const Tabs: TTabArray);
begin
  FView.SetTabs(Tabs);
  FView.SetFocus;
end;

{ the buttons and lists show the look of the text at the caret of V }
procedure TMainForm.SyncToolbar(V: TRichView);
var
  a: TCharAttrs;
  st: TParaStyle;
begin
  a := V.CurrentAttrs;
  st := V.CurrentStyle;
  FSyncing := True;
  try
    FBtn[cmBold].Down := ffBold in a.Flags;
    FBtn[cmItalic].Down := ffItalic in a.Flags;
    FBtn[cmUnderline].Down := ffUnderline in a.Flags;
    FBtn[cmStrike].Down := ffStrike in a.Flags;
    FBtn[cmLeft].Down := st.Align = pgLeft;
    FBtn[cmCenter].Down := st.Align = pgCenter;
    FBtn[cmRight].Down := st.Align = pgRight;
    FBtn[cmJustify].Down := st.Align = pgJustify;
    FBtn[cmBullets].Down := st.ListKind = lkBullet;
    FBtn[cmNumbers].Down := st.ListKind = lkNumber;
    RefreshStyles(V.Doc);
    FStyle.ItemIndex := FStyle.Items.IndexOf(V.CurrentStyleName);
    if V.CurrentCharStyleName = '' then FCharStyle.ItemIndex := 0
    else FCharStyle.ItemIndex := FCharStyle.Items.IndexOf(V.CurrentCharStyleName);
    if not FFont.Edit.Focused then FFont.Text := a.FontName;
    { text that has no font of its own shows the document's default: say so, since that is the font that "comes back" }
    if SameText(a.FontName, V.Doc.DefaultAttrs.FontName) then
      FFont.Hint := a.FontName + ' is the default font of this document (Style > Default Font...). Text that has no font of its own, ' +
        'such as new text, headers and footers, uses it.'
    else FFont.Hint := 'The document''s default font is ' + V.Doc.DefaultAttrs.FontName + ' (Style > Default Font...).';
    if not FSize.Edit.Focused then
      if Odd(a.SizeHalfPt) then FSize.Text := FormatFloat('0.0', a.SizeHalfPt / 2) else FSize.Text := IntToStr(a.SizeHalfPt div 2);
  finally
    FSyncing := False;
  end;
end;

function TMainForm.Fmt: TRichView;
begin
  if FFmtTarget <> nil then Result := FFmtTarget else Result := FView;
end;

procedure TMainForm.FocusFmt;
begin
  Fmt.SetFocus;
end;

{ the header and footer window: its editor with the caret is where the formatting buttons act }
procedure TMainForm.HeaderPaneEnter(Sender: TObject);
begin
  if FHeaderForm = nil then Exit;
  FFmtTarget := FHeaderForm.ActiveView;
  SyncToolbar(FFmtTarget);
end;

procedure TMainForm.HeaderPaneState(Sender: TObject);
begin
  if (FFmtTarget <> nil) and (FHeaderForm <> nil) then SyncToolbar(FFmtTarget);
end;

procedure TMainForm.HeaderChanged(Sender: TObject);
begin
  FView.PageSetupChanged;
  ViewModified(nil);
end;

procedure TMainForm.HeaderClosed(Sender: TObject);
begin
  FHeaderForm := nil;
  FFmtTarget := nil;
  if not (csDestroying in ComponentState) then ViewState(nil);
end;

procedure TMainForm.ViewState(Sender: TObject);
var
  c: TDocPos;
  i, words: Integer;
  t: UnicodeString;
  noticeShown: Boolean;
  missing: TNameList;
  ms: string;
begin
  SyncToolbar(Fmt);
  c := FView.Caret;
  t := FView.Doc.PlainText;
  words := CountText(t).Words;
  noticeShown := FNotice <> '';
  if noticeShown then
  begin
    FStatus.LeftText := FNotice;
    FNotice := '';
  end
  else
    FStatus.LeftText := Format('Page %d of %d     Paragraph %d, column %d', [FView.CaretPage, FView.PageCount, c.Para + 1, c.Offset + 1]);
  if (FView.LinkAtSelection <> '') and not noticeShown then
    FStatus.LeftText := FStatus.LeftText + '     Link: ' + FView.LinkAtSelection + '  (Ctrl+click opens it)';
  FStatus.RightText := Format('%d words     %d%%', [words, FView.Zoom]);
  if IntToStr(FView.Zoom) <> GetSetting('zoom', '100') then PutSetting('zoom', IntToStr(FView.Zoom));
  missing := FView.Doc.ParaMissingParts(c.Para);
  if (Length(missing) > 0) and not noticeShown then
  begin
    ms := '';
    for i := 0 to High(missing) do
    begin
      if i > 0 then ms := ms + ', ';
      ms := ms + missing[i];
    end;
    FStatus.LeftText := FStatus.LeftText + '     Missing: ' + ms;
  end;
end;

procedure TMainForm.HeaderFooterRequest(Sender: TObject);
begin
  Run(cmHeaderFooter);
end;

procedure TMainForm.ViewModified(Sender: TObject);
begin
  if (FCur >= 0) and (FCur < FDocs.Count) then TDocTab(FDocs[FCur]).RecDirty := True;
  if not FModified then begin FModified := True; UpdateTitle; end;
end;

procedure TMainForm.SaveClicked(Sender: TObject);
begin
  Run(cmSave);
end;

procedure TMainForm.UpdateTitle;
var
  n: string;
begin
  FMenu.SaveAlert := FModified;
  if FFileName = '' then n := 'Untitled' else n := ExtractFileName(FFileName);
  if FModified then n := n + ' *';
  Caption := n + ' - mkwrite';
  if (FCur >= 0) and (FCur < FDocs.Count) then
  begin
    TDocTab(FDocs[FCur]).FileName := FFileName;
    TDocTab(FDocs[FCur]).Modified := FModified;
    FTabBar.SetTab(FCur, StringReplace(n, ' *', '', []), FModified);
  end;
end;

{ ----- files (plain text for now) }

{ ----- tabs }

function TMainForm.CreateView: TRichView;
var
  da: TCharAttrs;
begin
  Result := TRichView.Create(Self);
  Result.Parent := Self;
  Result.Align := alClient;
  Result.Visible := False;
  if FView <> nil then Result.Zoom := FView.Zoom
  else Result.Zoom := StrToIntDef(GetSetting('zoom', '100'), 100);
  Result.OnState := @ViewState;
  Result.OnPainted := @UpdateRuler;
  Result.OnModified := @ViewModified;
  Result.OnHeaderFooter := @HeaderFooterRequest;
  Result.OnLinkClick := @LinkClicked;
  Result.SpellCheck := FSpell;
  Result.SmartText := FSmartText;
  Result.OnMouseDown := @ViewMouse;
  { the default font of a new document: a serif face that this system has }
  da := Result.Doc.DefaultAttrs;
  da.FontName := PickFont(['Liberation Serif', 'Times New Roman', 'Georgia', 'DejaVu Serif', 'Noto Serif'], da.FontName);
  Result.Doc.DefaultAttrs := da;
end;

{ a new, empty tab, which becomes the current one }
function TMainForm.NewTab: TDocTab;
begin
  Result := TDocTab.Create;
  Result.View := CreateView;
  FDocs.Add(Result);
  FTabBar.Add('Untitled', False);
  SwitchTo(FDocs.Count - 1);
end;

procedure TMainForm.SwitchTo(Index: Integer);
var
  t: TDocTab;
begin
  if FHeaderForm <> nil then FHeaderForm.Close;      { it belongs to the document that was shown }
  if (Index < 0) or (Index >= FDocs.Count) then Exit;
  if (FCur >= 0) and (FCur < FDocs.Count) then
  begin
    t := TDocTab(FDocs[FCur]);
    t.FileName := FFileName;
    t.Modified := FModified;
    if FCur <> Index then t.View.Visible := False;
  end;
  FCur := Index;
  t := TDocTab(FDocs[Index]);
  FView := t.View;
  FFileName := t.FileName;
  FModified := t.Modified;
  FView.Visible := True;
  FTabBar.Index := Index;
  FTabBar.Visible := FDocs.Count > 1;
  FRuler.Top := FTabBar.Top + FTabBar.Height;
  UpdateTitle;
  if Visible then
  begin
    ViewState(nil);
    UpdateRuler(nil);
    FView.SetFocus;
  end;
end;

procedure TMainForm.RecoveryTimer(Sender: TObject);
begin
  FRecTimer.Enabled := False;
  OfferRecovery;
end;

procedure TMainForm.RemoveRecovery(t: TDocTab);
begin
  if t.RecId > 0 then RecoveryRemove(t.RecId);
  t.RecId := 0;
end;

{ every minute: tabs with unsaved changes get a recovery copy (when they changed since the last one); saved ones lose theirs }
procedure TMainForm.AutosaveTick(Sender: TObject);
var
  i: Integer;
  t: TDocTab;
begin
  for i := 0 to FDocs.Count - 1 do
  begin
    t := TDocTab(FDocs[i]);
    if i = FCur then begin t.FileName := FFileName; t.Modified := FModified; end;
    if t.Modified then
    begin
      if t.RecDirty then
      begin
        if t.RecId = 0 then begin Inc(FRecNext); t.RecId := FRecNext; end;
        if RecoveryWrite(t.View.Doc, t.RecId, t.FileName) then t.RecDirty := False;
      end;
    end
    else RemoveRecovery(t);
  end;
end;

{ at the start: work left by a program that did not end normally }
procedure TMainForm.OfferRecovery;
var
  r: TRecoveredArray;
  i: Integer;
  msg, what: string;
  t: TDocTab;
begin
  r := RecoveryLeft;
  if Length(r) = 0 then Exit;
  if Length(r) = 1 then msg := 'One document' else msg := IntToStr(Length(r)) + ' documents';
  if Length(r) = 1 then what := 'it' else what := 'them';
  if MessageDlg('mkwrite', 'mkwrite did not close normally last time. ' + msg + ' with unsaved changes can be recovered. Open ' + what + ' now?',
     mtConfirmation, [mbYes, mbNo], 0) = mrYes then
    for i := 0 to High(r) do
    begin
      OpenInTab(r[i].FileName);
      { it is the work of the file it came from, still unsaved }
      FFileName := r[i].Original;
      FModified := True;
      t := TDocTab(FDocs[FCur]);
      t.RecDirty := True;
      UpdateTitle;
    end;
  for i := 0 to High(r) do RecoveryDelete(r[i]);
end;

procedure TMainForm.TabSelected(Sender: TObject; Index: Integer);
begin
  SwitchTo(Index);
end;

procedure TMainForm.TabMoved(Sender: TObject; From, To_: Integer);
begin
  { the dragged tab is the current one }
  TDocTab(FDocs[FCur]).FileName := FFileName;
  TDocTab(FDocs[FCur]).Modified := FModified;
  FDocs.Move(From, To_);
  FCur := To_;
end;

{ the files that were open when the program last closed come back as tabs (documents that were never saved do not) }
procedure TMainForm.RestoreTabs;
var
  sl: TStringList;
  i, want: Integer;
begin
  sl := TStringList.Create;
  try
    sl.Delimiter := '|';
    sl.StrictDelimiter := True;
    sl.DelimitedText := GetSetting('tabs', '');
    want := StrToIntDef(GetSetting('tab', '0'), 0);
    for i := 0 to sl.Count - 1 do
      if (sl[i] <> '') and FileExists(sl[i]) then OpenInTab(sl[i]);
    if (want >= 0) and (want < FDocs.Count) then SwitchTo(want);
  finally
    sl.Free;
  end;
end;

procedure TMainForm.TabClosed(Sender: TObject; Index: Integer);
begin
  CloseTab(Index);
end;

procedure TMainForm.CycleTab(Delta: Integer);
begin
  if FDocs.Count > 1 then SwitchTo((FCur + Delta + FDocs.Count) mod FDocs.Count);
end;

{ closes a tab after asking about unsaved changes; the last tab is replaced by a blank document }
procedure TMainForm.CloseTab(Index: Integer);
var
  t: TDocTab;
begin
  if (Index < 0) or (Index >= FDocs.Count) then Exit;
  if Index <> FCur then SwitchTo(Index);
  if not ConfirmDiscard then Exit;
  if FDocs.Count = 1 then
  begin
    StartDocument;
    FFileName := '';
    FModified := False;
    UpdateTitle;
    ViewState(nil);
    Exit;
  end;
  t := TDocTab(FDocs[Index]);
  RemoveRecovery(t);
  FDocs.Delete(Index);
  FTabBar.Delete(Index);
  FCur := -1;                                   { nothing is current while the neighbour is chosen }
  t.View.Visible := False;
  t.View.Free;
  t.Free;
  FView := nil;
  SwitchTo(Min(Index, FDocs.Count - 1));
end;

procedure TMainForm.ShowWordCount;
var
  a, s: TTextCount;
  m: string;

  function Line(const Name: string; const C: TTextCount): string;
  begin
    Result := Format('%s'#10'  Words: %d'#10'  Characters: %d'#10'  Characters without spaces: %d'#10'  Paragraphs: %d',
      [Name, C.Words, C.Chars, C.CharsNoSpaces, C.Paragraphs]);
  end;

begin
  a := CountText(FView.Doc.PlainText);
  m := Line('Document', a) + #10'  Pages: ' + IntToStr(FView.PageCount);
  if FView.HasSelection then
  begin
    s := CountText(FView.SelectionText);
    m := Line('Selection', s) + #10#10 + m;
  end;
  MessageDlg('Word Count', m, mtInformation, [mbOK], 0);
end;

{ the files used last, newest first, ten of them, kept in the settings }
procedure TMainForm.AddRecent(const Fn: string);
var
  sl: TStringList;
  full: string;
  i: Integer;
begin
  full := ExpandFileName(Fn);
  sl := TStringList.Create;
  try
    sl.Delimiter := '|';
    sl.StrictDelimiter := True;
    sl.DelimitedText := GetSetting('recent', '');
    for i := sl.Count - 1 downto 0 do
      if (sl[i] = '') or (sl[i] = full) then sl.Delete(i);
    sl.Insert(0, full);
    while sl.Count > 10 do sl.Delete(sl.Count - 1);
    PutSetting('recent', sl.DelimitedText);
  finally
    sl.Free;
  end;
end;

{ a file the user chose: opened, and remembered }
procedure TMainForm.OpenUser(const Fn: string);
begin
  OpenInTab(Fn);
  if FFileName = ExpandFileName(Fn) then AddRecent(Fn);
end;

procedure TMainForm.ShowRecent;
var
  sl: TStringList;
  i: Integer;
  p: TPoint;
begin
  if FRecentList = nil then
  begin
    FRecentList := TFlatList.Create(Self);
    FRecentList.OnPick := @RecentPicked;
    FRecentItems := TStringList.Create;
    FRecentPaths := TStringList.Create;
  end;
  sl := TStringList.Create;
  try
    sl.Delimiter := '|';
    sl.StrictDelimiter := True;
    sl.DelimitedText := GetSetting('recent', '');
    FRecentItems.Clear;
    FRecentPaths.Clear;
    for i := 0 to sl.Count - 1 do
      if (sl[i] <> '') and FileExists(sl[i]) then
      begin
        FRecentPaths.Add(sl[i]);
        FRecentItems.Add(ExtractFileName(sl[i]) + '   ' + ExtractFileDir(sl[i]));
      end;
  finally
    sl.Free;
  end;
  if FRecentItems.Count = 0 then begin ShowMessage('No recent files yet.'); Exit; end;
  CloseFlatPopups;
  p := FMenu.ClientToScreen(Point(S_(10), FMenu.Height));
  FRecentList.Popup(Self, p, S_(520), FRecentItems, -1);
end;

procedure TMainForm.RecentPicked(Sender: TObject);
var
  k: Integer;
begin
  k := FRecentList.Picked;
  if (k >= 0) and (k < FRecentPaths.Count) then OpenUser(FRecentPaths[k]);
end;

procedure TMainForm.FilesDropped(Sender: TObject; const FileNames: array of string);
var
  i: Integer;
begin
  for i := 0 to High(FileNames) do
    if FileExists(FileNames[i]) then OpenUser(FileNames[i]);
end;

{ opens a file in a tab of its own, or switches to the tab that has it; an untouched blank tab is used instead of a new one }
procedure TMainForm.OpenInTab(const Fn: string);
var
  i: Integer;
  full: string;
  fresh: Boolean;
  prev: Integer;
begin
  full := ExpandFileName(Fn);
  for i := 0 to FDocs.Count - 1 do
    if ((i = FCur) and (FFileName = full)) or ((i <> FCur) and (TDocTab(FDocs[i]).FileName = full)) then
    begin
      SwitchTo(i);
      Exit;
    end;
  fresh := not ((FFileName = '') and not FModified and (FView.Doc.PlainText = ''));
  prev := FCur;
  if fresh then NewTab;
  if not OpenFile(full) then
    if fresh then
    begin
      { it could not be read: take the tab away again }
      FModified := False;
      UpdateTitle;
      CloseTab(FCur);
      if prev < FDocs.Count then SwitchTo(prev);
    end;
  ViewState(nil);
end;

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

function TMainForm.OpenFile(const Fn: string): Boolean;
var
  k: Integer;
  sl: TStringList;
  warns: TStringList;
  rtf: RawByteString;
begin
  Result := False;
  sl := TStringList.Create;
  warns := TStringList.Create;
  try
    try
      if LowerCase(ExtractFileExt(Fn)) = '.odt' then
      begin
        LoadOdt(FView.Doc, Fn, warns);
        FView.DocumentReplaced;
      end
      else if (LowerCase(ExtractFileExt(Fn)) = '.docx') then
      begin
        ImportDocx(FView.Doc, Fn, warns);
        FView.DocumentReplaced;
        { an import is a new, unsaved document: Save must not overwrite the Word file }
        FFileName := '';
        FModified := True;
        UpdateTitle;
        FNotice := 'Imported ' + ExtractFileName(Fn) + ' (not saved yet)';
        for k := 0 to warns.Count - 1 do FNotice := FNotice + '   ' + warns[k];
        Result := True;
        Exit;
      end
      else if (LowerCase(ExtractFileExt(Fn)) = '.rtf') then
      begin
        with TFileStream.Create(Fn, fmOpenRead or fmShareDenyWrite) do
        try
          SetLength(rtf, Size);
          if Size > 0 then ReadBuffer(rtf[1], Size);
        finally
          Free;
        end;
        ImportRtf(FView.Doc, rtf, warns);
        FView.DocumentReplaced;
        { an import is a new, unsaved document: Save must not overwrite the RTF file }
        FFileName := '';
        FModified := True;
        UpdateTitle;
        FNotice := 'Imported ' + ExtractFileName(Fn) + ' (not saved yet)';
        for k := 0 to warns.Count - 1 do FNotice := FNotice + '   ' + warns[k];
        Result := True;
        Exit;
      end
      else if (LowerCase(ExtractFileExt(Fn)) = '.md') or (LowerCase(ExtractFileExt(Fn)) = '.markdown') then
      begin
        sl.LoadFromFile(Fn);
        ImportMarkdown(FView.Doc, UTF8Decode(sl.Text), warns, ExtractFilePath(ExpandFileName(Fn)));
        FView.DocumentReplaced;
        { an import is a new, unsaved document: Save must not overwrite the Markdown file }
        FFileName := '';
        FModified := True;
        UpdateTitle;
        FNotice := 'Imported ' + ExtractFileName(Fn) + ' (not saved yet)';
        for k := 0 to warns.Count - 1 do FNotice := FNotice + '   ' + warns[k];
        Result := True;
        Exit;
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
  Result := True;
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
  AddRecent(Fn);
  Result := True;
end;

procedure TMainForm.InsertPicture;
var
  dlg: TOpenDialog;
  err: string;
begin
  CloseFlatPopups;
  dlg := TOpenDialog.Create(Self);
  try
    dlg.Title := 'Insert Picture';
    dlg.Filter := 'Pictures (*.png;*.jpg;*.jpeg)|*.png;*.PNG;*.jpg;*.JPG;*.jpeg;*.JPEG|All files|*';
    if dlg.Execute then
      if not FView.InsertPicture(dlg.FileName, err) then
        MessageDlg('Insert Picture', err, mtError, [mbOK], 0);
  finally
    dlg.Free;
  end;
end;

procedure TMainForm.PictureProps;
var
  ps: TPageSetup;
  id, w, h: Integer;
  alt: string;
  wr: TImageWrap;
begin
  CloseFlatPopups;
  if not FView.PictureAtSelection(id, w, h) then
  begin
    FNotice := 'Click a picture to select it first';
    Exit;
  end;
  alt := FView.Doc.ImageAt(id).Alt;
  ps := FView.Doc.PageSetup;
  wr := FView.PictureWrap;
  if PictureDialog(Self, w, h, alt, ps.Width - ps.MarginLeft - ps.MarginRight, wr) then FView.SetPictureSize(w, h, alt, wr);
end;

procedure TMainForm.ShowPalette(Cmd: TCommand);
var
  b: TFlatTool;
begin
  CloseFlatPopups;
  if FPalette = nil then
  begin
    FPalette := TFlatPalette.Create(Self);
    FPalette.OnPick := @PalettePicked;
  end;
  FPaletteFor := Cmd;
  b := FBtn[Cmd];
  if Cmd = cmTextColor then FPalette.Popup(Self, b.ClientToScreen(Point(0, b.Height + S_(2))), 'Automatic')
  else FPalette.Popup(Self, b.ClientToScreen(Point(0, b.Height + S_(2))), 'No Highlight');
end;

procedure TMainForm.PalettePicked(Sender: TObject);
var
  c: Integer;
  d: TColorDialog;
begin
  c := -1;
  case FPalette.Kind of
    pkColor: c := Integer(FPalette.Color);
    pkMore:
      begin
        d := TColorDialog.Create(Self);
        try
          if not d.Execute then Exit;
          c := Integer(((Cardinal(d.Color) and $FF) shl 16) or (Cardinal(d.Color) and $FF00) or ((Cardinal(d.Color) shr 16) and $FF));
        finally
          d.Free;
        end;
      end;
  end;
  if FPaletteFor = cmTextColor then
  begin
    Fmt.SetTextColor(c);
    FBtn[cmTextColor].Bar := IfThen(c >= 0, c, -2);
  end
  else
  begin
    Fmt.SetHighlight(c);
    if c >= 0 then FBtn[cmHighlight].Bar := c;
  end;
  FocusFmt;
end;

procedure TMainForm.SymbolInserted(const S: UnicodeString);
begin
  FView.InsertText(S);
end;

{ with no footer yet the page number becomes one, centered; otherwise it goes in at the caret }
procedure TMainForm.InsertPageNumber;
var
  d: TRichDoc;
begin
  d := FView.Doc;
  if not d.HasFooter then
  begin
    d.Footer.InsertField(DocPos(0, 0), fkPage, EmptyFormat);
    d.Footer.ApplyPara(0, 0, ParaAlign(pgCenter));
    FView.PageSetupChanged;
    ViewModified(nil);
    FNotice := 'Page number added to the footer (Format > Header and Footer... to change it)';
  end
  else FView.InsertField(fkPage);
end;

{ Windows: fetch the spell checking pack, and when it is in, use it at once }
procedure TMainForm.InstallAndEnableSpell;
var
  cancelled: Boolean;
  i: Integer;
begin
  if not InstallSpellPack(Self, cancelled) then Exit;
  SpellRetry;
  if (not SpellAvailable) or (not SpellLoad(SpellDefaultLanguage(GetSetting('spelllang', '')))) then
  begin
    MessageDlg('Spell checking', 'The spell checking files were installed, but they could not be used. Please start mkwrite again.', mtInformation, [mbOK], 0);
    Exit;
  end;
  FSpell := True;
  PutSetting('spell', '1');
  FMenu.SetChecked(Ord(cmSpell), True);
  for i := 0 to FDocs.Count - 1 do TDocTab(FDocs[i]).View.SpellCheck := True;
  FNotice := 'Spell checking is installed and on';
end;

procedure TMainForm.ToggleSpell;
var
  i: Integer;
begin
  if SpellLanguage = '' then
  begin
    FMenu.SetChecked(Ord(cmSpell), False);
    {$IFDEF WINDOWS}
    if MessageDlg('Spell checking', 'Spell checking is not installed.' + LineEnding + LineEnding +
      'Download and install it now? (About 2 MB, from the mkwrite releases page on GitHub.)', mtConfirmation, [mbYes, mbNo], 0) = mrYes then
      InstallAndEnableSpell;
    {$ELSE}
    ShowMessage('Spell checking is not installed. It needs the Hunspell library and a dictionary for your language. ' +
      'On Debian and Ubuntu: sudo apt install libhunspell-1.7-0 hunspell-en-us (or the dictionary of your language), then start mkwrite again.');
    {$ENDIF}
    Exit;
  end;
  FSpell := not FSpell;
  PutSetting('spell', IntToStr(Ord(FSpell)));
  FMenu.SetChecked(Ord(cmSpell), FSpell);
  for i := 0 to FDocs.Count - 1 do TDocTab(FDocs[i]).View.SpellCheck := FSpell;
end;

procedure TMainForm.ToggleSmart;
var
  i: Integer;
begin
  FSmartText := not FSmartText;
  PutSetting('smart', IntToStr(Ord(FSmartText)));
  FMenu.SetChecked(Ord(cmSmart), FSmartText);
  for i := 0 to FDocs.Count - 1 do TDocTab(FDocs[i]).View.SmartText := FSmartText;
end;

procedure TMainForm.ChooseSpellLanguage;
var
  l: TStringList;
  idx, i: Integer;
begin
  CloseFlatPopups;
  l := TStringList.Create;
  try
    ListDictionaries(l);
    if (not SpellAvailable) or (l.Count = 0) then begin ToggleSpell; Exit; end;
    idx := l.IndexOf(SpellLanguage);
    if not ChooseDialog(Self, 'Spelling Language', 'Dictionary', l, idx) then Exit;
    if SpellLoad(l[idx]) then
    begin
      PutSetting('spelllang', l[idx]);
      if not FSpell then begin FSpell := True; PutSetting('spell', '1'); FMenu.SetChecked(Ord(cmSpell), True); end;
      for i := 0 to FDocs.Count - 1 do
      begin
        TDocTab(FDocs[i]).View.SpellCheck := True;
        TDocTab(FDocs[i]).View.SpellFlush;
      end;
      FNotice := 'Spelling: ' + l[idx];
    end;
  finally
    l.Free;
  end;
end;

procedure TMainForm.DoPrint(PreviewFirst: Boolean);
var
  names: TStringList;
  idx, copies, a, b, total: Integer;
  err, title: string;
  sel, target: TRichDoc;
  selOnly: Boolean;
begin
  CloseFlatPopups;
  sel := FView.SelectionDoc;
  selOnly := sel <> nil;
  try
  if PreviewFirst then
  begin
    FStatus.LeftText := 'Making the pages...';
    Application.ProcessMessages;
    try
      if not PreviewDialog(Self, FView.Doc, FPrintPaper, FPrintOrient) then Exit;
    except
      on E: Exception do begin ShowMessage('The preview could not be made: ' + E.Message); Exit; end;
    end;
  end;
  names := TStringList.Create;
  try
    if not ListPrinters(names, idx) then
    begin
      ShowMessage('No printer was found. Set one up in your system settings, or use File > Export as PDF.');
      Exit;
    end;
    try
      total := PageCountOn(FView.Doc, PageSetupFor(FView.Doc.PageSetup, FPrintPaper, FPrintOrient));
    except
      on E: Exception do begin ShowMessage('The pages could not be made: ' + E.Message); Exit; end;
    end;
    copies := 1;
    a := 1;
    b := total;
    if not PrintDialog(Self, FView.Doc, sel, names, idx, copies, a, b, FPrintPaper, FPrintOrient, total, selOnly) then Exit;
    if selOnly then target := sel else target := FView.Doc;
    if selOnly then
    begin
      a := 1;
      b := PageCountOn(target, PageSetupFor(target.PageSetup, FPrintPaper, FPrintOrient));
    end;
    if FFileName = '' then title := 'Untitled' else title := ExtractFileName(FFileName);
    FStatus.LeftText := 'Printing...';
    Application.ProcessMessages;
    if PrintDocumentOn(target, PageSetupFor(target.PageSetup, FPrintPaper, FPrintOrient), names[idx], title, copies, a, b, err) then
      FNotice := 'Sent to ' + names[idx]
    else ShowMessage('Printing failed: ' + err);
  finally
    names.Free;
  end;
  finally
    sel.Free;
  end;
end;

{ File > New from Template: a new tab that starts as a copy of a built-in or saved template, and is not saved under the template's name }
{ a new footnote at the caret; with the caret by a marker, change that one (no text takes it away) }
{ the width of the column the caret is in, in inches }
procedure TMainForm.NextSpell(Forward: Boolean);
begin
  case FView.NextMisspelling(Forward) of
    1: FNotice := 'No misspelled words';
    2: FNotice := 'Spell checking is off (View > Check Spelling) or there is no dictionary';
  end;
end;

procedure TMainForm.ParaSpacingDialog;
var
  l, b, a: Integer;
begin
  CloseFlatPopups;
  FView.ParaSpacing(l, b, a);
  if SpacingDialog(Self, l, b, a) then FView.SetParaSpacing(l, b, a);
end;

{ a section starts at the paragraph of the caret, on a new page, with its own number of columns }
procedure TMainForm.SectionBreak;
var
  l: TStringList;
  idx: Integer;
begin
  CloseFlatPopups;
  l := TStringList.Create;
  try
    l.Add('No section break here');
    l.Add('A new page, 1 column');
    l.Add('A new page, 2 columns');
    l.Add('A new page, 3 columns');
    l.Add('A new page, 4 columns');
    idx := Min(FView.SectionHere, 4) + 0;
    if not ChooseDialog(Self, 'Section Break', 'Starts here', l, idx) then Exit;
    FView.SetSection(idx);
  finally
    l.Free;
  end;
end;

procedure TMainForm.ColumnWidth;
var
  t: string;
  v: Double;
  fs: TFormatSettings;
begin
  if FView.CurrentColumnWidth = 0 then Exit;
  CloseFlatPopups;
  fs := DefaultFormatSettings;
  fs.DecimalSeparator := '.';
  t := FormatFloat('0.##', FView.CurrentColumnWidth / 1440, fs);
  if not NameDialog(Self, 'Column Width', 'Width of the column in inches', t) then Exit;
  t := StringReplace(Trim(t), ',', '.', []);
  if TryStrToFloat(t, v, fs) and (v >= 0.4) and (v <= 20) then FView.SetCurrentColumnWidth(Round(v * 1440))
  else MessageDlg('Column Width', 'Please give a width in inches, from 0.4.', mtInformation, [mbOK], 0);
end;

procedure TMainForm.CellShading;
var
  scope: Integer;
  sh: Cardinal;
  tp0: TTableProps;
begin
  if not FView.CurrentTableProps(tp0) then Exit;
  CloseFlatPopups;
  scope := 0;
  sh := 0;
  if ShadeDialog(Self, scope, sh) then FView.ShadeCells(scope, sh);
end;

procedure TMainForm.Footnote;
var
  t: string;
  had: Boolean;
begin
  CloseFlatPopups;
  had := FView.NoteAtCaret(t);
  if not NameDialog(Self, 'Footnote', 'Text of the footnote', t) then Exit;
  if had then FView.SetNoteAtCaret(t)
  else if t <> '' then FView.InsertFootnote(t);
end;

procedure TMainForm.ParaBorders;
var
  sides: TBorderSides;
  lc, sh: Cardinal;
begin
  CloseFlatPopups;
  FView.ParaBox(sides, lc, sh);
  if BorderDialog(Self, sides, lc, sh) then FView.SetParaBox(sides, lc, sh);
end;

procedure TMainForm.NewFromTemplate;
var
  items, user: TStringList;
  i, idx: Integer;
begin
  CloseFlatPopups;
  items := TStringList.Create;
  user := TStringList.Create;
  try
    for i := 0 to BuiltInCount - 1 do items.Add(BuiltInNames[i]);
    UserTemplates(user);
    for i := 0 to user.Count - 1 do items.Add(user[i] + ' (yours)');
    idx := 0;
    if not ChooseDialog(Self, 'New from Template', 'Template', items, idx) then Exit;
    NewTab;
    StartDocument;
    try
      if idx < BuiltInCount then BuildTemplate(idx, FView.Doc)
      else
      begin
        LoadOdt(FView.Doc, UserTemplatePath(user[idx - BuiltInCount]));
        FView.DocumentReplaced;
      end;
    except
      on E: Exception do ShowMessage('The template could not be opened: ' + E.Message);
    end;
    FView.DocumentReplaced;
    FFileName := '';
    FModified := False;
    UpdateTitle;
    ViewState(nil);
  finally
    items.Free;
    user.Free;
  end;
end;

{ File > Save as Template: the document, with its styles, page setup, header and footer, kept to start new documents from }
procedure TMainForm.SaveAsTemplate;
var
  nm: string;
begin
  CloseFlatPopups;
  nm := '';
  if FFileName <> '' then nm := ChangeFileExt(ExtractFileName(FFileName), '');
  if not NameDialog(Self, 'Save as Template', 'Name of the template', nm) then Exit;
  nm := SafeName(nm);
  if nm = '' then begin ShowMessage('That name cannot be used.'); Exit; end;
  if FileExists(UserTemplatePath(nm)) then
    if MessageDlg('Save as Template', 'A template named ' + nm + ' exists. Replace it?', mtConfirmation, [mbYes, mbNo], 0) <> mrYes then Exit;
  try
    ForceDirectories(TemplateDir);
    SaveOdt(FView.Doc, UserTemplatePath(nm));
    FNotice := 'Saved as template ' + nm + '. It is in File > New from Template.';
  except
    on E: Exception do ShowMessage('The template could not be saved: ' + E.Message);
  end;
end;

procedure TMainForm.InsertToc;
var
  lv: Integer;
  pg: Boolean;
begin
  CloseFlatPopups;
  lv := StrToIntDef(GetSetting('toclevels', '3'), 3);
  pg := GetSetting('tocpages', '1') = '1';
  if not TocDialog(Self, lv, pg) then Exit;
  PutSetting('toclevels', IntToStr(lv));
  PutSetting('tocpages', IntToStr(Ord(pg)));
  FNotice := FView.InsertToc(lv, pg);
end;

procedure TMainForm.InsertTable;
var
  r, c: Integer;
begin
  CloseFlatPopups;
  if FView.InTable then begin FNotice := 'A table cannot be inserted inside a table'; Exit; end;
  r := 3;
  c := 3;
  if TableDialog(Self, r, c) then FView.InsertTable(r, c);
end;

{ ---- WordStar-style keys. ^K and ^Q start a two-key command; the second key may be pressed with or without Ctrl
  (^K^B is ^KB). Esc cancels. With the keys off, the keys they replace (Ctrl+K link, Ctrl+Y redo, Ctrl+Q quit) work. }

function KeyLetter(Key: Word): Char;
begin
  Result := #0;
  case Key of
    VK_A..VK_Z: Result := Char(Key);
    VK_0..VK_9: Result := Char(Key);
    VK_OEM_COMMA: Result := ',';
    VK_OEM_PERIOD: Result := '.';
    VK_OEM_MINUS: Result := '-';
    VK_OEM_4: Result := '[';
    VK_OEM_6: Result := ']';
  end;
end;

function TMainForm.WsKey(Key: Word; Shift: TShiftState): Boolean;
var
  pf: Char;
  plain: Boolean;
begin
  Result := False;
  if Key in [VK_SHIFT, VK_CONTROL, VK_MENU, VK_LSHIFT, VK_RSHIFT, VK_LCONTROL, VK_RCONTROL, VK_LMENU, VK_RMENU] then
    Exit(FPrefix <> #0);          { holding Ctrl for the second key does not cancel the first }
  if FPrefix <> #0 then
  begin
    Result := True;
    pf := FPrefix;
    FPrefix := #0;
    if Key <> VK_ESCAPE then
      if not WsCommand(pf, KeyLetter(Key)) then FNotice := '^' + pf + ' has no such command';
    ViewState(nil);
    Exit;
  end;
  plain := (ssCtrl in Shift) and not (ssAlt in Shift) and not (ssShift in Shift);
  if not plain then Exit;
  if (Key = VK_Q) and not FWsQ then Exit;          { Ctrl+Q is Quit from the menu shortcut }
  if not FWs then
  begin
    case Key of
      VK_K: Run(cmLink);
      VK_Y: Run(cmRedo);
    else
      Exit;
    end;
    Exit(True);
  end;
  Result := True;
  case Key of
    VK_K, VK_Q:
      begin
        FPrefix := Char(Key);
        case FPrefix of
          'K': FStatus.LeftText := '^K   B begin  K end  H hide  C copy  V move  Y delete  R read file  W write block  S save  D done  X save+exit  Q quit  U top  E end  F find  N next  P previous  L go to  A center  , . indent  0-3 styles  T title';
          'Q': FStatus.LeftText := '^Q   R top  C end  S line start  D line end  B block begin  K block end  P previous position  Y delete to end of line  F find  A replace';
        end;
      end;
    VK_Y: begin FView.DeleteLine; ViewState(nil); end;
    VK_T: begin FView.DeleteWord; ViewState(nil); end;
  else
    Result := False;
  end;
end;

function TMainForm.WsCommand(Prefix, C: Char): Boolean;
begin
  Result := True;
  case Prefix of
    'K':
      case C of
        'B': FNotice := FView.BlockMark(True);
        'K': FNotice := FView.BlockMark(False);
        'H': FView.BlockUnmark;
        'C': FNotice := FView.BlockCopyMove(False);
        'V', 'M': FNotice := FView.BlockCopyMove(True);
        'Y': FView.BlockDelete;
        'R': WsReadFile;
        'W': WsWriteBlock;
        'S': Run(cmSave);
        'D':
          begin
            Run(cmSave);
            if not FModified then Run(cmClose);
          end;
        'X':
          begin
            Run(cmSave);
            if not FModified then Close;
          end;
        'Q': Run(cmQuit);
        'U': FView.JumpTo('R');
        'E': FView.JumpTo('C');
        'F': Run(cmFind);
        'N': Run(cmFindNext);
        'P': Run(cmFindPrev);
        'L': WsGoto;
        '-': FView.JumpTo('P');
        'A': FView.SetAlign(pgCenter);
        ',': FView.ChangeIndent(-720);
        '.': FView.ChangeIndent(720);
        '0': FView.SetParaStyleName('Normal');
        '1': FView.SetParaStyleName('Heading 1');
        '2': FView.SetParaStyleName('Heading 2');
        '3': FView.SetParaStyleName('Heading 3');
        'T': FView.SetParaStyleName('Title');
      else
        Result := False;
      end;
    'Q':
      case C of
        'R', 'C', 'S', 'D', 'B', 'K', 'P': FView.JumpTo(C);
        'Y': FView.DeleteToLineEnd;
        'F': Run(cmFind);
        'A': Run(cmReplace);
      else
        Result := False;
      end;
  else
    Result := False;
  end;
end;

procedure TMainForm.WsGoto;
var
  n: Integer;
begin
  CloseFlatPopups;
  n := FView.Caret.Para + 1;
  if GotoDialog(Self, n, FView.Doc.ParaCount) then FView.GotoParagraph(n);
  ViewState(nil);
end;

procedure TMainForm.WsReadFile;
var
  dlg: TOpenDialog;
  sl: TStringList;
begin
  CloseFlatPopups;
  dlg := TOpenDialog.Create(Self);
  sl := TStringList.Create;
  try
    dlg.Title := 'Insert a text file at the caret';
    dlg.Filter := 'Text files|*.txt;*.md;*.text|All files|*';
    if dlg.Execute then
    begin
      try
        sl.LoadFromFile(dlg.FileName);
        FView.InsertPlainText(UTF8Decode(sl.Text));
      except
        on E: Exception do FNotice := 'Could not read the file: ' + E.Message;
      end;
    end;
  finally
    sl.Free;
    dlg.Free;
  end;
end;

procedure TMainForm.WsWriteBlock;
var
  dlg: TSaveDialog;
  sl: TStringList;
begin
  if not FView.HasSelection then begin FNotice := 'There is no block to write: mark one with ^KB and ^KK'; Exit; end;
  CloseFlatPopups;
  dlg := TSaveDialog.Create(Self);
  sl := TStringList.Create;
  try
    dlg.Title := 'Write the block to a text file';
    dlg.Filter := 'Text files|*.txt|All files|*';
    dlg.Options := dlg.Options + [ofOverwritePrompt];
    if dlg.Execute then
    begin
      try
        sl.Text := UTF8Encode(FView.SelectionText);
        sl.SaveToFile(dlg.FileName);
        FNotice := 'Block written to ' + ExtractFileName(dlg.FileName);
      except
        on E: Exception do FNotice := 'Could not write the file: ' + E.Message;
      end;
    end;
  finally
    sl.Free;
    dlg.Free;
  end;
end;

procedure TMainForm.OpenFind(ReplaceMode: Boolean);
begin
  if FFindForm = nil then
  begin
    FFindForm := TFindForm.Create(Self);
    FFindForm.OnAction := @FindAction;
    FFindForm.PopupParent := Self;           { stays above the document window }
    FFindForm.Left := Left + Width - FFindForm.Width - S_(30);
    FFindForm.Top := Top + S_(90);
  end;
  CloseFlatPopups;
  FFindForm.Open(ReplaceMode, FView.SelectedLine);
end;

procedure TMainForm.FindAction(Act: TFindAction; const Find, Repl: string; MatchCase, Whole: Boolean);
var
  m: string;
begin
  case Act of
    faNext: m := FView.FindNext(Find, False, MatchCase, Whole);
    faPrev: m := FView.FindNext(Find, True, MatchCase, Whole);
    faReplace: m := FView.ReplaceCurrent(Find, Repl, MatchCase, Whole);
    faReplaceAll: m := FView.ReplaceEverywhere(Find, Repl, MatchCase, Whole);
  end;
  if FFindForm <> nil then FFindForm.SetMessage(m);
  FNotice := m;
  ViewState(nil);
end;

procedure TMainForm.EditLink;
var
  url, linkText: string;
  cur: string;
begin
  cur := FView.LinkAtSelection;
  url := cur;
  linkText := '';
  case LinkDialog(Self, url, linkText, not FView.HasSelection and (cur = ''), cur <> '') of
    lrOk: FView.SetLinkTarget(url, linkText);
    lrRemove: FView.SetLinkTarget('', '');
  end;
end;

{ Ctrl+click: only web and mail addresses are handed to the system; anything else (file:, a program) is not opened }
procedure TMainForm.LinkClicked(Sender: TObject; const URL: string);
var
  u: string;
  p: Integer;
begin
  u := LowerCase(URL);
  if (URL <> '') and (URL[1] = '#') then
  begin
    p := FView.Doc.FindBookmark(Copy(URL, 2, MaxInt));
    if p >= 0 then FView.GotoParagraph(p + 1) else FNotice := 'No bookmark called ' + Copy(URL, 2, MaxInt);
  end
  else if (Copy(u, 1, 7) = 'http://') or (Copy(u, 1, 8) = 'https://') or (Copy(u, 1, 7) = 'mailto:') then
  begin
    if not OpenURL(URL) then FNotice := 'Could not open ' + URL;
  end
  else FNotice := 'Only web and mail links can be opened: ' + URL;
  ViewState(nil);
end;

{ ----- helper programs (docs/HELPERS.md): they only add menu items; nothing is needed to run without them }

function TMainForm.HelpersPath: string;
begin
  Result := GetAppConfigDir(False) + 'helpers.txt';
end;

procedure TMainForm.HelperWait;
begin
  Application.ProcessMessages;
end;

procedure TMainForm.LoadHelpers;
var
  i: Integer;
  info: THelperInfo;
  err: string;
begin
  FHelperKeys := TStringList.Create;
  FHelperCmds := TStringList.Create;
  SetLength(FHelpers, 0);
  try
    ReadHelperConfig(HelpersPath, FHelperCmds, FHelperKeys);
  except
    Exit;
  end;
  for i := 0 to FHelperCmds.Count - 1 do
    if DescribeHelper(FHelperCmds[i], info, err) and (Length(info.Actions) > 0) and (Length(FHelpers) < 20) then
    begin
      SetLength(FHelpers, Length(FHelpers) + 1);
      FHelpers[High(FHelpers)] := info;
    end;
end;

function KeyOwner(const Keys: TStringList; const Owner: string): string;
var
  i, k: Integer;
begin
  Result := '';
  for i := 0 to Keys.Count - 1 do
  begin
    k := Pos('|', Keys[i]);
    if (k > 0) and (Copy(Keys[i], k + 1, MaxInt) = Owner) then Exit(Copy(Keys[i], 1, k - 1));
  end;
end;

procedure TMainForm.AddHelperMenu;
var
  h, a, cmd: Integer;
  combo: string;
  vk: Word;
  sh: TShiftState;
begin
  if (Length(FHelpers) = 0) and (FHelperCmds.Count = 0) then
  begin
    FMenu.AddMenu('Helpers', 'P');
    FMenu.AddItem('Helper Programs...', Ord(cmHelperManage));
    Exit;
  end;
  FMenu.AddMenu('Helpers', 'P');
  for h := 0 to High(FHelpers) do
    for a := 0 to Min(99, High(FHelpers[h].Actions)) do
    begin
      vk := 0;
      sh := [];
      combo := KeyOwner(FHelperKeys, FHelpers[h].Name + '/' + FHelpers[h].Actions[a].Id);
      if combo = '' then combo := FHelpers[h].Actions[a].Key;
      { the user's key wins; a suggestion is used only when nothing else has it }
      if (combo <> '') and ParseShortcut(combo, vk, sh) and FMenu.FindShortcut(vk, sh, cmd) then vk := 0;
      if (combo <> '') and (vk = 0) then sh := [];
      FMenu.AddItem(FHelpers[h].Actions[a].Caption, HelperCmdBase + h * 100 + a, vk, sh);
    end;
  FMenu.AddSep;
  FMenu.AddItem('Edit Helper Text...', Ord(cmHelperEdit));
  FMenu.AddItem('Helper Programs...', Ord(cmHelperManage));
end;

{ run an action: for new text, or (Edit) again on the text it inserted at the caret }
procedure TMainForm.RunHelperAction(HelperIdx, ActionIdx: Integer; Edit: Boolean);
var
  res: THelperResult;
  first, last: Integer;
  mode, src, err: string;
  info: THelperInfo;
begin
  if (HelperIdx < 0) or (HelperIdx > High(FHelpers)) then Exit;
  info := FHelpers[HelperIdx];
  if (ActionIdx < 0) or (ActionIdx > High(info.Actions)) then Exit;
  CloseFlatPopups;
  mode := 'new';
  src := '';
  first := 0;
  last := -1;
  if Edit then
  begin
    mode := 'edit';
    SourceRange(FView.Doc, FView.SourcePara, first, last);
    src := FView.Doc.ParaSource(FView.SourcePara);
  end;
  FStatus.Invalidate;
  Screen.Cursor := crHourGlass;
  try
    if not RunHelper(FView.Doc, info, info.Actions[ActionIdx].Id, mode, UTF8Encode(FView.SelectionText), src, @HelperWait, res) then
    begin
      if res.Error <> '' then ShowMessage(info.Name + ': ' + res.Error);
      Exit;
    end;
  finally
    Screen.Cursor := crDefault;
  end;
  if res.Cancelled then Exit;
  err := FView.InsertHelperText(res.Paras, first, last - first + 1);
  if err <> '' then begin ShowMessage(err); Exit; end;
  FNotice := 'Inserted by ' + info.Name;
  { a notice goes to the status bar: a helper that shows the terms in its own window leaves it out }
  if res.Notice <> '' then FNotice := res.Notice;
  ViewState(nil);
end;

procedure TMainForm.EditHelperText;
var
  src, h, a, d: string;
  i, j: Integer;
begin
  src := FView.Doc.ParaSource(FView.SourcePara);
  if not ParseSource(src, h, a, d) then
  begin
    FNotice := 'The caret is not in text that a helper inserted';
    MessageDlg('Edit Helper Text', 'The caret is not in text that a helper inserted. Click inside the text you want to change (or select it), then try again.', mtInformation, [mbOK], 0);
    Exit;
  end;
  for i := 0 to High(FHelpers) do
    if FHelpers[i].Name = h then
      for j := 0 to High(FHelpers[i].Actions) do
        if FHelpers[i].Actions[j].Id = a then
        begin
          if not FHelpers[i].Actions[j].CanEdit then begin FNotice := 'That helper cannot edit its text again'; MessageDlg('Edit Helper Text', 'That helper cannot edit its text again.', mtInformation, [mbOK], 0); Exit; end;
          RunHelperAction(i, j, True);
          Exit;
        end;
  FNotice := 'The helper "' + h + '" is not set up on this computer (Helpers > Helper Programs...)';
  MessageDlg('Edit Helper Text', 'The helper "' + h + '" is not set up on this computer (Helpers > Helper Programs...).', mtInformation, [mbOK], 0);
end;

{ '' when the key can be used for the action Owner }
function TMainForm.HelperKeyCheck(const Combo, Who: string): string;
var
  vk: Word;
  sh: TShiftState;
  cmd, h, a: Integer;
begin
  Result := '';
  if not ParseShortcut(Combo, vk, sh) then Exit('not a key; use Ctrl, Alt or Shift with a letter, digit or F1-F12');
  if FMenu.FindShortcut(vk, sh, cmd) then
  begin
    { the key the action has now is not a conflict with itself }
    for h := 0 to High(FHelpers) do
      for a := 0 to High(FHelpers[h].Actions) do
        if (cmd = HelperCmdBase + h * 100 + a) and (FHelpers[h].Name + '/' + FHelpers[h].Actions[a].Id = Who) then Exit;
    Exit('already used by a menu item');
  end;
  if FWs and (sh = [ssCtrl]) and (vk in [VK_K, VK_P, VK_Y, VK_T]) then Exit('used by the WordStar keys');
  if (sh = [ssCtrl]) and (vk in [VK_C, VK_V, VK_X, VK_Z, VK_A, VK_Q]) then Exit('a standard editing key');
end;

procedure TMainForm.ManageHelpers;
var
  cmds, keys: TStringList;
begin
  CloseFlatPopups;
  cmds := TStringList.Create;
  keys := TStringList.Create;
  try
    cmds.Assign(FHelperCmds);
    keys.Assign(FHelperKeys);
    if HelperDialog(Self, cmds, keys, @HelperKeyCheck) then
    begin
      try
        WriteHelperConfig(HelpersPath, cmds, keys);
        FNotice := 'Helpers saved: they appear in the Helpers menu the next time mkwrite starts';
      except
        on E: Exception do ShowMessage('Could not save the helpers: ' + E.Message);
      end;
    end;
  finally
    cmds.Free;
    keys.Free;
  end;
  ViewState(nil);
end;

procedure TMainForm.Bookmarks;
var
  p: Integer;
begin
  CloseFlatPopups;
  p := BookmarkDialog(Self, FView.Doc, FView.CaretPara);
  if p >= 0 then FView.GotoParagraph(p + 1);
  ViewState(nil);
end;

function TMainForm.DefaultsPath: string;
begin
  Result := GetAppConfigDir(False) + 'startup.odt';
end;

{ a new, empty document: with the styles, page setup, default font, header and footer saved as the startup defaults, if any }
procedure TMainForm.StartDocument;
begin
  if FileExists(DefaultsPath) then
  begin
    try
      LoadOdt(FView.Doc, DefaultsPath);
      FView.DocumentReplaced;
      Exit;
    except
      FNotice := 'The startup defaults could not be read; the built-in ones are used';
    end;
  end;
  FView.NewDocument;
  { without saved startup defaults a new document has the Bible Quote and Dictionary Entry styles ready, with their parts }
  FView.Doc.EnsureSampleStyles;
end;

{ the styles, page setup, default font, header and footer of this document, without its text, are kept for new documents }
procedure TMainForm.SaveDefaults;
var
  tmp: TRichDoc;
  tf: string;
begin
  tf := GetTempFileName(GetTempDir, 'mkw');
  tmp := TRichDoc.Create;
  try
    try
      SaveOdt(FView.Doc, tf);
      LoadOdt(tmp, tf);
      tmp.SetPlainText('');
      tmp.ClearUndo;
      ForceDirectories(ExtractFilePath(DefaultsPath));
      SaveOdt(tmp, DefaultsPath);
      FNotice := 'Saved as the startup defaults: styles, default font, page setup, header and footer';
    except
      on E: Exception do ShowMessage('Could not save the defaults: ' + E.Message);
    end;
  finally
    tmp.Free;
    DeleteFile(tf);
  end;
end;

procedure TMainForm.DefaultFont;
var
  a: TCharAttrs;
  nm: string;
  sz: Integer;
begin
  CloseFlatPopups;
  a := FView.Doc.DefaultAttrs;
  nm := a.FontName;
  sz := a.SizeHalfPt;
  if FontDialog(Self, nm, sz) then
  begin
    a.FontName := nm;
    a.SizeHalfPt := sz;
    FView.Doc.DefaultAttrs := a;
    FNotice := 'Default font: ' + nm + ', ' + FormatFloat('0.#', sz / 2) + ' pt (Style > Save as Startup Defaults keeps it for new documents)';
  end;
  ViewState(nil);
end;

procedure TMainForm.ListOptions;
var
  o: TListOptions;
  had: Boolean;
begin
  had := FView.CurrentListOptions(o.Kind, o.Fmt, o.Bullet, o.Start);
  if not had then o.Kind := lkNumber;
  CloseFlatPopups;
  if ListDialog(Self, o) then FView.SetListOptions(o.Kind, o.Fmt, o.Bullet, o.Start);
  ViewState(nil);
end;

procedure TMainForm.DoExportHtml(Css: Boolean);
begin
  with TSaveDialog.Create(Self) do
  try
    Filter := 'HTML page|*.html;*.htm';
    DefaultExt := 'html';
    Options := Options + [ofOverwritePrompt];
    if FFileName <> '' then FileName := ChangeFileExt(FFileName, '.html');
    if not Execute then Exit;
    Screen.Cursor := crHourGlass;
    try
      ExportHtml(FView.Doc, FileName, Css);
      FNotice := 'Exported ' + ExtractFileName(FileName);
    except
      on E: Exception do ShowMessage('Cannot export ' + FileName + ': ' + E.Message);
    end;
    Screen.Cursor := crDefault;
  finally
    Free;
  end;
end;

procedure TMainForm.DoSendGoogle;
var
  link, err, nm: string;
begin
  if FFileName = '' then nm := 'Untitled' else nm := ChangeFileExt(ExtractFileName(FFileName), '');
  Screen.Cursor := crHourGlass;
  try
    if SendToGoogleDocs(Self, FView.Doc, FFileName, nm, link, err) then
    begin
      FNotice := 'Sent to Google Docs';
      if (link <> '') and (MessageDlg('Google Docs', 'The document is in Google Docs now.' + LineEnding + LineEnding + 'Open it in the browser?', mtInformation, [mbYes, mbNo], 0) = mrYes) then
        OpenURL(link);
    end
    else if err <> '' then
      MessageDlg('Google Docs', 'The document could not be sent.' + LineEnding + LineEnding + err, mtError, [mbOK], 0);
  finally
    Screen.Cursor := crDefault;
  end;
end;

procedure TMainForm.DoExportDocx;
begin
  with TSaveDialog.Create(Self) do
  try
    Filter := 'Word document|*.docx';
    DefaultExt := 'docx';
    Options := Options + [ofOverwritePrompt];
    if FFileName <> '' then FileName := ChangeFileExt(FFileName, '.docx');
    if not Execute then Exit;
    Screen.Cursor := crHourGlass;
    try
      SaveDocx(FView.Doc, FileName);
      FNotice := 'Exported ' + ExtractFileName(FileName);
    except
      on E: Exception do ShowMessage('Cannot export ' + FileName + ': ' + E.Message);
    end;
    Screen.Cursor := crDefault;
  finally
    Free;
  end;
end;

procedure TMainForm.DoExportPdf;
begin
  with TSaveDialog.Create(Self) do
  try
    Filter := 'PDF document|*.pdf';
    DefaultExt := 'pdf';
    if FFileName <> '' then FileName := ChangeFileExt(FFileName, '.pdf');
    if not Execute then Exit;
    Screen.Cursor := crHourGlass;
    try
      ExportPdf(FView.Doc, FileName);
      FNotice := 'Exported ' + ExtractFileName(FileName);
    except
      on E: Exception do ShowMessage('Cannot export ' + FileName + ': ' + E.Message);
    end;
    Screen.Cursor := crDefault;
  finally
    Free;
  end;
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
  d.DefineSampleStyles;        { Bible Quote and Dictionary Entry, with their parts }

  e := d.InsertText(DocPos(0, 0), 'A word processor in Pascal'#10, a);
  e := d.InsertText(e, 'Styles'#10, a);
  e := d.InsertText(e, 'This is plain text, ', a);
  f := a; f.Style := 'Strong';
  e := d.InsertText(e, 'strong text', f);
  f := a; f.Style := 'Emphasis';
  e := d.InsertText(e, ', emphasized text', f);
  f := a; f.Props := PropsFlag(ffUnderline, True);
  e := d.InsertText(e, ', directly underlined text', f);
  f := a; f.Props := OverlayChar(PropsSize(32), PropsColor($C00000), []);
  e := d.InsertText(e, ', and big red text', f);
  e := d.InsertText(e, ' all wrapped onto the lines of the page. Every paragraph here knows its style, so changing Heading 1 or Quote restyles all of it. Read more on the example site.'#10, a);
  e := d.InsertText(e, 'Seek ye first the kingdom of God, and his righteousness; and all these things shall be added unto you. Matthew 6:33 KJV'#10, a);
  { a dictionary entry: headword, pronunciation, part of speech, then the definition }
  f := a; f.Style := 'Headword';
  e := d.InsertText(e, 'serendipity', f);
  f := a; f.Style := 'Pronunciation';
  e := d.InsertText(e, ' /ser-en-DIP-i-tee/ ', f);
  f := a; f.Style := 'Part of Speech';
  e := d.InsertText(e, 'noun', f);
  e := d.InsertText(e, ' the occurrence of events by chance in a happy way.'#10, a);
  { an entry that is missing its required part of speech }
  f := a; f.Style := 'Headword';
  e := d.InsertText(e, 'ephemeral', f);
  e := d.InsertText(e, ' lasting for a very short time.'#10, a);
  { a list: bullets with a nested numbered list }
  e := d.InsertText(e, 'Lists are real: the markers are not text.'#10'Bullets and numbers'#10'Nested items'#10'Numbered one'#10'Numbered two'#10, a);
  e := d.InsertText(e, 'A centered line', a);
  q := Pos('the example site', d.ParaText(2));
  d.SetLink(DocPos(2, q - 1), DocPos(2, q - 1 + Length('the example site')), 'https://example.org/');
  d.SetParaStyle(0, 0, 'Title');
  d.SetParaStyle(1, 1, 'Heading 1');
  d.SetParaStyle(3, 3, 'Bible Quote');
  q := Length('Seek ye first the kingdom of God, and his righteousness; and all these things shall be added unto you. ');
  d.SetCharStyle(DocPos(3, q), DocPos(3, d.ParaLength(3)), 'Bible Reference');
  d.SetParaStyle(4, 4, 'Dictionary Entry');
  d.SetParaStyle(5, 5, 'Dictionary Entry');
  d.SetParaStyle(7, 7, 'List Bullet');
  d.SetParaStyle(8, 8, 'List Bullet');
  d.SetParaStyle(9, 10, 'List Number');
  m := Default(TParaProps);
  m.Has := [pfList];
  m.V.ListKind := lkNumber;
  m.V.ListLevel := 1;
  d.ApplyPara(9, 10, m);
  d.ApplyPara(11, 11, ParaAlign(pgCenter));
  m := Default(TParaProps);
  m.Has := [pfBreak];
  m.V.BreakBefore := True;
  d.ApplyPara(11, 11, m);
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
var
  i: Integer;
  names, fn: string;
  n, curIdx: Integer;
begin
  CanClose := False;
  { every tab with unsaved changes gets asked about }
  for i := 0 to FDocs.Count - 1 do
    if (i = FCur) and FModified or (i <> FCur) and TDocTab(FDocs[i]).Modified then
    begin
      SwitchTo(i);
      if not ConfirmDiscard then Exit;
    end;
  CanClose := True;
  RecoveryRemoveAll;          { a normal exit: everything is saved or given up }
  { remember the open files for the next start }
  names := '';
  n := 0;
  curIdx := 0;
  for i := 0 to FDocs.Count - 1 do
  begin
    if i = FCur then fn := FFileName else fn := TDocTab(FDocs[i]).FileName;
    if fn <> '' then
    begin
      if i = FCur then curIdx := n;
      Inc(n);
      if names <> '' then names := names + '|';
      names := names + fn;
    end;
  end;
  PutSetting('tabs', names);
  PutSetting('tab', IntToStr(curIdx));
end;

end.
