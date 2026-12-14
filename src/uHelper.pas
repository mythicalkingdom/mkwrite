unit uHelper;
{$mode objfpc}{$H+}
{ Helper programs: small separate programs that add features to mkwrite (docs/HELPERS.md has the protocol).
  A helper is a command line. "<command> describe" prints what it offers; "<command> run <action>" reads a JSON request
  on stdin and prints a JSON answer on stdout. mkwrite works the same without any helper installed.
  This unit has no GUI: the caller gives a procedure that is called while a helper runs (to keep its windows alive). }

interface

uses
  Classes, SysUtils, uRich;

const
  HelperProtocol = 1;

type
  THelperAction = record
    Id, Caption, Menu: string;      { Menu: Insert, Tools }
    CanEdit: Boolean;               { the action can be run again on text it inserted ("edit" mode) }
    Key: string;                    { a key the helper suggests, e.g. Ctrl+Alt+V; the user's own assignment wins }
  end;

  THelperInfo = record
    Command: string;
    Name: string;
    Actions: array of THelperAction;
  end;

  THelperResult = record
    Ok, Cancelled: Boolean;
    Error, Notice: string;          { Notice: text to show the user, e.g. about the licence of what was inserted }
    Paras: TParaArray;              { Source is already set on each }
  end;

  TWaitProc = procedure of object;

{ The helpers file: lines "command = <command line>" and "key = <combo> : <helper name>/<action id>" ('#' starts a comment;
  a line without '=' counts as a command). Commands: the command lines; Keys: lines "combo|helper/action". }
procedure ReadHelperConfig(const FileName: string; Commands, Keys: TStrings);
procedure WriteHelperConfig(const FileName: string; Commands, Keys: TStrings);
function DescribeHelper(const Command: string; out Info: THelperInfo; out Err: string): Boolean;
{ Mode: 'new' or 'edit'; Selection: plain text of the selection; Source: the Source of the paragraph being edited ('' for new) }
function RunHelper(Doc: TRichDoc; const Info: THelperInfo; const ActionId, Mode, Selection, Source: string;
  Wait: TWaitProc; out Res: THelperResult): Boolean;
{ the data a helper left on a paragraph: its name, action and own data (JSON text); False when there is none }
function ParseSource(const Source: string; out Helper, Action, Data: string): Boolean;
{ the paragraphs next to this one that carry the same source (an inserted passage) }
procedure SourceRange(Doc: TRichDoc; Para: Integer; out First, Last: Integer);

implementation

uses
  Process, fpjson, jsonparser, StrUtils;

procedure ReadHelperConfig(const FileName: string; Commands, Keys: TStrings);
var
  sl: TStringList;
  i, k: Integer;
  ln, v: string;
begin
  Commands.Clear;
  Keys.Clear;
  if not FileExists(FileName) then Exit;
  sl := TStringList.Create;
  try
    sl.LoadFromFile(FileName);
    for i := 0 to sl.Count - 1 do
    begin
      ln := Trim(sl[i]);
      if (ln = '') or (ln[1] = '#') then Continue;
      k := Pos('=', ln);
      if (k > 0) and (LowerCase(Trim(Copy(ln, 1, k - 1))) = 'key') then
      begin
        v := Trim(Copy(ln, k + 1, MaxInt));
        k := Pos(' : ', v);
        if k > 0 then Keys.Add(Trim(Copy(v, 1, k - 1)) + '|' + Trim(Copy(v, k + 3, MaxInt)));
      end
      else if (k > 0) and (LowerCase(Trim(Copy(ln, 1, k - 1))) = 'command') then Commands.Add(Trim(Copy(ln, k + 1, MaxInt)))
      else Commands.Add(ln);
    end;
  finally
    sl.Free;
  end;
end;

procedure WriteHelperConfig(const FileName: string; Commands, Keys: TStrings);
var
  sl: TStringList;
  i, k: Integer;
begin
  sl := TStringList.Create;
  try
    sl.Add('# Helper programs for mkwrite (see docs/HELPERS.md). One command per line; key assigns a key to a helper action.');
    for i := 0 to Commands.Count - 1 do sl.Add('command = ' + Commands[i]);
    for i := 0 to Keys.Count - 1 do
    begin
      k := Pos('|', Keys[i]);
      if k > 0 then sl.Add('key = ' + Copy(Keys[i], 1, k - 1) + ' : ' + Copy(Keys[i], k + 1, MaxInt));
    end;
    ForceDirectories(ExtractFilePath(FileName));
    sl.SaveToFile(FileName);
  finally
    sl.Free;
  end;
end;

{ runs the command with extra arguments, input on stdin; the output of stdout; False when it could not run or failed }
function Exec(const Command: string; const Args: array of string; const Input: RawByteString; Wait: TWaitProc;
  TimeoutMs: Integer; out Output: RawByteString; out Err: string): Boolean;
var
  p: TProcess;
  parts: TStringList;
  i, n: Integer;
  buf: array[0..4095] of Byte;
  waited: QWord;
  errText: RawByteString;

  procedure Drain;
  begin
    while p.Output.NumBytesAvailable > 0 do
    begin
      n := p.Output.Read(buf, SizeOf(buf));
      if n <= 0 then Break;
      SetLength(Output, Length(Output) + n);
      Move(buf, Output[Length(Output) - n + 1], n);
    end;
    while p.Stderr.NumBytesAvailable > 0 do
    begin
      n := p.Stderr.Read(buf, SizeOf(buf));
      if n <= 0 then Break;
      SetLength(errText, Length(errText) + n);
      Move(buf, errText[Length(errText) - n + 1], n);
    end;
  end;

begin
  Result := False;
  Output := '';
  errText := '';
  Err := '';
  p := TProcess.Create(nil);
  parts := TStringList.Create;
  try
    CommandToList(Command, parts);
    if parts.Count = 0 then begin Err := 'empty command'; Exit; end;
    p.Executable := parts[0];
    for i := 1 to parts.Count - 1 do p.Parameters.Add(parts[i]);
    for i := 0 to High(Args) do p.Parameters.Add(Args[i]);
    p.Options := [poUsePipes, poNoConsole];
    try
      p.Execute;
    except
      on E: Exception do begin Err := 'cannot start ' + parts[0] + ': ' + E.Message; Exit; end;
    end;
    if Input <> '' then p.Input.Write(Input[1], Length(Input));
    p.CloseInput;
    waited := 0;
    while p.Running do
    begin
      Drain;
      if Assigned(Wait) then Wait;
      Sleep(20);
      Inc(waited, 20);
      if (TimeoutMs > 0) and (waited > QWord(TimeoutMs)) then
      begin
        p.Terminate(1);
        Err := 'the helper did not answer in time';
        Exit;
      end;
    end;
    Drain;
    if p.ExitStatus <> 0 then
    begin
      errText := Trim(errText);
      if errText = '' then Err := 'the helper failed (exit code ' + IntToStr(p.ExitStatus) + ')'
      else Err := Copy(errText, 1, Pos(#10, errText + #10) - 1);
      Exit;
    end;
    Result := True;
  finally
    parts.Free;
    p.Free;
  end;
end;

function ParseObject(const Text: RawByteString; out Obj: TJSONObject; out Err: string): Boolean;
var
  d: TJSONData;
  ms: TMemoryStream;
begin
  Obj := nil;
  Result := False;
  ms := TMemoryStream.Create;
  try
    if Length(Text) > 0 then ms.WriteBuffer(Text[1], Length(Text));
    ms.Position := 0;
    d := GetJSON(ms, False);
  except
    on E: Exception do begin ms.Free; Err := 'the helper answered with something that is not JSON'; Exit; end;
  end;
  ms.Free;
  if not (d is TJSONObject) then begin d.Free; Err := 'the helper did not answer with a JSON object'; Exit; end;
  Obj := TJSONObject(d);
  Result := True;
end;

function DescribeHelper(const Command: string; out Info: THelperInfo; out Err: string): Boolean;
var
  outp: RawByteString;
  o: TJSONObject;
  arr: TJSONArray;
  a: TJSONObject;
  i: Integer;
begin
  Result := False;
  Info := Default(THelperInfo);
  Info.Command := Command;
  if not Exec(Command, ['describe'], '', nil, 10000, outp, Err) then Exit;
  if not ParseObject(outp, o, Err) then Exit;
  try
    if o.Get('protocol', 0) <> HelperProtocol then begin Err := 'the helper speaks another protocol version'; Exit; end;
    Info.Name := o.Get('name', '');
    if Info.Name = '' then begin Err := 'the helper has no name'; Exit; end;
    arr := o.Find('actions', jtArray) as TJSONArray;
    if arr <> nil then
      for i := 0 to arr.Count - 1 do
        if arr[i] is TJSONObject then
        begin
          a := TJSONObject(arr[i]);
          if (a.Get('id', '') = '') or (a.Get('label', '') = '') then Continue;
          SetLength(Info.Actions, Length(Info.Actions) + 1);
          with Info.Actions[High(Info.Actions)] do
          begin
            Id := a.Get('id', '');
            Caption := a.Get('label', '');
            Menu := a.Get('menu', 'Insert');
            CanEdit := a.Get('edit', False);
            Key := a.Get('key', '');
          end;
        end;
    Result := True;
  finally
    o.Free;
  end;
end;

function ParseSource(const Source: string; out Helper, Action, Data: string): Boolean;
var
  d: TJSONData;
  o: TJSONObject;
  x: TJSONData;
begin
  Result := False;
  Helper := ''; Action := ''; Data := '';
  if Source = '' then Exit;
  try
    d := GetJSON(Source);
  except
    Exit;
  end;
  try
    if not (d is TJSONObject) then Exit;
    o := TJSONObject(d);
    Helper := o.Get('helper', '');
    Action := o.Get('action', '');
    x := o.Find('data');
    if x <> nil then Data := x.AsJSON;
    Result := (Helper <> '') and (Action <> '');
  finally
    d.Free;
  end;
end;

procedure SourceRange(Doc: TRichDoc; Para: Integer; out First, Last: Integer);
var
  s: string;
begin
  First := Para;
  Last := Para;
  s := Doc.ParaSource(Para);
  if s = '' then Exit;
  while (First > 0) and (Doc.ParaSource(First - 1) = s) do Dec(First);
  while (Last < Doc.ParaCount - 1) and (Doc.ParaSource(Last + 1) = s) do Inc(Last);
end;

{ a string member, as UTF-8 (Get with a string default would go through the ANSI code page) }
function JStr(o: TJSONObject; const Name: string): UTF8String;
var
  x: TJSONData;
begin
  x := o.Find(Name);
  if (x <> nil) and (x.JSONType = jtString) then Result := x.AsString else Result := '';
end;

{ the run of a reply: text, and optionally a character style and bold, italic, underline, strike }
procedure AddReplyRun(Doc: TRichDoc; var P: TPara; r: TJSONObject);
var
  t: UTF8String;
  f: TRunFormat;
  idx, k: Integer;
  fl: TFontFlag;
  names: array[TFontFlag] of string = ('bold', 'italic', 'underline', 'strike', 'superscript', 'subscript');
  run: TRun;
begin
  t := JStr(r, 'text');
  if t = '' then Exit;
  f := EmptyFormat;
  for k := 1 to Length(t) do
    if t[k] in [#10, #13] then t[k] := ' ';
  if (r.Get('style', '') <> '') and Doc.FindStyle(r.Get('style', ''), idx) and (Doc.StyleAt(idx).Kind = skCharacter) then
    f.Style := Doc.StyleAt(idx).Name;
  for fl := Low(TFontFlag) to High(TFontFlag) do
    if r.Find(names[fl]) <> nil then f.Props := OverlayChar(f.Props, PropsFlag(fl, r.Get(names[fl], False)), []);
  run.Text := UTF8Decode(t);
  run.Fmt := f;
  if (Length(P.Runs) > 0) and FormatEqual(P.Runs[High(P.Runs)].Fmt, f) then
    P.Runs[High(P.Runs)].Text := P.Runs[High(P.Runs)].Text + run.Text
  else
  begin
    SetLength(P.Runs, Length(P.Runs) + 1);
    P.Runs[High(P.Runs)] := run;
  end;
end;

function RunHelper(Doc: TRichDoc; const Info: THelperInfo; const ActionId, Mode, Selection, Source: string;
  Wait: TWaitProc; out Res: THelperResult): Boolean;
var
  req, o, po, ro, src: TJSONObject;
  styles, ps, cs: TJSONArray;
  arr, runs: TJSONArray;
  d: TJSONData;
  i, j, idx: Integer;
  outp, stored: RawByteString;
  err, h, a, data: string;
  P: TPara;
begin
  Result := False;
  Res := Default(THelperResult);
  { the sample styles (Bible Quote, Bible Reference, Dictionary Entry...) are there for helpers to use }
  Doc.EnsureSampleStyles;
  req := TJSONObject.Create;
  try
    req.Add('protocol', HelperProtocol);
    req.Add('action', ActionId);
    req.Add('mode', Mode);
    req.Add('selection', Selection);
    if (Mode = 'edit') and ParseSource(Source, h, a, data) and (data <> '') then req.Add('data', GetJSON(data));
    ps := TJSONArray.Create;
    cs := TJSONArray.Create;
    for i := 0 to Doc.StyleCount - 1 do
      if Doc.StyleAt(i).Kind = skParagraph then ps.Add(Doc.StyleAt(i).Name) else cs.Add(Doc.StyleAt(i).Name);
    styles := TJSONArray.Create;
    req.Add('paragraphStyles', ps);
    req.Add('characterStyles', cs);
    styles.Free;
    if not Exec(Info.Command, ['run', ActionId], RawByteString(req.AsJSON), Wait, 600000, outp, err) then
    begin
      Res.Error := err;
      Exit;
    end;
  finally
    req.Free;
  end;
  if not ParseObject(outp, o, err) then begin Res.Error := err; Exit; end;
  try
    if o.Get('cancelled', False) then begin Res.Cancelled := True; Exit(True); end;
    if not o.Get('ok', False) then
    begin
      Res.Error := o.Get('error', 'the helper reported a failure');
      Exit;
    end;
    Res.Notice := o.Get('notice', '');
    { what mkwrite keeps on each paragraph: who made it, with which action, and the helper's own data }
    src := TJSONObject.Create;
    try
      src.Add('helper', Info.Name);
      src.Add('action', ActionId);
      d := o.Find('data');
      if d <> nil then src.Add('data', d.Clone);
      stored := RawByteString(src.AsJSON);
    finally
      src.Free;
    end;
    arr := o.Find('paragraphs', jtArray) as TJSONArray;
    if (arr = nil) or (arr.Count = 0) then begin Res.Error := 'the helper gave no text'; Exit; end;
    for i := 0 to arr.Count - 1 do
    begin
      if not (arr[i] is TJSONObject) then Continue;
      po := TJSONObject(arr[i]);
      P := Default(TPara);
      P.StyleName := 'Normal';
      if (po.Get('style', '') <> '') and Doc.FindStyle(po.Get('style', ''), idx) and (Doc.StyleAt(idx).Kind = skParagraph) then
        P.StyleName := Doc.StyleAt(idx).Name;
      runs := po.Find('runs', jtArray) as TJSONArray;
      if runs <> nil then
        for j := 0 to runs.Count - 1 do
          if runs[j] is TJSONObject then
          begin
            ro := TJSONObject(runs[j]);
            AddReplyRun(Doc, P, ro);
          end;
      if (Length(P.Runs) = 0) and (JStr(po, 'text') <> '') then
      begin
        SetLength(P.Runs, 1);
        P.Runs[0].Text := UTF8Decode(JStr(po, 'text'));
        P.Runs[0].Fmt := EmptyFormat;
      end;
      P.Source := stored;
      SetLength(Res.Paras, Length(Res.Paras) + 1);
      Res.Paras[High(Res.Paras)] := P;
    end;
    Doc.ArrangeParts(Res.Paras);
    Res.Ok := Length(Res.Paras) > 0;
    if not Res.Ok then Res.Error := 'the helper gave no text';
    Result := Res.Ok;
  finally
    o.Free;
  end;
end;

end.
