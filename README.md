# pq-tls-sweep

A small bash script that checks whether TLS servers will negotiate the
post-quantum hybrid key exchange **X25519MLKEM768**, and what key type their
leaf certificate uses.

## What it reports

CSV with one row per target:

| column | meaning |
|---|---|
| `target` | the `host:port` that was tested |
| `hybrid_x25519mlkem768` | `YES` if a handshake offering *only* X25519MLKEM768 succeeds, `NO` if not, `CLIENT_UNSUPPORTED` if your OpenSSL is too old |
| `default_group` | the key-exchange group the server picks on its own |
| `cert_key` | leaf certificate key type (for example `prime256v1` = P-256) |

## Requirements

- bash, `xargs`, `awk`, `sed`, `timeout` (Linux or WSL)
- **OpenSSL 3.5 or newer** for the hybrid test. Older versions have no ML-KEM, so
  the script reports `CLIENT_UNSUPPORTED` instead of a false `NO`.

Check your build:

```bash
openssl version
openssl list -kem-algorithms    # should include X25519MLKEM768
```

If your system OpenSSL is older, build 3.5 LTS (or newer) into your home
directory and point the script at it with `OPENSSL=`:

```bash
OPENSSL=$HOME/opt/openssl35/bin/openssl ./pq_sweep.sh targets.txt 4
```

## Usage

```bash
cp targets.example.txt targets.txt     # then edit with your own targets
./pq_sweep.sh targets.txt 4 > report.csv
```

The second argument is the number of parallel probes (default 8). Use a low
number on small machines.

**Always run a positive control first**: scan one public site known to support
the hybrid and confirm it returns `YES`. If it does not, fix the scanner
before trusting any other result.

## Single-host manual check

```bash
openssl s_client -connect example.com:443 -servername example.com \
  -groups X25519MLKEM768 -brief </dev/null
```

Look for `Negotiated TLS1.3 group: X25519MLKEM768`.

## Limits

- Tests TLS key exchange only. It does not test signatures or certificate chains
  beyond reporting the leaf key type.
- SSH is separate: its hybrids have different names (for example
  `mlkem768x25519-sha256`). Check with `ssh -Q kex`.
- A `NO` can also come from a middlebox, load balancer, or older TLS library in
  front of the service.

## Responsible use

Only scan systems you own or have written permission to test. Keep
`targets.txt` and report files out of version control; they contain host names.
