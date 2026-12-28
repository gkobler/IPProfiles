unit uNetConfig;

{ Netzwerkkonfiguration auslesen (IP-Helper-API, WMI, Registry) und setzen (PowerShell NetTCPIP) }

interface

uses
  Winapi.Windows, System.SysUtils, System.Classes, System.Win.Registry,
  System.Variants, Winapi.ActiveX, System.Win.ComObj, uProfiles;

type
  TAdapterInfo = record
    Name: string;           // Verbindungsname (NetConnectionID), z.B. "Ethernet"
    Description: string;    // z.B. "Realtek PCIe 2.5GbE Family Controller"
    MAC: string;
    Index: Integer;
    InterfaceIndex: Integer;
    Status: Integer;        // NetConnectionStatus
    IfType: Cardinal;       // 6 = Ethernet, 71 = WLAN
    PnPInstanceId: string;  // Geräte-ID (gleich bei Zusatzschnittstellen)
    Secondary: Boolean;     // Zusatzschnittstelle derselben Karte
    SettingID: string;      // GUID
    IPEnabled: Boolean;
    DhcpEnabled: Boolean;
    DNSDhcp: Boolean;
    IPs: TArray<TIPEntry>;
    Gateways: TArray<TGatewayEntry>;
    DNS: TArray<string>;
    function StatusText: string;
    function DisplayText: string;
  end;

  TLogProc = reference to procedure(const Msg: string);

{ Lesen }
function GetAdapters: TArray<TAdapterInfo>;
function FindAdapter(const Adapters: TArray<TAdapterInfo>; const Name: string;
  out Info: TAdapterInfo): Boolean;
function AdapterInfoToText(const A: TAdapterInfo): string;
procedure AdapterInfoToProfile(const A: TAdapterInfo; P: TNetProfile);

{ Prüfen }
function TryParseIPv4(const S: string; out Value: Cardinal): Boolean;
function IsValidIPv4(const S: string): Boolean;
function IsValidMask(const S: string): Boolean;
function NormalizeMask(const S: string): string;   // "16" / "/16" -> "255.255.0.0"
function ValidateProfile(P: TNetProfile; out Error: string): Boolean;

{ Setzen }
function BuildApplyScript(P: TNetProfile): TStringList;   // PowerShell-Skript, Aufrufer gibt frei
function ApplyProfile(P: TNetProfile; const Log: TLogProc): Boolean;
function RunCommand(const CmdLine: string; out Output: string): Cardinal;

{ Rechte }
function IsElevated: Boolean;

implementation

uses
  System.IOUtils, System.Generics.Collections, System.Generics.Defaults;

const
  wbemFlagForwardOnly = $00000020;

{ ---------- Hilfsfunktionen ---------- }

function IsElevated: Boolean;
var
  Token: THandle;
  Elevation: DWORD;
  RetLen: DWORD;
begin
  Result := False;
  if OpenProcessToken(GetCurrentProcess, TOKEN_QUERY, Token) then
  try
    // 20 = TokenElevation
    if GetTokenInformation(Token, TTokenInformationClass(20), @Elevation,
      SizeOf(Elevation), RetLen) then
      Result := Elevation <> 0;
  finally
    CloseHandle(Token);
  end;
end;

function VarToStrArray(const V: OleVariant): TArray<string>;
var
  I, Lo, Hi: Integer;
begin
  Result := nil;
  if VarIsNull(V) or VarIsEmpty(V) or not VarIsArray(V) then
    Exit;
  Lo := VarArrayLowBound(V, 1);
  Hi := VarArrayHighBound(V, 1);
  SetLength(Result, Hi - Lo + 1);
  for I := Lo to Hi do
    Result[I - Lo] := VarToStr(V[I]);
end;

function VarStr(const V: OleVariant): string;
begin
  if VarIsNull(V) or VarIsEmpty(V) then
    Result := ''
  else
    Result := VarToStr(V);
end;

function VarToIntDef(const V: OleVariant; Default: Integer): Integer;
begin
  if VarIsNull(V) or VarIsEmpty(V) then
    Result := Default
  else
    Result := StrToIntDef(VarToStr(V), Default);
end;

function VarToBoolDef(const V: OleVariant): Boolean;
begin
  if VarIsNull(V) or VarIsEmpty(V) then
    Result := False
  else
    Result := Boolean(V);
end;

function IsIPv4Text(const S: string): Boolean;
begin
  Result := (Pos(':', S) = 0) and (Pos('.', S) > 0);
end;

