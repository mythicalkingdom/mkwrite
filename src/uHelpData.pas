unit uHelpData;
{$mode objfpc}{$H+}
{ Pieces of the help screens that both the terminal and the GUI editor use: the keys bound to a
  command, its menu path, and the grouping of the commands. }

interface

uses Classes, SysUtils, uDefs, uKeyDefs;

{ All keys bound to a command, in QEdit notation, shortest first. }
function KeysFor(bindMap: TStringList; cmd: TCmd): string;
{ "Esc F S": how to reach a command through the menus }
function MenuPathFor(cmd: TCmd): string;
{ The shortest key for a command (menus show it next to the item) }
function KeyHint(bindMap: TStringList; cmd: TCmd): string;

type
  THelpCat = record
    title: string;
    first, last: TCmd;
  end;

const
  HelpCats: array[0..11] of THelpCat = (
    (title: 'Cursor movement'; first: cmBegFile; last: cmWordRight),
    (title: 'Editing'; first: cmAddLine; last: cmRedo),
    (title: 'Blocks and buffers'; first: cmAppendScrbuff; last: cmSelectAll),
    (title: 'Files'; first: cmChangeFilename; last: cmNewFile),
    (title: 'Windows'; first: cmCloseWindow; last: cmZoomWindow),
    (title: 'Macros'; first: cmExecuteScrap; last: cmMacroWrite),
    (title: 'Printing'; first: cmPrintAll; last: cmSetPrintPageSize),
    (title: 'Tabs'; first: cmSetCtabwidth; last: cmTabRt),
    (title: 'Find and replace'; first: cmFind; last: cmRepeatFind),
    (title: 'Modes'; first: cmToggleBakups; last: cmToggleWordwrap),
    (title: 'Other'; first: cmDos; last: cmMenuPrint),
    (title: 'Programming'; first: cmCompile; last: cmTag));

implementation

function KeysFor(bindMap: TStringList; cmd: TCmd): string;
var
  i, p, j: Integer;
  k: string;
  list: TStringList;
begin
  list := TStringList.Create;
  try
    for i := 0 to bindMap.Count - 1 do
      if TCmd(PtrInt(bindMap.Objects[i])) = cmd then begin
        k := bindMap[i];
        p := Pos(' ', k);
        if p > 0 then k := KeyLabel(Copy(k, 1, p - 1)) + UpperCase(Copy(k, p + 1, MaxInt))
        else k := KeyLabel(k);
        list.Add(Format('%2d', [Length(k)]) + k);
      end;
    list.Sort;
    Result := '';
    for j := 0 to list.Count - 1 do begin
      if Result <> '' then Result := Result + ', ';
      Result := Result + Copy(list[j], 3, MaxInt);
    end;
  finally
    list.Free;
  end;
end;

function MenuPathFor(cmd: TCmd): string;
var
  m, i: Integer;
begin
  Result := '';
  for m := 0 to High(Menus) do
    for i := 0 to High(Menus[m].items) do
      if Menus[m].items[i].cmd = cmd then
        Exit('Esc ' + Menus[m].hot + ' ' + Menus[m].items[i].hot);
end;

function KeyHint(bindMap: TStringList; cmd: TCmd): string;
var
  i, p: Integer;
  k, best: string;
begin
  best := '';
  for i := 0 to bindMap.Count - 1 do
    if TCmd(PtrInt(bindMap.Objects[i])) = cmd then begin
      k := bindMap[i];
      if k = 'ESC' then Continue;
      p := Pos(' ', k);
      if p > 0 then k := KeyLabel(Copy(k, 1, p - 1)) + UpperCase(Copy(k, p + 1, MaxInt))
      else k := KeyLabel(k);
      if (best = '') or (Length(k) < Length(best)) then best := k;
    end;
  Result := best;
end;

end.
