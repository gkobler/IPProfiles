unit uProfiles;

{ Datenmodell der Netzwerkprofile + Speichern/Laden als JSON }

interface

uses
  System.SysUtils, System.Classes, System.JSON, System.IOUtils,
  System.Generics.Collections;

type
  TIPEntry = record
    IP: string;
    Mask: string;
  end;

  TGatewayEntry = record
    Address: string;
    Metric: Integer;   // 0 = automatisch
  end;

  TNetProfile = class
  public
    Name: string;
    Group: string;          // Gruppenname
    Adapter: string;        // Verbindungsname, z.B. "Ethernet"
    SetIP: Boolean;         // IP/Gateway beim Aktivieren setzen
    IPDhcp: Boolean;
    IPs: TArray<TIPEntry>;
    Gateways: TArray<TGatewayEntry>;
    SetDNS: Boolean;        // DNS beim Aktivieren setzen
    DNSDhcp: Boolean;
    DNS: TArray<string>;
    constructor Create;
    procedure Assign(Source: TNetProfile);
    function ToJSON: TJSONObject;
    procedure FromJSON(Obj: TJSONObject);
  end;

  TProfileList = class(TObjectList<TNetProfile>)
  private
    FGroups: TStringList;
  public
    constructor Create;
    destructor Destroy; override;
    procedure EnsureGroups;
    function GroupCount(const Group: string): Integer;
    procedure LoadFromFile(const FileName: string);
    procedure SaveToFile(const FileName: string);
    property Groups: TStringList read FGroups;   // Reihenfolge = Anzeige
  end;

const
  DefaultGroup = 'Allgemein';

function ProfileFileName: string;

implementation

function ProfileFileName: string;
begin
  // %APPDATA%\IPProfiles\profiles.json
  Result := TPath.Combine(TPath.Combine(TPath.GetHomePath, 'IPProfiles'), 'profiles.json');
end;

{ TNetProfile }

constructor TNetProfile.Create;
begin
  inherited Create;
  SetIP := True;
  SetDNS := True;
  IPDhcp := False;
  DNSDhcp := False;
end;

procedure TNetProfile.Assign(Source: TNetProfile);
begin
  Name := Source.Name;
  Group := Source.Group;
  Adapter := Source.Adapter;
  SetIP := Source.SetIP;
  IPDhcp := Source.IPDhcp;
  IPs := Copy(Source.IPs);
  Gateways := Copy(Source.Gateways);
  SetDNS := Source.SetDNS;
  DNSDhcp := Source.DNSDhcp;
  DNS := Copy(Source.DNS);
end;

function TNetProfile.ToJSON: TJSONObject;
var
  Arr: TJSONArray;
  O: TJSONObject;
  I: Integer;
begin
  Result := TJSONObject.Create;
  Result.AddPair('name', Name);
  Result.AddPair('group', Group);
  Result.AddPair('adapter', Adapter);
  Result.AddPair('setIP', TJSONBool.Create(SetIP));
  Result.AddPair('ipDhcp', TJSONBool.Create(IPDhcp));

  Arr := TJSONArray.Create;
  for I := 0 to High(IPs) do
  begin
    O := TJSONObject.Create;
    O.AddPair('ip', IPs[I].IP);
    O.AddPair('mask', IPs[I].Mask);
    Arr.AddElement(O);
  end;
  Result.AddPair('ips', Arr);

  Arr := TJSONArray.Create;
  for I := 0 to High(Gateways) do
  begin
    O := TJSONObject.Create;
    O.AddPair('address', Gateways[I].Address);
    O.AddPair('metric', TJSONNumber.Create(Gateways[I].Metric));
    Arr.AddElement(O);
  end;
  Result.AddPair('gateways', Arr);

  Result.AddPair('setDNS', TJSONBool.Create(SetDNS));
  Result.AddPair('dnsDhcp', TJSONBool.Create(DNSDhcp));
  Arr := TJSONArray.Create;
  for I := 0 to High(DNS) do
    Arr.Add(DNS[I]);
  Result.AddPair('dns', Arr);
end;

procedure TNetProfile.FromJSON(Obj: TJSONObject);
var
  Arr: TJSONArray;
  I: Integer;
  E: TJSONObject;
