#!/usr/bin/env bash
# pq_sweep.sh - report TLS key-exchange group and certificate key type per target.
# Usage: ./pq_sweep.sh targets.txt [parallelism]
#   targets.txt: one host:port per line (blank lines and # comments ignored)
# Output: CSV on stdout: target,hybrid_x25519mlkem768,default_group,cert_key
# Needs OpenSSL 3.5+ for the hybrid test (set OPENSSL=/path/to/openssl to override).

set -u

OPENSSL="${OPENSSL:-openssl}"
TARGETS="${1:-}"
PAR="${2:-8}"

if [ -z "$TARGETS" ] || [ ! -r "$TARGETS" ]; then
  echo "usage: $0 targets.txt [parallelism]" >&2
  exit 2
fi

ver="$("$OPENSSL" version | awk '{print $2}')"
major="${ver%%.*}"
minor="${ver#*.}"; minor="${minor%%.*}"
if [ "$major" -lt 3 ] || { [ "$major" -eq 3 ] && [ "$minor" -lt 5 ]; }; then
  echo "WARNING: OpenSSL $ver has no ML-KEM; hybrid column will read CLIENT_UNSUPPORTED" >&2
  CLIENT_OK=0
else
  CLIENT_OK=1
fi

probe() {
  target="$1"
  host="${target%%:*}"
  port="${target##*:}"
  [ "$host" = "$port" ] && port=443

  # 1) Offer ONLY the hybrid group.
  if [ "$CLIENT_OK" -eq 1 ]; then
    out="$(timeout 15 "$OPENSSL" s_client -connect "$host:$port" -servername "$host" \
            -groups X25519MLKEM768 -brief </dev/null 2>&1)"
    if printf '%s' "$out" | grep -q 'Negotiated TLS1.3 group: X25519MLKEM768'; then
      hybrid="YES"
    else
      hybrid="NO"
    fi
  else
    hybrid="CLIENT_UNSUPPORTED"
  fi

  # 2) Default offer: what does the server pick on its own?
  out="$(timeout 15 "$OPENSSL" s_client -connect "$host:$port" -servername "$host" \
          -brief </dev/null 2>&1)"
  grp="$(printf '%s' "$out" | sed -n 's/^Negotiated TLS1.3 group: *//p' | head -n1)"
  [ -z "$grp" ] && grp="none_or_tls12"

  # 3) Leaf certificate key type.
  keytype="$(timeout 15 "$OPENSSL" s_client -connect "$host:$port" -servername "$host" \
              </dev/null 2>/dev/null | "$OPENSSL" x509 -noout -text 2>/dev/null |
              awk '/Public Key Algorithm/ {a=$NF} /ASN1 OID/ {o=$NF} /Public-Key:/ {k=$0}
                   END { if (o != "") print o; else if (a != "") print a; else print "unknown" }')"
  [ -z "$keytype" ] && keytype="unknown"

  printf '%s,%s,%s,%s\n' "$target" "$hybrid" "$grp" "$keytype"
}

export -f probe
export OPENSSL CLIENT_OK

echo "target,hybrid_x25519mlkem768,default_group,cert_key"
grep -v -e '^[[:space:]]*#' -e '^[[:space:]]*$' "$TARGETS" |
  xargs -P "$PAR" -I{} bash -c 'probe "$1"' _ {}
