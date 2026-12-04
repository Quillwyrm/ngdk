# text

Font resources, UTF-8 text drawing, text layout, and font and glyph queries.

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

A font loaded at a fixed size. Use the `^Font` returned by `load_font` rather than copying or constructing a font record.

`font.handle` is a borrowed `^ttf.Font` for native queries. Keep its rasterization settings unchanged, and use `destroy_font` to release the font resource.

## Text Layout

Text supports UTF-8, kerning and multiline layout. Complex text shaping is not supported. LF, CR and CRLF start new lines.

Tabs use the font's tab glyph when available; otherwise they advance by four spaces. Missing characters use the font's replacement glyph.

## Font Resources

A built-in font is available after initialization. Loaded fonts can be released explicitly or left for shutdown. Color glyphs are not supported.

### load_font

```odin
load_font(path: string, size: f32) -> ^Font
load_font(data: []u8, size: f32) -> ^Font
```

Loads a font file or encoded font bytes at `size` points. Returns `nil` on failure. The font keeps the [default texture filter](runtime.md#set_default_texture_filter) selected when it is loaded. Release it early with [`destroy_font`](#destroy_font), or leave it for shutdown.

The byte overload makes an owned copy, so the input slice can be released or reused after loading. `#load` can supply embedded font bytes directly.

### destroy_font

```odin
destroy_font(font: ^Font)
```

Releases a loaded font. If it was selected, restores the built-in font. Passing `nil` has no effect. Do not use the pointer after destruction.

## Font Selection and Spacing

Font selection, alignment and spacing persist until changed. The built-in font, left alignment and zero additional spacing are the initial settings.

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

### set_letter_spacing

```odin
set_letter_spacing(spacing: f32)
```

Sets additional horizontal spacing between characters, in pixels before scaling. This adds to the font's kerning and does not add space at the start or end of a line.

### set_line_spacing

```odin
set_line_spacing(spacing: f32)
```

Sets additional vertical spacing between lines, in pixels before scaling. This adds to the font's normal baseline spacing.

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

To center the lines within a 240-pixel block and place the block's center at `pos`:

```odin
gd.set_text_alignment(.CENTER)
gd.draw_text_wrap("A message that can span several lines.", pos, 240, origin = 0.5)
```

## Text Measurement

Measurement uses the same layout and spacing as drawing, before scaling, rotation and the current transform. An omitted or `nil` font selects the current font. Dimensions describe the layout block; glyph images may extend beyond it.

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

An omitted or `nil` font selects the current font. These queries return the font's own metrics, without additional spacing or draw transforms.

### font_height

```odin
font_height(font: ^Font = nil) -> int
```

Returns the native font height in pixels.

### font_ascent

```odin
font_ascent(font: ^Font = nil) -> int
```

Returns the native distance above the baseline in pixels.

### font_descent

```odin
font_descent(font: ^Font = nil) -> int
```

Returns the native distance below the baseline in pixels, normally negative.

### font_line_skip

```odin
font_line_skip(font: ^Font = nil) -> int
```

Returns the native distance between consecutive baselines in pixels, excluding additional line spacing.

### font_has_glyph

```odin
font_has_glyph(codepoint: rune, font: ^Font = nil) -> bool
```

Returns whether the font itself contains `codepoint`. A replacement glyph does not count as a match.

### glyph_metrics

```odin
glyph_metrics(codepoint: rune, font: ^Font = nil) -> (min_x: int, max_x: int, min_y: int, max_y: int, advance: int)
```

Returns the native glyph bounds and horizontal advance in pixels. Bounds are relative to the baseline, with Y increasing upward. The advance is not necessarily the width of the visible glyph. Returns five zeros and reports a diagnostic if the native query fails.
