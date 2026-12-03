# Text and font resources: implementation proposal

Status: replacement proposal for review, not implemented. This document supersedes the previous draft in full.

The public behavior comes from the text discussions, `bagadas.pdf`, and the subsequent decisions about line spacing, allocation, ownership and simplification. [AGENTS.md](../AGENTS.md), [error conventions.md](<../error conventions.md>) and [review checklist.md](<../review checklist.md>) govern implementation. Choices that complete unspecified behavior are collected under **Inferred choices** at the end.

## 1. Behavior and public surface

Add `ngdk/text.odin` to the existing package. A loaded font represents one rasterization size. It owns a native SDL_ttf font, cached glyph metrics and glyph images in atlas textures.

Each drawing call lays out its supplied UTF-8 string. It uses the selected font, alignment and additional spacing, then applies the existing tint, blend mode and transforms. Reusable buffers retain capacity; the string and its arrangement do not become resources.

Both drawing operations support explicit line breaks. Wrapped drawing additionally prefers word boundaries and splits oversized words at codepoint boundaries. An individually oversized glyph may overflow. Preserve explicit blank lines and indentation, consume separating whitespace at automatic breaks, and exclude trailing whitespace from wrapped alignment. There is no wrap-mode setting or automatic hyphenation.

| Operation | Layout width |
|---|---|
| Ordinary drawing and measurement | Advance of the longest explicit line |
| Wrapped drawing and measurement | Supplied wrapping width |

Alignment positions lines within that width. Normalized origin anchors the complete block. A single unrestricted line has no spare horizontal space for alignment; origin handles anchoring it.

The following are interface notes, not Odin procedure bodies. Each drawing operation has one declaration with trailing defaults.

~~~text
load_font(path: string, size: f32) -> ^Font
destroy_font(font: ^Font)
destroy_texture(texture: ^sdl.Texture)

set_font(font: ^Font)
set_text_alignment(alignment: ttf.HorizontalAlignment)
set_letter_spacing(spacing: f32)
set_line_spacing(spacing: f32)

draw_text(text: string, pos: [2]f32, scale: [2]f32 = 1, rotation: f32 = 0, origin: [2]f32 = 0)
draw_text_wrap(text: string, pos: [2]f32, width: f32, scale: [2]f32 = 1, rotation: f32 = 0, origin: [2]f32 = 0)

measure_text(text: string, font: ^Font = nil) -> [2]f32
measure_text_wrap(text: string, width: f32, font: ^Font = nil) -> [2]f32
measure_text_fit(text: string, width: f32, font: ^Font = nil) -> (fit_width: f32, byte_count: int)

font_height(font: ^Font = nil) -> int
font_ascent(font: ^Font = nil) -> int
font_descent(font: ^Font = nil) -> int
font_line_skip(font: ^Font = nil) -> int
font_has_glyph(codepoint: rune, font: ^Font = nil) -> bool
glyph_metrics(codepoint: rune, font: ^Font = nil) -> (min_x: int, max_x: int, min_y: int, max_y: int, advance: int)
~~~

Use native `ttf.HorizontalAlignment` values `.LEFT`, `.CENTER` and `.RIGHT`. There is no custom alignment enum.

Use `#no_broadcast` on drawing positions. Preserve scalar broadcasting for scale and origin. Rotation is `f32` radians, matching texture drawing. Width and spacing are local layout units, before either per-call placement or the inherited transform.

Queries with an omitted or nil font use the selected font. An explicit font changes only which font is queried. String measurement still uses the current letter and line spacing; native metric queries return the font's own metrics.

`set_font(nil)` restores the built-in font. Start with Newt's embedded 16-point iA Writer Quattro font, left alignment and zero additional spacing. The point size follows SDL_ttf's loading contract; it is not a promised glyph or line-box height.

Keep `Font` as the public resource name: `gd.Font` owns the rendering resource, while `ttf.Font` names the native font. Expose `font.handle` for borrowed native queries. Font size, style, hinting, outline and other rasterization settings remain fixed after loading. Direct native mutations are outside this resource contract.

The six font/glyph property queries are included. A public kerning query is omitted in this candidate; native handle access remains available. Its omission remains an inferred API choice.

General shaping, bidirectional layout, fallback-font chains, rich text and automatic clipping are outside this milestone.

## 2. Ownership and allocation

Persistent text memory uses the allocator captured once during `init`. Store it in `Text.allocator`. No allocator argument is added to ordinary font or drawing calls.

This is the existing initialization-lifetime rule: the allocator supplied through `context.allocator` must remain usable until shutdown. The normal heap satisfies it. Remembering an allocator does not create another heap or extend a custom allocator's lifetime.

| Lifetime | Owned data |
|---|---|
| Until font destruction or shutdown | Font record, native font, glyph map and atlas textures/pages |
| Until shutdown | Font ownership array, reusable geometry buffers and generated quad-index pattern |
| During a text calculation | Byte cursor, pen position, previous codepoint, line and break checkpoints |

Allocate font records with `Text.allocator`. Initialize their maps and dynamic arrays with the same allocator. Those containers retain it for growth and deletion. Free a font record with that allocator after releasing its contents.

