# pond/sessions — HMAC-signed cookie sessions

Suggested import alias: **`sess`**

```hale
import "vendor/pond/sessions" as sess;
```

Stateless, signed, cookie-based sessions. The server holds one sealed
`std::secret::Signer`; every cookie is
`session=<base64(payload)>.<base64(hmac)>`, verified per-request via
HMAC-SHA256 inside the sealed signer. No server-side session table,
no Redis, no sticky load balancing — the cookie *is* the state.

The HMAC key is never a raw `Bytes` field: the signer names a source
(`key_file:` / `env_var:`), never the key bytes. No dependency on
`pond/crypto` — the stdlib `std::secret` signer owns the HMAC.

## Surface

```hale
type Session       { id, data }                   // pure data
@wire_case(snake)
type SessionErrKind = enum { None, Missing, Malformed, Tampered, Expired };
type SessionError  { kind: SessionErrKind }       // fallible payload

@sealed locus SessionStore {
    params {
        signer: std::secret::Signer = std::secret::Signer { };
        ttl: Duration = 24h;
    }
    fn read(cookie_header: String) -> Session fallible(SessionError)
    fn write(s)            -> String      // Set-Cookie value
    fn invalidate(id)      -> String      // clearing Set-Cookie value
}

// Public free-fn surface.
fn sign_payload(signer: std::secret::Signer, s: Session, now: Time, ttl: Duration) -> String;
fn get_value(s, key)         -> String;                // "" if absent
fn set_value(s, key, val)    -> Session;               // pure
fn now_seconds()             -> Int;                   // wall-clock seconds
fn encode_cookie_value(payload, mac)   -> String;
fn extract_session_cookie(cookie_header) -> String;

// Fallible free fns — canonical verify surface; consumers
// address the failure with `or` directly.
fn verify_cookie(signer: std::secret::Signer, cookie_header: String, now: Time)
    -> Session fallible(SessionError);
```

`SessionStore` is `@sealed`: its params (`signer`, `ttl`) are read only
from inside its own methods. A default `Signer { }` is fail-closed —
`read` fails `SessionErrKind::Tampered` rather than verifying under an
empty key.

## Sealed signer (zero-reveal HMAC)

`sign_payload` / `verify_cookie` take a `std::secret::Signer` — the
name of a source (`key_file:`, `env_var:`), never the key bytes.
`sign_payload` calls `signer.sign(payload)`; `verify_cookie` calls
`signer.verify(payload, mac)`. The HMAC key never leaves the sealed
signer.

```hale
let signer = std::secret::Signer { key_file: "/etc/app/session.key" };
let store = sess::SessionStore {
    signer: signer,
    ttl: 1h,
};
```

`Session.data` is a tab-separated `k1=v1\tk2=v2\t...` packed
block. Use `get_value` / `set_value` rather than touching the
field directly — the codec is the same family as
`pond/router::RouteParams.path_kv` and `pond/metrics::Labels.kv`
(see FRICTION.log `duplicate-suspected`).

## Quick start with `std::http::Server`

```hale
import "vendor/pond/sessions" as sess;

locus Routes {
    params {
        // One SessionStore shared across every request. The signer
        // is loaded once at boot (in main).
        sessions: sess::SessionStore;
    }
    fn handle(req: std::http::Request) -> std::http::Response {
        let cookie = std::http::header(req, "Cookie");
        // read is fallible(SessionError); substitute an empty
        // Session on any verify failure and branch on id == "".
        let s = self.sessions.read(cookie)
            or sess::Session { id: "", data: "" };

        if s.id != "" {
            // Authenticated.
            let who = sess::get_value(s, "user");
            return std::http::Response {
                status: 200,
                body:   "hello " + who
            };
        }

        // Issue a new session for the first-time visitor.
        let fresh = sess::set_value(
            sess::Session { id: "u-1", data: "" },
            "user", "alice"
        );
        let set_cookie = self.sessions.write(fresh);

        // `std::http::Response.headers` (C11, hale `965d828`)
        // ships the CRLF-joined header block — Set-Cookie attaches
        // there instead of the body. The wire shape is the canonical
        // one; nothing pond-specific in the response layout.
        return std::http::Response {
            status:  200,
            headers: "Set-Cookie: " + set_cookie,
            body:    "welcome"
        };
    }
}

fn main() {
    // The signer names a key file; production deploys would route
    // through a KMS instead.
    std::http::Server {
        port:    8080,
        handler: Routes {
            sessions: sess::SessionStore {
                signer: std::secret::Signer { env_var: "SESSION_KEY_FILE" },
                ttl:    1h
            }
        }
    };
}
```

## Wire format

```
session=<base64(payload)>.<base64(hmac)>
```

`payload` is UTF-8 bytes of `<id>\t<expires_at>\t<data>`. `hmac`
is HMAC-SHA256(secret, payload). Both halves are base64-encoded
with `std::text::base64::encode`. Verification recomputes the
HMAC inside the sealed signer (`signer.verify(payload, mac)`),
then checks the expiry stamp against `std::time::unix(now)`.

## Error shape

`SessionError.kind` is a `SessionErrKind` enum value (wire names
snake_case — round-trip a logged tag with `sess::SessionErrKind::parse(s)`
/ `sess::SessionErrKind::name(v)`):

- `SessionErrKind::Missing`   — no `session=` cookie in the request's `Cookie:` header.
- `SessionErrKind::Malformed` — present but not `<b64>.<b64>`, or empty after decode.
- `SessionErrKind::Tampered`  — HMAC mismatch (signer.verify failed), or an unset signer.
- `SessionErrKind::Expired`   — payload's TTL deadline is in the past.

Both the free fn `verify_cookie` and the `SessionStore.read`
method return these via `fallible(SessionError)` (the read
migration landed 2026-06-08; the pre-v0.8.1 `last_error`
workaround is gone).

## Contract deviations

- None on the fallibility surface — `SessionStore.read` carries
  `-> Session fallible(SessionError)` per the contract. The
  companion free fn `verify_cookie(signer, header, now)` stays
  available for callers that prefer not to instantiate the
  locus.

- Session expiry uses wall-clock `std::time::current()` (so cookies
  survive a process restart); `now_seconds()` remains as the
  wall-clock int helper.

## Building

```
$ hale build \
    pond/sessions/
```
