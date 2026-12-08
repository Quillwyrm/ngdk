package ngdk

import "core:c"
import "core:fmt"
import "core:mem"
import "core:os"
import "core:slice"
import "core:strings"
import "core:unicode/utf8"
import sdl "vendor:sdl3"
import ttf "vendor:sdl3/ttf"


// Font resources --------------------------------------------------------------------------------

// Printable ASCII in cell order, starting with space.
GLYPHS_ASCII :: " !\"#$%&'()*+,-./0123456789:;<=>?@ABCDEFGHIJKLMNOPQRSTUVWXYZ[\\]^_`abcdefghijklmnopqrstuvwxyz{|}~"

// Graphical CP437 in cell order, expressed as Unicode rather than encoded bytes.
GLYPHS_CP437 :: "\x00☺☻♥♦♣♠•◘○◙♂♀♪♫☼" +
	"►◄↕‼¶§▬↨↑↓→←∟↔▲▼" + GLYPHS_ASCII + "⌂" +
	"ÇüéâäàåçêëèïîìÄÅ" +
	"ÉæÆôöòûùÿÖÜ¢£¥₧ƒ" +
	"áíóúñÑªº¿⌐¬½¼¡«»" +
	"░▒▓│┤╡╢╖╕╣║╗╝╜╛┐" +
	"└┴┬├─┼╞╟╚╔╩╦╠═╬╧" +
	"╨╤╥╙╘╒╓╫╪┘┌█▄▌▐▀" +
	"αßΓπΣσµτΦΘΩδ∞φε∩" +
	"≡±≥≤⌠⌡÷≈°∙·√ⁿ²■\u00a0"

@(private)
MISSING_GLYPH_KEY :: rune(-1)

@(private)
CachedGlyph :: struct {
	// Cached metrics and untransformed text geometry use font pixels.
	min_x, max_x: i32,
	min_y, max_y: i32,
	advance:      i32,

	texture: ^Texture,
	src:     sdl.Rect,
}

// A native font loaded at a fixed size, or a fixed-cell bitmap font.
Font :: struct {
	handle: ^ttf.Font,
	size:   f32,

	// Bitmap fonts have no native handle; their cells supply fixed metrics in drawing units.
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

	// Generated native-font pages keep the filter selected when loading the font.
	texture_filter: sdl.ScaleMode,
}


// State ----------------------------------------------------------------------------------------

@(private)
Text := struct {
	font:         ^Font,
	default_font: ^Font,
	fonts:        [dynamic]^Font,

	alignment:      ttf.HorizontalAlignment,
	letter_spacing: f32,
	line_spacing:   f32,
	pixel_snapping: bool,

	// Four vertices per quad-texture entry. Indices retain a reusable initialized prefix across draws.
	vertices:      [dynamic]sdl.Vertex,
	quad_textures: [dynamic]^Texture,
	indices:       [dynamic]c.int,

	// Keep line boundaries and layout origins until the complete block can be placed.
	lines: [dynamic]struct {
		vertex_end: int,
		pos:        [2]f32,
	},
}{}


// Resource primitives ---------------------------------------------------------------------------

// Release one font's native resources, cached storage and record.
// Selection and the ownership list are handled by the caller.
@(private)
font_release :: proc(font: ^Font) {
	for atlas in font.atlases {
		sdl.DestroyTexture(atlas.texture)
	}
	delete(font.atlases)
	delete(font.glyphs)

	if font.handle != nil {
		ttf.CloseFont(font.handle)
	}
	if font.source_io != nil {
		_ = sdl.CloseIO(font.source_io)
	}
	delete(font.source_bytes, Runtime.allocator)
	free(font, Runtime.allocator)
}

// Take ownership of the native font and any supplied source storage on success or failure.
// Register it for shutdown only after its storage and settings are ready.
@(private)
font_create :: proc(handle: ^ttf.Font, size: f32, source_io: ^sdl.IOStream = nil, source_bytes: []u8 = nil) -> ^Font {
	font, allocation_error := new(Font, Runtime.allocator)
	if allocation_error != nil {
		ttf.CloseFont(handle)
		if source_io != nil {
			_ = sdl.CloseIO(source_io)
		}
		delete(source_bytes, Runtime.allocator)

		reason, _ := fmt.enum_value_to_string(allocation_error)
		sdl.SetError("Could not allocate memory for the font (%.*s)", c.int(len(reason)), raw_data(reason))
		return nil
	}

	font.handle       = handle
	font.size         = size
	font.source_io    = source_io
	font.source_bytes = source_bytes

	font.glyphs  = make(type_of(font.glyphs), Runtime.allocator)
	font.atlases = make(type_of(font.atlases), Runtime.allocator)
	_ = sdl.GetDefaultTextureScaleMode(SDL_Renderer, &font.texture_filter)

	_, allocation_error = append(&Text.fonts, font)
	if allocation_error != nil {
		font_release(font)

		reason, _ := fmt.enum_value_to_string(allocation_error)
		sdl.SetError("Could not allocate memory to track loaded fonts (%.*s)", c.int(len(reason)), raw_data(reason))
		return nil
	}
	return font
}