begin
  Name := Obj.GetValue<string>('name', '');
  Group := Obj.GetValue<string>('group', '');
  Adapter := Obj.GetValue<string>('adapter', '');
  SetIP := Obj.GetValue<Boolean>('setIP', True);
  IPDhcp := Obj.GetValue<Boolean>('ipDhcp', False);
  SetDNS := Obj.GetValue<Boolean>('setDNS', True);
  DNSDhcp := Obj.GetValue<Boolean>('dnsDhcp', False);

  IPs := nil;
  if Obj.TryGetValue<TJSONArray>('ips', Arr) then
  begin
    SetLength(IPs, Arr.Count);
    for I := 0 to Arr.Count - 1 do
    begin
      E := Arr.Items[I] as TJSONObject;
      IPs[I].IP := E.GetValue<string>('ip', '');
      IPs[I].Mask := E.GetValue<string>('mask', '');
    end;
  end;

  Gateways := nil;
  if Obj.TryGetValue<TJSONArray>('gateways', Arr) then
  begin
    SetLength(Gateways, Arr.Count);
    for I := 0 to Arr.Count - 1 do
    begin
      E := Arr.Items[I] as TJSONObject;
      Gateways[I].Address := E.GetValue<string>('address', '');
      Gateways[I].Metric := E.GetValue<Integer>('metric', 0);
    end;
  end;

  DNS := nil;
  if Obj.TryGetValue<TJSONArray>('dns', Arr) then
  begin
    SetLength(DNS, Arr.Count);
    for I := 0 to Arr.Count - 1 do
      DNS[I] := Arr.Items[I].Value;
  end;
end;

{ TProfileList }

constructor TProfileList.Create;
begin
  inherited Create(True);
  FGroups := TStringList.Create;
  FGroups.CaseSensitive := False;
end;

destructor TProfileList.Destroy;
begin
  FGroups.Free;
  inherited;
end;

procedure TProfileList.EnsureGroups;
var
  I: Integer;
begin
  // jedes Profil braucht eine existierende Gruppe
  for I := 0 to Count - 1 do
  begin
    if Trim(Items[I].Group) = '' then
      Items[I].Group := DefaultGroup;
    if FGroups.IndexOf(Items[I].Group) < 0 then
      FGroups.Add(Items[I].Group);
  end;
  if FGroups.Count = 0 then
    FGroups.Add(DefaultGroup);
end;

function TProfileList.GroupCount(const Group: string): Integer;
var
  I: Integer;
begin
  Result := 0;
  for I := 0 to Count - 1 do
    if SameText(Items[I].Group, Group) then
      Inc(Result);
end;

procedure TProfileList.LoadFromFile(const FileName: string);
var
  Root: TJSONValue;
  Arr: TJSONArray;
  P: TNetProfile;
  I: Integer;
begin
  Clear;
  FGroups.Clear;
  if not TFile.Exists(FileName) then
  begin
    EnsureGroups;
    Exit;
  end;
  Root := TJSONObject.ParseJSONValue(TFile.ReadAllText(FileName, TEncoding.UTF8));
  if Root = nil then
    raise Exception.Create('Profildatei ist ungültig: ' + FileName);
  try
    if (Root is TJSONObject) and TJSONObject(Root).TryGetValue<TJSONArray>('groups', Arr) then
      for I := 0 to Arr.Count - 1 do
        if (Arr.Items[I].Value <> '') and (FGroups.IndexOf(Arr.Items[I].Value) < 0) then
          FGroups.Add(Arr.Items[I].Value);
    if (Root is TJSONObject) and TJSONObject(Root).TryGetValue<TJSONArray>('profiles', Arr) then
      for I := 0 to Arr.Count - 1 do
        if Arr.Items[I] is TJSONObject then
        begin
          P := TNetProfile.Create;
          P.FromJSON(TJSONObject(Arr.Items[I]));
          Add(P);
        end;
  finally
    Root.Free;
  end;
  EnsureGroups;
end;

procedure TProfileList.SaveToFile(const FileName: string);
var
  Root: TJSONObject;
  Arr: TJSONArray;
  I: Integer;
  TmpFile: string;
begin
  ForceDirectories(ExtractFilePath(FileName));
  Root := TJSONObject.Create;
  try
    Root.AddPair('version', TJSONNumber.Create(2));
    Arr := TJSONArray.Create;
    for I := 0 to FGroups.Count - 1 do
      Arr.Add(FGroups[I]);
    Root.AddPair('groups', Arr);
    Arr := TJSONArray.Create;
    for I := 0 to Count - 1 do
      Arr.AddElement(Items[I].ToJSON);
    Root.AddPair('profiles', Arr);
    // erst in Temp-Datei schreiben, dann ersetzen (kein halbes File bei Absturz)
    TmpFile := FileName + '.tmp';
    TFile.WriteAllText(TmpFile, Root.Format(2), TEncoding.UTF8);
    if TFile.Exists(FileName) then
      TFile.Delete(FileName);
    TFile.Move(TmpFile, FileName);
  finally
    Root.Free;
  end;
end;

end.
