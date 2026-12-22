# pond — public surface contracts

This document locks the public API surface of every `pond/` library
so downstream agents can write code against contracts even before
upstream libs are merged. **If you implement a lib, the surface
below is your binding contract. If you consume a lib, the surface
below is what you may import.**

Updates to this document during the build-out must be flagged in
the relevant lib's `FRICTION.log` and recorded as a deviation here.

Suggested import aliases are recommendations only — consumers
choose their own aliases per F.25.

---

## 2026-12-21 status note — Hale 0.55.1 strong-typing pass (26 active libs)

**This cut replaces every remaining stringly-typed closed set, magic-int
enum, and untyped unit-suffixed `Int` on the public surface with a typed
one.** It is a BREAKING surface change for consumers of those fields; every
`### pond/...` section below has been rewritten to the as-built tree.

What the pass did, repo-wide (all 26 active libraries):

- **Closed sets and error vocabularies are `@wire_case(snake)` (or `kebab`)
  enums**, so an unknown value cannot be constructed and the wire spelling
  is the enum's own `parse` / `name`: `db::DbErrKind` (`None`, `OpenFailed`,
  `QueryFailed`, `ExecFailed`, `NoRow`, `Constraint`, `Busy`, `Io`,
  `Protocol`, `Unsupported`, `StartupRejected`, `AuthFailed`, `Tls`,
  `Config`), `sqlite::SqliteErrKind`, `pq::SslMode` / `pq::ChannelBinding`,
  `migrations::MigrationErrKind`, `jobs::JobErrKind`,
  `supervisor::{SupStrategy, RestartPolicy}`, `tracing::TraceErrKind`,
  `sessions::SessionErrKind`, `agent/llm::{Role, StopReason, LlmErrKind}`,
  `agent/conversation::Role`, `agent/tools::ToolErrKind`,
  `agent/sandbox::SandboxErrKind`, `agent/embeddings::EmbErrKind`,
  `ml/neural::{Activation, NnErrKind}`, `math/matrix::MatrixErrKind`,
  `math/stats::StatsErrKind`, `subprocess::SpawnErrKind`,
  `websocket::{WsMsgKind, WsOpcode, WsPhase, WsErrKind}`,
  `realtime/nats::{FrameOp, PulledKind, NatsErrKind, Retention, Storage,
  Discard, DeliverPolicy}`, `term::ColorProfile`, `tui::{EventKind,
  MouseBtn}`.
- **The driver layer is typed end to end**: `db::DbDriver.backend()` returns
  `db::DbBackend` (`Postgres` | `Sqlite` | `Memory`), `db::DbDriver
  .tx_status()` returns `db::TxnState` (`Idle` | `InTx` | `Aborted` |
  `Pool`), and `db::DbError.kind` is `db::DbErrKind`. Concrete drivers
  (`pq::PgConn`, `pq::PgPool`, `sqlite::Driver`) return those types and map
  their own error enum onto `db::DbErrKind`; `sqlite::Driver.txs` is
  `db::TxnState`, and `migrations::Migrator` gates on
  `db::DbBackend::Sqlite` / `::Postgres` instead of comparing strings.
- **Units, bounded ints and identities are types, not comments**:
  `ByteCount = quantity Int in B` (with `unit B`, `unit KiB`, `unit MiB`)
  on `pq::PgConn.recv_chunk` (8KiB), `realtime/nats` `max_payload` (1MiB) /
  `recv_chunk` (64KiB) / `StreamSpec.max_bytes` / `StreamInfo.bytes`,
  `websocket` `recv_chunk` (4KiB) and `WsLogEvent.bytes`,
  `agent/sandbox::Sandbox.memory_limit` (512MiB, replacing
  `memory_limit_mb: Int`), and the existing `agent/llm` / `ml/neural`
  `max_body` caps. `Port = Int { range: 1..=65535 }` on `pq` (5432) and
  `realtime/nats` (4222); `PoolSize` 1..=256, `RestartLimit` 0..=1000,
  `BatchSize` 1..=10000 (`logfmt`, `ml/neural`), `WorkerCount` 1..=256,
  `AttemptLimit` 1..=100, `MaxMessages` 1..=10000, `Percent` 0..=100,
  `Fps` 1..=240. Distinct identities: `migrations::MigrationVersion`,
  `jobs::JobId`. Native `Duration` / `Time` replace the remaining bare
  `_ns` / `_mb` ints (`realtime/nats::NatsFake.oldest_unacked` is a
  `Duration`; `JsMeta.timestamp`, `StreamInfo.created` / `first_time` /
  `last_time`, `ConsumerInfo.last_active` and `StoredMsg.time` are
  `std::time::Time`).
