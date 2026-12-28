unit uMain;

{ Hauptfenster – komplett im Code aufgebaut (kein DFM nötig) }

interface

uses
  Winapi.Windows, Winapi.Messages, System.SysUtils, System.Classes, System.Types,
  System.UITypes, Vcl.Controls, Vcl.Forms, Vcl.StdCtrls, Vcl.ExtCtrls,
  Vcl.Grids, Vcl.ComCtrls, Vcl.Graphics, Vcl.Dialogs, Vcl.Menus, System.Math, System.IniFiles,
  uProfiles, uNetConfig;

type
  { Gruppe mit Tabelle und Buttons + / − / ▲ / ▼ }
  TGridList = class
  private
    procedure DoAdd(Sender: TObject);
    procedure DoDelete(Sender: TObject);
    procedure DoUp(Sender: TObject);
    procedure DoDown(Sender: TObject);
    procedure SwapRows(A, B: Integer);
    function RowEmpty(Row: Integer): Boolean;
  public
    Box: TGroupBox;
    Grid: TStringGrid;
    ButtonPanel: TPanel;
    constructor Create(AParent: TWinControl; const ACaption: string;
      const AColumns: array of string; const AWidths: array of Integer);
    procedure Clear;
    procedure AddRow(const Values: array of string);
    function Rows: TArray<TArray<string>>;   // nur nicht-leere Zeilen
    procedure SetActive(Value: Boolean);
    procedure FitColumns;                    // letzte Spalte füllt die Breite
  end;

  TMainForm = class(TForm)
  private
    FProfiles: TProfileList;
    FAdapters: TArray<TAdapterInfo>;      // angezeigte Adapter
    FAllAdapters: TArray<TAdapterInfo>;   // alle, inkl. Zusatzschnittstellen
    ChkShowAll: TCheckBox;
    FCurrent: TNetProfile;
    FLoading: Boolean;
    FTreeUpdating: Boolean;
    FRefreshTimer: TTimer;

    // Toolbar
    PnlTop: TPanel;
    BtnNew, BtnNewGroup, BtnCopy, BtnDelete, BtnSave, BtnExport, BtnImport, BtnActivate: TButton;

    // links: Gruppen + Profile
    PnlLeft: TPanel;
    TvProfiles: TTreeView;
    PmTree: TPopupMenu;

    // rechts: aktuelle Konfiguration
    PnlRight: TPanel;
    CbCurrentAdapter: TComboBox;
    BtnRefresh, BtnTakeOver: TButton;
    MemoCurrent: TMemo;

    // Mitte: Profil-Editor
    PnlEditor, PnlHeader: TPanel;
    EdName: TEdit;
    CbGroup: TComboBox;
    CbAdapter: TComboBox;
    FMissingAdapter: string;   // im Profil gespeicherter, aktuell fehlender Adapter
    GbIP, GbDNS: TGroupBox;
    ChkIP, ChkDNS: TCheckBox;
    RbIPDhcp, RbIPStatic, RbDNSDhcp, RbDNSStatic: TRadioButton;
    FIPList, FGWList, FDNSList: TGridList;

    // unten
    MemoLog: TMemo;
    StatusBar: TStatusBar;

    function S(V: Integer): Integer;
    procedure BuildUI;
    function MakeButton(AParent: TWinControl; const ACaption: string;
      ALeft, AWidth: Integer; AOnClick: TNotifyEvent): TButton;
    function AddMenuItem(const ACaption: string; AShortCut: TShortCut;
      AOnClick: TNotifyEvent): TMenuItem;

    procedure LoadProfiles;
    procedure SaveProfiles;
    procedure LoadLayout;
    procedure SaveLayout;
    procedure FillTree(SelectProfile: TNetProfile; const SelectGroup: string);
    function FindGroupNode(const Group: string): TTreeNode;
    function FindProfileNode(P: TNetProfile): TTreeNode;
    function SelectedGroup: string;
    function GroupNameOk(const Name, Except_: string): Boolean;
    procedure SelectProfile(P: TNetProfile);
    procedure ProfileToEditor(P: TNetProfile);
    procedure EditorToProfile(P: TNetProfile);
    procedure UpdateEditorState;
    procedure RefreshAdapters;
    procedure ShowCurrentConfig;
    procedure SetAdapterCombo(const AName: string);
    function GetAdapterCombo: string;
    procedure Log(const Msg: string);

    procedure TvChange(Sender: TObject; Node: TTreeNode);
    procedure TvDblClick(Sender: TObject);
    procedure TvCustomDrawItem(Sender: TCustomTreeView; Node: TTreeNode;
      State: TCustomDrawState; var DefaultDraw: Boolean);
    procedure TvDragOver(Sender, Source: TObject; X, Y: Integer;
      State: TDragState; var Accept: Boolean);
    procedure TvDragDrop(Sender, Source: TObject; X, Y: Integer);
    procedure EditorResize(Sender: TObject);
    procedure EdNameChange(Sender: TObject);
    procedure CbGroupChange(Sender: TObject);
    procedure OptionClick(Sender: TObject);
    procedure BtnNewClick(Sender: TObject);
    procedure BtnNewGroupClick(Sender: TObject);
    procedure BtnRenameClick(Sender: TObject);
    procedure BtnCopyClick(Sender: TObject);
    procedure BtnDeleteClick(Sender: TObject);
    procedure BtnSaveClick(Sender: TObject);
    procedure BtnExportClick(Sender: TObject);
    procedure BtnImportClick(Sender: TObject);
    procedure BtnActivateClick(Sender: TObject);
    procedure BtnRefreshClick(Sender: TObject);
    procedure BtnTakeOverClick(Sender: TObject);
    procedure CbCurrentAdapterChange(Sender: TObject);
    procedure ChkShowAllClick(Sender: TObject);
    procedure RefreshTimerTimer(Sender: TObject);
    procedure FormCloseQuery(Sender: TObject; var CanClose: Boolean);
  protected
    procedure CreateParams(var Params: TCreateParams); override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
  end;

var
  MainForm: TMainForm;

implementation

{ ===================== TGridList ===================== }

constructor TGridList.Create(AParent: TWinControl; const ACaption: string;
  const AColumns: array of string; const AWidths: array of Integer);

  function Btn(const C: string; L: Integer; const Hint: string; Ev: TNotifyEvent): TButton;
  begin
    Result := TButton.Create(Box);
    Result.Parent := ButtonPanel;
    Result.Caption := C;
    Result.SetBounds(MulDiv(L, Screen.PixelsPerInch, 96), MulDiv(2, Screen.PixelsPerInch, 96),
      MulDiv(28, Screen.PixelsPerInch, 96), MulDiv(24, Screen.PixelsPerInch, 96));
    Result.Hint := Hint;
    Result.ShowHint := True;
    Result.OnClick := Ev;
  end;

var
  I: Integer;
begin
  inherited Create;
  Box := TGroupBox.Create(AParent);
  Box.Parent := AParent;
  Box.Caption := ' ' + ACaption + ' ';
  Box.AlignWithMargins := True;

  ButtonPanel := TPanel.Create(Box);
  ButtonPanel.Parent := Box;
  ButtonPanel.Align := alTop;
  ButtonPanel.Height := MulDiv(30, Screen.PixelsPerInch, 96);
  ButtonPanel.BevelOuter := bvNone;
  ButtonPanel.ParentBackground := True;

  Btn('+', 2, 'Zeile hinzufügen', DoAdd);
  Btn('−', 32, 'Zeile löschen', DoDelete);
  Btn('▲', 70, 'nach oben', DoUp);
  Btn('▼', 100, 'nach unten', DoDown);

  Grid := TStringGrid.Create(Box);
  Grid.Parent := Box;
  Grid.Align := alClient;
  Grid.AlignWithMargins := True;
  Grid.FixedCols := 0;
  Grid.ColCount := Length(AColumns);
  Grid.RowCount := 2;
  Grid.FixedRows := 1;
  Grid.DefaultRowHeight := MulDiv(22, Screen.PixelsPerInch, 96);
  Grid.Options := [goFixedVertLine, goFixedHorzLine, goVertLine, goHorzLine,
    goEditing, goTabs, goAlwaysShowEditor, goThumbTracking];
  for I := 0 to High(AColumns) do
  begin
    Grid.Cells[I, 0] := AColumns[I];
    if I <= High(AWidths) then
      Grid.ColWidths[I] := MulDiv(AWidths[I], Screen.PixelsPerInch, 96);
  end;
