# pond/db — backend-neutral relational store

Suggested import alias: **`db`**

```hale
import "vendor/pond/db" as db;
```

The Go `database/sql` split for Hale: this seed declares the
`DbDriver` interface plus the result shapes every driver speaks.
Concrete drivers live in sibling seeds — `pond/pq` (Postgres over
TCP), `pond/sqlite` (libsqlite3) — and **structurally** satisfy
`DbDriver` (F.20, no `impl I for L`). Apps program against the
interface and inject a driver into a `db::DbDriver`-typed slot, so a
backend swap is a one-line change.

## Errors travel as values, not channels

F.20 interface methods can't declare `fallible(E)` (the grammar has
no fallible clause on `interface_method_sig`), and that's the right
shape here — it lands the Go `(result, error)` idiom. Every result
type carries `ok: Bool` + `err: DbError`. A driver's member fn does
the fallible protocol work internally (calling fallible free fns with
`or`), catches failure, and packs it into the returned struct.
Callers branch on `result.ok` / inspect `result.err`.

```hale
let rows = self.store.query_all("SELECT id, symbol FROM contract");
if !rows.ok {
    log::error("db", db::DbErrKind::name(rows.err.kind), rows.err.detail);
} else {
    // rows.csv: newline-separated rows, each tab-separated columns
}
```

## Strong types (0.55.1)

The closed sets the interface speaks are `@wire_case(snake)` enums, never
free strings — an unknown value cannot be constructed:

- `db::DbErrKind` — `None` (success) | `OpenFailed` | `QueryFailed` |
  `ExecFailed` | `NoRow` | `Constraint` | `Busy` | `Io` | `Protocol` |
  `Unsupported` | `StartupRejected` | `AuthFailed` | `Tls` | `Config`.
  `DbError.kind` defaults to `DbErrKind::None`. Round-trip with
  `db::DbErrKind::parse(s)` / `db::DbErrKind::name(v)`.
- `db::TxnState` — `Idle` | `InTx` | `Aborted` | `Pool`. The return type
  of `DbDriver.tx_status()` (`Pool` is what a pool-shaped driver reports).
- `db::DbBackend` — `Postgres` | `Sqlite` | `Memory`. The return type of
  `DbDriver.backend()`.

## Surface

- `interface DbDriver` — `backend / open / close / exec / query_one /
  query_all / exec_params / query_params / begin / commit / rollback /
  tx_status`. See `db.hl`.
- Result shapes — `DbError`, `Status`, `ExecResult`, `Row`, `Rows`
  (`types.hl`), plus the `DbErrKind` / `TxnState` / `DbBackend` enums.
  Columns are stringly-typed in v0: `Row.data` is tab-separated columns,
  `Rows.csv` newline-separated rows.
- Bind params — `db::Args` (`add` / `add_null` / `count` / `val_at` /
  `null_at`) for the `$1`/`$2` extended-query path (`args.hl`). The
  safe path for any externally-sourced value — escaping/injection is
  the protocol's job, not string interpolation.

See [`../CONTRACTS.md`](../CONTRACTS.md) for the locked surface.

## No transitive deps (v1)

A consumer that uses `pond/pq` (which vendors `pond/db`) must vendor
both explicitly.