// Own the supplied texture, populate fixed cell metrics, then register the completed font.
// Failure releases the texture and partial font, leaving a cause for the loading caller to report.
@(private)
create_bitmap_font :: proc(texture: ^Texture, cell_size: [2]i32, glyphs: string) -> ^Font {
	columns := int(texture.w / cell_size.x)
	rows := int(texture.h / cell_size.y)
	glyph_count := utf8.rune_count_in_string(glyphs)
	if glyph_count > columns * rows {
		sdl.DestroyTexture(texture)
		sdl.SetError("Image has %lld complete cells, but the mapping contains %lld characters", i64(columns * rows), i64(glyph_count))
		return nil
	}

	font, allocation_error := new(Font, Runtime.allocator)
	if allocation_error != nil {
		sdl.DestroyTexture(texture)

		reason, _ := fmt.enum_value_to_string(allocation_error)
		sdl.SetError("Could not allocate memory for the font (%.*s)", c.int(len(reason)), raw_data(reason))
		return nil
	}
	font.cell_size = cell_size

	font.glyphs  = make(type_of(font.glyphs), Runtime.allocator)
	font.atlases = make(type_of(font.atlases), Runtime.allocator)

	// Once attached, the atlas is released by common font cleanup.
	_, allocation_error = append(&font.atlases, {texture = texture})
	if allocation_error != nil {
		sdl.DestroyTexture(texture)
		font_release(font)

		reason, _ := fmt.enum_value_to_string(allocation_error)
		sdl.SetError("Could not allocate memory for the bitmap font atlas (%.*s)", c.int(len(reason)), raw_data(reason))
		return nil
	}

	// UTF-8 byte offsets do not select cells. Each decoded codepoint consumes one cell.
	cell_index := 0
	for codepoint in glyphs {
		_, entry, _, allocation_error := map_entry(&font.glyphs, codepoint)
		if allocation_error != nil {
			font_release(font)

			reason, _ := fmt.enum_value_to_string(allocation_error)
			sdl.SetError("Could not allocate memory for bitmap glyphs (%.*s)", c.int(len(reason)), raw_data(reason))
			return nil
		}
		entry^ = {
			max_x   = cell_size.x,
			max_y   = cell_size.y,
			advance = cell_size.x,
			texture = texture,
			src     = {i32(cell_index % columns) * cell_size.x, i32(cell_index / columns) * cell_size.y, cell_size.x, cell_size.y},
		}
		cell_index += 1
	}

	// Copy the replacement before inserting: map growth can move existing entries.
	missing_glyph, has_question_mark := font.glyphs['?']
	if !has_question_mark {
		missing_glyph.advance = cell_size.x
	}
	for codepoint in ([3]rune{MISSING_GLYPH_KEY, ' ', '\t'}) {
		_, entry, inserted, allocation_error := map_entry(&font.glyphs, codepoint)
		if allocation_error != nil {
			font_release(font)

			reason, _ := fmt.enum_value_to_string(allocation_error)
			sdl.SetError("Could not allocate memory for bitmap glyphs (%.*s)", c.int(len(reason)), raw_data(reason))
			return nil
		}
		if !inserted {
			continue
		}

		// Unmapped whitespace stays invisible, even when a visible replacement exists.
		switch codepoint {
		case MISSING_GLYPH_KEY:
			entry^ = missing_glyph
		case ' ':
			entry.advance = cell_size.x
		case '\t':
			entry.advance = 4 * cell_size.x
		}
	}

	_ = sdl.SetTextureScaleMode(texture, .NEAREST)
	_, allocation_error = append(&Text.fonts, font)
	if allocation_error != nil {
		font_release(font)

		reason, _ := fmt.enum_value_to_string(allocation_error)
		sdl.SetError("Could not allocate memory to track loaded fonts (%.*s)", c.int(len(reason)), raw_data(reason))
		return nil
	}
	return font
}

// Resize native fonts and discard glyphs acquired at the previous display scale.
@(private)
resize_fonts_for_dpi :: proc(scale: f32) {
	for font in Text.fonts {
		if font.handle == nil {
			continue
		}
		if !ttf.SetFontSize(font.handle, font.size * scale) {
			report_error("could not resize font (size %g, display scale %g): %s", font.size, scale, sdl.GetError())
			os.exit(1)
		}

		for atlas in font.atlases {
			sdl.DestroyTexture(atlas.texture)
		}
		clear(&font.atlases)
		clear(&font.glyphs)
	}
}


// Glyph metrics --------------------------------------------------------------------------------