end;

function TGridList.RowEmpty(Row: Integer): Boolean;
var
  C: Integer;
begin
  for C := 0 to Grid.ColCount - 1 do
    if Trim(Grid.Cells[C, Row]) <> '' then
      Exit(False);
  Result := True;
end;

procedure TGridList.Clear;
var
  R, C: Integer;
begin
  for R := 1 to Grid.RowCount - 1 do
    for C := 0 to Grid.ColCount - 1 do
      Grid.Cells[C, R] := '';
  Grid.RowCount := 2;
end;

procedure TGridList.AddRow(const Values: array of string);
var
  R, C: Integer;
begin
  // erste leere Zeile wiederverwenden
  if (Grid.RowCount = 2) and RowEmpty(1) then
    R := 1
  else
  begin
    Grid.RowCount := Grid.RowCount + 1;
    R := Grid.RowCount - 1;
  end;
  for C := 0 to Grid.ColCount - 1 do
    if C <= High(Values) then
      Grid.Cells[C, R] := Values[C]
    else
      Grid.Cells[C, R] := '';
end;

function TGridList.Rows: TArray<TArray<string>>;
var
  R, C: Integer;
  Row: TArray<string>;
begin
  Result := nil;
  for R := 1 to Grid.RowCount - 1 do
    if not RowEmpty(R) then
    begin
      SetLength(Row, Grid.ColCount);
      for C := 0 to Grid.ColCount - 1 do
        Row[C] := Trim(Grid.Cells[C, R]);
      Result := Result + [Row];
    end;
end;

procedure TGridList.SetActive(Value: Boolean);
var
  I: Integer;
begin
  Box.Enabled := Value;
  Grid.Enabled := Value;
  for I := 0 to ButtonPanel.ControlCount - 1 do
    ButtonPanel.Controls[I].Enabled := Value;
  if Value then
    Grid.Font.Color := clWindowText
  else
    Grid.Font.Color := clGrayText;
end;

procedure TGridList.FitColumns;
var
  C, Used, W: Integer;
begin
  Used := 0;
  for C := 0 to Grid.ColCount - 2 do
    Inc(Used, Grid.ColWidths[C] + Grid.GridLineWidth);
  W := Grid.ClientWidth - Used - Grid.GridLineWidth;
  if W < MulDiv(50, Screen.PixelsPerInch, 96) then
    W := MulDiv(50, Screen.PixelsPerInch, 96);
  Grid.ColWidths[Grid.ColCount - 1] := W;
end;

procedure TGridList.DoAdd(Sender: TObject);
begin
  if not ((Grid.RowCount = 2) and RowEmpty(1)) then
    Grid.RowCount := Grid.RowCount + 1;
  Grid.Row := Grid.RowCount - 1;
  Grid.Col := 0;
  Grid.SetFocus;
end;

procedure TGridList.DoDelete(Sender: TObject);
var
  R, C: Integer;
begin
  if Grid.Row < 1 then
    Exit;
  for R := Grid.Row to Grid.RowCount - 2 do
    for C := 0 to Grid.ColCount - 1 do
      Grid.Cells[C, R] := Grid.Cells[C, R + 1];
  if Grid.RowCount > 2 then
    Grid.RowCount := Grid.RowCount - 1
  else
    for C := 0 to Grid.ColCount - 1 do
      Grid.Cells[C, 1] := '';
end;

procedure TGridList.SwapRows(A, B: Integer);
var
  C: Integer;
  T: string;
begin
  for C := 0 to Grid.ColCount - 1 do
  begin
    T := Grid.Cells[C, A];
    Grid.Cells[C, A] := Grid.Cells[C, B];
    Grid.Cells[C, B] := T;
  end;
end;

procedure TGridList.DoUp(Sender: TObject);
begin
  if Grid.Row > 1 then
  begin
    SwapRows(Grid.Row, Grid.Row - 1);
    Grid.Row := Grid.Row - 1;
  end;
end;

procedure TGridList.DoDown(Sender: TObject);
begin
  if (Grid.Row >= 1) and (Grid.Row < Grid.RowCount - 1) then
  begin
    SwapRows(Grid.Row, Grid.Row + 1);
    Grid.Row := Grid.Row + 1;
  end;
end;

{ ===================== TMainForm ===================== }

constructor TMainForm.Create(AOwner: TComponent);
begin
  inherited CreateNew(AOwner);
  FProfiles := TProfileList.Create;
  BuildUI;
  LoadLayout;
  ChkShowAll.OnClick := ChkShowAllClick;
  OnCloseQuery := FormCloseQuery;

  FRefreshTimer := TTimer.Create(Self);
  FRefreshTimer.Enabled := False;
  FRefreshTimer.Interval := 2000;
  FRefreshTimer.OnTimer := RefreshTimerTimer;

  if IsElevated then
    StatusBar.Panels[0].Text := 'Administrator: ja'
  else
  begin
    StatusBar.Panels[0].Text := 'Administrator: NEIN';
    Log('Hinweis: Programm läuft ohne Administratorrechte – Lesen geht, Aktivieren nicht.');
  end;
  StatusBar.Panels[1].Text := ProfileFileName;

  RefreshAdapters;
  LoadProfiles;
end;

procedure TMainForm.CreateParams(var Params: TCreateParams);
begin
  inherited;
  // eigenes Taskleisten-Symbol und sichtbar in Alt+Tab – unabhängig davon,
  // ob das Handle schon im Konstruktor entsteht
  Params.ExStyle := Params.ExStyle or WS_EX_APPWINDOW;
  Params.WndParent := 0;
end;

destructor TMainForm.Destroy;
begin
  FProfiles.Free;
  FIPList.Free;
  FGWList.Free;
  FDNSList.Free;
  inherited;
end;

function TMainForm.S(V: Integer): Integer;
begin
  Result := MulDiv(V, Screen.PixelsPerInch, 96);
end;

function TMainForm.MakeButton(AParent: TWinControl; const ACaption: string;
  ALeft, AWidth: Integer; AOnClick: TNotifyEvent): TButton;
begin
  Result := TButton.Create(Self);
  Result.Parent := AParent;
  Result.Caption := ACaption;
  Result.SetBounds(S(ALeft), S(6), S(AWidth), S(28));
  Result.OnClick := AOnClick;
end;

function TMainForm.AddMenuItem(const ACaption: string; AShortCut: TShortCut;
  AOnClick: TNotifyEvent): TMenuItem;
begin
  Result := TMenuItem.Create(PmTree);
  Result.Caption := ACaption;
  Result.ShortCut := AShortCut;
  Result.OnClick := AOnClick;
  PmTree.Items.Add(Result);
end;

procedure TMainForm.BuildUI;
var
  Splitter: TSplitter;
  Pnl, PnlOpt: TPanel;
  Lbl: TLabel;

  procedure HeaderLabel(const ACaption: string; ATop: Integer);
  var
    L: TLabel;
  begin
    L := TLabel.Create(Self);
    L.Parent := PnlHeader;
    L.Caption := ACaption;
    L.SetBounds(S(10), S(ATop + 4), S(90), S(20));
  end;

