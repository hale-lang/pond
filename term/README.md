# pond/term — terminal control: color, styles, console, raw mode

Tier-0 infrastructure for terminal-facing programs: capability
detection (NO_COLOR / FORCE_COLOR / COLORTERM / TERM / isatty),
profile-aware styled output with automatic color downgrade
(truecolor → 256 → 16 → plain), a stylized `Console` printer
(titles / rules / steps / status sigils — the rich-style
upgrade for your program's own stdout), raw ANSI escape
builders, and a `RawMode` locus for per-byte input.

Pure Hale — no FFI. The OS primitives this lib originally
shipped as `@ffi("c")` glue moved into the stdlib (hale
#108–#110: `std::term::{is_tty, size, RawMode}`,
`std::io::stdout::write_bytes`, `std::io::stdin::read_byte`);
this lib's I/O surface is thin delegates over them.

## Suggested alias

```hale
import "vendor/pond/term" as term;
```

## Surface

```hale
// caps.hl — environment-derived color profile
// ColorProfile: @wire_case(snake) enum { Auto, Ascii, Ansi16, Ansi256, TrueColor }
//   (ColorProfile::parse(s) / ColorProfile::name(v); wire "true_color" etc.)
fn detect_profile() -> ColorProfile;         // never Auto; reads NO_COLOR/TERM/...
fn profile_name(p: ColorProfile) -> String;  // the enum's wire spelling
fn resolve_profile(p: ColorProfile) -> ColorProfile; // Auto -> detect_profile()

// style.hl — styled text
type Style { fg: Int = -1; bg: Int = -1; bold/dim/italic/underline/reverse/strike: Bool; }
fn rgb(r: Int, g: Int, b: Int) -> Int;       // truecolor encoding for Style.fg/bg
locus Styler {                               // namespace lotus; profile-aware
    params { profile: ColorProfile = ColorProfile::Auto; }
    fn apply(st: Style, s: String) -> String;   // wrap + reset
    fn prefix(st: Style) -> String;             // SGR prefix only
}
fn style_apply(profile: ColorProfile, st, s) -> String;  // free-fn core Styler delegates to
fn style_prefix(profile: ColorProfile, st) -> String;

// console.hl — the stylized println (one instance per app)
locus Console {
    params { profile: ColorProfile = ColorProfile::Auto; // Auto = detect at paint
             out_width: Int = 0; }           // 0 = probe (fallback 60)
    fn title(s) / rule(label) / kv(key, value) / bullet(s);
    fn info(s) / success(s);                 // stdout
    fn warn(s) / error(s);                   // stderr
    fn step(n, total, s);                    // [2/5] cargo-shaped
    fn paint(st: Style, s) -> String;        // style without printing
    fn paint_fg(c: Int, s) -> String;
    fn write(s) / line(s) / newline();       // std::text::Sink shape
}

// ansi.hl — raw escape builders (free fns)
fn reset() / cursor_to(row, col) / cursor_home() / cursor_hide() / cursor_show();
fn clear_screen() / clear_line() / alt_screen_on() / alt_screen_off();
fn sync_on() / sync_off();                   // DEC 2026 synchronized update
fn mouse_on() / mouse_off();                 // SGR mouse (1002 + 1006)
fn paste_on() / paste_off();                 // bracketed paste (2004)
fn window_title(s) / hyperlink(url, text);   // OSC 0 / OSC 8

// term.hl — terminal I/O + raw mode
fn is_tty(fd: Int) -> Bool;
fn width() -> Int;                           // 0 when not a tty
fn height() -> Int;
fn write_raw(s: String) -> Int;              // single write(2), bypasses _IOLBF
fn read_byte(timeout: Duration) -> Int;      // 0..255 byte / -1 timeout / -2 EOF
locus RawMode {                              // birth enables, dissolve restores
    fn is_active() -> Bool;
}
```

## Canonical use — Console (stylized program output)

```hale
import "vendor/pond/term" as term;

fn main() {
    let c = term::Console { };
    c.title("deploy");
    c.kv("target", "prod-eu");
    c.rule("steps");
    c.step(1, 2, "building image");
    c.success("built in 42s");
    c.step(2, 2, "rolling out");
    c.error("quota exceeded");        // → stderr
}
```

Console is the upgrade for the stdout lane `std::log` doesn't
cover — your program's own output. The two sinks compose:
`std::log::ConsoleSink` colors what Loggers publish on `log.**`,
`term::Console` colors what the app itself says. Both honor
NO_COLOR and degrade to clean plain text when piped.

## Canonical use — styled output

```hale
import "vendor/pond/term" as term;

fn main() {
    let st = term::Styler { profile: term::detect_profile() };
    let warn = term::Style { fg: 214, bold: true };
    println(st.apply(warn, "WARN"), " disk at 91%");

    let brand = term::Style { fg: term::rgb(255, 135, 0), underline: true };
    println(st.apply(brand, "hale"), " — see ",
        term::hyperlink("https://example.com/docs", "the docs"));
}
```

`Styler` downgrades automatically: the same `rgb(...)` value
emits `38;2;r;g;b` on truecolor terminals, the nearest 6x6x6
cube index on 256-color, the nearest base-16 color on ansi16,
and nothing at all when piped / `NO_COLOR`'d. Call sites never
branch on capability.

## Canonical use — raw mode

```hale
fn read_one_key() -> Int {
    let raw = term::RawMode { };          // birth: termios raw
    if !raw.is_active() { return -2; }    // piped stdin — degrade
    return term::read_byte(5s);
    // scope exit → dissolve → termios restored
}
```

Terminal restore is structural, not best-effort: dissolve fires
at scope exit (m82 timing), the SIGTERM drain cascade reaches it
(F.4), and the stdlib guard registers a runtime `atexit` restore.
As of hale #106 every runtime panic path exits via `exit()`, so
panic, error, and normal return all restore the terminal.

Notes while raw mode is active:

- ISIG is off: **Ctrl-C arrives as byte 3**, not SIGINT. The
  caller owns the quit path.
- OPOST is off: `println`'s `\n` does not return the carriage.
  Use `term::write_raw` with explicit `\r\n` or cursor addressing.

## Color encoding

One `Int` axis (no parametric color type, per pond convention):
`-1` = terminal default, `0..255` = ANSI palette index,
`16777216 + (r<<16|g<<8|b)` = truecolor (build via
`term::rgb(r, g, b)`).

## Strong types (hale 0.55.1)

The color-depth vocabulary is the `@wire_case(snake)` enum
`term::ColorProfile` — `Console.profile` and `Styler.profile` take
it, not a magic Int:

| type | shape | where |
|---|---|---|
| `ColorProfile` | `@wire_case(snake)` enum `{ Auto, Ascii, Ansi16, Ansi256, TrueColor }` | `Console.profile`, `Styler.profile`, `detect_profile()`, `profile_name()`, `style_apply` / `style_prefix` / `fit_color` |

`ColorProfile::parse(s)` / `ColorProfile::name(v)` round-trip the
snake wire spelling (`auto`, `ascii`, `ansi16`, `ansi256`,
`true_color`), so an unknown profile cannot be constructed; `Auto`
resolves from the environment (`detect_profile()`) at apply time.
The old `PROFILE_*` Int consts are gone — pass the enum variant
(`ColorProfile::Ascii` for a `--no-color` flag).

## Files

- `term.hl` — std::term delegates + the `RawMode` guard
  (wraps `std::term::RawMode`, adds `is_active()`).
- `ansi.hl` — escape builders.
- `style.hl` — `Style` + `Styler` + downgrade math.
- `caps.hl` — profile detection.
- `console.hl` — the `Console` stylized printer.
- `examples/styles/` — capability report + swatches + downgrade
  ladder + raw-mode probe. Agent-runnable (degrades to plain
  text when piped; `FORCE_COLOR=1 COLORTERM=truecolor` shows
  the full output anywhere).
- `examples/report/` — Console demo: a stylized build report
  exercising title/rule/kv/step/success/warn/error/bullet.
  Agent-runnable.

## Verification

```bash
# library typechecks (codegen complains about no `fn main()`,
# which is expected for a lib seed)
hale build pond/term/

# demo — build then run
hale build pond/term/examples/styles/
./pond/term/examples/styles/styles
FORCE_COLOR=1 COLORTERM=truecolor ./pond/term/examples/styles/styles
```

Expected: a capability report (`profile: plain` when piped), the
attribute/palette/truecolor swatch sections, a 4-step downgrade
ladder for `rgb(255,135,0)` (`38;2;255;135;0` → `38;5;208` →
`38;5;11` → plain), and a raw-mode probe line (`-2` when stdin
is piped, `-1` timeout on a quiet tty).

## Relationship to pond/tui

`tui/` does NOT import this lib — by choice since 2026-06-12
(the G34 two-hop codegen break that used to force the
separation closed upstream in WS3.4). Both sit on the same
`std::term` primitives since hale #108–#110, so the only
duplication is a few frozen escape-string fragments; collapsing
them was evaluated and declined because the import would force
tui consumers to vendor term too, and the Styler's
String-returning surface doesn't fit tui's per-cell
builder-append renderer (see `FRICTION.log
§ glue-duplicated-from-term`). Apps that just want color/styled
*output* (logging, CLI reports) take `term/`; full-screen
interactive apps take `tui/`.
