# API refinements and pixel snapping

**Status:** implemented in the package, API reference and hello example. The library check and example build pass. Temporary rendering checks were removed after inspection.

Based on `asdfhfdoob.pdf`, `pixd.pdf` and the subsequent decisions about individual line placement, the current [source](../../ngdk/), [AGENTS.md](../../AGENTS.md), [error conventions](../../docs/error%20conventions.md) and [review checklist](../../docs/review%20checklist.md).

The public behavior is settled. This proposal describes the data and placement calculations needed to implement it. Implementation choices beyond the discussion are collected at the end.

## Public surface

```odin
Color   :: sdl.Color
Texture :: sdl.Texture
```

```text
key_down(keys: ..Keycode) -> bool
key_pressed(keys: ..Keycode) -> bool
key_released(keys: ..Keycode) -> bool
key_repeated(keys: ..Keycode) -> bool

elapsed_time() -> f64

set_pixel_snapping(enabled: bool)
set_text_pixel_snapping(enabled: bool)
```

Ordinary application code can declare `gd.Color` and `^gd.Texture`, query alternative keys in one call, and obtain elapsed seconds without importing SDL. Direct SDL use remains compatible with the same resources and values.

## Data and ownership

| Refinement | Retained data |
|---|---|
| Native aliases | None; these are the existing SDL types. |
| Variadic keyboard queries | None; read the existing keyboard arrays. |
| Elapsed time | None; read SDL's clock. |
| General snapping | One `pixel_snapping: bool` field in `Gfx`, initialized to `false`. |
| Text snapping | One `pixel_snapping: bool` field in `Text`, initialized to `true`. |
| Per-line placement | One reusable dynamic array in `Text`, retaining vertex boundaries and local line origins for the current draw. |

Use `Runtime.allocator` for the line array, alongside the existing geometry buffers. Initialize it during `init`, clear its used length before each text draw and delete it during shutdown. Its capacity is reusable; its entries describe only the current draw. Native renderer configuration is queried into drawing-time locals. Font ownership and caches remain as implemented.

## Native aliases

Declare `Color` and `Texture` above the state section in `graphics.odin`, under a short public-types section.

These are aliases, without `distinct`, another struct or a handle wrapper. `Texture` names the native texture type; resources are still passed as `^Texture`.

Use the names consistently in the public graphics surface:

- `set_draw_color` and `render_clear` take `Color`.
- Texture loading and creation return `^Texture`.
- Drawing, uploading, destruction and target selection take `^Texture`.
- `update_texture` takes `[]Color`.

Use them for the corresponding private fields and procedures too, including cached glyph textures and `Text.quad_textures`. Native procedure names and genuinely different types, such as `sdl.FColor`, remain explicit. Change the upload diagnostic's `[]sdl.Color` spelling to `[]Color` with its signature.

The aliases introduce no conversion, allocation, resource tracking or alternative lifetime. Do not extend this into a general SDL re-export pass. Rectangle aliases remain a separate decision.

Odin's installed `core/math/rand/rand.odin` uses the same alias form for native runtime types.

## Variadic keyboard queries

Replace the single-key parameter on each existing keyboard query with `keys: ..Keycode`.

Each query reads its corresponding array and returns as soon as a matching key is found:

```odin
key_down :: proc(keys: ..Keycode) -> bool {
	for key in keys {
		if Input.key_down[key] {
			return true
		}
	}
	return false
}
```

Apply that direct loop to `Input.key_pressed`, `Input.key_released` and `Input.key_repeated` in their existing procedures. The repeated code is small and exposes which state each query reads; it does not warrant a generic query helper.

The contract is ANY:

- Return true if at least one supplied key satisfies that query.
- Return false for no arguments, naturally through the loop.
- Keep single-key calls working with the same meaning.
- Preserve independent press, release and repeat flags. Queries do not consume them.

This changes query aggregation, not event processing or retained input data. It adds no application-owned binding table or library-owned allocation. Odin's typed variadic arguments are documented in the installed `examples/demo/demo.odin`, under `variadic_procedures`.

