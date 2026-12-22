# API TLS operations

The API and health service require TLS configuration at startup. Supply a PEM
certificate chain and its matching unencrypted PEM private key through these
environment variables:

| Variable | Value |
| --- | --- |
| `API_TLS_CERTIFICATE_CHAIN_FILE` | Path to the PEM server certificate followed by any required intermediate certificates. |
| `API_TLS_PRIVATE_KEY_FILE` | Path to the matching PEM private key. |

Keep the files outside the repository and provide them through the deployment
platform's approved secret or file-mount mechanism. Do not put certificate
private keys in source control, build artifacts, container layers, logs, or
support reports. The service checks that both files load before opening its
listener and requires TLS 1.2 or later. OpenSSL 3.x must be installed on the
service host and available as `openssl` on `PATH`; startup uses it to reject
expired or not-yet-valid certificates and mismatched private keys. Missing
OpenSSL or invalid certificate material prevents the listener from opening.

The operator must use a certificate whose Subject Alternative Name matches the
hostname clients use. Configure that hostname in the deployment's normal
service discovery and client settings; this document does not choose a
provider or production hostname. Configure renewal with the certificate
issuer or deployment process already selected by the operator. Replace the
certificate chain and private key as a matched pair, restart the service, and
verify the new chain, hostname, and expiry before routing traffic to it.

To validate a deployed endpoint, substitute its configured hostname and port:

```sh
openssl s_client -connect "${API_HOST}:${API_PORT}" \
  -servername "${API_HOST}" -verify_return_error </dev/null
```

Confirm the reported certificate dates and Subject Alternative Name, and that
the chain verifies successfully. Do not pass the private key to this command.

The `allowInsecureHttpForTests` option exists for isolated test fixtures only.
It requires an explicit caller opt-in and a loopback bind address; production
startup does not opt in.

## PostgreSQL connection TLS

The API server and the migration command use the same PostgreSQL TLS policy.
Set `APP_ENV` explicitly to `dev`, `test`, or `prod`, and set
`PGSSLMODE` explicitly. In production, the only accepted mode is
`verify-full`; provide `PGSSLROOTCERT_FILE` as a mounted path to the trusted
PEM CA certificate. The driver verifies the certificate chain and checks the
certificate name against `PGHOST`. Missing, unreadable, malformed, or
untrusted CA material, a hostname mismatch, and any production mode other than
`verify-full` prevent the database connection.

For isolated development or test environments, `disable` and `require` remain
available as explicit settings. `require` encrypts the connection but does
not verify the server certificate. `verify-full` is also available outside
production and requires `PGSSLROOTCERT_FILE`. Keep CA files outside the
repository and provide them through the deployment or test runner's file-mount
mechanism; do not put CA private keys in application configuration.