begin
  Caption := 'IP-Profile – Netzwerkeinstellungen verwalten';
  Width := S(1250);
  Height := S(820);
  Position := poScreenCenter;
  Font.Name := 'Segoe UI';
  Font.Size := 9;
  KeyPreview := True;

  { ---- Toolbar ---- }
  PnlTop := TPanel.Create(Self);
  PnlTop.Parent := Self;
  PnlTop.Align := alTop;
  PnlTop.Height := S(40);
  PnlTop.BevelOuter := bvNone;

  BtnNew := MakeButton(PnlTop, 'Neues Profil', 8, 100, BtnNewClick);
  BtnNewGroup := MakeButton(PnlTop, 'Neue Gruppe', 112, 100, BtnNewGroupClick);
  BtnCopy := MakeButton(PnlTop, 'Duplizieren', 216, 90, BtnCopyClick);
  BtnDelete := MakeButton(PnlTop, 'Löschen', 310, 80, BtnDeleteClick);
  BtnSave := MakeButton(PnlTop, 'Speichern', 394, 90, BtnSaveClick);
  BtnExport := MakeButton(PnlTop, 'Exportieren…', 500, 95, BtnExportClick);
  BtnImport := MakeButton(PnlTop, 'Importieren…', 599, 95, BtnImportClick);
  BtnActivate := MakeButton(PnlTop, '▶  Profil aktivieren', 720, 180, BtnActivateClick);
  BtnActivate.Font.Style := [fsBold];

  { ---- Statusbar + Log unten ---- }
  StatusBar := TStatusBar.Create(Self);
  StatusBar.Parent := Self;
  StatusBar.Panels.Add.Width := S(160);
  StatusBar.Panels.Add.Width := S(800);

  MemoLog := TMemo.Create(Self);
  MemoLog.Parent := Self;
  MemoLog.Align := alBottom;
  MemoLog.Height := S(150);
  MemoLog.ReadOnly := True;
  MemoLog.ScrollBars := ssBoth;
  MemoLog.WordWrap := False;
  MemoLog.Font.Name := 'Consolas';
  MemoLog.Font.Size := 9;

  Splitter := TSplitter.Create(Self);
  Splitter.Parent := Self;
  Splitter.Align := alBottom;
  Splitter.Top := MemoLog.Top - 1;

  { ---- links: Gruppen + Profile ---- }
  PnlLeft := TPanel.Create(Self);
  PnlLeft.Parent := Self;
  PnlLeft.Align := alLeft;
  PnlLeft.Width := S(250);
  PnlLeft.BevelOuter := bvNone;

  Lbl := TLabel.Create(Self);
  Lbl.Parent := PnlLeft;
  Lbl.Align := alTop;
  Lbl.AlignWithMargins := True;
  Lbl.Caption := 'Profile (Doppelklick = aktivieren)';
  Lbl.Font.Style := [fsBold];

  PmTree := TPopupMenu.Create(Self);
  AddMenuItem('Neues Profil', 0, BtnNewClick);
  AddMenuItem('Neue Gruppe', 0, BtnNewGroupClick);
  AddMenuItem('-', 0, nil);
  AddMenuItem('Umbenennen', VK_F2, BtnRenameClick);
  AddMenuItem('Duplizieren', 0, BtnCopyClick);
  AddMenuItem('Löschen', VK_DELETE, BtnDeleteClick);
  AddMenuItem('-', 0, nil);
  AddMenuItem('Profil aktivieren', 0, BtnActivateClick);
  AddMenuItem('-', 0, nil);
  AddMenuItem('Exportieren…', 0, BtnExportClick);
  AddMenuItem('Importieren…', 0, BtnImportClick);

  TvProfiles := TTreeView.Create(Self);
  TvProfiles.Parent := PnlLeft;
  TvProfiles.Align := alClient;
  TvProfiles.AlignWithMargins := True;
  TvProfiles.ReadOnly := True;          // Umbenennen per F2 / Kontextmenü
  TvProfiles.HideSelection := False;
  TvProfiles.RightClickSelect := True;
  TvProfiles.DragMode := dmAutomatic;   // Profile in andere Gruppe ziehen
  TvProfiles.PopupMenu := PmTree;
  TvProfiles.Indent := S(19);
  TvProfiles.OnChange := TvChange;
  TvProfiles.OnDblClick := TvDblClick;
  TvProfiles.OnCustomDrawItem := TvCustomDrawItem;
  TvProfiles.OnDragOver := TvDragOver;
  TvProfiles.OnDragDrop := TvDragDrop;

  Splitter := TSplitter.Create(Self);
  Splitter.Parent := Self;
  Splitter.Align := alLeft;
  Splitter.Left := PnlLeft.Width + 1;

  { ---- rechts: aktuelle Konfiguration ---- }
  PnlRight := TPanel.Create(Self);
  PnlRight.Parent := Self;
  PnlRight.Align := alRight;
  PnlRight.Width := S(360);
  PnlRight.BevelOuter := bvNone;

  Lbl := TLabel.Create(Self);
  Lbl.Parent := PnlRight;
  Lbl.Align := alTop;
  Lbl.AlignWithMargins := True;
  Lbl.Caption := 'Aktuelle Konfiguration';
  Lbl.Font.Style := [fsBold];

  CbCurrentAdapter := TComboBox.Create(Self);
  CbCurrentAdapter.Parent := PnlRight;
  CbCurrentAdapter.Align := alTop;
  CbCurrentAdapter.AlignWithMargins := True;
  CbCurrentAdapter.Style := csDropDownList;
  CbCurrentAdapter.Top := S(40);
  CbCurrentAdapter.OnChange := CbCurrentAdapterChange;

  Pnl := TPanel.Create(Self);
  Pnl.Parent := PnlRight;
  Pnl.Align := alTop;
  Pnl.Height := S(40);
  Pnl.BevelOuter := bvNone;
  Pnl.Top := S(100);
  BtnRefresh := MakeButton(Pnl, 'Aktualisieren', 4, 110, BtnRefreshClick);
  BtnTakeOver := MakeButton(Pnl, '← In Profil übernehmen', 120, 170, BtnTakeOverClick);

  Pnl := TPanel.Create(Self);
  Pnl.Parent := PnlRight;
  Pnl.Align := alTop;
  Pnl.Height := S(26);
  Pnl.BevelOuter := bvNone;
  Pnl.Top := S(150);
  ChkShowAll := TCheckBox.Create(Self);
  ChkShowAll.Parent := Pnl;
  ChkShowAll.Caption := 'Zusatzschnittstellen anzeigen (z.B. WLAN 2, WLAN 3)';
  ChkShowAll.SetBounds(S(6), S(2), S(340), S(20));

  MemoCurrent := TMemo.Create(Self);
  MemoCurrent.Parent := PnlRight;
  MemoCurrent.Align := alClient;
  MemoCurrent.AlignWithMargins := True;
  MemoCurrent.ReadOnly := True;
  MemoCurrent.ScrollBars := ssVertical;
  MemoCurrent.Font.Name := 'Consolas';
  MemoCurrent.Font.Size := 9;

  Splitter := TSplitter.Create(Self);
  Splitter.Parent := Self;
  Splitter.Align := alRight;
  Splitter.Left := PnlRight.Left - 1;

  { ---- Mitte: Editor ---- }
  PnlEditor := TPanel.Create(Self);
  PnlEditor.Parent := Self;
  PnlEditor.Align := alClient;
  PnlEditor.BevelOuter := bvNone;
  PnlEditor.OnResize := EditorResize;

  // Name, Gruppe, Adapter
  PnlHeader := TPanel.Create(Self);
  PnlHeader.Parent := PnlEditor;
  PnlHeader.Align := alTop;
  PnlHeader.Height := S(100);
  PnlHeader.BevelOuter := bvNone;

  HeaderLabel('Profilname', 8);
  EdName := TEdit.Create(Self);
  EdName.Parent := PnlHeader;
  EdName.SetBounds(S(100), S(8), S(320), S(24));
  EdName.OnChange := EdNameChange;

  HeaderLabel('Gruppe', 38);
  CbGroup := TComboBox.Create(Self);
  CbGroup.Parent := PnlHeader;
  CbGroup.SetBounds(S(100), S(38), S(320), S(24));
  CbGroup.Style := csDropDownList;
  CbGroup.OnChange := CbGroupChange;

  HeaderLabel('Adapter', 68);
  CbAdapter := TComboBox.Create(Self);
  CbAdapter.Parent := PnlHeader;
  CbAdapter.SetBounds(S(100), S(68), S(460), S(24));
  CbAdapter.Style := csDropDownList;
  CbAdapter.DropDownCount := 16;

  // IP & Gateway (Höhe wird in EditorResize gesetzt)
  GbIP := TGroupBox.Create(Self);
  GbIP.Parent := PnlEditor;
  GbIP.Align := alTop;
  GbIP.AlignWithMargins := True;
  GbIP.Height := S(270);
  GbIP.Top := S(110);
  GbIP.Caption := ' IP-Adresse && Gateway ';

  PnlOpt := TPanel.Create(Self);
  PnlOpt.Parent := GbIP;
  PnlOpt.Align := alTop;
  PnlOpt.Height := S(30);
  PnlOpt.BevelOuter := bvNone;
  PnlOpt.ParentBackground := True;

  ChkIP := TCheckBox.Create(Self);
  ChkIP.Parent := PnlOpt;
  ChkIP.Caption := 'beim Aktivieren setzen';
  ChkIP.SetBounds(S(8), S(6), S(170), S(20));
  ChkIP.OnClick := OptionClick;

  RbIPDhcp := TRadioButton.Create(Self);
  RbIPDhcp.Parent := PnlOpt;
  RbIPDhcp.Caption := 'automatisch (DHCP)';
  RbIPDhcp.SetBounds(S(190), S(6), S(150), S(20));
  RbIPDhcp.OnClick := OptionClick;

  RbIPStatic := TRadioButton.Create(Self);
  RbIPStatic.Parent := PnlOpt;
  RbIPStatic.Caption := 'folgende Adressen';
  RbIPStatic.SetBounds(S(350), S(6), S(150), S(20));
  RbIPStatic.OnClick := OptionClick;

  FIPList := TGridList.Create(GbIP, 'IP-Adressen', ['IP-Adresse', 'Subnetzmaske / Präfix'], [130, 160]);
  FIPList.Box.Align := alLeft;
  FIPList.Box.Width := S(330);
  FGWList := TGridList.Create(GbIP, 'Gateways', ['Gateway', 'Metrik'], [130, 60]);
  FGWList.Box.Align := alClient;

  // DNS – füllt den Rest
  GbDNS := TGroupBox.Create(Self);
  GbDNS.Parent := PnlEditor;
  GbDNS.Align := alClient;
  GbDNS.AlignWithMargins := True;
  GbDNS.Caption := ' DNS-Server ';

  PnlOpt := TPanel.Create(Self);
  PnlOpt.Parent := GbDNS;
  PnlOpt.Align := alTop;
  PnlOpt.Height := S(30);
  PnlOpt.BevelOuter := bvNone;
  PnlOpt.ParentBackground := True;

  ChkDNS := TCheckBox.Create(Self);
  ChkDNS.Parent := PnlOpt;
  ChkDNS.Caption := 'beim Aktivieren setzen';
  ChkDNS.SetBounds(S(8), S(6), S(170), S(20));
  ChkDNS.OnClick := OptionClick;

  RbDNSDhcp := TRadioButton.Create(Self);
  RbDNSDhcp.Parent := PnlOpt;
  RbDNSDhcp.Caption := 'automatisch (DHCP)';
  RbDNSDhcp.SetBounds(S(190), S(6), S(150), S(20));
  RbDNSDhcp.OnClick := OptionClick;

  RbDNSStatic := TRadioButton.Create(Self);
  RbDNSStatic.Parent := PnlOpt;
  RbDNSStatic.Caption := 'folgende Server (Reihenfolge)';
  RbDNSStatic.SetBounds(S(350), S(6), S(200), S(20));
  RbDNSStatic.OnClick := OptionClick;

  FDNSList := TGridList.Create(GbDNS, 'DNS-Server', ['DNS-Server'], [200]);
  FDNSList.Box.Align := alLeft;
  FDNSList.Box.Width := S(330);
