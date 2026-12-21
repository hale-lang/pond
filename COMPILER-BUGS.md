# Compiler bugs found by pond

Actionable defects only — every entry below is reproduced against a
current compiler, with a self-contained program, an expected result,
and an observed result. Nothing here is a design note, a triage
record, or a workaround log; that material lives in `FRICTION.log`.

**Re-baselined 2026-12-21 against `hale 0.55.0`** (the installed CLI
reports `hale 0.55.1`, `embedded dna 3220dbf44dec60d3`). Every entry
this file has carried — §§1–14 — was re-run from its own repro in a
fresh temp seed: **none reproduces** (the table below records each
re-run's observation). The live list is empty; the closed record
(what was observed, what closed it) is condensed below the table so
nothing is lost and nothing closed stays in the live list.

Pond itself is green on this compiler: `hale fmt --check .` clean,
`hale verify` 32/33 libraries with 0 findings (the one remaining
finding is the compiler-pinned `pq::salted_password` `@secret`
deferral, `PQ_DEFERRED` — not a defect in this file), `hale test .`
149 passed / 0 failed, 41/41 examples build, and 16/16
`units/tests/rejections` fixtures refuse as intended.

| # | Bug | Severity | Status on hale 0.55.0 |
|---|-----|----------|-----------------------|
| 1 | A `let`-bound locus forwarded through a call and returned is reclaimed early | high | FIXED (`via_let` → `len=3 [0]=2`) |
| 2 | The hot-path allocation advisory ignores the `@unbounded` it tells you to use | medium | FIXED (silent with `@unbounded`) |
| 3 | SIGTERM does not drain: a pinned `while !self.draining` loop never sees it | medium | FIXED (drains, exit 0) |
| 4 | A child passed into its parent's literal from `fn main` is not routed to `on_failure` | medium | FIXED (`seen=[fuse lit]`) |
| 5 | A self field alternating between a heap value and an empty one never retires the heap value | medium | FIXED (flat 3.0 MB) |
| 6 | A bound bus adapter's subscriptions run on the publishing thread | medium | FIXED (publish ~4 µs) |
| 7 | `@form(vec)` `pop` never frees a String/Bytes cell; `set` never frees replaced Bytes | medium | FIXED (flat 3.0 MB) |
| 8 | Use-after-free at exit: a collapsed child with a `@form(vec)` is reclaimed twice | high | FIXED (clean under ASan) |
| 9 | Publishing a topic bound to an adapter leaks the encoded payload | medium | FIXED (flat 3.2 MB) |
| 10 | Imported scalar point constructors check but do not lower | medium | FIXED (prints `25000`) |
| 11 | Qualified imported scalar casts do not recognize rounding policies | medium | FIXED (prints `2m`) |
| 12 | Unary minus loses an exact quantity literal's divisibility proof | medium | FIXED (`-3b` checks and builds) |
| 13 | Duration and a nanosecond refinement have inconsistent backend classes | medium | FIXED (assertion passes) |
| 14 | `hale check` / `hale verify` miss a rule-9 warning `hale build` reports | low | FIXED (all three agree, hale 0.40.0 #2262) |

---

## Verified fixed — do not re-report

Every one of these was re-run from its own repro on 2026-12-21 against
`hale 0.55.0`; none reproduces. Each line keeps the compiler that
closed it and what the re-run showed.

- **§ 1 — a `let`-bound locus forwarded through a call and returned is
  reclaimed early** (high, regression v0.16.0, partially fixed by
  `3c05dad`; STILL REAL through the 2026-11-19 v0.36.0 pass). FIXED
  upstream by 0.55.0. Re-run of this entry's own repro on 0.55.1:
  `via_temp` gives `len=3 [0]=1` and `via_let` now gives `len=3
  [0]=2` (both correct, 5/5 runs and under `LOTUS_ASAN=1`), and the
  discriminator's other shapes behave the same: the binding read
  before the call (`via_let_read`), the callee returning a different
  locus (`via_return_other n=3`), and the direct `return x` all give
  the right length and element. `per-frame` reclaim no longer runs on
  a binding that escapes through a callee's return.
- **§ 2 — the hot-path allocation advisory ignores the `@unbounded`
  it tells you to use** (medium, FIXED upstream, hale 2026-09-05, dna
  F.2). `loops` is silent with `@unbounded` on the enclosing fn and
  still warns without it on `hale 0.55.1` (`hale verify` reports 0
  findings with the annotation, 1 finding without). The advisory now
  names `@bounded_by(<input>)` as the bound since v0.24.0 (#1494,
  #1500).
- **§ 3 — SIGTERM does not drain: a pinned loop never sees
  `self.draining`** (medium, FIXED upstream, hale#1039 closed
  2026-09-25). Re-run on 0.55.1: the pinned child's `run()` sees the
  drain (`child run sees drain`), its `dissolve` runs, exit 0. Since
  v0.32.5 (#1851) a declared `drain()` / `dissolve()` hook alone makes
  a locus answer a signal, and v0.32.7 ends a `sleep` begun during the
  drain at once.
- **§ 4 — a child passed into its parent's literal from `fn main` is
  not routed to the parent's `on_failure`** (medium, FIXED upstream,
  hale#1035 closed 2026-09-25). Re-run prints `seen=[fuse lit]`.
- **§ 5 — a self field alternating between a heap value and an empty
  one never retires the heap value** (medium, FIXED upstream,
  hale#1033 closed 2026-09-25). RSS flat at 3.0 MB over the 1M-cycle
  alternation; a replaced `String` field reuses its block since
  v0.24.0 (#1502).
- **§ 6 — a bound bus adapter's subscriptions run on the publishing
  thread, not the adapter's own** (medium, FIXED upstream, hale#1032
  closed 2026-09-24; v0.24.0 runs a run-time subscriber on its
  builder's thread (#1510, #1513)). Re-run with a 300 ms handler: the
  publish returns in ~4 µs, so the handler runs on the adapter's own
  thread, not the publisher's. `realtime/nats`'s
  `NatsAdapter` / `NatsConn` split can fold back into one; that is a
  code change, not a live constraint.
- **§ 7 — `@form(vec)` `pop` never frees a String/Bytes cell, and
  `set` never frees replaced Bytes** (medium, FIXED upstream,
  hale#1037 closed 2026-09-25). Flat at 3.0 MB over 300k
  set/push+pop cycles; v0.24.0's forms reclaim what they replace at
  any depth (#1518, #1535).
- **§ 8 — use-after-free at exit: a collapsed child with a
  `@form(vec)` is reclaimed twice after violating in an
  adapter-relayed handler** (high, FIXED upstream, hale#1036 closed
  2026-09-25). Re-run on 0.55.1 prints `seen=[fuse got lost]` and
  exits 0, including under `LOTUS_ASAN=1` (clean).
- **§ 9 — publishing a topic bound to an adapter leaks the encoded
  payload** (medium, FIXED upstream, hale#1038 closed 2026-09-25).
  Flat at 3.2 MB over 500k publishes; the same leak on codec-bound
  and hub-bound topics in a served program was closed again in
  v0.32.3 (#1845).
- **§ 10 — imported scalar point constructors check but do not
  lower** (medium, FIXED, re-run 2026-11-19 at hale v0.36.0). Re-run
  on 0.55.1: check ok, build ok, prints `25000`. A plain local alias
  and the scalar-refinement form both build.
- **§ 11 — qualified imported scalar casts do not recognize rounding
  policies** (medium, FIXED, re-run 2026-11-19 at hale v0.36.0).
  Re-run on 0.55.1: `u::Metres(distance) or half_even` checks,
  builds and prints `2m`.
- **§ 12 — unary minus loses an exact quantity literal's divisibility
  proof** (medium, FIXED, re-run 2026-11-19 at hale v0.36.0). Re-run
  on 0.55.1: `let n: A = -3b;` checks and builds.
- **§ 13 — Duration and a nanosecond refinement have inconsistent
  backend classes** (medium, FIXED, re-run 2026-11-19 at hale
  v0.36.0). Re-run on 0.55.1: `a == b` across `Duration` and a `ns`
  refinement checks, builds and the assertion passes; a locus param
  typed as a Duration refinement with a Duration default builds and
  runs (`d=100000000ns min=100000000ns max=1000000000ns` for the
  `min` / `max` on a declared quantity shape).
- **§ 14 — `hale check` and `hale verify` miss a rule-9 warning
  `hale build` reports (an imported seed's topic with no subscriber)**
  (low, FIXED in hale v0.40.0, #2262). Re-run on 0.55.1: a bound
  adapter whose topic has no subscriber reports the rule-9 warning
  identically from `check`, `verify` and `build`, and a `count
  subscribers(topic T) >= 0` claim answers it (`realtime/nats`
  states one).

Also confirmed still fixed from the earlier passes: GH #375
(factory-after-caught-failure segfault), GH #381 (zero-reads),
block-tail return, sibling-file `topic` under `check`, `err` in an
`or fail E { … }` payload, `-> ()` on a non-fallible locus method,
and `or <substitute>` LocusRef→Interface for `@form` methods.

## The closed record — § 1's repro, kept for the record

The last live shape held through 2026-11-19 was § 1: a `let`-bound
locus passed as an argument to a free fn that returns it, with the
caller returning that result. Kept here verbatim so a re-report is
easy to spot if it ever returns:

```hale
@form(vec)
locus Buf {
    params { n: Int; }
    capacity { heap data of Float; }
}

fn make(n: Int, seed: Float) -> Buf {
    let b = Buf { n: n };
    let mut i = 0;
    while i < n { b.push(seed); i = i + 1; }
    return b;
}

fn passthru(a: Buf) -> Buf { return a; }

// works: the argument is an unbound temporary
fn via_temp(n: Int) -> Buf { return passthru(make(n, 1.0)); }

// was broken: the argument is let-bound (now correct at 0.55.0)
fn via_let(n: Int) -> Buf {
    let x = make(n, 2.0);
    return passthru(x);
}

fn show(l: String, b: Buf) {
    println(l, " len=", to_string(b.len()), " [0]=", to_string(b.get(0) or -999.0));
}

fn main() {
    show("via_temp", via_temp(3));
    show("via_let ", via_let(3));
}
```

Expected and now observed:

```
via_temp len=3 [0]=1
via_let  len=3 [0]=2
```
