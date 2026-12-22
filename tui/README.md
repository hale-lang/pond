# pond/tui — full-screen terminal apps

An Elm-shaped TUI runtime for Hale: you write a locus whose
params are the model, whose `update` handles typed input
events, and whose `view` paints cells; `tui::Program` owns the
terminal lifecycle (raw mode, alternate screen, mouse/paste
modes — acquired in birth, restored in dissolve, so scope exit
and the SIGTERM drain cascade both put the terminal back) and
drives the frame loop with a diff renderer that emits minimal
escape sequences in one write per frame.

```hale
import "vendor/pond/tui" as tui;

locus Counter {
    params { n: Int = 0; }
    fn init(s: tui::Screen) { }
    fn update(e: tui::Event, s: tui::Screen) -> Bool {
        if e.kind == tui::EventKind::Key && e.key == "char" && e.ch == 113 {
            return true;                       // 'q' quits
        }
        if e.kind == tui::EventKind::Tick { self.n = self.n + 1; }
        return false;
    }
    fn view(s: tui::Screen) {
        s.clear();
        s.print(2, 1, "ticks: " + to_string(self.n));
    }
}

fn main() {
    tui::Program { app: Counter { } };
}
```

`Counter` satisfies the `App` interface structurally (F.20 — no
`impl`). The locus model maps one-to-one onto the Elm
architecture: params are the Model, `update` is the update
function, `view` is the view, and widgets compose as owned
child loci (F.29 cascade handles their teardown).

## Suggested alias

```hale
import "vendor/pond/tui" as tui;
```

## Surface

```hale
// program.hl
interface App {
    fn init(s: Screen);
    fn update(e: Event, s: Screen) -> Bool;   // true = quit
    fn view(s: Screen);
}
locus Program {
    params {
        app: App;                 // required
        fps: Fps = 30;            // Fps = Int { range: 1..=240; }
        mouse: Bool = false;      // SGR mouse reporting
        use_alt_screen: Bool = true;
        max_frames: Int = -1;     // >= 0 bounds the run (demos/tests)
    }
}

// event.hl — one flat record, every field defaulted.
// EventKind: @wire_case(snake) enum { None, Key, Mouse, Resize, Paste,
//   Tick, Eof, Move, Quit }; MouseBtn: @wire_case(snake) enum { None,
//   Left, Middle, Right, ScrollUp, ScrollDown, Release, Move }
type Event {
    kind: EventKind = EventKind::None;
    key: String; ch: Int; text: String;
    ctrl/alt/shift: Bool;
    btn: MouseBtn = MouseBtn::None;  // mouse (1-based cells)
    x: Int; y: Int;
    w: Int; h: Int;                  // resize
}
fn next_event(timeout: Duration) -> Event; // Program calls this for you

// screen.hl — cell grid + diff renderer (0-based x, y)
locus Screen {
    params { w: Int; h: Int; ... }
    fn clear();
    fn set_cell(x, y, ch: Int, fg: Int, bg: Int, attrs: Int);
    fn put(x, y, s: String, fg, bg, attrs);   // UTF-8 + wide chars
    fn print(x, y, s: String);                // plain-style put
    fn fill(x, y, w, h, bg: Int);
    fn set_cursor(x, y); fn hide_cursor();
    fn flush();                               // Program calls this for you
}
fn rgb(r, g, b) -> Int;          // truecolor for fg/bg
fn char_width(cp: Int) -> Int;   // 0 / 1 / 2 — generated full-Unicode table
                                 // (width.hl; regen: tools/gen_width_table.py)
fn str_width(s: String) -> Int;  // display columns

// widgets.hl
type Percent = Int { range: 0..=100; };  // ProgressBar.pct
locus Spinner      { fn tick(); fn draw(s, x, y, fg); }
locus ProgressBar  { params { pct: Percent = 0; }
                     fn set(p); fn add(d); fn done() -> Bool;
                     fn draw(s, x, y, w, fg); }
locus List         { params { items: String; selected: Int; }  // newline-separated
                     fn handle(e); fn draw(s, x, y, w, h);
                     fn count() -> Int; fn selected_item() -> String; }
locus TextInput    { params { value: String; placeholder: String; focus: Bool; }
                     fn handle(e); fn draw(s, x, y, w);
                     fn set_value(v); fn set_focus(b); }
fn line_count(s) -> Int; fn line_at(s, i) -> String;
```

Colors use the pond/term one-Int encoding (`-1` default,
`0..255` palette, `tui::rgb(r,g,b)` truecolor). `attrs` is a
bitmask: 1 bold, 2 dim, 4 italic, 8 underline, 16 reverse,
32 strike.

## Strong types (hale 0.55.1)

| type | shape | where |
|---|---|---|
| `EventKind` | `@wire_case(snake)` enum `{ None, Key, Mouse, Resize, Paste, Tick, Eof, Move, Quit }` | `Event.kind`, `Program` frame loop, widget `handle` |
| `MouseBtn` | `@wire_case(snake)` enum `{ None, Left, Middle, Right, ScrollUp, ScrollDown, Release, Move }` | `Event.btn`, the SGR mouse decoder, `List.handle` wheel scroll |
| `Percent` | `Int { range: 0..=100; }` | `ProgressBar.pct` (set() clamps into the range) |
| `Fps` | `Int { range: 1..=240; }` | `Program.fps` (frame budget = 1000ms / fps) |

