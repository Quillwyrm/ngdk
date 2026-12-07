# HiDPI support

Implementation proposal based on `hdp disc.pdf`, `dpis.pdf` and the subsequent decisions about monitor transitions, fractional scaling, public queries and failure handling.

**Status:** implemented in `ngdk/`. The maintained public API is described in the [reference](../../docs/ref/api_ref.md). Retina, fractional scaling and monitor transitions still require hardware validation.

The later [integer window-size request refinement](WINDOW_SIZE_REQUESTS.md) supersedes the floating-point `init` and `set_window_size` parameters described below. The [fixed-width refinement](TEXT_PIXELS_AND_INTEGER_WIDTHS.md) further establishes `[2]i32` for these requests and native dimension/position APIs. Fractional size queries and the DPI conversion rules remain in effect.

That refinement also supersedes the normalized glyph cache described below: cached metrics and private text geometry now use font pixels. Public metrics and measurements remain in drawing units.

The current [source](../../ngdk/), [AGENTS.md](../../AGENTS.md), [error conventions](../../docs/error%20conventions.md) and [review checklist](../../docs/review%20checklist.md) govern the implementation. Choices introduced here are collected in the final inference list.

## Contract

NGDK handles display density; the application handles layout.

Automatic DPI handling starts enabled. Window drawing, client-area dimensions, mouse positions and text measurements use DPI-independent units. A 100 by 40 rectangle occupies 150 by 60 output pixels at display scale 1.5, before application transforms.

Request a high-density framebuffer on every initialization. Use SDL's window display scale for automatic compensation. Pixel density alone does not account for Windows content scaling. This coordinate policy follows LÖVE's desktop model; its implementation here uses SDL's existing 2D renderer. [SDL high-DPI model](https://wiki.libsdl.org/SDL3/README-highdpi), [LÖVE coordinate conversions](https://github.com/love2d/love/blob/main/src/modules/window/sdl/Window.cpp#L1256-L1339).

`set_auto_dpi(false)` selects physical-pixel window coordinates, nominal font rasterization sizes and window renderer scale one. Native window/input conversion still applies where the platform uses different units. Disabling automatic handling preserves the high-density framebuffer.

Changing the mode leaves the actual window dimensions unchanged. SDL and the OS own resizing during monitor transitions. NGDK follows the resulting dimensions and display scale, without retaining a desired client size or trying to restore one.

Scale factors, positions and text metrics remain `f32`. Round when requesting native integer window dimensions. Drawing and measurement agree at the current density; identical text layout across densities is not required.

## Public surface

Proposed signatures use reference notation. Window-size arguments retain `#no_broadcast` in the implementation.

```text
init(title: string, window_size: [2]f32, window_flags: sdl.WindowFlags = {}, allocator: mem.Allocator = context.allocator)

set_auto_dpi(enabled: bool)
window_size() -> [2]f32
window_pixel_size() -> [2]int
window_dpi_scale() -> f32
set_window_size(size: [2]f32)

font_height(font: ^Font = nil) -> f32
font_ascent(font: ^Font = nil) -> f32
font_descent(font: ^Font = nil) -> f32
font_line_skip(font: ^Font = nil) -> f32
glyph_metrics(codepoint: rune, font: ^Font = nil) -> (min_x: f32, max_x: f32, min_y: f32, max_y: f32, advance: f32)
```

`set_auto_dpi` is a state setter with no return value. Passing the current mode is a no-op. A real mode change applies immediately, including font cache invalidation when the effective scale changes.

The window dimension changes are proposed API refinements. Float output preserves fractional drawing-unit dimensions. Float inputs allow callers to pass those dimensions back without converting them to integers first. Existing calls using untyped literals such as `{800, 600}` keep their form; callers holding `[2]int` sizes need explicit conversion.

`mouse_position`, `window_to_local` and `local_to_window` retain their signatures and adopt the public window units defined here. Text measurement procedures already return floats. Font loading still accepts a fixed nominal point size.

## Units and ownership

