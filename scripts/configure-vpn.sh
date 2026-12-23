#!/usr/bin/env bash
# Run on the authorized Ubuntu VPN appliance after installing strongswan-swanctl,
# charon-systemd and nftables from the approved package source.
set -euo pipefail
umask 077

if [[ $EUID -ne 0 || $# -lt 4 ]]; then
    printf 'Usage as root: %s <gateway-ip> <appliance-public-ip> <root-only-key-file> <migration-on|migration-off> [--egress-json <file> | <approved-https-cidr> ...]\n' "$0" >&2
    exit 2
fi

gateway_ip=$1
appliance_public_ip=$2
key_file=$3
migration=$4
shift 4

[[ $migration == migration-on || $migration == migration-off ]]
[[ -f $key_file && ! -L $key_file && $(stat -c '%u:%a' "$key_file") == 0:600 ]]
key=$(<"$key_file")
[[ $key =~ ^[A-Za-z0-9_-]{32,128}$ ]]
egress_rules=$(python3 - "$gateway_ip" "$appliance_public_ip" "$@" <<'PY'
import ipaddress
import json
import sys

for address in sys.argv[1:3]:
    if not ipaddress.IPv4Address(address).is_global:
        raise SystemExit("A VPN peer address must be public IPv4.")
sources = {"source_app": "10.24.0.10", "source_sql": "10.24.1.10"}
kms = {"20.118.99.224/32", "40.83.235.53/32"}
args = sys.argv[3:]
if args[:1] == ["--egress-json"]:
    if len(args) != 2:
        raise SystemExit("Provide one reviewed Terraform egress manifest.")
    with open(args[1], encoding="utf-8-sig") as file:
        entries = json.load(file)
    if not isinstance(entries, list):
        raise SystemExit("The egress manifest must contain a list of rules.")
else:
    entries = [
        {"vm": vm, "source": ip, "port": "443", "destinations": args}
        for vm, ip in sources.items()
    ]
    entries.append({"vm": "source_sql", "source": sources["source_sql"], "port": "1688", "destinations": sorted(kms)})

forward = []
nat = []
for entry in entries:
    vm = entry["vm"]
    source = entry["source"]
    port = entry["port"]
    destinations = entry["destinations"]
    if vm not in sources or source != sources[vm] or port not in {"80", "443", "1688"}:
        raise SystemExit("Unexpected egress source or port.")
    if port != "443" and vm != "source_sql":
        raise SystemExit("Only the Windows source may use HTTP or KMS egress.")
    if port == "1688" and set(destinations) != kms:
        raise SystemExit("KMS destinations must match the approved Azure Global peers.")
    networks = [ipaddress.IPv4Network(value) for value in destinations]
    for network in networks:
        if network.prefixlen < 8 or not (network.network_address.is_global and network.broadcast_address.is_global):
            raise SystemExit("Specify approved public destination CIDRs.")
    if networks:
        peers = ", ".join(str(network) for network in networks)
        match = f"ip saddr {source} ip daddr {{{peers}}} tcp dport {port}"
        forward.append(f'{match} ct mark set 0x24 accept')
        nat.append(f'{match} snat to 10.24.2.10')
print("; ".join(forward))
print("; ".join(nat))
PY
)
forward_egress=$(sed -n '1p' <<<"$egress_rules")
nat_egress=$(sed -n '2p' <<<"$egress_rules")

install -d -m 0700 /etc/swanctl/conf.d /etc/p24
cat >/etc/swanctl/conf.d/p24.conf <<EOF
connections {
    p24 {
        version = 2
        local_addrs = 10.24.2.10
        remote_addrs = $gateway_ip
        proposals = aes256-sha256-modp2048
        encap = yes
        mobike = no
        dpd_delay = 30s
        local {
            auth = psk
            id = $appliance_public_ip
        }
        remote {
            auth = psk
            id = $gateway_ip
        }
        children {
            p24 {
                local_ts = 0.0.0.0/0
                remote_ts = 0.0.0.0/0
                if_id_in = 24
                if_id_out = 24
                esp_proposals = aes256-sha256-modp2048
                rekey_time = 3300s
                life_time = 3600s
                start_action = start
                dpd_action = restart
            }
        }
    }
}
secrets {
    ike-p24 {
        id-1 = $appliance_public_ip
        id-2 = $gateway_ip
        secret = "$key"
    }
}
EOF
unset key

sql_rule=
if [[ $migration == migration-on ]]; then
    sql_rule='oifname "p24-xfrm" ip saddr 10.24.1.10 ip daddr 10.24.48.10 tcp dport 1433 ct mark set 0x24 accept'
else
    sql_rule='ip saddr 10.24.48.10 ip daddr 10.24.1.10 tcp sport 1433 drop'
fi
cat >/etc/p24/vpn.nft <<EOF
add table inet p24_vpn
delete table inet p24_vpn
table inet p24_vpn {
  chain input {
    type filter hook input priority 0; policy drop;
    iifname "lo" accept
    ct state invalid drop
    udp dport {500, 4500} ip saddr != $gateway_ip limit rate 6/minute burst 10 packets log prefix "p24-ike-denied "
    udp dport {500, 4500} ip saddr != $gateway_ip counter drop
    udp dport {500, 4500} ip saddr $gateway_ip ct state new limit rate 6/minute burst 10 packets log prefix "p24-ike-peer "
    udp dport {500, 4500} ip saddr $gateway_ip counter accept
    ct direction reply ct state established,related accept
    ip saddr 168.63.129.16 udp sport 67 udp dport 68 accept
  }
  chain forward {
    type filter hook forward priority 0; policy drop;
    ct state invalid drop
    ip daddr {10.24.16.0/20, 10.24.32.0/20, 10.24.48.0/20} oifname != "p24-xfrm" drop
    $sql_rule
    ct direction reply ct state established,related ct mark 0x24 accept
    oifname "p24-xfrm" ip saddr 10.24.0.10 ip daddr 10.24.32.10 tcp dport 443 ct mark set 0x24 accept
    oifname "p24-xfrm" ip saddr 10.24.0.10 ip daddr 10.24.16.132 meta l4proto {tcp, udp} th dport 53 ct mark set 0x24 accept
    iifname "p24-xfrm" ip saddr 10.24.16.144/28 ip daddr 10.24.0.10 meta l4proto {tcp, udp} th dport 53 ct mark set 0x24 accept
    $forward_egress
  }
  chain postrouting {
    type nat hook postrouting priority srcnat; policy accept;
    oifname "p24-xfrm" return
    $nat_egress
  }
}
EOF

cat >/etc/p24/configure-vpn-routes.sh <<'EOF'
#!/bin/sh
set -eu
sysctl -w net.ipv4.ip_forward=0
uplink=$(ip -o -4 addr show | awk '{ split($4, address, "/"); if (address[1] == "10.24.2.10") { print $2; exit } }')
test -n "$uplink"
nft -f /etc/p24/vpn.nft
if ! ip link show p24-xfrm >/dev/null 2>&1; then
    ip link add p24-xfrm type xfrm dev "$uplink" if_id 24
fi
ip link set p24-xfrm mtu 1400 up
for prefix in 10.24.16.0/20 10.24.32.0/20 10.24.48.0/20; do
    ip route replace blackhole "$prefix" metric 32760
    ip route replace "$prefix" dev p24-xfrm metric 50
done
sysctl -w net.ipv4.ip_forward=1
EOF

cat >/etc/systemd/system/p24-vpn-routing.service <<'EOF'
[Unit]
Description=P24 VPN routing and host firewall
Wants=network-online.target
After=network-online.target
Before=strongswan.service
[Service]
Type=oneshot
ExecStart=/bin/sh /etc/p24/configure-vpn-routes.sh
ExecStop=/usr/sbin/sysctl -w net.ipv4.ip_forward=0
RemainAfterExit=yes
[Install]
WantedBy=multi-user.target
EOF
install -d -m 0755 /etc/systemd/system/strongswan.service.d
cat >/etc/systemd/system/strongswan.service.d/p24-routing.conf <<'EOF'
[Unit]
Requires=p24-vpn-routing.service
After=p24-vpn-routing.service
EOF

nft --check -f /etc/p24/vpn.nft
printf '%s\n' 'net.ipv4.ip_forward = 0' >/etc/sysctl.d/99-p24-forwarding.conf
systemctl daemon-reload
systemctl enable p24-vpn-routing.service strongswan.service
systemctl restart p24-vpn-routing.service
systemctl restart strongswan.service