end;

procedure TMainForm.EditorResize(Sender: TObject);
var
  H, W: Integer;
begin
  if (GbIP = nil) or (GbDNS = nil) or (FIPList = nil) or (FGWList = nil) or (FDNSList = nil) then
    Exit;
  // IP-Bereich ~55 %, DNS den Rest; IP-Liste ~55 % der Breite
  H := PnlEditor.ClientHeight - PnlHeader.Height;
  GbIP.Height := Max(S(180), H * 55 div 100);
  W := Max(S(260), (GbIP.ClientWidth - S(10)) * 55 div 100);
  FIPList.Box.Width := W;
  FDNSList.Box.Width := W;
  FIPList.FitColumns;
  FGWList.FitColumns;
  FDNSList.FitColumns;
end;

{ ---------- Log ---------- }

procedure TMainForm.Log(const Msg: string);
begin
  MemoLog.Lines.Add(FormatDateTime('hh:nn:ss  ', Now) + Msg);
  SendMessage(MemoLog.Handle, EM_SCROLLCARET, 0, 0);
end;

{ ---------- Adapter ---------- }

procedure TMainForm.RefreshAdapters;
var
  I, OldIdx: Integer;
  OldName, OldProfileAdapter: string;
begin
  OldName := '';
  OldIdx := CbCurrentAdapter.ItemIndex;
  if (OldIdx >= 0) and (OldIdx <= High(FAdapters)) then
    OldName := FAdapters[OldIdx].Name;
  OldProfileAdapter := GetAdapterCombo;

  Screen.Cursor := crHourGlass;
  try
    try
      FAllAdapters := GetAdapters;
    except
      on E: Exception do
      begin
        FAllAdapters := nil;
        Log('Fehler beim Lesen der Adapter: ' + E.Message);
      end;
    end;
  finally
    Screen.Cursor := crDefault;
  end;

  // Zusatzschnittstellen derselben Karte ausblenden
  FAdapters := nil;
  for I := 0 to High(FAllAdapters) do
    if ChkShowAll.Checked or not FAllAdapters[I].Secondary then
      FAdapters := FAdapters + [FAllAdapters[I]];

  CbCurrentAdapter.Items.BeginUpdate;
  CbAdapter.Items.BeginUpdate;
  try
    CbCurrentAdapter.Items.Clear;
    CbAdapter.Items.Clear;
    for I := 0 to High(FAdapters) do
    begin
      CbCurrentAdapter.Items.Add(FAdapters[I].DisplayText);
      CbAdapter.Items.Add(FAdapters[I].DisplayText);
    end;
  finally
    CbCurrentAdapter.Items.EndUpdate;
    CbAdapter.Items.EndUpdate;
  end;
  SetAdapterCombo(OldProfileAdapter);

  // Auswahl wiederherstellen, sonst ersten verbundenen Adapter
  CbCurrentAdapter.ItemIndex := -1;
  for I := 0 to High(FAdapters) do
    if (OldName <> '') and SameText(FAdapters[I].Name, OldName) then
      CbCurrentAdapter.ItemIndex := I;
  if CbCurrentAdapter.ItemIndex < 0 then
    for I := 0 to High(FAdapters) do
      if FAdapters[I].Status = 2 then
      begin
        CbCurrentAdapter.ItemIndex := I;
        Break;
      end;
  if (CbCurrentAdapter.ItemIndex < 0) and (Length(FAdapters) > 0) then
    CbCurrentAdapter.ItemIndex := 0;

  ShowCurrentConfig;
end;

procedure TMainForm.SetAdapterCombo(const AName: string);
var
  I, J: Integer;
begin
  // fehlenden Adapter als zusätzlichen Eintrag am Ende anzeigen
  if (FMissingAdapter <> '') and (CbAdapter.Items.Count > Length(FAdapters)) then
    CbAdapter.Items.Delete(CbAdapter.Items.Count - 1);
  FMissingAdapter := '';
  CbAdapter.ItemIndex := -1;
  if AName = '' then
    Exit;
  for I := 0 to High(FAdapters) do
    if SameText(FAdapters[I].Name, AName) then
    begin
      CbAdapter.ItemIndex := I;
      Exit;
    end;
  // ausgeblendete Zusatzschnittstelle -> Haupt-Schnittstelle derselben Karte wählen
  for I := 0 to High(FAllAdapters) do
    if SameText(FAllAdapters[I].Name, AName) and (FAllAdapters[I].PnPInstanceId <> '') then
    begin
      for J := 0 to High(FAdapters) do
        if SameText(FAdapters[J].PnPInstanceId, FAllAdapters[I].PnPInstanceId) then
        begin
          CbAdapter.ItemIndex := J;
          if FCurrent <> nil then
            Log(Format('Profil "%s": "%s" ist eine Zusatzschnittstelle – Adapter auf "%s" umgestellt.',
              [FCurrent.Name, AName, FAdapters[J].Name]));
          Exit;
        end;
      Break;
    end;
  FMissingAdapter := AName;
  CbAdapter.ItemIndex := CbAdapter.Items.Add(AName + '  – nicht gefunden');
