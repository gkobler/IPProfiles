program IPProfiles;

uses
  Winapi.Windows,
  Winapi.ShellAPI,
  System.SysUtils,
  Vcl.Forms,
  uProfiles in 'uProfiles.pas',
  uNetConfig in 'uNetConfig.pas',
  uMain in 'uMain.pas';

{$R *.res}

function RelaunchElevated: Boolean;
var
  Params: string;
  I: Integer;
begin
  Params := '/noelevate';
  for I := 1 to ParamCount do
    Params := Params + ' "' + ParamStr(I) + '"';
  Result := ShellExecute(0, 'runas', PChar(ParamStr(0)), PChar(Params), nil,
    SW_SHOWNORMAL) > 32;
end;

begin
  // ohne Adminrechte: einmal mit UAC neu starten; bei "Nein" läuft das Programm
  // im Nur-Lesen-Modus weiter
  if not IsElevated and not FindCmdLineSwitch('noelevate', ['/', '-'], True) then
    if RelaunchElevated then
      Exit;

  ReportMemoryLeaksOnShutdown := DebugHook <> 0;
  Application.Initialize;
  Application.MainFormOnTaskbar := True;
  Application.Title := 'IP-Profile';
  Application.CreateForm(TMainForm, MainForm);
  Application.Run;
end.
