import argparse
import hashlib
import ipaddress
import os
import socket
import ssl
import struct
import sys
import zlib

parser = argparse.ArgumentParser(description="Check DERP TLS, HTTP upgrade and STUN.")
parser.add_argument("host", type=ipaddress.IPv4Address, metavar="PUBLIC_IPV4")
parser.add_argument("tcp", type=int, metavar="TCP_PORT")
parser.add_argument("udp_port", type=int, metavar="UDP_PORT")
parser.add_argument("fingerprint", metavar="SHA256_HEX")
args = parser.parse_args()
host, tcp, udp_port = str(args.host), args.tcp, args.udp_port
fingerprint = args.fingerprint.lower()
if not all(1 <= port <= 65535 for port in (tcp, udp_port)):
    parser.error("ports must be in 1..65535")
if len(fingerprint) != 64 or any(char not in "0123456789abcdef" for char in fingerprint):
    parser.error("expected a 64-character hexadecimal SHA-256 fingerprint")
failed = False
try:
    context = ssl.SSLContext(ssl.PROTOCOL_TLS_CLIENT)
    context.check_hostname = False
    context.verify_mode = ssl.CERT_NONE
    with socket.create_connection((host, tcp), timeout=5) as conn:
        with context.wrap_socket(conn, server_hostname=host) as tls:
            actual_fingerprint = hashlib.sha256(tls.getpeercert(binary_form=True)).hexdigest()
            if actual_fingerprint != fingerprint:
                raise ValueError("TLS certificate fingerprint mismatch")
            tls.sendall(f"GET /derp HTTP/1.1\r\nHost: {host}:{tcp}\r\nConnection: Upgrade\r\nUpgrade: DERP\r\n\r\n".encode())
            with tls.makefile("rb") as response:
                status = response.readline(4096).split(maxsplit=2)
            if status[:2] != [b"HTTP/1.1", b"101"]:
                raise ValueError("Expected HTTP/1.1 101 from DERP")
            print("TLS fingerprint matched and DERP upgrade returned HTTP 101")
except Exception as exc:
    failed = True
    print("DERP probe:", repr(exc))
with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as udp:
    udp.settimeout(5)
    txid = os.urandom(12)
    request = struct.pack("!HHI", 1, 20, 0x2112A442) + txid + struct.pack("!HH8s", 0x8022, 8, b"tailnode")
    try:
        udp.connect((host, udp_port))
        udp.send(request + struct.pack("!HHI", 0x8028, 4, zlib.crc32(request) ^ 0x5354554E))
        data = udp.recv(1024)
        if data[:2] != b"\x01\x01" or data[8:20] != txid:
            raise ValueError("Unexpected STUN response")
        print("STUN binding response received")
    except Exception as exc:
        failed = True
        print("STUN probe:", repr(exc))

sys.exit(int(failed))