end;

function TMainForm.GetAdapterCombo: string;
var
  Idx: Integer;
begin
  Idx := CbAdapter.ItemIndex;
  if (Idx >= 0) and (Idx <= High(FAdapters)) then
    Result := FAdapters[Idx].Name
  else if Idx >= 0 then
    Result := FMissingAdapter
  else
    Result := '';
end;

procedure TMainForm.ShowCurrentConfig;
var
  Idx: Integer;
begin
  Idx := CbCurrentAdapter.ItemIndex;
  if (Idx >= 0) and (Idx <= High(FAdapters)) then
    MemoCurrent.Text := AdapterInfoToText(FAdapters[Idx])
  else
    MemoCurrent.Text := '(kein Adapter)';
end;

{ ---------- Fenster-Layout ---------- }

function LayoutFileName: string;
begin
  Result := ExtractFilePath(ProfileFileName) + 'settings.ini';
end;

procedure TMainForm.LoadLayout;
var
  Ini: TIniFile;
  PPI, L, T, W, H: Integer;
  R, RI: TRect;

  function Px(V: Integer): Integer;   // auf aktuelle DPI umrechnen
  begin
    Result := MulDiv(V, Screen.PixelsPerInch, PPI);
  end;

begin
  if not FileExists(LayoutFileName) then
    Exit;
  Ini := TIniFile.Create(LayoutFileName);
  try
    PPI := Ini.ReadInteger('Window', 'PPI', Screen.PixelsPerInch);
    if PPI <= 0 then
      PPI := 96;
    L := Ini.ReadInteger('Window', 'Left', Left);
    T := Ini.ReadInteger('Window', 'Top', Top);
    W := Px(Ini.ReadInteger('Window', 'Width', MulDiv(Width, PPI, Screen.PixelsPerInch)));
    H := Px(Ini.ReadInteger('Window', 'Height', MulDiv(Height, PPI, Screen.PixelsPerInch)));

    // nur übernehmen, wenn das Fenster auf einem vorhandenen Bildschirm liegt
    R := Rect(L, T, L + W, T + H);
    if (W >= S(600)) and (H >= S(400)) and
       IntersectRect(RI, R, Screen.DesktopRect) and
       (RI.Width >= S(100)) and (RI.Height >= S(50)) then
    begin
      Position := poDesigned;
      SetBounds(L, T, W, H);
    end;

    PnlLeft.Width := Max(S(150), Px(Ini.ReadInteger('Layout', 'LeftWidth', MulDiv(PnlLeft.Width, PPI, Screen.PixelsPerInch))));
    PnlRight.Width := Max(S(200), Px(Ini.ReadInteger('Layout', 'RightWidth', MulDiv(PnlRight.Width, PPI, Screen.PixelsPerInch))));
    MemoLog.Height := Max(S(60), Px(Ini.ReadInteger('Layout', 'LogHeight', MulDiv(MemoLog.Height, PPI, Screen.PixelsPerInch))));
    ChkShowAll.Checked := Ini.ReadBool('Layout', 'ShowAllInterfaces', False);

    if Ini.ReadBool('Window', 'Maximized', False) then
      WindowState := wsMaximized;
  finally
    Ini.Free;
  end;
end;

procedure TMainForm.SaveLayout;
var
  Ini: TIniFile;
  WP: TWindowPlacement;
  R: TRect;
begin
  // bei maximiertem Fenster die "normale" Grösse speichern
  WP.length := SizeOf(WP);
  if GetWindowPlacement(Handle, @WP) then
    R := WP.rcNormalPosition
  else
    R := BoundsRect;
  try
    ForceDirectories(ExtractFilePath(LayoutFileName));
    Ini := TIniFile.Create(LayoutFileName);
    try
      Ini.WriteInteger('Window', 'PPI', Screen.PixelsPerInch);
      Ini.WriteInteger('Window', 'Left', R.Left);
      Ini.WriteInteger('Window', 'Top', R.Top);
      Ini.WriteInteger('Window', 'Width', R.Width);
      Ini.WriteInteger('Window', 'Height', R.Height);
      Ini.WriteBool('Window', 'Maximized', WindowState = wsMaximized);
      Ini.WriteInteger('Layout', 'LeftWidth', PnlLeft.Width);
      Ini.WriteInteger('Layout', 'RightWidth', PnlRight.Width);
      Ini.WriteInteger('Layout', 'LogHeight', MemoLog.Height);
      Ini.WriteBool('Layout', 'ShowAllInterfaces', ChkShowAll.Checked);
    finally
      Ini.Free;
    end;
  except
    on E: Exception do
      Log('Layout konnte nicht gespeichert werden: ' + E.Message);
  end;
end;

{ ---------- Profile laden / speichern ---------- }

procedure TMainForm.LoadProfiles;
begin
  try
    FProfiles.LoadFromFile(ProfileFileName);
  except
    on E: Exception do
    begin
      Log('Fehler beim Laden der Profile: ' + E.Message);
      FProfiles.EnsureGroups;
    end;
  end;
  if FProfiles.Count > 0 then
    FillTree(FProfiles[0], '')
  else
    FillTree(nil, '');
  if TvProfiles.Selected <> nil then
    TvChange(TvProfiles, TvProfiles.Selected)
  else
    SelectProfile(nil);
end;

procedure TMainForm.SaveProfiles;
begin
  if FCurrent <> nil then
    EditorToProfile(FCurrent);
  try
    FProfiles.SaveToFile(ProfileFileName);
  except
    on E: Exception do
      Log('Fehler beim Speichern: ' + E.Message);
  end;
end;

{ ---------- Baum ---------- }

procedure TMainForm.FillTree(SelectProfile: TNetProfile; const SelectGroup: string);
var
  G, I: Integer;
  GroupNode, Node, SelNode: TTreeNode;
  Collapsed: TStringList;
begin
  FTreeUpdating := True;
  Collapsed := TStringList.Create;
  TvProfiles.Items.BeginUpdate;
  try
    // zugeklappte Gruppen merken
    Node := TvProfiles.Items.GetFirstNode;
    while Node <> nil do
    begin
      if not Node.Expanded then
        Collapsed.Add(Node.Text);
      Node := Node.getNextSibling;
    end;

    TvProfiles.Items.Clear;
    SelNode := nil;
    for G := 0 to FProfiles.Groups.Count - 1 do
    begin
      GroupNode := TvProfiles.Items.AddChildObject(nil, FProfiles.Groups[G], nil);
      if (SelectProfile = nil) and SameText(SelectGroup, FProfiles.Groups[G]) then
        SelNode := GroupNode;
      for I := 0 to FProfiles.Count - 1 do
        if SameText(FProfiles[I].Group, FProfiles.Groups[G]) then
        begin
          Node := TvProfiles.Items.AddChildObject(GroupNode, FProfiles[I].Name, FProfiles[I]);
          if FProfiles[I] = SelectProfile then
            SelNode := Node;
        end;
      if Collapsed.IndexOf(FProfiles.Groups[G]) < 0 then
        GroupNode.Expand(False);
    end;
    if SelNode <> nil then
    begin
      SelNode.MakeVisible;
      TvProfiles.Selected := SelNode;
    end;

    // Gruppen-Auswahl im Editor
    CbGroup.Items.Assign(FProfiles.Groups);
    if FCurrent <> nil then
      CbGroup.ItemIndex := FProfiles.Groups.IndexOf(FCurrent.Group);
  finally
    TvProfiles.Items.EndUpdate;
    Collapsed.Free;
    FTreeUpdating := False;
  end;
end;

