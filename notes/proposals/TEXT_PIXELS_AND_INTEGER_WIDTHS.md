# Native font pixels and fixed-width dimensions

**Status:** implemented in `ngdk/`, with the affected API references updated.

Based on the numeric-type and font-cache discussion, the current [source](../../ngdk/), [AGENTS.md](../../AGENTS.md), [error conventions](../../docs/error%20conventions.md) and [review checklist](../../docs/review%20checklist.md).

Two related refinements are proposed:

1. Retain native integer glyph metrics and calculate text geometry in font pixels, converting at measurement, width comparison and placement boundaries.
2. Use signed 32-bit values consistently for the existing SDL-backed dimension and desktop-position APIs.

Public text measurements continue to describe drawing distances. This does not introduce integer text placement, rounded glyph spacing or a different typography policy.

## Public surface

Change the existing `[2]int` parameters and results below to `[2]i32`:

```text
init(title: string, window_size: [2]i32, window_flags: sdl.WindowFlags = {}, allocator: mem.Allocator = context.allocator)
set_window_size(size: [2]i32)

window_pixel_size() -> [2]i32
window_position() -> [2]i32
set_window_position(pos: [2]i32)

create_texture(size: [2]i32) -> ^Texture
create_render_target(size: [2]i32) -> ^Texture
```

Retain the existing `#no_broadcast` annotations. These are width changes, preserving the recently established whole-unit window-request contract and all existing units.

`window_size()` remains `[2]f32`, describing the unrounded client-area extent in public drawing units. Font and glyph metric queries, text measurements, font sizes, spacing, wrapping widths, drawing geometry and mouse coordinates retain their floating-point types and units.

`clip_begin` continues taking `sdl.Rect`. No SDL upgrade or clipping refinement is included.

## Numeric roles and units

| Data | Representation and meaning |
|---|---|
| Cached glyph bounds and advance | `i32`, in pixels of the rasterized font |
| Atlas rectangles and insertion positions | Existing native integer texture pixels |
| Private line widths, character positions and text vertices | `f32`, in font pixels before final placement |
| Private saved line origins | Existing `[2]f32`, now in font pixels |
| Public font metrics and text measurements | `f32`, in drawing units |
| Public additional spacing and wrap widths | `f32`, in drawing units |
| Public text position | Existing `[2]f32`, in local drawing coordinates |
| Window/pixel dimensions and desktop coordinates listed above | Signed 32-bit components, retaining each API's existing units |
| UTF-8 offsets, byte counts, line counts and buffer boundaries | Existing `int` |
| SDL geometry indices | Existing `c.int` |

Integer stored metrics do not require integer working positions. One drawing unit of additional spacing at display scale 1.5 becomes 1.5 font pixels. Preserve that distance.

The installed [Odin C types](C:/code/tools/Odin/core/c/c.odin:11) define `c.int` as an alias of `i32`. SDL_ttf's metric output pointers and the proposed cached fields therefore have the same type. Use `i32` for the cached fields and public signatures; existing native declarations and native-only storage can retain their `c.int` spelling.

The metric fields occupy the same storage width as their current `f32` counterparts. The justification is simpler acquisition and a consistent internal coordinate space, not a smaller metric record or a claimed benchmark result.

## Text implementation: `ngdk/text.odin`

### Cached glyph data

Change only the five metric fields:

```odin
CachedGlyph :: struct {
	min_x, max_x: i32,
	min_y, max_y: i32,
	advance:      i32,

	texture: ^Texture,
	src:     sdl.Rect,
}
```

The bounds are signed because glyph bearings can be negative. All retained metric and image dimensions then refer to the rasterized font's pixel units.

In `get_or_create_glyph`, pass the fields of its existing local `metrics` record directly to `ttf.GetGlyphMetrics`. Remove the five temporary native outputs and five assignments dividing them by `Window.dpi_scale`.

