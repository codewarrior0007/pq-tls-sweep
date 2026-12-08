#!/usr/bin/env bash
# chain_check.sh - list every certificate a TLS server sends, with key type,
# signature algorithm and expiry, so P-256 / EdDSA / weak chains stand out.
# Usage: ./chain_check.sh host[:port]      (port defaults to 443)
# Output columns: depth | public_key | signature | not_after
#   depth 0 = leaf; higher numbers are intermediates (and a root if the server sends it)
# Uses OPENSSL env var if set (default: openssl). Works on OpenSSL 3.x.

set -u
OPENSSL="${OPENSSL:-openssl}"
target="${1:-}"
if [ -z "$target" ]; then
  echo "usage: $0 host[:port]" >&2
  exit 2
fi
host="${target%%:*}"
port="${target##*:}"
[ "$host" = "$port" ] && port=443

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

timeout 15 "$OPENSSL" s_client -connect "$host:$port" -servername "$host" -showcerts \
  </dev/null 2>/dev/null |
  awk -v d="$tmp" '
    /-----BEGIN CERTIFICATE-----/ { n++; f = sprintf("%s/c%02d.pem", d, n); inc = 1 }
    inc { print > f }
    /-----END CERTIFICATE-----/ { inc = 0; close(f) }'

found=0
depth=0
echo "depth | public_key | signature | not_after"
for f in "$tmp"/c*.pem; do
  [ -e "$f" ] || break
  found=1
  txt="$("$OPENSSL" x509 -in "$f" -noout -text 2>/dev/null)"
  key="$(printf '%s\n' "$txt" | awk '
    /Public Key Algorithm:/ { a = $NF }
    /Public-Key: \([0-9]+ bit\)/ { k = $0; gsub(/[^0-9]/, "", k) }
    /ASN1 OID:/             { o = $NF }
    END {
      if (o != "")      print a "/" o
      else if (k != "") print a "/" k "bit"
      else              print a
    }')"
  sig="$(printf '%s\n' "$txt" | awk '/Signature Algorithm:/ { print $NF; exit }')"
  exp="$("$OPENSSL" x509 -in "$f" -noout -enddate 2>/dev/null | sed 's/^notAfter=//')"
  printf '%s | %s | %s | %s\n' "$depth" "${key:-unknown}" "${sig:-unknown}" "${exp:-unknown}"
  depth=$((depth + 1))
done

if [ "$found" -eq 0 ]; then
  echo "no certificates retrieved from $target" >&2
  exit 1
fi
