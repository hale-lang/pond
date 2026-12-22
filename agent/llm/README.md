# pond/agent/llm — Anthropic + OpenAI HTTP clients with SSE streaming

> **Requires hale v0.40.0 or later** for `tls_options`
> (`std::io::tls::Options`, hale RFC #2298 P2; 2026-12-06).

Suggested import alias: **`llm`**

```hale
import "vendor/pond/agent/llm" as llm;
```

## Status (2026-12-21 — hale 0.55 breaking cut)

The library builds clean, `hale verify ./agent/llm` reports 0 findings,
and the public surface matches `pond/CONTRACTS.md § pond/agent/llm/`.

The 0.55 cut made the clients **sealed** and removed the bare key
String:

- `api_key: String` is **gone** from `AnthropicClient` and
  `OpenAiClient`. The only key input is
  `credential: std::secret::Credential = std::secret::Credential { }`
  — the key is never read into a String in this lib.
- Both clients are `@sealed locus`: their `params` are readable only
  from inside their own methods, so callers construct a client and
  call `complete()` / `stream()` — they do not read `client.credential`
  back out.
- The duplicated non-secret free-fn paths are **deleted**:
  `anthropic_complete`, `anthropic_complete_with`,
  `__anthropic_complete`, `__anthropic_fetch_sse`, `openai_complete`,
  `openai_complete_with`, `__openai_complete`, `__openai_fetch_sse`
  (and the old `__anthropic_build_http` / `__openai_build_http`
  whole-wire builders and `__stream_send`). ONE sealed path per vendor
  remains: `__anthropic_complete` / `__anthropic_fetch_sse` and
  `__openai_complete` / `__openai_fetch_sse`, each taking the revealed
  key as `@secret api_key: String` and putting it on the wire in the
  one statement that sends it.
- An unset credential is reported as
  `LlmError { kind: LlmErrKind::MissingApiKey }` before any dial — what the
  example binary prints with no `ANTHROPIC_API_KEY` in the env.
- `max_body` is a `ByteCount` (types.hl: `unit B`, `unit KiB = 1024 B`,
  `unit MiB = 1048576 B`, `type ByteCount = quantity Int in B`),
  default `16MiB` (= 16777216 B), passed as `max_body / 1B` at the raw
  socket recv boundary.

Earlier history, kept for reference: 2026-06-08 `complete()` became a
`fallible(LlmError)` member fn directly (v0.8.1 two-channel narrowing);
the `last_error_*` accessor triple is gone. 2026-06-12: `wire_topics.hl`
renamed to its natural `topics.hl` — upstream WS3.3 made cross-file
type/topic resolution order-free, retiring the sort-order naming trick
(FRICTION.log § codegen-file-order, CLOSED).

### TLS — `api.anthropic.com` over HTTPS now dials directly

`base_url` accepts both `http://` and `https://` schemes; the
URL parser routes the right scheme into the right substrate
(`std::io::tls::connect_with` for `https`, `std::io::tcp::connect`
for `http`). No config flag — just point at the real endpoint:

```hale
let client = llm::AnthropicClient {
    credential: std::secret::Credential { env_var: "ANTHROPIC_API_KEY" },
    base_url: "https://api.anthropic.com"    // default — TLS by scheme
};
```

The TLS handshake uses SNI + system trust store (TLS 1.2+,
`SSL_VERIFY_PEER`). `tls_options: std::io::tls::Options` on
`AnthropicClient` and `OpenAiClient` sets it: `groups` (OpenSSL group
names; by default `X25519MLKEM768:X25519:P-256`,
the hybrid post-quantum exchange first where the linked OpenSSL has it,
3.5 or later, and dropped where it does not), `min_version` (`"1.2"`
here, as before), `ca_file` (a PEM CA to verify the server against
instead of the system store), `client_cert` / `client_key` and `alpn`. Build-time link drags in `-lssl -lcrypto`
automatically — no extra steps. Local HTTP-only endpoints
(LM Studio, llama.cpp, Ollama) still work as before; point
`base_url` at `http://localhost:1234` to dial plaintext.

### Sealed credentials — the only key path

`AnthropicClient` and `OpenAiClient` each take a
`credential: std::secret::Credential` param (default
`std::secret::Credential { }`, which is not ready). The credential
names a source — `vault: "name"` or `env_var: "NAME"` — never the key
bytes. When `credential.ready()`, the key is revealed inside the
locus's own method and handed straight into the one statement that
sends the wire (`x-api-key: …` for Anthropic, `Authorization: Bearer
…` for OpenAI); `__stream_send_secret(s, @secret wire: String)` is the
compiler-verified wire sink on both the TCP and TLS branches. A
not-ready credential fails `complete()` with `missing_api_key` and
makes `stream()` publish the sentinel `LlmDone` — the revealed text is
never branched on.

### Eager-buffering on the streaming path

The streaming surface (`AnthropicClient.stream` /
`OpenAiClient.stream`) drains the entire HTTP response off the
socket *before* walking the SSE frames and firing per-chunk
`LlmChunk` topics. A true low-latency client would feed each
`recv_bytes` chunk into the buffer and publish chunks as they
arrive; the v1 shape sacrifices that for a simpler control
flow (one round-trip drain, then one pass over the body).

For short prompts the difference is invisible. For long
generations the user sees nothing until the whole response is
in memory, then receives every chunk in a burst. Logged as a
follow-up in `FRICTION.log`.

## Public surface

Per CONTRACTS.md (`pond/CONTRACTS.md § pond/agent/llm/`):

```hale
unit B; unit KiB = 1024 B; unit MiB = 1048576 B;          // 0.55 cut
type ByteCount = quantity Int in B;                       // max_body's type

// 0.55.1 strong-typing pass: the closed sets are @wire_case(snake)
// enums (auto `parse`/`name`/`variants`/`index`), not Strings.
@wire_case(snake)
type Role       = enum { System, User, Assistant, Tool,
                         Other(String) `json:",other"` };
@wire_case(snake)
type StopReason = enum { EndTurn, MaxTokens, StopSequence, ToolUse,
                         Other(String) `json:",other"` };
@wire_case(snake)
type LlmErrKind = enum { BadUrl, Http, ParseFailed, MissingApiKey,
                         VendorError, Other(String) `json:",other"` };

type LlmMsg      { role: Role; content: String; }
type LlmRequest  { model: String; system: String;
                   messages: bounded[LlmMsg; 128];
                   max_tokens: Int; temperature: Float; }
type LlmResponse { text: String; stop_reason: StopReason;
                   input_tokens: Int; output_tokens: Int; }
type LlmError    { kind: LlmErrKind; status: Int; detail: String; }

@sealed locus AnthropicClient {
    params { base_url: String = "https://api.anthropic.com";
             default_model: String = "claude-opus-4-7";
             max_body: ByteCount = 16MiB;
             tls_options: std::io::tls::Options = std::io::tls::Options { min_version: "1.2" };
             credential: std::secret::Credential = std::secret::Credential { }; }
    fn complete(req: LlmRequest) -> LlmResponse fallible(LlmError);
    fn stream(req: LlmRequest);
    bus { publish "agent.llm.chunk" of type LlmChunkMsg;
          publish "agent.llm.done"  of type LlmDoneMsg; }
}

@sealed locus OpenAiClient {
    params { base_url: String = "https://api.openai.com";
             default_model: String = "gpt-4o";
             max_body: ByteCount = 16MiB;
             tls_options: std::io::tls::Options = std::io::tls::Options { min_version: "1.2" };
             credential: std::secret::Credential = std::secret::Credential { }; }
    fn complete(req: LlmRequest) -> LlmResponse fallible(LlmError);
    fn stream(req: LlmRequest);
    bus { publish "agent.llm.chunk" of type LlmChunkMsg;
          publish "agent.llm.done"  of type LlmDoneMsg; }
}

// topics.hl — wrapper payload types + subscriber-facing topics
type LlmChunkMsg { payload: String;      }
type LlmDoneMsg  { payload: LlmResponse; }
topic LlmChunk { payload: LlmChunkMsg; subject: "agent.llm.chunk"; }
topic LlmDone  { payload: LlmDoneMsg;  subject: "agent.llm.done";  }

// sse.hl — the SSE frame buffer, the public frame walker, and the
// per-vendor delta / stop-reason extractors
type SseBuffer { buf: String; done: Bool; }               // field names as declared
fn feed_chunk(buf: SseBuffer, chunk: Bytes) -> SseBuffer;
fn next_data_line(buf: SseBuffer) -> __NextResult;
fn extract_anthropic_delta(json_payload: String) -> String;
fn extract_openai_delta(json_payload: String) -> String;
fn extract_anthropic_stop_reason(json_payload: String) -> String;  // wire tag
fn extract_openai_stop_reason(json_payload: String) -> String;      // wire tag
// Both fold onto the typed enum before it reaches an LlmResponse:
fn __stop_reason(raw: String) -> StopReason;

// wire.hl — the vendor body builders + response/error parsers
fn __build_anthropic_body(req: LlmRequest, streaming: Bool) -> String;
fn __build_openai_body(req: LlmRequest, streaming: Bool) -> String;
fn __parse_anthropic_response(body: String) -> LlmResponse;
fn __parse_openai_response(body: String) -> LlmResponse;
fn __extract_error_detail(body: String) -> String;

// a client's tls_options when none is given: hale's groups, TLS 1.2 at least
fn llm_default_tls() -> std::io::tls::Options;
```

The two client kernels (`__anthropic_complete`,
`__anthropic_fetch_sse`, `__openai_complete`, `__openai_fetch_sse`)
are internal: they take the revealed key as `@secret api_key: String`
and a `ByteCount` `max_body`, so they are not a second public door
around the credential.

### Wire subjects — compatibility contract

The wire subjects `"agent.llm.chunk"` and `"agent.llm.done"`
are a cross-seed compatibility contract: `pond/agent/
conversation` (and any other subscriber) wires against them.
They must stay byte-identical to the `subject:` fields of the
`topic LlmChunk` / `topic LlmDone` decls in `topics.hl` — do
not rename them.

Publish side: both client files (`anthropic.hl` + `openai.hl`)
publish the same chunk/done channels, so the publish sites use
the **literal-subject** form (`publish "agent.llm.chunk" of
type LlmChunkMsg;` / `"agent.llm.chunk" <- LlmChunkMsg { ... };`)
— the standing idiom for topics with two or more publisher
files. Since upstream WS3.3 (2026-06-11) the plain `topic T`
ident form also resolves across sibling files (the old
file-locality behavior was a `hale run` import bug), so this is
an idiom choice now, not a workaround — see FRICTION.log
§ bus-literal-subjects. The bus requires a user-defined type at
every publish site, so each topic wraps its payload in a thin
`*Msg` struct.

Subscribers wire up by topic ident (no `of type T` — the
topic carries the payload type):

```hale
locus Listener {
    bus {
        subscribe llm::LlmChunk as on_chunk;
        subscribe llm::LlmDone  as on_done;
    }
    fn on_chunk(c: llm::LlmChunkMsg) {
        print(c.payload);
    }
    fn on_done(d: llm::LlmDoneMsg) {
        println("[stop=", StopReason::name(d.payload.stop_reason), "]");
    }
}
```

## Example usage

```hale
import "vendor/pond/agent/llm" as llm;

locus Talker {
    run() {
        let client = llm::AnthropicClient {
            credential: std::secret::Credential { env_var: "ANTHROPIC_API_KEY" },
            base_url:   "http://localhost:1234"    // proxy
        };
        let req = llm::LlmRequest {
            model:       "claude-opus-4-7",
            system:      "You are terse.",
            max_tokens:  64,
            temperature: 0.7
        };
        req.messages.push(llm::LlmMsg {
            role: "user", content: "Say hello in 3 words."
        }) or raise;
        // `run()` is a lifecycle method (non-fallible), so the
        // fallible complete() is dispositioned with `or` — here a
        // substitute; see examples/echo-completion for the
        // `or self.__on_err(err)` error-sink shape that keeps the
        // LlmError diagnosis.
        let resp = client.complete(req) or llm::LlmResponse { };
        println(resp.text);
    }
}

fn main() { Talker { }; }
```

`messages` is a bounded list of `LlmMsg` (2026-07-02 — it was a
tab-separated `"role\tcontent\t..."` string before, the same
convention `pond/router`'s `RouteParams.path_kv` and
`pond/agent/conversation` used for the lack of a parametric list).

## Files

| File              | Contents                                      |
|-------------------|-----------------------------------------------|
| `types.hl`        | `ByteCount` + `B`/`KiB`/`MiB` units, `LlmMsg`, `LlmRequest`, `LlmResponse`, `LlmError` |
| `sse.hl`          | SSE frame buffer + per-vendor delta extractors |
| `wire.hl`         | JSON body builders + response parsers          |
| `anthropic.hl`    | `@sealed locus AnthropicClient` + the one sealed kernel |
| `openai.hl`       | `@sealed locus OpenAiClient` + the one sealed kernel     |
| `topics.hl`       | `LlmChunk` / `LlmDone` topic decls + `LlmChunkMsg` / `LlmDoneMsg` payload wrappers (was `wire_topics.hl` until 2026-06-12) |

## Demo

```bash
$ hale build \
      pond/agent/llm/examples/echo-completion/
$ ./examples/echo-completion/echo-completion
echo-completion: dialing http://localhost:1234
echo-completion: model    claude-opus-4-7
echo-completion: prompt   Say hello in 3 words.
echo-completion: error kind   = missing_api_key
echo-completion: error status = 0
echo-completion: error detail = AnthropicClient: credential is not ready
echo-completion: (see README for the local-proxy / HTTPS workaround)
```

With no `ANTHROPIC_API_KEY` in the env the demo's credential is not
ready and the run reports `missing_api_key` and exits — exactly as
documented. Export the key (or run against a proxy with the credential
sourced) and it dials.

Override via env vars:

- `ANTHROPIC_API_KEY` — the `x-api-key` value, read through the sealed
  `std::secret::Credential { env_var: "ANTHROPIC_API_KEY" }` the
  example declares (never a `String` param).
- `PROXY_BASE_URL` — overrides `http://localhost:1234`.
- `LLM_MODEL` — overrides the default model.

## Verification

```bash
$ hale fmt --check ./agent/llm   # clean
$ hale verify ./agent/llm        # verified: 6 file(s), 0 findings
$ hale test ./agent/llm          # 2 passed, 0 failed
$ hale build \
      pond/agent/llm/examples/echo-completion/
built: .../examples/echo-completion/echo-completion
```

The lib type-checks cleanly; the plain "no main" message is
expected for a library directory (matches every other pond
lib's build behavior — see `pond/subprocess/`'s same shape).
End-to-end verification is via the example.

## Dependencies

Per `pond/README.md`'s no-transitive-deps rule, this lib in
principle depends on `pond/http/client` (alias `http`) for
URL parsing + the HTTP request/response shapes. In practice
`pond/http/client` does not currently build cleanly (a
parallel build issue — see `FRICTION.log § dependency-on-http-
client`), so the lib reaches into `std::io::tcp::*` and
`std::str::index_of` directly, with an inline URL parser
(`anthropic.hl § __parse_base_url`). Once http/client lands
the inline parser should fold back into `http::parse_url`.
