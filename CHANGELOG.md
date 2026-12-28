# Changelog

## 1.5.0 – 2026-12-28
- Export and import of all profiles and groups (add/update or replace)

## 1.4.1 – 2026-12-23
- Remove persistent IPv4 addresses before applying
- Free the address from inactive interfaces that still hold it; report it if an active adapter uses it

## 1.4.0 – 2026-12-23
- Apply settings via PowerShell (NetTCPIP / DnsClient) instead of netsh
- Remove existing default routes (active and persistent) before applying
- Detect duplicate IP addresses on the network after applying

## 1.3.1 – 2026-12-23
- Profiles pointing to a hidden secondary interface switch to the main interface of the same card

## 1.3.0 – 2026-12-23
- Hide secondary interfaces of the same network card (e.g. "WLAN 2", "WLAN 3"), option to show them

## 1.2.3 – 2026-12-23
- Adapter list shows status, IP and description; connected adapters first
- Adapter field is a pick list only
- Warning before applying to a disconnected adapter

## 1.2.2 – 2026-12-23
- Read adapters via IP Helper API (`GetAdaptersAddresses`); Wi-Fi adapters are now listed reliably

## 1.2.1 – 2026-12-23
- Taskbar button and Alt+Tab entry

## 1.2.0 – 2026-12-23
- Save and restore window size, position and layout
- App icon

## 1.1.0 – 2026-12-23
- Groups for profiles (tree view, drag & drop, context menu)
- Lists resize with the window

## 1.0.1 – 2026-12-23
- Fixed reading gateway metrics
- Fixed special characters (UTF-8 with BOM)

## 1.0.0 – 2026-12-21
- First version
