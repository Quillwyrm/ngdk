# Fixed-grid bitmap fonts

**Status:** implemented in `ngdk/text.odin` and the API reference.

The stream-ownership and allocation-failure guidance below is superseded by [FAILURE_POLICY_REFINEMENT.md](FAILURE_POLICY_REFINEMENT.md).

Based on [bmpf.pdf](C:/Users/theja/Desktop/bmpf.pdf), [bmpf2.pdf](C:/Users/theja/Desktop/bmpf2.pdf), [bmp3.pdf](C:/Users/theja/Desktop/bmp3.pdf), the subsequent review, and the current [text implementation](../../ngdk/text.odin). [AGENTS.md](../../AGENTS.md), the [review checklist](../../docs/review%20checklist.md) and [error conventions](../../docs/error%20conventions.md) govern the implementation. Choices beyond the discussions are collected at the bottom.

## Contract

Load a fixed-cell image as a `Font`, then use the existing text API for drawing, measurement, wrapping, spacing, alignment, transforms and pixel snapping.

The image supplies glyph pixels and fixed metrics. Keep its acquisition separate from SDL_ttf font loading. Both sources supply the existing glyph records to the same layout and rendering code.

- Cells run left to right, then top to bottom.
- Each Unicode codepoint in the mapping string identifies one cell.
- Cell dimensions determine the glyph bounds and horizontal advance. Do not scan image contents for character boundaries or visible bounds.
- Bitmap fonts have no pair kerning. Additional letter and line spacing retain their existing meanings.
- One authored pixel occupies one unscaled drawing unit. Bitmap images and metrics remain unchanged when display density changes.
- Bitmap fonts start with nearest filtering and have no generated glyph gutter.
- Missing spaces advance invisibly by one cell; missing tabs advance invisibly by four. Explicitly mapped spaces and tabs use their authored cells.
- Other missing characters use mapped `?` when available; otherwise they advance invisibly by one cell.
- Cell height supplies height, ascent and normal baseline advance. Descent is zero.
- A loaded font owns its atlas and CPU storage. `destroy_font` releases it early; shutdown releases remaining fonts.

This milestone adds fixed-grid image fonts. Variable-width detection, metadata formats and independently configurable font density are outside its scope.

## Public surface and mappings

Add these constant strings and overloads in `text.odin`:

```text
GLYPHS_ASCII
GLYPHS_CP437

load_bitmap_font(path: string, cell_size: [2]i32, glyphs: string = GLYPHS_ASCII) -> ^Font
load_bitmap_font(data: []u8, cell_size: [2]i32, glyphs: string = GLYPHS_ASCII) -> ^Font
```

Apply `#no_broadcast` to `cell_size` in both implementations, matching existing dimension arguments. A failed load reports and returns nil. No other public procedure signature changes.

Proposed usage after implementation:

```odin
font := gd.load_bitmap_font("font.png", {8, 8})
gd.set_font(font)
gd.draw_text("HELLO WORLD", {20, 20}, 2)

digits := gd.load_bitmap_font("digits.png", {8, 8}, "0123456789")
dos := gd.load_bitmap_font("dos.png", {8, 16}, gd.GLYPHS_CP437)
```

`GLYPHS_ASCII` contains the 95 printable ASCII characters in codepoint order, space through tilde. Its first cell is space. The mapping describes an atlas arrangement; it does not detect the arrangement of an arbitrary image.

`GLYPHS_CP437` describes the graphical 256-cell DOS arrangement using Unicode characters:

