unit uSys;
{$mode objfpc}{$H+}
{ The few operating system calls the editor core makes, in one place.  The file and process calls are mkrtl's (MKFile,
  MKPlat: the same on Linux and Windows, share-delete opens, replacing renames); running a shell command is MKRun's. }

interface

uses SysUtils;

{ open for reading without taking any lock (other programs may still use the file); THandle(-1) on failure }
function SysOpenRead(const Path: string): THandle;
{ create (or empty) a file; Mode is the Unix permission, rw opens it for reading too }
function SysCreate(const Path: string; Mode: Integer; RW: Boolean): THandle;
procedure SysFsync(H: THandle);
{ rename, replacing an existing Dest; False on failure }
function SysRename(const Src, Dest: string): Boolean;
{ give Dest the permissions of Like (Unix; Windows has none to copy) }
procedure SysCopyMode(const Like, Dest: string);
{ where a symbolic link points, '' if Path is not a link }
function SysReadLink(const Path: string): string;
{ run a command line through the shell and wait; its exit status }
function SysRun(const Cmd: string): Integer;
function SysProcessID: Integer;
function SysDirWritable(const Dir: string): Boolean;
function SysTempDirDefault: string;

implementation

uses MKFile, MKPlat, MKRun{$IFDEF UNIX}, BaseUnix, Unix{$ENDIF};

function ToHandle(Fd: LongInt): THandle;
begin
  if Fd < 0 then Result := THandle(-1) else Result := THandle(Fd);
end;

function SysOpenRead(const Path: string): THandle;
begin
  Result := ToHandle(mfFpOpen(Path, mfO_RDONLY));
end;

function SysCreate(const Path: string; Mode: Integer; RW: Boolean): THandle;
var
  Fl: LongInt;
begin
  Fl := mfO_CREAT or mfO_TRUNC;
  if RW then Fl := Fl or mfO_RDWR else Fl := Fl or mfO_WRONLY;
  Result := ToHandle(mfFpOpen(Path, Fl, Mode));
end;

procedure SysFsync(H: THandle);
begin
  MKFlushHandle(H);
end;

function SysRename(const Src, Dest: string): Boolean;
begin
  Result := mfFpRename(Src, Dest) = 0;
end;

procedure SysCopyMode(const Like, Dest: string);
{$IFDEF UNIX}
var
  St: Stat;
begin
  if mfFpStat(Like, St) = 0 then mfFpChmod(Dest, St.st_mode and &7777);
end;
{$ELSE}
begin
end;
{$ENDIF}

function SysReadLink(const Path: string): string;
begin
  Result := mfFpReadLink(Path);
end;

function SysRun(const Cmd: string): Integer;
begin
  Result := runShell(Cmd, 0);
end;

function SysProcessID: Integer;
begin
  Result := Integer(MKProcessID);
end;

function SysDirWritable(const Dir: string): Boolean;
begin
  Result := mfFpAccess(Dir, mfW_OK) = 0;
end;

function SysTempDirDefault: string;
begin
  Result := ExcludeTrailingPathDelimiter(MKTempDir);
end;

end.