Keep the existing acquisition failure, map-entry publication and pointer lifetime rules. The canonical missing-glyph entry remains as implemented. A missing tab still retains an invisible advance of four spaces, now calculated from native integer advances.

### Spacing and line planning

Change `glyph_gap` to return a distance in font pixels:

```text
additional_gap_pixels = Text.letter_spacing * Window.dpi_scale
gap_pixels = native_kerning + additional_gap_pixels
```

Retain the first-character rule and the rule that tab boundaries receive only additional spacing. Keep the native kerning query and its existing optional-failure behavior. Native kerning is converted to `f32` for addition, without dividing it by DPI.

`find_text_line` continues owning the same decoding and line-break calculation. Its width result uses font pixels, while its wrap limit remains in drawing units. Convert each cached integer advance to `f32` where it is added to the working position.

Keep its private width parameter named `wrap_width` and document both units. Compare the candidate advance divided by DPI against that original limit, using the same conversion as measurement. Converting a measured limit back to font pixels can round it downward and incorrectly reject an exact fit. Use names marking conversions at the boundary; do not append unit suffixes mechanically to every local in a routine whose coordinate space is already clear.

Preserve the two existing unwrapped/wrapped paths, zero-width sentinel, separator handling, oversized-word splitting and UTF-8 byte offsets. Changing units does not require another scan, checkpoint structure or placement helper.

### Block measurement

`measure_text_block` remains the common implementation of the two public block-measurement calls. Its input and output stay in drawing units.

For its internal scan:

1. Pass the supplied drawing-unit wrap width to `find_text_line`. Zero remains the unrestricted sentinel.
2. Aggregate returned widths in font pixels for unrestricted text.
3. Obtain native font height and line skip directly from SDL_ttf. Add `Text.line_spacing * Window.dpi_scale` to the native line skip.
4. Convert the resulting dimensions to drawing units when returning them.

The height calculation, expressed in font pixels, is:

```text
line_step_pixels = native_line_skip + Text.line_spacing * DPI
height_pixels = native_font_height + (line_count - 1) * line_step_pixels
height = height_pixels / DPI
```

For unrestricted text, return the maximum line width divided by DPI. For wrapped text, return the original supplied width as the first component, preserving its existing contract without a multiply/divide round trip.

Keep empty-text results: `{0, 0}` for unrestricted measurement and `{supplied_width, 0}` for wrapped measurement. A reported metrics failure still returns zero dimensions.

Use native font queries inside this calculation. Calling the public normalized metric queries and multiplying their results back into font pixels would obscure the boundary and repeat conversion work.

### Prefix fitting

`measure_text_fit` retains its public `(fit_width: f32, byte_count: int)` result.

Keep its width limit in drawing units. Accumulate the accepted prefix in a local `fit_width_pixels`, using the same native advances and `glyph_gap` as line planning. Divide each candidate width by DPI for comparison with the original limit, and divide the accepted width by DPI at the successful return. The byte count remains an offset into the original UTF-8 string.

Keep line-break handling, ignored controls, tab behavior, exact-fit comparison and reported-failure results. Do not change the fitting policy to compensate for a change of units.

### Glyph geometry

Keep the current accepted-line generation in `draw_text_block`. Pass the drawing-unit wrap limit to line planning. Convert that width to font pixels for the intrinsic block size, and calculate ascent, line advancement, line widths and alignment in font pixels.

Build each visible glyph's quad with native bearings and image dimensions:

```odin
x := glyph_x + f32(glyph.min_x) - 1
y := baseline - f32(glyph.max_y) - 1
w := f32(glyph.src.w + 2)
h := f32(glyph.src.h + 2)
```

The border is one font-image pixel. Remove the current `padding := 1 / Window.dpi_scale` and the image-width and image-height divisions. Keep the expanded UV coordinates, transparent atlas border, vertex colors and image upload path unchanged.