// Get cached metrics or acquire them, using one missing-glyph record for unavailable codepoints.
// Bitmap glyphs are prepared at loading; native glyphs are acquired lazily.
// Returns nil after reporting acquisition failure.
// Consume the returned map-entry pointer before inserting another glyph into this font's map.
@(private)
get_or_create_glyph :: proc(font: ^Font, codepoint: rune) -> ^CachedGlyph {
	glyph, found := &font.glyphs[codepoint]
	if found {
		return glyph
	}
	if font.handle == nil {
		return &font.glyphs[MISSING_GLYPH_KEY]
	}

	cache_key := codepoint
	has_native_glyph := ttf.FontHasGlyph(font.handle, u32(codepoint))
	metrics: CachedGlyph
	if codepoint == '\t' && !has_native_glyph {
		space := get_or_create_glyph(font, ' ')
		if space == nil {
			return nil
		}
		// Copy before inserting the tab: insertion can move the space entry.
		metrics.advance = 4 * space.advance
	} else {
		if !has_native_glyph {
			cache_key = MISSING_GLYPH_KEY
			glyph, found = &font.glyphs[cache_key]
			if found {
				return glyph
			}
		}

		if !ttf.GetGlyphMetrics(font.handle, u32(codepoint), &metrics.min_x, &metrics.max_x, &metrics.min_y, &metrics.max_y, &metrics.advance) {
			report_error("could not get metrics for glyph U+%04X: %s", u32(codepoint), sdl.GetError())
			return nil
		}
	}

	_, entry, _, allocation_error := map_entry(&font.glyphs, cache_key)
	if allocation_error != nil {
		report_error("could not allocate memory for glyph U+%04X metrics (%v)", u32(codepoint), allocation_error)
		os.exit(1)
	}
	entry^ = metrics
	return entry
}


// Glyph images ---------------------------------------------------------------------------------

// Acquire and upload an image for a nonempty cached glyph whose texture is absent.
// Publish the image and shelf position after upload; report and return false on failure.
// No glyph-map insertion occurs here, so the supplied entry stays valid throughout.
@(private)
upload_glyph :: proc(font: ^Font, codepoint: rune, glyph: ^CachedGlyph) -> bool {
	// Acquire the actual image; its dimensions can differ from the metric box.
	image_type: ttf.ImageType
	surface: ^sdl.Surface
	if ttf.FontHasGlyph(font.handle, u32(codepoint)) {
		surface = ttf.GetGlyphImage(font.handle, u32(codepoint), &image_type)
	} else {
		surface = ttf.GetGlyphImageForIndex(font.handle, 0, &image_type)
	}
	if surface == nil {
		report_error("could not get image for glyph U+%04X: %s", u32(codepoint), sdl.GetError())
		return false
	}
	defer sdl.DestroySurface(surface)

	if image_type != .ALPHA {
		report_error("could not draw glyph U+%04X: only alpha glyph images are supported (received %v)", u32(codepoint), image_type)
		return false
	}

	// Try each page without consuming shelf space until upload succeeds.
	padded_width  := surface.w + 2
	padded_height := surface.h + 2
	atlas_index := -1
	cursor: [2]c.int
	row_height: c.int
	for atlas, index in font.atlases {
		cursor = atlas.cursor
		row_height = atlas.row_height
		if cursor.x + padded_width > atlas.texture.w {
			cursor = {0, cursor.y + row_height}
			row_height = 0
		}
		if cursor.x + padded_width <= atlas.texture.w && cursor.y + padded_height <= atlas.texture.h {
			atlas_index = index
			break
		}
	}

	if atlas_index == -1 {
		texture := sdl.CreateTexture(SDL_Renderer, .ARGB8888, .STREAMING, max(512, padded_width), max(512, padded_height))
		if texture == nil {
			report_error("could not create glyph atlas for U+%04X: %s", u32(codepoint), sdl.GetError())
			return false
		}
		_ = sdl.SetTextureScaleMode(texture, font.texture_filter)

		_, allocation_error := append(&font.atlases, {texture = texture})
		if allocation_error != nil {
			report_error("could not allocate memory for the glyph atlas (%v)", allocation_error)
			os.exit(1)
		}
		atlas_index = len(font.atlases) - 1
		cursor = {}
		row_height = 0
	}

	// Every pixel in a write-only lock is initialized, including the transparent-white gutter.
	atlas := &font.atlases[atlas_index]
	dst := sdl.Rect{cursor.x, cursor.y, padded_width, padded_height}
	pixels: rawptr
	pitch: c.int
	if !sdl.LockTexture(atlas.texture, &dst, &pixels, &pitch) {
		report_error("could not upload glyph U+%04X to its atlas: %s", u32(codepoint), sdl.GetError())
		return false
	}

	dst_bytes := cast([^]u8)pixels
	src_bytes := cast([^]u8)surface.pixels
	for y in 0..<int(padded_height) {
		row := (cast([^]u32)&dst_bytes[y * int(pitch)])[:int(padded_width)]
		for &pixel in row {
			pixel = 0x00ffffff
		}
		if y > 0 && y <= int(surface.h) {
			src := &src_bytes[(y - 1) * int(surface.pitch)]
			mem.copy(&row[1], src, int(surface.w) * size_of(u32))
		}
	}
	sdl.UnlockTexture(atlas.texture)

	atlas.cursor = {cursor.x + padded_width, cursor.y}
	atlas.row_height = max(row_height, padded_height)
	glyph.texture = atlas.texture
	glyph.src = {cursor.x + 1, cursor.y + 1, surface.w, surface.h}
	return true
}