- Cell `0x00` is U+0000, preserving the initial blank slot.
- Cells `0x01..0x1F` use this sequence: `☺☻♥♦♣♠•◘○◙♂♀♪♫☼►◄↕‼¶§▬↨↑↓→←∟↔▲▼`.
- Cells `0x20..0x7E` contain their ASCII characters.
- Cell `0x7F` is U+2302 HOUSE.
- Cells `0x80..0xFF` follow the [Microsoft CP437 Unicode table](https://www.unicode.org/Public/MAPPINGS/VENDORS/MICSFT/PC/CP437.TXT).

The [Linux graphical mapping](https://github.com/torvalds/linux/blob/master/drivers/tty/vt/cp437.uni) provides a reference for the control-range symbols. Use the explicit sequence above where that table offers aliases.

These are ordinary mapping strings, not runtime encoding conversion. `draw_text("☺", pos)` still receives UTF-8. NUL occupies a mapping cell but remains skipped by ordinary text layout. Existing line-break and control-character handling is unchanged.

Integer division selects complete cells; unused cells and partial edge pixels are ignored. Repeated codepoints select their last cell through ordinary map replacement. An explicitly empty mapping contains no authored characters and uses the missing-character and whitespace rules below.

## Data and source distinction

Add `cell_size: [2]i32` to `Font`, alongside its native handle and nominal size. The resulting resource record is:

```odin
Font :: struct {
	handle: ^ttf.Font,
	size:   f32,

	// Authored cell dimensions for bitmap fonts; native fonts use size and handle.
	cell_size: [2]i32,

	// Memory-loaded native fonts own the stream and bytes borrowed by SDL_ttf.
	source_io:    ^sdl.IOStream,
	source_bytes: []u8,

	glyphs: map[rune]CachedGlyph,

	atlases: [dynamic]struct {
		texture:    ^Texture,
		cursor:     [2]c.int,
		row_height: c.int,
	},

	// Subsequently generated native-font pages retain the selected filter.
	texture_filter: sdl.ScaleMode,
}
```

The distinction follows the resource's actual contents:

| Resource | Native handle | Other source data |
|---|---|---|
| SDL_ttf font | Non-nil | Nominal size, optional owned stream and bytes |
| Bitmap font | Nil | Cell dimensions and one owned atlas texture |
| Failed acquisition | The entire `^Font` is nil | No published resource |

`source_bytes` and `source_io` already exist for memory-loaded native fonts. The first owns encoded font data; the second is a reader over those bytes, which SDL_ttf can access later. Release the native font, then the reader, then the bytes. Bitmap image decoding finishes during loading, so both fields remain empty.

Retain explicit stream ownership: the existing loader passes `false` to `ttf.OpenFontIO` and closes the reader itself on failure or destruction. SDL_ttf 3.2.2 does not close an automatically owned stream on every opening failure. [Native opening paths](https://github.com/libsdl-org/SDL_ttf/blob/release-3.2.2/src/SDL_ttf.c#L2035-L2047)

Keep `CachedGlyph` unchanged. Native metrics and bitmap cell metrics both use its integer bounds and advance. Each mapped bitmap record contains:

```text
min_x = 0        max_x = cell_width
min_y = 0        max_y = cell_height
advance = cell_width
texture = owned atlas texture
src = the complete cell rectangle
```

The bitmap atlas occupies one entry in the existing owned atlas list. Its shelf cursor and row height are unused. Glyph records reference that texture; they do not own independent texture references.

The existing `texture_filter` field remains necessary for native fonts that generate further pages. Bitmap construction sets its actual texture to nearest directly; it needs no additional retained filter policy.

Use `Runtime.allocator` for the font record, map and container storage. No per-font allocator, stored raster scale, new font-kind enum, procedure pointers, separate bitmap registry or additional `Text` state is needed. The image bytes and mapping string are consumed during loading, without being retained.

Use `i32` for cell dimensions, metric records and SDL source rectangles. Use `int` for counts and iteration. Keep the existing `f32` layout arithmetic and public measurements.

## Acquisition and publication

Keep the existing native `font_create` operation focused on its current ownership contract. It takes an SDL_ttf font and optional owned source storage. Do not extend it with bitmap-only arguments.

Add these private operations and the public overload group:

```text
load_bitmap_font_from_file(path, cell_size, glyphs) -> ^Font
load_bitmap_font_from_memory(data, cell_size, glyphs) -> ^Font
create_bitmap_font(texture: ^Texture, cell_size: [2]i32, glyphs: string) -> ^Font
```

The first two have the public signatures shown above. Their shared constructor earns its boundary by taking ownership, building complete glyph data and registering the completed resource. No additional loading, validation or allocation helpers are prescribed.

### Loading paths

Both loading implementations first enforce positive cell dimensions. This is an actual precondition for the divisions used to derive the grid. Keep the direct check at each public entry.

Acquire the texture through the existing `load_texture` overload. If it returns nil, return nil without another diagnostic: texture loading already reports the path or byte count and cause.

Pass the acquired texture to `create_bitmap_font`. If construction fails, report its cause once with the file path or byte count and cell dimensions. Do not wrap an already-reported texture-loading failure.

The memory overload needs no retained copy of the encoded image. The existing image loader closes its stream and finishes decoding before returning, unlike SDL_ttf's retained font streams.

### Bitmap construction

The constructor owns the supplied texture on success or failure. Its input comes from successful texture acquisition, so do not add a nil-texture guard.

1. Count mapping characters with `utf8.rune_count_in_string` and derive complete columns and rows by integer division. Reject a mapping with more codepoints than complete cells.
2. Allocate the font with `Runtime.allocator`. Initialize its glyph map and atlas list with the same allocator, and record `cell_size`.
3. Attach the supplied texture to the owned atlas list. If this attachment fails, release the unattached texture explicitly. After attachment, common font cleanup owns it.
4. Iterate the mapping string and populate fixed metrics, source rectangles and the texture reference.
5. Prepare the canonical missing glyph and any missing space or tab records.
6. Set the valid acquired texture to `.NEAREST`.
7. Append the fully prepared font to `Text.fonts` and return it.

Use ordinary Odin UTF-8 string iteration with a separate `cell_index`. The second value from string iteration is a byte offset, so it must not be used to select cells. Derive a cell's column and row from `cell_index`, then increment it for every decoded codepoint.

Use the existing `map_entry` operation where insertion must expose allocator failure. A capacity hint alone does not prove insertion cannot allocate. Copy any needed record before another insertion; do not retain map-entry pointers through construction steps that insert keys.

Do not copy, repack, rasterize or add padding around the authored image. Its RGBA pixels enter the existing tinted texture-rendering path directly.

### Failure and cleanup

Construction failure returns nil after releasing acquired resources. Supply the unprefixed cause through `sdl.SetError`, following native `font_create`, and let the loading caller add useful operation context.

- Before a record exists, release the texture explicitly.
- Before the texture is attached, it still needs explicit release alongside record cleanup.
- After attachment, use `font_release` for the unregistered partial record.
- Publish the cause after cleanup so cleanup cannot overwrite it.
- Do not append a partially prepared font to `Text.fonts`.

Include actual allocation errors in allocation causes. For an oversized mapping, describe the image's complete-cell capacity and the number of supplied characters. File-path or byte-count context belongs in the loading caller's diagnostic.

Setting nearest needs no new failure branch under these preconditions. SDL 3.4.2's implementation accepts this mode and valid textures, including their native backing textures. [SDL implementation](https://github.com/libsdl-org/SDL/blob/release-3.4.2/src/render/SDL_render.c#L2007-L2024)

## Glyph lookup and queries

### Missing characters and whitespace

During construction, populate `MISSING_GLYPH_KEY` with a value copy of mapped `?`, if present. Otherwise use an image-less record with one cell of advance and zero image bounds.

When space or tab is absent, insert an image-less record with zero bounds: one cell of advance for space, four for tab. Preserve explicitly mapped whitespace. These prepared records prevent spaces from falling through to `?`; a mapping of `"ABC?"` still draws `"A B"` with an invisible gap. All authored cells advance by one cell.

`get_or_create_glyph` keeps its initial map lookup. After a miss on a bitmap font, return the prepared canonical missing entry. Do not insert another alias for each unavailable codepoint, report a missing character, or call SDL_ttf.

Native glyph acquisition remains as implemented, including its existing tab and missing-glyph behavior.

### Public font and glyph queries

Add the source distinction directly to the existing query procedures:

| Query | Bitmap result |
|---|---|
| `font_height` | Cell height |
| `font_ascent` | Cell height |
| `font_descent` | Zero |
| `font_line_skip` | Cell height |
| `glyph_metrics` | Mapped or fallback record, in drawing units |
| `font_has_glyph` | Whether an authored mapping exists |

For bitmap `glyph_metrics`, use `get_or_create_glyph` and convert the returned integer fields to `f32`. Do not acquire native metrics. Keep the native query branch unchanged.

For bitmap `font_has_glyph`, an entry with a non-nil texture identifies an authored cell. All authored entries have their image at load time, even when its pixels are transparent; synthesized spaces and tabs have no texture. They remain available to layout while `font_has_glyph` reports false for them. Native fonts continue querying `ttf.FontHasGlyph` directly.

## Shared layout and drawing

### Units and spacing

Font pixels are the integer units supplied by each source. Where a procedure converts between those pixels and drawing units, derive its scale locally:

```odin
raster_scale := Window.dpi_scale if font.handle != nil else 1
```

There is no scale accessor or retained field. Do not pass this derived value through unrelated existing signatures.

Apply it in the current conversion sites:

- `glyph_gap`: convert additional letter spacing into font pixels.
- `find_text_line`: compare candidate advance divided by this scale against the original drawing-space wrap width.
- `measure_text_block`: convert line spacing into font pixels and measured dimensions back to drawing units.
- `measure_text_fit`: retain comparison and return conversion in drawing units.
- `draw_text_block`: convert wrap width and line spacing into font pixels, then divide the per-draw scale by this factor for final placement.

In `glyph_gap`, retain the existing first-character rule. Bitmap fonts return the additional spacing without querying kerning. Native tab boundaries retain their existing spacing-only rule, and native character pairs retain native kerning.

Select native or cell-derived font dimensions before the relevant layout and geometry loops. Measurement needs height and line advance; drawing also needs ascent. Do not introduce a metrics snapshot type or accessor collection to carry those few values.

Keep both wrapped and unrestricted line planning on the existing algorithms. Keep candidate comparisons in drawing units so measurements remain exact fitting limits. Do not add epsilon comparisons, rounding corrections or bitmap-specific wrapping branches.

### Geometry and submission

Choose padding once near the drawing setup:

```odin
padding: i32 = 1 if font.handle != nil else 0
```

Replace the current fixed one-pixel offsets and two-pixel expansions with this value in glyph positions, quad dimensions and UV bounds. With zero padding, a bitmap glyph samples exactly its cell rectangle. With one, native glyphs retain their existing transparent-white gutter and expanded quad.

Existing image-acquisition control flow remains sufficient. Authored bitmap records already have textures. Synthesized image-less records have empty bounds. Consequently neither reaches `upload_glyph`; do not add a redundant font-kind check to that procedure.

Keep block alignment, origin, transforms, per-line snapping, reusable indices, texture-run ordering and submission shared. Existing buffers need no new fields. Ordinary bitmap text uses its one atlas texture throughout the draw.

### Display density

`resize_fonts_for_dpi` skips bitmap fonts before calling SDL_ttf or clearing any resource data. Preserve their glyph map, atlas and dimensions.

The renderer still applies normal window DPI scaling. At display scale two, an authored 8 by 8 cell occupies eight drawing units and sixteen physical pixels per axis. No bitmap-specific window behavior or target scaling is needed.

At fractional display scales or zoom, authored pixels may occupy unequal numbers of physical pixels. Existing filtering and snapping controls retain their independent purposes; this milestone does not add a pixel-perfect presentation mode.

## Destruction and existing lifetime

Update `font_release` so `ttf.CloseFont` is called only for an existing native handle. That branch handles a valid new resource state, rather than concealing misuse.

The existing atlas destruction, container deletion and record release apply to both sources. Bitmap fonts have no retained source stream or bytes. Their shared texture is destroyed once through the atlas list, not once per glyph.

`destroy_font` keeps its existing selection restoration and ownership-list removal. Shutdown continues releasing `Text.fonts` through `font_release`. No additional registry, public lifetime procedure, initialization stage or texture ownership counter is required.

## Organization, comments and reference

Keep the domain in `text.odin`. Place mapping constants with the public font data, the bitmap constructor with resource primitives, and its loading implementations beside the existing loaders. Preserve the existing progression from data through primitive operations and shared layout to public entry points.

Keep calls on readable single lines, use PascalCase for types, and separate meaningful flow steps with blank lines. Public comments describe the operation briefly. Internal comments should explain the source distinction, construction/publication stages, entry-pointer lifetime and coordinate conversion where those are not obvious from the expressions.

When the implementation is authorized, update the text reference and API index with:

- The loader overloads and mapping constants.
- The fixed-cell contract, default mapping, fallback and whitespace behavior.
- The nearest-filter default and authored-color behavior.
- Bitmap metrics and display-density behavior.
- `font.handle` being nil for a bitmap font, while the `^Font` remains valid.

The current color-glyph limitation applies to SDL_ttf glyph acquisition; qualify that wording instead of claiming authored colored atlases are unsupported. Keep detailed format behavior in the reference rather than expanding every tooltip comment.

Do not change the maintained reference ahead of implementation. Leave the implementation record and the existing hello source unchanged during proposal work.

## Failure policy and verification

| Condition | Behavior |
|---|---|
| Nonpositive cell dimension | Direct earned `ensure` before image acquisition |
| Image cannot be acquired | Existing texture diagnostic, then nil |
| More mapping characters than complete image cells | Contextual bitmap-font diagnostic, then nil |
| Font-construction allocation fails | Release acquired resources, report cause with loading context, then nil |
| Space or tab is not mapped | Invisible one-cell space or four-cell tab |
| Other character is not mapped | Defined replacement or invisible cell advance |
| Native glyph acquisition or draw submission fails | Existing text failure conventions |

Do not add success booleans, duplicate initialization checks, error storage, additional Unicode validation or checks on states excluded by construction. A successfully published bitmap font has complete lookup data and a valid owned atlas.

Writing this proposal requires source inspection, not builds or a prototype. After source implementation:

1. Run the library check and rebuild the hello executable.
2. Use a small authored atlas to inspect custom Unicode mapping, row transitions, ASCII and graphical CP437. Verify that codepoints after multibyte characters still select consecutive cells.
3. Compare measurement, wrapped drawing and prefix fitting, including exact measured-width limits, missing characters, explicit/synthetic whitespace and blank lines. With `"ABC?"` mapped, spaces must remain invisible and advance one cell; synthesized spaces and tabs must return false from `font_has_glyph`.
4. Inspect spacing, alignment, origins, transforms and per-line snapping for both font sources. Native glyphs must retain their gutter; bitmap glyphs must not sample neighboring cells.
5. Check density changes preserve bitmap data and drawing dimensions while native fonts refresh. Check actual high-density output where hardware is available; do not claim hardware validation from compilation.
6. Exercise destruction and shutdown ownership. Bitmap font cleanup must not call SDL_ttf, and the atlas must be released once.

Use temporary validation only when it resolves a concrete uncertainty, then remove it. No permanent test suite or separate harness is part of this milestone. Visually review every changed procedure and surrounding flow before reporting completion.

## Proposal housekeeping

The seven completed milestone proposals were removed while preparing this document. `FONT_CACHE_EXPLORATION.md` remains as open native font-cache research, with its obsolete milestone link removed.

The maintained reference, error policy, review checklist, implementation record, `AGENTS.md` and the PDFs remain in place. This proposal does not select a native font-cache optimization.

## Inferred implementation choices

The following choices make the proposal implementable but were not all explicitly settled in the PDFs:

1. **Placement and representation:** keep the feature in `text.odin`, add only `Font.cell_size`, and reuse the existing glyph map, atlas list and ownership list. No additional package state or named resource types.
2. **Construction boundary:** use two private loading implementations and one private constructor owning an acquired texture. Reuse existing texture loading and its diagnostics; retain native `font_create` as a separate operation.
3. **Mapping inputs:** retain the ordinary grid-division and map-replacement behavior described above, including an explicitly empty mapping. These require no additional handling paths.
4. **Mapping decoding:** use normal Odin UTF-8 iteration and rune counting, without another validation pass or retained encoding state. The CP437 constant uses the exact graphical prefix and extended mapping specified above.
5. **Prepared special records:** build the canonical missing entry and any synthesized whitespace during loading, rather than inserting data on the first bitmap draw or measurement. Do not copy a fallback record into a new key for every missing character.
6. **Presence queries:** identify authored bitmap entries by their non-nil texture. This is a construction invariant, not a rule applied to lazy native glyphs.
7. **Full-cell bounds:** transparent pixels are part of a mapped cell's bounds. Do not inspect alpha to invent tighter metrics or skip mapped cells.
8. **Filtering:** set bitmap textures to nearest independently of the renderer's texture default. Preserve native fonts' existing captured default. No new public filtering setter is introduced.
9. **Resource failure:** mismatched image capacity is a failed resource load, while nonpositive cell dimensions are caller misuse. Constructor allocation failures remain recoverable through nil, consistent with current font acquisition.

