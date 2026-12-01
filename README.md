# Self-Hosted WireGuard VPN: Admin Guide

Remote access to approved services on the private LAN through
[wg-easy](https://github.com/wg-easy/wg-easy) (WireGuard + web UI) running in Docker on a
VPS inside that LAN. Requirements: [docs/requirements.md](docs/requirements.md).
User-facing instructions: [docs/user-guide.md](docs/user-guide.md).

```
[clients] --UDP 51820--> [public IP / DNS] --port forward--> [VPS: wg-easy container]
                                                               ├─ firewall.sh: allowlist only
                                                               └─ NAT ──> [approved LAN services]
```

| File | Purpose |
|------|---------|
| `docker-compose.yml` | The wg-easy service, pinned image, ports, volume, restart policy |
| `firewall.sh` | Runs at every container start and limits VPN clients to `ALLOWED_SERVICES` |
| `.env.example` | Every setting, with no real secrets. Copy it to `.env` |
| `data/` | Created on first start. Holds the wg-easy database, i.e. all server and client keys. **Secret, never commit it** |
| `tests/e2e.sh` | Local end-to-end test against a simulated LAN (see [Testing](#testing)) |

## How access is controlled

- **Split tunnel (N-3):** client configs route only `INIT_ALLOWED_IPS` (the LAN subnets) through the VPN.
- **Allowlist (S-2):** `firewall.sh` drops every packet from VPN clients unless it matches an
  `ALLOWED_SERVICES` entry. This covers other LAN hosts and ports, the VPS itself, other VPN
  clients and the web UI. The rules are applied before the VPN starts, and a bad entry stops
  the container rather than leaving it unfiltered. This is a single list shared by all users.
- **NAT:** internal services see connections coming from the VPS's LAN IP, so no return routes are needed.
- **Keys (S-1, F-2):** every client gets its own key pair and its own pre-shared key.
- **Web UI (S-3):** published on the VPS's `127.0.0.1:51821` only, and reached through an SSH tunnel.
- Leave wg-easy's **Per-Client Firewall** (Admin Panel → Interface) **off**. Its rules run before
  `firewall.sh`, so turning it on replaces the allowlist instead of adding to it.

## 1. Prerequisites

Check these before deploying (requirements §4–5):

- [ ] Linux VPS on the LAN with a static private IP and kernel ≥ 5.6 (`uname -r`).
- [ ] Docker Engine with the Compose plugin (`docker compose version`).
- [ ] Public endpoint: static IP or DDNS hostname. **No CGNAT:** the router's WAN IP must equal
      `curl -4 ifconfig.me` and must not be in `100.64.0.0/10`. Prefer a DNS name, so a later IP
      change doesn't require reissuing every client config.
- [ ] Inbound **UDP 51820** forwarded to the VPS (router port forward, or a cloud security group
      rule). Nothing else is opened (S-7).
- [ ] The VPN subnet (`10.8.0.0/24` by default) overlaps no internal subnet (N-1). Also check Docker's
      bridge networks (`172.17.0.0/16` and up) if the LAN uses `172.16.0.0/12`.
- [ ] If the LAN uses `192.168.0.0/24`, `192.168.1.0/24` or `10.0.0.0/24`, users whose home network
      uses the same range won't reach the services (N-2). Record that risk, or plan re-addressing.
- [ ] Inventory of approved services (`IP:port/proto`) and, if needed, the internal DNS server.

## 2. Deploy

On the VPS:

```sh
# Host IP forwarding (N-5). Docker enables it too; this makes it explicit and persistent.
printf 'net.ipv4.ip_forward=1\nnet.ipv4.conf.all.src_valid_mark=1\n' | sudo tee /etc/sysctl.d/99-wireguard.conf
sudo sysctl --system

sudo git clone <this repo> /opt/vpn && cd /opt/vpn
sudo cp .env.example .env && sudo chmod 600 .env
sudo nano .env        # fill in every value; generate the password with: openssl rand -base64 24
sudo docker compose up -d
sudo docker compose logs wg-easy | grep firewall.sh    # prints one line per allowed service
```

Then, once:

1. Open the web UI through an SSH tunnel from an admin machine on the LAN:
   `ssh -L 51821:127.0.0.1:51821 <user>@<vps-lan-ip>`, then browse to <http://localhost:51821>
   and log in with `INIT_USERNAME` / `INIT_PASSWORD`.
2. **Admin Panel → Config:**
   - Set **Persistent Keepalive** to `25` (N-6). wg-easy defaults to `0`, and the value is
     copied into each client when it is created, so do this **before creating clients**.
   - Check **DNS**. If you did not set `INIT_DNS`, wg-easy fills in `1.1.1.1`. Clear the field
     unless users need a DNS server (N-4).
3. Remove the `INIT_PASSWORD=` value from `.env`. It is only read on the very first start.
4. Optional but recommended: enable two-factor authentication for the admin account (Account page).

`INIT_*` values are copied into `data/` on the first start only. To change the endpoint, subnets
or DNS later, use Admin Panel → Config / Interface, not `.env`.

### Change the approved services

Edit `ALLOWED_SERVICES` in `.env`, then run `sudo docker compose up -d`. The container is
recreated, and connected users see a few seconds of interruption. Client configs don't change,
as long as the new service is inside `INIT_ALLOWED_IPS`. If users resolve hostnames through the
internal DNS server, that server's `IP:53` must be on the list as well.

## 3. Onboarding a user

1. In the web UI: **New Client**. Use one client per person **per device** (F-2), named for
   example `jane-laptop`.
2. Deliver the config **over a secure channel** (S-4). Never use plain email or chat, because the config contains a private key.
   - Phone: open the client's **Show QR Code** and have the user scan it in person, or from a screen you control.
   - Laptop: **Download Configuration** to get the `.conf` and send it through a password manager's secure share
     (e.g. Bitwarden Send or 1Password share link) with a short expiry, or hand it over on
     an encrypted medium. Delete your local copy afterwards.
   - wg-easy's "one-time link" points at the UI, which is only on localhost, so it can't be used here.
   - CLI alternative: `sudo docker compose exec wg-easy cli clients:list`, then
     `sudo docker compose exec wg-easy cli clients:qr <id> --no-ipv6`.
3. Send the user [docs/user-guide.md](docs/user-guide.md).
4. Confirm: the client shows a recent handshake in the UI, and the user can open each approved service.

## 4. Offboarding / lost device

1. In the web UI, **delete** the client. Access is cut immediately and stays cut after restarts
   (F-4). Use **disable** instead for a temporary suspension.
2. Confirm the peer is gone: `sudo docker compose exec wg-easy wg show wg0` no longer lists its
   public key. If possible, have the user check that they can no longer connect.
3. For a lost device, also create a new client for the replacement device. Never reuse the old config.

## 5. Upgrade (S-6)

Check the [wg-easy releases](https://github.com/wg-easy/wg-easy/releases) monthly. The web UI
also shows when an update exists. Then:

1. [Back up](#6-backup-s-8) first.
2. Read the release notes for the new version. Avoid `-beta` tags.
3. Change the image tag in `docker-compose.yml`, e.g. `15.5.0` → `15.6.0`.
4. `command:` in `docker-compose.yml` repeats the image's default command after `firewall.sh`.
   Check that it still matches: `sudo docker compose pull && sudo docker image inspect --format '{{json .Config.Cmd}}' ghcr.io/wg-easy/wg-easy:<new-tag>`
   should print `["/usr/bin/dumb-init","node","server/index.mjs"]`.
5. Optional: on a machine with Docker, run `tests/e2e.sh`.
6. Run `sudo docker compose up -d`, then verify: `sudo docker compose ps` shows the container up,
   the logs show the `firewall.sh` lines, and a test client reaches a service.
7. Commit the tag change.

## 6. Backup (S-8)

`data/` contains every key. `.env` contains the allowlist. Back up both, encrypted, and store
the result off the VPS (e.g. in the password manager or an encrypted backup store).

```sh
cd /opt/vpn
sudo docker compose stop          # consistent copy of the SQLite database; brief outage
sudo tar czf - data .env | gpg --symmetric --cipher-algo AES256 -o ~/vpn-backup-$(date +%F).tar.gz.gpg
sudo docker compose start
```

Back up after onboarding or offboarding users, and before every upgrade.

## 7. Restore / disaster recovery

1. Prepare a new VPS (prerequisites, host sysctl step, clone the repo to `/opt/vpn`).
2. Restore: `gpg -d vpn-backup-<date>.tar.gz.gpg | sudo tar xzf - -C /opt/vpn`, then `sudo docker compose up -d`.
3. Point the router port forward (or cloud firewall rule) at the new VPS's LAN IP.
4. If the public IP changed, update the DDNS record. Existing client configs keep working, because
   the server keys are restored. If clients connect to a raw IP rather than a DNS name, change
   **Host** in Admin Panel → Config and reissue every client config.
5. Verify with a test client.

## 8. Acceptance checklist (requirements §11)

Run this from a test device on an external network, e.g. a mobile hotspot:

1. Connect, then open each approved service. All must work.
2. `curl -4 ifconfig.me` with the VPN on shows the device's own public IP, not the office's (split tunnel).
3. Try a non-approved host, and a non-approved port on an approved host. Both must time out.
4. Delete the test client. The device can no longer reach anything.
5. `sudo reboot` the VPS. The container comes back (`sudo docker compose ps`), and a previously
   issued config reconnects without changes.
6. From outside the LAN, `nc -vz <public-ip> 51821` fails. On the VPS, `sudo ss -tlnp | grep 51821`
   shows only `127.0.0.1`.

## Testing

`tests/e2e.sh` brings up this compose file together with a simulated LAN (`tests/compose.test.yml`)
and a WireGuard client container. It checks the generated config (split tunnel, PSK, keepalive,
DNS), the allowlist (an allowed port works; other ports, other hosts and the UI are blocked),
NAT, behaviour across restart and recreate, and revocation. It needs Docker with the
WireGuard kernel module and free host ports 51820/udp and 51821/tcp. It uses its own Docker
volume and never touches `data/`.

## Troubleshooting

| Symptom | Check |
|---------|-------|
| Container restarts in a loop | `sudo docker compose logs wg-easy`. Usually an invalid `ALLOWED_SERVICES` entry (iptables error) or a missing `.env` value |
| Clients never complete a handshake | UDP 51820 forward or security group; public IP / DDNS; CGNAT; host firewall (ufw/firewalld) allowing 51820/udp |
| Handshake works, service unreachable | Is the service on `ALLOWED_SERVICES`? Is it inside the client's AllowedIPs? Is a host firewall on the service blocking the VPS's LAN IP? |
| Hostnames don't resolve | DNS set in Admin Panel → Config, and the DNS server's `IP:53` on `ALLOWED_SERVICES` |
| `nat` table / iptables errors in the logs | `sudo modprobe iptable_nat` (persist it in `/etc/modules-load.d/`) |
| Forgot the admin password | `sudo docker compose exec wg-easy cli db:admin:reset` |

## Open decisions (requirements §12)

| # | Decision | Where it goes |
|---|----------|---------------|
| D-1 | **wg-easy** (recommended option): web UI for users, PSKs, QR codes | `docker-compose.yml` |
| D-2 | Hosting: own hypervisor or cloud | Port forward or security group for UDP 51820 |
| D-3 | Static IP or DDNS hostname | `INIT_HOST` |
| D-4 | VPS private IP and LAN subnet(s) | `INIT_ALLOWED_IPS`; VPS IP is the port forward target |
| D-5 | Approved services | `ALLOWED_SERVICES` |
| D-6 | Internal DNS | `INIT_DNS` (optional) |
| D-7 | Responsible administrator | _TBD_ |
