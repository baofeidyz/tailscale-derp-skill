#!/usr/bin/env bash
set -euo pipefail
stage=$1 tcp=$2 udp=$3 ip=$4 version=$5
unit=/etc/systemd/system/derper.service
socket=/run/tailscale/tailscaled.sock
cert="/var/lib/derper/certs/$ip.crt"
bin=/usr/local/libexec/tailscale-derp
[[ $(id -u) == 0 ]]
if [[ $stage == prepare ]]; then
  if [[ -e $unit || -e /etc/systemd/system/tailscaled.service ]] ||
     systemctl cat derper.service >/dev/null 2>&1 ||
     systemctl cat tailscaled.service >/dev/null 2>&1; then
    echo 'Existing service detected. Inspect and adapt the deployment in place.' >&2
    exit 1
  fi
  if [[ -n $(ss -Hltn "sport = :$tcp") || -n $(ss -Hlun "sport = :$udp") ]]; then
    echo "Requested port is already in use." >&2
    exit 1
  fi
  command -v go >/dev/null || { echo 'Install a compatible Go toolchain first.' >&2; exit 1; }
  build=$(mktemp -d /var/tmp/tailscale-derp.XXXXXXXX)
  trap 'rm -rf -- "$build"' EXIT
  TMPDIR="$build" GOBIN="$build" CGO_ENABLED=0 go install \
    "tailscale.com/cmd/derper@$version"
  TMPDIR="$build" GOBIN="$build" CGO_ENABLED=0 go install \
    "tailscale.com/cmd/tailscaled@$version"
  TMPDIR="$build" GOBIN="$build" CGO_ENABLED=0 go install \
    "tailscale.com/cmd/tailscale@$version"
  install -d "$bin"
  install -m 0755 "$build/derper" "$build/tailscaled" "$build/tailscale" "$bin/"
  cat > /etc/systemd/system/tailscaled.service <<UNIT
[Unit]
Description=Tailscale node for DERP client verification
Wants=network-online.target
After=network-online.target

[Service]
RuntimeDirectory=tailscale
StateDirectory=tailscale
StateDirectoryMode=0700
ExecStart=$bin/tailscaled --state=/var/lib/tailscale/tailscaled.state --socket=$socket --tun=userspace-networking
Restart=on-failure

[Install]
WantedBy=multi-user.target
UNIT
  cat > "$unit" <<UNIT
[Unit]
Description=Tailscale DERP relay
Requires=tailscaled.service
After=tailscaled.service

[Service]
DynamicUser=yes
StateDirectory=derper
StateDirectoryMode=0700
ExecStart=$bin/derper -a :$tcp -http-port=-1 -hostname=$ip -certmode=manual -certdir=/var/lib/derper/certs -c=/var/lib/derper/derper.key -stun-port=$udp -verify-clients -socket=$socket
Restart=on-failure
RestartSec=5s
AmbientCapabilities=CAP_NET_BIND_SERVICE
CapabilityBoundingSet=CAP_NET_BIND_SERVICE
NoNewPrivileges=yes
ProtectHome=yes
PrivateTmp=yes

[Install]
WantedBy=multi-user.target
UNIT
  systemctl daemon-reload
  systemctl enable --now tailscaled
  echo "Log in using: $bin/tailscale --socket=$socket up --hostname=custom-derp"
  exit
fi

if ! grep -Fqx "ExecStart=$bin/derper -a :$tcp -http-port=-1 -hostname=$ip -certmode=manual -certdir=/var/lib/derper/certs -c=/var/lib/derper/derper.key -stun-port=$udp -verify-clients -socket=$socket" "$unit"; then
  echo "DERP unit is missing or does not match the requested IP and ports." >&2
  exit 1
fi

if [[ $stage == enable ]]; then
  "$bin/tailscale" --socket="$socket" status --json |
    python3 -c 'import json,sys; sys.exit(None if json.load(sys.stdin)["BackendState"] == "Running" else "Log tailscaled into the tailnet first")'
  systemctl enable --now derper
fi

systemctl is-active --quiet derper
systemctl is-active --quiet tailscaled
grep -q -- " -verify-clients " <<< "$(systemctl show derper -p ExecStart --value)"
for attempt in {1..20}; do
  [[ ! -s $cert ]] || break
  sleep 1
done
fingerprint=$(openssl x509 -in "$cert" -outform DER | openssl dgst -sha256 -r | cut -d ' ' -f1)
python3 - "$ip" "$tcp" "$udp" "$fingerprint" <<'PY'
import json, sys
ip, tcp, udp, fingerprint = sys.argv[1:]
region = 901
node = dict(Name="901a", RegionID=region, HostName=ip, IPv4=ip, IPv6="none",
            DERPPort=int(tcp), STUNPort=int(udp), CertName="sha256-raw:" + fingerprint)
print(json.dumps({"derpMap": {"OmitDefaultRegions": False, "Regions": {
    str(region): dict(RegionID=region, RegionCode="custom-derp",
                      RegionName="Custom DERP", Nodes=[node])
}}}, indent=2))
PY
