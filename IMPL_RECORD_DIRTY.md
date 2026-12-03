# Implementation record

Current implementation and deliberate limits. Source is authoritative. [VISION.md](VISION.md) describes the project's purpose; [error conventions.md](<error conventions.md>) records the failure policy.

## Source layout

All production source belongs to one Odin package, `gdl`, in the `gdl/` directory.

| Source | Responsibility |
|---|---|
| [gdl/gdl.odin](gdl/gdl.odin) | Owned native window/renderer, renderer settings, diagnostics, timing, event coordination and lifetime |
| [gdl/input.odin](gdl/input.odin) | Logical key identifiers and translation, input state, event handling and queries |
| [gdl/graphics.odin](gdl/graphics.odin) | Drawing state, transforms, texture loading/drawing, coordinate conversion, clearing and presentation |

The package uses Odin's `vendor:sdl3` and `vendor:sdl3/image` bindings. Applications need the corresponding SDL3 and SDL3_image runtime libraries. The package itself has no executable entry point:

```powershell
odin check gdl -no-entry-point
```

A small interactive example, its assets and build/run instructions live in [test/](test/README.md).

## Runtime and ownership

- One window and renderer, used on the main thread. Call `init` before package operations and `shutdown` after finishing SDL work.
- `init(title, window_size, window_flags = {})` creates the native pair and establishes fresh input, timing, identity transform, white draw color and normal alpha blending. VSync is enabled through SDL's native or simulated presentation pacing. Texture filtering starts at SDL's linear default.
- Public `Window` and `Renderer` handles are borrowed for native interoperability. GDL owns their lifetime; callers must not replace or destroy them.
- `shutdown` frees retained text storage, destroys the renderer and window, clears the handles and calls `sdl.Quit`. Renderer destruction also frees its remaining textures. Repeated inactive shutdown is harmless; a later initialization establishes fresh state.
- Application code owns its loop, simulation, game data and draw order. The ordinary sequence is `update`, application logic, explicit `clear`/drawing and `present`.

`set_vsync(enabled: bool)` configures SDL's on/off presentation pacing. It returns nothing; SDL supplies native or simulated pacing for the enabled case. Other synchronization intervals remain accessible through native SDL calls.

`set_default_texture_filter(mode: sdl.ScaleMode)` accepts `.NEAREST`, `.LINEAR` or `.PIXELART` and returns nothing. It changes filtering for subsequently created textures; existing textures keep their mode. Both settings live in SDL's renderer, with no duplicated GDL state. Initialization retains native SDL window flags and the linear filtering default.

`update(event_handler = nil)` samples elapsed time, resets transient input, polls events, processes supported input and close requests, forwards each event, then samples held mouse buttons. It returns false after a native quit request or a close request for GDL's window. The request remains recorded until reinitialization; returning false does not destroy resources.

`Runtime` is a private anonymous package value holding `quit_requested`, `last_update_ns: Maybe(u64)` and `delta_time`. Initialization clears the value; an absent timestamp identifies the first update without a separately maintained boolean.

`delta_time()` returns `f32` seconds between update starts. The first update reports zero. Integer nanosecond timestamps are subtracted before floating-point conversion; elapsed time is not clamped. Presentation waits contribute to the next interval. The caller's temporary allocator is left alone.

The optional event handler is an ordinary Odin procedure passed to that update, not retained. It receives every native event in order after GDL handles its part. The event and referenced data are borrowed for the call. Copy data before retaining it. Read completed input after update returns; do not poll recursively, call update recursively or destroy the environment inside the handler.

## Input

`Input` is a private anonymous package value with flat fields. Keyboard state uses four fixed `[Key]bool` arrays: held, initial press, release and OS repeat. The dense public enum represents logical keys; a direct switch translates SDL keycodes. Unsupported codes leave `UNKNOWN` unset and remain available through the native handler.

`key_down`, `key_pressed`, `key_released` and `key_repeated` are separate, non-consuming queries. Pressed excludes repeats; repeated excludes the initial press. A press and release processed in one update both remain observable even though the final held state is false. Several repeats produce one true flag, not a count.

Focus loss and keymap changes clear held keys while preserving collected transitions. Clearing on a layout change prevents an old logical key remaining held when its release uses the new layout's keycode. This cancels recorded holds; subsequent repeat events can establish them again.

Mouse held/pressed/released state uses three `u32` masks with native bit positions. Public queries accept integers 1 through 32: 1 left, 2 right, 3 middle, then native numbering. The shared conversion checks the public range and swaps 2/3. Native events outside the mask's representable range are forwarded without entering these masks. Actual button delivery depends on the platform and device.

`mouse_position()` reads SDL's cached window-relative position directly. Pass it through `window_to_local` for transformed input. `mouse_wheel()` returns accumulated fractional movement in SDL's reported direction. Held mouse state is sampled from SDL after polling; edges come from events.

