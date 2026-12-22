# pond/supervisor — Erlang OTP-style supervision trees

Suggested import alias: **`sup`**

```hale
import "vendor/pond/supervisor" as sup;
```

Erlang OTP's supervision-tree pattern grafted onto Hale's built-in
`on_failure` handler + the `restart` / `restart_in_place` / `bubble`
recovery primitives (per `spec/runtime.md` § Recovery primitives and
F.9 Collapse vs explosion in `spec/design-rationale.md`).

## Surface

```hale
@wire_case(snake)
type SupStrategy = enum { OneForOne, OneForAll, RestForOne };
//   wire names: "one_for_one" | "one_for_all" | "rest_for_one"
//   SupStrategy::parse(s) / SupStrategy::name(v)

@wire_case(snake)
type RestartPolicy = enum { Permanent, Transient, Temporary };
//   wire names: "permanent" | "transient" | "temporary"

type RestartLimit = Int { range: 0..=1000; };

type ChildSpec { name: String; policy: RestartPolicy; }
//   (CONTRACTS.md spells this field "restart"; renamed to "policy"
//   because "restart" is a reserved keyword — see FRICTION.log.)

locus Worker {
    params {
        name:          String = "worker";
        kind:          String = "generic";
        payload:       String = "";
        fail_on_birth: Bool   = false;
        birth_order:   Int    = 0;
        last_error:    String = "";
    }
    closure failed { captures: name, last_error; epoch inline; }
    fn fail(reason: String);                 // structural-failure trigger
}

locus Supervisor {
    params {
        strategy:       SupStrategy;
        max_restarts:   RestartLimit = 3;
        window:         Duration = 60s;
        // internal counters — restart_count, window_start (Duration),
        // has_window, children_seen, spec_count, spec_names, spec_restarts
    }
    fn add_child(spec: ChildSpec, child_name: String);
    fn spawn_worker(name: String, kind: String, payload: String,
                    fail_on_birth: Bool);
    // accept(c: Worker) + on_failure(c, err) wire up automatically.
}
```

## Strategies → Hale recovery primitives

The whole library is one fact: which recovery primitive does each
strategy fire from `on_failure`? Mapping (per
`spec/runtime.md` § Recovery primitives):

| Strategy                | Body of `on_failure`                                         | v1 status |
|-------------------------|--------------------------------------------------------------|-----------|
| `SupStrategy::OneForOne`  | `restart(c);` — re-run just the failed child's birth.        | shipped, exercised by `examples/one-for-one/`. |
| `SupStrategy::RestForOne` | restart `c` AND every sibling later in birth order.          | degraded — needs sibling iter; see FRICTION.log. |
| `SupStrategy::OneForAll`  | restart `c` AND every other child.                           | degraded — needs `for sib in self.children { restart(sib); }`; see FRICTION.log. |

A supervisor that must escalate rather than restart bubbles through the
restart-intensity gate below (`bubble(err)`), which is the only
escalation path the strategy dispatcher needs.

`restart_in_place(c)` (factory-reset variant; see
`spec/runtime.md` § Recovery primitives) is available to consumers
who want it but the supervisor's built-in branches use plain
`restart(c)`. A future hook (`spec/...` v1.x) could let `ChildSpec`
select `restart` vs `restart_in_place`; deferred until a real
workload distinguishes the two.

## ChildSpec.policy

The per-child filter that runs BEFORE the strategy — a `RestartPolicy`
enum value, not a string:

- `RestartPolicy::Permanent` — restart per strategy on every failure
  (default).
- `RestartPolicy::Transient` — restart only on abnormal exit
  (ClosureViolation). Clean dissolves are absorbed.
  In Hale v1, `on_failure` ONLY runs on ClosureViolation (a clean
  collapse never invokes the handler per F.11), so this currently
  has the same effect as `Permanent`. The branch is documented
  and ready for the day Hale adds a clean-exit failure type.
- `RestartPolicy::Temporary` — never restart; absorb every failure.

