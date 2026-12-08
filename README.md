# pq-tls-sweep

Three small, independent bash checks for post-quantum readiness:

| script | checks |
|---|---|
| `pq_sweep.sh` | whether TLS servers negotiate the hybrid key exchange X25519MLKEM768 |
| `chain_check.sh` | key type, signature algorithm and expiry of every certificate in a server's TLS chain |
| `ssh_check.sh` | an SSH server's host key types and key-exchange algorithms |

They are separate on purpose: TLS key exchange, certificate chains and SSH use
different keys and different protocols, so one result says nothing about the
others.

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

## chain_check.sh: certificate chains

```bash
./chain_check.sh example.com:443
```

Prints one row per certificate the server sends (depth 0 is the leaf):

```
depth | public_key | signature | not_after
```

Look for `prime256v1` (P-256), `ED25519`/`ED448`, and RSA keys under 3072 bits.
The CA and intermediate certificates (depth 1 and up) matter as much as the
leaf. The script shows what the server sends; it does not validate the chain or
read your client trust store, and a root is often not sent at all.

## ssh_check.sh: SSH host keys and key exchange

```bash
./ssh_check.sh example.com:22
```

Prints the host key types and sizes, the key-exchange algorithms the server
offers, the one negotiated, and two summary lines:

- `host_key_flags`: `EDDSA`, `ECDSA_P256`, `RSA_LT_3072`, or `-`
- `pq_hybrid_kex_offered`: `yes` if a hybrid such as `mlkem768x25519-sha256` or
  `sntrup761x25519-sha512` is offered, `no`, or `unknown` if the offer could
  not be captured

It is a read-only probe: no login is attempted and `known_hosts` is untouched.
It needs the OpenSSH client tools. The key-exchange parsing reads `ssh -vv`
debug output, whose wording can vary between OpenSSH versions, so confirm it on a
host you know before relying on the results. Manual equivalents:

```bash
ssh -Q kex | grep -iE 'mlkem|sntrup'                     # what YOUR client supports
ssh-keyscan -t rsa,ecdsa,ed25519 host | ssh-keygen -lf -  # a server's host keys
sudo sshd -T | grep -iE '^(kexalgorithms|hostkeyalgorithms)'  # on the server itself
```

## Limits

- `pq_sweep.sh` tests TLS key exchange only. Certificates are covered by
  `chain_check.sh` and SSH by `ssh_check.sh`.
- A `NO` can also come from a middlebox, load balancer, or older TLS library in
  front of the service.

## Responsible use

Only scan systems you own or have written permission to test. Keep
`targets.txt` and report files out of version control; they contain host names.