```odin
if gd.key_down(.LEFT, .A) { position.x -= step }
if gd.key_down(.LEFT_CTRL, .RIGHT_CTRL) && gd.key_pressed(.S) {
	// Application save operation.
}
```

The modifier spelling above follows the actual `Keycode` enum. The PDF's `.LCTRL` and `.RCTRL` example does not.

## Elapsed time

Add `elapsed_time` alongside `delta_time` in `ngdk.odin`:

```odin
elapsed_time :: proc() -> f64 {
	return f64(sdl.GetTicksNS()) / sdl.NS_PER_SECOND
}
```

Its result is seconds on SDL's continuously running initialization clock, including fractional seconds. It is independent of `update`, and does not represent accumulated simulation time or pause when game logic pauses. Do not add an NGDK start timestamp or update-time accumulator. [SDL clock contract](https://wiki.libsdl.org/SDL3/SDL_GetTicksNS)

Convert the native count to `f64` before division. Keep this public result in `f64` so a long-running clock retains useful fractional precision. `delta_time` remains `f32` for frame calculations.

No failure branch is needed for a timer query that returns its value directly.

## Pixel snapping

### State and public contract

Add `pixel_snapping: bool` to both `Gfx` and `Text`. Initialize `Gfx.pixel_snapping` to false and `Text.pixel_snapping` to true.

```odin
set_pixel_snapping :: proc(enabled: bool) {
	Gfx.pixel_snapping = enabled
}

set_text_pixel_snapping :: proc(enabled: bool) {
	Text.pixel_snapping = enabled
}
```

| Drawing operation | Snapping enabled when |
|---|---|
| `draw_texture`, `draw_texture_region`, `draw_rect` | `Gfx.pixel_snapping` |
| `draw_text`, `draw_text_wrap` | `Gfx.pixel_snapping || Text.pixel_snapping` |

Text snapping is disabled only when both settings are false. When both are true, apply one correction per line, not a general block correction followed by another text correction.

The settings persist across frames and transform scopes, like the other drawing settings. Each setter assigns its field directly. There is no getter or extra public draw argument.

### Placement rule

Calculate ordinary placement first, including the current transform, per-draw rotation and scale, normalized origin and text alignment. Then snap that placement to the active target's physical pixel grid.

Move a texture or rectangle as one unit. Move each text line as one unit. Do not independently round vertices or glyph positions. Preserve shape dimensions, relative glyph positions within each line, wrapping calculations and measurements. The application's position and transform-stack values remain unchanged.

Apply this uniformly under rotation, shear and positive, negative or zero drawing scale. There is no axis-alignment test or rotation exception. Snapping changes translation; it does not make rotated edges or fractional scaling pixel-perfect.

Independent line corrections can slightly change visible separation between lines. For example, a 19.5-pixel baseline interval can produce alternating 20- and 19-pixel intervals. Layout spacing and measurement still retain the requested values.

Filtering remains independent. Keep the general font filter linear and preserve the current glyph padding. Native SDL drawing, coordinate conversions, clipping and texture uploads are not changed by these drawing settings.

### Active-target pixel mapping

The combined drawing matrix produces SDL drawing coordinates. Read the selected target's native rendering configuration when snapping is used; do not retain another copy in package state.

1. Read the explicit drawing scale through `sdl.GetRenderScale`.
2. Read logical dimensions and mode through `sdl.GetRenderLogicalPresentation`.
3. If logical presentation is enabled, read its destination rectangle through `sdl.GetRenderLogicalPresentationRect` and multiply each explicit axis scale by `destination_dimension / logical_dimension`.

