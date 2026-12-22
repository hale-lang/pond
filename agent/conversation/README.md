# pond/agent/conversation — bounded chat history with bus events

Chat-history locus for AI-agent pipelines. Holds an ordered
stream of `Message` records bounded by `max_messages`, and
surfaces the state as a tab-separated string for direct hand-off
to an LLM request.

**Strong typing (hale 0.55.1).** `Message.role` is the closed
`@wire_case(snake)` enum `conv::Role` — not a bare String — and
`Conversation.max_messages` is the bounded `conv::MaxMessages`
Int range `1..=10000`, not a bare Int. An out-of-range cap is
rejected at the literal (`conv::MaxMessages(0) or clamp` yields
the nearest bound).

```hale
import "vendor/pond/agent/conversation" as conv;

let c = conv::Conversation {
    system_prompt: "You are terse.",
    max_messages:  10,
};

c.append(conv::Message {
    role:    conv::Role::User,
    content: "hello",
    ts:      `2026-05-16T00:00:00Z`,
});

let hist = c.history();          // "user\thello"
```

## Public surface

Per `pond/CONTRACTS.md § pond/agent/conversation/`.

| Member                | Shape                                                  |
|-----------------------|--------------------------------------------------------|
| `Role`                | type — `@wire_case(snake) enum { System, User, Assistant, Tool, Other(String) }` |
| `MaxMessages`         | type — `Int { range: 1..=10000; }` |
| `Message`             | type — `{ role: Role; content: String; ts: Time; }` |
| `Conversation`        | locus — see below                                      |
| `ConversationUpdated` | topic — decl in `conversation.hl` (co-located with the publisher while the upstream hale-check divergence is open), payload `Message`; subscribe via `conv::ConversationUpdated` (the pre-2026-06-12 literal wire subject `"conv.updated"` is retired — see FRICTION.log) |

### `Conversation` locus

```hale
locus Conversation {
    params {
        system_prompt: String     = "";
        max_messages:  MaxMessages = 100;   // Int range 1..=10000
        // ...internal state fields (see conversation.hl)
    }
    bus { publish ConversationUpdated; }

    fn append(m: Message);                 // record + fire topic
    fn history() -> String;                // tab-separated dump
}
```

## Cross-process state-mirroring is out of scope for v1

Earlier drafts shipped a `version()` / `snapshot_bytes()` /
`apply_delta()` surface on this locus so a remote mirror could
resync via snapshots + deltas (the "Memory Owner Architecture"
shape). That design is on hold — the substrate work it needs
(durable version chain, gap-detect, resync protocol) wasn't
load-bearing for v1, and the wire-format split between owner-
local serialization and consumer-friendly framing pulled the
implementation in two directions.

Consumers that need cross-process bus delivery should bind the
`ConversationUpdated` topic in `main`'s `bindings` block — that
goes through the bus substrate without the conversation having
to own a snapshot format.

## Wire shapes

### `Conversation.history()` and `Message.content`

`history()` returns `"role1\tcontent1\trole2\tcontent2\t..."` —
tab-separated `role\tcontent` pairs flattened into one stream.
Same convention as `pond/agent/llm::LlmRequest.messages` and
`pond/router::RouteParams.path_kv`; a Conversation's `history()`
output drops straight into an `LlmRequest`:

```hale
let req = llm::LlmRequest {
    model:    "claude-opus-4-7",
    system:   c.system_prompt,
    messages: c.history(),
    // ...
};
```

Callers MUST NOT embed `\t` in `Message.content` — there is no
escaping at v1. (Logged in FRICTION.log as duplicate-suspected
with the same constraint in `pond/router` and `pond/agent/llm`.)

## Pattern-catalog mapping

`Conversation` is a **Service locus** (pattern 3 in the
six-pattern catalog) — state-bearing, exposes a method surface
that mutates `self`, fires bus events on mutation. No explicit
`birth()` / `run()` / `dissolve()` because every param has a
default; state is usable immediately.

`drop_front_messages` (in `apply.hl`) is a **free fn**
(pattern 6) — pure-data eviction helper called from `append`
when `max_messages` is exceeded.

## Examples

```bash
hale build pond/agent/conversation/examples/two-turn/
./examples/two-turn/two-turn
```

The example constructs a `Conversation`, appends "hello",
"hi there", "how are you", and prints the history.

## Cross-references

- `pond/CONTRACTS.md` — the binding surface this lib targets.
- `FRICTION.log` — deviations + gaps.
- `pond/agent/llm/README.md` — the natural downstream consumer
  of `history()`.