function TMainForm.FindGroupNode(const Group: string): TTreeNode;
begin
  Result := TvProfiles.Items.GetFirstNode;
  while (Result <> nil) and not SameText(Result.Text, Group) do
    Result := Result.getNextSibling;
end;

function TMainForm.FindProfileNode(P: TNetProfile): TTreeNode;
var
  I: Integer;
begin
  for I := 0 to TvProfiles.Items.Count - 1 do
    if TvProfiles.Items[I].Data = Pointer(P) then
      Exit(TvProfiles.Items[I]);
  Result := nil;
end;

function TMainForm.SelectedGroup: string;
var
  N: TTreeNode;
begin
  N := TvProfiles.Selected;
  if N = nil then
  begin
    FProfiles.EnsureGroups;
    Result := FProfiles.Groups[0];
  end
  else if N.Data = nil then
    Result := N.Text
  else
    Result := TNetProfile(N.Data).Group;
end;

function TMainForm.GroupNameOk(const Name, Except_: string): Boolean;
begin
  Result := False;
  if Trim(Name) = '' then
    MessageDlg('Bitte einen Gruppennamen eingeben.', mtWarning, [mbOK], 0)
  else if (FProfiles.Groups.IndexOf(Trim(Name)) >= 0) and not SameText(Trim(Name), Except_) then
    MessageDlg(Format('Die Gruppe "%s" gibt es schon.', [Trim(Name)]), mtWarning, [mbOK], 0)
  else
    Result := True;
end;

procedure TMainForm.TvChange(Sender: TObject; Node: TTreeNode);
begin
  if FTreeUpdating then
    Exit;
  if (Node <> nil) and (Node.Data <> nil) then
    SelectProfile(TNetProfile(Node.Data))
  else
    SelectProfile(nil);
end;

procedure TMainForm.TvDblClick(Sender: TObject);
begin
  // Doppelklick auf Gruppe klappt nur auf/zu (Standard)
  if (TvProfiles.Selected <> nil) and (TvProfiles.Selected.Data <> nil) then
    BtnActivateClick(Sender);
end;

procedure TMainForm.TvCustomDrawItem(Sender: TCustomTreeView; Node: TTreeNode;
  State: TCustomDrawState; var DefaultDraw: Boolean);
begin
  if Node.Data = nil then
    Sender.Canvas.Font.Style := [fsBold]
  else
    Sender.Canvas.Font.Style := [];
  DefaultDraw := True;
end;

procedure TMainForm.TvDragOver(Sender, Source: TObject; X, Y: Integer;
  State: TDragState; var Accept: Boolean);
var
  Src, Dst: TTreeNode;
begin
  Accept := False;
  if Source <> TvProfiles then
    Exit;
  Src := TvProfiles.Selected;
  Dst := TvProfiles.GetNodeAt(X, Y);
  Accept := (Src <> nil) and (Dst <> nil) and (Src <> Dst);
end;

procedure TMainForm.TvDragDrop(Sender, Source: TObject; X, Y: Integer);
var
  Src, Dst: TTreeNode;
  P, Target: TNetProfile;
  SrcGroup, DstGroup: string;
  FromIdx, ToIdx: Integer;
begin
  Src := TvProfiles.Selected;
  Dst := TvProfiles.GetNodeAt(X, Y);
  if (Src = nil) or (Dst = nil) or (Src = Dst) then
    Exit;

  if Dst.Data = nil then
    DstGroup := Dst.Text
  else
    DstGroup := TNetProfile(Dst.Data).Group;

  if Src.Data <> nil then
  begin
    // Profil verschieben: auf Gruppe = ans Ende, auf Profil = davor
    P := TNetProfile(Src.Data);
    if P = FCurrent then
      EditorToProfile(FCurrent);
    P.Group := DstGroup;
    FProfiles.Extract(P);
    if Dst.Data = nil then
      FProfiles.Add(P)
    else
    begin
      Target := TNetProfile(Dst.Data);
      FProfiles.Insert(FProfiles.IndexOf(Target), P);
    end;
    FillTree(P, '');
    SelectProfile(P);
  end
  else
  begin
    // Gruppe verschieben (Reihenfolge)
    SrcGroup := Src.Text;
    FromIdx := FProfiles.Groups.IndexOf(SrcGroup);
    ToIdx := FProfiles.Groups.IndexOf(DstGroup);
    if (FromIdx < 0) or (ToIdx < 0) or (FromIdx = ToIdx) then
      Exit;
    FProfiles.Groups.Move(FromIdx, ToIdx);
    FillTree(nil, SrcGroup);
    SelectProfile(nil);
  end;
  SaveProfiles;
end;

{ ---------- Editor ---------- }

procedure TMainForm.SelectProfile(P: TNetProfile);
begin
  if (FCurrent <> nil) and (FCurrent <> P) then
    EditorToProfile(FCurrent);
  FCurrent := P;
  ProfileToEditor(FCurrent);
end;

procedure TMainForm.ProfileToEditor(P: TNetProfile);
var
  I: Integer;
  Metric: string;
begin
  FLoading := True;
  try
    FIPList.Clear;
    FGWList.Clear;
    FDNSList.Clear;
    if P = nil then
    begin
      EdName.Text := '';
      CbGroup.ItemIndex := -1;
      SetAdapterCombo('');
      ChkIP.Checked := False;
      ChkDNS.Checked := False;
      RbIPStatic.Checked := True;
      RbDNSStatic.Checked := True;
    end
    else
    begin
      EdName.Text := P.Name;
      CbGroup.ItemIndex := FProfiles.Groups.IndexOf(P.Group);
      SetAdapterCombo(P.Adapter);
      ChkIP.Checked := P.SetIP;
      RbIPDhcp.Checked := P.IPDhcp;
      RbIPStatic.Checked := not P.IPDhcp;
      for I := 0 to High(P.IPs) do
        FIPList.AddRow([P.IPs[I].IP, P.IPs[I].Mask]);
      for I := 0 to High(P.Gateways) do
      begin
        if P.Gateways[I].Metric > 0 then
          Metric := IntToStr(P.Gateways[I].Metric)
        else
          Metric := '';
        FGWList.AddRow([P.Gateways[I].Address, Metric]);
      end;
      ChkDNS.Checked := P.SetDNS;
      RbDNSDhcp.Checked := P.DNSDhcp;
      RbDNSStatic.Checked := not P.DNSDhcp;
      for I := 0 to High(P.DNS) do
        FDNSList.AddRow([P.DNS[I]]);
    end;
  finally
    FLoading := False;
  end;
  UpdateEditorState;
end;

procedure TMainForm.EditorToProfile(P: TNetProfile);
var
  R: TArray<TArray<string>>;
  I: Integer;
begin
  // Gruppe wird direkt in CbGroupChange / Drag & Drop gesetzt
  if P = nil then
    Exit;
  P.Name := Trim(EdName.Text);
  P.Adapter := GetAdapterCombo;
  P.SetIP := ChkIP.Checked;
  P.IPDhcp := RbIPDhcp.Checked;
  P.SetDNS := ChkDNS.Checked;
  P.DNSDhcp := RbDNSDhcp.Checked;

  R := FIPList.Rows;
  SetLength(P.IPs, Length(R));
  for I := 0 to High(R) do
  begin
    P.IPs[I].IP := R[I][0];
    P.IPs[I].Mask := NormalizeMask(R[I][1]);
  end;

  R := FGWList.Rows;
  SetLength(P.Gateways, Length(R));
  for I := 0 to High(R) do
  begin
    P.Gateways[I].Address := R[I][0];
    P.Gateways[I].Metric := StrToIntDef(R[I][1], 0);
  end;

  R := FDNSList.Rows;
  SetLength(P.DNS, Length(R));
  for I := 0 to High(R) do
    P.DNS[I] := R[I][0];
end;

procedure TMainForm.UpdateEditorState;
var
  HasProfile: Boolean;