Temporary path conversion can use the caller's allocator and be released within `load_font`. It does not determine the font's persistent allocation policy. Text rendering neither retains caller strings nor resets `context.temp_allocator`.

SDL fonts, surfaces and textures use native allocation mechanisms. Their cleanup requires native calls independently of Odin's containers. Raw `free(font)` cannot release a font's maps, native font and textures.

## 3. Retained data

The proposed declarations below belong in the existing package, using its normal imports plus `core:mem`, `core:unicode/utf8` and `vendor:sdl3/ttf`.

~~~odin
@(private)
MISSING_GLYPH_KEY :: rune(-1)

@(private)
CachedGlyph :: struct {
	min_x, max_x: c.int,
	min_y, max_y: c.int,
	advance:      c.int,

	texture: ^sdl.Texture,
	src:     sdl.Rect,
}

Font :: struct {
	handle: ^ttf.Font,

	glyphs: map[rune]CachedGlyph,

	atlases: [dynamic]struct {
		texture:    ^sdl.Texture,
		cursor:     [2]c.int,
		row_height: c.int,
	},

	scale_mode: sdl.ScaleMode,
}

@(private)
Text := struct {
	allocator: mem.Allocator,

	font:         ^Font,
	default_font: ^Font,
	fonts:        [dynamic]^Font,

	alignment:      ttf.HorizontalAlignment,
	letter_spacing: f32,
	line_spacing:   f32,

	vertices:      [dynamic]sdl.Vertex,
	quad_textures: [dynamic]^sdl.Texture,
	indices:       [dynamic]c.int,
}{}
~~~

`Font` is an owned resource record. Applications retain its pointer and may query its native handle. They do not copy the record to create another owner, replace its cache fields or release its private atlas textures.

The glyph record keeps the native metrics needed for advances, baseline placement and identifying empty images. A nil texture means that no image has been uploaded. An empty glyph remains image-free while retaining its advance.

`MISSING_GLYPH_KEY` is an internal map key outside Unicode. All unavailable codepoints share that one entry. Map membership establishes acquired metrics; no separate missing-glyph record or readiness flag is needed. The key is never passed to a native codepoint query.

Each anonymous atlas record belongs only to its font's page array. Its cursor is the next insertion position in the current shelf, and its row height is the tallest padded image on that shelf. Page records can move when the array grows; glyphs retain native texture pointers, not pointers into that array.

`scale_mode` snapshots the renderer's default filter at font loading. Every page subsequently acquired by that font uses it. This field preserves a resource-level setting even if the application's default changes before the font acquires another page.

`Text.fonts` includes the default and application fonts for shutdown cleanup. The geometry buffers hold:

- Four vertices per entry in `quad_textures`.
- One native texture pointer per quad, in source drawing order.
- A generated index prefix retained across draws, extended only when a larger consecutive texture run needs it.

These are dynamic arrays because string length, acquired glyph count and font count have no agreed fixed limit. Clear `vertices` and `quad_textures` when another draw begins, retaining their capacity. Keep the index array's length and contents until shutdown; its length records how much of the invariant pattern has been generated. Measurement does not clear or use these buffers.

Font height, ascent, line skip, texture dimensions, UVs and per-string arrangements are not retained as additional state. Read cheap native properties when needed. Normalized UVs are generated from the cached source rectangle and native texture dimensions.

### Numeric choices

Use `f32` for layout and placement, matching graphics and allowing fractional spacing. Keep cached native metrics, atlas pixel coordinates and geometry indices as `c.int`, matching the SDL interfaces. Public integer metrics use Odin `int`, as existing native window queries do.

Use `int` for byte offsets, checkpoints and array indexing. Use `rune` for codepoints, converting actual Unicode values to `u32` at native calls.

## 4. Layout representation

Choose **local geometry during layout**, followed by final block placement.

The earlier alternative was to retain line ranges/widths, then decode the lines again to generate geometry. That has small per-line storage, but repeats glyph lookup, spacing and kerning across the full string.

The chosen flow uses the geometry already needed for drawing. Its additional storage is one texture pointer per visible glyph. It avoids the second complete layout walk and needs no named line or pen type. Wrapping can still revisit an overflowing word prefix; this is not a claim that every codepoint is processed exactly once.

The complete flow is:

~~~text
Decode a source codepoint
    Acquire glyph data and compute its advance
    Resolve a line break before accepting an overflowing codepoint
    For drawing, append local geometry

Finish a line
    Discard pending trailing separators where wrapping requires it
    Offset this line's vertices for alignment
    Accumulate block dimensions

Finish the block
    Apply block alignment offset, origin and transforms
    Submit consecutive runs of the recorded textures
~~~

Measurement uses the same layout scan with geometry emission disabled. It performs the same decoding, spacing, overflow and line-finalization decisions, without requesting images or constructing geometry.

This makes the data tradeoff explicit: drawing buffers the complete block's geometry until its dimensions are known, and keeps an extra texture pointer per quad. It does not keep a line table, per-glyph map pointers or string copies.

### Horizontal placement

For an ordinary codepoint:

