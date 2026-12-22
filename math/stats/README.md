# pond/math/stats — descriptive statistics on Matrix inputs

Basic descriptive statistics plus a Welford running-moments locus.
Operates on the `Matrix` locus from `pond/math/matrix`.

## Suggested alias

```hale
import "vendor/pond/math/matrix" as mat;
import "vendor/pond/math/stats"  as stats;
```

The bare alias `stats` matches `pond/CONTRACTS.md`'s suggestion and
the entries in `pond/README.md`.

## Dependence

This lib has a hard source dependency on `pond/math/matrix` — every
free fn here takes or returns `mat::Matrix`. Vendor both libs into
your app; the v1 transitive-dep rule (`pond/README.md` § "Design
rules") makes that explicit.

## Surface

```hale
fn mean(xs: Matrix) -> Float;
fn variance(xs: Matrix) -> Float;
fn stddev(xs: Matrix) -> Float;
fn quantile(xs: Matrix, q: Float) -> Float fallible(StatsError);
fn min_max(xs: Matrix) -> Matrix;        // 1x2 [min, max]

locus OnlineMoments {                    // Welford running stats
    params { n: Int = 0; mean: Float = 0.0; m2: Float = 0.0; }
    fn observe(x: Float) -> ();
    fn current_mean() -> Float;
    fn current_var() -> Float;
}

type StatsError { kind: StatsErrKind; }  // @wire_case(snake) enum
```

### Free fns (pattern 6)

- `mean(xs)` — arithmetic mean over the Matrix's storage-order
  elements. Empty input returns `0.0`.
- `variance(xs)` — population variance (`/N`, not `/(N-1)`). Empty
  input returns `0.0`. Two-pass: mean, then sum-of-squared-deviations.
- `stddev(xs)` — `std::math::sqrt(variance(xs))`.
- `quantile(xs, q)` — q-th quantile with linear interpolation
  between order statistics (the "type 7" / R-default convention).
  Fallible: `StatsErrKind::Empty` for `xs.len() == 0`,
  `StatsErrKind::OutOfRange` for `q < 0.0 || q > 1.0`. Copies into a
  1xN scratch Matrix and sorts; does NOT mutate the input.
- `min_max(xs)` — returns a 1x2 Matrix `[min, max]`. Empty input
  returns `[0.0, 0.0]`.

All five operate on the Matrix as a flat sequence (storage order
via the `@form(vec)`-synthesized `get(i)`); shape — row-vec,
column-vec, full matrix — doesn't change the result.

### OnlineMoments (pattern 3, no lifecycle)

State-bearing locus with no lifecycle methods. One `observe(x)`
call per sample folds the new value into running mean and `m2`
(running sum of squared deviations) via Welford's algorithm in
O(1) per observation. `current_mean()` and `current_var()` read
off the running mean and population variance.

```hale
let m = stats::OnlineMoments { };
m.observe(1.0);
m.observe(2.0);
m.observe(3.0);
let mu  = m.current_mean();   // 2.0
let var = m.current_var();    // 0.6666...  (population, /n)
```

`observe` / `current_mean` / `current_var` are infallible by
design — `observe` can't fail (it's just accumulator updates),
and the readers fall back to `0.0` before any `observe(...)` to
match the empty-as-zero convention. (v0.8.1's narrowed
two-channel rule would now permit fallible locus methods, but
this lib has no errors to surface, so the shape stays.)

## Error vocabulary (0.55.1 strong typing)

`StatsError.kind` is the `@wire_case(snake)` enum `stats::StatsErrKind` —
`Empty` (`"empty"`) | `OutOfRange` (`"out_of_range"`). An unknown tag
cannot be constructed; round-trip the wire spelling with
`stats::StatsErrKind::parse(s)` / `stats::StatsErrKind::name(v)`.

## Files

- `stats.hl` — the five free fns + `import "../matrix" as mat`.
- `online_moments.hl` — the `OnlineMoments` locus.
- `errors.hl` — `type StatsError` + the `StatsErrKind` enum.
- `examples/stats-demo/main.hl` — small demo: batch mean+stddev,
  Welford on a stream, equivalence check.

## Verification

```bash
hale build \
    pond/math/stats/
```

The library itself builds independently; the demo additionally
needs `pond/math/matrix` to be built — see FRICTION.log if the
sibling lib lags.