begin
  HasProfile := FCurrent <> nil;
  PnlEditor.Enabled := HasProfile;
  BtnCopy.Enabled := HasProfile;
  BtnDelete.Enabled := TvProfiles.Selected <> nil;
  BtnActivate.Enabled := HasProfile;
  BtnTakeOver.Enabled := HasProfile;

  RbIPDhcp.Enabled := HasProfile and ChkIP.Checked;
  RbIPStatic.Enabled := HasProfile and ChkIP.Checked;
  FIPList.SetActive(HasProfile and ChkIP.Checked and RbIPStatic.Checked);
  FGWList.SetActive(HasProfile and ChkIP.Checked and RbIPStatic.Checked);

  RbDNSDhcp.Enabled := HasProfile and ChkDNS.Checked;
  RbDNSStatic.Enabled := HasProfile and ChkDNS.Checked;
  FDNSList.SetActive(HasProfile and ChkDNS.Checked and RbDNSStatic.Checked);
end;

{ ---------- Events ---------- }

procedure TMainForm.EdNameChange(Sender: TObject);
var
  Node: TTreeNode;
begin
  if FLoading or (FCurrent = nil) then
    Exit;
  Node := FindProfileNode(FCurrent);
  if Node <> nil then
    Node.Text := EdName.Text;
end;

procedure TMainForm.CbGroupChange(Sender: TObject);
begin
  if FLoading or (FCurrent = nil) or (CbGroup.ItemIndex < 0) then
    Exit;
  EditorToProfile(FCurrent);
  FCurrent.Group := CbGroup.Items[CbGroup.ItemIndex];
  // ans Ende der neuen Gruppe
  FProfiles.Extract(FCurrent);
  FProfiles.Add(FCurrent);
  FillTree(FCurrent, '');
  SaveProfiles;
end;

procedure TMainForm.OptionClick(Sender: TObject);
begin
  if not FLoading then
    UpdateEditorState;
end;

procedure TMainForm.BtnNewClick(Sender: TObject);
var
  P: TNetProfile;
  Idx: Integer;
begin
  if FCurrent <> nil then
    EditorToProfile(FCurrent);
  P := TNetProfile.Create;
  P.Name := 'Neues Profil';
  P.Group := SelectedGroup;
  Idx := CbCurrentAdapter.ItemIndex;
  if (Idx >= 0) and (Idx <= High(FAdapters)) then
    P.Adapter := FAdapters[Idx].Name;
  FProfiles.Add(P);
  FillTree(P, '');
  SelectProfile(P);
  EdName.SetFocus;
  EdName.SelectAll;
end;

procedure TMainForm.BtnNewGroupClick(Sender: TObject);
var
  GName: string;
begin
  GName := 'Neue Gruppe';
  if not InputQuery('Neue Gruppe', 'Name der Gruppe:', GName) then
    Exit;
  if not GroupNameOk(GName, '') then
    Exit;
  GName := Trim(GName);
  FProfiles.Groups.Add(GName);
  FillTree(nil, GName);
  SelectProfile(nil);
  SaveProfiles;
end;

procedure TMainForm.BtnRenameClick(Sender: TObject);
var
  N: TTreeNode;
  OldName, NewName: string;
  I: Integer;
  P: TNetProfile;
begin
  N := TvProfiles.Selected;
  if N = nil then
    Exit;
  if N.Data = nil then
  begin
    // Gruppe umbenennen
    OldName := N.Text;
    NewName := OldName;
    if not InputQuery('Gruppe umbenennen', 'Neuer Name:', NewName) then
      Exit;
    NewName := Trim(NewName);
    if (NewName = OldName) or not GroupNameOk(NewName, OldName) then
      Exit;
    FProfiles.Groups[FProfiles.Groups.IndexOf(OldName)] := NewName;
    for I := 0 to FProfiles.Count - 1 do
      if SameText(FProfiles[I].Group, OldName) then
        FProfiles[I].Group := NewName;
    FillTree(nil, NewName);
  end
  else
  begin
    // Profil umbenennen
    P := TNetProfile(N.Data);
    NewName := P.Name;
    if not InputQuery('Profil umbenennen', 'Neuer Name:', NewName) then
      Exit;
    P.Name := Trim(NewName);
    N.Text := P.Name;
    if P = FCurrent then
    begin
      FLoading := True;
      try
        EdName.Text := P.Name;
      finally
        FLoading := False;
      end;
    end;
  end;
  SaveProfiles;
end;

procedure TMainForm.BtnCopyClick(Sender: TObject);
var
  P: TNetProfile;
begin
  if FCurrent = nil then
    Exit;
  EditorToProfile(FCurrent);
  P := TNetProfile.Create;
  P.Assign(FCurrent);
  P.Name := FCurrent.Name + ' (Kopie)';
  FProfiles.Insert(FProfiles.IndexOf(FCurrent) + 1, P);
  FillTree(P, '');
  SelectProfile(P);
end;

procedure TMainForm.BtnDeleteClick(Sender: TObject);
var
  N: TTreeNode;
  P: TNetProfile;
  Group, NextGroup: string;
  I, Cnt, GIdx: Integer;
begin
  N := TvProfiles.Selected;
  if N = nil then
    Exit;

  if N.Data <> nil then
  begin
    P := TNetProfile(N.Data);
    if MessageDlg(Format('Profil "%s" löschen?', [P.Name]),
      mtConfirmation, [mbYes, mbNo], 0) <> mrYes then
      Exit;
    Group := P.Group;
    if P = FCurrent then
      FCurrent := nil;             // nicht mehr in den Editor zurückschreiben
    FProfiles.Remove(P);           // gibt Objekt frei (OwnsObjects)
    FillTree(nil, Group);
    SelectProfile(nil);
  end
  else
  begin
    Group := N.Text;
    Cnt := FProfiles.GroupCount(Group);
    if Cnt > 0 then
    begin
      if MessageDlg(Format('Gruppe "%s" mit %d Profil(en) löschen?', [Group, Cnt]),
        mtWarning, [mbYes, mbNo], 0) <> mrYes then
        Exit;
    end
    else if MessageDlg(Format('Gruppe "%s" löschen?', [Group]),
      mtConfirmation, [mbYes, mbNo], 0) <> mrYes then
      Exit;

    for I := FProfiles.Count - 1 downto 0 do
      if SameText(FProfiles[I].Group, Group) then
      begin
        if FProfiles[I] = FCurrent then
          FCurrent := nil;
        FProfiles.Delete(I);
      end;
    GIdx := FProfiles.Groups.IndexOf(Group);
    FProfiles.Groups.Delete(GIdx);
    FProfiles.EnsureGroups;   // mindestens eine Gruppe bleibt
    NextGroup := FProfiles.Groups[Min(GIdx, FProfiles.Groups.Count - 1)];
    FillTree(nil, NextGroup);
    SelectProfile(nil);
  end;
  SaveProfiles;
end;

procedure TMainForm.BtnExportClick(Sender: TObject);
var
  Dlg: TSaveDialog;
begin
  if FCurrent <> nil then
    EditorToProfile(FCurrent);
  Dlg := TSaveDialog.Create(nil);
  try
    Dlg.Title := 'Profile exportieren';
    Dlg.Filter := 'IP-Profile (*.json)|*.json|Alle Dateien (*.*)|*.*';
    Dlg.DefaultExt := 'json';
    Dlg.FileName := 'IPProfiles-Export.json';
    Dlg.Options := Dlg.Options + [ofOverwritePrompt, ofPathMustExist];
    if not Dlg.Execute(Handle) then
      Exit;
    try
      FProfiles.SaveToFile(Dlg.FileName);
      Log(Format('%d Profil(e) in %d Gruppe(n) exportiert: %s',
        [FProfiles.Count, FProfiles.Groups.Count, Dlg.FileName]));
    except
      on E: Exception do
        MessageDlg('Export fehlgeschlagen: ' + E.Message, mtError, [mbOK], 0);
    end;
  finally
    Dlg.Free;
  end;
end;

procedure TMainForm.BtnImportClick(Sender: TObject);
const
  mrAdd = 100;
  mrReplace = 101;
var
  Dlg: TOpenDialog;
  TD: TTaskDialog;
  Imp: TProfileList;
  Mode, I, J, Added, Updated: Integer;
  P, Existing: TNetProfile;
  Btn: TTaskDialogBaseButtonItem;