~~~text
gap = 0 when there is no previous character on this line
gap = letter_spacing when either neighboring character is a tab
gap = native_kerning(previous, current) + letter_spacing otherwise

glyph_x = pen_x + gap
next_pen_x = glyph_x + glyph.advance
~~~

The previous character is the original codepoint, including when its image uses the missing glyph. A line starts with no previous character. Ignored controls do not replace it.

For ordinary glyph pairs, the native pair adjustment is added unchanged. Letter spacing is an additional distance between source characters, including spaces and tabs, with no addition after the final character or across a line break. A tab counts as one character for this addition. Scaling later scales the entire result.

Use one small private `glyph_gap` operation for the first-character rule, boundary letter spacing and native pair query. Skip native kerning when either neighboring codepoint is a tab. It returns the gap and whether any required native acquisition succeeded. It does not acquire glyphs, decode text, mutate a pen or return missing-glyph state. This shared placement rule is used by full layout and prefix fitting.

Pen position, previous codepoint and line-break candidates remain locals in the actual scan.

### Decoding and controls

Decode from byte offsets with `utf8.decode_rune(text[offset:])`. Advance by its returned byte count. The loop calls it only while bytes remain; it does not need a zero-progress guard.

The proposed input rules are:

- LF, CRLF and lone CR are explicit line breaks.
- ASCII space and tab are wrapping separators. NBSP and other Unicode codepoints are ordinary glyphs.
- A tab is one invisible layout character with advance `4 * f32(space.advance)`. It is a wrapping separator and remains one indivisible source codepoint for fitting. It has no kerning with either neighbor; ordinary letter spacing applies once at each existing boundary. After acceptance, the previous codepoint is the original tab.
- Other C0 controls and DEL are ignored without changing pen or previous character.
- Malformed UTF-8 uses the official decoder's replacement rune and consumed byte count.

These control policies are inferred, not a claim of general Unicode line breaking.

For a tab, acquire only the space glyph's cached metrics, calculate the fixed advance once, and use the same boundary-gap rule as the rest of the scan. Layout and fitting perform no four-space expansion or internal spacing/kerning loop. The advance is independent of the current column; there are no tab stops or tab-width settings.