// Character spacing -----------------------------------------------------------------------------

// Return kerning plus additional spacing in font pixels before the current character.
// The first character has no gap; bitmap fonts and tab boundaries use only additional spacing.
@(private)
glyph_gap :: proc(font: ^Font, previous, current: rune) -> f32 {
	if previous == 0 {
		return 0
	}

	raster_scale := Window.dpi_scale if font.handle != nil else 1
	letter_spacing := Text.letter_spacing * raster_scale
	if font.handle == nil || previous == '\t' || current == '\t' {
		return letter_spacing
	}

	// Native failure leaves a zero correction; optional kerning does not stop layout.
	kerning: c.int
	_ = ttf.GetGlyphKerning(font.handle, u32(previous), u32(current), &kerning)
	return f32(kerning) + letter_spacing
}


// Line planning --------------------------------------------------------------------------------

// Find one line's accepted UTF-8 byte range and advance in font pixels; wrap_width uses drawing units.
// Zero disables wrapping. The next offset can be len(text) for a trailing blank line; -1 ends the block.
// Only metrics are acquired here. Return false after a reported acquisition failure.
@(private)
find_text_line :: proc(font: ^Font, text: string, start_offset: int, wrap_width: f32) -> (end_offset: int, next_offset: int, width: f32, success: bool) {
	end_offset = start_offset
	previous: rune

	// Unrestricted lines retain trailing whitespace and need no wrapping checkpoints.
	if wrap_width == 0 {
		for end_offset < len(text) {
			codepoint, byte_length := utf8.decode_rune(text[end_offset:])
			if codepoint == '\n' || codepoint == '\r' {
				next_offset = end_offset + byte_length
				if codepoint == '\r' && next_offset < len(text) && text[next_offset] == '\n' {
					next_offset += 1
				}
				return end_offset, next_offset, width, true
			}
			if (codepoint < ' ' && codepoint != '\t') || codepoint == 0x7f {
				end_offset += byte_length
				continue
			}

			glyph := get_or_create_glyph(font, codepoint)
			if glyph == nil {
				return 0, 0, 0, false
			}
			width = width + glyph_gap(font, previous, codepoint) + f32(glyph.advance)
			previous = codepoint
			end_offset += byte_length
		}
		return end_offset, -1, width, true
	}

	// Keep the line end before a separator run and restart the next line after that run.
	// end_offset advances only for content, including invisible or zero-advance glyphs.
	raster_scale := Window.dpi_scale if font.handle != nil else 1
	pen_x: f32
	offset := start_offset
	wrap_restart_offset := -1
	wrap_end_offset := start_offset
	wrap_line_width: f32

	for offset < len(text) {
		codepoint, byte_length := utf8.decode_rune(text[offset:])
		if codepoint == '\n' || codepoint == '\r' {
			next_offset = offset + byte_length
			if codepoint == '\r' && next_offset < len(text) && text[next_offset] == '\n' {
				next_offset += 1
			}
			return end_offset, next_offset, width, true
		}
		if (codepoint < ' ' && codepoint != '\t') || codepoint == 0x7f {
			offset += byte_length
			continue
		}

		glyph := get_or_create_glyph(font, codepoint)
		if glyph == nil {
			return 0, 0, 0, false
		}
		next_pen_x := pen_x + glyph_gap(font, previous, codepoint) + f32(glyph.advance)
		separator := codepoint == ' ' || codepoint == '\t'

		// Move the unfinished word to the next line, or split it when no separator is available.
		// The first content glyph is accepted even if it exceeds the width.
		// Compare in drawing units so measured widths remain exact fits.
		if !separator && next_pen_x / raster_scale > wrap_width && end_offset > start_offset {
			if wrap_restart_offset >= 0 {
				return wrap_end_offset, wrap_restart_offset, wrap_line_width, true
			}
			return end_offset, offset, width, true
		}

		if separator && end_offset > start_offset {
			if previous != ' ' && previous != '\t' {
				wrap_end_offset = end_offset
				wrap_line_width = width
			}
			wrap_restart_offset = offset + byte_length
		}

		pen_x = next_pen_x
		previous = codepoint
		offset += byte_length
		if !separator {
			end_offset = offset
			width = pen_x
		}
	}

	// Wrapped lines exclude trailing separators from both their source range and advance.
	return end_offset, -1, width, true
}