`Supervisor.lookup_restart(child_name)` returns the `RestartPolicy`
enum: it parses the stored spec-table wire name back, and unregistered
children (or an unparseable entry) degrade to `RestartPolicy::Permanent`.

## Restart intensity gate

`max_restarts` (a `RestartLimit`, `Int { range: 0..=1000 }`; the
default 3) failures within `window` (a native `Duration`; the default
`60s`) triggers `bubble(err)` regardless of strategy — the supervisor
itself escalates rather than continue restarting.
Defaults (3 in 60s) match Erlang OTP's traditional `MaxR` / `MaxT`.
The gate uses `std::time::monotonic()` (process-local; not
wall-clock) and compares native Durations — no Int-nanosecond
arithmetic.

## Worker — the supervised child

`Supervisor.accept(c: Worker)` only admits the lib's `Worker` locus
type (v1's F.11 single-accept-type rule). Workers carry:

- `name` — matched against the spec table for policy lookup.
- `kind` / `payload` — application-defined strings; the user
  branches on `kind` inside `run()` for per-child behavior.
- `fail_on_birth` — deterministic-fail flag for tests/demos.
- `last_error` — readable through the child handle in the
  parent's `on_failure(c, err)`.
- `fail(reason)` — error-check-fn-style escalation (`spec/styleguide.md`
  § 7); sets `last_error` and `violate failed;`.

## Use shape

```hale
import "vendor/pond/supervisor" as sup;

locus App {
    run() {
        let s = sup::Supervisor {
            strategy: sup::SupStrategy::OneForOne,
        };
        s.add_child(sup::ChildSpec { name: "ingest", policy: sup::RestartPolicy::Permanent }, "ingest");
        s.add_child(sup::ChildSpec { name: "format", policy: sup::RestartPolicy::Transient }, "format");
        s.add_child(sup::ChildSpec { name: "logger", policy: sup::RestartPolicy::Temporary }, "logger");

        s.spawn_worker("ingest", "kafka", "topic=events", false);
        s.spawn_worker("format", "json",  "schema=v1",     false);
        s.spawn_worker("logger", "stdout","",              false);
        // ... workers run; if any violates the supervisor's
        // on_failure picks one_for_one + the per-child policy.
    }
}

fn main() {
    App { };
}
```

## Contract deviations

Three deviations from `pond/CONTRACTS.md § pond/supervisor/`:

1. `ChildSpec.restart` → `ChildSpec.policy`. `restart` is a reserved
   keyword (recovery primitive name); the field is parser-rejected.
2. `Supervisor.add_child(spec, child: LocusRef)` →
   `Supervisor.add_child(spec, child_name: String)`. `LocusRef` is
   not a user-typeable parameter in v1 (it's the internal C-ABI
   shape for `self.children`/recovery-op args). Children join via
   the `accept(c: Worker)` path; `add_child` records only the spec.
3. `Supervisor.spawn_worker(...)` is an additional method, not in
   the contract. It exists because children must be instantiated
   INSIDE the supervisor's own method body for `accept` to fire on
   the supervisor (per spec/semantics.md § Locus instantiation).

See `FRICTION.log` for the wider list (rest_for_one / one_for_all
degradations — kept per the upstream "design choice, no action"
note). Closed at HEAD 2026-06-12: `violate` lowers inside
lifecycle bodies (the fail_now() workaround is gone), accept()
stamps `c.birth_order` (cross-locus field writes from accept now
lower), and the restart-window clock reads native
`std::time::monotonic()` Duration directly. Note: at HEAD
`restart(c)` re-enters run() without re-running birth().

## Building

```
$ hale check \
    pond/supervisor/
ok: 3 file(s) typechecked
$ hale build \
    pond/supervisor/examples/one-for-one/
built: .../examples/one-for-one/one-for-one
```

`hale build` on the lib directory alone fails with "program has
no `fn main()`" — the standard pond-lib status (subprocess, math/
stats and all of pond hit the same). The lib's source typechecks
clean; the example binary builds and runs.
