# VPN User Guide

The VPN gives you access to a set of approved internal services from anywhere.
Only traffic for those services goes through the VPN. Everything else (web
browsing, video calls, and so on) keeps using your normal internet connection.

## 1. Install the WireGuard app

Install the **official WireGuard client** (free) from <https://www.wireguard.com/install/>:
Windows, macOS, Linux, iOS or Android.

OpenVPN apps do **not** work with this VPN.

## 2. Import your configuration

Your administrator gives you a personal configuration, either as a QR code or as a `.conf` file.

- **Phone:** open WireGuard, tap **+**, choose **Scan from QR code** (or **Create from QR code**),
  scan the code, and give the tunnel a name.
- **Laptop/desktop:** open WireGuard, choose **Import tunnel(s) from file**, and select the `.conf` file.
  Then delete the file from your Downloads folder.
- **Linux (command line):** `sudo cp vpn.conf /etc/wireguard/vpn.conf && sudo chmod 600 /etc/wireguard/vpn.conf`, then delete the original file.

Your configuration contains a private key:

- It is **for you and this one device only**. Never share it or copy it to another device.
  Ask for a separate configuration for each device.
- Don't send it by email or chat, and don't store it in shared folders.
- **If you lose the device**, or think the configuration has leaked, tell the administrator
  immediately so it can be revoked.

## 3. Connect

Switch the tunnel **on** in the WireGuard app (on Linux: `sudo wg-quick up vpn`). Then open
the internal services as usual, by the IP address or hostname you were given.

Switch it off when you don't need it. Leaving it on is harmless, because only internal traffic uses it.

## 4. Troubleshooting

| Problem | What to try |
|---------|-------------|
| The app says "active", but nothing internal works | In the app, check that **Latest handshake** shows a recent time. If it doesn't, your network may block VPN traffic (UDP port 51820). This is common on hotel, guest and corporate Wi-Fi. Try a mobile hotspot. |
| No handshake on any network | Your configuration may have been revoked or replaced. Contact the administrator. |
| One service works but another doesn't | You can only reach the services on the approved list. Ask the administrator if you need another one. |
| Internal names don't resolve | Try the service's IP address and report the problem to the administrator. |
| Works elsewhere but not at home | Your home network may use the same IP range as the office network. Report your home router's address range (e.g. `192.168.1.x`) to the administrator. |
| Everything else stopped working | This shouldn't happen, because the VPN only carries internal traffic. Switch the tunnel off and on again, and report the problem. |

When asking for help, include your device type, the network you were on, and a screenshot of the tunnel's details in the app (it doesn't show your private key).