These queries describe the active target. The calculation therefore covers the window, texture targets and native logical presentation without a separate window/texture policy branch. Window DPI compensation already appears in its explicit renderer scale; do not substitute `Window.dpi_scale` or multiply by it again. [Active-target scale](https://wiki.libsdl.org/SDL3/SDL_GetRenderScale), [logical presentation state](https://wiki.libsdl.org/SDL3/SDL_GetRenderLogicalPresentation)

Match SDL's handling of collapsed axes: a nonpositive logical dimension contributes a zero logical scale. A zero effective axis scale needs no placement correction. Do not divide by zero, substitute scale one or report an error for the collapsed axis. SDL 3.4.2 stores explicit zero scales directly and derives logical scale this way. [Explicit scale](https://github.com/libsdl-org/SDL/blob/release-3.4.2/src/render/SDL_render.c#L3078-L3119), [logical scale](https://github.com/libsdl-org/SDL/blob/release-3.4.2/src/render/SDL_render.c#L2716-L2721)

SDL applies viewport and logical-presentation translation through an integer pixel viewport origin. That integer offset does not change alignment to the pixel grid, so the correction only needs the effective scale. Do not use `RenderCoordinatesToWindow`: it maps through the window's main view even when a texture target is selected. [Pixel viewport](https://github.com/libsdl-org/SDL/blob/release-3.4.2/src/render/SDL_render.c#L394-L407), [window conversion](https://github.com/libsdl-org/SDL/blob/release-3.4.2/src/render/SDL_render.c#L2835-L2858)

For each noncollapsed axis, the calculation is:

```text
output_position = render_position * pixel_scale
render_correction = (round(output_position) - output_position) / pixel_scale
```

Use `core:math` rounding. At scale 2, a half-unit drawing position already maps to an output pixel. Snapping to whole drawing units instead would move it unnecessarily. A low-resolution texture target uses that texture's pixel grid; its eventual enlargement is a separate draw with its own placement and filtering.

### Shared operations and ordinary drawing

Keep `calculate_draw_transform` responsible for its existing mathematical placement. Do not make it snap unconditionally from global state: text needs line-specific corrections, and its setting can differ from general drawing.

Two shared private operations have concrete roles:

```text
render_pixel_scale() -> [2]f32
pixel_snapping_offset(point: [2]f32, pixel_scale: [2]f32) -> [2]f32
```

The first owns the native mapping calculation above. The second owns rounding and the collapsed-axis rule, returning a correction in SDL drawing coordinates. Texture, rectangle and text drawing share both rules. These are repeated placement operations, not a generalized snapping system.

In `draw_texture_region` and `draw_rect`, calculate the existing combined matrix. When general snapping is enabled, obtain the output scale, calculate the correction for the matrix's translation and add that correction to its translation. Generate the corners from the resulting matrix. `draw_texture` continues using `draw_texture_region`.

For these draws, the snapped point is transformed local `{0, 0}`, after the normalized origin offset. For an unrotated draw this is its local top-left, even when the supplied anchor is its center. Center anchoring is therefore allowed to move by the small correction needed to align that top-left.

Read native pixel scale once per snapping draw and reuse it for that draw's corrections. With snapping disabled, skip the queries and corrections. The current fractional placement path remains intact.

### Per-line text data

`draw_text_block` currently builds accepted lines while discovering the complete block dimensions. Those dimensions are needed to apply the block origin. Retain each line's vertex boundary and placement point until that final placement stage:

```odin
lines: [dynamic]struct {
	vertex_end: int,
	pos:        [2]f32,
},
```

This anonymous array belongs beside `Text.vertices` and `Text.quad_textures`. `vertex_end` is an exclusive index. The preceding entry's end, or zero for the first entry, gives the start. Store indices rather than slices or pointers because the vertex array can grow while later lines are built.

The proposed line reference point is its layout top-left, before the block-wide alignment offset and block transform:

```text
line.pos = {-alignment * line_width, line_index * line_step}
```

It excludes ascent and glyph bearings: it represents the line's layout placement, not the first visible glyph or its ink bounds. This specific reference point is an implementation choice listed below.

Record each planned line when snapping is active. Empty lines have an unchanged vertex boundary and still contribute to block height. With snapping inactive, do not append line records. Clear the array at the beginning of either path so a failed or previous draw cannot leave entries in use.

The array earns its storage because origin-aware correction must wait until block size is known. It does not retain source byte ranges, duplicate glyph data or require another layout pass.

### Text control flow

Keep `find_text_line`, metric acquisition, glyph uploading and ordered texture submission as implemented. Extend `draw_text_block` directly:

1. Clear the per-draw buffers and determine whether either snapping setting is enabled.
2. Plan each line and build its accepted glyph quads as now, including its alignment offset. When snapping is active, append its final vertex boundary and local layout origin.
3. Finish the block dimensions and calculate the complete `text_to_render` matrix using the existing position, scale, rotation and normalized origin.
4. If snapping is active, query the effective pixel scale once. For each recorded line, add the existing block alignment offset to its reference point, transform it, and calculate one correction.
5. Transform that line's vertices with the same matrix and block alignment offset, then add its correction uniformly. If snapping is inactive, retain the existing single vertex-transform loop.
6. Submit consecutive atlas texture runs as now, including runs spanning line boundaries.

The final placement arithmetic is:

```text
line_render_position = text_to_render * {line.pos.x + alignment_offset, line.pos.y, 1}
correction = pixel_snapping_offset(line_render_position.xy, pixel_scale)

vertex_render_position = text_to_render * {vertex.x + alignment_offset, vertex.y, 1}
vertex.position = vertex_render_position.xy + correction
```

Every correction is calculated after origin, alignment and inherited transforms have contributed. No later placement step can reintroduce the same fractional offset. Each line receives its own correction, so differently centered widths do not rely on one block shift.

The vertex ranges partition the existing geometry buffer. Snapping adds one reference-point calculation per line, while each vertex still needs only its ordinary final transform. Keep the font cache and geometry submission representation unchanged.

## Example and reference changes

Update the existing hello example to use `gd.Color`, alternative arrow/WASD queries and `gd.elapsed_time`. Keep the elapsed value as `f64` for the background calculations rather than narrowing it immediately to `f32`. The SDL import then has no remaining use.

Keep the default font. Preserve nearest filtering for the bitmap logo and enable general pixel snapping to demonstrate that rendering choice while retaining floating-point movement. Use fixed positions for the fixed-window example instead of introducing responsive footer calculations. Where the heading deliberately uses a centered anchor, the existing origin argument can express it without measuring the string manually. Do not add new anchoring APIs.

Update the maintained reference with the aliases, ANY/empty keyboard behavior, elapsed-clock contract and both snapping settings. Explain the defaults, the OR rule for text and snapping to the active target's physical pixels. Briefly distinguish placement from filtering and note that line placement can move independently of measured layout. Keep source tooltip comments short. Leave the implementation record unchanged unless separately requested.

## Failure handling and verification

The keyboard loops and snapping setters need no guards or failure results. Native state getters with a valid live renderer and valid output pointers do not need new error-propagation machinery. Existing glyph acquisition and draw-submission handling remains in place.

Growing the line array follows the existing reusable geometry buffers: use the initialization allocator, report allocation failure and exit. Do not silently submit incomplete text or add a public success flag. No new allocator or resource ownership convention is introduced.

When implementing, check the library and build the hello executable. Review every changed procedure for layout and comment clarity. Do not create a test suite, harness or separate prototype as part of this work.

Use focused inspection of fractional placement, differently centered line widths, the settings independently and together, rotated drawing and an offscreen target. Include native logical presentation when verifying its scale calculation. Clean up temporary diagnostics. Before attributing the existing title's fuzziness to half-pixel placement, inspect its actual measured width, drawing coordinates and output scale; changing integer spacing from 12 to 8 alone cannot change width parity.

## Inferred choices and recommendations

These are implementation choices beyond the settled public behavior:

1. Place the two aliases in `graphics.odin` and use them for the corresponding private resource fields as well as public signatures.
2. Use the two private placement operations described above, keeping `calculate_draw_transform` independent of the snapping settings.
3. Retain anonymous per-line records with an exclusive vertex end and local layout origin. Use the line's layout top-left as its reference point, excluding ascent and glyph bearings. For textures and rectangles, use transformed local `{0, 0}` after the origin offset.
4. Persist the two settings across frames and transform scopes, matching existing drawing state.
5. Omit correction on a collapsed native axis. Derive logical scaling with SDL's own nonpositive-dimension rule, preserving drawing behavior without a fallback scale or diagnostic.
6. Simplify the hello example's fixed layout and enable general snapping alongside nearest filtering. Exact decorative positions remain example choices, not library policy.

Individual line snapping, uniform behavior under rotation and shear, the physical target grid, native configuration queries, the two defaults and the final `_snapping` names are settled decisions, not outstanding inferences.