| Value | Units |
|---|---|
| Window drawing coordinates | DPI-independent units when enabled; physical pixels when disabled |
| `window_size`, `set_window_size`, initial client size | Public window units |
| `window_pixel_size` | Actual window client-area pixels |
| `window_dpi_scale` | Pixels per public window unit |
| `mouse_position`, window endpoints of coordinate conversions | Public window units |
| Font metrics, text dimensions, letter/line spacing and wrapping width | Local drawing units, before application transforms |
| Texture dimensions, upload regions and source rectangles | Texture pixels |
| Render-target creation dimensions | Texture pixels |
| Clipping rectangles | Existing viewport-relative SDL drawing coordinates on their target |
| Desktop window position | Native desktop coordinates |
| Native SDL event contents and native font queries | Native units |

At scale one, ordinary window drawing units are pixels. On a texture target, local drawing coordinates continue using that target's SDL configuration; automatic DPI compensation changes only the window's renderer scale.

A sprite's intrinsic texture size remains its default local drawing size. A 32 by 32 texture therefore occupies 64 by 64 output pixels when drawn normally to a window at scale two. Bitmap assets are not resampled or assigned new dimensions by this feature.

## Retained data

### Window

Add two fields to the existing private `Window` value:

```odin
auto_dpi:  bool,
dpi_scale: f32,
```

`auto_dpi` records whether NGDK manages the window renderer's DPI scale and font rasterization. `dpi_scale` is the effective factor already applied to both. It is one in disabled mode, even if SDL reports a larger native display scale.

The applied factor must be retained: a new SDL display scale can be visible before NGDK has resized its fonts. Reading the latest native value during layout would then interpret existing glyphs using the wrong factor. It also cannot be obtained from the current renderer scale when a texture target or manual renderer configuration is active.

Do not retain a second native-to-public window scale or cached client dimensions. Derive coordinate conversion from current SDL dimensions at the boundary where it is needed.

### Font and cached glyph

Add `size: f32` to `Font`, alongside its native handle. This is the original nominal point size supplied to the loader, including 16 for the built-in font. Retaining the original request avoids reconstructing it from an already scaled native font size.

Change the existing cached layout fields to floats:

```odin
CachedGlyph :: struct {
	min_x, max_x: f32,
	min_y, max_y: f32,
	advance:      f32,

	texture: ^sdl.Texture,
	src:     sdl.Rect,
}
```

The layout metrics are normalized drawing units. `src` and atlas insertion fields stay integer texture pixels.

All owned fonts use the same effective window DPI scale and are refreshed together. A per-font copy of `raster_scale` would duplicate `Window.dpi_scale`; this proposal omits it. This depends on the agreed single-resolution cache policy, including when drawing into texture targets.

Keep the current native handle, memory-source ownership, glyph map, shelf pages and captured texture filter. Font-wide metrics remain native queries followed by normalization; no additional cached height/ascent/line-skip fields are needed.

## Coordinate conversion

### Native window units versus public window units

Use the actual dimensions returned by SDL:

```text
native_size = SDL_GetWindowSize(window)
pixel_size  = SDL_GetWindowSizeInPixels(window)

native_to_public = pixel_size / native_size / applied_dpi_scale

public_point = native_point * native_to_public
native_point = public_point / native_to_public
```

The division is component-wise in `f32`. A small private `window_coordinate_scale() -> [2]f32` can own these two native queries and this conversion invariant. Its callers are mouse position, both coordinate conversions and window-size requests.

