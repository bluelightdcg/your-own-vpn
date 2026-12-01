#!/bin/sh
# Restricts VPN clients to the approved services in ALLOWED_SERVICES, then
# execs the given command (wg-easy). Runs inside the container at every start,
# before the WireGuard interface comes up, so the VPN never runs unfiltered.
#
# ALLOWED_SERVICES is a comma-separated list of DEST[:PORT[/PROTO]] entries.
# DEST is an IP or CIDR. PROTO is tcp or udp; both are allowed if it is omitted.
# An entry without a port allows all traffic to DEST.
#   ALLOWED_SERVICES=10.20.0.10:443/tcp, 10.20.0.11:53/udp, 10.20.0.12
#
# Everything else arriving from VPN clients (wg0) is dropped: other LAN hosts
# and ports, the VPS itself, other VPN clients, and the wg-easy web UI.
set -eu

chain=VPN_ALLOWLIST

iptables -N "$chain" 2>/dev/null || iptables -F "$chain"

for entry in $(echo "$ALLOWED_SERVICES" | tr ',' ' '); do
  dest=${entry%%:*}
  case $entry in
    *:*/*) port=${entry#*:}; protos=${port#*/}; port=${port%/*} ;;
    *:*)   port=${entry#*:}; protos="tcp udp" ;;
    *)     port= ;;
  esac

  if [ -z "$port" ]; then
    iptables -A "$chain" -d "$dest" -j ACCEPT
  else
    for proto in $protos; do
      iptables -A "$chain" -d "$dest" -p "$proto" --dport "$port" -j ACCEPT
    done
  fi
  echo "firewall.sh: allowing VPN clients to $entry"
done
iptables -A "$chain" -j DROP

iptables -C FORWARD -i wg0 -j "$chain" 2>/dev/null || iptables -I FORWARD 1 -i wg0 -j "$chain"
iptables -C INPUT -i wg0 -j DROP 2>/dev/null || iptables -I INPUT 1 -i wg0 -j DROP

exec "$@"
