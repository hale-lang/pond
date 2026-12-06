# pond/http/client — HTTP/1.1 client with pooling and retry

> **Requires hale 0.39.1-nightly.20261206 (`nightly-2026-12-06`) or later** for `tls_options`
> (`std::io::tls::Options`, hale RFC #2298 P2; 2026-12-06).

> **Promoted**: this client was promoted into the hale stdlib as
> `std::http` (client + router, 2026-07-17) — new code should use
> `std::http::get` / `std::http::Client` directly, and this copy
> should track the stdlib, not fork from it. (The chunked
> transfer-decoding fix of 2026-07-20 is mirrored in both.)
>
> **Maintained, not frozen** (2026-08-11). "Track the stdlib" governs
> *behaviour*: no local feature work, and a stdlib fix gets mirrored
> here. It does not bar local hygiene — annotations, comments and
> triage — which the vendored copy needs to satisfy the same gates as
> every other lib. Behavioural divergence from `std::http` is still a
> bug in this copy.

HTTP/1.1 client built on `std::io::tcp::*` plus
`std::io::tls::*`. Exposes `get` / `post` / `request` free fns
for one-shot calls, plus a `Client` locus with a connection-
pool slot set and retry-with-backoff for callers that want a
stable per-host handle. Every entry point — the free fns AND
the `Client` methods — returns `Response fallible(HttpError)`
per the contract (the pre-v0.8.1 `last_error_*()` accessor
workaround was retired 2026-06-08; the as-built surface equals
CONTRACTS.md).

Both `http://` and `https://` URLs work — the scheme picks
between plain TCP and TLS at connect time, and the
internal `__HttpConn` wrapper dispatches `send_bytes` /
`recv_bytes` to the right substrate. Hostnames resolve via
getaddrinfo (`std::io::tcp::connect`, upstream C6).

**TLS options.** `Client.tls_options: std::io::tls::Options` is what an
https request is made with (`std::io::tls::connect_with`), pooled or
not: `groups` (OpenSSL group names; by default `X25519MLKEM768:X25519:P-256`,
the hybrid post-quantum exchange first where the linked OpenSSL has it,
3.5 or later, and dropped where it does not), `min_version` (`"1.2"`
here, as before), `ca_file` (a PEM CA to verify the server against
instead of the system store), `client_cert` / `client_key` and `alpn`. The free fns use `default_tls()`, the same defaults. This client
speaks HTTP/1.1 only: an `alpn` that offers `h2` lets a server choose a
protocol it cannot speak, so leave `alpn` empty or name `http/1.1`. (The
option is a deliberate addition `std::http` lacks: `FRICTION.log §
pond/http/client`.)

Suggested import alias: `http`.

```hale
import "vendor/pond/http/client" as http;

let r = http::get("https://example.com/") or raise;
println("status=", r.status, " body=", std::str::from_bytes(r.body));
```

See [`examples/get-demo/`](./examples/get-demo/) for a runnable
end-to-end demo.