// Block measurement ----------------------------------------------------------------------------

// Plan in font pixels, then return unscaled drawing dimensions without creating geometry.
// Wrapped blocks keep the supplied width. A reported metrics failure returns zero dimensions.
@(private)
measure_text_block :: proc(font: ^Font, text: string, wrap_width: f32) -> [2]f32 {
	if len(text) == 0 {
		return {wrap_width, 0}
	}

	raster_scale := Window.dpi_scale if font.handle != nil else 1
	font_height := f32(font.cell_size.y)
	line_step := f32(font.cell_size.y)
	if font.handle != nil {
		font_height = f32(ttf.GetFontHeight(font.handle))
		line_step = f32(ttf.GetFontLineSkip(font.handle))
	}
	line_step += Text.line_spacing * raster_scale

	block_width: f32
	offset := 0
	line_count := 0
	for offset >= 0 {
		_, next_offset, line_width, success := find_text_line(font, text, offset, wrap_width)
		if !success {
			return {}
		}
		if wrap_width == 0 {
			if line_count == 0 {
				block_width = line_width
			} else {
				block_width = max(block_width, line_width)
			}
		}
		line_count += 1
		offset = next_offset
	}

	height := (font_height + f32(line_count - 1) * line_step) / raster_scale
	if wrap_width != 0 {
		return {wrap_width, height}
	}
	return {block_width / raster_scale, height}
}


// Text geometry --------------------------------------------------------------------------------