`start_text_input()` enables committed UTF-8 input and returns false with a diagnostic if native activation fails. `stop_text_input()` disables collection without discarding text already collected. SDL owns activation state, including changes made through direct native calls.

`text_input()` borrows the current update's complete concatenated text. The string is valid until the next update begins or shutdown; reading does not consume it. Application code owns editing and any retained copy. Composition/editing events remain available through the native handler.

Text uses one reusable dynamic byte buffer. Initialization captures `context.allocator`; its allocator and storage must remain usable until shutdown. Each update resets length while retaining capacity. Growth occurs only when needed, with no fixed byte ceiling or truncation. No frame allocator is involved.

Frame clearing addresses transient `Input` fields individually. Held state and the allocation in `Input.text_buffer` persist across updates. Shutdown frees that buffer and clears its descriptor.

One update defines one input interval. The application decides how zero, one or several simulation steps use that interval's results.

## Graphics

`Gfx` is a private anonymous package value with flat fields for color, blend mode, transform stack and active depth. `MAX_TRANSFORM_DEPTH` remains a separate compile-time constant defining stack capacity. Initialization establishes white color, normal blending and identity at the root entry.

`load_texture(path)` uses SDL_image with the owned renderer and temporary path conversion. It returns a native texture or reports and returns nil. Callers may release textures through `sdl.DestroyTexture`; remaining textures are released with the renderer. Filtering inherits SDL's native default.

`draw_texture` and `draw_texture_region` use native texture handles, ordinary `[2]f32` positions and trailing scale, rotation and normalized-origin defaults. Regions are positive in-bounds pixel rectangles. Position locates the origin; default origin zero is top-left and scalar `0.5` is center. Scale and origin accept scalar broadcasting; positions do not. Rotation is in radians. Nil textures draw nothing.

Per-draw placement is `T(position) * R(rotation) * S(scale) * T(-origin * size)`, followed by the current scope transform. Four transformed vertices and six indices are submitted through SDL geometry drawing. Whole textures use the same region-drawing path.

`set_draw_color(sdl.Color)` stores normalized RGBA for vertex tint. Geometry ignores native texture color/alpha modulation. `set_blend_mode` accepts SDL's predefined blend modes; each draw applies the selected mode to its texture, which remains observable to later native draws.

Transforms use a fixed stack of affine 3x3 `f32` matrices with column vectors. Root is identity initially. `transform_begin` inherits the current matrix; `transform_end` restores its parent. Up to 32 scopes may be nested above root. Color and blend mode are independent of scopes.

`transform_translate`, `transform_rotate` and `transform_scale` accumulate by postmultiplication, so call order matters and translation follows the current local axes. Scalar scale broadcasts. Negative scale mirrors and zero scale is valid for drawing. Root changes persist across updates and presentation.

`local_to_window` and `window_to_local` combine the active scope with SDL's current window/render coordinate mapping. They exclude per-draw placement. Reverse conversion requires invertible mappings; zero scope scale triggers an actionable invariant diagnostic.

`clear(color)` clears the whole current rendering target independently of GDL's transform, tint and blend mode. It leaves GDL's selected draw color unchanged and sets native renderer draw color to the clear color. `present()` presents the window without resetting drawing state; restore the window target after native texture-target drawing before presenting.

## Failure conventions and current limits

Essential startup failure reports to stderr and exits with status 1. Earned programming checks use `ensure`, including transform scope misuse, singular reverse conversion and invalid public mouse button numbers.

Texture loading and text activation report operational failure and return nil/false. `get_error()` borrows the explanation from shared SDL error storage; retrieve it immediately after failure and copy it before retaining it across later SDL/GDL calls. Nil texture consumption is a supported no-op. Geometry and clear submission failures report and continue. Text-buffer growth failure is terminal so partial committed text is not published.

Native results are checked according to actual failure conditions, not uniformly because they return booleans. On the valid window renderer, SDL 3.4.2 handles VSync intervals 0/1 and directly stores the texture-filtering default. These setters do not expose failure results. `RenderPresent` does not propagate the backend presentation result through its boolean.

Current functionality covers runtime coordination, keyboard/mouse/committed text input, textures and transforms. Font/text rendering, shapes, gamepads, audio, window queries, frame limiting and HiDPI policy are not implemented. [EXPLORATION.md](EXPLORATION.md) retains the future discussion topics.

## Validation

`odin check gdl -no-entry-point` passes. A temporary run using SDL's dummy video driver and software renderer exercised synthetic input transitions, callback ordering, repeat separation, mouse numbering through button 32, text exceeding 4096 bytes, timing, shutdown/reinitialization, coordinate conversion and texture drawing with pixel readback. PNG asset loading, linear filtering and enabled VSync were also confirmed with only the two core SDL DLLs present. Scratch sources and executables were removed.