- **`pq/scram.hl` is untouched**: `salted_password` and
  `compute_client_final` keep their compiler-pinned bodies byte for byte
  (the file's only change since `546ea2c` is `///` doc comments). The one
  repo-wide `hale verify` finding remains the compiler-pinned
  `pq::salted_password` `PQ_DEFERRED` advisory.

**Verification after the pass:** `hale fmt --check .` clean; 26 active
libraries; `hale verify` passes **25 of 26** with 0 findings and the only
finding repo-wide is the pinned `pq::salted_password` `PQ_DEFERRED`;
138/138 `hale test .` tests pass; 33/33 examples build; 16/16 rejection
fixtures refuse; `git status --short` has 0 untracked files.

## 2026-12-21 status note — Breaking Hale 0.55 Modernization Cut: 26 active libs, sealed-only secrets, native Duration

- **This cut BREAKS the surface below; the surface sections have been
  rewritten to match the as-built tree.** Anything a consumer pinned to
  the pre-cut tree used, and how it reads now:
  - **Seven superseded libraries are DELETED** — `_util/intfloat`,
    `_util/duration_int`, `_util/decimal_float`, `http/client`,
    `router`, `metrics`, `crypto`. The catalogue is **26 active
    libraries** (was 33). Their replacements are stdlib:
    `std::math` for the Int/Float/Decimal bridges, native `Duration` /
    `std::time` for `duration_int`, `std::http` for `http/client`,
    `std::http::Router` for `router`, `std::metrics` for `metrics`,
    `std::crypto` / `std::hex` / `std::os::getrandom` for `crypto`.
  - **`logfmt` is trimmed to `OtlpSink` only.** `FileSink` and
    `ConsoleSink` are deleted (`std::log::FileSink` /
    `std::log::ConsoleSink` own them); `logfmt` is one locus now.
  - **Legacy unsealed secret params are DELETED, not shadowed.**
    - `agent/llm`: `api_key: String` is gone on both clients;
      `credential: std::secret::Credential` is the only credential
      surface and `max_body: ByteCount` caps the response body.
    - `sessions`: `SessionStore` is `@sealed`; `secret: Bytes` and
      `ttl_seconds: Int` are gone, leaving `signer:
      std::secret::Signer` and `ttl: Duration`, with the `std::time`
      `Time` clock inside.
    - `realtime/nats`: the `token` / `pass` string params are gone;
      `credential: std::secret::Credential` is the only credential
      surface, and every timer is a native `Duration`.
    - `pq`: `password: String` and `vault: String` are gone on BOTH
      `PgConn` and `PgPool`; `credential: std::secret::Credential` is
      the only credential surface (revealed only into the SCRAM
      exchange, in one statement, through the `@secret` parameter), and
      `sslmode` / `channel_binding` are the enums `SslMode`
      (`Disable`, `Prefer` default, `Require`, `VerifyFull`) and
      `ChannelBinding` (`Disable` default, `Prefer`, `Require`), whose
      wire strings come from `SslMode::parse` / `::name` and
      `ChannelBinding::parse` / `::name`.
  - **Bare-`Int` durations are migrated to native `Duration`** across
    `supervisor` (`window`), `subprocess` (`timeout`), `agent/sandbox`
    (`timeout`), `term` (`read_byte`), `tui` (`next_event`) and
    `tracing` (`Span.start` / `end`).
- **Verification on hale 0.55.0 after the cut:** `hale fmt --check .`
  clean; 26 active libraries; `hale check --workspace .` reports 214
  programs (76 seeds + 138 test programs, of which the 16
  `units/tests/rejections` fixtures refuse as intended); 138/138
  `hale test .` tests pass; 33/33 examples build; 16/16 rejection
  fixtures refuse; `hale verify` passes **25 of 26** libraries with 0
  findings. The only remaining finding repo-wide is the upstream
  compiler-pinned `pq::salted_password` `@secret` deferral
  (`PQ_DEFERRED` — allowed by name until `pq`'s SCRAM derivation is
  rewritten; its function bodies are compiler-pinned and left
  unedited) — 0 errors, 0 other findings.
- **Not changed by the 0.55 cut (typed since by the 0.55.1 strong-typing
  pass, above):** `db`, `sqlite`, `jobs`, `migrations`, `websocket`,
  `units`, `math/{matrix,stats}`, `ml/neural`, `agent/{tools,
  conversation,embeddings}`, and `_util/{kvpack,rowbuf}` keep the
  surfaces recorded below except where the Duration migration touched
  a param (named above).

## 2026-12-21 status note — hale 0.55.0 re-baseline, additive secrets, 32/33 verify, /// docs

- **Zero breaking public surface changes.** Every field, param and
  signature recorded below is unchanged; the three additions are
  additive and default to "not set", so an existing caller keeps its
  old behaviour verbatim:
  - `agent/llm`: `AnthropicClient` and `OpenAiClient` take an additive
    `credential: std::secret::Credential = std::secret::Credential { }`.
    When `credential.ready()` it replaces `api_key` for the one wire
    header (`x-api-key` / `Authorization: Bearer`), revealed only into
    the wire send (one statement, `@secret` parameter, zero-reveal);
    unset, `api_key` is used exactly as before. `agent/llm/README.md`
    records the additive param.
  - `sessions`: `SessionStore` takes an additive
    `signer: std::secret::Signer = std::secret::Signer { }`. When
    `signer.ready()` it replaces `secret` for `read` and `write`
    through the new free fns `sign_payload_signed(signer, s,
    now_seconds, ttl_seconds)` and `verify_cookie_with(signer,
    cookie_header, now_seconds)` — the HMAC is computed and verified
    by the signer, so the key never reaches this lib's code, and the
    wire format is identical (a cookie signed under either path
    verifies under the other when they name the same key). Unset,
    `secret` is used exactly as before.
- **F.66 bounded method migration** in `agent/conversation` (the
  bounded history now uses `.count()` / `.at(i)` / `.set(...)` /
  `.push(...)` / `.truncate(...)`), `metrics` (the bounded cells and
  the helpers over them use `.count()` / `.at(...)`) and `router`
  (`p.path_keys` / `p.path_vals` use `.clear()` / `.push(...)` /
  `.count()` / `.at(i)`). Purely the `bounded[T; N]` value's own
  methods replacing the free-fn spelling (`count(x)` / `at(x, i)` /
  `push(x, v)` / `clear(x)`); no signature in the surface below moved.
- **Verification on hale 0.55.0:** 32 of 33 libraries pass `hale
  verify` with 0 findings. The only remaining finding repo-wide is the
  upstream compiler-pinned `pq::salted_password` `@secret` deferral
  (`PQ_DEFERRED`; the parameter is allowed by name until `pq` takes a
  `std::secret::Credential`) — 0 errors, 0 other findings. `hale fmt
  --check .` is clean, `hale test .` passes 149/149, 41/41 examples
  build, and 16/16 `units/tests/rejections` fixtures refuse as intended.
- **Internal Duration cleanup (no public surface change):**
  - `tracing` drops its `_util/duration_int` dependency and reads
    `std::time::monotonic_ns()` natively; `Span.start_ns` / `end_ns`
    stay `Int` per the surface below. `_util/duration_int` remains in
    the tree for consumers that still import it.
  - `supervisor` and `realtime/nats` private timers are now native
    `Duration` fields (`window_start` + `has_window` on Supervisor;
    `latest_wait` / `latest_backoff` / `backoff` / `retry_at` /
    `pull_deadline` / `deadline` on the nats adapter, puller and conn)
    compared as `Duration` against `Duration`, instead of Int-ns
    arithmetic. Internal (non-contract) fields only.
- **Docs:** the public declarations across all 33 libraries now carry
  `///` docs so `hale doc --sigs <lib>` surfaces clear signatures —
  except the `units` catalogue's ~986 individual `unit` lines, left
  un-churned; `units/quantities` (the principal quantity/point
  declarations) carries `///` docs. `///` sits below `@unbounded` /
  `@bounded_by` attributes and
  never on file headers, section banners, internal `__*` helpers or
  detached lines. Zero orphaned `///` findings in `hale verify`.
- `COMPILER-BUGS.md` re-baselined against hale 0.55.0: every entry it
  carried (§§1–14) was re-run from its own repro and **none
  reproduces** — the live list is empty and the closed record is
  condensed to a tail (`§ 1`, the forwarded let-bound locus, now gives
  `len=3 [0]=2`, and its repro is kept at the foot of the file).

## 2026-12-19 status note — `pq`: the password by its vault entry's name

- **Addition, no older surface changed:** `PgConn` and `PgPool` take
  `vault`, the name of a `std::secret` vault entry holding the password,
  presented instead of `password` when set (a downstream handoff: a
  program that must not hold its database password). It is revealed into
  the SCRAM exchange's `@secret` parameter in the one statement that uses
  it, as hale's vendored copy (`dna/core/pond/pq`) has done since GH #989.
- **Effects:** `PgConn.open()` now reaches `std::secret` (`secret_use`),
  whether or not `vault` is set, so a program that forbids or bounds that
  class over its database path has to allow it there.
- Verified against Postgres 18 over TLS (`pq/tests/tls_live.sh`), bound
  and unbound, a pool, and an entry the vault lacks.

## 2026-12-06 status note — TLS options through every dial, SCRAM channel binding (hale 0.40.0)

- **Additions, no older surface changed; one default moved (the TLS
  groups, hale's):** every lib that dials TLS itself takes a
  `tls_options: std::io::tls::Options` (hale RFC #2298 P2: key-exchange
  `groups`, `min_version`, `ca_file`, `client_cert`, `client_key`,
  `alpn`) and dials with `std::io::tls::connect_with` /
  `upgrade_with`: `realtime/nats` (`NatsClient`, `NatsConn`,
  `NatsPublisher`: a `tls://` URL and a `tls_required` server alike),
  `pq` (`PgConn`, `PgPool`), `http/client` (`Client`; the free fns use
  `default_tls()`), `websocket` (`WsClient`), `agent/llm`
  (`AnthropicClient`, `OpenAiClient`, and `anthropic_complete_with` /
  `openai_complete_with` beside the free fns). `tracing` (`export_otlp`)
  and `logfmt` (`OtlpSink`) dial https through `std::http::post`, which
  takes no options: they keep its defaults. `http/client`'s addition is a
  deliberate deviation from `std::http`'s surface (`FRICTION.log §
  pond/http/client`).
- **Defaults:** `min_version` is `"1.2"` in every lib, as the old dials
  were; the groups are hale's default, `X25519MLKEM768:X25519:P-256`,
  hybrid post-quantum key exchange first where the linked OpenSSL has it
  (3.5 or later) and dropped where it does not.
- **pq:** `channel_binding` (`disable` default | `prefer` | `require`):
  SCRAM-SHA-256-PLUS with tls-server-end-point (RFC 5929), the server
  certificate's SHA-256 (`std::io::tls::peer_cert_sha256`); a SHA-384- or
  SHA-512-signed certificate cannot be bound (`FRICTION.log § pond/pq`).
  A failed upgrade's `tls` error, and NATS's `handshake` error, now carry
  the runtime's reason.
- **Requires** hale v0.40.0 or later (`std::io::tls::Options`, hale
  `67df16b5`; `README.md`). Verified against hale v0.40.0, Postgres 18
  and nats-server 2.12, both over TLS with client certificates required
  and offering X25519MLKEM768 first (`pq/tests/tls_live.sh`,
  `realtime/nats/tests/tls_live.sh`): the hybrid group negotiated where
  the linked OpenSSL is 3.5 or later, refused by name where it is not.
- **`realtime/nats`:** the 2026-11-26 note's known warning is gone. `types.hl`
  claims `count subscribers(topic NatsInbound) >= 0` (a library claim, hale
  v0.40.0 #2262), so no program holding a `NatsConn` warns, and `verify`,
  which reports it on v0.40.0, stays clean.
- hale's vendored copy (`dna/core/pond/`) re-vendors after this lands.

## 2026-11-26 status note — `realtime/nats`: a stream's creation time (hale 0.38.0)

- **Addition, no older surface changed:** `StreamInfo.created_ns`, from
  STREAM.INFO's `created` (RFC 3339, nanoseconds kept), upstreamed from
  hale-lang/voice's vendored copy, where it tells a stream created again
  under the same name from the one before it.
- **Known warning, no surface change:** `hale build` of any program
  holding a `NatsConn` warns that `NatsInbound` has no subscriber
  (`FRICTION.log § pond/realtime/nats`; `COMPILER-BUGS.md` § 14 for
  `hale check` not showing it, an entry removed 2026-12-06 when hale
  v0.40.0 fixed it).

## 2026-11-26 status note — `realtime/nats`: JetStream publishes with headers, stream and consumer state (hale 0.38.0)

- **Additions, no older surface changed or default moved**:
  - `js_publish_headers(c, subject, headers, data)` and
    `with_header(block, name, value)`: any header on an acknowledged
    publish (`Nats-TTL`, `Nats-Msg-Id`, ...). `js_publish_id` is now
    `js_publish_headers` with `msg_id_headers`.
  - `NatsError.code` (default 0): the JetStream API's `err_code` on a
    refusal. New kind `header`.
  - `type StreamInfo` / `js_stream_info`, `type ConsumerInfo` /
    `js_consumer_info`, `type StoredMsg` / `js_stream_msg_get` /
    `js_stream_msg_next`, and `js_stream_msg_delete`.
- Verified against hale `0.38.0` and nats-server 2.11.


## 2026-11-26 status note — `realtime/nats`: JetStream pulls without blocking, nak/term, delivery metadata (hale 0.38.0)

- **Additions, no older surface changed**, for a program that pulls from
  several consumers on one connection (hale-lang/voice's node):
  - `locus JsPuller` (`open`, `fetch`, `wants_pull`, `owns`, `take`,
    `close`) and `type JsPulled`: a pull published with its reply on an
    inbox the puller owns, returning at once; what arrives goes through
    the owner's `read_msg` loop. 404, 408, 409 and 503 end the pull and
    are told apart; 100 heartbeats do not.
  - `js_nak(c, msg, delay_ms)`, `js_term(c, msg)`.
  - `type JsMeta` and `js_meta(reply)`: the `$JS.ACK` subject parsed,
    both its forms.
  - `header_value(headers, name)`.
- Verified against hale `0.38.0` and nats-server 2.11.

## 2026-11-26 status note — `realtime/nats`: JetStream stream settings, consumer limits (hale 0.38.0)

- **Additions, no older surface changed or default moved**, for a
  work-queue stream owned by one program (hale-lang/voice's queue
  routing):
  - `type StreamSpec` (retention, storage, `max_age_ms`, `max_msgs`,
    `max_bytes`, `max_msgs_per_subject`, `discard`,
    `discard_new_per_subject`, `duplicate_window_ms`, `allow_msg_ttl`),
    `js_stream_create_with(c, spec)` and `js_stream_update(c, spec)`.
    `js_stream_create(c, name, subjects)` is now
    `js_stream_create_with` over a spec holding only those two, and sends
    the same request as before.
  - `ConsumerSpec.max_deliver` (0: the server's default, unlimited) and
    `js_consumer_delete(c, stream, consumer)`.
- Verified against hale `0.38.0` and nats-server 2.11 (per-message TTLs
  need 2.11).

## 2026-10-31 status note — `realtime/nats`: untyped inbound, a publish-only adapter, inbox prefixes (hale 0.31.0)

- **Additions, no older surface changed or default moved** (pond#33),
  upstreamed from hale-lang/voice's vendored copy:
  - `NatsConn.untyped`: wire subjects under it go out on the new local
    topic `NatsInbound` as `Inbound { subject, data, reply }` instead of
    a topic. A pulled one is acknowledged by its subscriber with
    `NatsOutbound <- nats_ack(reply)` (new `Outbound.ack`).
  - `NatsPublisher`: a publish-only bus adapter that dials, publishes
    with a PubAck and hangs up per `send`, and says failures on
    `std::log`.
  - `ConsumerSpec.max_ack_pending`.
  - `NatsClient.inbox_prefix` and `NatsConn.inbox_prefix` (default
    `_INBOX`), and `new_inbox_under(prefix)`.
  - On `NatsFake`: `untyped`, `inject_reply`, `acks` and `last_ack`.
- **Behaviour change:** a durable pull answered with a 503 (the durable
  or its stream gone while the connection holds) is counted in
  `NatsConn.pull_refused`. The durable is created again and pulled again
  at the pull's deadline; before, the pull was retried at once, a busy
  loop that never recovered.
- **Behaviour change:** the at-least-once audit's message names the last
  cause (new field `cause`), never an earlier verdict.

## 2026-10-31 status note — `realtime/nats` v0.9.1: latest-value liveness (hale 0.31.0)

- **Fix** (pond#31): against a server that completes the handshake and
  then goes silent, a `Delivery::Latest` binding wrote forever, never
  confirmed, and never redialled, so the newest value was never
  delivered. Now a latest-value write unconfirmed `latest_confirm_ms`
  after its PING (any PONG restarts the window) closes the connection,
  which is dialled again after a wait of 1 s doubling to
  `latest_backoff_max_ms`; only a confirmed latest-value write resets
  the wait. Found by hale-lang/voice.
- **Additions, no older surface changed:** `NatsConn.latest_confirm_ms`
  (default 2000) and `NatsConn.latest_backoff_max_ms` (default 30000),
  and the counter `NatsConn.latest_drops`. At-least-once delivery is
  unchanged. The loopback test server gains `Ctl.silent` and a
  `ServerSaw` topic (test fixtures, not library surface).

## 2026-10-31 status note — `realtime/nats`: latest-value delivery, a sealed credential, a bounded dial (hale 0.31.0)

- **Additions, no older surface changed** (pond#29): `type Delivery =
  enum { AtLeastOnce, Latest }` and `NatsAdapter.delivery` (default
  `AtLeastOnce`, so every existing binding is unchanged);
  `Outbound.latest`; `credential: std::secret::Credential` on
  `NatsClient` and `NatsConn`, with `NatsClient.open_as(credential)`;
  `NatsConn.timeout`; `NatsFake.latest`.
- **Behaviour change:** `NatsClient.open` dials with
  `std::io::tcp::connect_within(host, port, timeout)` instead of an
  unbounded `connect`, so a dial to an address that never answers fails
  with kind `connect` after `timeout` (default 5 s).
- Verified against hale `0.31.0`. hale#1034 and hale#1035 are closed:
  a binding names `nats::NatsAdapter { … }` through the alias, and a
  conn passed in from `main()` keeps its owner's `on_failure`.

## 2026-10-07 status note — `units` added

- New `pond/units` catalogue: 986 exact unit declarations; its optional
  `pond/units/quantities` seed provides 53 principal quantities and four
  temperature points. This is a new contract, with no older surface changed.
- Verified against Hale `0.22.0` at
  `2027ab41c1d10b98c0b8baeceafb587ba2178b1a`, after the unit dialect merged.
  The original v0.22.0 release is insufficient. Other Pond libraries retain
  their existing verification baselines.
- Derived dimensions, Float quantities, custom rounding functions, calendars,
  width packing and physical range validation are not promised. Compound unit
  names are independent graph components. Exactness and Int headroom are
  separate contracts; see `units/README.md`.
- Imported point construction currently needs a local scalar refinement;
  qualified scalar policies and two additional unit-lowering cases are
  recorded with standalone reproductions in `COMPILER-BUGS.md` §§10–13.
  `FRICTION.log § pond/units` records the supported shapes.

## 2026-09-24 status note — `realtime/nats` added (hale 0.21.0)

- **New lib `pond/realtime/nats`** (pond#23), surface in § Tier 3.
  It was listed in the backlog; this is its first contract, so there
  is no deviation to record.
- **The bus adapter is two loci, not one.** The issue asked for the
  adapter's own `run()` to be the receive loop. It is `NatsConn`'s
  instead, a child the program places `pinned`, because a bound
  adapter's subscriptions run on the publishing thread (hale#1032).
  `NatsAdapter` only hands messages to `NatsConn` over the internal
  `NatsOutbound` topic. Programs also declare a four-line local adapter
  in place of `NatsAdapter`, since a binding cannot name one through an
  import alias (hale#1034). Both fold away when those close
  (`realtime/nats/README.md` § When this unblocks).
- **Additions the same day, for DNA's nerves (hale-lang/hale#986):**
  `NatsConn.subject_prefix`, `NatsClient.pub_headers` (HPUB), and
  `js_publish_id` (dedup by `Nats-Msg-Id`).
- **Credentials: user/pass and token.** NKey/JWT is not offered:
  there is no ed25519 in hale's stdlib or `pond/crypto`
  (`FRICTION.log § pond/realtime/nats`).

## 2026-08-11 status note — hale v0.16.0 (`3c05dad`) hygiene pass

- **Three vestigial empty namespace loci REMOVED from the surface:**
  `math/matrix`'s `Mat`, `ml/neural`'s `NnOps`, and
  `agent/embeddings`' `EmbeddingOps`. Each was an empty
  `locus X { params { } }` with no methods, kept only so a caller
  writing `mat::Mat { }` would still typecheck after the v0.8.2 m90
  extraction moved their methods to free fns. Constructing one was a
  no-op, nothing in-tree referenced them, and pond is vendored inline
  (consumers pin a version and upgrade deliberately), so the compat
  they preserved was not real. `Mat`'s doc comment additionally
  asserted the *inverse* of the current rule ("codegen rejects
  free-fn returns of LocusRef") and has been corrected.

- **`pond/agent/embeddings` decomposed by concern.** It was the only
  lib holding its types, storage loci, service locus and helper free
  fns in one 442-line file. Now `types.hl` / `storage.hl` /
  `embeddings.hl` (the `Store` locus) / `helpers.hl`, matching every
  sibling lib and `spec/projects.md`'s "one file per concern".
  No surface change — a seed is order-free and has no per-file
  visibility. `pond/ml/neural`'s 865-line `model.hl` got the same
  treatment: `model.hl` (the `Model` locus + its inference surface)
  / `cache.hl` (the per-`train_step` buffers) / `meta.hl` (the
  `meta_csv` encoding) / `shaping.hl` (matrix-shaping free fns +
  scalar activation kernels).

- **Memory-shaped workarounds retired** (the bugs they guarded are
  fixed upstream): `migrations/tests/migrator_test.hl` collapses
  seven inline copies of the standard three-migration fixture into a
  `std_set()` factory, and `ml/neural`'s allocation-ordering
  discipline is gone from both tests and the xor-trainer demo (the
  train_step test now builds each model before its inputs — the
  natural order the discipline forbade). `Trainer.fit`'s
  preallocate + `extract_row_into` is KEPT: it is the
  allocation-free hot loop on its own merits, and its comment now
  says so instead of citing a fixed segfault.

## 2026-08-03 status note — v0.13.0 fix pass (agent/llm Stream migration, pq import respell)

- **`pond/agent/llm` migrated to the fallible Stream surface.** The
  2026-07-15/16 migration pass (next note) inventoried websocket, pq,
  and http/client but missed agent/llm's two plaintext `tcp.send` /
  `tcp.recv_bytes` sites — its codegen gates were broken from
  2026-07-15 until today while `hale check` stayed green. Dispositions
  mirror pq's (`or discard` / `or b""`); no public-surface change.
  Also retired in the same pass: the 2026-07-04 in-lib key-position
  workaround in `__parse_anthropic_response` — hale v0.11.18's rebuilt
  `std::json` finders both fixed the key-shadowing bug upstream and
  broke the workaround's tail-slice shape (enforced whole-value
  chaining). FRICTION § pond/agent/llm has both entries.
- **`pond/pq` intra-pond imports respelled relative** (`../db`), because
  hale ≥ v0.12.0's import-resolving `hale check` fails on the
  consumer-style `vendor/pond/db` spelling. No public-surface change;
  the pgwire-roundtrip example now builds in-repo. Repo invariant:
  intra-pond imports are relative; `vendor/pond/…` is for consumers.
  FRICTION § pond/pq "In-repo build vs check" CLOSED.
- Gates at hale v0.13.0 after this pass: `hale test .` 49/49,
  `hale check` green on all 30 libs, all 36 examples build.
- **Repo record re-baselined at v0.13.0 (same date, follow-up
  pass).** Probe-verified gotcha ledger refreshed in CLAUDE.md
  (topic check/build divergence, `or fail` err-payload, `-> ()`
  method returns, form-vec `or`-substitute: all still open;
  plain-`or` err-field reads: lifted in v0.12). The
  § pond/ml/neural method-frame heap corruption is **FIXED
  upstream** (exact repro 20/20 clean; workaround removal is a
  separate pending pass), while § pond/migrations entry 14
  still segfaults 5/5 and is now known to be a separable bug.
  Unbounded-alloc warnings re-triaged repo-wide against the
  v0.11.12 analysis: 5 libs cleared to 0 with no source change
  (embeddings, crypto, logfmt, migrations, ml/neural), tui
  dropped 45→41, and first-time triage records added for
  kvpack, rowbuf, math/matrix, sqlite, metrics. 62 advisory
  sites remain, all triaged in FRICTION.log. No contract
  deviations opened or closed by this pass.
- **ml/neural workaround-removal pass (same date, third pass).**
  xor-trainer trains through `Trainer.fit` again (`train_corners`
  retired; verified 3/3, convergence 0.000265, outputs
  byte-identical to the retired path). The zero-reads
  manifestation was retested and is STILL PRESENT at v0.13.0
  (differential probe, 5/5), so the input-matrices-before-model
  ordering discipline and fit's `extract_row_into` shape remain
  binding. No public-surface change; entry re-scoped in
  FRICTION § pond/ml/neural.
- **Opt-in adoption pass (2026-08-04, fifth pass).** Four items:
  (1) **OTLP transport → stdlib client**: logfmt `OtlpSink` and
  tracing `export_otlp` POST via `std::http::post` (the surface
  `pond/http/client` was promoted into at v0.11.4) — consumers of
  those features NO LONGER need to vendor `pond/http`; same
  fallible surface, signature-identical swap (READMEs + CLAUDE.md
  updated). (2) **Effects pilot**: crypto's nine pure fns carry
  `@deterministic @no_syscall` (additive annotations, surface
  unchanged; `hale verify crypto/` = 0 findings) and pq's SCRAM
  password params carry `@secret`; both enforced — negative
  controls produce check errors with witness paths. (3)
  **websocket takeover demo**: new `examples/upgrade-server/`
  runs the promoted-server shape end-to-end in one binary (3/3
  clean runs). (4) **Gate assessment**: `hale fmt --check` drifts
  on ~140/189 files (pond predates `hale fmt` — adopting means
  one big reformat commit, open decision). `hale verify` is not the
  gate yet: see the 2026-08-11 status note above for the advisory
  triage that took the repo to 18 advisories, all of them held open
  by one upstream lint defect.
- **Ordinary-layer dedup pass (same date, fourth pass).** hale
  v0.13.0's everyday surface replaces pond hand-rolled helpers —
  internal changes only, no public-surface deltas: agent/llm's
  `__extract_field_raw` + `__key_pos` deleted for the now-public
  `std::json::find_field_raw` (FRICTION duplicate-suspected
  entry CLOSED); pq's `scram_starts_with`, agent/llm's SSE
  `data:`/`event:` prefix slices, and websocket's URL-scheme
  slices moved to `std::str::starts_with`; term's TERM sniffing
  and websocket's header-terminator scan moved to
  `std::str::contains`. Gates on all four touched libs: check
  ok, tests 8/8, examples build (term demos run).

## 2026-07-15 status note — websocket on hale 9bc53d5's fallible Stream surface

- **`pond/websocket` now requires hale >= `9bc53d5`** (breaking
  `feat(stdlib)!`: Stream send/recv migrated to fallible(IoError)).
  Internal call-site migration only — the locked public surface of
  the lib is unchanged. Site inventory + rationale: FRICTION
  § pond/websocket "upstream 9bc53d5".
- ~~Still to migrate against that compiler: `pond/pq` (5 Stream call
  sites; fails as an LLVM ICE, reported upstream) and `pond/http`
  client (3 sites). They fail to build at hale HEAD until then.~~
  **CLOSED 2026-07-16:** `pond/pq` migrated — only the 2 Stream-locus
  sites in `pq/stream.hl` needed `or` clauses (`__send_raw` takes
  `or discard`, `__recv_raw` collapses the error to the documented
  length-0 contract); the other sites were `std::io::tls` path-calls,
  untouched by #209. `pond/http` client needed NO changes — its
  wire path rides the raw `__send_bytes` / `__recv_bytes` free fns,
  which #209 left alone (the upstream ICE is also gone: hale
  `e554687` turned the unaddressed-fallible case into a clean codegen
  error). Gates: `hale check pq/ http/client/` ok, `hale test pq/
  http/` 4/4, downstream ledger/refstore/dashboard binaries build.

## 2026-07-06 status note — migrations v2 + sqlite adapter promotion

- **`pond/migrations` respelled to v2 (registration-then-run).**
  The v1 `apply(version, name, up_sql) -> Bool` + sticky-latch
  surface is REMOVED; the new surface (§ below) is the
  golang-migrate shape: a registered `Migrations` set + fallible
  run verbs `up` / `down` / `steps` / `goto` / `force`, per-step
  explicit transactions (closes the sqlite half-applied hazard,
  FRICTION § pond/migrations item 7), postgres advisory locking,
  dirty/force repair, and opt-in down migrations. Deviation record
  + caller migration recipe: FRICTION § pond/migrations entry 13.
- **`SqliteDriver` promoted out of `pond/migrations` into
  `pond/sqlite` as `sqlite::Driver`** — the "natural home" option
  from FRICTION.log § pond/migrations item 11 (placement question
  now closed). Same adapter, same semantics; only the seed and the
  locus name changed. `pond/migrations` now imports ONLY `pond/db`
  (pure Hale — its unit tests run under plain `hale test`, no @ffi
  link gate). Injection respells as
  `Migrator { driver: sqlite::Driver { conn: conn }, ... }`; end
  apps were already required to vendor pond/sqlite + pond/db, so
  the vendoring story is unchanged. § pond/sqlite below gains the
  `Driver` block; § pond/migrations' injectable comment updated.
- **New upstream bug found (deterministic repro):** a
  form-vec-growing free-fn factory segfaults when called after a
  caught Migrator failure — a new manifestation of the open
  method-frame heap-corruption family. Probe matrix + binding
  workaround (build sets inline in main/lifecycle frames):
  FRICTION § pond/migrations entry 14.

---

## 2026-07-04 status note — upstream refresh pass (hale v0.9.0→v0.9.2+, HEAD `400ac68`)

Upstream shipped 103 commits since the 2026-06-12 baseline (`b716696`):
v0.9.0 (lock-free bus, dispatch devirtualization, native O3 codegen),
v0.9.1 (pinned-Decimal bus alignment), v0.9.2 (interest-based ownership /
accept bubbling), plus `bounded[T; N]`, `@form(lru_cache)`, typecheck M3
(stdlib signatures + generics through the CLI), default-on
unbounded-alloc warnings, `std::bytes::{find_byte, xor_mask}`,
`std::crypto::{sha512, hmac_sha512}`, `std::math::{round, trunc}`,
`@form` iteration, and **`hale test`** (per-spec/testing.md runner over
`*_test.hl`). This pass re-baselined every lib against that HEAD.

Baseline verification (2026-07-04, before any source change): all 30
seeds `hale check` clean (zero errors — upstream's typecheck-M3 gates
held), all 36 examples build. Every previously-probed gotcha was
re-probed at `400ac68`; results:

- **Closed upstream, adopted this pass:** fallible `or handler(err)`
  with implicit propagation (retires jobs' `__stash_*` bridge + its
  non-reentrancy caveat, and every `or (wrap(err) or raise)` spelling);
  `or <substitute>` LocusRef→Interface coercion for plain fallible
  calls (NOT for `@form`-synthesized `get` — that half stays open, so
  `agent/tools`' hoisted-noop workaround stays).
- **Still open (re-probed, workarounds unchanged):** `err` unbound in
  `or fail E { ... }` payloads; `-> ()` on non-fallible methods;
  `hale check` file-local topic resolution (co-location rule stays);
  `run` reserved as fn name; `or discard` on value-bearing fallibles;
  Int→Float widening at let-ascription; interface-typed values not
  re-injectable into interface params; and the **method-frame
  fresh-locus heap corruption** (ml/neural blocker — still segfaults
  5/5; a smaller no-matrix repro is now in FRICTION.log).
- **Unbounded-alloc warnings are default-on** for bare-lib checks;
  warnings across the repo were triaged (fixed or recorded per lib in
  FRICTION.log — see § pond/websocket for the one true per-message
  leak class).
- **Testing convention added:** every lib ships `tests/*_test.hl`
  (std::test asserts; `import ".." as lib`), run by `hale test <lib>/`
  or repo-wide `hale test .`. Tests are a codegen gate alongside
  examples.

Contract deltas made in this pass are annotated inline in the
surface blocks below with `(2026-07-04 — ...)` comments, and each has
a FRICTION.log entry in its lib's section.

---

## 2026-06-12 status note — post-audit cleanup pass (whole repo)

Upstream's post-audit hardening (hale #129 "WS0–WS5", 2026-06-11, plus
#130/#132) refuted or closed most of pond's standing blockers. This pass
brought every lib up to date against hale HEAD `b716696`. Verification:
all 30 seeds `hale check` clean, every example builds, 22/22
self-asserting demos pass. Friction records were consolidated into the
single root **`FRICTION.log`** (one section per lib; the per-lib
`FRICTION.md` files are gone).

- **sqlite chain UNBLOCKED (WS4 refuted F.1).** `pond/sqlite` is a real
  pure-`@ffi` driver over system `libsqlite3` (glue.c + `hale.toml
  [ffi]`; needs `libsqlite3-dev` to build); surface is the locked
  fallible-member-fn shape. `pond/jobs` runs on it (real prepared
  binds; `Job` gains the `id: Int` the contract's own `ack`/`fail`
  required). `pond/migrations` runs on `db::DbDriver` via its new
  `SqliteDriver` adapter — `sqlite::Db` itself does NOT satisfy
  `DbDriver` (FRICTION.log § pond/sqlite F.7).
- **Bus topics (WS3.3).** Cross-file topic decls resolve under
  `hale build`/`hale run`; the "file-local" rule below (2026-06-08
  note) was a `hale run <dir>` import bug. BUT `hale check` still
  resolves file-locally, so topic decls stay CO-LOCATED with their
  publisher for now (tracing, agent/conversation). `agent/conversation`
  retired its G1 literal-subject workaround (wire subject is the topic
  decl now — breaking for out-of-tree literal subscribers);
  `agent/llm` keeps literal subjects by idiom (two publisher files)
  and retired the `wire_topics.hl` naming trick (now `topics.hl`).
- **G34 CLOSED (WS3.4).** Lib-from-lib imports incl. qualified
  literals work. metrics re-split into seven per-concern files;
  `_util` is importable from tier libs; tui evaluated importing term
  and DECLINED by choice (hot-path + vendoring cost). logfmt/tracing
  restored `import "../http/client"` — **OTLP really POSTs now**
  (`OtlpSink.__post_batch`, `Tracer.export_otlp`); consumers of those
  features must vendor `pond/http`.
- **m90 (#18.6) enforcement.** Locus-returning METHODS are rejected at
  typecheck; factories are free fns. `nn::forward(model, x)` and
  `embeddings::to_matrix(e)` migrated (surfaces updated below);
  math examples and `stats.hl` fixed (they still called removed Mat
  methods — codegen-only break invisible to `hale check`).
- **router restoration DONE.** `use(m)` method name, single
  `RouteEntry{handler: Handler}` vec (3 parallel vecs retired),
  `Context{req: std::http::Request}`, response headers pass-through.
- **websocket liveness + RFC conformance.** Recv-timeout ping/pong
  deadlines on client + server (needs hale #132); random
  `Sec-WebSocket-Key` + accept validation; per-frame CSPRNG mask keys.
  `WsError` gains kind `"timeout"`; `build_request`/`parse_response`
  free-fn args extended (see section).
- **supervisor/subprocess.** `violate` now legal in lifecycle bodies
  (workaround retired); `birth_order` stamped in `accept()`;
  `std::time::monotonic_ns` replaces the Duration stringify shim
  (drops the `_util/duration_int` import); subprocess fallible flips
  re-done via the wrap-helper idiom (`or fail E {…err.f}` doesn't
  bind `err` at codegen — new gotcha, see CLAUDE.md).
- **New std adoptions repo-wide:** `std::math::{nan,is_nan,
  int_to_float,float_to_int}` (ASCII round-trips retired),
  `std::os::getrandom`, `std::io::tcp/tls::set_recv_timeout`.
- **Verification convention:** libs are gated by `hale check <lib>/`
  (`hale build` requires `fn main()` at HEAD). `hale check` does NOT
  exercise codegen — every lib's example build/run is the real gate.
- **Open upstream items found this pass:** method-frame fresh-locus
  heap corruption (ml/neural — workarounds shipped, repro matrix in
  FRICTION.log); `or`-substitute missing LocusRef→Interface coercion
  (agent/tools); `hale check` topic file-locality divergence; keyed_by
  routing keys are int-shaped only (blocks per-conversation keying
  without a contract delta).

---

## 2026-06-09 status note — terminal stack (term / tui / ConsoleSink)

Three additions, all shipped + verified in one pass:

- **`pond/term/` (NEW, Tier 0)** — terminal control: capability
  detection, profile-aware styled output with color downgrade,
  ANSI escape builders, `RawMode` locus. Second `@ffi("c")` lib
  in pond (after heron): five libc-only shims in `glue.c`,
  auto-picked-up via `hale.toml [ffi]`.
- **`pond/tui/` (NEW, Tier 8)** — Elm-shaped full-screen TUI
  runtime: `App` interface + `Program` loop, typed input events
  (keys/modifiers, SGR mouse, bracketed paste, UTF-8), `Screen`
  cell-grid diff renderer, widgets (Spinner / ProgressBar /
  List / TextInput). Self-contained seed: G34 blocked importing
  `term/` at the time, and @ffi symbol non-mangling forced
  per-lib C prefixes (`tui_*` vs `term_*`). (2026-06-12: G34 is
  closed; the import was re-evaluated and declined by choice —
  see the status note above and FRICTION.log § pond/tui.)
- **`pond/logfmt/` ConsoleSink (ADDED)** — colored human-facing
  `log.**` sink (badge colors, dim time/path, WARN/ERROR →
  stderr, NO_COLOR honored). FFI-free by design; tty probing is
  the caller's via `color: term::is_tty(2)`.

Upstream asks recorded: `FRICTION.log`
(`panic-exit-bypasses-atexit`, `stdlib-term-primitives`) and
`FRICTION.log` (`no-append-str-on-bytesbuilder`,
`unicode-width-heuristic`, `stdin-not-parkable`).

**2026-06-10 — std::term shipped (hale #108–#110); pond FFI
retired.** Upstream implemented the full scoped surface
(`std::term::{is_tty, size, RawMode}`,
`std::io::stdout::write_bytes`, `std::io::stdin::read_byte` —
pond's glue bodies moved upstream verbatim). Cleanup executed:
`term/` and `tui/` deleted their `glue.c` / `hale.toml` /
externs (pure Hale now; `heron/` is pond's only FFI lib);
`term/`'s I/O fns are thin std delegates and its `RawMode`
wraps `std::term::RawMode` (keeping `is_active()`); `tui/`'s
Program holds a `std::term::RawMode` guard field, polls
`std::term::size()` (TermSize record), and `Screen.flush()` is
now zero-copy (StringView coerces at stdlib path-call args —
the per-flush clone is gone); `logfmt::ConsoleSink`'s
`color: true` is now AUTO (tty-probed at birth, FORCE_COLOR /
CLICOLOR_FORCE override, NO_COLOR wins). Public surfaces below
are unchanged except the ConsoleSink color semantics.

**Same-day upstream response (hale #104–#107):** the mangler
method-name bug is FIXED (#104 — pond's `window_title` /
`write_raw` renames kept by preference, not necessity);
`BytesBuilder.append_str` SHIPPED (#105 — tui's renderer now
uses it; also answered: StringView deliberately does NOT coerce
at @ffi String params, so tui's per-flush clone is correct by
design); stale-view panics now `exit()` so atexit terminal
restore covers all panic paths (#106); `std::term` primitives
SCOPED in `hale/notes/stdlib-term-primitives.md` (#107 — when
shipped, both libs' glue.c retires). FRICTION entries updated
to match.

## 2026-06-08 status note — up-to-date / idiomatic review pass

A repo-wide review against the current Hale compiler. Every seed now
`hale check`s clean. Changes that affect this document:

- **v0.8.1 fallible(E) migrations DONE.** The "non-fallible method +
  `last_error` accessor + paired fallible free fn" workaround is
  retired in: `http/client` (`Client.{get,post,request}`),
  `sessions` (`SessionStore.read`), `tracing` (`Tracer.export_otlp`,
  now `fallible(TraceError)`, not `IoError`), `agent/llm`
  (`{Anthropic,OpenAi}Client.complete`), `agent/tools`
  (`Registry.dispatch` — the paired free fn collapsed into the
  method), `agent/embeddings` (`Store.{add,search,remove}` — the
  `*_checked` free fns collapsed in), `agent/sandbox`, `ml/neural`
  (`Trainer.fit`, `Model.{forward,train_step,apply_delta}`), and
  `websocket` (`Ws{Client,ServerConn}.{send_*,close}`; blocking
  owner-driven pumps `read_msg`/`handshake`/`open` stay Bool +
  `last_error` so run-loop predicates don't each need an `or`).
- **`logfmt` is EXEMPT, not pending.** Its `FileSink`/`OtlpSink`
  `write`/`line`/`newline` structurally satisfy the **non-fallible**
  `std::text::Sink` interface (there is no `std::log::Sink`), so they
  CANNOT be `fallible(E)` without breaking interface satisfaction.
  They keep the structural channel. The 2026-05-27 note's plan to
  flip logfmt is retracted.
- **CQRS no-locus-return enforced.** `math/matrix`'s factories +
  `transpose` and `metrics`'s `counter`/`gauge`/`histogram` are now
  **free fns** (a method may not return a locus). Surfaces below
  updated. `heron`'s `Parser.parse` is likewise a free fn now.
- **`: schedule` annotation removed (F.31).** `jobs`'s `Worker` and
  the `websocket` echo example dropped it; placement is a consuming
  app's `placement { }` concern.
- **Bus topic decls are file-local.** *(SUPERSEDED by the 2026-06-12
  note above — this was a `hale run <dir>` import bug, fixed upstream
  WS3.3; only `hale check` still behaves this way.)* `bus { publish
  T; }` / `T <- v` only resolve a `topic T` declared in the SAME
  `.hl` file as the publishing locus. Single-publisher libs co-locate the topic
  (`subprocess`, `ml/neural`); the two-publisher `agent/llm` uses
  literal subjects (`"agent.llm.chunk"`) with the topic decls kept
  for the cross-seed subscriber contract.
- **New libs documented below:** `pond/db` (backend-neutral
  `DbDriver` interface), `pond/pq` (Postgres pgwire-v3 driver +
  pool), `pond/websocket` (client + server upgrade). `pond/sqlite`
  query ops and `pond/migrations` (`Migrator`, now on `db::DbDriver`)
  surfaces updated to match source.
- **`pond/tower` removed** — unused, superseded by F.31 `placement`.

---

## 2026-05-27 status note — v0.8.1 closables

Upstream Hale shipped v0.8.1 on the 2026-05-18 → 2026-05-27
window. The release narrows several rules pond was authored
against and adds primitives that retire pond friction. The
contract surfaces below are still the binding declarations; per-lib
FRICTION.log tracks the source-side migration status.

### v0.8.1 ships that affect pond contracts

- **`fallible(E)` on user-declared locus member fns** (open-question
  #24 v0.2, commits `d565d6f` + `98910b9`). The blanket "locus
  methods can't be fallible" rule narrowed to "substrate-facing
  surfaces can't" — lifecycle (`birth` / `run` / `accept` / `drain`
  / `dissolve` / `on_failure`), mode (`bulk` / `harmonic` /
  `resolution`), closure assertions, and bus-subscribed handlers.
  Everything else (user-declared `fn` member fns) carries
  `fallible(E)` with value + heap-bearing payloads and the full `or
  raise` / `or <substitute>` / `or handler(err)` / `or discard`
  disposition surface. See `spec/semantics.md § "Where each channel
  lives"`.
- **`() fallible(E)` lowering** (commit `6beb1be`, FUv0.8.2 #6).
  Unit-return fallible signatures now compile. The pre-`6beb1be`
  workaround of returning `Int` status codes (sqlite F.5, jobs item
  12, migrations item 3) is no longer needed.
- **`@locality(L1|L2|L3|any)` annotation** (F.32-2 v0.2). Per-locus
  cache-tier budget pin against the working-set estimator;
  `--target-cache lN [--strict]` builds gate on it. Pond does not
  currently annotate any loci; opportunistic uptake is per-lib.
- **Bus routing keys** (commits `7a12dc4` → `2dcc51d`). `keyed_by
  FIELD` on topic decls + `where key == EXPR` on bus_subscribe +
  `on_unmatched: swallow|fail|fallback` disposition + synthesized
  `BusUnmatchedKey` type. Replaces fanout-and-filter-in-userspace
  patterns with per-symbol routing.
- **UDP bus transport** (commit `b820c76` + jumbo-aware `dee2342`).
  Unified `udp://addr:port:listen` scheme covering unicast +
  multicast; payloads spill to heap past 512 B with `LOTUS_PAYLOAD_MAX`
  bumped to 64 KB.
- **`std::io::tcp::set_recv_timeout` / `set_send_timeout`** (commit
  `1ab9f71`). Closes pond/websocket's pong-deadline gap.
- **`std::crypto::crc32`** (commit `48f5b5c`). Available for
  frame-level checksums alongside sha256 / hmac.
- **Bus-routed http / tcp observability** (commits `5ca8beb` +
  `4afbc34`). `std::http::Server` and `std::io::tcp::Stream` now
  publish `io.tcp.**` / `io.http.**` `LogEvent`s when given a
  `log_subject`. Pond/tracing + pond/metrics can subscribe to these
  instead of wrapping their own observability layer.

### Newly-closable contract deviations (source migration pending)

> **Superseded by the 2026-06-08 note above** — these migrations are
> DONE (and `logfmt` is exempt, not migrated). Kept for history.

The following libs ship a "non-fallible method + `last_error_*`
accessor + paired fallible free fn" workaround that v0.8.1's
narrowed two-channel rule retires. Source migrations are not yet
performed; FRICTION.log tracks each lib individually. We're going for
clean breaking changes — no transitional shape, the next source pass
flips each lib's methods to `fallible(E)`.

- `pond/http/client/` — `Client.{get, post, request, send_*}` will
  carry `fallible(HttpError)` directly.
- `pond/sessions/` — `SessionStore.read` to `fallible(SessError)`.
- `pond/logfmt/` — `FileSink` / `OtlpSink` `write`/`line`/`newline`
  to `fallible(LogError)`.
- `pond/tracing/` — `Tracer.export_otlp` to `fallible(TraceError)`.
- `pond/agent/llm/` — `AnthropicClient` / `OpenAiClient` request
  methods to `fallible(LlmError)`.
- `pond/agent/tools/` — `Registry.dispatch_call` to
  `fallible(ToolError)`; the parallel free fn `tools::dispatch`
  collapses into the method.
- `pond/agent/sandbox/` — `Sandbox.run_*` to
  `fallible(SandboxError)`; the paired `_at` free fns collapse.
- `pond/agent/embeddings/` — `Store.{add, search, remove}` to
  `fallible(EmbError)`; the `_checked` free-fn pairs collapse.
- `pond/ml/neural/` — `Trainer.forward` / `apply_delta` to
  `fallible(NnError)`.
- `pond/websocket/` — `WsClient.send_*` / `close` to
  `fallible(WsError)`.

### Sqlite chain — hold

`pond/sqlite/`, `pond/jobs/`, `pond/migrations/` remain on stub
bodies pending `std::db::sqlite::*` from the compiler team
(`FRICTION.log § F.1`). Their *other* deviations are
mechanically closable today:

- F.5 (`() fallible(E)` not lowering) — closed by `6beb1be`. F.6
  (cross-seed non-fallible path-call in expression position) — was
  closed by A3 (2026-05-17). Both retire from the chain's deviation
  list. The "bind methods return Int" workaround in sqlite + the
  matching workarounds in jobs / migrations flip back to
  `() fallible(E)` in the F.1 unblock pass.
- The contract surfaces for `pond/sqlite/`'s `Db` member fns can be
  declared as `fallible(DbError)` again (matching the original
  CONTRACTS.md text) when F.1 lands, without the free-fn shadowing
  the methods.

### Still blocked

Carry-forward inventory of friction with no upstream movement:

- **F.1** — `std::db::sqlite::*` primitive. Gates the sqlite chain.
- **Cross-seed qualified types in struct / locus fields** — affects
  `agent/embeddings/Store`, `ml/neural/{Layer, Trainer}`,
  `jobs/Pool`, `migrations/Runner`. Workaround: flatten cross-seed
  locus refs to scalar fields (`db_path: String`,
  `weights_offset: Int`).
- **G34 two-hop `_util` imports** — CLOSED 2026-06-12 (upstream
  WS3.4): `_util/*` libs are consumable from everywhere, including
  tier libs; qualified literals work in expression position.
  Remaining local copies are by-choice, not blocked.
- **G3 / G4 factory shape** — INVERTED by m90 (#18.6): methods may
  not return locus values; factories are FREE FNS (`mat::zeros`,
  `metrics::counter`, `nn::forward`). The old "free fns can't
  return LocusRef" rule is retired.
- **`or discard` on Unit-return fallible** — CLOSED 2026-06-12:
  works at HEAD (probed in jobs/migrations pass).
- **`or <substitute>` LocusRef → Interface coercion** — see
  `FRICTION.log § or-fallback-no-locus-to-interface-coerce`.
- **No transitive imports in v1** — pond's architectural rule, not a
  compiler block. `pond/logfmt::OtlpSink` and `pond/tracing` cannot
  POST OTLP because they can't import `pond/http/client`. Workaround
  ships the assembled OTLP/JSON bytes via `pending_payload()` for an
  outboard exporter.

Contract surfaces below are the original v1 declarations. Active
deviations from those surfaces in source are catalogued in each
lib's FRICTION.log.

---

## Conventions

- Every lib lives at `pond/<path>/<lib>/` and is a single seed
  (F.19 per-directory).
- Every lib exports its public surface from its top-level `.hl`
  files; consumers reference it via the suggested import alias.
- Error payload types named in fallible returns are declared in
  the producing lib's own seed unless noted otherwise.
- Topic declarations live in the producing lib's seed; subscriber
  libs reference them via the topic's qualified name.

---

## Tier 0 internals — `pond/_util/*`

Small single-file utility libs that consolidate duplicate
helpers. Every util is a namespace lotus operating on
primitives only (so cross-seed import works at v1).

**G34 is CLOSED (2026-06-12, upstream WS3.4).** These utils are
consumable from everywhere — end-apps, other `_util` libs, AND
tier libs (verified with a real two-hop qualified-literal probe).
Remaining local helper copies in tier libs are opportunistic
cleanup, tracked per-lib in FRICTION.log.

> **Deleted in the 2026-12-21 Breaking 0.55 Modernization Cut:**
> `_util/intfloat`, `_util/decimal_float` and `_util/duration_int`.
> `std::math`, native `Decimal`/`Float` ops and native `Duration` /
> `std::time` cover them. Two `_util` libs remain: `kvpack`, `rowbuf`.

### `pond/_util/kvpack/` — alias `kv`

```hale
locus KvPack {
    params { }
    fn get(data: String, key: String) -> String;     // "" if absent
    fn set(data: String, key: String, val: String) -> String;
    fn has(data: String, key: String) -> Bool;
}
```

### `pond/_util/rowbuf/` — alias `rb`

```hale
locus RowBuf {
    params { }
    fn nth_field(row: String, n: Int) -> String;
    fn row_count(buf: String) -> Int;
    fn nth_row(buf: String, idx: Int) -> String;
    fn remove_row(buf: String, target_first_field: String) -> String;
}
```

---

## Tier 0 — Infrastructure

> **Deleted in the 2026-12-21 Breaking 0.55 Modernization Cut:**
> `pond/http/client/` (alias `http`) and `pond/crypto/` (alias
> `crypto`). `std::http` (`std::http::get` / `post` /
> `request`, `std::http::Client`) is the HTTP client, and
> `std::crypto` / `std::hex` / `std::os::getrandom` replace crypto
> (HMAC-SHA256/512, SHA-256/512, the CSPRNG, hex). Every pond lib that
> dials HTTP (`logfmt`, `tracing`) uses `std::http::post`.

### `pond/subprocess/` — alias `sub`

```hale
type SpawnOpts { cmd: String; args: String; cwd: String;
                 env: String; stdin: Bytes; timeout: Duration = 0s; }   // Duration (2026-12-21 cut)
type ExitStatus { code: Int; signaled: Bool; signal: Int; }
type Output { status: ExitStatus; stdout: Bytes; stderr: Bytes; }
// strong-typing pass (hale 0.55.1): closed failure vocabulary (@wire_case(snake)).
@wire_case(snake)
type SpawnErrKind = enum { SpawnFailed, Io, Timeout, Killed, Unsupported };
type SpawnError { kind: SpawnErrKind; detail: String; errno: Int; }

fn spawn(opts: SpawnOpts) -> Output fallible(SpawnError);
fn run(cmd: String, args: String) -> Output fallible(SpawnError);  // convenience

locus Process {                          // long-lived, streaming
    params { cmd: String; args: String = ""; cwd: String = "";
             pid: Int = -1; }
    bus { publish StdoutLine; publish StderrLine; publish ProcessExit; }
    fn send_stdin(b: Bytes) -> () fallible(SpawnError);
    fn signal(sig: Int) -> () fallible(SpawnError);
    fn wait() -> ExitStatus fallible(SpawnError);
}
topic StdoutLine  { payload: String; }
topic StderrLine  { payload: String; }
topic ProcessExit { payload: ExitStatus; }
```

### `pond/math/matrix/` — alias `mat`

**Updated 2026-06-08 — CQRS no-locus-return.** Factories, binary
ops, `transpose`, and the sentinel helpers are **free fns**: a
locus method may not return a locus value (`Matrix` is a locus), so
the `Mat` namespace-lotus methods were extracted to free fns
(hale v0.8.2 m90 / commit `04657b1`). Bind to the lib's alias
(`mat::zeros(...)`, etc.). Non-fallible ops use sentinel-predicate
pairs; bounds-checked variants are fallible free fns.

```hale
@form(vec)
locus Matrix {                           // row-major dense
    params { rows: Int; cols: Int; }
    capacity { heap data of Float; }
    // synthesized: len, get, set, push, pop, sort_*
    // user-added on top (data-returning, allowed as methods):
    fn at(r: Int, c: Int) -> Float;              // returns 0.0 on OOB
    fn set_at(r: Int, c: Int, v: Float) -> ();   // no-op on OOB
}

// Factories + binary ops + sentinels are FREE FNS (return a locus,
// which methods may not):
fn zeros(rows: Int, cols: Int) -> Matrix;
fn eye(n: Int) -> Matrix;
fn from_rows(rows: Int, cols: Int, data: String) -> Matrix;
fn matmul(a: Matrix, b: Matrix) -> Matrix;       // error_matrix on mismatch
fn add(a: Matrix, b: Matrix) -> Matrix;          // error_matrix on mismatch
fn scale(a: Matrix, k: Float) -> Matrix;
fn dot(a: Matrix, b: Matrix) -> Float;           // nan_sentinel on mismatch
fn transpose(m: Matrix) -> Matrix;

fn error_matrix() -> Matrix;                     // rows=-1 sentinel
fn is_error(m: Matrix) -> Bool;
fn nan_sentinel() -> Float;
fn is_nan(f: Float) -> Bool;

// Fallible bounds-checked variants (also free fns):
fn at_checked(m: Matrix, r: Int, c: Int) -> Float fallible(IndexError);
fn set_at_checked(m: Matrix, r: Int, c: Int, v: Float) -> Float fallible(IndexError);
fn index_of(rows: Int, cols: Int, r: Int, c: Int) -> Int fallible(IndexError);
fn check_matmul_shapes(a_rows: Int, a_cols: Int, b_rows: Int, b_cols: Int) -> () fallible(MatrixError);
fn check_same_shape(a_rows: Int, a_cols: Int, b_rows: Int, b_cols: Int) -> () fallible(MatrixError);
fn check_dot_shapes(a_rows: Int, a_cols: Int, b_rows: Int, b_cols: Int) -> () fallible(MatrixError);

// strong-typing pass (hale 0.55.1): closed failure vocabulary (@wire_case(snake)).
@wire_case(snake)
type MatrixErrKind = enum { ShapeMismatch, Empty };
type MatrixError { kind: MatrixErrKind; }
```

**Consumer pattern:**
```hale
import "vendor/pond/math/matrix" as mat;
let z = mat::zeros(3, 3);
let i = mat::eye(3);
let p = mat::matmul(i, z);
if mat::is_error(p) { /* shape mismatch */ }
```

### `pond/math/stats/` — alias `stats`

```hale
fn mean(xs: Matrix) -> Float;            // operates on row-vec Matrix
fn variance(xs: Matrix) -> Float;
fn stddev(xs: Matrix) -> Float;
fn quantile(xs: Matrix, q: Float) -> Float fallible(StatsError);
fn min_max(xs: Matrix) -> Matrix;        // 1x2 [min, max]

locus OnlineMoments {                    // Welford's running mean/var
    params { n: Int = 0; mean: Float = 0.0; m2: Float = 0.0; }
    fn observe(x: Float) -> ();
    fn current_mean() -> Float;
    fn current_var() -> Float;
}

// strong-typing pass (hale 0.55.1): closed failure vocabulary (@wire_case(snake)).
@wire_case(snake)
type StatsErrKind = enum { Empty, OutOfRange };
type StatsError { kind: StatsErrKind; }
```

### `pond/units/` — aliases `units`, `q` for the optional seed

The public unit symbols and exact equations are the seven root `.hl` files,
indexed by `units/README.md` (986 declarations). The root import adds only
units, with no rounding policy and no principal quantity except the stdlib's
existing time types. Literal suffixes are global even across aliased imports;
consumers must not redeclare a catalogue symbol. Applications choose one
principal quantity per connected component.

```hale
import "vendor/pond/units" as units;
type Length = quantity Int in um;
```

The optional `units/quantities` seed imports that catalogue and defines the 53
principal quantities and denominations listed in its README, plus `Kelvin`,
`Celsius`, `Fahrenheit`, `Rankine` points over `TemperatureDelta`. Its defaults
are an opt-in precision/range choice, not limits imposed by the catalogue.
No default rounding or physical-validity range is attached. Alternative
boundaries refine these types (`type Fine = q::Length in nm;`) instead of
introducing a second principal quantity. At the verified compiler revision,
local scalar refinements enable imported point constructors; plain aliases
and qualified calls are not equivalent in native lowering.

There is no derived-dimension arithmetic or approximate conversion API.
Separate components deliberately include degree/radian, Da/gram, energy/torque
and absorbed/equivalent dose. `entity` and `e_charge` use exact revised-SI
constants. Common customary units disambiguate system and kind in their names.

Verification includes independent golden rational relationships, native signed
conversion/rounding tests, check/build rejection fixtures, and two runnable
examples. Every unit needs an independent golden relationship. Changes to a
symbol, factor or default denomination change this public contract.

### `pond/term/` — alias `term`

Terminal control. Pure Hale: the I/O surface delegates to
`std::term` / `std::io::{stdout,stdin}` (hale #108–#110; the
lib's original FFI glue moved upstream). Color values share one
Int axis: `-1` default, `0..255` palette, `rgb(r,g,b)`
truecolor.

```hale
// capability detection
// ColorProfile: @wire_case(snake) enum { Auto, Ascii, Ansi16, Ansi256, TrueColor }
//   wire: auto|ascii|ansi16|ansi256|true_color (ColorProfile::parse/name)
fn detect_profile() -> ColorProfile;     // never Auto; reads NO_COLOR/FORCE_COLOR/TERM
fn profile_name(p: ColorProfile) -> String;   // the enum's wire spelling
fn resolve_profile(p: ColorProfile) -> ColorProfile;   // Auto -> detect_profile()

// styled text
type Style { fg: Int = -1; bg: Int = -1;
             bold: Bool; dim: Bool; italic: Bool;
             underline: Bool; reverse: Bool; strike: Bool; }
fn rgb(r: Int, g: Int, b: Int) -> Int;
locus Styler {                           // namespace lotus, profile-aware downgrade
    params { profile: ColorProfile = ColorProfile::Auto; }
    fn apply(st: Style, s: String) -> String;
    fn prefix(st: Style) -> String;
}
fn style_apply(profile: ColorProfile, st: Style, s: String) -> String;  // free-fn core
fn style_prefix(profile: ColorProfile, st: Style) -> String;
fn fit_color(profile: ColorProfile, c: Int) -> Int;             // downgrade math

// stylized console printer (one per app)
locus Console {
    params { profile: ColorProfile = ColorProfile::Auto;  // Auto = detect at paint
             out_width: Int = 0; }       // 0 = probe terminal (fallback 60)
    fn title(s: String) -> ();           // bold underline, blank line before
    fn rule(label: String) -> ();        // ── label ───── to out_width
    fn kv(key: String, value: String) -> ();
    fn bullet(s: String) -> ();
    fn info(s: String) / success(s: String) -> ();   // stdout sigil lines
    fn warn(s: String) / error(s: String) -> ();     // stderr sigil lines
    fn step(n: Int, total: Int, s: String) -> ();    // [n/total] marker
    fn paint(st: Style, s: String) -> String;        // style, don't print
    fn paint_fg(c: Int, s: String) -> String;
    fn write(s: String) / line(s: String) / newline() -> ();  // std::text::Sink shape
}

// raw escape builders (free fns)
fn reset() / cursor_to(row, col) / cursor_home() -> String;
fn cursor_hide() / cursor_show() -> String;
fn clear_screen() / clear_line() -> String;
fn alt_screen_on() / alt_screen_off() -> String;
fn sync_on() / sync_off() -> String;     // DEC 2026
fn mouse_on() / mouse_off() -> String;   // SGR 1002+1006
fn paste_on() / paste_off() -> String;   // 2004
fn window_title(s: String) -> String;    // OSC 0
fn hyperlink(url: String, text: String) -> String;   // OSC 8

// terminal I/O
fn is_tty(fd: Int) -> Bool;
fn width() -> Int;                       // 0 when not a tty
fn height() -> Int;
fn write_raw(s: String) -> Int;          // one write(2); bypasses _IOLBF
fn read_byte(timeout: Duration) -> Int;   // 0..255 / -1 timeout / -2 EOF (Duration, 2026-12-21 cut)

locus RawMode {                          // birth enables, dissolve restores
    params { active: Bool = false; }
    fn is_active() -> Bool;
}
```


## Tier 1 — Rails-shape web stack

### `pond/db/` — alias `db`

Backend-neutral relational store, Go `database/sql` shape (added
2026-06; commit `f8e2c62`). Declares the `DbDriver` interface + the
result shapes every driver speaks; concrete drivers (`pond/pq`,
`pond/sqlite`) structurally satisfy it (F.20 — no `impl`). Apps
program against the interface and inject a driver, so a backend swap
is a one-line change. **Errors travel as values**, not channels:
F.20 interface methods can't be `fallible(E)`, so every result
carries `ok: Bool` + `err: DbError` (the driver does the fallible
protocol work internally and packs the outcome).

```hale
interface DbDriver {
    fn backend() -> DbBackend;                    // Postgres | Sqlite | Memory
    fn open() -> Status;
    fn close();
    fn exec(sql: String) -> ExecResult;           // INSERT/UPDATE/DELETE/DDL
    fn query_one(sql: String) -> Row;             // ok=false, err.kind=DbErrKind::NoRow on empty
    fn query_all(sql: String) -> Rows;
    fn exec_params(sql: String, args: Args)  -> ExecResult;   // $1/$2 bind — safe path
    fn query_params(sql: String, args: Args) -> Rows;
    fn begin() -> Status; fn commit() -> Status; fn rollback() -> Status;
    fn tx_status() -> TxnState;                   // Idle | InTx | Aborted | Pool
}

// strong-typing pass (hale 0.55.1): every closed set is a @wire_case(snake)
// enum — an unknown kind cannot be constructed. Wire spellings come from
// DbErrKind::parse/name, DbBackend::parse/name, TxnState::parse/name.
@wire_case(snake)
type DbErrKind = enum { None, OpenFailed, QueryFailed, ExecFailed, NoRow,
                        Constraint, Busy, Io, Protocol, Unsupported,
                        StartupRejected, AuthFailed, Tls, Config };
@wire_case(snake)
type DbBackend = enum { Postgres, Sqlite, Memory };
@wire_case(snake)
type TxnState = enum { Idle, InTx, Aborted, Pool };

type DbError    { kind: DbErrKind = DbErrKind::None; engine_code: Int; detail: String; }
                  // kind==DbErrKind::None → success
type Status     { ok: Bool; err: DbError; }
type ExecResult { ok: Bool; err: DbError; rows_affected: Int; last_insert_rowid: Int; }
type Row        { ok: Bool; err: DbError; data: String; }            // tab-separated columns
type Rows       { ok: Bool; err: DbError; csv: String; n: Int; }     // newline rows

type ArgVal { val: String; is_null: Bool; }
@form(vec)
locus Args {                                      // ordered bind params for $1/$2/...
    params { n: Int = 0; }
    capacity { heap data of ArgVal; }
    fn add(s: String) -> ();
    fn add_null() -> ();
    fn count() -> Int;
    fn val_at(i: Int) -> String;
    fn null_at(i: Int) -> Bool;
}
```

### `pond/pq/` — alias `pq`

Postgres driver speaking the pgwire v3 protocol over TCP (added
2026-06; commits `d0f8123`, `f23c27b`, `6945294`). Satisfies
`db::DbDriver`. Vendors `pond/db`.

**Breaking change, 2026-12-21 (Breaking 0.55 Modernization Cut):**
`password: String` and `vault: String` are DELETED on both `PgConn`
and `PgPool`. One credential surface remains:
`credential: std::secret::Credential = std::secret::Credential { }`
(sealed; `env_var:` or `vault:` source). When `credential.ready()` the
revealed text goes into the SCRAM exchange's `@secret` parameter in the
one statement that uses it; when not ready, the connection attempts
trust. A server that asks for a password against an unready credential
fails `auth_failed`. `sslmode` and `channel_binding` are now enums
(`SslMode`, `ChannelBinding`), not strings — the wire spellings come
from `SslMode::parse` / `::name` and `ChannelBinding::parse` / `::name`.

Auth: **trust** (credential not ready) and **SCRAM-SHA-256** (credential
ready; RFC 5802 / 7677), with SCRAM-SHA-256-PLUS channel binding when
`channel_binding` asks (2026-12-06). Negotiated at `open()` from the
server's Authentication reply. MD5 is unsupported. The credential is
revealed only into the handshake, in one statement, through an
`@secret` parameter. A trust server asks for no password, so the
credential is not consulted there; to refuse such a server, set
`channel_binding: ChannelBinding::Require`.

**TLS** (2026-07-14, daydream-dvl): `sslmode: SslMode` drives a
STARTTLS-style pgwire SSLRequest at the top of `open()`, before
StartupMessage. Four variants (libpq's load-bearing set):

| `SslMode` | wire string | on server 'S' (TLS offered) | on server 'N' (no TLS) |
|---------------|---------------|-----------------------------|------------------------|
| `SslMode::Disable` | `disable` | (never sends SSLRequest) | dials plaintext |
| `SslMode::Prefer` **(default)** | `prefer` | upgrade, no cert verify | fall back to plaintext |
| `SslMode::Require` | `require` | upgrade, **no** cert verify | **fail closed** (kind `tls`) |
| `SslMode::VerifyFull` | `verify-full` | upgrade + hostname/chain verify vs system trust store | **fail closed** (kind `tls`) |

Default is **`SslMode::Prefer`** (libpq's own default): opportunistic
TLS with a plaintext fallback, so every existing plaintext-only call
site keeps working while TLS-capable servers get encryption
automatically. `Require`/`VerifyFull` never downgrade. `VerifyFull`
needs the server's CA in the system trust store; `Require` does not
(encrypt without authenticating — the sorcery-fleet posture vs RDS). An
unknown wire string is rejected by `SslMode::parse` at the caller's
boundary (`hale` `@wire_case(kebab)`); `PgConn`/`PgPool` take the enum.
`channel_binding` is `ChannelBinding` (`Disable` default, `Prefer`,
`Require`): `Require` without TLS is refused at `open()` (kind
`config`). A definitive TLS negotiation failure (refused under
require/verify-full, handshake failure, junk reply) is fail-fast; a
peer-close *before* the reply is a retryable `io` cold-dial transient.
**Scheduler caveat:** hale's TLS recv blocks the OS thread (no
async_io park), so a TLS PgConn/PgPool must NOT be placed on an
async_io pool — fine on ordinary cooperative pools where pq already
blocks.

**`prefer` post-`'S'` handshake failure — deliberate libpq divergence
(2026-07-15, daydream-dvl PR review B1).** The table's `'S'`/`'N'`
columns describe the server's *reply byte*; they do not cover a
handshake that fails *after* `'S'`. `prefer` is **libpq-compatible on
the `'N'` path** (server has no TLS → fall back to plaintext) but
**stricter than libpq on a post-`'S'` handshake failure: it fails
closed** (`kind: "tls"`, fail-fast) under *every* sslmode including
`prefer`, rather than downgrading to plaintext as libpq's `prefer`
would. Rationale: once the server answered `'S'`, the plaintext-capable
branch is already behind us, so a broken handshake is anomalous — a
silent fallback there would mask active MITM interference (a
stripped/tampered handshake) instead of merely accommodating a
plaintext-only server. libpq's fallback on that path is a compatibility
behavior, not a security feature; pq chooses fail-closed. A
plaintext-retry fallback for strict libpq parity is a possible
follow-up if a consumer needs it.

**Operational guidance (2026-07-14, rl-critic hardening round).**
`prefer`'s fallback is intentionally silent-safe-by-default for the
library (existing plaintext callers must not break), but production
consumers should pin `sslmode` explicitly — `require` for RDS-class
deployments — rather than rely on the default; daydream's own pinning
is tracked separately (daydream-8a4). A `prefer` fallback now logs a
one-line `[pq] tls: ... negotiated PLAINTEXT ...` notice so the
downgrade is observable. Pass a hostname, not an IP literal, as `host`
under `require`/`verify-full` (SNI / `SSL_set1_host` have DNS-name
semantics). `PgPool.open()` now enforces transport homogeneity across
its pooled connections — a mismatch after connection 0 (only reachable
under `prefer` against a non-uniform backend) fails the whole pool
closed (kind `tls`) instead of risking a connection's handle being
driven through the wrong transport family. `PgPool.close()` is now
idempotent (guarded by an internal `opened` flag) — a second call is a
no-op instead of double-closing already-torn-down TLS handles.

```hale
import "vendor/pond/db" as db;

@wire_case(kebab)
type SslMode = enum { Disable, Prefer, Require, VerifyFull };   // default SslMode::Prefer
@wire_case(snake)
type ChannelBinding = enum { Disable, Prefer, Require };       // default ChannelBinding::Disable

// strong-typing pass (hale 0.55.1): units + bounded/quantity types replace
// bare ints. `port` is Port, `PgPool.size` is PoolSize, `recv_chunk` is a
// ByteCount (divide by `1B` at the raw-syscall boundary), `txn_state` is the
// db::TxnState enum, and every failure is a db::DbErrKind variant.
unit B; unit KiB = 1024 B; unit MiB = 1048576 B;
type ByteCount = quantity Int in B;                // 8KiB default for recv_chunk
type Port = Int { range: 1..=65535; };             // 5432 default
type PoolSize = Int { range: 1..=256; };           // 4 default (PgPool.size)

locus PgConn {                                     // single connection
    params { host = "127.0.0.1"; port: Port = 5432; user = "postgres";
             database = "postgres";
             credential: std::secret::Credential = std::secret::Credential { };  // sealed (2026-12-21 cut; replaces password+vault)
             sslmode: SslMode = SslMode::Prefer;
             tls_options: std::io::tls::Options = std::io::tls::Options { min_version: "1.2" };
             channel_binding: ChannelBinding = ChannelBinding::Disable;
             sock = -1; connected = false; tls = false;  // tls: derived, not a caller knob
             txn_state: db::TxnState = db::TxnState::Idle;   // 0.55.1: was String "idle"
             recv_chunk: ByteCount = 8KiB;                   // 0.55.1: was Int 8192
             /* + rx_buf BytesBuilder */ }
    // satisfies db::DbDriver: backend() → db::DbBackend::Postgres,
    // tx_status() → db::TxnState (Idle|InTx|Aborted), and every error as
    // db::DbErrKind (via __PgResult / __SaslResult typed fields).
}

locus PgPool {                                     // fixed-size connection pool
    params { host; port: Port; user; database;
             credential: std::secret::Credential = std::secret::Credential { };  // sealed (2026-12-21 cut)
             sslmode: SslMode = SslMode::Prefer; size: PoolSize = 4; pool_tls = false;
             tls_options: std::io::tls::Options = std::io::tls::Options { min_version: "1.2" };
             channel_binding: ChannelBinding = ChannelBinding::Disable; }
    // satisfies db::DbDriver; round-robin acquire over `size` PgConns.
    // Each pooled PgConn is opened trust-first or with the credential's
    // revealed text (one statement, @secret param); `pool_tls` is derived
    // once (homogeneous pool) and selects the transport for every pooled
    // op. begin/commit/rollback are no-ops (tx_status() → db::TxnState::Pool,
    // 0.55.1: was the String "n/a (pool)") — use a single PgConn for
    // transactions. backend() → db::DbBackend::Postgres.
}
```

### `pond/sqlite/` — alias `sqlite`

> Suggested alias changed `db` → `sqlite` to avoid colliding with the
> new `pond/db` driver interface.

```hale
// strong-typing pass (hale 0.55.1): the failure vocabulary is a closed
// @wire_case(snake) enum (SqliteErrKind::parse/name); an unknown kind
// cannot be constructed. `Driver.txs` is the db::TxnState enum and
// Driver.api maps SqliteErrKind → db::DbErrKind.
@wire_case(snake)
type SqliteErrKind = enum { None, OpenFailed, ExecFailed, PrepareFailed,
                            StepFailed, BindFailed, FinalizeFailed, NoRow,
                            Busy, Constraint, Io };
type DbError { kind: SqliteErrKind = SqliteErrKind::None; sqlite_code: Int; detail: String; }
type Row { data: String; }                // tab-separated columns, v0
type Rows { csv: String; }                // newline-separated rows, v0
type ExecResult { rows_affected: Int; last_insert_rowid: Int; }

locus Db {
    params { path: String = ":memory:"; conn_handle: Int = -1; }
    fn exec(sql: String) -> ExecResult fallible(DbError);
    fn query_one(sql: String) -> Row fallible(DbError);
    fn query_all(sql: String) -> Rows fallible(DbError);
    fn prepare(sql: String) -> Int fallible(DbError);  // returns stmt handle
    fn bind_text(stmt: Int, idx: Int, val: String) -> () fallible(DbError);
    fn bind_int(stmt: Int, idx: Int, val: Int) -> () fallible(DbError);
    fn step(stmt: Int) -> Row fallible(DbError);
    fn finalize(stmt: Int) -> () fallible(DbError);
}

locus Driver {                 // (2026-07-06 — promoted from pond/migrations)
    params { conn: Db; }       // caller-owned connection
    // db::DbDriver adapter: satisfies backend/open/close/exec/
    // query_one/query_all/exec_params/query_params/begin/commit/
    // rollback/tx_status by catching every DbError on the value
    // channel and repacking it into the db::* ok/err shapes.
    // 0.55.1: backend() → db::DbBackend::Sqlite, txs: db::TxnState
    // (Idle|InTx|Aborted), tx_status() → db::TxnState, and __map_kind
    // maps SqliteErrKind → db::DbErrKind (statement-stage kinds →
    // QueryFailed).
}
```

> **As-built (2026-06-12, F.1 closed).** `Db` is a real pure-`@ffi`
> driver over the system `libsqlite3` (`glue.c` + `hale.toml [ffi]
> link=["sqlite3"]`); all eight SQL ops are member fns
> `fallible(DbError)` exactly as locked above. `sqlite::Db` does
> NOT satisfy `db::DbDriver` (signature shapes differ — FRICTION.log
> § pond/sqlite F.7); `sqlite::Driver` (above, 2026-07-06 — formerly
> `migs::SqliteDriver`) is the in-seed adapter for `DbDriver`
> consumers. Build boxes need `libsqlite3-dev`.

> **Deleted in the 2026-12-21 Breaking 0.55 Modernization Cut:**
> `pond/router/` (alias `router`) — its `RouteParams` (qs / path_keys /
> path_vals), `Handler`, `Middleware`, `Router` (`add` / `use` /
> `dispatch`) and `path_param` / `query_param` are superseded by
> `std::http::Router` (hale ≥ v0.11.4). Programs route with the stdlib
> surface directly.

### `pond/sessions/` — alias `sess`

**Breaking change, 2026-12-21 (Breaking 0.55 Modernization Cut):**
`secret: Bytes` and `ttl_seconds: Int` are DELETED. `SessionStore` is
`@sealed` and takes `signer: std::secret::Signer` plus `ttl: Duration`;
the clock is `std::time::Time` (`std::time::current()`), so the free
fns take a `Time` / `Duration` instead of `now_seconds` /
`ttl_seconds` ints. The key never reaches this lib's code: the signer
computes and verifies the HMAC (zero-reveal).

```hale
type Session { id: String; data: String; }  // data is tab-separated kv
// strong-typing pass (hale 0.55.1): closed failure vocabulary (@wire_case(snake)),
// SessionErrKind::parse/name; an unknown kind cannot be constructed.
@wire_case(snake)
type SessionErrKind = enum { None, Missing, Malformed, Tampered, Expired };
type SessionError { kind: SessionErrKind = SessionErrKind::None; }

@sealed
locus SessionStore {
    params { signer: std::secret::Signer = std::secret::Signer { };  // sealed (2026-12-21 cut; replaces secret)
             ttl: Duration = 24h; }                                   // native Duration (was ttl_seconds: Int)
    fn read(cookie_header: String) -> Session fallible(SessionError);
    fn write(s: Session) -> String;        // returns Set-Cookie value
    fn invalidate(id: String) -> String;
}

fn sign_payload(signer: std::secret::Signer, s: Session, now: std::time::Time, ttl: Duration) -> String;   // zero-reveal
fn verify_cookie(signer: std::secret::Signer, cookie_header: String, now: std::time::Time) -> Session fallible(SessionError);

fn get_value(s: Session, key: String) -> String;
fn set_value(s: Session, key: String, val: String) -> Session;
```

### `pond/jobs/` — alias `jobs`

```hale
// strong-typing pass (hale 0.55.1): `id` is the distinct JobId (construct
// JobId(n), read Int(id)), `max_attempts` is the bounded AttemptLimit range,
// Pool.workers is the bounded WorkerCount range, and the error vocabulary is
// the closed @wire_case(snake) JobErrKind enum. `kind` on Job stays an
// open application-defined label.
type JobId = distinct Int;
type AttemptLimit = Int { range: 1..=100; };
type WorkerCount = Int { range: 1..=256; };

type Job { id: JobId; kind: String; payload: String; attempt: Int;
           max_attempts: AttemptLimit; }
                  // id added 2026-06-12: ack(job_id)/fail(job_id, ..) are uncallable without it
type JobResult { ok: Bool; detail: String; }
@wire_case(snake)
type JobErrKind = enum { None, Empty, Db, NotFound };
type JobError { kind: JobErrKind; detail: String; }

interface JobHandler {
    fn invoke(j: Job) -> JobResult;
}

locus Queue {                              // sqlite-backed
    params { db: Db; table: String = "pond_jobs"; }
    fn enqueue(kind: String, payload: String, max_attempts: AttemptLimit) -> JobId fallible(JobError);
    fn dequeue() -> Job fallible(JobError); // empty → fail kind=JobErrKind::Empty
    fn ack(job_id: JobId) -> () fallible(JobError);
    fn fail(job_id: JobId, retry: Bool) -> () fallible(JobError);
}

locus Pool {                               // worker pool
    params { queue: Queue; workers: WorkerCount = 4; handler: JobHandler; }
    birth() { /* spawn workers */ }
    drain() { /* finish in-flight */ }
}
```

### `pond/migrations/` — alias `migs`

**Updated 2026-07-06 — v2 respell: registration-then-run**
(FRICTION.log § pond/migrations entry 13; the v1 `apply()`/Bool-latch
surface is removed). golang-migrate shaped: the app registers a
`Migrations` set and injects it; run verbs are fallible member fns
(v0.8.1 narrowing). Backend-neutral (runs against `pq` or
`sqlite::Driver`), idempotent (`up()` re-run is a no-op),
per-migration explicit transactions, postgres advisory lock around
run ops, dirty/force repair protocol. Down migrations are opt-in
per registration (`add` = irreversible, `add_rev` = reversible);
forward-only remains the recommended OPERATING stance for live
authority DBs (see README).

```hale
import "vendor/pond/db" as db;

// strong-typing pass (hale 0.55.1): `version` is the distinct
// MigrationVersion (construct MigrationVersion(n), read Int(v)), and the
// failure vocabulary is the closed @wire_case(snake) MigrationErrKind enum.
type MigrationVersion = distinct Int;

type Migration {                          // types.hl
    version:  MigrationVersion = MigrationVersion(0);  // strictly ascending, >= 1
    name:     String = "";
    up_sql:   String = "";
    down_sql: String = "";                // "" = irreversible
}
@wire_case(snake)
type MigrationErrKind = enum { None, BadSet, EnsureFailed, Dirty,
                               LockFailed, NotFound, Irreversible,
                               MigrationFailed, RollbackFailed, ForceFailed };
type MigrationError {                     // fallible payload; kinds:
    kind:        MigrationErrKind = MigrationErrKind::None;  // bad_set | ensure_failed |
    version:     MigrationVersion = MigrationVersion(0);     //   dirty | lock_failed |
    name:        String = "";             //   not_found | irreversible |
    detail:      String = "";             //   migration_failed | rollback_failed |
    engine_code: Int    = 0;              //   force_failed
}

@form(vec)
locus Migrations {                        // build in a main/lifecycle frame
    fn add(version: MigrationVersion, name: String, up_sql: String);
    fn add_rev(version: MigrationVersion, name: String, up_sql: String, down_sql: String);
    fn count() -> Int;
    fn entry(i: Int) -> Migration;        // zero Migration out of range
}

locus Migrator {
    params {
        driver:  db::DbDriver;   // injected: pq::PgConn / pq::PgPool / sqlite::Driver (see sqlite F.7)
        set:     Migrations;     // injected registration set
        verbose: Bool = true;    // narration; false = silent (tests)
    }
    fn ensure() -> () fallible(MigrationError);   // tracking table bringup + v1→v2 upgrade
    fn current_version() -> MigrationVersion;     // MigrationVersion(0) if none
    fn dirty() -> Bool;
    fn pending() -> Int;
    fn up() -> Int fallible(MigrationError);      // all pending; returns count
    fn down(n: Int) -> Int fallible(MigrationError);
    fn steps(n: Int) -> Int fallible(MigrationError);  // signed: +apply / -revert
    fn goto(v: MigrationVersion) -> Int fallible(MigrationError);   // to exactly v (0 or registered)
    fn force(v: MigrationVersion) -> () fallible(MigrationError);   // repair hatch: reset record, clear dirty
}
```

Backend gating in `Migrator` branches on `db::DbBackend::Sqlite` /
`db::DbBackend::Postgres` (the `DbDriver.backend()` enum, 0.55.1), never
on a string.

---

## Tier 2 — Observability + supervision

### `pond/logfmt/` — alias `logfmt`: `OtlpSink` only

**Trimmed 2026-12-21 (Breaking 0.55 Modernization Cut).** The lib ships
one locus, `OtlpSink`; `FileSink` and `ConsoleSink` are DELETED
(`std::log::FileSink` / `std::log::ConsoleSink` own those, promoted in
hale ≥ v0.11.8). `OtlpSink` structurally satisfies the **`std::text::Sink`**
interface (`write`/`line`/`newline`) — there is no `std::log::Sink`.
That interface is **non-fallible**, so the sink methods stay
non-fallible (making them `fallible(E)` would break interface
satisfaction); failures ride the structural channel. This lib is
EXEMPT from the v0.8.1 fallible flip, not a pending migration. The
OTLP flush POSTs via `std::http::post` (no `pond/http/client` dep).

```hale
// strong-typing pass (hale 0.55.1): `batch_size` is a bounded Int range.
type BatchSize = Int { range: 1..=10000; };

locus OtlpSink {                          // OTLP over HTTP; sole locus of the lib
    params { endpoint: String; service_name: String = "hale-app";
             batch_size: BatchSize = 32; }
    fn write(s: String) -> ();
    fn line(s: String) -> ();
    fn newline() -> ();
    fn on_event(e: std::log::LogEvent) -> ();   // log.** subscriber, source severity kept
    fn flush() -> ();
    fn pending_payload() -> String;
    fn batches_count() -> Int;
    fn pending_event_count() -> Int;
    fn last_error_kind() -> String;
}
```

> **Deleted in the 2026-12-21 Breaking 0.55 Modernization Cut:**
> `pond/metrics/` (alias `metrics`) — `std::metrics` owns the
> Registry, counter/gauge/histogram and Prometheus exposition.
> `pond/router/` (alias `router`) — `std::http::Router` owns routing
> and path params.

### `pond/supervisor/` — alias `sup`

```hale
// strong-typing pass (hale 0.55.1): closed sets are @wire_case(snake)
// enums (SupStrategy::parse/name, RestartPolicy::parse/name) and the
// restart budget is the bounded RestartLimit range. There is no
// `escalate` strategy — a child that exhausts its intensity budget
// bubbles its failure (it is not a routing choice).
@wire_case(snake)
type SupStrategy = enum { OneForOne, OneForAll, RestForOne };
@wire_case(snake)
type RestartPolicy = enum { Permanent, Transient, Temporary };
type RestartLimit = Int { range: 0..=1000; };
type ChildSpec { name: String; policy: RestartPolicy; }  // field spelled
                                                         // `policy`: `restart` is reserved

locus Supervisor {
    params { strategy: SupStrategy; max_restarts: RestartLimit = 3;
             window: Duration = 60s; }   // native Duration (2026-12-21 cut; was window_seconds: Int)
    fn add_child(spec: ChildSpec, child: LocusRef) -> ();
    // on_failure machinery routes through the strategy
}
```

### `pond/tracing/` — alias `trace`

```hale
type SpanId { id: String; }
type Span { id: SpanId; parent: SpanId; name: String;
            start: Duration; end: Duration; attrs: String; }   // native Duration (2026-12-21 cut; was start_ns/end_ns: Int)

locus Tracer {                           // one per app; mirrors locus tower
    params { service_name: String; }
    fn start_span(name: String, parent: SpanId) -> SpanId;
    fn end_span(id: SpanId) -> ();
    fn add_attr(id: SpanId, key: String, val: String) -> ();
    fn export_otlp(endpoint: String) -> () fallible(TraceError);
}

// strong-typing pass (hale 0.55.1): closed failure vocabulary.
@wire_case(snake)
type TraceErrKind = enum { None, Io, Non2xx };
type TraceError { kind: TraceErrKind = TraceErrKind::None; detail: String; }
topic SpanCompleted { payload: Span; }   // declared in tracer.hl (same file as publisher)
```


## Tier 3 — Realtime

### `pond/websocket/` — alias `ws`

RFC 6455 WebSocket client + server-side upgrade (added 2026-05; was
listed as backlog). Owner-driven recv model: blocking pumps
(`open`/`read_msg`/`handshake`) return `Bool` and stash failure on
`self.last_error` so run-loop predicates stay clean; the outbound
send surface (`send_*`/`close`) is `fallible(WsError)` (v0.8.1).

```hale
// strong-typing pass (hale 0.55.1): every closed set on the websocket surface
// is a @wire_case(snake) enum (WsMsgKind::parse/name, WsOpcode, WsPhase,
// WsErrKind), and port/chunk sizes are typed (Port, ByteCount).
unit B; unit KiB = 1024 B; unit MiB = 1048576 B;
type ByteCount = quantity Int in B;
type Port = Int { range: 0..=65535; };
@wire_case(snake)
type WsMsgKind = enum { None, Text, Binary, Ping, Pong, Close };
@wire_case(snake)
type WsOpcode = enum { None, Continuation, Text, Binary, Close, Ping, Pong, Unknown };
@wire_case(snake)
type WsPhase = enum { None, Dial, Tls, Handshake, Recv, Send, Frame, Close, Error };
@wire_case(snake)
type WsErrKind = enum { None, Io, Handshake, Framing, Close, Timeout, MaxRetries };

type WsMessage  { kind: WsMsgKind = WsMsgKind::None;
                  text: StringView = ""; bytes: BytesView = b""; }
type WsError    { kind: WsErrKind = WsErrKind::None; detail: String; }
type WsLogEvent { phase: WsPhase = WsPhase::None; detail: String = "";
                  bytes: ByteCount = 0B; op: WsOpcode = WsOpcode::None; }
interface WsLogger { fn log(e: WsLogEvent); }                  // NoopWsLogger / StderrWsLogger

locus WsClient {
    params { url: String; extra_headers = ""; auto_reconnect = true;
             max_retries: Int = -1; reconnect_initial = 1s; reconnect_max = 30s;
             tls_options: std::io::tls::Options = std::io::tls::Options { min_version: "1.2" }; }   // wss (2026-12-06)
    fn open() -> Bool;                         // connect + handshake; last_error on fail
    fn read_msg() -> Bool;                     // pump one message into self (Bool: got one)
    fn send_text(s: String) -> () fallible(WsError);
    fn send_bytes(b: Bytes) -> () fallible(WsError);
    fn close() -> () fallible(WsError);
}

locus WsServerConn {                           // per-connection server side
    params { ping_interval = 0s; pong_timeout = 0s; }   // liveness deadlines (0 = off; added 2026-06-12)
    fn handshake() -> Bool;                    // consume the HTTP Upgrade, send 101 (bounded by pong_timeout)
    fn read_msg() -> Bool;
    fn send_text(s: String) -> () fallible(WsError);
    fn send_binary(b: Bytes) -> () fallible(WsError);
    fn close() -> () fallible(WsError);
}

// Frame + handshake free fns (build_request(host, path, key,
// extra_headers) / parse_response(b, expected_accept) /
// compute_accept / parse_request / build_101_response / emit_frame /
// peek_header / parse_url, ...) are the lower-level surface.
// 2026-06-12: build_request takes the caller's random key;
// parse_response validates Sec-WebSocket-Accept (RFC 6455 § 4.1).
```


### `pond/realtime/nats/` — alias `nats`

NATS client (core protocol + JetStream) and a `std::bus` adapter
(added 2026-09-24, pond#23). The client is owner-driven like
`WsClient`: pumps return `Bool` and leave the reason on `last_error`;
writes are `fallible(NatsError)`. The adapter delivers at least once
and audits acknowledgement with an inline closure.

```hale
// strong-typing pass (hale 0.55.1): every closed set here is a @wire_case(snake)
// enum, byte counts are ByteCount quantities, the dial port is a bounded Port
// Int range, and timestamps are std::time::Time. No discriminator String left.
@wire_case(snake) type FrameOp = enum { None, Msg, Hmsg, Info, Ping, Pong, Ok, Err };   // NatsFrame.op
@wire_case(snake) type NatsErrKind = enum { None, Url, Connect, Handshake, Closed, Io,   // NatsError.kind
    Timeout, Server, Protocol, Jetstream, NoMessages, NoResponders, Header };
@wire_case(snake) type Retention = enum { Limits, Interest, WorkQueue };   // StreamSpec.retention (Wire: workqueue -> "workqueue" via retention_api)
@wire_case(snake) type Storage = enum { File, Memory };                   // StreamSpec.storage
@wire_case(snake) type Discard = enum { Old, New };                        // StreamSpec.discard
@wire_case(snake) type DeliverPolicy = enum { All, Last, New, ByStartSequence, ByStartTime, LastPerSubject };   // ConsumerSpec.deliver
@wire_case(snake) type PulledKind = enum { None, Msg, NoMessages, Expired, Conflict, Gone, Heartbeat, Stale, Status };   // JsPulled.kind
unit B; unit KiB = 1024 B; unit MiB = 1024 KiB; type ByteCount = quantity Int in B;   // max_payload(1MiB), recv_chunk(64KiB), StreamSpec.max_bytes(0B), StreamInfo.bytes(0B)
type Port = Int { range: 1..=65535; };   // NatsClient.port (4222)

type NatsError  { kind: NatsErrKind; detail: String;    // closed enum (was String; 2026-12-21)
                  code: Int = 0; }                    // Jetstream: the API's err_code (2026-11-26)
type NatsMsg    { subject: String; sid: Int; reply: String; headers: String; data: Bytes; }
type NatsFrame  { op: FrameOp; subject; sid; reply; headers; data; text; }   // op: closed FrameOp enum
type StreamInfo { name: String; created: Time; messages: Int; bytes: ByteCount; first_seq: Int; last_seq: Int;   // (2026-11-26; Time/ByteCount 2026-12-21)
                  first_time: Time; last_time: Time; subjects: Int; deleted: Int; consumers: Int; }
type ConsumerInfo { name: String; stream: String; num_pending: Int; num_ack_pending: Int;  // (2026-11-26)
                    num_waiting: Int; num_redelivered: Int; delivered_consumer_seq: Int;
                    delivered_stream_seq: Int; ack_floor_consumer_seq: Int;
                    ack_floor_stream_seq: Int; last_active: Time; }
type StoredMsg  { subject: String; seq: Int; headers: String; data: Bytes; time: Time; }   // (2026-11-26; Time 2026-12-21)
fn with_header(block: String, name: String, value: String) -> String fallible(NatsError);   // NatsErrKind::Header (2026-11-26)
type PubAck     { stream: String; seq: Int; duplicate: Bool; }
type ConsumerSpec { durable: String; filter = ""; deliver: DeliverPolicy = DeliverPolicy::All;   // closed enum
                    start_seq: Int = 0; start_time: String = ""; ack_wait: Duration = 0s;
                    max_ack_pending: Int = 0;                        // 0: the server's default (2026-10-31)
                    max_deliver: Int = 0; }                          // 0: the server's default, unlimited (2026-11-26)
type StreamSpec { name: String; subjects: String;                    // comma-separated (2026-11-26)
                  retention: Retention = Retention::Limits; storage: Storage = Storage::File;   // closed enums
                  max_age: Duration = 0s; max_msgs = 0; max_bytes: ByteCount = 0B; max_msgs_per_subject = 0;   // 0: no limit
                  discard: Discard = Discard::Old; discard_new_per_subject = false;   // closed enum
                  duplicate_window: Duration = 0s; allow_msg_ttl = false; }  // 0s: the server's 2 min; Nats-TTL (nats-server 2.11)
type Delivery   = enum { AtLeastOnce, Latest };      // per binding (2026-10-31)
type Outbound   { subject: String; data: Bytes; latest: Bool = false;
                  ack: Bool = false; }                // an untyped message's acknowledgement (2026-10-31)
topic NatsOutbound { payload: Outbound; subject: "pond.nats.outbound"; }   // adapter -> conn queue
type Inbound    { subject: String; data: Bytes; reply: String; }   // as it arrived on the wire (2026-10-31)
topic NatsInbound { payload: Inbound; subject: "pond.nats.inbound"; }      // conn -> program, under `untyped`
fn nats_ack(reply: String) -> Outbound;               // NatsOutbound <- nats_ack(m.reply)
fn new_inbox() -> String;                             // _INBOX.<22 hex>
fn new_inbox_under(prefix: String) -> String;         // <prefix>.<22 hex> (2026-10-31)
type JsPulled   { kind: PulledKind; msg: NatsMsg; status: String; pending: Int = -1; }   // pending: batch left unfilled (408/409) (2026-11-26)
                // kind: closed PulledKind enum (Msg|NoMessages|Expired|Conflict|Gone|Heartbeat|Stale|Status)
type JsMeta     { stream: String; consumer: String; domain: String; delivered: Int;     // (2026-11-26)
                  stream_seq: Int; consumer_seq: Int; timestamp: Time; pending: Int; }
fn js_meta(reply: String) -> JsMeta fallible(NatsError);   // a $JS.ACK subject, either form (2026-11-26)
fn header_value(headers: String, name: String) -> String; // any case, "" absent (2026-11-26)

locus NatsClient {
    params { url = "nats://127.0.0.1:4222"; user = ""; name = "";
             credential: std::secret::Credential = std::secret::Credential { };   // ONLY credential surface (pass/token deleted 2026-12-21)
             echo = true; timeout: Duration = 5s;        // native Duration; nats:// or tls:// (INFO, then TLS upgrade)
             inbox_prefix = "_INBOX";                    // where a request's reply waits (2026-10-31)
             recv_chunk: ByteCount = 64KiB; port: Port = 4222;   // typed: recv_chunk (64KiB), port (1..=65535)
             max_payload: ByteCount = 1MiB;              // typed: max_payload
             tls_options: std::io::tls::Options = std::io::tls::Options { min_version: "1.2" }; }   // tls:// and tls_required (2026-12-06)
    fn open() -> Bool;                                     // dial (within timeout), INFO, CONNECT, PING/PONG; last_error on fail
    fn open_as(credential: std::secret::Credential) -> Bool;   // open, presenting this credential
    fn pub_msg(subject: String, reply: String, data: Bytes) -> () fallible(NatsError);
    fn pub_headers(subject: String, reply: String, headers: String, data: Bytes) -> () fallible(NatsError);   // HPUB; see msg_id_headers
    fn sub_to(subject: String, queue: String) -> Int fallible(NatsError);   // sid
    fn unsub(sid: Int) -> () fallible(NatsError);
    fn flush() -> () fallible(NatsError);                  // PING/PONG barrier
    fn read_msg(wait: Duration) -> Bool;                   // into self.last
    fn request(subject: String, data: Bytes, wait: Duration) -> NatsMsg fallible(NatsError);
    fn next_frame() -> Bool;                               // into self.framer.frame, PINGs answered
    fn close();
}

fn js_stream_create(c: NatsClient, name: String, subjects: String) -> () fallible(NatsError);
fn js_stream_delete(c: NatsClient, name: String) -> () fallible(NatsError);
fn js_stream_create_with(c: NatsClient, spec: StreamSpec) -> () fallible(NatsError);   // again unchanged: ok (2026-11-26)
fn js_stream_update(c: NatsClient, spec: StreamSpec) -> () fallible(NatsError);        // all of spec's settings (2026-11-26)
fn js_consumer_create(c: NatsClient, stream: String, spec: ConsumerSpec) -> () fallible(NatsError);
fn js_consumer_delete(c: NatsClient, stream: String, consumer: String) -> () fallible(NatsError);   // (2026-11-26)
fn js_publish(c: NatsClient, subject: String, data: Bytes) -> PubAck fallible(NatsError);
fn js_publish_id(c: NatsClient, subject: String, id: String, data: Bytes) -> PubAck fallible(NatsError);   // Nats-Msg-Id dedup (2026-09-24)
fn js_publish_headers(c: NatsClient, subject: String, headers: String, data: Bytes) -> PubAck fallible(NatsError);   // (2026-11-26)
fn js_stream_info(c: NatsClient, name: String) -> StreamInfo fallible(NatsError);                       // (2026-11-26)
fn js_consumer_info(c: NatsClient, stream: String, consumer: String) -> ConsumerInfo fallible(NatsError);   // (2026-11-26)
fn js_stream_msg_get(c: NatsClient, stream: String, seq: Int) -> StoredMsg fallible(NatsError);         // no_messages if absent (2026-11-26)
fn js_stream_msg_next(c: NatsClient, stream: String, subject: String, seq: Int) -> StoredMsg fallible(NatsError);   // next_by_subj (2026-11-26)
fn js_stream_msg_delete(c: NatsClient, stream: String, seq: Int) -> () fallible(NatsError);             // 10043 gone, 10057 past the end (2026-11-26)
fn js_next(c: NatsClient, stream: String, consumer: String, wait: Duration) -> NatsMsg fallible(NatsError);   // Duration (2026-12-21 cut)
fn js_ack(c: NatsClient, m: NatsMsg) -> () fallible(NatsError);
fn js_nak(c: NatsClient, m: NatsMsg, delay: Duration) -> () fallible(NatsError);   // again after delay, 0s at once (2026-11-26)
fn js_term(c: NatsClient, m: NatsMsg) -> () fallible(NatsError);                 // never again (2026-11-26)

locus JsPuller {                                          // one consumer pulled without holding the connection (2026-11-26)
    params { stream: String; consumer: String; }          // read: inbox, sid, pulling, left, received, refused
    fn open(c: NatsClient) -> () fallible(NatsError);     // SUB <c.inbox_prefix>.<hex>.*; fetch does it if not done
    fn fetch(c: NatsClient, batch: Int, expires: Duration, no_wait: Bool) -> () fallible(NatsError);   // publishes the pull, returns
    fn wants_pull() -> Bool;                              // no pull open, or one 2 s past its expiry
    fn owns(m: NatsMsg) -> Bool;                          // arrived on this puller's inbox
    fn take(m: NatsMsg) -> JsPulled;                      // what it is; the pull's bookkeeping updated
    fn close(c: NatsClient);
}

locus NatsAdapter {                                       // std::bus adapter: publishes NatsOutbound
    params { delivery: Delivery = Delivery::AtLeastOnce; }   // Latest: newest per subject, never audited
    fn send(subject: String, bytes: Bytes);
}

locus NatsPublisher {                                     // publish-only adapter: dial, PubAck, hang up per send (2026-10-31)
    params { url = ""; subject_prefix = ""; name = "hale-bus-publisher";   // url "": publishes nothing
             user = ""; credential: std::secret::Credential = std::secret::Credential { };   // ONLY credential surface (pass/token deleted 2026-12-21)
             timeout: Duration = 2s;                      // native Duration (2026-12-21 cut)
             tls_options: std::io::tls::Options = std::io::tls::Options { min_version: "1.2" }; }   // (2026-12-06)
    fn send(subject: String, bytes: Bytes);               // failures: a warn on std::log (logger `nats`), dropped
}

locus NatsConn {                                          // the program places it `pinned`
    params { url; user; credential: std::secret::Credential = std::secret::Credential { }; name; timeout: Duration = 5s;
             tls_options: std::io::tls::Options = std::io::tls::Options { min_version: "1.2" };   // (2026-12-06)
             subjects = "";  queue = "";                  // core inbound, comma-separated
             subject_prefix = "";                         // on every wire subject, off every inbound one
             untyped = "";                                // wire subjects under it go to NatsInbound (2026-10-31)
             inbox_prefix = "_INBOX";                     // the conn's own reply subjects (2026-10-31)
             jetstream = false;                           // outbound acked by PubAck, else PING barrier
             stream = ""; consumer: ConsumerSpec = ConsumerSpec { };   // JetStream inbound (durable pull)
             pull_batch = 64;                             // every timer below is a native Duration (2026-12-21 cut)
             ack_window: Duration = 10s; run_for: Duration = 0s; reconnect_max: Duration = 2s;
             latest_confirm: Duration = 2s;               // an unconfirmed latest-value write closes the conn (v0.9.1)
             latest_backoff_max: Duration = 30s; }        // then redial after 1 s, doubling to this; a confirmation resets it
    closure delivery { captures: sent, acked, last_error; epoch inline; }   // violated past ack_window (at-least-once only)
}

locus NatsFake {                                          // NatsConn's broker-less stand-in
    params { ack = true; ack_window: Duration = 10s; keep = 1000;   // a latest-value message is never audited
             untyped = ""; oldest_unacked: Duration = 0ns; }   // typed: oldest_unacked is native Duration (was oldest_unacked_ns Int)
    closure delivery { captures: sent, acked, last_error; epoch inline; }
    fn inject(subject: String, data: Bytes);              // as though the server sent it
    fn inject_reply(subject: String, reply: String, data: Bytes);   // as though pulled (2026-10-31)
    fn replay(from: String, to: String) -> Int;           // re-deliver what was sent on `from`
    fn count(subject: String) -> Int;
}

locus NatsFramer { fn feed(b: Bytes); fn next() -> Bool; fn clear(); }   // bytes in, frames out
```

## Tier 5 — AI agent orchestration

### `pond/agent/llm/` — alias `llm`

```hale
// strong-typing pass (hale 0.55.1): role, stop_reason and the failure
// vocabulary are closed @wire_case(snake) enums. Role / StopReason carry
// an `Other(String)` `json:",other"` arm so an unmodelled vendor value
// round-trips verbatim instead of failing the parse.
@wire_case(snake)
type Role = enum { System, User, Assistant, Tool, Other(String) `json:",other"` };
@wire_case(snake)
type StopReason = enum { EndTurn, MaxTokens, StopSequence, ToolUse,
                          Other(String) `json:",other"` };
@wire_case(snake)
type LlmErrKind = enum { BadUrl, Http, ParseFailed, MissingApiKey,
                          VendorError, Other(String) `json:",other"` };

type LlmMsg      { role: Role = Role::User; content: String; }
type LlmRequest  { model: String; system: String;
                   messages: bounded[LlmMsg; 128];   // 2026-07-02: was
                   max_tokens: Int; temperature: Float; }  // tab-separated
type LlmResponse { text: String; stop_reason: StopReason = StopReason::Other("");
                   input_tokens: Int; output_tokens: Int; }
type LlmError    { kind: LlmErrKind; status: Int; detail: String; }

@sealed locus AnthropicClient {
    params { base_url: String = "https://api.anthropic.com";
             default_model: String = "claude-opus-4-7";
             max_body: ByteCount = 16MiB;               // (2026-12-21 cut)
             credential: std::secret::Credential = std::secret::Credential { };   // ONLY credential surface (api_key deleted 2026-12-21)
             tls_options: std::io::tls::Options = std::io::tls::Options { min_version: "1.2" }; }   // (2026-12-06)
    fn complete(req: LlmRequest) -> LlmResponse fallible(LlmError);
    fn stream(req: LlmRequest) -> ();    // emits Chunk topic
    bus { publish LlmChunk; publish LlmDone; }
}

@sealed locus OpenAiClient {
    params { base_url: String = "https://api.openai.com";
             default_model: String = "gpt-4o";
             max_body: ByteCount = 16MiB;               // (2026-12-21 cut)
             credential: std::secret::Credential = std::secret::Credential { };   // ONLY credential surface (api_key deleted 2026-12-21)
             tls_options: std::io::tls::Options = std::io::tls::Options { min_version: "1.2" }; }   // (2026-12-06)
    fn complete(req: LlmRequest) -> LlmResponse fallible(LlmError);
    fn stream(req: LlmRequest) -> ();
    bus { publish LlmChunk; publish LlmDone; }
}

type LlmChunkMsg { payload: String; }          // per-topic wrapper types (2026-05-18 sweep)
type LlmDoneMsg  { payload: LlmResponse; }
topic LlmChunk { payload: LlmChunkMsg; subject: "agent.llm.chunk"; }
topic LlmDone  { payload: LlmDoneMsg;  subject: "agent.llm.done";  }
// Both topics have TWO publisher files, so the clients publish via
// the literal-subject idiom ("agent.llm.chunk" of type LlmChunkMsg);
// the wire subjects are a compatibility contract — do not rename.
```

### `pond/agent/tools/` — alias `tools`

```hale
type ToolSpec  { name: String; description: String; input_schema: String; }
type ToolCall  { name: String; args_json: String; call_id: String; }
type ToolResult { call_id: String; content: String; is_error: Bool; }
// strong-typing pass (hale 0.55.1): closed failure vocabulary.
@wire_case(snake)
type ToolErrKind = enum { UnknownTool, EmptyName, RegistryFull,
                           Other(String) `json:",other"` };
type ToolError  { kind: ToolErrKind = ToolErrKind::UnknownTool; detail: String; }

interface Tool {
    fn spec() -> ToolSpec;
    fn invoke(call: ToolCall) -> ToolResult;
}

locus Registry {
    params { }
    fn register(t: Tool) -> ();
    fn dispatch(call: ToolCall) -> ToolResult fallible(ToolError);
    fn list() -> String;                  // JSON array of specs
}
```

### `pond/agent/conversation/` — alias `conv`

```hale
// strong-typing pass (hale 0.55.1): role is a closed @wire_case(snake) enum
// (Other(String) keeps an unmodelled role verbatim) and max_messages is the
// bounded MaxMessages Int range.
@wire_case(snake)
type Role = enum { System, User, Assistant, Tool, Other(String) `json:",other"` };
type MaxMessages = Int { range: 1..=10000; };

type Message { role: Role = Role::User; content: String; ts: Time; }

locus Conversation {                      // bounded chat history
    params { system_prompt: String = ""; max_messages: MaxMessages = 100; }
    fn append(m: Message) -> ();          // FIFO-evicts at the cap
    fn history_count() -> Int;            // 2026-07-02: replaces the
    fn history_at(i: Int) -> Message;     //  tab-separated history()
    bus { publish ConversationUpdated; }  //  ("" role past the end)
}

topic ConversationUpdated { payload: Message; }
```

### `pond/agent/sandbox/` — alias `sandbox`

```hale
// strong-typing pass (hale 0.55.1): closed error vocabulary is a @wire_case
// enum, and the memory cap is a typed ByteCount, not a bare _mb Int.
unit B; unit KiB = 1024 B; unit MiB = 1048576 B;
type ByteCount = quantity Int in B;

type SandboxResult { exit_code: Int; stdout: String; stderr: String; }
@wire_case(snake)
type SandboxErrKind = enum { None, Timeout, Oom, SpawnFailed, Io, Unsupported };
type SandboxError { kind: SandboxErrKind; detail: String; }

locus Sandbox {
    params { runtime: String = "python3"; timeout: Duration = 30s;   // native Duration (2026-12-21 cut; was timeout_ms: Int)
             memory_limit: ByteCount = 512MiB; }                     // 0.55.1: was memory_limit_mb: Int
    fn run_code(code: String) -> SandboxResult fallible(SandboxError);
    fn run_file(path: String) -> SandboxResult fallible(SandboxError);
}
```

### `pond/agent/embeddings/` — alias `emb`

```hale
type Embedding { id: String; vector: Matrix; metadata: String; }
type SearchHit { id: String; score: Float; metadata: String; }
@wire_case(snake)
type EmbErrKind = enum { None, DimMismatch, BadK, ZeroMagnitude, NotFound };
type EmbError { kind: EmbErrKind; }      // 0.55.1: closed enum, was String

@form(vec)
locus Store {                            // vector store
    params { dim: Int; }
    capacity { heap items of Embedding; }
    fn add(e: Embedding) -> () fallible(EmbError);
    fn search(query: Matrix, k: Int) -> Rows fallible(EmbError);  // top-k
    fn remove(id: String) -> () fallible(EmbError);
    fn count() -> Int;
}
```

### `pond/ml/neural/` — alias `nn`

```hale
// strong-typing pass (hale 0.55.1): activation is a closed @wire_case enum,
// the error vocabulary too, and batch_size a bounded Int range.
@wire_case(snake)
type Activation = enum { Linear, Relu, Sigmoid, Tanh };   // Layer.activation
type BatchSize = Int { range: 1..=10000; };               // Trainer.batch_size

type Layer { name: String; weights: Matrix; biases: Matrix;
             activation: Activation; }
type TrainStep { loss: Float; epoch_idx: Int; step: Int; }
@wire_case(snake)
type NnErrKind = enum { None, ShapeMismatch, UnknownActivation, EmptyModel,
                        DecodeFailed, SnapshotDecodeFailed };
type NnError { kind: NnErrKind; detail: String; }

locus Model {
    params { name: String; }
    fn add_dense(input_dim: Int, output_dim: Int, activation: Activation) -> ();
}

// forward is a FREE FN since 2026-06-12 — m90 rejects
// locus-returning methods (Matrix is a locus):
fn forward(model: Model, x: Matrix) -> Matrix fallible(NnError);

locus Trainer {
    params { lr: Float = 0.01; batch_size: BatchSize = 32; }
    fn fit(model: Model, xs: Matrix, ys: Matrix, epochs: Int) -> () fallible(NnError);
    bus { publish TrainStepEvent; }
}

topic TrainStepEvent { payload: TrainStep; subject: "nn.TrainStep"; }
```

---

## Tier 8 — DevX

### `pond/tui/` — alias `tui`

Elm-shaped full-screen TUI runtime. Self-contained seed BY CHOICE
(2026-06-12: G34 is closed, the `pond/term` import was evaluated
and declined — hot-path + consumer-vendoring cost beat ~25 lines
of frozen ANSI fragments; FRICTION.log § pond/tui. Both libs sit
on the `std::term` primitives — no FFI glue since hale #108–#110). Colors use the pond/term Int encoding; `attrs` is a
bitmask (1 bold, 2 dim, 4 italic, 8 underline, 16 reverse,
32 strike). Coordinates: `Screen` is 0-based (x, y); mouse
events are 1-based terminal cells.

```hale
// events — closed sets are @wire_case(snake) enums, not Strings:
//   EventKind { None, Key, Mouse, Resize, Paste, Tick, Eof, Move, Quit }
//   MouseBtn  { None, Left, Middle, Right, ScrollUp, ScrollDown, Release, Move }
//   (EventKind::parse(s) / EventKind::name(v); same on MouseBtn)
type Event {
    kind: EventKind = EventKind::None;
    key: String; ch: Int; text: String;
    ctrl: Bool; alt: Bool; shift: Bool;
    btn: MouseBtn = MouseBtn::None;       // mouse
    x: Int; y: Int;
    w: Int; h: Int;                       // resize
}
fn next_event(timeout: Duration) -> Event;   // native Duration (2026-12-21 cut; was timeout_ms: Int)

// screen — cell grid + diff renderer
locus Screen {
    params { w: Int; h: Int; }            // + internal grids/frame builder
    fn resize(w: Int, h: Int) -> ();
    fn clear() -> ();
    fn set_cell(x: Int, y: Int, ch: Int, fg: Int, bg: Int, attrs: Int) -> ();
    fn put(x: Int, y: Int, s: String, fg: Int, bg: Int, attrs: Int) -> ();
    fn print(x: Int, y: Int, s: String) -> ();
    fn fill(x: Int, y: Int, w: Int, h: Int, bg: Int) -> ();
    fn set_cursor(x: Int, y: Int) -> ();
    fn hide_cursor() -> ();
    fn flush() -> ();                     // diff + one write(2), DEC 2026 wrapped
}
fn rgb(r: Int, g: Int, b: Int) -> Int;
fn char_width(cp: Int) -> Int;            // 0 / 1 / 2 (generated full-Unicode
                                          // table — width.hl, wcwidth-compatible)
fn str_width(s: String) -> Int;

// program — the runtime loop
interface App {
    fn init(s: Screen);
    fn update(e: Event, s: Screen) -> Bool;   // true = quit
    fn view(s: Screen);
}
type Fps = Int { range: 1..=240; };      // Program.fps (frame budget = 1000ms / fps)
locus Program {
    params { app: App;                    // required
             fps: Fps = 30; mouse: Bool = false;
             use_alt_screen: Bool = true;
             max_frames: Int = -1; }      // >= 0 bounds the run
}

// widgets
type Percent = Int { range: 0..=100; };  // ProgressBar.pct (set() clamps into range)
locus Spinner     { fn tick() -> (); fn draw(s: Screen, x: Int, y: Int, fg: Int) -> (); }
locus ProgressBar { params { pct: Percent = 0; }
                    fn set(p: Int) / add(d: Int) -> (); fn done() -> Bool;
                    fn draw(s: Screen, x: Int, y: Int, w: Int, fg: Int) -> (); }
locus List        { params { items: String = ""; selected: Int = 0; offset: Int = 0; }
                    fn handle(e: Event) -> ();
                    fn draw(s: Screen, x: Int, y: Int, w: Int, h: Int) -> ();
                    fn count() -> Int; fn selected_item() -> String; }
locus TextInput   { params { value: String = ""; placeholder: String = ""; focus: Bool = true; }
                    fn handle(e: Event) -> ();
                    fn draw(s: Screen, x: Int, y: Int, w: Int) -> ();
                    fn set_value(v: String) -> ();   // owner-side mutators —
                    fn set_focus(b: Bool) -> (); }   // borrowed-field writes aren't a surface
fn line_count(s: String) -> Int;          // newline-separated collection helpers
fn line_at(s: String, idx: Int) -> String;
```

Frame-loop contract: per frame Program delivers at most one
input event, a `resize` if the terminal changed (size polled,
no SIGWINCH), then exactly one `tick`; any `update` returning
true (or stdin EOF) quits; then `view` + `flush`. After the
loop, one final `quit` event is delivered on every quit path —
the app teardown hook (the app locus's own dissolve() does NOT
fire: interface-typed fields sit outside the F.29 cascade; see
FRICTION.log `interface-field-skips-dissolve-cascade`). Raw mode
disables ISIG — Ctrl-C arrives as `key char ch=99 ctrl`. When
stdin/stdout isn't a tty, raw mode + alt screen are skipped but
frames still render — with `max_frames` that makes demos
agent-runnable in a pipe.

---

## Cross-cutting conventions

- **Bytes vs String**: prefer `Bytes` for binary I/O (HTTP bodies,
  TCP framing, JSON wire), `String` for human-readable text and
  for stdlib paths.
- **Rows / Matrix as collection-returns**: per stdlib precedent
  (`list_dir_count` + `list_dir_at`), avoid invented parametric
  collections. Use the index-API pair or a `Matrix` of values.
- **Error payload types are per-lib**: each lib declares its own
  `LibError` shape; cross-lib `or` chains compose normally because
  every payload sits in its own scope.
- **Bus subjects via topic decls** (not literal strings) when the
  topic is internal to one lib; literal-string subjects only for
  wildcard subscriptions or runtime-computed paths.
- **No `panic` / `assert`** — every failure routes through
  `fallible(E)` (value channel) or closure violation (structural
  channel). Bridging value→structural uses the
  `closure NAME { captures: ...; epoch inline; } / violate NAME;`
  pattern from `spec/styleguide.md § 7. Error-check fn`.