begin
  Imp := nil;
  Dlg := TOpenDialog.Create(nil);
  try
    Dlg.Title := 'Profile importieren';
    Dlg.Filter := 'IP-Profile (*.json)|*.json|Alle Dateien (*.*)|*.*';
    Dlg.Options := Dlg.Options + [ofFileMustExist];
    if not Dlg.Execute(Handle) then
      Exit;
    Imp := TProfileList.Create;
    try
      Imp.LoadFromFile(Dlg.FileName);
    except
      on E: Exception do
      begin
        MessageDlg('Die Datei kann nicht gelesen werden:' + sLineBreak + E.Message,
          mtError, [mbOK], 0);
        Exit;
      end;
    end;
    if Imp.Count = 0 then
    begin
      MessageDlg('Die Datei enthält keine Profile.', mtWarning, [mbOK], 0);
      Exit;
    end;

    // hinzufügen oder ersetzen?
    TD := TTaskDialog.Create(nil);
    try
      TD.Caption := 'Profile importieren';
      TD.Title := Format('%d Profil(e) in %d Gruppe(n) gefunden', [Imp.Count, Imp.Groups.Count]);
      TD.Text := 'Wie sollen die Profile übernommen werden?';
      TD.MainIcon := tdiInformation;
      TD.Flags := [tfUseCommandLinks, tfAllowDialogCancellation];
      TD.CommonButtons := [tcbCancel];
      Btn := TD.Buttons.Add;
      Btn.Caption := 'Hinzufügen';
      TTaskDialogButtonItem(Btn).CommandLinkHint :=
        'Neue Profile werden ergänzt, gleichnamige Profile in derselben Gruppe aktualisiert.';
      Btn.ModalResult := mrAdd;
      Btn := TD.Buttons.Add;
      Btn.Caption := 'Ersetzen';
      TTaskDialogButtonItem(Btn).CommandLinkHint :=
        'Alle bisherigen Profile und Gruppen werden durch den Import ersetzt.';
      Btn.ModalResult := mrReplace;
      if not TD.Execute(Handle) then
        Exit;
      Mode := TD.ModalResult;
    finally
      TD.Free;
    end;
    if (Mode <> mrAdd) and (Mode <> mrReplace) then
      Exit;

    if FCurrent <> nil then
      EditorToProfile(FCurrent);
    FCurrent := nil;
    Added := 0;
    Updated := 0;

    if Mode = mrReplace then
    begin
      FProfiles.Clear;
      FProfiles.Groups.Assign(Imp.Groups);
    end
    else
      for I := 0 to Imp.Groups.Count - 1 do
        if FProfiles.Groups.IndexOf(Imp.Groups[I]) < 0 then
          FProfiles.Groups.Add(Imp.Groups[I]);

    for I := 0 to Imp.Count - 1 do
    begin
      Existing := nil;
      if Mode = mrAdd then
        for J := 0 to FProfiles.Count - 1 do
          if SameText(FProfiles[J].Group, Imp[I].Group) and
             SameText(FProfiles[J].Name, Imp[I].Name) then
          begin
            Existing := FProfiles[J];
            Break;
          end;
      if Existing <> nil then
      begin
        Existing.Assign(Imp[I]);
        Inc(Updated);
      end
      else
      begin
        P := TNetProfile.Create;
        P.Assign(Imp[I]);
        FProfiles.Add(P);
        Inc(Added);
      end;
    end;
    FProfiles.EnsureGroups;
    SaveProfiles;

    if FProfiles.Count > 0 then
      FillTree(FProfiles[0], '')
    else
      FillTree(nil, '');
    if TvProfiles.Selected <> nil then
      TvChange(TvProfiles, TvProfiles.Selected)
    else
      SelectProfile(nil);

    if Mode = mrReplace then
      Log(Format('Import (ersetzt): %d Profil(e) aus %s', [Added, Dlg.FileName]))
    else
      Log(Format('Import (hinzugefügt): %d neu, %d aktualisiert aus %s',
        [Added, Updated, Dlg.FileName]));
  finally
    Imp.Free;
    Dlg.Free;
  end;
end;

procedure TMainForm.BtnSaveClick(Sender: TObject);
begin
  SaveProfiles;
  Log('Profile gespeichert: ' + ProfileFileName);
end;

procedure TMainForm.BtnActivateClick(Sender: TObject);
var
  Err: string;
  Info: TAdapterInfo;
  OK: Boolean;
  I: Integer;
begin
  if FCurrent = nil then
    Exit;
  EditorToProfile(FCurrent);
  SaveProfiles;

  if not ValidateProfile(FCurrent, Err) then
  begin
    MessageDlg(Err, mtError, [mbOK], 0);
    Exit;
  end;
  if not FindAdapter(FAllAdapters, FCurrent.Adapter, Info) then
  begin
    MessageDlg(Format('Adapter "%s" wurde nicht gefunden.', [FCurrent.Adapter]),
      mtError, [mbOK], 0);
    Exit;
  end;
  if Info.Status <> 2 then
    if MessageDlg(Format('Der Adapter "%s" ist zurzeit nicht verbunden (%s).' + sLineBreak +
      'Die Einstellungen gelten erst, wenn er wieder verbunden ist.' + sLineBreak + sLineBreak +
      'Trotzdem setzen?', [Info.Name, Info.StatusText]),
      mtWarning, [mbYes, mbNo], 0) <> mrYes then
      Exit;
  if not IsElevated then
  begin
    MessageDlg('Zum Ändern der Netzwerkeinstellungen sind Administratorrechte nötig.' +
      sLineBreak + 'Bitte das Programm als Administrator starten.', mtWarning, [mbOK], 0);
    Exit;
  end;

  Log(Format('=== Aktiviere Profil "%s" auf "%s" ===', [FCurrent.Name, FCurrent.Adapter]));
  Screen.Cursor := crHourGlass;
  PnlTop.Enabled := False;
  try
    OK := ApplyProfile(FCurrent,
      procedure(const Msg: string)
      begin
        Log(Msg);
        Application.ProcessMessages;
      end);
  finally
    PnlTop.Enabled := True;
    Screen.Cursor := crDefault;
  end;

  if OK then
    Log('=== fertig ===')
  else
    Log('=== mit Fehlern beendet ===');

  // aktuellen Adapter rechts anzeigen und nach kurzer Zeit neu einlesen
  for I := 0 to High(FAdapters) do
    if SameText(FAdapters[I].Name, FCurrent.Adapter) then
      CbCurrentAdapter.ItemIndex := I;
  FRefreshTimer.Enabled := False;
  FRefreshTimer.Enabled := True;
  StatusBar.Panels[1].Text := 'Aktiv: ' + FCurrent.Name;
end;

procedure TMainForm.RefreshTimerTimer(Sender: TObject);
begin
  FRefreshTimer.Enabled := False;
  RefreshAdapters;
end;

procedure TMainForm.BtnRefreshClick(Sender: TObject);
begin
  RefreshAdapters;
end;

procedure TMainForm.BtnTakeOverClick(Sender: TObject);
var
  Idx: Integer;
begin
  Idx := CbCurrentAdapter.ItemIndex;
  if (FCurrent = nil) or (Idx < 0) or (Idx > High(FAdapters)) then
    Exit;
  EditorToProfile(FCurrent);
  AdapterInfoToProfile(FAdapters[Idx], FCurrent);
  ProfileToEditor(FCurrent);
  Log(Format('Aktuelle Einstellungen von "%s" ins Profil "%s" übernommen.',
    [FAdapters[Idx].Name, FCurrent.Name]));
end;

procedure TMainForm.ChkShowAllClick(Sender: TObject);
begin
  if FCurrent <> nil then
    EditorToProfile(FCurrent);   // Adapterwahl sichern, Liste wird neu aufgebaut
  RefreshAdapters;
end;

procedure TMainForm.CbCurrentAdapterChange(Sender: TObject);
begin
  ShowCurrentConfig;
end;

procedure TMainForm.FormCloseQuery(Sender: TObject; var CanClose: Boolean);
begin
  SaveProfiles;
  SaveLayout;
  CanClose := True;
end;

end.