The temporary character positions and vertices remain floating-point. Explicit casts from native metrics serve the arithmetic; no normalized copy of each glyph's metrics is retained.

### Placement and snapping

Calculate the complete block size in font pixels. Convert through the existing placement transform:

```odin
text_to_render := calculate_draw_transform(pos, size_pixels, scale / Window.dpi_scale, rotation, origin)
```

`pos` remains in the application's drawing coordinates. Divide the per-draw scale, not the supplied position. `size_pixels` supplies the intrinsic size for the normalized origin calculation.

This preserves the placement rule:

```text
current_scope * T(pos) * R(rotation) * S(scale / DPI) * T(-origin * size_pixels)
```

The text's local geometry is converted into drawing units by this matrix. SDL's selected-target configuration subsequently maps those drawing units to output pixels, as now. Do not add another DPI factor to the renderer or snapping calculations.

The existing `Text.lines` records retain their fields and buffer ownership. Their positions now identify line origins in font pixels, and their vertex boundaries remain `int` indices. Add the block alignment offset in those same font-pixel units before transforming both line reference points and vertices.

After transformation, the current per-line snapping path operates in exactly the coordinate space it already expects: SDL drawing coordinates. Keep the two snapping settings, their OR rule, active-target scale query and uniform correction per line. The shared graphics placement and snapping procedures need no changes.

Keep ordered atlas texture runs and the reusable index prefix. No additional geometry pass or working buffer is needed.

### Public metrics and resource lifetime

`font_height`, `font_ascent`, `font_descent`, `font_line_skip` and `glyph_metrics` retain their normalized `f32` results. They already query native metrics and convert at their own public boundary. Keep that direct path; asking for a metric does not need to populate the glyph cache.

Font loading still rasterizes at the nominal requested size multiplied by the applied DPI factor. Font size remains `f32`. DPI changes must still resize fonts and discard cached glyphs and atlas images; native integer storage does not make rasterized resources independent of their size.

Font ownership, allocator use, destruction, filtering, atlas packing and lazy image acquisition remain as implemented.

### Meaning of behavior preservation

Preserve advances, kerning, added spacing, wrapping rules, block dimensions, origins and snapping semantics. Do not round each glyph or redefine measurements as visible ink bounds.

Changing when floating-point operations occur can change their final rounding. The proposal preserves the mathematical placement rules, not bit-for-bit accumulation results from the old implementation. Keep drawing and measurement on the same line calculation; do not add epsilon comparisons or corrective rounding to imitate a particular old result.

## Fixed-width dimensions

### Texture creation: `ngdk/graphics.odin`

Change both creation size parameters to `[2]i32`. Pass the components directly to `sdl.CreateTexture`, removing their current `c.int` casts. Preserve formats, access modes, filtering and resource failure results.

### Window queries and control: `ngdk/window.odin`

For `window_pixel_size` and `window_position`, use local `[2]i32` output vectors with the existing native queries and return those vectors directly. Remove the widening component conversions to `int`.

Change `set_window_position` to `[2]i32` and pass its components directly to SDL. Desktop coordinates remain signed and may be negative.

Change `set_window_size` to `[2]i32`. Keep its explicit `[2]f32` conversion for DPI calculation and rounding when requesting native dimensions. Fixed-width integer input does not remove this unit conversion.

`window_size`, `window_coordinate_scale`, DPI state and window event processing retain their existing meanings.

### Initialization: `ngdk/ngdk.odin`

Change the size parameter to `[2]i32`. Pass its components directly to `sdl.CreateWindowAndRenderer`.

Remove `initial_size`: with the native-width input, that value would only duplicate the parameter. After DPI conversion, compare the rounded native request directly with `window_size` to determine whether the initial resize is needed. Keep the converted request local and the existing resize failure behavior.

No desired window dimensions are retained in runtime state.

### Integer widths that stay as implemented

