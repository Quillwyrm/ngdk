# Integer window-size requests

**Status:** implemented. The library check and hello example build pass.

The later [native font pixels and fixed-width dimensions refinement](TEXT_PIXELS_AND_INTEGER_WIDTHS.md) supersedes the machine-sized integer signatures below with `[2]i32`. Whole-unit requests, floating-point size queries and the DPI conversion rules retain their meanings.

Based on the final numeric-type discussion, the current [source](../../ngdk/), [AGENTS.md](../../AGENTS.md), [error conventions](../../docs/error%20conventions.md) and [review checklist](../../docs/review%20checklist.md).

## Contract

Window creation and resizing accept whole dimensions in public window units. The actual available drawing area remains a floating-point measurement.

Change only these two size parameters from `[2]f32` to `[2]int`:

```text
init(title: string, window_size: [2]int, window_flags: sdl.WindowFlags = {}, allocator: mem.Allocator = context.allocator)
set_window_size(size: [2]int)
```

Keep `#no_broadcast` on both size parameters in the implementation.

`init` requests DPI-independent dimensions. `set_window_size` requests dimensions in the current public window units: DPI-independent units with automatic DPI enabled, physical pixels with it disabled. SDL and the window system may round or constrain the resulting native dimensions.

```text
window_size() -> [2]f32
window_pixel_size() -> [2]int
```

These queries retain their current meanings. `window_size` reports the unrounded drawing extent; `window_pixel_size` reports actual client-area pixels. Do not retain the requested dimensions or substitute them for the measured result.

Clipping retains `sdl.Rect`. Drawing, mouse coordinates, font metrics, glyph caching, DPI handling and pixel snapping keep their existing contracts.

## Implementation

### Initialization: `ngdk/ngdk.odin`

Change the size parameter to `[2]int`. The initial native size can then be constructed directly:

```odin
initial_size := [2]c.int{c.int(window_size.x), c.int(window_size.y)}
```

Remove the initial `math.round` calls: the input already contains whole values.

After establishing the window's DPI scale, retain the existing native-coordinate conversion, explicitly converting the request for that calculation:

```odin
native_size := cast([2]f32)window_size / window_coordinate_scale()
requested_size := [2]c.int{c.int(math.round(native_size.x)), c.int(math.round(native_size.y))}
```

This rounding remains necessary because DPI conversion can produce fractional native dimensions even from an integer request. Keep the existing comparison with `initial_size` and the initial resize request.

Use `%d` for the requested dimensions in the initial-resize diagnostic. Keep the existing initialization failure behavior.

### Resizing: `ngdk/window.odin`

Change `set_window_size` to accept `[2]int`. Its native-size calculation becomes:

```odin
native_size := cast([2]f32)size / window_coordinate_scale()
```

Keep rounding the converted components when passing them to `sdl.SetWindowSize`. Use `%d` for the public integer dimensions in its diagnostic. A failed resize continues to report and return.

Keep the conversion at each request site. This adds no state, allocation, helper, guard or public failure result.

## Callers and reference

- Existing literal calls such as `init("Game", {640, 360})` retain their form. Stored `[2]int` dimensions become directly usable.
- Callers supplying `[2]f32` dimensions must choose an explicit integer conversion. Do not add a float overload to preserve the old signature.
- Update the signatures in `docs/ref/runtime.md` and `docs/ref/window.md`. Explain whole-unit requests while preserving the description of the unrounded `window_size` result.
- Keep source tooltip comments brief; identify size requests as whole public window units.
- During implementation, add a short note to `notes/proposals/HIDPI_SUPPORT.md` that this proposal supersedes its floating-point request parameters. Its fractional output and coordinate-conversion rules still apply.

The hello example already uses an untyped size literal and needs no source change for this refinement. Leave the implementation record unchanged.

## Verification

Check the library, rebuild `hello_gdkl/hello_ngdk.exe` and review both changed procedures for layout and clarity. No new test suite or harness is needed.

## Inferred implementation choices

1. Convert each request vector to `[2]f32` within its existing native-size expression, retaining the current conversion and rounding policy.
2. Note the superseded input types in the earlier HiDPI proposal rather than rewriting its historical implementation description.

The two integer request parameters, floating-point size query and unchanged clipping/text contracts are settled decisions.