{ ---------- IP-Prüfung ---------- }

function TryParseIPv4(const S: string; out Value: Cardinal): Boolean;
var
  Parts: TArray<string>;
  I, N: Integer;
begin
  Result := False;
  Value := 0;
  Parts := Trim(S).Split(['.']);
  if Length(Parts) <> 4 then
    Exit;
  for I := 0 to 3 do
  begin
    if (Parts[I] = '') or (Length(Parts[I]) > 3) then
      Exit;
    if not TryStrToInt(Parts[I], N) then
      Exit;
    if (N < 0) or (N > 255) then
      Exit;
    Value := (Value shl 8) or Cardinal(N);
  end;
  Result := True;
end;

function IsValidIPv4(const S: string): Boolean;
var
  V: Cardinal;
begin
  Result := TryParseIPv4(S, V);
end;

function IsValidMask(const S: string): Boolean;
var
  V, Inv: Cardinal;
begin
  Result := TryParseIPv4(S, V) and (V <> 0);
  if Result then
  begin
    // Maske muss zusammenhängende 1-Bits haben: (~V + 1) ist Zweierpotenz
    Inv := not V;
    Result := (Inv and (Inv + 1)) = 0;
  end;
end;

function NormalizeMask(const S: string): string;
var
  T: string;
  Prefix: Integer;
  V: Cardinal;
begin
  T := Trim(S);
  if T.StartsWith('/') then
    Delete(T, 1, 1);
  if TryStrToInt(T, Prefix) and (Prefix >= 1) and (Prefix <= 32) then
  begin
    if Prefix = 32 then
      V := $FFFFFFFF
    else
      V := not (Cardinal($FFFFFFFF) shr Prefix);
    Result := Format('%d.%d.%d.%d',
      [(V shr 24) and $FF, (V shr 16) and $FF, (V shr 8) and $FF, V and $FF]);
  end
  else
    Result := T;
end;

function ValidateProfile(P: TNetProfile; out Error: string): Boolean;
var
  I: Integer;
begin
  Error := '';
  if Trim(P.Adapter) = '' then
    Error := 'Kein Netzwerkadapter gewählt.'
  else if not P.SetIP and not P.SetDNS then
    Error := 'Weder IP noch DNS ist zum Setzen markiert.';

  if (Error = '') and P.SetIP and not P.IPDhcp then
  begin
    if Length(P.IPs) = 0 then
      Error := 'Mindestens eine IP-Adresse ist nötig (oder DHCP wählen).';
    for I := 0 to High(P.IPs) do
      if Error = '' then
      begin
        if not IsValidIPv4(P.IPs[I].IP) then
          Error := Format('Ungültige IP-Adresse: "%s"', [P.IPs[I].IP])
        else if not IsValidMask(P.IPs[I].Mask) then
          Error := Format('Ungültige Subnetzmaske bei %s: "%s"', [P.IPs[I].IP, P.IPs[I].Mask]);
      end;
    for I := 0 to High(P.Gateways) do
      if (Error = '') and not IsValidIPv4(P.Gateways[I].Address) then
        Error := Format('Ungültiges Gateway: "%s"', [P.Gateways[I].Address]);
  end;

  if (Error = '') and P.SetDNS and not P.DNSDhcp then
    for I := 0 to High(P.DNS) do
      if (Error = '') and not IsValidIPv4(P.DNS[I]) then
        Error := Format('Ungültiger DNS-Server: "%s"', [P.DNS[I]]);

  Result := Error = '';
end;

{ ---------- TAdapterInfo ---------- }

function TAdapterInfo.StatusText: string;
begin
  case Status of
    0: Result := 'getrennt';
    1: Result := 'verbindet';
    2: Result := 'verbunden';
    3: Result := 'trennt';
    4: Result := 'Hardware fehlt';
    5: Result := 'deaktiviert';
    6: Result := 'Hardwarefehler';
    7: Result := 'Kabel getrennt';
    8: Result := 'Authentifizierung';
    9: Result := 'Authentifiziert';
    10: Result := 'Auth. fehlgeschlagen';
    11: Result := 'ungültige Adresse';
    12: Result := 'Anmeldeinformationen nötig';
  else
    Result := 'Status ' + IntToStr(Status);
  end;
end;

