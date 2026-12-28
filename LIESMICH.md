# IP-Profile 1.4.1

Delphi-VCL-Programm zum Verwalten und Aktivieren von Netzwerkprofilen
(IP-Adressen, Subnetzmasken, Gateways, DNS-Server).

## Bauen
1. `IPProfiles.dpr` in RAD Studio öffnen (das .dproj wird automatisch erzeugt).
2. Zielplattform Win32 oder Win64, kompilieren. Keine Fremdkomponenten, kein DFM –
   die Oberfläche wird im Code aufgebaut (uMain.pas).
3. Optional: Projektoptionen → Anwendung → Manifest → Ausführungsebene
   „requireAdministrator“. Sonst startet sich das Programm selbst per UAC neu.

## Bedienung
- Links: Gruppen mit Profilen (Baum). Doppelklick auf ein Profil oder
  „▶ Profil aktivieren“ setzt es. Rechtsklick: Neues Profil, Neue Gruppe,
  Umbenennen (F2), Duplizieren, Löschen (Entf). Profile per Drag & Drop in
  eine andere Gruppe oder an eine andere Stelle ziehen; Gruppen ebenso
  umsortieren. Gruppe auch im Editor über „Gruppe“ wählbar.
- Mitte: Profil bearbeiten – Adapter, IP/Gateway und DNS je mit
  „beim Aktivieren setzen“, DHCP oder statisch. Mehrere IPs, Gateways
  (mit Metrik) und DNS-Server (Reihenfolge mit ▲/▼).
  Maske auch als Präfix eingebbar (`16` oder `/16` → 255.255.0.0).
- Zusatzschnittstellen derselben Karte (z.B. WLAN 2/3 bei Intel/Killer Wi-Fi 7)
  werden ausgeblendet; Häkchen „Zusatzschnittstellen anzeigen“ rechts.
- Rechts: aktuelle Konfiguration eines Adapters – mit
  „← In Profil übernehmen“ ins gewählte Profil kopieren.
- Unten: Protokoll mit allen Befehlen und deren Ausgabe.

Profile liegen in `%APPDATA%\IPProfiles\profiles.json` (wird beim Schliessen,
Wechseln, Aktivieren und mit „Speichern“ geschrieben).
Fenstergrösse, -position, maximiert, Breite der linken/rechten Spalte und
Höhe des Protokolls werden beim Schliessen in `%APPDATA%\IPProfiles\settings.ini`
gespeichert und beim Start wieder geladen.

Icon: `IPProfiles.ico` unter Projekt → Optionen → Anwendung → Symbol laden.

## Units
- `uProfiles.pas`  – Datenmodell, JSON laden/speichern
- `uNetConfig.pas` – Auslesen (IP-Helper-API GetAdaptersAddresses, ergänzt
  durch WMI für deaktivierte Adapter, Registry für DNS-DHCP), Prüfen der
  Adressen, Setzen per netsh
- `uMain.pas`      – Hauptfenster

## Gesetzte Befehle (Beispiel statisch)
Gesetzt wird per PowerShell (Modul NetTCPIP / DnsClient). Vorher werden alte
Standardrouten (aktiv + dauerhaft) und Adressen entfernt, danach wird geprüft,
ob eine statische Adresse im Netz schon vergeben ist.

    Get-NetRoute -InterfaceAlias 'WLAN' -DestinationPrefix '0.0.0.0/0' | Remove-NetRoute
    Set-NetIPInterface -InterfaceAlias 'WLAN' -AddressFamily IPv4 -Dhcp Disabled
    Get-NetIPAddress -InterfaceAlias 'WLAN' -AddressFamily IPv4 | Remove-NetIPAddress
    New-NetIPAddress -InterfaceAlias 'WLAN' -IPAddress '192.168.0.240' -PrefixLength 24
    New-NetRoute -InterfaceAlias 'WLAN' -DestinationPrefix '0.0.0.0/0' -NextHop '192.168.0.1'
    Set-DnsClientServerAddress -InterfaceAlias 'WLAN' -ServerAddresses @('192.168.0.1')