Fixed four-space advance has precedent in [LÖVE's tab handling](https://github.com/love2d/love/blob/main/src/modules/font/TextShaper.cpp#L217-L245), using its [four-space constant](https://github.com/love2d/love/blob/main/src/modules/font/TextShaper.h#L80-L81). This proposal always applies its layout rule to tabs; the boundary letter-spacing and no-kerning rules are our explicit choices, not claimed inherited LÖVE semantics.

U+0000 is ignored by layout, allowing zero to represent “no previous character.” Direct public glyph queries retain native meanings, including for control codepoints; they do not report the layout-specific tab advance.

### Greedy wrapping

The shared scan handles unrestricted and wrapped text. Internal width zero means unrestricted layout; public wrapped calls require a positive width.

Keep the current byte offset, pen, previous codepoint, line number and whether this line has non-separator content as locals. For wrapping, also remember:

- The width and quad count immediately after the last non-separator codepoint.
- The latest usable separator run's first following byte, width before the run and quad count before the run.
- The quad count at this line's beginning.

Geometry counts are needed only when emitting. Measurement follows the same decisions without touching the geometry arrays. These values are working checkpoints, not a named layout-state object.

At every new line, reset the pen, previous codepoint, content flag and break/trailing-separator checkpoints. Record the retained quad count as the new line's beginning. After an explicit break, resume after its newline bytes, consuming CRLF together.

For each source codepoint:

1. Handle explicit breaks and ignored controls according to the rules above.
2. Acquire glyph data and calculate its candidate next pen without committing the character to the line. Ordinary drawing requests metrics and image together here; measurement requests metrics only. Tab placement uses only the space glyph's metrics and its fixed advance. Cache contents do not need rollback when placement changes.
3. Separator runs advance normally. A run after content establishes a break candidate. Leading indentation does not. Separator overflow alone never emits a soft break.
4. If a non-separator codepoint would exceed the wrapping width:
   - Prefer the saved separator boundary. Discard geometry after its saved quad count, finish the preceding line at the saved width, reset the pen/previous character, and restart at the first byte after that separator run.
   - If there is no separator candidate and this line already has content, finish before this codepoint and process it again on a fresh line.
   - If this is the first content codepoint, include it even when it overflows, retaining any leading indentation.
5. After acceptance, append any visible quad, commit the pen/previous character, and update the last-content checkpoint for a non-separator.
6. At an explicit break or end, finish the current line. Unrestricted width includes trailing separators. Wrapped width excludes them; trim any corresponding trailing quads to the last-content checkpoint.

Truncate working geometry with `resize(&Text.vertices, 4 * retained_quad_count)` and `resize(&Text.quad_textures, retained_quad_count)`. Both only shorten existing arrays, so these operations require no allocation or allocation-failure branch. Only the unfinished line's quads are discarded; glyph images acquired while scanning remain cached.

When a separator run causes wrapping, restart the entire overrun word prefix with a fresh pen, rather than subtracting its old position. Its initial kerning and letter spacing must be recalculated without the preceding word or separator.

Scan only until overflow. Do not repeatedly measure the whole remaining oversized word. A long word progresses through successive fitting prefixes. Each automatic break either retains already consumed content or accepts the first oversized content codepoint; there is no retry limit or progress guard.

Do not break immediately after accepting an oversized first codepoint. Continue to the next codepoint, so a following explicit newline is consumed normally without inserting an additional soft-break line.

### Completing lines and the block

Let `a` be 0, 0.5 or 1 for left, center or right alignment.

When a line of width `W` is complete, subtract `a * W` from that line's retained vertex x coordinates. Once the block width `B` is known, final placement adds `a * B`. Together this is exactly the line offset `a * (B - W)`, including for unrestricted text whose longest line is discovered later.

Measure natural width as the maximum completed line advance. Initialize it from the first completed line, rather than clamping against an initial zero. Wrapped block width is the supplied width.

Read native font properties into locals for the calculation. For a nonempty string laid out as N lines:

~~~text
line_step = font_line_skip + line_spacing
baseline(line_index) = font_ascent + line_index * line_step
block_height = font_height + (N - 1) * line_step
~~~

Blank lines count. An empty string has zero lines. A final explicit newline creates a final blank line. There is no spacing addition after the last line.

| Input | Measurement |
|---|---|
| Empty unrestricted text | `{0, 0}` |
| Empty wrapped text | `{width, 0}` |
| One explicit newline | Two blank logical lines |
| Whitespace-only nonempty text | One logical line; natural width includes its advances, wrapped alignment width is zero |

Apply negative spacing literally. Large negative values can reverse horizontal progress or baseline order and produce signed formula results. Measurements describe advances and line boxes, not tight painted bounds; overhangs can extend outside them.

### Prefix fitting

`measure_text_fit` is a separate first-line scan using the same glyph acquisition, gap and control rules. It requests metrics only.

Calculate each complete source codepoint's candidate pen. Accept it only if its resulting advance is within the supplied nonnegative width; stop before the first overflow or explicit break. Save the byte offset after the last accepted codepoint.

A tab uses its fixed advance plus the boundary gap and is accepted or rejected as one source codepoint. Ignored controls can be included in the accepted byte count without advancing. UTF-8 byte counts always finish at a decoder boundary.

Return `0, 0` for empty input. Do not force an oversized first glyph to fit or discard fitting spaces. Width zero can accept zero-advance prefixes. With unusual negative spacing, stop at the first overflow instead of searching later characters for a longer fitting prefix.

## 5. Glyph acquisition and atlas images

One private `font_glyph(font, codepoint, need_image)` operation returns a pointer to the cached glyph, or nil on native acquisition failure.

### Cache lookup and publication

1. Look up a pointer to the requested codepoint's existing entry.
2. On a miss, use `ttf.FontHasGlyph`. If unavailable, select `MISSING_GLYPH_KEY` and look up that entry instead.
3. If the chosen entry is absent, obtain native metrics into local outputs using the original codepoint.
4. After successful metrics acquisition, insert with `map_entry` and publish the initialized record through its returned pointer.
5. If an image is requested, absent, and the metrics have nonzero area, acquire and upload it before returning the pointer.

Odin documents addressable map lookup, and its installed `map_entry` returns entry pointers with an allocation result. New metrics can be acquired into locals before insertion. Existing records are mutated directly; there is no copied-record handoff/writeback protocol.

A pointer into the glyph map is used only until another insertion into that map. Native SDL_ttf cache activity and growth of the separate atlas array do not relocate it. Finish reading it into the current quad before acquiring the next glyph. The algorithm never stores glyph pointers in working arrays.

For unavailable codepoints, native metrics resolve to glyph index zero. Request its image with `GetGlyphImageForIndex(font.handle, 0, ...)`; ordinary entries use `GetGlyphImage`. The original unsupported identifiers are not retained in a second alias map. Repeated availability lookup is the cost of sharing one canonical cache entry.

The native distinction is verified in [SDL_ttf 3.2.2](https://github.com/libsdl-org/SDL_ttf/blob/release-3.2.2/src/SDL_ttf.c#L2915-L3042): missing-codepoint metrics and codepoint image lookup do not have identical behavior.

A zero metric width or height identifies an image-free glyph in the frozen ordinary-font configuration. Keep its advance. Do not request a surface merely to determine emptiness; native empty images can be represented by a 1×1 surface.

### Public property queries

`font_height`, `font_ascent`, `font_descent`, `font_line_skip` and `font_has_glyph` query the native font directly. `glyph_metrics` calls `ttf.GetGlyphMetrics` directly with local `c.int` outputs, then converts the results to public `int` values.

These queries resolve a nil argument to `Text.font` inline. They do not populate this implementation's glyph map or change spacing. The native font may populate its own internal data.

`font_has_glyph` reports actual availability, including false for unsupported characters whose missing glyph could be drawn. `glyph_metrics` reports the native missing-glyph metrics, matching those used by layout.

### Shelf packing

For a new visible image:

1. Obtain the owned native surface and image type.
2. Require the ordinary alpha image path. Report unsupported color/SDF images without publishing an image entry.
3. Add a one-pixel gutter on every side of the actual surface dimensions.
4. Try the font's existing pages in order, calculating candidate shelf positions locally.
5. If no page fits, create and append a page large enough for this padded image.
6. Lock the complete padded destination, fill the gutter and copy the image.
7. Unlock, then commit the shelf cursor/row height and the glyph's texture/source rectangle.
8. Destroy the temporary surface.

For each page, start from its cursor and row height. If the padded image does not fit horizontally, try x zero on the next row. Reject that candidate if the image exceeds the page dimensions. On success, the next x is the chosen x plus padded width, and the row height becomes the larger of its existing height and the new padded height. A new row starts with height zero before including this image.

A failed fit does not mutate the page, so a smaller later image can still use its remaining shelf. Do not retain a `full` flag.

Use a 512×512 base page. New dimensions are `max(512, padded_width)` by `max(512, padded_height)`. A base page holds 1 MiB of raw ARGB8888 pixels; this is not a claim about total native memory use. Native texture creation reports unsupported dimensions or resource failure.

Do not repack existing images. Shelf packing leaves unused space when image heights differ, potentially requiring more pages than skyline packing. The benefit here is its direct representation: a texture, cursor and row height per page, with no packing-node allocations or stable page addresses.

### Pixels, publication and failure

Use streaming ARGB8888 textures and `LockTexture`/`UnlockTexture`, following the native renderer's [upload path](https://github.com/libsdl-org/SDL_ttf/blob/release-3.2.2/src/SDL_renderer_textengine.c#L178-L305). Apply the font's captured filter to each new texture.

The returned ordinary alpha surface uses white RGB with glyph coverage in alpha. Initialize the gutter with transparent white, copy each source row using the surface and destination pitches, and store only the interior rectangle in `glyph.src`. The geometry uses the actual image dimensions; native metrics supply its baseline offset and advance.

A [texture lock is write-only](https://wiki.libsdl.org/SDL3/SDL_LockTexture). Initialize every pixel in the padded rectangle. No CPU shadow atlas or padded intermediate allocation is needed.

Keep candidate shelf coordinates local until upload succeeds. If creation or locking fails, the metrics remain cached, the image remains absent and the existing packing state is unchanged. A newly created empty page can remain owned and be reused. No reserved-hole accounting or rollback structure is required.

SDL already orders texture updates relative to its queued draws. No separate upload schedule is introduced. Native SDL_ttf can also retain CPU glyph data; this design does not claim the atlas replaces its internal cache.

## 6. Geometry and submission

Draw procedures use `Text.font` and invoke the shared layout with geometry enabled. Clear `vertices` and `quad_textures` at entry, including for an empty draw. Leave the generated index pattern intact.

For every accepted visible glyph:

- Its local image top-left is `{glyph_x + min_x, baseline - max_y}`.
- Its dimensions come from `src.w/h`; UVs come from `src` divided by the native texture dimensions.
- Append four `sdl.Vertex` values with the current `Gfx.color`, and one matching texture pointer.

Only the unfinished line's geometry can be shortened by wrapping. A completed line is aligned once and remains in source order.

After layout succeeds, construct the same block placement as texture drawing:

~~~text
current_transform * T(pos) * R(rotation) * S(scale) * T(-origin * block_size)
~~~

Before applying it, add `a * block_width` to each stored local x coordinate, completing the alignment calculation. Transform all vertices once. The normalized origin addresses the logical block, including the full supplied width for wrapped text.

Group consecutive equal entries in `quad_textures`. For a run of N quads beginning at Q:

- Use vertices `[4*Q : 4*(Q+N)]`.
- Use the first `6*N` indices of a run-local repeating pattern.
- Set that texture's blend mode from `Gfx.blend_mode`, then call `sdl.RenderGeometry`.

Extend the index prefix only when a run needs more than its existing length. Quad K in that prefix uses `{4*K, 4*K+1, 4*K+2, 4*K, 4*K+2, 4*K+3}`. Begin any extension at `len(Text.indices) / 6`; no separate initialized-count field is needed. Shorter runs in this or later draw calls reuse the appropriate prefix. Each vertex slice starts at that run's own first vertex, so its indices start at zero.

For example, an index array generated for 100 quads already supplies the first 30 indices needed for a later five-quad run. Retaining the pattern avoids regenerating its contents; clearing would already preserve its allocated capacity.

This avoids both texture-run records and passing the complete block's vertex array for every page. One atlas gives one submission for the string; alternating atlas textures give consecutive runs. Never reorder glyphs by texture, because spacing, transforms and overlap can make source order observable.

Native texture color/alpha modulation is ignored by geometry, as in existing texture drawing. Vertex tint and the shared blend mode supply the same drawing semantics. Zero scale is accepted.

If no quads were generated, return without submitting geometry. The layout dimensions are still meaningful for spaces and blank lines.

## 7. Loading, destruction and package lifetime

### Existing initialization

Extend `init` directly after the renderer and common state are established:

1. Call `ttf.Init`.
2. Reset `Text`, capture `context.allocator`, and initialize its ownership/working arrays with that allocator.
3. Open an SDL stream over the embedded font bytes and call `ttf.OpenFontIO` with stream ownership transferred through `closeio = true`.
4. Construct/register the owned font through the same private construction operation used by file loading.
5. Record/select the default font, set left alignment, and leave both spacing additions at zero.

Failure is essential startup failure: report and exit 1. No additional public initialization call, initialized flag or subsystem registration is needed.

The embedded bytes use `#load` and remain valid for the native font's lifetime. The eventual implementation adds the font and its matching license under `ngdk/assets`. This proposal does not copy assets.

### Application font loading

`load_font` converts the path with `strings.clone_to_cstring`, calls `ttf.OpenFont` with the supplied positive size, and releases the temporary path in that call.

A private `font_create` operation takes ownership of the acquired native handle. It allocates the record using `Text.allocator`, initializes its map/page array with that allocator, captures the default filter through `sdl.GetDefaultTextureScaleMode`, and appends the completed pointer to `Text.fonts`.

Registration is the last successful step. On an Odin allocation failure, release newly acquired resources and set an allocation-specific SDL error reason after cleanup. Return nil; the public loader reports once with path, size and reason. Native open failure is likewise reported once and returns nil.

This construction boundary is shared by embedded and file loading. It owns the supplied native handle on both success and failure. It does not select the resulting font or silently replace the active font.

### Early release

`destroy_font(nil)` does nothing. For a live application font:

1. Restore the default if this is the selected font.
2. Find/remove its pointer from `Text.fonts` with `unordered_remove`; ownership order has no meaning.
3. Release its atlas textures, delete the page array and glyph map, close the native font, and free the record using `Text.allocator`.

Keep the third step in a private `font_release` operation. Ownership-list mutation and selection belong in public destruction, not that release primitive. The same primitive can clean a newly constructed font before registration and release owned fonts during shutdown.

The default font is never returned by a public getter or loading operation. Do not add a default-destruction guard for a path the public surface does not provide.

`destroy_texture` takes the existing native texture pointer. Nil is a quiet no-op; otherwise call `sdl.DestroyTexture`. SDL tracks texture ownership and frees remaining textures with the renderer, so no texture list is introduced. Direct SDL destruction remains available.

Released pointers are invalid. Double destruction, copied font ownership and direct destruction of private atlas textures are caller errors; no stale-handle tracking is added.

### Existing shutdown

Before renderer destruction:

- Clear the selected/default pointers and release every font in the ownership array.
- Delete the font ownership array, `vertices`, `quad_textures` and `indices`, then reset `Text`.
- Call `ttf.Quit`.

Leave the existing input, window, renderer and SDL shutdown responsibilities where they are. Native [TTF_Quit](https://wiki.libsdl.org/SDL3_ttf/TTF_Quit) does not close fonts. Atlas textures must be released before their renderer.

There is no per-update text work or frame-boundary cleanup. Draw calls replace the current vertices and texture pointers; the shared index pattern remains until shutdown.

## 8. Failure contracts

Follow the existing error policy by operation meaning:

| Condition | Result |
|---|---|
| SDL_ttf or default-font startup fails | Report and exit 1. |
| Application font loading/allocation fails | Report once, return nil, preserve a relevant shared SDL error reason. |
| Requested codepoint is unavailable | Quietly use the font's canonical missing glyph; availability query returns false. |
| Layout metric or native pair acquisition fails | Report once, abort that text operation. |
| Image/page/lock acquisition fails | Report once, abort drawing; cached metrics and existing images remain usable. |
| Geometry submission fails | Report and stop the remaining runs of that draw. |
| Odin allocation for lazy cache or geometry growth fails | Report the actual allocator error and exit 1. |
| Empty string or supported nil destruction | Ordinary defined behavior, without diagnostics. |

Full/wrapped measurement returns `{0,0}` after acquisition failure. Fitting returns `0,0`; `glyph_metrics` returns zero metrics. These are empty failure results, not partial measurements or additional success flags. They can also describe legitimate empty results, so zero alone is not proof of failure. Diagnostics distinguish a failed calculation.

Since glyph/layout acquisition finishes before submission, a metric or image failure submits none of the current string. Earlier drawing calls remain. If submission itself fails after earlier texture runs succeeded, those runs remain drawn.

A failed image acquisition does not become a cached empty glyph. Keep successful metrics, leave the texture absent, and allow a later call to retry.

Report native failures immediately using their return value and `sdl.GetError()`. Library-originated failure reasons use `sdl.SetError`. Preserve native reasons through cleanup; publish local allocation/unsupported-image reasons after cleanup where applicable. No later unrelated SDL calls should replace the reason before return.

Examples of diagnostic content:

~~~text
ngdk.load_font: could not load 'assets/ui.ttf' at size 16: <reason>
ngdk.text: could not get metrics for U+0041: <reason>
ngdk.text: could not get kerning between U+0041 and U+0056: <reason>
ngdk.text: could not acquire the image for U+0041: <reason>
ngdk.text: could not submit text geometry: <reason>
ngdk.text: could not grow text geometry (<allocator error>).
~~~

The cache acquisition operation has the requested codepoint available and reports its failure once. The gap operation has both codepoints. Their callers propagate failure without repeating the diagnostic. Public native glyph queries report their own acquisition failures.

Use real allocation results where successful growth is required to preserve complete records or the quad/texture relationship. This follows the existing input-buffer policy. Do not manufacture capacity checks, retry allocators, per-append panic wrappers or a generic allocation handler.

Trust documented preconditions: initialized package, live owned fonts, Unicode codepoints, positive font/wrapping size, nonnegative fitting width and supported enum values. No new repeated initialization checks, nil-font invariant checks, finite-number checks, spacing clamps, inverse-transform checks, generation polling or caller-location parameters are introduced. Native filter getters/setters with valid renderer/texture and supported modes follow the existing convention of trusting those preconditions.

`get_error` continues borrowing the existing SDL error storage. Successful calls do not clear it, and its presence is never a failure test.

## 9. Private operations and source layout

The algorithm above determines these boundaries:

| Operation | Owned rule |
|---|---|
| `font_create(handle) -> ^Font` | Complete owned construction and final registration for the two loading paths. |
| `font_release(font)` | Release the resources contained in one font, without selection/list policy. |
| `font_glyph(font, codepoint, need_image) -> ^CachedGlyph` | Resolve/cache metrics and optionally acquire an image, returning the existing entry. |
| `glyph_gap(font, previous, current) -> (gap, success)` | First-character handling, boundary letter spacing and native pair acquisition, excluding kerning across tabs. |
| `layout_text(font, text, wrap_width, emit_geometry) -> (size, success)` | Shared placement, wrapping and block dimensions, with optional local geometry. |
| `draw_text_block(text, pos, wrap_width, scale, rotation, origin)` | Shared final placement and ordered submission for the two draw calls. |

`need_image` and `emit_geometry` are private distinctions for the actual drawing/measurement paths. They do not introduce public modes, a generic layout context or callbacks. Internal width zero selects unrestricted layout; fitting remains its own public scan.

Keep atlas placement/upload inline in glyph acquisition with short section comments. Keep the actual line scan and finalization in the shared layout procedure. A helper for a rectangle fit, quad append, alignment factor, font resolution or one-line state setter does not earn a separate boundary here.

Order `text.odin` as data/state, resource primitives, glyph acquisition, spacing/layout, common drawing, and public resource/state/measurement/query/drawing entries. Use the current section-marker style, natural blank-line groups, PascalCase types and one-line readable signatures/calls. Long procedures need visible meaningful steps, not a chain of tiny helpers.

Public tooltip notes follow the existing `//# signature` convention with two trailing spaces on the signature line, followed by short caller-facing descriptions. Explain units, active-font defaults, ownership and failure behavior where relevant. Packing and checkpoint mechanics belong in local implementation comments.

The eventual source changes are confined to:

- New `ngdk/text.odin`, plus embedded font/license assets.
- Text startup/cleanup in the existing `ngdk/ngdk.odin`.
- `destroy_texture` and its loading tooltip in `ngdk/graphics.odin`; `Gfx` gains no text fields.

Use the installed SDL_ttf binding. No new packing dependency, test suite, harness, sample changes, build infrastructure, unrelated DLL staging or implementation-record edits are part of this proposal.

## 10. Contract walkthroughs

These cases explain the proposed behavior; they do not prescribe a test harness.

- Native pair kerning -2 plus letter spacing 3 gives a gap of +1. Drawing at scale 2 scales that result along with the glyphs.
- Font height 18, line skip 20 and additional line spacing 4 give two baselines 24 units apart and a two-line block height of 42.
- Centered unrestricted `"Inventory\n12 items"` places both lines within the longer line's advance. Origin 0.5 anchors the complete block.
- A wrapped block of width 300 measures 300 wide even when its text is short. Its center origin is 150 units from its left edge.
- When `"one two"` breaks at the space, the space is consumed and `two` begins with a fresh pen. Indentation after an explicit newline remains.
- A too-wide first glyph is retained. A following explicit newline creates the normal following blank line, without an extra soft break.
- The UTF-8 prefix `"é"` contributes two source bytes to fitting. No result slices inside its encoding. A fitting tab contributes its one source byte as a whole.
- With space advance 5 and letter spacing 2, a tab advances 20 units. In `"A\tB"`, the two character boundaries add 2 units each, with no kerning across the tab. The tab's width does not depend on the current column.
- Repeated calls using the same supported glyphs reuse their metrics/images. Public metric queries alone do not populate this implementation's cache; measurement can populate metrics without acquiring images.
- Texture order A, B, A yields three runs. It is not regrouped into two submissions.
- A later draw reuses the existing index pattern. Only a run larger than any previously generated prefix extends it.
- Loading under a later temporary caller allocator does not change persistent font allocation. Destroying a selected application font selects the default and releases all that font's resources.

## 11. Grounding and reference boundaries

The current [graphics source](../ngdk/graphics.odin) establishes native textures, vertex tint, blend state, scalar broadcasting and placement. The current [runtime](../ngdk/ngdk.odin) establishes initialization ownership, the allocator lifetime, error retrieval and explicit frame coordination. Their source is authoritative over older notes.

Local implementation references inspected:

- `C:/dev/newt_dev/src/api_graphics.odin`: embedded/default font selection, fixed-size resource and metric vocabulary. Its Lua entry machinery and whole-string caches are not part of this implementation.
- `C:/code/tools/Odin/vendor/sdl3/ttf/sdl3_ttf.odin` and its `include/SDL_ttf.h`: installed SDL_ttf 3.2.2 signatures and native metric contracts.
- `C:/code/tools/Odin/vendor/sdl3/sdl3_render.odin`: native texture dimensions, filtering, locking and geometry signatures.
- `C:/code/tools/Odin/base/runtime/core_builtin.odin`: allocator capture, `map_entry`, `unordered_remove`, dynamic-array operations and record allocation.
- `C:/code/tools/Odin/base/runtime/dynamic_map_internal.odin`: entry relocation during map insertion/growth.
- `C:/code/tools/Odin/core/unicode/utf8/utf8.odin`: decoding and malformed-input progress.

Odin's [map documentation](https://odin-lang.org/docs/overview/#maps) documents pointer lookup. Native source references appear beside the acquisition, upload and shutdown rules they support. The resource-release behavior for ordinary textures follows [SDL renderer cleanup](https://github.com/libsdl-org/SDL/blob/release-3.4.2/src/render/SDL_render.c#L5306-L5360).

Newt supplies related interface precedent, not identical layout semantics. In particular, its ordinary draw explicitly forces left alignment, and several omitted-font metric implementations resolve to its built-in font. This proposal applies alignment to both drawing operations and consistently resolves queries to the selected font.

The local-geometry layout, shelf representation and exact control/empty-result policies are proposal choices. No packing-density or frame-time benchmark is claimed.

## Inferred choices

The following choices complete behavior or implementation details that were not explicitly settled by the user. They are concrete recommendations for this proposal, not attributed prior decisions. The agreed changes to allocator ownership, consolidated text state, direct glyph mutation, canonical missing storage and shelf packing remain the basis above.

| ID | Choice and reason |
|---|---|
| **I1** | Keep public `Font`, private `CachedGlyph`, native alignment values and five-value glyph metrics. Include the six font/glyph property queries; omit a public kerning query in this candidate. The remaining getter was discussed but not finally selected. |
| **I2** | Build local geometry during the shared layout scan, align completed vertex ranges, and retain one texture pointer per quad. This resolves the previously open scratch-layout choice without a line table or repeated full-string placement pass. It trades per-line records for per-quad texture metadata and buffering the block. |
| **I3** | Use Newt's embedded iA Writer Quattro at 16 points as the essential default; `set_font(nil)` restores it. The exact asset, size and reset contract were recommended precedent. |
| **I4** | Default to left alignment and zero additive spacing. Letter spacing occurs only between characters. Empty natural/wrapped results are `{0,0}`/`{width,0}`; nonempty height follows the stated font-height/baseline formula. Negative spacing is applied literally. |
| **I5** | Recognize LF/CRLF/CR; use ASCII space/tab separators, ignored remaining C0/DEL controls, and the official replacement-rune decoder behavior. A tab is one invisible character with advance four times the space glyph's advance, no kerning at either boundary and one letter-spacing addition per existing boundary. It remains indivisible for fitting, with no tab stops, width setting or four-space expansion. These are explicit proposed control policies. |
| **I6** | Natural width retains trailing spaces; wrapped line alignment excludes trailing separators and their quads. Separator-only overflow does not create lines. Explicit indentation remains, even when it contributes to an oversized first-content placement. |
| **I7** | Fitting examines the first logical line, accepts complete source codepoints, stops at first overflow/break, includes fitting whitespace and does not force an oversized glyph. Width zero is valid. |
| **I8** | Use native glyph index zero quietly for unavailable codepoints, stored under internal key -1. Public availability remains false; metric queries return native fallback metrics. Native rasterization settings remain fixed, with no generation tracking. |
| **I9** | Start atlas pages at 512×512, enlarge for oversized images, initialize one transparent-white gutter pixel per side, use streaming ARGB8888 locks, and commit shelf state only after upload. No repacking or eviction. |
| **I10** | Capture filtering when the font loads and reuse it for later pages, making filter choice stable for the resource. |
| **I11** | Support ordinary alpha glyph images. A native color/SDF image aborts that draw with a diagnostic instead of being silently reinterpreted or adding another rendering mode. |
| **I12** | Native text acquisition failure aborts the operation, with the documented empty measurement/query results. Lazy Odin allocation failure is terminal; load-time acquisition can return nil. Geometry is submitted only after successful layout/image acquisition. |
| **I13** | Nil destruction is harmless, and destroying a selected application font restores the default. These complete the agreed early-release/shutdown ownership model. Ordinary textures continue using SDL's existing ownership tracking. |
| **I14** | Retain the generated quad-index pattern across draws until shutdown. Extend only its missing tail when a larger texture run needs it; use array length as the initialized-prefix count. Vertices and quad texture pointers remain per-draw data. |