// Plan each line before building its glyphs, then place the block and submit texture runs in source order.
// Geometry remains unsubmitted until the complete block is ready; acquisition failure abandons this draw.
@(private)
draw_text_block :: proc(text: string, pos: [2]f32, wrap_width: f32, scale: [2]f32, rotation: f32, origin: [2]f32) {
	clear(&Text.vertices)
	clear(&Text.quad_textures)
	clear(&Text.lines)
	if len(text) == 0 {
		return
	}

	font := Text.font

	// Native font pixels reflect rasterization density; authored bitmap pixels are drawing units.
	raster_scale := Window.dpi_scale if font.handle != nil else 1
	font_height := f32(font.cell_size.y)
	ascent := f32(font.cell_size.y)
	line_step := f32(font.cell_size.y)
	if font.handle != nil {
		font_height = f32(ttf.GetFontHeight(font.handle))
		ascent = f32(ttf.GetFontAscent(font.handle))
		line_step = f32(ttf.GetFontLineSkip(font.handle))
	}
	line_step += Text.line_spacing * raster_scale
	padding: i32 = 1 if font.handle != nil else 0

	alignment_factor := f32(Text.alignment) * 0.5
	block_width := wrap_width * raster_scale
	pixel_snapping := Gfx.pixel_snapping || Text.pixel_snapping

	offset := 0
	line_count := 0
	for offset >= 0 {
		end_offset, next_offset, line_width, success := find_text_line(font, text, offset, wrap_width)
		if !success {
			return
		}

		// Build the accepted source range relative to this line's aligned layout origin.
		line_pos := [2]f32{-alignment_factor * line_width, f32(line_count) * line_step}
		baseline := ascent + line_pos.y
		pen_x: f32
		previous: rune
		for offset < end_offset {
			codepoint, byte_length := utf8.decode_rune(text[offset:])
			offset += byte_length
			if (codepoint < ' ' && codepoint != '\t') || codepoint == 0x7f {
				continue
			}

			glyph := get_or_create_glyph(font, codepoint)
			if glyph == nil {
				return
			}
			glyph_x := pen_x + glyph_gap(font, previous, codepoint)
			if glyph.texture == nil && glyph.min_x != glyph.max_x && glyph.min_y != glyph.max_y {
				if !upload_glyph(font, codepoint, glyph) {
					return
				}
			}

			// Bearings place the image relative to the pen and baseline.
			// Native glyphs include their filtering gutter; authored cells keep exact bounds.
			if glyph.texture != nil {
				x := glyph_x + f32(glyph.min_x - padding)
				y := baseline - f32(glyph.max_y + padding)
				w := f32(glyph.src.w + 2 * padding)
				h := f32(glyph.src.h + 2 * padding)
				u0 := f32(glyph.src.x - padding) / f32(glyph.texture.w)
				v0 := f32(glyph.src.y - padding) / f32(glyph.texture.h)
				u1 := f32(glyph.src.x + glyph.src.w + padding) / f32(glyph.texture.w)
				v1 := f32(glyph.src.y + glyph.src.h + padding) / f32(glyph.texture.h)

				quad := [4]sdl.Vertex{
					{position = {x + line_pos.x, y},         color = Gfx.color, tex_coord = {u0, v0}},
					{position = {x + w + line_pos.x, y},     color = Gfx.color, tex_coord = {u1, v0}},
					{position = {x + w + line_pos.x, y + h}, color = Gfx.color, tex_coord = {u1, v1}},
					{position = {x + line_pos.x, y + h},     color = Gfx.color, tex_coord = {u0, v1}},
				}
				_, vertex_error := append(&Text.vertices, ..quad[:])
				_, texture_error := append(&Text.quad_textures, glyph.texture)
				if vertex_error != nil || texture_error != nil {
					report_error("could not allocate text geometry (vertices: %v, textures: %v)", vertex_error, texture_error)
					os.exit(1)
				}
			}

			pen_x = glyph_x + f32(glyph.advance)
			previous = codepoint
		}

		if pixel_snapping {
			_, allocation_error := append(&Text.lines, {vertex_end = len(Text.vertices), pos = line_pos})
			if allocation_error != nil {
				report_error("could not allocate memory for text line placements (%v)", allocation_error)
				os.exit(1)
			}
		}

		if wrap_width == 0 {
			if line_count == 0 {
				block_width = line_width
			} else {
				block_width = max(block_width, line_width)
			}
		}
		line_count += 1
		offset = next_offset
	}

	if len(Text.quad_textures) == 0 {
		return
	}

	// Lines already subtract alignment_factor * line_width. Add the block-width offset before placement.
	// Convert font pixels to drawing units through the placement scale; pos stays in drawing units.
	size_pixels := [2]f32{block_width, font_height + f32(line_count - 1) * line_step}
	text_to_render := calculate_draw_transform(pos, size_pixels, scale / raster_scale, rotation, origin)
	alignment_offset := alignment_factor * size_pixels.x
	if pixel_snapping {
		pixel_scale := render_pixel_scale()
		vertex_start := 0
		for line in Text.lines {
			// Apply origin, alignment and inherited placement before correcting the whole line.
			line_render_pos := (text_to_render * [3]f32{line.pos.x + alignment_offset, line.pos.y, 1}).xy
			offset := sdl.FPoint(pixel_snapping_offset(line_render_pos, pixel_scale))
			for &vertex in Text.vertices[vertex_start:line.vertex_end] {
				vertex.position = sdl.FPoint((text_to_render * [3]f32{vertex.position.x + alignment_offset, vertex.position.y, 1}).xy) + offset
			}
			vertex_start = line.vertex_end
		}
	} else {
		for &vertex in Text.vertices {
			vertex.position = sdl.FPoint((text_to_render * [3]f32{vertex.position.x + alignment_offset, vertex.position.y, 1}).xy)
		}
	}

	// Preserve source order. Each consecutive texture run uses the same zero-based index prefix.
	run_start := 0
	for run_start < len(Text.quad_textures) {
		texture := Text.quad_textures[run_start]
		run_end := run_start + 1
		for run_end < len(Text.quad_textures) && Text.quad_textures[run_end] == texture {
			run_end += 1
		}
		quad_count := run_end - run_start
		for len(Text.indices) < 6 * quad_count {
			base := c.int(len(Text.indices) / 6 * 4)
			_, allocation_error := append(&Text.indices, base, base + 1, base + 2, base, base + 2, base + 3)
			if allocation_error != nil {
				report_error("could not allocate memory for text drawing indices (%v)", allocation_error)
				os.exit(1)
			}
		}

		vertices := Text.vertices[4 * run_start:4 * run_end]
		if !sdl.SetTextureBlendMode(texture, Gfx.blend_mode) {
			report_error("could not apply draw blend mode %v for text: %s", Gfx.blend_mode, sdl.GetError())
			return
		}
		if !sdl.RenderGeometry(SDL_Renderer, texture, raw_data(vertices), c.int(len(vertices)), raw_data(Text.indices), c.int(6 * quad_count)) {
			report_error("could not draw text: %s", sdl.GetError())
			return
		}
		run_start = run_end
	}
}


// Font loading and release ---------------------------------------------------------------------

@(private)
load_font_from_file :: proc(path: string, size: f32) -> ^Font {
	path_c, allocation_error := strings.clone_to_cstring(path, Runtime.allocator)
	if allocation_error != nil {
		report_error("could not load font '%s' at size %g: could not allocate memory for its path (%v)", path, size, allocation_error)
		return nil
	}
	defer delete(path_c, Runtime.allocator)

	handle := ttf.OpenFont(path_c, size * Window.dpi_scale)
	if handle == nil {
		report_error("could not load font '%s' at size %g: %s", path, size, sdl.GetError())
		return nil
	}
	font := font_create(handle, size)
	if font == nil {
		report_error("could not load font '%s' at size %g: %s", path, size, sdl.GetError())
	}
	return font
}