function TAdapterInfo.DisplayText: string;
begin
  // z.B. "WLAN  [WLAN] – verbunden, 192.168.0.146  (Intel Wi-Fi 6E AX211)"
  Result := Name;
  if IfType = 71 then
    Result := Result + '  [WLAN]';
  Result := Result + ' – ' + StatusText;
  if Secondary then
    Result := Result + '  [Zusatzschnittstelle]';
  if Length(IPs) > 0 then
    Result := Result + ', ' + IPs[0].IP;
  if Description <> '' then
    Result := Result + '  (' + Description + ')';
end;

{ ---------- Lesen ---------- }

function ReadDNSIsDhcp(const SettingID: string): Boolean;
var
  Reg: TRegistry;
  NameServer: string;
begin
  // Statische DNS-Server stehen in "NameServer"; leer => DNS kommt per DHCP
  Result := True;
  if SettingID = '' then
    Exit;
  Reg := TRegistry.Create(KEY_READ or KEY_WOW64_64KEY);
  try
    Reg.RootKey := HKEY_LOCAL_MACHINE;
    if Reg.OpenKeyReadOnly('SYSTEM\CurrentControlSet\Services\Tcpip\Parameters\Interfaces\' + SettingID) then
    begin
      if Reg.ValueExists('NameServer') then
        NameServer := Reg.ReadString('NameServer')
      else
        NameServer := '';
      Result := Trim(NameServer) = '';
    end;
  finally
    Reg.Free;
  end;
end;

function ReadPnPInstanceId(const SettingID: string): string;
var
  Reg: TRegistry;
begin
  Result := '';
  if SettingID = '' then
    Exit;
  Reg := TRegistry.Create(KEY_READ or KEY_WOW64_64KEY);
  try
    Reg.RootKey := HKEY_LOCAL_MACHINE;
    if Reg.OpenKeyReadOnly('SYSTEM\CurrentControlSet\Control\Network\' +
      '{4D36E972-E325-11CE-BFC1-08002BE10318}\' + SettingID + '\Connection') then
      if Reg.ValueExists('PnPInstanceId') then
        Result := Reg.ReadString('PnPInstanceId');
  finally
    Reg.Free;
  end;
end;

procedure MarkSecondaryInterfaces(var Adapters: TArray<TAdapterInfo>);
var
  I, J, Primary: Integer;

  function Better(A, B: Integer): Boolean;   // ist A eher Haupt-Schnittstelle als B?
  begin
    if (Adapters[A].Status = 2) <> (Adapters[B].Status = 2) then
      Exit(Adapters[A].Status = 2);
    if Length(Adapters[A].Name) <> Length(Adapters[B].Name) then
      Exit(Length(Adapters[A].Name) < Length(Adapters[B].Name));
    Result := CompareText(Adapters[A].Name, Adapters[B].Name) < 0;
  end;

begin
  for I := 0 to High(Adapters) do
    Adapters[I].PnPInstanceId := ReadPnPInstanceId(Adapters[I].SettingID);
  for I := 0 to High(Adapters) do
  begin
    if (Adapters[I].PnPInstanceId = '') or Adapters[I].Secondary then
      Continue;
    // Haupt-Schnittstelle der Gruppe suchen
    Primary := I;
    for J := 0 to High(Adapters) do
      if (J <> Primary) and SameText(Adapters[J].PnPInstanceId, Adapters[I].PnPInstanceId) and
         Better(J, Primary) then
        Primary := J;
    for J := 0 to High(Adapters) do
      if (J <> Primary) and SameText(Adapters[J].PnPInstanceId, Adapters[I].PnPInstanceId) then
        Adapters[J].Secondary := True;
  end;
end;

function WmiQuery(const Service: OleVariant; const WQL: string): IEnumVARIANT;
var
  ObjSet: OleVariant;
begin
  ObjSet := Service.ExecQuery(WQL, 'WQL', wbemFlagForwardOnly);
  Result := IUnknown(ObjSet._NewEnum) as IEnumVARIANT;
end;

{ ---- IP Helper API (GetAdaptersAddresses) ---- }

{$ALIGN 8}
type
  TSockAddrIn4 = record
    Family: Word;
    Port: Word;
    Addr: array[0..3] of Byte;
    Zero: array[0..7] of Byte;
  end;
  PSockAddrIn4 = ^TSockAddrIn4;

  TSocketAddress = record
    lpSockaddr: Pointer;
    iSockaddrLength: Integer;
  end;

  PIpAdapterUnicast = ^TIpAdapterUnicast;
  TIpAdapterUnicast = record
    Length: ULONG;
    Flags: DWORD;
    Next: PIpAdapterUnicast;
    Address: TSocketAddress;
    PrefixOrigin: Integer;
    SuffixOrigin: Integer;
    DadState: Integer;
    ValidLifetime: ULONG;
    PreferredLifetime: ULONG;
    LeaseLifetime: ULONG;
    OnLinkPrefixLength: Byte;
  end;

  // gleiche Struktur für DNS-Server und Gateways
  PIpAdapterAddr = ^TIpAdapterAddr;
  TIpAdapterAddr = record
    Length: ULONG;
    Reserved: DWORD;
    Next: PIpAdapterAddr;
    Address: TSocketAddress;
  end;

  PIpAdapterAddresses = ^TIpAdapterAddresses;
  TIpAdapterAddresses = record
    Length: ULONG;
    IfIndex: DWORD;
    Next: PIpAdapterAddresses;
    AdapterName: PAnsiChar;
    FirstUnicastAddress: PIpAdapterUnicast;
    FirstAnycastAddress: Pointer;
    FirstMulticastAddress: Pointer;
    FirstDnsServerAddress: PIpAdapterAddr;
    DnsSuffix: PWideChar;
    Description: PWideChar;
    FriendlyName: PWideChar;
    PhysicalAddress: array[0..7] of Byte;
    PhysicalAddressLength: ULONG;
    Flags: ULONG;
    Mtu: ULONG;
    IfType: ULONG;
    OperStatus: Integer;
    Ipv6IfIndex: DWORD;
    ZoneIndices: array[0..15] of ULONG;
    FirstPrefix: Pointer;
    TransmitLinkSpeed: UInt64;
    ReceiveLinkSpeed: UInt64;
    FirstWinsServerAddress: Pointer;
    FirstGatewayAddress: PIpAdapterAddr;
    // weitere Felder werden nicht benötigt
  end;
{$ALIGN ON}

const
  AF_INET_ = 2;
  GAA_FLAG_SKIP_ANYCAST = $0002;
  GAA_FLAG_SKIP_MULTICAST = $0004;
  GAA_FLAG_INCLUDE_GATEWAYS = $0080;
  IP_ADAPTER_DHCP_ENABLED = $0004;
  IF_TYPE_SOFTWARE_LOOPBACK = 24;
  IF_TYPE_TUNNEL = 131;

function GetAdaptersAddresses(Family, Flags: ULONG; Reserved: Pointer;
  AdapterAddresses: PIpAdapterAddresses; var SizePointer: ULONG): ULONG; stdcall;
  external 'iphlpapi.dll' name 'GetAdaptersAddresses';

function SockAddrToIPv4(const SA: TSocketAddress; out IP: string): Boolean;
var
  P: PSockAddrIn4;
begin
  Result := False;
  P := PSockAddrIn4(SA.lpSockaddr);
  if (P = nil) or (P^.Family <> AF_INET_) then
    Exit;
  IP := Format('%d.%d.%d.%d', [P^.Addr[0], P^.Addr[1], P^.Addr[2], P^.Addr[3]]);
  Result := True;
end;

function OperToStatus(Oper: Integer): Integer;
begin
  // IF_OPER_STATUS -> NetConnectionStatus-Werte (für StatusText)
  case Oper of
    1: Result := 2;      // Up -> verbunden
    2, 7: Result := 7;   // Down / LowerLayerDown -> getrennt
    6: Result := 4;      // NotPresent
  else
    Result := 0;
  end;
end;

function GetAdaptersAPI: TArray<TAdapterInfo>;
var
  Buf: TBytes;
  Size, Ret: ULONG;
  P: PIpAdapterAddresses;
  U: PIpAdapterUnicast;
  G: PIpAdapterAddr;
  A: TAdapterInfo;
  IP: string;
  I, N, Tries: Integer;
begin
  Result := nil;
  Size := 32 * 1024;
  Tries := 0;
  repeat
    SetLength(Buf, Size);
    Ret := GetAdaptersAddresses(AF_INET_,
      GAA_FLAG_SKIP_ANYCAST or GAA_FLAG_SKIP_MULTICAST or GAA_FLAG_INCLUDE_GATEWAYS,
      nil, PIpAdapterAddresses(@Buf[0]), Size);
    Inc(Tries);
  until (Ret <> ERROR_BUFFER_OVERFLOW) or (Tries > 3);
  if Ret = ERROR_NO_DATA then
    Exit;
  if Ret <> NO_ERROR then
    RaiseLastOSError(Ret);

  P := PIpAdapterAddresses(@Buf[0]);
  while P <> nil do
  begin
    if (P^.IfType <> IF_TYPE_SOFTWARE_LOOPBACK) and (P^.IfType <> IF_TYPE_TUNNEL) then
    begin
      A := Default(TAdapterInfo);
      A.Name := P^.FriendlyName;
      A.Description := P^.Description;
      A.SettingID := string(AnsiString(P^.AdapterName));
      A.InterfaceIndex := P^.IfIndex;
      A.Index := -1;
      A.IfType := P^.IfType;
      A.Status := OperToStatus(P^.OperStatus);
      A.DhcpEnabled := (P^.Flags and IP_ADAPTER_DHCP_ENABLED) <> 0;
      A.IPEnabled := True;
      for I := 0 to Integer(P^.PhysicalAddressLength) - 1 do
      begin
        if I > 0 then
          A.MAC := A.MAC + ':';
        A.MAC := A.MAC + IntToHex(P^.PhysicalAddress[I], 2);
      end;

      U := P^.FirstUnicastAddress;
      while U <> nil do
      begin
        if SockAddrToIPv4(U^.Address, IP) then
        begin
          N := Length(A.IPs);
          SetLength(A.IPs, N + 1);
          A.IPs[N].IP := IP;
          A.IPs[N].Mask := NormalizeMask(IntToStr(U^.OnLinkPrefixLength));
        end;
        U := U^.Next;
      end;

      G := P^.FirstGatewayAddress;
      while G <> nil do
      begin
        if SockAddrToIPv4(G^.Address, IP) then
        begin
          N := Length(A.Gateways);
          SetLength(A.Gateways, N + 1);
          A.Gateways[N].Address := IP;
          A.Gateways[N].Metric := 0;
        end;
        G := G^.Next;
      end;

      G := P^.FirstDnsServerAddress;
      while G <> nil do
      begin
        if SockAddrToIPv4(G^.Address, IP) then
          A.DNS := A.DNS + [IP];
        G := G^.Next;
      end;

      A.DNSDhcp := ReadDNSIsDhcp(A.SettingID);
      Result := Result + [A];
    end;
    P := P^.Next;
  end;
end;

function GetAdapters: TArray<TAdapterInfo>;
var
  Locator, Service, Obj: OleVariant;
  Enum: IEnumVARIANT;
  Fetched: Cardinal;
  A, Dummy: TAdapterInfo;
  I: Integer;
begin
  // 1) alle aktiven Adapter (inkl. WLAN) über die IP-Helper-API
  Result := GetAdaptersAPI;

  // 2) per WMI ergänzen: Beschreibung/Status für vorhandene,
  //    deaktivierte Adapter (fehlen in der API) neu aufnehmen
  try
    Locator := CreateOleObject('WbemScripting.SWbemLocator');
    Service := Locator.ConnectServer('.', 'root\CIMV2', '', '');
    Enum := WmiQuery(Service,
      'SELECT Index, InterfaceIndex, NetConnectionID, Description, MACAddress, ' +
      'NetConnectionStatus, GUID, AdapterTypeID FROM Win32_NetworkAdapter ' +
      'WHERE NetConnectionID IS NOT NULL');
    while Enum.Next(1, Obj, Fetched) = S_OK do
    begin
      A := Default(TAdapterInfo);
      A.Name := VarStr(Obj.NetConnectionID);
      A.Index := VarToIntDef(Obj.Index, -1);
      A.Status := VarToIntDef(Obj.NetConnectionStatus, -1);
      if FindAdapter(Result, A.Name, Dummy) then
      begin
        for I := 0 to High(Result) do
          if SameText(Result[I].Name, A.Name) then
          begin
            Result[I].Index := A.Index;
            if A.Status >= 0 then
              Result[I].Status := A.Status;
          end;
      end
      else
      begin
        A.Description := VarStr(Obj.Description);
        A.MAC := VarStr(Obj.MACAddress);
        A.InterfaceIndex := VarToIntDef(Obj.InterfaceIndex, -1);
        A.SettingID := VarStr(Obj.GUID);
        A.DNSDhcp := ReadDNSIsDhcp(A.SettingID);
        Result := Result + [A];
      end;
      Obj := Unassigned;
    end;
  except
    // WMI ist nur Ergänzung – Fehler ignorieren
  end;

  MarkSecondaryInterfaces(Result);

  // verbundene Adapter zuerst, dann nach Name
  TArray.Sort<TAdapterInfo>(Result, TComparer<TAdapterInfo>.Construct(
    function(const L, R: TAdapterInfo): Integer
    begin
      Result := Ord(R.Status = 2) - Ord(L.Status = 2);
      if Result = 0 then
        Result := CompareText(L.Name, R.Name);
    end));
end;

function FindAdapter(const Adapters: TArray<TAdapterInfo>; const Name: string;
  out Info: TAdapterInfo): Boolean;
var
  I: Integer;
begin
  for I := 0 to High(Adapters) do
    if SameText(Adapters[I].Name, Name) then
    begin
      Info := Adapters[I];
      Exit(True);
    end;
  Info := Default(TAdapterInfo);
  Result := False;
end;

function AdapterInfoToText(const A: TAdapterInfo): string;
var
  SL: TStringList;
  I: Integer;
  S: string;
begin
  SL := TStringList.Create;
  try
    SL.Add('Adapter:      ' + A.Name);
    SL.Add('Beschreibung: ' + A.Description);
    SL.Add('MAC:          ' + A.MAC);
    SL.Add('Status:       ' + A.StatusText);
    SL.Add('IF-Index:     ' + IntToStr(A.InterfaceIndex));
    SL.Add('');
    if A.DhcpEnabled then
      SL.Add('IP-Adressen (DHCP):')
    else
      SL.Add('IP-Adressen (statisch):');
    if Length(A.IPs) = 0 then
      SL.Add('  –');
    for I := 0 to High(A.IPs) do
      SL.Add(Format('  %-16s %s', [A.IPs[I].IP, A.IPs[I].Mask]));
    SL.Add('');
    SL.Add('Gateway:');
    if Length(A.Gateways) = 0 then
      SL.Add('  –');
    for I := 0 to High(A.Gateways) do
    begin
      S := '  ' + A.Gateways[I].Address;
      if A.Gateways[I].Metric > 0 then
        S := S + '  (Metrik ' + IntToStr(A.Gateways[I].Metric) + ')';
      SL.Add(S);
    end;
    SL.Add('');
    if A.DNSDhcp then
      SL.Add('DNS-Server (DHCP):')
    else
      SL.Add('DNS-Server (statisch):');
    if Length(A.DNS) = 0 then
      SL.Add('  –');
    for I := 0 to High(A.DNS) do
      SL.Add('  ' + A.DNS[I]);
    Result := SL.Text;
  finally
    SL.Free;
  end;
end;

procedure AdapterInfoToProfile(const A: TAdapterInfo; P: TNetProfile);
begin
  P.Adapter := A.Name;
  P.IPDhcp := A.DhcpEnabled;
  P.IPs := Copy(A.IPs);
  P.Gateways := Copy(A.Gateways);
  P.DNSDhcp := A.DNSDhcp;
  P.DNS := Copy(A.DNS);
end;

{ ---------- Setzen ---------- }

function SystemExe(const RelPath: string): string;
var
  WinDir: array[0..MAX_PATH] of Char;
  Dir: string;
begin
  GetWindowsDirectory(WinDir, MAX_PATH);
  Dir := IncludeTrailingPathDelimiter(WinDir);
  // 32-Bit-Programm auf 64-Bit-Windows: echte 64-Bit-Version über "Sysnative"
  if FileExists(Dir + 'Sysnative\' + RelPath) then
    Result := Dir + 'Sysnative\' + RelPath
  else
    Result := Dir + 'System32\' + RelPath;
end;

function MaskToPrefix(const Mask: string): Integer;
var
  V: Cardinal;
begin
  Result := 0;
  if not TryParseIPv4(Mask, V) then
    Exit;
  while (V and $80000000) <> 0 do
  begin
    Inc(Result);
    V := V shl 1;
  end;
end;

function PSQ(const S: string): string;   // PowerShell-String in '...'
begin
  Result := '''' + StringReplace(S, '''', '''''', [rfReplaceAll]) + '''';
end;

function BuildApplyScript(P: TNetProfile): TStringList;
var
  L: TStringList;
  I: Integer;
  IPList, DNSList: string;

  procedure Step(const Cmd: string);
  begin
    // jeder Schritt wird protokolliert; Fehler brechen nicht ab
    L.Add('Run ' + PSQ(Cmd) + ' { ' + Cmd + ' }');
  end;

begin
  L := TStringList.Create;
  L.Add('$ErrorActionPreference = ''Stop''');
  L.Add('$ProgressPreference = ''SilentlyContinue''');
  L.Add('$fail = 0');
  L.Add('function Run([string]$text, [scriptblock]$sb) {');
  L.Add('  Write-Output ("> " + $text)');
  L.Add('  try { & $sb | Out-Null } catch { Write-Output ("  !! " + $_.Exception.Message); $script:fail = 1 }');
  L.Add('}');
  L.Add('$a = ' + PSQ(P.Adapter));
  L.Add('$q = @{ InterfaceAlias = $a; AddressFamily = ''IPv4''; ErrorAction = ''SilentlyContinue'' }');
  // gleiche IP auf anderen Schnittstellen: von inaktiven entfernen, bei aktiven melden
  L.Add('function FreeIP([string]$ip) {');
  L.Add('  $all = @(Get-NetIPAddress -IPAddress $ip -ErrorAction SilentlyContinue) +');
  L.Add('         @(Get-NetIPAddress -IPAddress $ip -PolicyStore PersistentStore -ErrorAction SilentlyContinue)');
  L.Add('  foreach ($o in ($all | ? { $_ -and $_.InterfaceAlias -ne $a })) {');
  L.Add('    $st = (Get-NetAdapter -InterfaceIndex $o.InterfaceIndex -IncludeHidden -ErrorAction SilentlyContinue).Status');
  L.Add('    if ($st -eq ''Up'') {');
  L.Add('      Write-Output ("  !! " + $ip + " ist auf dem aktiven Adapter ''" + $o.InterfaceAlias + "'' gesetzt"); $script:fail = 1');
  L.Add('    } else {');
  L.Add('      $o | Remove-NetIPAddress -Confirm:$false -ErrorAction SilentlyContinue');
  L.Add('      Write-Output ("  " + $ip + " von ''" + $o.InterfaceAlias + "'' entfernt")');
  L.Add('    }');
  L.Add('  }');
  L.Add('}');

  if P.SetIP then
  begin
    // alte Standardrouten entfernen (aktiv + dauerhaft gespeichert)
    Step('Get-NetRoute @q -DestinationPrefix ''0.0.0.0/0'' | Remove-NetRoute -Confirm:$false');
    Step('Get-NetRoute @q -DestinationPrefix ''0.0.0.0/0'' -PolicyStore PersistentStore | Remove-NetRoute -Confirm:$false');
    if P.IPDhcp then
    begin
      Step('Get-NetIPAddress @q -PrefixOrigin Manual | Remove-NetIPAddress -Confirm:$false');
      Step('Get-NetIPAddress @q -PolicyStore PersistentStore | Remove-NetIPAddress -Confirm:$false');
      Step('Set-NetIPInterface -InterfaceAlias $a -AddressFamily IPv4 -Dhcp Enabled');
    end
    else
    begin
      Step('Set-NetIPInterface -InterfaceAlias $a -AddressFamily IPv4 -Dhcp Disabled');
      Step('Get-NetIPAddress @q | Remove-NetIPAddress -Confirm:$false');
      Step('Get-NetIPAddress @q -PolicyStore PersistentStore | Remove-NetIPAddress -Confirm:$false');
      for I := 0 to High(P.IPs) do
        L.Add('FreeIP ' + PSQ(P.IPs[I].IP));   // eigene Ausgabe, nicht über Run
      for I := 0 to High(P.IPs) do
        Step(Format('New-NetIPAddress -InterfaceAlias $a -AddressFamily IPv4 -IPAddress %s -PrefixLength %d',
          [PSQ(P.IPs[I].IP), MaskToPrefix(P.IPs[I].Mask)]));
      for I := 0 to High(P.Gateways) do
        if P.Gateways[I].Metric > 0 then
          Step(Format('New-NetRoute -InterfaceAlias $a -AddressFamily IPv4 -DestinationPrefix ''0.0.0.0/0'' -NextHop %s -RouteMetric %d',
            [PSQ(P.Gateways[I].Address), P.Gateways[I].Metric]))
        else
          Step(Format('New-NetRoute -InterfaceAlias $a -AddressFamily IPv4 -DestinationPrefix ''0.0.0.0/0'' -NextHop %s',
            [PSQ(P.Gateways[I].Address)]));
    end;
  end;

  if P.SetDNS then
  begin
    if P.DNSDhcp or (Length(P.DNS) = 0) then
      Step('Set-DnsClientServerAddress -InterfaceAlias $a -ResetServerAddresses')
    else
    begin
      DNSList := '';
      for I := 0 to High(P.DNS) do
      begin
        if DNSList <> '' then
          DNSList := DNSList + ',';
        DNSList := DNSList + PSQ(P.DNS[I]);
      end;
      Step('Set-DnsClientServerAddress -InterfaceAlias $a -ServerAddresses @(' + DNSList + ')');
    end;
  end;

  // Prüfen, ob eine statische Adresse im Netz schon vergeben ist
  if P.SetIP and not P.IPDhcp and (Length(P.IPs) > 0) then
  begin
    IPList := '';
    for I := 0 to High(P.IPs) do
    begin
      if IPList <> '' then
        IPList := IPList + ',';
      IPList := IPList + PSQ(P.IPs[I].IP);
    end;
    L.Add('Start-Sleep -Seconds 2');
    L.Add('foreach ($ip in @(' + IPList + ')) {');
    L.Add('  $st = (Get-NetIPAddress @q -IPAddress $ip).AddressState');
    L.Add('  if ($st -eq ''Duplicate'') { Write-Output ("  !! " + $ip + " ist im Netz bereits vergeben (Duplikat)"); $fail = 1 }');
    L.Add('}');
  end;
  L.Add('exit $fail');
  Result := L;
end;

function RunCommand(const CmdLine: string; out Output: string): Cardinal;
var
  SA: TSecurityAttributes;
  ReadPipe, WritePipe: THandle;
  SI: TStartupInfo;
  PI: TProcessInformation;
  Buf: array[0..4095] of Byte;
  BytesRead, ExCode: DWORD;
  Data: TBytes;
  L: Integer;
  Cmd: string;
  Enc: TEncoding;
begin
  Output := '';
  SA.nLength := SizeOf(SA);
  SA.bInheritHandle := True;
  SA.lpSecurityDescriptor := nil;
  if not CreatePipe(ReadPipe, WritePipe, @SA, 0) then
    RaiseLastOSError;
  try
    SetHandleInformation(ReadPipe, HANDLE_FLAG_INHERIT, 0);

    FillChar(SI, SizeOf(SI), 0);
    SI.cb := SizeOf(SI);
    SI.dwFlags := STARTF_USESTDHANDLES or STARTF_USESHOWWINDOW;
    SI.wShowWindow := SW_HIDE;
    SI.hStdOutput := WritePipe;
    SI.hStdError := WritePipe;
    SI.hStdInput := 0;

    Cmd := CmdLine;
    UniqueString(Cmd);
    if not CreateProcess(nil, PChar(Cmd), nil, nil, True, CREATE_NO_WINDOW,
      nil, nil, SI, PI) then
      RaiseLastOSError;

    CloseHandle(WritePipe);
    WritePipe := 0;

    Data := nil;
    while ReadFile(ReadPipe, Buf, SizeOf(Buf), BytesRead, nil) and (BytesRead > 0) do
    begin
      L := Length(Data);
      SetLength(Data, L + Integer(BytesRead));
      Move(Buf[0], Data[L], BytesRead);
    end;

    WaitForSingleObject(PI.hProcess, INFINITE);
    ExCode := 0;
    GetExitCodeProcess(PI.hProcess, ExCode);
    Result := ExCode;
    CloseHandle(PI.hThread);
    CloseHandle(PI.hProcess);

    // Konsolenausgabe kommt in der OEM-Codepage (z.B. 850)
    Enc := TEncoding.GetEncoding(GetOEMCP);
    try
      Output := Trim(Enc.GetString(Data));
    finally
      Enc.Free;
    end;
  finally
    CloseHandle(ReadPipe);
    if WritePipe <> 0 then
      CloseHandle(WritePipe);
  end;
end;

function ApplyProfile(P: TNetProfile; const Log: TLogProc): Boolean;
var
  Script: TStringList;
  ScriptFile, Output, Line: string;
  Code: Cardinal;
begin
  Script := BuildApplyScript(P);
  try
    ScriptFile := TPath.Combine(TPath.GetTempPath,
      'IPProfiles_' + IntToStr(GetCurrentProcessId) + '.ps1');
    // UTF-8 mit BOM, damit PowerShell 5.1 Umlaute richtig liest
    TFile.WriteAllText(ScriptFile, Script.Text, TEncoding.UTF8);
  finally
    Script.Free;
  end;
  try
    Code := RunCommand('"' + SystemExe('WindowsPowerShell\v1.0\powershell.exe') +
      '" -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "' + ScriptFile + '"', Output);
    for Line in Output.Split([#13#10, #10]) do
      if Trim(Line) <> '' then
        Log(Line);
    Result := Code = 0;
    if not Result then
      Log(Format('  !! Fehlercode %d', [Code]));
  finally
    if FileExists(ScriptFile) then
      System.SysUtils.DeleteFile(ScriptFile);
  end;
end;

end.
