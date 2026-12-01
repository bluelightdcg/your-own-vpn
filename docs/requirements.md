# Self-Hosted WireGuard VPN — Requirements

## 1. Purpose

Provide secure remote access to services running on our private network, using a self-hosted [WireGuard](https://www.wireguard.com/) VPN server deployed with **Docker** on a VPS that lives inside that private network.

## 2. Scope

**In scope**

- A WireGuard server running in a Docker container (Docker Compose).
- Client configurations for users/devices.
- Network configuration needed to reach the server from the internet and to reach internal services through it.
- Procedures for onboarding and revoking users.

**Out of scope**

- OpenVPN or any other VPN protocol (see §8).
- Routing users' general internet traffic through the VPN (split tunnel only).
- Changes to the internal services themselves.

## 3. Architecture

```
[User devices x10] --UDP 51820--> [Public IP / DNS name]
                                        │  (router port forward or cloud firewall rule)
                                        ▼
                               [VPS on private network]
                                 └─ Docker: wireguard container
                                       └─ IP forwarding + NAT
                                             ▼
                               [Internal services on private LAN]
```

- Clients use **split tunneling**: only traffic for the private network is sent through the VPN.
- The container **NATs** VPN traffic, so to internal services it appears to come from the VPS's LAN IP. Neither the services nor the router need routes back to the VPN subnet.

## 4. Infrastructure Prerequisites

| # | Requirement | Notes |
|---|-------------|-------|
| I-1 | Linux VPS, always on, on the same private network as the target services | Kernel ≥ 5.6 (built-in WireGuard module) |
| I-2 | Docker Engine + Docker Compose plugin installed on the VPS | |
| I-3 | Minimal resources: 1 vCPU, 512 MB RAM, ~1 GB disk | WireGuard is a very light load |
| I-4 | Static private IP for the VPS on the LAN | Required for the port forward target |
| I-5 | Reachable public endpoint: static public IP **or** DNS name with dynamic DNS | ISP must **not** use CGNAT; otherwise a relay/alternative is required |
| I-6 | Inbound **UDP 51820** forwarded/allowed to the VPS | Home/office: router port forward. Cloud VPC: security group / firewall rule |
| I-7 | Hypervisor or cloud provider allows IP forwarding from the VPS | NAT avoids most anti-spoofing / source-destination-check issues |

## 5. Network Requirements

| # | Requirement |
|---|-------------|
| N-1 | Define a dedicated VPN tunnel subnet, e.g. `10.8.0.0/24`, that does not overlap any internal subnet. |
| N-2 | The private LAN subnet must not use very common home/hotel ranges (`192.168.0.0/24`, `192.168.1.0/24`, `10.0.0.0/24`), to avoid routing conflicts on users' local networks. If it does, document the risk or plan a re-addressing. |
| N-3 | Client `AllowedIPs` must contain only the private LAN subnet(s), not `0.0.0.0/0`. |
| N-4 | If users reach services by hostname, the clients must be given an internal DNS server via the `DNS =` setting. |
| N-5 | Host sysctls: `net.ipv4.ip_forward=1`, `net.ipv4.conf.all.src_valid_mark=1`. |
| N-6 | `PersistentKeepalive = 25` on clients, so connections from behind NAT stay up. |

## 6. Functional Requirements

| # | Requirement |
|---|-------------|
| F-1 | The server supports multiple concurrent peers. |
| F-2 | Each user/device has its own unique key pair. Configs are never shared between people. |
| F-3 | The administrator can add a new peer and generate its config file and QR code. |
| F-4 | The administrator can revoke a peer immediately, and the revocation survives a container restart. |
| F-5 | Server configuration and keys persist across container restarts and upgrades, using a mounted volume. |
| F-6 | The container starts automatically after a VPS reboot (`restart: unless-stopped`). |
| F-7 | Connected users can reach the approved internal services by IP (and by hostname if N-4 applies). |

## 7. Security Requirements

| # | Requirement |
|---|-------------|
| S-1 | Use a pre-shared key for each peer, on top of the key pair. |
| S-2 | Restrict what VPN clients can reach to the approved service IPs/ports, using firewall rules in the container or on the host. Access to the whole LAN is not allowed by default. |
| S-3 | If a management web UI is used (e.g. `wg-easy`), it must **not** be exposed to the internet. Access it only from the LAN or over the VPN, with a strong password. |
| S-4 | Deliver client configs over a secure channel, never plain email or chat. They contain private keys. |
| S-5 | Keep secrets (admin password, keys) in a `.env` file or mounted volume that is never committed to version control. |
| S-6 | Pin the Docker image to a specific version tag, and review and apply updates regularly. |
| S-7 | Open only UDP 51820 to the internet. No other ports on the VPS are exposed publicly for this service. |
| S-8 | Back up the server config/volume and store the backup securely. |

## 8. Client Requirements

- Users install the **official WireGuard client** (free) for Windows, macOS, Linux, iOS or Android, from https://www.wireguard.com/install/.
- **OpenVPN clients are not compatible** with WireGuard and are not supported.
- Users import their personal `.conf` file (laptops/desktops) or scan a QR code (phones), then switch the tunnel on.

## 9. Operational Procedures (to be documented)

- **Onboarding:** create the peer, deliver the config securely, confirm the user can reach the services.
- **Offboarding / lost device:** delete the peer, then confirm it can no longer connect.
- **Upgrades:** back up the volume, bump the pinned image tag, restart, then verify.
- **Disaster recovery:** restore the volume onto a new VPS. Update the port forward and DNS if the IP changed.

## 10. Deliverables

- `docker-compose.yml` for the WireGuard server.
- `.env.example` with every required variable (no real secrets).
- `.gitignore` excluding `.env` and the config/keys volume.
- Short admin README: deploy, add/revoke users, upgrade, backup/restore.
- One-page user guide: install the client, import the config, connect, troubleshoot.

## 11. Acceptance Criteria

1. From an external network (e.g. mobile hotspot), a test client connects and reaches each approved internal service.
2. With the VPN on, the client's general internet traffic does **not** go through the VPN (split tunnel verified).
3. The client cannot reach internal hosts or ports that are not on the approved list.
4. A revoked peer can no longer connect.
5. After a VPS reboot, the VPN comes back automatically and existing client configs still work.
6. The management UI (if used) is unreachable from the internet.

## 12. Open Decisions

| # | Question | Options / Default |
|---|----------|-------------------|
| D-1 | Which server image? | `wg-easy` (web UI for managing users; **recommended**) or `linuxserver/wireguard` (generates configs, no UI) |
| D-2 | Where is the VPS hosted? | Own hypervisor (router port forward) or cloud provider (security group rule) |
| D-3 | Public endpoint? | Static IP or DDNS hostname. Confirm there is no CGNAT. |
| D-4 | VPS private IP and LAN subnet(s)? | _TBD_ |
| D-5 | Which internal services (IP:port) must be reachable? | _TBD_ |
| D-6 | Internal DNS server for clients? | _TBD / not needed_ |
| D-7 | Who is the administrator responsible for onboarding/offboarding? | _TBD_ |