`EventKind::parse(s)` / `EventKind::name(v)` (and the same on
`MouseBtn`) round-trip the snake wire spelling, so no bare
discriminant String is compared anywhere — write
`e.kind == tui::EventKind::Key`, not `e.kind == "key"`.

## The frame loop

Per frame, Program delivers: at most one input event (key /
mouse / paste — input polling with the frame budget as timeout
IS the frame clock), a `resize` event if the terminal changed
(size is polled, no SIGWINCH), then exactly one `tick`. Any
`update` returning true quits; EOF on stdin quits. `view` +
`Screen.flush()` then run once.

After the loop ends — on **every** quit path (update returning
true, stdin EOF, `max_frames`) — Program delivers one final
`Event { kind: EventKind::Quit }` to `update`: the teardown hook.
Supervisor-shaped apps stop their children there (don't rely on
the app locus's `dissolve()` — interface-typed fields are
outside the F.29 cascade; see FRICTION.log).

`flush()` diffs the cell grid against the previous frame and
emits cursor moves only on discontinuity and SGR runs only on
style change, wrapped in DEC 2026 synchronized-update, written
in a single `write(2)`. Measured shape (counter example, 80x24):
full first frame ~2.1 KB, steady-state diff frames ~24 bytes.

Raw mode disables ISIG: **Ctrl-C arrives as a key event**
(`key == "char" && ch == 99 && ctrl`), not SIGINT — handle it
in `update` (or deliberately don't; capturing it is the point).
External SIGTERM still triggers the runtime drain cascade,
which reaches Program's dissolve and restores the terminal.

## Non-TTY degradation (agent-runnable demos)

When stdin/stdout isn't a terminal, Program skips raw mode and
the alternate screen but still renders frames to stdout, and
EOF quits. Combined with `max_frames`, every demo here runs to
completion in a pipe:

```bash
hale build tui/examples/dashboard/ && ./tui/examples/dashboard/dashboard
./tui/examples/keys/keys < /dev/null     # one frame, exits
```

## Examples

- `examples/counter/` — minimal App: tick counter, quits on
  q / Ctrl-C / EOF / 120 frames.
- `examples/dashboard/` — composed widgets: title bar, spinner,
  progress bar, scrollable list; self-quits when the bar hits
  100%.
- `examples/keys/` — interactive event echo (keys with
  modifiers, mouse, paste); the fastest way to see what your
  terminal sends. q / esc quits.
- `examples/widthcheck/` — width-table self-test: 23 pinned
  wcwidth assertions (combining, zero-width, jamo, CJK,
  fullwidth, emoji, narrow symbols). Run after regenerating
  `width.hl`.
- `examples/logview/` — **a real app**: less-+F-shaped log
  viewer. Follows appends live (tail -f), scrolls
  (keys + wheel), filters as you type with match highlighting,
  colors by log level, status bar with position/FOLLOW.
  `logview <file>`, or `logview --cmd 'docker compose logs -f'`
  for stream sources — the pipeline runs detached (output to a
  temp log the viewer follows, ANSI stripped at ingestion) and
  its whole process group is TERM'd on quit.
- `examples/metricsdash/` — **a real app**: live Prometheus
  metrics dashboard. Scrapes a text-exposition URL (via
  `std::http::get`) or file on an interval; renders each series
  with current value, per-second rate for counters, and a
  sparkline of recent samples; '/' filters, 'p' pauses.
  `metricsdash http://host:port/metrics` — points at any
  Prometheus text-exposition endpoint or node_exporter.
- `examples/procpanel/` — **a real app**: foreman/pm2-shaped
  process supervisor. Reads a Procfile, launches every entry
  detached (output → per-process log files the panel tails),
  shows pid/status/uptime/restarts + the selected process's
  log pane; stop / kill -9 / restart from the keyboard,
  auto-restart on non-zero exit ('a'), and quitting TERMs the
  whole process group of everything it started — on every exit
  path. `procpanel Procfile`.

## Self-contained by choice

This seed does NOT import `pond/term`. Originally that was
forced (the G34 two-hop codegen break — closed upstream by
WS3.4, 2026-06-11), so it carried its own escape helpers and C
glue. Since hale #108–#110 the glue is gone — both libs sit on
`std::term` / `std::io::{stdout,stdin}` primitives — leaving
only a few frozen escape-string fragments plus a one-line
`rgb()` and a ~10-line color-SGR helper duplicated in the
renderer.

With G34 closed the import now WORKS, but the collapse was
evaluated and declined (2026-06-12): pulling in term would force
every tui consumer to vendor pond/term too (no-transitive-deps
rule), and term's String-returning `Styler` surface doesn't fit
the diff renderer's per-cell builder-append hot path. Full
rationale + evidence in `FRICTION.log
§ glue-duplicated-from-term`. Apps that want styled line output
take `term/`; full-screen apps take `tui/`; the color Int
encoding is shared by convention.

## Verification

```bash
hale build pond/tui/            # typechecks (no fn main = expected)
hale build pond/tui/examples/counter/
hale build pond/tui/examples/dashboard/
hale build pond/tui/examples/keys/
./pond/tui/examples/dashboard/dashboard   # self-quits at 100%
```
