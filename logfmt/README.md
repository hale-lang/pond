# pond/logfmt — OTLP/HTTP log sink (`OtlpSink`)

A `std::log` sink that batches `log.**` events and ships each batch
as OTLP/HTTP JSON. `OtlpSink` has no stdlib equivalent — that is the
reason to vendor this lib.

The former `FileSink` and `ConsoleSink` loci were promoted into the
stdlib (`std::log::FileSink` / `std::log::ConsoleSink`) and have been
deleted from this lib; `OtlpSink` is the sole remaining locus.

## Suggested alias

```hale
import "vendor/pond/logfmt" as logfmt;
```

The bare alias `logfmt` matches `pond/CONTRACTS.md` and
`pond/README.md`.

## Surface

```hale
// Events per OTLP batch: 1..=10000 (a bounded Int range).
type BatchSize = Int { range: 1..=10000; };

locus OtlpSink {
    params { endpoint:     String;
             service_name: String = "hale-app";
             batch_size:   BatchSize = 32; }

    // std::text::Sink-shape methods (every call enqueues at INFO)
    fn write(s: String);
    fn line(s: String);
    fn newline();

    // log.** subscriber — preserves the source severity
    fn on_event(e: std::log::LogEvent);

    fn flush();                          // explicit drain (also fired at dissolve)
    fn pending_payload() -> String;      // OTLP/JSON the next flush will POST
    fn batches_count()    -> Int;        // flushes (POST attempts) so far
    fn pending_event_count() -> Int;
    fn last_error_kind() -> String;      // "" = last flush delivered (2xx)
    fn last_error_status() -> Int;
    fn last_error_detail() -> String;
}
```

The locus wears the `std::text::Sink` shape structurally
(`write(s) -> ()`, `line(s) -> ()`, `newline() -> ()`) AND carries
the `subscribe "log.**"` bus declaration that turns it into a
log-event listener: a text call enqueues an INFO-severity record,
while the bus subscriber preserves the source severity.

## Pipeline

The full pipeline is live: batching, severity mapping
(`std::log::LogEvent.level` → OTLP `severityNumber`), OTLP/JSON
payload assembly via `std::json::Builder`, and the HTTP POST
itself (`std::http::post(endpoint, body, "application/json")`).

Severity mapping (`level` → OTLP `severityNumber` / `severityText`):

| level | severityNumber | severityText |
|-------|----------------|--------------|
| 1     | 9              | INFO         |
| 2     | 13             | WARN         |
| 3     | 17             | ERROR        |
| 4     | 5              | DEBUG        |
| 5     | 1              | TRACE        |
| other | 0              | UNSPECIFIED  |

Delivery semantics: a batch flushes when `pending_count` reaches
`batch_size` (a `BatchSize` = `Int { range: 1..=10000 }`; out-of-range
values are clamped at the boundary), on `flush()`, and at `dissolve()`. The `last_error_*`
triple is reset per flush and reflects the most recent one — `""`
means the collector answered 2xx; a `std::http::HttpError` kind
(`"connect_failed"`, ...) means the transport failed; `"non_2xx"`
means the collector rejected the batch. The pending buffer clears
either way (best-effort shipping); callers needing delivery
confirmation check `last_error_kind()` after `flush()`.

**Vendoring:** the transport is the stdlib client
(`std::http::post`), so `pond/http` is NOT needed — vendor
`pond/logfmt` alone.

## Two-channel rule — interface-binding EXEMPTION

`pond/CONTRACTS.md` records this lib as EXEMPT from the v0.8.1
`fallible(E)` flip: `write`/`line`/`newline` exist to structurally
satisfy `std::text::Sink`, whose methods are **non-fallible** — a
`fallible(E)` signature would break interface satisfaction at every
consumer that passes a sink where a `std::text::Sink` is expected.
The methods stay non-fallible and surface value-channel failures
through the `last_error_*` capture triple
(`or self.__handle_http(err)` inside the bodies).

## Files

- `otlp_sink.hl` — the `OtlpSink` locus (batching, severity mapping,
  OTLP/JSON rendering, `std::http::post` transport).
- `tests/otlp_sink_test.hl` — unit test: Sink-shape enqueue, severity
  mapping, payload rendering, the `batch_size` flush boundary and the
  `last_error_*` capture (no live collector needed).
- `examples/otlp/main.hl` — App-locus demo: enqueue two events below
  `batch_size` and print the OTLP/JSON payload the next flush would
  POST.

## Verification

```bash
hale verify pond/logfmt/
hale test pond/logfmt/

# demo — build then run
hale build pond/logfmt/examples/otlp/
pond/logfmt/examples/otlp/otlp
```

Expected demo output: `pending events: 2`, `batches posted: 0`, then
the OTLP/JSON payload carrying `service.name` `otlp-demo` and two
`logRecords` (INFO `logfmt.text` + WARN `demo.db`).