Keep Odin-facing lengths and offsets as `int`, including string byte counts, UTF-8 scan offsets, line counters, buffer boundaries and `Text.lines.vertex_end`. Keep mouse-button query parameters as implemented.

Retain native geometry indices and atlas insertion fields in their current `c.int` types. Retain the existing widened `i64` calculations for upload bounds, pixel counts and row pitch. Making dimensions 32-bit does not establish that their products fit in 32 bits.

No compatibility overloads or integer-vector wrapper types are needed.

## Organization, comments and reference updates

Keep the work in the existing source files and sections. The text file still reads from resource data through acquisition, spacing, line calculation, measurement, drawing and public entries. Revise private comments where their unit descriptions change.

State once that cached metrics and untransformed geometry use font pixels. Keep conversions visible at the affected calculation boundaries. Preserve ordinary local names where the routine's unit is already explicit. Do not extract simple multiplication, casts or division into helpers.

Update the seven public signatures in `docs/ref/runtime.md`, `docs/ref/window.md` and `docs/ref/graphics.md`. Their unit descriptions remain the same. Public text documentation remains about drawing units; it does not need an account of the new private coordinate space.

During implementation, add short supersession notes to the earlier [HiDPI proposal](HIDPI_SUPPORT.md) and [window request proposal](WINDOW_SIZE_REQUESTS.md). The former's normalized-cache representation and the latter's machine-sized integer spelling are superseded. Preserve the original whole-unit request decision and the historical descriptions below those notes.

Callers storing `[2]int` dimensions will need an explicit conversion to `[2]i32`. Do not scatter casts through literal examples. Check the hello example's bitmap-size call against the new signature and convert only if required. Preserve its current movement, layout, filtering and snapping settings.

Leave the implementation record unchanged unless separately requested.

## Failure handling and verification

Retain the current error policy and actual acquisition/submission checks. Converting units introduces no new public failure result. Do not add per-glyph validation, new native-result guards, fallback scales or rounding policies.

When implementing, check the library and rebuild `hello_gdkl/hello_ngdk.exe`. Visually review the changed procedures, including unit names and comments. A focused rendering check should cover fractional DPI, wrapping and spacing, block origins and per-line snapping. Keep the existing texture-target behavior in that review. Where DPI hardware is unavailable, record that validation limit instead of introducing a replacement DPI system.

No test suite, separate prototype or benchmark is part of this refinement.

### Verification completed

The library check and hello example build pass. A temporary single-frame use of the existing example exercised a controlled DPI factor of 1.5: native-metric agreement, prefix fitting, empty and multiline measurements, wrapping, spacing, rotated origins, line snapping and a texture target with a different native scale. The rendered output was inspected using an italic font with accents and descenders.

A follow-up check at DPI 1.75 used the real font pair `AI`, with an advance of 31 font pixels. Its measured width now fits the complete prefix and a single wrapped line, verifying the correction to width comparisons.

The original hello source was restored and its executable rebuilt. Temporary validation output was removed. Physical fractional-DPI displays, Retina output and monitor transitions remain unverified.

## Inferred implementation choices

1. Spell the five cached metric fields `i32`; retain `c.int` where it already expresses a native boundary. They are aliases of the same type in the installed Odin source.
2. Keep the existing private procedure boundaries. Use `fit_width_pixels` for the prefix accumulator and document the line calculation's font-pixel result. Keep caller-supplied limits in drawing units for comparisons.
3. Compute additional spacing in font pixels within its existing owning calculation, rather than retaining another copy in package state or threading a new configuration record through text procedures.
4. Remove the redundant initial native-size copy once `init` accepts `[2]i32`.
5. Retain existing text rules without promising identical floating-point rounding from the old order of operations.

The native integer cache, font-pixel calculation, floating-point public text metrics and seven fixed-width dimension/position APIs are the proposed refinements from the discussion. Helper, buffer or lifecycle additions are not implied by them.