// Keep a private copy because SDL_ttf can read the stream throughout the font's lifetime.
@(private)
load_font_from_memory :: proc(data: []u8, size: f32) -> ^Font {
	source_bytes, allocation_error := slice.clone(data, Runtime.allocator)
	if allocation_error != nil {
		report_error("could not load font from %d bytes at size %g: could not allocate memory for its data (%v)", len(data), size, allocation_error)
		return nil
	}

	source_io := sdl.IOFromConstMem(raw_data(source_bytes), uint(len(source_bytes)))
	if source_io == nil {
		delete(source_bytes, Runtime.allocator)
		report_error("could not load font from %d bytes at size %g: %s", len(data), size, sdl.GetError())
		return nil
	}

	handle := ttf.OpenFontIO(source_io, false, size * Window.dpi_scale)
	if handle == nil {
		_ = sdl.CloseIO(source_io)
		delete(source_bytes, Runtime.allocator)
		report_error("could not load font from %d bytes at size %g: %s", len(data), size, sdl.GetError())
		return nil
	}

	font := font_create(handle, size, source_io, source_bytes)
	if font == nil {
		report_error("could not load font from %d bytes at size %g: %s", len(data), size, sdl.GetError())
	}
	return font
}

// Load a font file or encoded font bytes at size points; returns nil on failure.
// Release it with destroy_font, or leave it for shutdown.
load_font :: proc {
	load_font_from_file,
	load_font_from_memory,
}

@(private)
load_bitmap_font_from_file :: proc(path: string, #no_broadcast cell_size: [2]i32, glyphs: string = GLYPHS_ASCII) -> ^Font {
	ensure(cell_size.x > 0 && cell_size.y > 0, "ngdk.load_bitmap_font: cell dimensions must be positive.")

	texture := load_texture(path)
	if texture == nil {
		return nil
	}
	font := create_bitmap_font(texture, cell_size, glyphs)
	if font == nil {
		report_error("could not load bitmap font '%s' with %dx%d cells: %s", path, cell_size.x, cell_size.y, sdl.GetError())
	}
	return font
}

@(private)
load_bitmap_font_from_memory :: proc(data: []u8, #no_broadcast cell_size: [2]i32, glyphs: string = GLYPHS_ASCII) -> ^Font {
	ensure(cell_size.x > 0 && cell_size.y > 0, "ngdk.load_bitmap_font: cell dimensions must be positive.")

	texture := load_texture(data)
	if texture == nil {
		return nil
	}
	font := create_bitmap_font(texture, cell_size, glyphs)
	if font == nil {
		report_error("could not load bitmap font from %d bytes with %dx%d cells: %s", len(data), cell_size.x, cell_size.y, sdl.GetError())
	}
	return font
}

// Load a fixed-cell font image with characters mapped left to right, then top to bottom.
// Accepts an image file or encoded image bytes; returns nil on failure.
load_bitmap_font :: proc {
	load_bitmap_font_from_file,
	load_bitmap_font_from_memory,
}

// Release a font and its cached glyphs.
// If selected, restore the built-in font.
destroy_font :: proc(font: ^Font) {
	if font == nil {
		return
	}
	if Text.font == font {
		Text.font = Text.default_font
	}
	for owned_font, index in Text.fonts {
		if owned_font == font {
			unordered_remove(&Text.fonts, index)
			break
		}
	}
	font_release(font)
}


// Text state -----------------------------------------------------------------------------------

// Select the font for drawing and for queries that omit a font. Pass nil to restore the built-in font.
set_font :: proc(font: ^Font) {
	Text.font = font if font != nil else Text.default_font
}

// Set how lines align within a text block.
set_text_alignment :: proc(alignment: ttf.HorizontalAlignment) {
	Text.alignment = alignment
}

// Set pixel snapping for each text line; general pixel snapping also enables it.
set_text_pixel_snapping :: proc(enabled: bool) {
	Text.pixel_snapping = enabled
}

// Set additional horizontal spacing between characters, before scaling.
set_letter_spacing :: proc(spacing: f32) {
	Text.letter_spacing = spacing
}

// Set additional vertical spacing between lines, before scaling.
set_line_spacing :: proc(spacing: f32) {
	Text.line_spacing = spacing
}


// Measurement ----------------------------------------------------------------------------------

// Return the text's advance width and layout height before scaling.
measure_text :: proc(text: string, font: ^Font = nil) -> [2]f32 {
	font := font if font != nil else Text.font
	return measure_text_block(font, text, 0)
}

// Return the supplied positive width and the text's layout height before scaling.
measure_text_wrap :: proc(text: string, width: f32, font: ^Font = nil) -> [2]f32 {
	font := font if font != nil else Text.font
	return measure_text_block(font, text, width)
}

