#!/usr/bin/env bash
# Local end-to-end test of docker-compose.yml + firewall.sh against a simulated
# LAN (see compose.test.yml). Run it after changing either file or bumping the
# image tag. Needs Docker with the WireGuard kernel module, and free host ports
# 51820/udp and 51821/tcp.
#
#   tests/e2e.sh          run, then tear everything down
#   KEEP=1 tests/e2e.sh   leave the stack running for inspection
set -euo pipefail

cd "$(dirname "$0")/.."
dc() { docker compose -p vpn-e2e -f docker-compose.yml -f tests/compose.test.yml --env-file tests/test.env "$@"; }
api() { curl -fsS -u admin:e2e-test-password-not-secret "$@"; }
UI=http://127.0.0.1:51821

failures=0
pass() { echo "PASS  $*"; }
fail() { echo "FAIL  $*"; failures=$((failures + 1)); }
check() { local desc=$1; shift; if "$@"; then pass "$desc"; else fail "$desc"; fi; }

cleanup() { [ "${KEEP:-}" = 1 ] || dc down -v --remove-orphans >/dev/null 2>&1; }
trap cleanup EXIT

wait_for_ui() {
  for _ in $(seq 60); do
    curl -fsS -o /dev/null "$UI/api/information" 2>/dev/null && return 0
    sleep 1
  done
  echo "wg-easy UI did not come up"; dc logs wg-easy; exit 1
}

# Client helpers (run inside the client container).
vpn_up() { dc exec -T client sh -c 'wg-quick down wg0 >/dev/null 2>&1; wg-quick up wg0 >/dev/null 2>&1'; }
vpn_down() { dc exec -T client sh -c 'wg-quick down wg0 >/dev/null 2>&1 || true'; }
http_ok() { dc exec -T client curl -fs --max-time 4 -o /dev/null "http://$1"; }
http_blocked() { ! http_ok "$1"; }
internet_bypasses_vpn() { ! dc exec -T client ip route get 1.1.1.1 | grep -q wg0; }
svc1_saw_wg_easy_ip() {
  local ip; ip=$(dc exec -T wg-easy hostname -i | awk '{print $1}')
  dc logs svc1 | grep -q "$ip" && ! dc logs svc1 | grep -q '10\.8\.0\.'
}

echo "== Starting stack"
dc up -d --quiet-pull
wait_for_ui
until dc exec -T client test -f /ready 2>/dev/null; do sleep 1; done

echo "== Admin setup: PersistentKeepalive = 25 (README step)"
userconfig=$(api "$UI/api/admin/userconfig" | sed 's/"defaultPersistentKeepalive":[0-9]*/"defaultPersistentKeepalive":25/')
api -o /dev/null -H 'Content-Type: application/json' -d "$userconfig" "$UI/api/admin/userconfig"

echo "== Onboarding: create peer"
id=$(api -H 'Content-Type: application/json' -d '{"name":"e2e-alice","expiresAt":null}' "$UI/api/client" | sed 's/.*"clientId":\([0-9]*\).*/\1/')
conf=$(api "$UI/api/client/$id/configuration")
echo "$conf" | sed 's/\(PrivateKey\|PresharedKey\) = .*/\1 = <redacted>/'

check "config: AllowedIPs is the LAN subnet only (N-3)" grep -qx 'AllowedIPs = 10.77.0.0/24' <<<"$conf"
check "config: has a pre-shared key (S-1)" grep -q '^PresharedKey = .\+' <<<"$conf"
check "config: PersistentKeepalive = 25 (N-6)" grep -qx 'PersistentKeepalive = 25' <<<"$conf"
check "config: internal DNS server (N-4)" grep -qx 'DNS = 10.77.0.53' <<<"$conf"
check "config: endpoint uses port 51820" grep -qx 'Endpoint = host.docker.internal:51820' <<<"$conf"
check "config: no IPv6 address" grep -qx 'Address = 10.8.0.2/32' <<<"$conf"

# The test LAN has no DNS server, and the client image has no resolvconf.
grep -v '^DNS' <<<"$conf" | dc exec -T client sh -c 'umask 077; mkdir -p /etc/wireguard; cat > /etc/wireguard/wg0.conf'

echo "== Connected client"
vpn_up
check "approved service reachable (svc1:80) (AC-1)" http_ok 10.77.0.10:80
check "unapproved port blocked (svc1:8080) (AC-3)" http_blocked 10.77.0.10:8080
check "unapproved host blocked (svc2:80) (AC-3)" http_blocked 10.77.0.11:80
check "web UI blocked over the VPN (10.8.0.1:51821)" http_blocked 10.8.0.1:51821
check "split tunnel: internet route bypasses wg0 (AC-2)" internet_bypasses_vpn
check "service sees the wg-easy LAN IP, not the VPN IP (NAT)" svc1_saw_wg_easy_ip

echo "== Container restart (F-5, AC-5)"
dc restart wg-easy >/dev/null
wait_for_ui
vpn_up
check "same client config works after restart" http_ok 10.77.0.10:80
check "allowlist still enforced after restart" http_blocked 10.77.0.11:80
check "allowlist rules not duplicated after restart" \
  test "$(dc exec -T wg-easy iptables -S FORWARD | grep -c VPN_ALLOWLIST)" = 1

echo "== Container recreate, as after an upgrade or reboot (F-5, F-6)"
dc up -d --force-recreate wg-easy >/dev/null 2>&1
wait_for_ui
vpn_up
check "same client config works after recreate" http_ok 10.77.0.10:80
check "restart policy is unless-stopped (F-6)" \
  test "$(docker inspect -f '{{.HostConfig.RestartPolicy.Name}}' "$(dc ps -q wg-easy)")" = unless-stopped

echo "== Offboarding: delete peer (F-4, AC-4)"
api -o /dev/null -X DELETE "$UI/api/client/$id"
check "revoked peer is cut off immediately" http_blocked 10.77.0.10:80
dc restart wg-easy >/dev/null
wait_for_ui
vpn_up
check "revoked peer still cut off after restart" http_blocked 10.77.0.10:80
vpn_down

echo
if [ "$failures" -eq 0 ]; then echo "All checks passed."; else echo "$failures check(s) failed."; exit 1; fi
