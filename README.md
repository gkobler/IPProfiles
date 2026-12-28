# IP-Profile

A small Windows tool to manage network profiles and switch between them with one click.
Each profile stores IPv4 addresses, subnet masks, gateways (with metric) and DNS servers
for a network adapter – static or DHCP.

Written in Delphi (VCL), no third-party components.

<!-- Screenshot: add docs/screenshot.png and uncomment
![IP-Profile](docs/screenshot.png)
-->

## Features

- **Profiles in groups** – create, rename, duplicate, delete; reorder by drag & drop
- **Multiple entries per profile** – several IP addresses, gateways (with metric) and DNS servers (ordered)
- **Static or DHCP** – separately for IP/gateway and DNS, each can be switched on or off per profile
- **Mask or prefix input** – `24` or `/24` becomes `255.255.255.0`
- **Current configuration** of every adapter, one click to copy it into a profile
- **Clear adapter list** – status, IP and description per adapter; connected adapters first;
  secondary interfaces of the same Wi-Fi card (e.g. "WLAN 2", "WLAN 3") are hidden
- **Safe apply** – removes stale addresses and default routes (active and persistent) before
  applying, frees the address from inactive interfaces, detects duplicate IPs on the network
- **Full log** of every step and its output
- Warns before changing a disconnected adapter
- Remembers window size, position and layout
- Elevates itself via UAC when started without administrator rights

## Requirements

- Windows 10 or 11
- Windows PowerShell 5.1 (built into Windows) – used to apply settings
- Administrator rights to apply settings (reading works without)

## Download

See [Releases](../../releases) for a ready-to-run executable.

## Build

1. Open `IPProfiles.dpr` in RAD Studio (developed with Delphi 13, recent versions should work).
   The `.dproj` file is created automatically.
2. Set the icon: *Project → Options → Application → Icon* → `IPProfiles.ico`.
3. Optional: *Project → Options → Application → Manifest* → execution level
   `requireAdministrator` (otherwise the app restarts itself elevated).
4. Compile for Win32 or Win64.

## Usage

| Area   | What it does |
|--------|--------------|
| Left   | Groups and profiles. Double-click a profile to activate it. Right-click for New profile, New group, Rename (F2), Duplicate, Delete (Del). |
| Center | Edit the selected profile: name, group, adapter, IP/gateway and DNS settings. |
| Right  | Current configuration of an adapter. *← Copy to profile* takes it over into the selected profile. |
| Bottom | Log of all commands and their output. |

## How it works

| Task | Implementation |
|------|----------------|
| List adapters | IP Helper API `GetAdaptersAddresses`, completed by WMI `Win32_NetworkAdapter` for disabled adapters |
| DNS from DHCP? | Registry `HKLM\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters\Interfaces\{GUID}` |
| Secondary interfaces | Interfaces sharing the same `PnPInstanceId` (registry) are grouped; the connected one, otherwise the one with the shortest name, is shown |
| Apply settings | Generated PowerShell script using `NetTCPIP` and `DnsClient` cmdlets |

Example of the commands applied for a static profile:

```powershell
Get-NetRoute -InterfaceAlias 'WLAN' -DestinationPrefix '0.0.0.0/0' | Remove-NetRoute
Set-NetIPInterface -InterfaceAlias 'WLAN' -AddressFamily IPv4 -Dhcp Disabled
Get-NetIPAddress -InterfaceAlias 'WLAN' -AddressFamily IPv4 | Remove-NetIPAddress
New-NetIPAddress -InterfaceAlias 'WLAN' -IPAddress '192.168.0.240' -PrefixLength 24
New-NetRoute -InterfaceAlias 'WLAN' -DestinationPrefix '0.0.0.0/0' -NextHop '192.168.0.1'
Set-DnsClientServerAddress -InterfaceAlias 'WLAN' -ServerAddresses @('192.168.0.1')
```

## Files

| File | Location |
|------|----------|
| Profiles | `%APPDATA%\IPProfiles\profiles.json` |
| Window layout | `%APPDATA%\IPProfiles\settings.ini` |

## Source

| Unit | Content |
|------|---------|
| `IPProfiles.dpr` | Project, UAC elevation |
| `uMain.pas` | Main window (built in code, no DFM) |
| `uProfiles.pas` | Profile model, JSON load/save |
| `uNetConfig.pas` | Read adapters, validate addresses, apply via PowerShell |

## Limitations

- IPv4 only
- Gateway metrics are not read back from the system (shown as automatic)

## License

[MIT](LICENSE)
