# text

Font resources, UTF-8 text drawing, text layout, and font and glyph queries.

All procedures on this page belong to the `ngdk` package (imported as `gd` in signatures).

## Types and Layout

* [`Font`](#font)
* [Text Layout](#text-layout)

## Procedures

**Font Resources**
* [`load_font`](#load_font)
* [`destroy_font`](#destroy_font)

**Font Selection and Spacing**
* [`set_font`](#set_font)
* [`set_text_alignment`](#set_text_alignment)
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

A fixed-size font resource returned by `load_font` as `^Font`. NGDK owns the font record and its glyph data. Treat it as a resource handle rather than copying or constructing the record.

`font.handle` is a borrowed `^ttf.Font` for native queries. Do not close it directly or change rasterization settings on a loaded font; NGDK retains glyph data derived from those settings.

## Text Layout

- Text is laid out as UTF-8 codepoints using glyph advances and pair kerning, not as shaped text runs.
- LF, CR and CRLF are line breaks. A trailing line break adds an empty line. Other ASCII control characters and DEL are skipped except tab.
- A tab uses its native glyph if present; otherwise it advances by four space advances. Tabs are not position-dependent tab stops.
- Missing glyphs use the font's missing-glyph fallback. Drawing supports alpha glyph images, not color or SDF glyph images.
- Automatic wrapping uses spaces and tabs as separators. A word too wide for an empty line is split between codepoints. Trailing spaces and tabs are excluded from wrapped line widths; unwrapped lines retain them. A first content glyph wider than the limit is accepted, so wrapping is not clipping.
- The layout height is the native font height plus `(line_count - 1) * (font_line_skip + line_spacing)` for nonempty text. Glyph images may extend outside the layout block.
- Measurement can acquire and retain glyph metrics; it does not upload glyph images. Drawing may allocate or upload missing glyph data. If glyph acquisition fails, the draw is abandoned. If submission fails, a draw may be partially submitted.

## Font Resources

The built-in EnterCommand font is opened at 16 points during initialization. Loaded fonts are fixed-size resources with retained glyph data. Release them explicitly or leave them for shutdown. Use the same persistent allocator for font loading and destruction.

### load_font

```odin
gd.load_font(path: string, size: f32) -> ^Font
```

Loads a font at `size` points. Returns `nil` on failure and reports a diagnostic. The font retains the default texture filter selected when it is loaded. Release it with [`destroy_font`](#destroy_font) or leave it for shutdown.

---

### destroy_font

```odin
gd.destroy_font(font: ^Font)
```

Releases a loaded font and its glyph resources. If it was selected, restores the built-in font. Passing `nil` has no effect. Do not use the pointer after destruction.

## Font Selection and Spacing

Font selection, alignment and spacing persist until changed. The built-in font, left alignment and zero additional spacing are the initial settings.

### set_font

```odin
gd.set_font(font: ^Font)
```

Selects the font used by drawing and by queries with no explicit font. Pass `nil` to restore the built-in font.

---

### set_text_alignment

```odin
gd.set_text_alignment(alignment: ttf.HorizontalAlignment)
```

Sets horizontal line alignment within the text block. Use `.LEFT`, `.CENTER` or `.RIGHT`. For unwrapped text the block width is the widest line; for wrapped text it is the supplied width. Alignment does not change block dimensions.

---

### set_letter_spacing

```odin
gd.set_letter_spacing(spacing: f32)
```

Sets additional horizontal spacing, in unscaled pixels, between successive characters. Added to native kerning, not to the start or end of a line. Tab boundaries use the additional spacing without kerning.

---

### set_line_spacing

```odin
gd.set_line_spacing(spacing: f32)
```

Sets additional vertical spacing, in unscaled pixels, between baselines. Added to the native font line skip; does not change the first line's height.

## Text Drawing

Text uses the selected font and the current [drawing state](graphics.md#drawing-state) and [transform](graphics.md#transforms). Placement, scale and rotation follow the same conventions as texture drawing. Origin is relative to the complete layout block, not the visible glyph bounds.

### draw_text

```odin
gd.draw_text(text: string, pos: [2]f32, scale: [2]f32 = 1, rotation: f32 = 0, origin: [2]f32 = 0)
```

Draws UTF-8 text at `pos` using the selected font. Explicit line breaks are respected; no automatic width wrapping is performed. An empty string draws nothing.

---

### draw_text_wrap

```odin
gd.draw_text_wrap(text: string, pos: [2]f32, width: f32, scale: [2]f32 = 1, rotation: f32 = 0, origin: [2]f32 = 0)
```

Draws UTF-8 text wrapped to `width` before scaling, using the selected font. The width defines the layout block, not a clipping rectangle. Supply a positive width for wrapping; zero disables automatic wrapping.

## Text Measurement

Measurement uses the same line layout, font advances, kerning and additional spacing as drawing, before scale, rotation and the current transform. An omitted or `nil` font selects the current font. Width is horizontal advance, not the exact bounds of the visible glyph images.

### measure_text

```odin
gd.measure_text(text: string, font: ^Font = nil) -> [2]f32
```

Returns `{width, height}` of unwrapped text. Width is the largest line advance, including trailing whitespace. Height is the font height plus the baseline step for each additional line. An empty string returns `{0, 0}`. A reported glyph metrics failure returns `{0, 0}`.

---

### measure_text_wrap

```odin
gd.measure_text_wrap(text: string, width: f32, font: ^Font = nil) -> [2]f32
```

Returns `{width, height}` of wrapped text using the same wrapping rules as drawing. Supply a positive width for wrapping; zero disables automatic wrapping. For positive width the returned width is the supplied width, even for empty text. Empty text has zero height. A reported glyph metrics failure returns `{0, 0}`.

---

### measure_text_fit

```odin
gd.measure_text_fit(text: string, width: f32, font: ^Font = nil) -> (fit_width: f32, byte_count: int)
```

Measures the prefix of the first line that fits within `width`, using glyph advances, kerning and additional letter spacing. Stops at a line break or before the first character that would exceed the width. Does not perform word wrapping.

#### Returns

- `fit_width`: horizontal advance of the accepted prefix, before scaling.
- `byte_count`: number of UTF-8 bytes accepted, not a character count. Suitable as an offset into the original string.

Returns `0, 0` on a reported glyph metrics failure.

## Font Metrics and Glyph Queries

An omitted or `nil` font selects the current font. These queries return native font metrics, without additional NGDK spacing or draw transforms.

### font_height

```odin
gd.font_height(font: ^Font = nil) -> int
```

Returns the native font height in pixels.

---

### font_ascent

```odin
gd.font_ascent(font: ^Font = nil) -> int
```

Returns the native distance above the baseline in pixels.

---

### font_descent

```odin
gd.font_descent(font: ^Font = nil) -> int
```

Returns the native distance below the baseline in pixels, normally negative.

---

### font_line_skip

```odin
gd.font_line_skip(font: ^Font = nil) -> int
```

Returns the native distance between consecutive baselines in pixels, excluding additional line spacing.

---

### font_has_glyph

```odin
gd.font_has_glyph(codepoint: rune, font: ^Font = nil) -> bool
```

Returns whether the font itself contains `codepoint`. Layout fallback glyphs and the synthetic tab advance do not count as native glyphs.

---

### glyph_metrics

```odin
gd.glyph_metrics(codepoint: rune, font: ^Font = nil) -> (min_x: int, max_x: int, min_y: int, max_y: int, advance: int)
```

Returns the native glyph bounds and horizontal advance in pixels. Bounds are relative to the baseline, with Y increasing upward. The advance is not necessarily the width of the visible glyph. Returns five zeros and reports a diagnostic if the native query fails.