Using both actual axes follows LÖVE's conversion and avoids assuming that independently rounded framebuffer dimensions have exactly the same ratio. SDL's scalar pixel-density query itself uses the width ratio. Do not reconstruct actual pixel dimensions by multiplying native dimensions by a nominal density. [SDL dimension guidance](https://wiki.libsdl.org/SDL3/README-highdpi), [SDL 3.4.2 density query](https://github.com/libsdl-org/SDL/blob/release-3.4.2/src/video/SDL_video.c#L1731-L1749).

Examples, with matching sizes on both axes:

| Mode/display | Pixels per native window unit | Effective DPI scale | Native-to-public factor |
|---|---:|---:|---:|
| Automatic, ordinary display | 1 | 1 | 1 |
| Automatic, Retina | 2 | 2 | 1 |
| Automatic, Windows at 200% | 1 | 2 | 0.5 |
| Disabled, Retina | 2 | 1 | 2 |

The helper performs ordinary native queries and arithmetic without allocation. Its native window is valid under the existing initialized-package precondition. Do not add substitute dimensions or fallback scale values.

### Window dimensions

`window_pixel_size` queries `sdl.GetWindowSizeInPixels` into `[2]c.int` storage and returns the components as `[2]int`. It always describes the actual window client area, including while a texture target is selected. Do not derive it by multiplying or rounding public window dimensions. [SDL_GetWindowSizeInPixels](https://wiki.libsdl.org/SDL3/SDL_GetWindowSizeInPixels).

`window_size` obtains those actual pixel dimensions through `window_pixel_size`, converts them to `f32` and divides by `Window.dpi_scale`. It reports the actual client area in public units, including fractional values.

`window_dpi_scale` returns the retained `Window.dpi_scale`. This is NGDK's applied factor, rather than SDL's native display scale. It is one when automatic DPI handling is disabled, including on a Retina display. Both new queries require no additional state.

For a window whose client area is 1600 by 1200 pixels on a display with scale two:

| Query | Automatic DPI enabled | Automatic DPI disabled |
|---|---|---|
| `window_size()` | `{800, 600}` | `{1600, 1200}` |
| `window_pixel_size()` | `{1600, 1200}` | `{1600, 1200}` |
| `window_dpi_scale()` | `2` | `1` |

The pixel-size query provides dimensions for a full-resolution target:

```odin
target := gd.create_render_target(gd.window_pixel_size())
```

The DPI factor converts between public window units and pixels. For example, `1 / window_dpi_scale()` is one physical pixel expressed in window units. Camera zoom, application transforms and manual SDL renderer scales are additional factors in the final drawing size; this query does not include them.

`set_window_size` converts the requested public size to native window units using the inverse factor above. Round each component with `math.round`, then convert to `c.int` at `sdl.SetWindowSize`. Positive halfway values round upward. Keep the existing report-and-return failure policy and include the requested public dimensions in the diagnostic.

This is a request, not a promise that the OS accepts exactly those dimensions. Do not add a synchronization wait or a correction loop. Fullscreen and maximized requests follow SDL's existing behavior. [SDL_SetWindowSize](https://wiki.libsdl.org/SDL3/SDL_SetWindowSize), [SDL_GetWindowSizeInPixels](https://wiki.libsdl.org/SDL3/SDL_GetWindowSizeInPixels).

### Input and existing conversions

`mouse_position` keeps its direct `sdl.GetMouseState` query and multiplies the native result by `window_coordinate_scale()`. It does not depend on the current NGDK transform, viewport or texture target.

`window_to_local` converts its public input back to native window units, then keeps the existing SDL window-to-render conversion and inverse NGDK matrix. `local_to_window` keeps the forward matrix and SDL render-to-window conversion, then converts the native result to public units.

SDL 3.4.2's conversion procedures use the renderer's window view, even when a texture target is selected. Preserve that behavior. They cannot infer where an offscreen image will later be drawn in the window. [SDL conversion implementation](https://github.com/libsdl-org/SDL/blob/release-3.4.2/src/render/SDL_render.c#L2806-L2858).

Raw native events remain untouched. Mouse buttons, wheel deltas and keyboard input need no DPI changes. Desktop position setters and queries retain their native integer coordinates.

## Applying a DPI change

Introduce one private `apply_window_dpi(scale: f32)` operation. It owns the transition between effective scales: applying the window renderer scale, refreshing owned font rasters when necessary, and finally publishing the new applied factor.

Its control flow is:

1. Read the actual target through `sdl.GetRenderTarget` and assert its optional value to `^sdl.Texture`, as existing clipping code does.
2. If a texture target is active, select the window using native `sdl.SetRenderTarget`.
3. Apply `sdl.SetRenderScale(SDL_Renderer, scale, scale)` to the window.
4. Restore the saved texture target if there was one.
5. If `scale != Window.dpi_scale`, resize owned fonts and invalidate their old glyph caches.
6. Assign `Window.dpi_scale = scale` after those operations finish.

Both native target changes and scale installation follow the terminal failure policy described below. Do not publish a scale after a failed transition.

The temporary native target switch does not call the public `set_render_target`: its prohibition on changing targets inside a clipping scope applies to application drawing. No drawing occurs during this internal switch. Native per-target viewport, clip, scale and logical-presentation state are restored with the saved target; the NGDK clip stack and its owner stay untouched. SDL already retains separate view state per target. [SDL scale contract](https://wiki.libsdl.org/SDL3/SDL_SetRenderScale).

This immediate operation also keeps the window conversion procedures correct while an offscreen target is active. Deferring the window update until presentation would leave its scale inconsistent with the new font/input units in the meantime.

Do not place DPI work in ordinary target selection or every draw. A newly selected texture target keeps its own native configuration. Existing transforms, color, blend mode, text selection and clipping scopes retain their values through a DPI change.

## Initialization

Keep the existing initialization ownership and failure model. Establish DPI state before loading the default font:

1. Retain the supplied allocator and prepare the native window title as today.
2. Include `.HIGH_PIXEL_DENSITY` in the supplied window flags. Create the existing window/renderer pair using the rounded requested size as provisional native dimensions.
3. Initialize `Window` with `auto_dpi = true` and `dpi_scale = 1`. Preserve the existing initialization of input, graphics and text storage and SDL_ttf.
4. Query `sdl.GetWindowDisplayScale` and apply it through `apply_window_dpi`. `Text.fonts` is empty at this point.
5. Convert the original requested size into native window units using the now-established conversion. If it differs from the provisional size, make one `sdl.SetWindowSize` request. On native failure, report the requested dimensions and reason, then continue initialization using the actual client size.
6. Open the built-in font at `16 * Window.dpi_scale`, passing nominal size 16 to the font constructor. Keep its current selection, ownership and filtering policy.

Creating first makes the actual window's display and density available without duplicating SDL's display selection. The initial request can be asynchronous, constrained or denied; subsequent queries return actual dimensions. A failed resize does not invalidate the working window, renderer or DPI mapping. Finish the remaining setup without retrying the request. Startup flags retain their SDL meaning.

The existing default-font filter TODO stays in place. VSync, the retained allocator, native resource ownership and shutdown order retain their current contracts.

## Mode setter and events

### `set_auto_dpi`

Return immediately when `enabled == Window.auto_dpi`. For a real mode change:

1. Choose SDL's current window display scale when enabling, or one when disabling.
2. Call `apply_window_dpi`, even if the chosen factor equals the previous effective factor.
3. Publish `Window.auto_dpi = enabled`.

Applying the renderer scale on a mode change matters even when both factors are one: an application may have installed a manual native renderer scale while automatic handling was disabled. Enabling restores NGDK's chosen window scale. The font refresh itself remains conditional on an actual factor change.

The setter changes coordinate policy immediately without resizing the window or rewriting application transforms. Code that calls it can update its layout immediately. It does not manufacture native resize events.

While disabled, DPI events must not overwrite a subsequently chosen native renderer scale. Native-to-public conversion still derives from current window dimensions, so physical-pixel mouse/window queries continue working when pixel density changes.

### Window events

Extend `window_handle_event` after its existing window-ID check:

| Event | Work |
|---|---|
| `WINDOW_RESIZED` | Keep the existing resize transition flag. |
| `WINDOW_PIXEL_SIZE_CHANGED` | Mark the resize transition; when automatic handling is enabled, query and apply a changed display scale. |
| `WINDOW_DISPLAY_SCALE_CHANGED` | Mark the resize transition; when automatic handling is enabled, query and apply a changed display scale. |

Repeated notifications with the same applied factor do not rebuild fonts. No pending-event list or remembered desired size is necessary. The existing event callback runs after internal processing and receives the original event, with the updated coordinate policy already usable.

Marking the existing resize flag for output-pixel and display-scale changes gives layout code a coarse notification when dimensions or text measurements may have changed. It can also be true when the normalized client size stayed the same: newly rasterized font metrics may still require layout to be recalculated.

Do not call `SetWindowSize` in response to these events. Moving, maximizing, fullscreen changes and OS scaling can produce several related notifications; SDL's reported dimensions remain authoritative.

## Fonts

### Loading and ownership

Both file and memory loaders open the native font at `size * Window.dpi_scale`. The built-in font follows the same rule. Extend the existing private constructor to receive the nominal size:

```text
font_create(handle: ^ttf.Font, size: f32, source_io: ^sdl.IOStream = nil, source_bytes: []u8 = nil) -> ^Font
```

Store `size` before registering the completed font. The constructor still consumes the handle and any supplied source storage on success or failure. Keep existing file/stream cleanup, nil results and loader diagnostics. No font files are reopened for DPI changes.

`Font.handle` is still borrowed for native queries. Its native point size now reflects rasterization resolution rather than the nominal request. Applications must continue leaving native rasterization settings unchanged while using NGDK's cached glyphs.

### Metric acquisition

In `get_or_create_glyph`, query native metrics into ordinary `c.int` locals. Convert each successful result to `f32` and divide by `Window.dpi_scale` before storing the `CachedGlyph` record.

Keep the current canonical missing-glyph entry and native-glyph detection. An absent tab still receives four normalized space advances. No normalization is applied twice.

`glyph_gap` divides native pair kerning by the applied factor, then adds `Text.letter_spacing`. Additional letter spacing and line spacing are already drawing-unit values and are not divided or multiplied by DPI.

Public metric queries remain direct native queries, returning their normalized float results without populating NGDK's glyph cache. `font_has_glyph` remains unchanged.

### Existing layout and drawing

Keep the metrics-only `find_text_line` and accepted-line drawing flow. The unit change does not require a new layout algorithm:

| Existing work | Adjustment |
|---|---|
| Advance accumulation and prefix fitting | Consume the cached float advance directly. |
| Baselines and block height | Use normalized `font_ascent`, `font_height` and `font_line_skip` results. |
| Glyph image position | Add normalized bearings to the pen/baseline. |
| Glyph quad width and height | Convert `glyph.src.w/h` to floats and divide by the applied factor. |
| Atlas dimensions, shelf packing and uploads | Keep actual image pixels. |
| UV coordinates | Keep floating-point source-to-texture ratios, using actual texture pixels. |
| Wrapping width, alignment, origin and application transforms | Keep their current drawing-unit meaning. |

`measure_text_block` and `draw_text_block` can use the existing public font metric queries internally to share normalization, without introducing new metric wrappers. Remove the casts made redundant by float cached advances and bearings.

Measurement remains metrics-only. Drawing still acquires images only for accepted lines, then submits ordered texture runs. Geometry buffers and the reusable index prefix retain their current ownership and representation.

### Refreshing existing fonts

A private `resize_fonts_for_dpi(scale: f32)` in `text.odin` owns native font resizing and glyph-cache invalidation. It is called by `apply_window_dpi` only when the effective factor changes.

For each font in the existing `Text.fonts` list:

1. Call `ttf.SetFontSize(font.handle, font.size * scale)`.
2. After success, destroy that font's atlas textures.
3. `clear(&font.atlases)` and `clear(&font.glyphs)`, retaining the containers and their allocators.

SDL_ttf invalidates its own glyph cache on resizing; NGDK must separately release its uploaded images and normalized metrics. New glyphs are acquired lazily after the transition publishes the new factor. [TTF_SetFontSize](https://wiki.libsdl.org/SDL3_ttf/TTF_SetFontSize).

Font pointers, native handles, selected/default font references, source streams/bytes and texture filters survive the refresh. Container capacity can be reused. Atlas textures are released through SDL's normal texture lifetime operations; no extra submission queue or explicit flush layer is introduced.

All fonts are refreshed synchronously before the new factor is published. There is no application callback inside that transition and no public procedure can observe fonts at mixed resolutions during it.

### Rasterization limits

This uses the current bitmap glyph renderer and SDL_ttf's size behavior. Scaling a font changes pixel-grid rounding and hinting, which can slightly change normalized measurements. Measurement and drawing still share the same rules and current metrics.

The one cache per font follows the window's effective factor, even when drawing into a lower-resolution texture target. Such drawing downsamples the higher-resolution glyph images; it does not select another font cache. Pixel fonts can change appearance under fractional scaling. Exact pixel-grid appearance and identical metrics across densities are not promised.

The chosen rasterization resolution follows display density, not per-draw zoom or transform scale. Existing [font-cache research](FONT_CACHE_EXPLORATION.md) remains separate work.

## Failure behavior

Keep [the existing error policy](../../docs/error%20conventions.md). No new public success flags or fallback scales are needed.

| Operation | Failure handling and reason |
|---|---|
| Native window/renderer creation and initial renderer/font setup | Report and exit, as other essential initialization does. |
| Initial window-size correction | Report and continue initialization using the actual dimensions. The established drawing/input mapping remains usable. |
| Explicit `set_window_size` request | Report and return; existing native size remains authoritative. |
| Temporary target selection/restoration during DPI application | Report and exit, as existing target selection does. Continuing could direct later drawing to the wrong target. |
| Installing the window renderer scale | Report and exit. Continuing after partial native view-state changes would break the drawing/input contract. |
| Resizing an existing native font during a DPI transition | Report nominal size, requested scale and native reason, then exit. A partially refreshed set of fonts cannot use one coherent applied factor. |
| Loading a new font | Keep the current report-once and nil-result contract. |
| Later glyph acquisition and drawing | Keep current diagnostics and abandonment of the affected operation. |

The new scale and target checks have native failure paths under valid usage. In SDL 3.4.2, changing render scale updates view state and queues viewport/clip commands, which can fail to allocate. The transition terminates rather than building rollback. [SDL scale implementation](https://github.com/libsdl-org/SDL/blob/release-3.4.2/src/render/SDL_render.c#L3078-L3098).

Native size, scale and coordinate queries have an existing live-window/renderer precondition. Do not add guards for already-excluded invalid handles, clamp native display scale to one, or invent substitute dimensions. Ordinary target state and font pointers retain their existing lifetime rules.

Diagnostics describe the failed operation rather than a private invariant, for example:

```text
ngdk: could not apply window drawing scale 2: <native reason>
ngdk: could not restore the texture drawing target after changing display scale: <native reason>
ngdk: could not resize a size-16 font for display scale 2: <native reason>
```

Use the current immediate native error retrieval and stderr conventions. The setter returns nothing; terminal transitions require no new error object or recovery interface.

## SDL interoperability

With automatic handling enabled, NGDK owns the window's DPI renderer scale and its fonts' rasterization resolution. Applications configuring a fixed logical presentation or their own window renderer scale should disable automatic handling first. The disabled mode sets the window scale to one once; subsequent native settings survive ordinary DPI notifications.

Window dimensions and mouse positions still describe the client area in physical pixels in disabled mode. A manually configured logical presentation may use a different drawing space; the existing conversion procedures continue asking SDL to perform that mapping.

Texture-target scale, viewport, clipping and logical presentation remain target-specific. `create_render_target({320, 180})` still creates a 320 by 180 pixel image. Clipping uses SDL's native drawing-space scaling; no DPI multiplication belongs in `clip_begin` or `clip_end`.

Native SDL window sizes, input coordinates and font metrics can differ from NGDK's normalized values. Preserve raw callbacks and borrowed handles; document those unit boundaries instead of changing native events or resources.

## Source organization and documentation

| File | Work |
|---|---|
| `ngdk.odin` | Request high density, establish DPI state and initial dimensions before loading the scaled built-in font; pass nominal font size. |
| `window.odin` | Add mode/applied-scale fields, coordinate-scale calculation, DPI transition operation, public setter and queries, float sizing and event handling. |
| `input.odin` | Convert the direct native mouse-position result to public window units. |
| `graphics.odin` | Convert the two window-space endpoints around the existing SDL conversion calls. Ordinary drawing, targets and clipping keep their algorithms. |
| `text.odin` | Retain nominal font size, normalize metrics, adjust glyph geometry and refresh native fonts/caches. |

Keep the three proposed private operations near their owned data and before the public surface: `window_coordinate_scale`, `apply_window_dpi`, and `resize_fonts_for_dpi`. Their boundaries own a repeated coordinate rule, a coherent state transition, and text-resource invalidation respectively. Do not add per-field conversion helpers or a separate DPI state type/file.

During implementation, update the maintained API reference for the changed signatures, default coordinate policy, mode setter, pixel-size/applied-scale queries, resize notification meaning and normalized font metrics. Public source comments should remain short descriptions; detailed unit examples belong in the reference.

`notes/hidpi-notes.md` is older research: its claim that the default coordinate policy is undecided is superseded by this proposal. Mark or remove that stale statement when implementing. Historical milestone proposals are not the current API reference. This proposal does not update the implementation record or existing reference ahead of implementation.

## Verification boundaries

Writing this proposal requires source inspection, not a prototype or benchmark. Implementation can receive a focused library check and sample build after edits, plus visual review of every changed procedure. No permanent harness is part of this work.

Hardware-dependent observations remain necessary before claiming complete cross-platform validation: initial sizing on Retina and Windows fractional scaling, moving between displays, mouse/drawing alignment, enabled/disabled operation, and a DPI change while a texture target and clipping scope are active. Also inspect text with bearings/descenders and compare measurement to placement at the current density. Existing application drawing can exercise these cases; designing another test system is unnecessary.

## Inferred choices and proposals for review

The agreed behavior is the coordinate policy, automatic default, state setter, physical-pixel disabled mode, OS-owned monitor resizing, float calculations and density-specific text-layout agreement. The follow-up discussion also establishes both public queries, the broader resize notification and report-and-continue handling of the initial size correction. The following are implementation recommendations introduced or made more specific here:

1. **Float window signatures.** Change the getter, setter and initialization size to `[2]f32`. The getter change was previously recommended; extending float input to both requests keeps the boundary consistent. This is a public type change requiring review.
2. **Two retained window fields.** Keep only the automatic-mode flag and applied factor; derive coordinate conversion from actual native/pixel dimensions instead of retaining `window_scale`.
3. **Per-axis conversion.** Use actual X/Y dimension ratios, following LÖVE, rather than assuming one scalar pixel-density ratio covers fractional framebuffer rounding exactly. Centralize this repeated boundary in `window_coordinate_scale`.
4. **One retained nominal font size.** Add `Font.size`, and omit per-font raster-scale and font-wide metric caches. All owned fonts use the single applied window factor.
5. **Immediate target-preserving application.** Temporarily select the native window target, install its scale and restore the previous target, including inside an existing clip scope. Do not defer until presentation.
6. **Initial size request.** Create the existing native pair first, then issue at most one converted resize request if necessary. Do not wait for it or keep retrying after failure, OS constraints or monitor changes.
7. **Rounding.** Use `math.round` before converting outgoing native dimensions to `c.int`; retain fractional query results. Do not add clamping or representability checks beyond established native usage.
8. **Idempotent mode setter.** Repeating the current boolean does nothing. A real mode change establishes the renderer scale even when the effective factor remains one; fonts refresh only if the factor changes.
9. **Retained cache capacity.** Destroy obsolete atlas textures, clear the glyph/page containers and keep their allocations for reuse. Preserve the loaded font's selected filtering.
10. **Terminal transition failures.** A failed scale application, target restoration or live-font resize terminates with a contextual diagnostic. This applies the existing essential-invariant policy without inventing rollback or public status results.

Implementation references were checked against the installed official Odin `vendor:sdl3` and `vendor:sdl3/ttf` bindings, `core:math` rounding, and runtime map/dynamic-array clearing. Native implementation details above use SDL 3.4.2 and SDL_ttf 3.2.2, matching the project's current binaries.
