#!/usr/bin/env bash
# ssh_check.sh - show an SSH server's host key types and key-exchange algorithms.
# Usage: ./ssh_check.sh host[:port]      (port defaults to 22)
# Read-only probe: no login is attempted and ~/.ssh/known_hosts is not touched.
# Needs: ssh, ssh-keyscan, ssh-keygen (OpenSSH client tools).
#
# Output:
#   host key types and sizes the server presents
#   key-exchange algorithms the server offers, and the one negotiated
#   host_key_flags: EDDSA, ECDSA_P256, RSA_LT_3072 (or '-')
#   pq_hybrid_kex_offered: yes / no / unknown
#     "yes" means a post-quantum hybrid such as mlkem768x25519-sha256 or
#     sntrup761x25519-sha512 is on the server's offered list.

set -u

target="${1:-}"
if [ -z "$target" ]; then
  echo "usage: $0 host[:port]" >&2
  exit 2
fi
host="${target%%:*}"
port="${target##*:}"
[ "$host" = "$port" ] && port=22

for cmd in ssh ssh-keyscan ssh-keygen; do
  command -v "$cmd" >/dev/null 2>&1 || { echo "missing tool: $cmd" >&2; exit 2; }
done

# 1) Host keys
keys="$(ssh-keyscan -T 5 -p "$port" -t rsa,ecdsa,ed25519 "$host" 2>/dev/null |
        ssh-keygen -l -f - 2>/dev/null)"

echo "== host keys"
if [ -z "$keys" ]; then
  echo "  none retrieved (host down, port closed, or not SSH)"
  flags="-"
else
  printf '%s\n' "$keys" | awk '{ t = $NF; gsub(/[()]/, "", t); print "  " t " " $1 " bits" }'
  flags="$(printf '%s\n' "$keys" | awk '
    { t = $NF; gsub(/[()]/, "", t); b = $1 + 0 }
    t == "ED25519"           { f["EDDSA"] = 1 }
    t == "ECDSA" && b == 256 { f["ECDSA_P256"] = 1 }
    t == "RSA" && b < 3072   { f["RSA_LT_3072"] = 1 }
    END {
      out = ""
      for (k in f) out = out (out == "" ? "" : "+") k
      print (out == "" ? "-" : out)
    }')"
fi

# 2) Key exchange (no authentication is attempted)
dbg="$(ssh -vv -o BatchMode=yes -o ConnectTimeout=5 \
          -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null \
          -o PreferredAuthentications=none -o PubkeyAuthentication=no \
          -p "$port" "$host" true 2>&1)"

offered="$(printf '%s\n' "$dbg" | awk '
  /peer server KEXINIT proposal/ { p = 1; next }
  p && /KEX algorithms:/ { sub(/.*KEX algorithms: */, ""); print; exit }')"
negotiated="$(printf '%s\n' "$dbg" | sed -n 's/.*kex: algorithm: *//p' | head -n 1)"

echo "== key exchange offered by server"
if [ -z "$offered" ]; then
  echo "  not captured"
  pq="unknown"
else
  printf '%s\n' "$offered" | tr ',' '\n' | sed 's/^/  /'
  if printf '%s' "$offered" | grep -qiE 'mlkem|sntrup'; then pq="yes"; else pq="no"; fi
fi
echo "== negotiated: ${negotiated:-not captured}"

echo "host_key_flags: $flags"
echo "pq_hybrid_kex_offered: $pq"
