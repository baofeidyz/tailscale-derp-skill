#!/usr/bin/env bash
set -euo pipefail

if [[ $# != 6 || ! $1 =~ ^(prepare|enable|check)$ ]]; then
  echo "Usage: $0 {prepare|enable|check} SSH_TARGET TCP_PORT UDP_PORT PUBLIC_IPV4 TAILSCALE_VERSION" >&2
  exit 2
fi
stage=$1 target=$2 tcp=$3 udp=$4 ip=$5 version=$6
if [[ ! $target =~ ^[a-zA-Z0-9_][a-zA-Z0-9_.@-]*$ ]]; then
  echo "Expected an SSH alias or user@host." >&2
  exit 2
fi
if [[ ! $version =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "Expected a stable Tailscale tag in vMAJOR.MINOR.PATCH format." >&2
  exit 2
fi
python3 - "$tcp" "$udp" "$ip" <<'PY_ARGS'
import ipaddress
import re
import sys

for port in sys.argv[1:3]:
    if not re.fullmatch(r"[1-9][0-9]{0,4}", port) or int(port) > 65535:
        sys.exit("Expected TCP and UDP ports in 1..65535 without leading zeros.")
try:
    address = ipaddress.IPv4Address(sys.argv[3])
except ValueError:
    sys.exit("Expected a public IPv4 address.")
if not address.is_global or address.is_multicast:
    sys.exit("Expected a public unicast IPv4 address.")
PY_ARGS
echo "Cloud security group ingress: TCP $tcp (DERP), UDP $udp (STUN)." >&2
ssh -o BatchMode=yes -- "$target" "bash -s -- $stage $tcp $udp $ip $version" < "$(dirname "$0")/remote.sh"
