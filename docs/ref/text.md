# text

Font resources, UTF-8 text drawing, text layout, and font and glyph queries.

## Types and Layout

* [`Font`](#font)
* [Bitmap Glyph Mappings](#bitmap-glyph-mappings)
* [Text Layout](#text-layout)

## Procedures

**Font Resources**

* [`load_font`](#load_font)
* [`load_bitmap_font`](#load_bitmap_font)
* [`destroy_font`](#destroy_font)

**Text State**

* [`set_font`](#set_font)
* [`set_text_alignment`](#set_text_alignment)
* [`set_text_pixel_snapping`](#set_text_pixel_snapping)
* [`set_letter_spacing`](#set_letter_spacing)
* [`set_line_spacing`](#set_line_spacing)

**Text Drawing**

* [`draw_text`](#draw_text)
* [`draw_text_wrap`](#draw_text_wrap)

**Text Measurement**

* [`measure_text`](#measure_text)
* [`measure_text_wrap`](#measure_text_wrap)
* [`measure_text_fit`](#measure_text_fit)

**Font Metrics and Glyph Queries**

* [`font_height`](#font_height)
* [`font_ascent`](#font_ascent)
* [`font_descent`](#font_descent)
* [`font_line_skip`](#font_line_skip)
* [`font_has_glyph`](#font_has_glyph)
* [`glyph_metrics`](#glyph_metrics)

## Types

### Font

A fixed-size native font or an authored bitmap font. Use the `^Font` returned by [`load_font`](#load_font) or [`load_bitmap_font`](#load_bitmap_font) rather than copying or constructing a font record.

For native fonts, `font.handle` is a borrowed `^ttf.Font` for native queries. Its size and metrics reflect rasterization resolution and can differ from the nominal size and public metrics. Keep its rasterization settings unchanged. Bitmap fonts have a nil native handle and fixed `font.cell_size` dimensions. Use `destroy_font` to release either resource.

## Bitmap Glyph Mappings

`GLYPHS_ASCII` maps 95 printable ASCII characters, starting with space and ending with tilde. It is the default bitmap-font mapping.

`GLYPHS_CP437` maps the graphical 256-cell DOS arrangement to Unicode, including the smileys, arrows and box-drawing characters. Its first cell is reserved for NUL. This describes atlas cell order; text passed to drawing and measurement remains UTF-8.

## Text Layout

Text supports UTF-8, kerning and multiline layout. Complex text shaping is not supported. LF, CR and CRLF start new lines.

Tabs use the font's tab glyph when available; otherwise they advance by four spaces. Native fonts use their replacement glyph for missing characters. Bitmap fonts use mapped `?`, or an invisible one-cell advance if it is absent. Unmapped bitmap spaces always advance invisibly by one cell.

Metrics and spacing use local drawing units. Automatic DPI handling adjusts native font resolution while preserving nominal size. Drawing and measurement agree at the current density; pixel-grid rounding can slightly change native measurements and wrapping after a display-scale change. Bitmap fonts keep their authored metrics: one image pixel occupies one unscaled drawing unit, regardless of display density. They have no pair kerning.

## Font Resources

A built-in font is available after initialization. Loaded fonts can be released explicitly or left for shutdown. Native color glyphs are not supported; bitmap atlases can contain colored RGBA images.

### load_font

```odin
load_font(path: string, size: f32) -> ^Font
load_font(data: []u8, size: f32) -> ^Font
```

Loads a font file or encoded font bytes at a nominal `size` in points. Returns `nil` on failure. The font keeps the [default texture filter](runtime.md#set_default_texture_filter) selected when it is loaded. Release it early with [`destroy_font`](#destroy_font), or leave it for shutdown.

The byte overload makes an owned copy, so the input slice can be released or reused after loading. `#load` can supply embedded font bytes directly.

### load_bitmap_font

```odin
load_bitmap_font(path: string, cell_size: [2]i32, glyphs: string = GLYPHS_ASCII) -> ^Font
load_bitmap_font(data: []u8, cell_size: [2]i32, glyphs: string = GLYPHS_ASCII) -> ^Font
```

Loads a fixed-cell font image. Each UTF-8 codepoint in `glyphs` maps to one cell, left to right and then top to bottom. Supply positive cell dimensions. Returns `nil` if the image cannot be loaded or has too few complete cells for the mapping.

Every authored glyph uses the complete cell bounds and advances by the cell width. Unused cells and partial edge pixels are ignored. Repeated characters select their last cell. Explicitly mapped spaces and tabs use their authored cells; missing whitespace stays invisible.

Bitmap fonts start with nearest filtering, independently of the default texture filter. They use the existing text drawing, wrapping, alignment, spacing and transform operations. The image bytes and mapping string can be released or reused after loading.

```odin
font := gd.load_bitmap_font("font.png", {8, 8})
gd.set_font(font)
gd.draw_text("HELLO WORLD", {20, 20}, 2)
```

### destroy_font

```odin
destroy_font(font: ^Font)
```

Releases a loaded font. If it was selected, restores the built-in font. Passing `nil` has no effect. Do not use the pointer after destruction.

## Text State

Font selection, alignment, spacing and text snapping persist until changed. The built-in font, left alignment, zero additional spacing and text snapping are the initial settings.

### set_font

```odin
set_font(font: ^Font)
```

Selects the font used by drawing and by queries with no explicit font. Pass `nil` to restore the built-in font.

### set_text_alignment

```odin
set_text_alignment(alignment: ttf.HorizontalAlignment)
```

Sets horizontal line alignment within the text block. Use `.LEFT`, `.CENTER` or `.RIGHT`. For unwrapped text the block width is the widest line; for wrapped text it is the supplied width. Alignment does not change block dimensions.

### set_text_pixel_snapping

```odin
set_text_pixel_snapping(enabled: bool)
```

Enables pixel snapping for each text line. Enabled initially. Text snaps when this setting or [`set_pixel_snapping`](graphics.md#set_pixel_snapping) is enabled; disable both to preserve fractional placement.

Each line's layout top-left is aligned to the active target's physical pixel grid after origin, alignment and transforms. Glyph shapes and spacing within each line are preserved. Independent line corrections can slightly adjust visible separation between lines; measurements remain unchanged. Filtering remains independent.

### set_letter_spacing

```odin
set_letter_spacing(spacing: f32)
```

Sets additional horizontal spacing between characters, in drawing units before scaling. This adds to the font's kerning and does not add space at the start or end of a line.

### set_line_spacing

```odin
set_line_spacing(spacing: f32)
```

Sets additional vertical spacing between lines, in drawing units before scaling. This adds to the font's normal baseline spacing.

## Text Drawing

Text uses the selected font and the current [drawing state](graphics.md#drawing-state) and [transform](graphics.md#transforms). Placement, scale and rotation follow the same conventions as texture drawing. Origin is relative to the complete layout block, not the visible glyph bounds.

### draw_text

```odin
draw_text(text: string, pos: [2]f32, scale: [2]f32 = 1, rotation: f32 = 0, origin: [2]f32 = 0)
```

Draws UTF-8 text at `pos` using the selected font. Explicit line breaks are respected; no automatic width wrapping is performed. An empty string draws nothing.

### draw_text_wrap

```odin
draw_text_wrap(text: string, pos: [2]f32, width: f32, scale: [2]f32 = 1, rotation: f32 = 0, origin: [2]f32 = 0)
```

Draws UTF-8 text within a positive `width`, measured before scaling. Wraps at spaces and tabs, splitting oversized words between codepoints. Wrapping does not clip text.

To center the lines within a block 240 units wide and place the block's center at `pos`:

```odin
gd.set_text_alignment(.CENTER)
gd.draw_text_wrap("A message that can span several lines.", pos, 240, origin = 0.5)
```

## Text Measurement

Measurement uses the same layout and spacing as drawing, before scaling, rotation and the current transform. An omitted or `nil` font selects the current font. Dimensions describe the layout block; glyph images may extend beyond it. Pixel snapping affects placement, not these measurements.

### measure_text

```odin
measure_text(text: string, font: ^Font = nil) -> [2]f32
```

Returns `{width, height}` of unwrapped text. Width is the widest line's horizontal advance, including trailing whitespace. Empty text or a reported measurement failure returns `{0, 0}`.

### measure_text_wrap

```odin
measure_text_wrap(text: string, width: f32, font: ^Font = nil) -> [2]f32
```

Returns `{width, height}` using the same wrapping rules as [`draw_text_wrap`](#draw_text_wrap). Supply a positive width. The returned width is the supplied width, even for empty text; empty text has zero height. A reported measurement failure returns `{0, 0}`.

### measure_text_fit

```odin
measure_text_fit(text: string, width: f32, font: ^Font = nil) -> (fit_width: f32, byte_count: int)
```

Measures the prefix of the first line that fits within `width`. Stops at a line break or before the first character that would exceed the width.

#### Returns

- `fit_width`: horizontal advance of the accepted prefix, before scaling.
- `byte_count`: number of UTF-8 bytes accepted, not a character count. Suitable as an offset into the original string.

Returns `0, 0` on a reported measurement failure.

## Font Metrics and Glyph Queries

An omitted or `nil` font selects the current font. These queries return metrics in drawing units, without additional spacing or draw transforms. Bitmap fonts use their cell height for height, ascent and line skip, with zero descent.

### font_height

```odin
font_height(font: ^Font = nil) -> f32
```

Returns the font height in drawing units.

### font_ascent

```odin
font_ascent(font: ^Font = nil) -> f32
```

Returns the distance above the baseline in drawing units.

### font_descent

```odin
font_descent(font: ^Font = nil) -> f32
```

Returns the distance below the baseline in drawing units, normally negative.

### font_line_skip

```odin
font_line_skip(font: ^Font = nil) -> f32
```

Returns the distance between consecutive baselines in drawing units, excluding additional line spacing.

### font_has_glyph

```odin
font_has_glyph(codepoint: rune, font: ^Font = nil) -> bool
```

Returns whether the font itself contains `codepoint`. A replacement glyph does not count as a match. For bitmap fonts, only explicitly mapped characters count; synthesized spaces and tabs return false.

### glyph_metrics

```odin
glyph_metrics(codepoint: rune, font: ^Font = nil) -> (min_x: f32, max_x: f32, min_y: f32, max_y: f32, advance: f32)
```

Returns glyph bounds and horizontal advance in drawing units. Bounds are relative to the baseline, with Y increasing upward. The advance is not necessarily the width of the visible glyph. Bitmap fonts return their mapped or fallback cell metrics. Returns five zeros and reports a diagnostic if the native query fails.