// Return the advance and UTF-8 byte count of the first line's prefix that fits width.
measure_text_fit :: proc(text: string, width: f32, font: ^Font = nil) -> (fit_width: f32, byte_count: int) {
	font := font if font != nil else Text.font
	raster_scale := Window.dpi_scale if font.handle != nil else 1

	fit_width_pixels: f32
	previous: rune
	offset := 0
	for offset < len(text) {
		codepoint, byte_length := utf8.decode_rune(text[offset:])
		if codepoint == '\n' || codepoint == '\r' {
			break
		}

		if (codepoint < ' ' && codepoint != '\t') || codepoint == 0x7f {
			offset += byte_length
			byte_count = offset
			continue
		}

		glyph := get_or_create_glyph(font, codepoint)
		if glyph == nil {
			return 0, 0
		}
		next_width := fit_width_pixels + glyph_gap(font, previous, codepoint) + f32(glyph.advance)
		// Use the same conversion as measurement when comparing the public width.
		if next_width / raster_scale > width {
			break
		}

		fit_width_pixels = next_width
		previous = codepoint
		offset += byte_length
		byte_count = offset
	}

	return fit_width_pixels / raster_scale, byte_count
}


// Font metrics and glyph queries ------------------------------------------------------------------

// Return the font's height in drawing units.
font_height :: proc(font: ^Font = nil) -> f32 {
	font := font if font != nil else Text.font
	if font.handle == nil {
		return f32(font.cell_size.y)
	}
	return f32(ttf.GetFontHeight(font.handle)) / Window.dpi_scale
}

// Return the distance above the baseline in drawing units.
font_ascent :: proc(font: ^Font = nil) -> f32 {
	font := font if font != nil else Text.font
	if font.handle == nil {
		return f32(font.cell_size.y)
	}
	return f32(ttf.GetFontAscent(font.handle)) / Window.dpi_scale
}

// Return the distance below the baseline in drawing units, normally negative.
font_descent :: proc(font: ^Font = nil) -> f32 {
	font := font if font != nil else Text.font
	if font.handle == nil {
		return 0
	}
	return f32(ttf.GetFontDescent(font.handle)) / Window.dpi_scale
}

// Return the font's normal distance between text baselines in drawing units.
font_line_skip :: proc(font: ^Font = nil) -> f32 {
	font := font if font != nil else Text.font
	if font.handle == nil {
		return f32(font.cell_size.y)
	}
	return f32(ttf.GetFontLineSkip(font.handle)) / Window.dpi_scale
}

// Return whether the font contains codepoint.
font_has_glyph :: proc(codepoint: rune, font: ^Font = nil) -> bool {
	font := font if font != nil else Text.font
	if font.handle == nil {
		glyph, found := font.glyphs[codepoint]
		return found && glyph.texture != nil
	}
	return ttf.FontHasGlyph(font.handle, u32(codepoint))
}

// Return the glyph's bounds and horizontal advance in drawing units.
// Bounds are relative to the baseline, with Y increasing upward.
glyph_metrics :: proc(codepoint: rune, font: ^Font = nil) -> (min_x: f32, max_x: f32, min_y: f32, max_y: f32, advance: f32) {
	font := font if font != nil else Text.font
	if font.handle == nil {
		glyph := get_or_create_glyph(font, codepoint)
		return f32(glyph.min_x), f32(glyph.max_x), f32(glyph.min_y), f32(glyph.max_y), f32(glyph.advance)
	}
	native_min_x, native_max_x: c.int
	native_min_y, native_max_y: c.int
	native_advance: c.int
	if !ttf.GetGlyphMetrics(font.handle, u32(codepoint), &native_min_x, &native_max_x, &native_min_y, &native_max_y, &native_advance) {
		report_error("could not get metrics for glyph U+%04X: %s", u32(codepoint), sdl.GetError())
		return
	}
	return f32(native_min_x) / Window.dpi_scale, f32(native_max_x) / Window.dpi_scale, f32(native_min_y) / Window.dpi_scale, f32(native_max_y) / Window.dpi_scale, f32(native_advance) / Window.dpi_scale
}


// Text drawing ---------------------------------------------------------------------------------

// Draw UTF-8 text at pos using the selected font.
// Rotation is in radians; origin is a fraction of the complete text block's size.
draw_text :: proc(text: string, #no_broadcast pos: [2]f32, scale: [2]f32 = 1, rotation: f32 = 0, origin: [2]f32 = 0) {
	draw_text_block(text, pos, 0, scale, rotation, origin)
}

// Draw UTF-8 text wrapped to a positive width before scaling, using the selected font.
// Rotation is in radians; origin is a fraction of the complete text block's size.
draw_text_wrap :: proc(text: string, #no_broadcast pos: [2]f32, width: f32, scale: [2]f32 = 1, rotation: f32 = 0, origin: [2]f32 = 0) {
	draw_text_block(text, pos, width, scale, rotation, origin)
}
