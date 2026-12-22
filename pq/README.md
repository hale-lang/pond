# pond/pq — Postgres driver

> **Requires hale v0.40.0 or later** for `tls_options`
> (`std::io::tls::Options`, hale RFC #2298 P2; 2026-12-06).

Suggested import alias: **`pq`**

```hale
import "vendor/pond/db" as db;     // vendor both — no transitive deps in v1
import "vendor/pond/pq" as pq;
```

A Postgres driver speaking the **pgwire v3** wire protocol directly
over TCP (no libpq). Structurally satisfies `db::DbDriver`, so it
drops into any consumer written against the interface.

**Auth:** trust and **SCRAM-SHA-256** (RFC 5802 / 7677), with
SCRAM-SHA-256-PLUS channel binding when asked (`channel_binding`, below).
The password is **never a bare String param**: `PgConn` and `PgPool` take
`credential: std::secret::Credential` (default `std::secret::Credential { }`,
which is not `ready()`), naming where the password comes from —
`std::secret::Credential { env_var: "PGPASSWORD" }` or
`std::secret::Credential { vault: "pg-password" }` (a `std::secret` vault
entry, `HALE_VAULT_DIR` or `HALE_VAULT_ADDR`) — and the program never
holds it. It is revealed only into the SCRAM exchange, in the statement
that sends it (`@secret`), once per connection. A credential that is not
`ready()` (no source, or a vault entry that is not there) opens as
**trust**: the password presented is empty, which a server that asks for
one refuses (`auth_failed`). A server that asks for none (trust) accepts
the connection whatever the credential holds. MD5 is not supported. See
`examples/pgwire-roundtrip/` for a live round-trip against both.

**TLS:** the `sslmode` param is the `pq::SslMode` enum
(`pq::SslMode::Disable` | `Prefer` | `Require` | `VerifyFull`, wire
spellings `disable`/`prefer`/`require`/`verify-full` for a config file or
CLI: `pq::SslMode::parse(s)` / `pq::SslMode::name(v)`), and negotiates TLS
via the pgwire SSLRequest before the auth handshake:

| `SslMode`     | behaviour                                              |
|---------------|--------------------------------------------------------|
| `Disable`     | never negotiate; dial plaintext                        |
| `Prefer` (default) | TLS if the server offers it, else plaintext       |
| `Require`     | encrypt, **no** cert verification; fail if TLS refused |
| `VerifyFull`  | encrypt **and** verify hostname + chain vs system CAs  |

The default `Prefer` is opportunistic (libpq's default): existing
plaintext consumers keep working, TLS-capable servers get encryption
automatically. `Require` is the sorcery-fleet posture against AWS RDS
(whose CA is not in system trust stores). `VerifyFull` requires the
server's CA to be installed in the container's system trust store
(`SSL_CTX_set_default_verify_paths`), unless `tls_options.ca_file` names
the CA to verify against instead (libpq's `sslrootcert`). Only
`VerifyFull` verifies against `ca_file`. Under `Require` (and `Prefer`)
the file is still loaded when set, and must be a readable PEM CA or the
handshake fails, but nothing is verified against it. libpq's `require`
with a root certificate verifies the chain (as `verify-ca`); pq has no
verify-ca mode, so a port of `sslmode=require sslrootcert=...` is either
`Require` (no verification) or `VerifyFull`, which also checks the
server's name: a connection by IP address, or to a host whose
certificate names it otherwise, then fails. An `sslmode` string that is
none of the four is refused by `pq::SslMode::parse` (there is no enum
value for it to become).

**TLS options:** `tls_options: std::io::tls::Options` (on `PgConn` and
`PgPool`) is what the upgrade is made with: `groups` (OpenSSL group
names; by default `X25519MLKEM768:X25519:P-256`, the hybrid post-quantum
exchange first where the linked OpenSSL has it, 3.5 or later, and
dropped where it does not), `min_version` (`"1.2"` here, as before),
`ca_file` (sslrootcert), `client_cert` / `client_key` (sslcert /
sslkey, for a server with `clientcert=verify-ca`) and `alpn`. A failed
handshake's error (`db::DbErrKind::Tls`) says why, as the runtime does. The
server picks the group. Postgres 17 and earlier offer one curve,
`ssl_ecdh_curve` (P-256 by default), which cannot name a hybrid group;
one set to a curve pq does not offer (P-384, say) refuses pq's default
list. The hybrid exchange needs Postgres 18 or later with `ssl_groups`
naming it, on an OpenSSL that has it (`tests/tls_live.sh` sets
`X25519MLKEM768:X25519:prime256v1`).

**Channel binding:** the `channel_binding` param is the
`pq::ChannelBinding` enum (`Disable` (default) | `Prefer` | `Require`,
wire spellings `disable`/`prefer`/`require` via
`pq::ChannelBinding::parse(s)` / `pq::ChannelBinding::name(v)`), libpq's:
it binds SCRAM to the TLS channel with SCRAM-SHA-256-PLUS
(tls-server-end-point, RFC 5929): the server certificate's SHA-256
(`std::io::tls::peer_cert_sha256`).

| `ChannelBinding` | behaviour                                              |
|-------------------|--------------------------------------------------------|
| `Disable` (default) | plain SCRAM-SHA-256, as before                     |
| `Prefer`          | over TLS, -PLUS when the server offers it; else SCRAM with `y,,` (the client could bind, so a stripped -PLUS is caught) |
| `Require`         | -PLUS or fail closed: no TLS, no -PLUS offered, or no SCRAM at all (trust) is refused; `SslMode::Disable` is a config error |

A server certificate signed with SHA-384 or SHA-512 would need that hash
for its binding, which hale does not expose: its exchange fails under
`Prefer` or `Require` (`db::DbErrKind::AuthFailed`, "channel binding check failed";
`FRICTION.log § pond/pq`). That is common: an ECDSA certificate from
Let's Encrypt (certbot's default since 2.0) is signed with SHA-384 by its
ECDSA intermediates. So unlike libpq's, pq's `ChannelBinding::Prefer` is
not a safe default to turn on everywhere: use it, or `Require`, against
a server whose certificate you know is signed with SHA-256. `tests/tls_live.sh`
runs `tests/tls_live_test.hl` against a Postgres of its own with a
throwaway CA and client certificates required.

> **`Prefer` diverges from libpq on a broken handshake (deliberate).**
> libpq's `prefer` falls back to plaintext on *any* TLS failure —
> including a handshake that fails *after* the server answered `'S'`
> (TLS offered). pq's `Prefer` matches libpq on the `'N'` path (server
> has no TLS → fall back to plaintext) but is **stricter on a post-`'S'`
> handshake failure: it fails closed** (`db::DbErrKind::Tls`) instead of
> downgrading. Rationale: once the server has said `'S'`, a handshake
> that then breaks is anomalous — the plaintext-capable path is already
> behind us, so a fallback here would mask active MITM interference
> (a stripped/tampered handshake) rather than paper over a
> merely-plaintext server. libpq's fallback there is a *compatibility*
> behavior, not a security feature; pq chooses fail-closed. If strict
> libpq parity is required, the plaintext-retry fallback can be added as
> a follow-up.

> **Pin `SslMode` in production.** `Prefer`'s plaintext fallback is
> silent by design (it just logs — see below) so it's the right default
> for a library that must not break existing plaintext-only callers, but
> it also means a `Prefer` connection against a load-balanced/proxied
> endpoint that doesn't speak TLS on every hop will quietly downgrade.
> Production consumers should pin `sslmode` explicitly rather than rely
> on the default — `SslMode::Require` for RDS-class deployments. When a
> `Prefer` connection *does* fall back to plaintext, `PgConn`/`PgPool`
> print a one-line `[pq] tls: sslmode=prefer negotiated PLAINTEXT ...`
> notice so the downgrade is observable, not silent.

> **Hostname vs IP literal.** Pass a DNS hostname (not an IP literal) as
> `host` under `Require`/`VerifyFull` — TLS SNI
> (`SSL_set_tlsext_host_name`) is sent for both, and `VerifyFull`'s
> hostname check (`SSL_set1_host`) has DNS-name semantics; an IP literal
> skips SNI's benefit and can behave unexpectedly under hostname
> verification.

> **Pool homogeneity.** `PgPool` assumes every pooled connection
> negotiates the same transport (it derives one `pool_tls` from
> connection 0 and threads it into every pooled op). `Disable` /
> `Require` / `VerifyFull` guarantee that structurally; only `Prefer`
> against a non-uniform backend (e.g. a load-balanced/proxied endpoint)
> could violate it — `open()` detects a mismatch on any connection after
> the first and fails the whole pool closed rather than risk driving a
> connection's handle through the wrong transport.

> **Scheduler note.** hale's TLS recv does a blocking `SSL_read` with no
> async_io park, so a TLS `PgConn`/`PgPool` must **not** be placed on an
> async_io pool (it would starve sibling coroutines) until hale grows
> non-blocking TLS reads. This is fine on ordinary cooperative pools —
> where pq's recv already blocks — which is pq's documented placement.

## Surface

- `pq::PgConn` — a single connection. Dials in `open()`, does the
  auth handshake (trust or SCRAM), speaks the startup → query →
  terminate flow, tracks transaction state from the backend
  `ReadyForQuery` indicator as `db::TxnState` (`Idle` / `InTx` /
  `Aborted`, reported by `tx_status() -> db::TxnState`).
  Satisfies the full `db::DbDriver` method set including
  `begin`/`commit`/`rollback`, `backend() -> db::DbBackend::Postgres`
  and the parameterized `exec_params` / `query_params` ($1/$2 bind via
  `db::Args`).
- `pq::PgPool` — a fixed-size pool of `PgConn`s with round-robin
  acquire. Satisfies `db::DbDriver` for the per-statement ops;
  `begin`/`commit`/`rollback` are no-ops (`db::DbErrKind::Unsupported`,
  and `tx_status() -> db::TxnState::Pool`) because a transaction must
  pin one connection — use a `PgConn` directly for transactional work.
  It holds the one sealed credential every connection presents and
  reveals it once per connection.
- `pq::SslMode` (`Disable` | `Prefer` | `Require` | `VerifyFull`) and
  `pq::ChannelBinding` (`Disable` | `Prefer` | `Require`) — the two
  enums the knobs take, with `parse(s)` / `name(v)` for their wire
  spellings (`disable`/`prefer`/`require`/`verify-full` and
  `disable`/`prefer`/`require`).
- **Strong-typed surface (hale 0.55.1)** — no bare discriminator or
  size strings/ints remain on the connection surface: `port` is the
  bounded `pq::Port` Int range (`1..=65535`), `PgPool.size` a
  `pq::PoolSize` (`1..=256`), `recv_chunk` a `pq::ByteCount`
  (`8KiB` default, divided by `1B` at the raw socket boundary), and
  every error is a `db::DbErrKind` value (`db::DbErrKind::name(v)` for
  the snake_case wire spelling) — an unknown kind cannot be
  constructed. `SaslResult`'s failure classes and `is_fail_fast_kind`
  (wire.hl) are typed the same way.

```hale
let pool = pq::PgPool { host: "db.internal", port: 5432,   // pq::Port
                        user: "app",
                        // sealed: never read into a String here
                        credential: std::secret::Credential { env_var: "PGPASSWORD" },
                        database: "app",
                        sslmode: pq::SslMode::Require, size: 8 };  // pq::PoolSize
let st = pool.open();
if !st.ok { /* st.err: db::DbError{ kind: db::DbErrKind, ... } */ }

let a = db::Args { };
a.add("btc-usd"); a.add("0.1");
let r = pool.exec_params(
    "INSERT INTO contract (symbol, min_tick) VALUES ($1, $2)", a);
```

## Notes

- Parameterized queries (`exec_params` / `query_params`) are the safe
  path for externally-sourced values — binding happens in the
  protocol, not via string interpolation.
- `hale check pq` typechecks in-repo; `hale build` of a consumer
  needs `pond/db` vendored at `vendor/pond/db` (the import path), per
  the standard vendoring model (F.26).

See [`../CONTRACTS.md`](../CONTRACTS.md) for the locked surface.
