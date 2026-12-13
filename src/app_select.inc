{ ===================================================================== selections, clipboard, keymaps }
{ Used by every front end; the GUI needs most of it (mouse, shift selection, the system clipboard). }

procedure UpdateConfigLine(const key, value: string);
var
  fn, line: string;
  sl: TStringList;
  i, p: Integer;
  done: Boolean;
begin
  fn := ConfigDir + 'mkedit.cfg';
  sl := TStringList.Create;
  try
    try
      ForceDirectories(ConfigDir);
      if FileExists(fn) then sl.LoadFromFile(fn);
      line := key + ' = ' + value;
      done := False;
      for i := 0 to sl.Count - 1 do begin
        p := Pos('=', sl[i]);
        if (p > 0) and (LowerCase(Trim(Copy(sl[i], 1, p - 1))) = LowerCase(key)) then begin
          sl[i] := line; done := True; Break;
        end;
      end;
      if not done then sl.Add(line);
      sl.SaveToFile(fn);
    except
    end;
  finally
    sl.Free;
  end;
end;

{ "key C-k a = DropAnchor": kn is the key (or two keys), v the command, none, or MacroBegin ... }
procedure TApp.ApplyKeyLine(const kn, v: string);
var
  cmd: TCmd;
  j: Integer;
begin
  cmd := CmdByName(v);
  j := bindMap.IndexOf(kn);
  if SameText(Copy(v, 1, 10), 'MacroBegin') then
    cfgMacros.Add(kn + #9 + Copy(v, 11, MaxInt))
  else if SameText(v, 'none') then begin
    if j >= 0 then bindMap.Delete(j);
  end else if cmd <> cmNone then begin
    if j >= 0 then bindMap.Delete(j);
    bindMap.AddObject(kn, TObject(PtrInt(Ord(cmd))));
  end;
end;

{ A block of "key X = Command" lines (a keymap overlay) }
procedure TApp.ApplyBindings(const text: string);
var
  sl: TStringList;
  i, p: Integer;
  line: string;
begin
  sl := TStringList.Create;
  try
    sl.Text := text;
    for i := 0 to sl.Count - 1 do begin
      line := Trim(sl[i]);
      if (line = '') or (line[1] = '#') then Continue;
      p := Pos('=', line);
      if (p > 5) and (LowerCase(Copy(line, 1, 4)) = 'key ') then
        ApplyKeyLine(Trim(Copy(line, 5, p - 5)), Trim(Copy(line, p + 1, MaxInt)));
    end;
  finally
    sl.Free;
  end;
end;

function TApp.KeepEmptyWindow: Boolean;
begin
  Result := False;
end;

{ Typing over a selection (made with shift + movement keys or the mouse) deletes it first. }
function TApp.DeleteSelection: Boolean;
var
  l1, l2: Int64;
  c1, c2: Integer;
begin
  Result := False;
  if not (selByKey and BlockRange(l1, c1, l2, c2) and (bDoc = CD)) then Exit;
  if bKind = bkColumn then Exit;
  RemoveBlock(CD, bKind, l1, c1, l2, c2);
  CW.line := l1;
  if bKind = bkLine then CW.col := 0 else CW.col := c1;
  ClearBlock;
  selByKey := False;
  GoLine(CW.line);
  Result := True;
end;

procedure TApp.DoSelectAll;
var
  last: Int64;
begin
  ClearBlock;
  SetBlockDoc(CD);
  last := CD.Seek(High(Int32));
  bKind := bkStream; bIncl := False; bFollow := False; bHalf := 0;
  bSL := 0; bSC := 0; bEL := last; bEC := LineWidth(CD.Get(last), TabStop);
  selByKey := True;
  GoLine(CW.line);
end;

procedure TApp.MousePress(wi: Integer; ln: Int64; col: Integer; extend: Boolean);
begin
  if (wi >= 0) and (wi < nwins) then cur := wi;
  if extend then begin
    if not (selByKey and (bKind <> bkNone) and (bDoc = CD)) then begin
      mAnchorL := CW.line; mAnchorC := CW.col;
    end;
  end else begin
    ClearBlock;
    selByKey := False;
    mAnchorL := ln; mAnchorC := col;
  end;
  GoLine(ln);
  CW.col := col;
  if extend then MouseDrag(ln, col, False);
end;

procedure TApp.MouseDrag(ln: Int64; col: Integer; columnMode: Boolean);
begin
  GoLine(ln);
  CW.col := col;
  if (CW.line = mAnchorL) and (CW.col = mAnchorC) then begin
    ClearBlock;
    selByKey := False;
    Exit;
  end;
  ClearBlock;
  SetBlockDoc(CD);
  if columnMode then begin bKind := bkColumn; bIncl := True; end
  else begin bKind := bkStream; bIncl := False; end;
  bFollow := False; bHalf := 0;
  bSL := mAnchorL; bSC := mAnchorC; bEL := CW.line; bEC := CW.col;
  selByKey := True;
end;

procedure TApp.MouseWord(ln: Int64; col: Integer);
var
  s: string;
  idx, pad, a, b: Integer;
begin
  GoLine(ln);
  s := CD.Get(ln);
  idx := IdxOfCol(s, col, TabStop, pad);
  if (pad > 0) or (idx > Length(s)) then Exit;
  a := idx;
  b := idx;
  if IsWordCh(s[idx]) then begin
    while (a > 1) and IsWordCh(s[a - 1]) do Dec(a);
    while (b <= Length(s)) and IsWordCh(s[b]) do Inc(b);
  end else b := CharNext(s, idx);
  ClearBlock;
  SetBlockDoc(CD);
  bKind := bkStream; bIncl := False; bFollow := False; bHalf := 0;
  bSL := ln; bSC := ColOfIdx(s, a, TabStop); bEL := ln; bEC := ColOfIdx(s, b, TabStop);
  CW.col := bEC;
  selByKey := True;
  mAnchorL := ln; mAnchorC := bSC;
end;

procedure TApp.MouseLine(ln: Int64);
begin
  GoLine(ln);
  ClearBlock;
  SetBlockDoc(CD);
  bKind := bkLine; bIncl := False; bFollow := False; bHalf := 0;
  bSL := CW.line; bSC := 0; bEL := CW.line; bEC := 0;
  selByKey := True;
  mAnchorL := CW.line; mAnchorC := 0;
end;

{ The scrap buffer as text for the system clipboard: line blocks end with a newline. }
function TApp.ScrapText(sc: TScrap): string;
var
  i: Integer;
begin
  Result := '';
  for i := 0 to sc.lines.Count - 1 do begin
    if i > 0 then Result := Result + #10;
    Result := Result + sc.lines[i];
  end;
  if (sc.kind = bkLine) and (sc.lines.Count > 0) then Result := Result + #10;
end;

{ Insert text from outside (the system clipboard) at the cursor. }
procedure TApp.PasteText(const t: string);
var
  sc: TScrap;
  p, q: Integer;
  ln: string;
begin
  sc := TScrap.Create;
  try
    sc.kind := bkStream;
    p := 1;
    while p <= Length(t) + 1 do begin
      q := p;
      while (q <= Length(t)) and (t[q] <> #10) do Inc(q);
      ln := Copy(t, p, q - p);
      if (ln <> '') and (ln[Length(ln)] = #13) then SetLength(ln, Length(ln) - 1);
      if Info(CD).expand then ln := ExpandTabs(ln, TabStop);
      sc.lines.Add(ln);
      p := q + 1;
    end;
    PasteScrap(sc, False);
  finally
    sc.Free;
  end;
end;

{ Start again from the default keys and read the config file's key lines (after a keymap change). }
procedure TApp.ReloadBindings;
var
  sl: TStringList;
  i: Integer;
begin
  bindMap.Clear;
  sl := TStringList.Create;
  try
    DefaultBindings(sl);
    for i := 0 to sl.Count - 1 do bindMap.AddObject(sl[i], sl.Objects[i]);
  finally
    sl.Free;
  end;
  for i := 0 to macros.Count - 1 do TMacro(macros.Objects[i]).Free;
  macros.Clear;
  for i := 0 to cfgMacros.Count - 1 do cfgMacros.Objects[i].Free;
  cfgMacros.Clear;
  LoadConfig;
end;
