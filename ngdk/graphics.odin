package ngdk

import "core:c"
import "core:fmt"
import "core:math"
import "core:math/linalg"
import "core:os"
import "core:strings"
import sdl "vendor:sdl3"
import image "vendor:sdl3/image"


// Native types ---------------------------------------------------------------------------------

Color   :: sdl.Color
Texture :: sdl.Texture


// State ----------------------------------------------------------------------------------------

@(private)
MAX_TRANSFORM_DEPTH :: 32

@(private)
MAX_CLIP_DEPTH :: 32

@(private)
Gfx := struct {
	color:          sdl.FColor,
	blend_mode:     sdl.BlendMode,
	pixel_snapping: bool,

	// Affine local-to-render mappings use column vectors; the bottom row stays {0, 0, 1}.
	// Entry zero is root.
	transform_stack: [MAX_TRANSFORM_DEPTH + 1]matrix[3, 3]f32,
	transform_depth: int,

	// Each scope saves the preceding native clip; nil means disabled.
	// All active scopes belong to one target.
	clip_stack:  [MAX_CLIP_DEPTH]Maybe(sdl.Rect),
	clip_depth:  int,
	clip_target: ^Texture,
}{}


// Drawing placement -----------------------------------------------------------------------------

// Return the active target's drawing-to-pixel scale, including logical presentation.
@(private)
render_pixel_scale :: proc() -> [2]f32 {
	pixel_scale: [2]f32
	_ = sdl.GetRenderScale(SDL_Renderer, &pixel_scale.x, &pixel_scale.y)

	logical_size: [2]c.int
	logical_mode: sdl.RendererLogicalPresentation
	_ = sdl.GetRenderLogicalPresentation(SDL_Renderer, &logical_size.x, &logical_size.y, &logical_mode)
	if logical_mode != .DISABLED {
		dst: sdl.FRect
		_ = sdl.GetRenderLogicalPresentationRect(SDL_Renderer, &dst)

		// Match SDL's effective scale. Its viewport translation is already in whole pixels.
		pixel_scale.x *= dst.w / f32(logical_size.x) if logical_size.x > 0 else 0
		pixel_scale.y *= dst.h / f32(logical_size.y) if logical_size.y > 0 else 0
	}
	return pixel_scale
}

// Return the adjustment that places point on the output pixel grid.
@(private)
pixel_snapping_offset :: proc(point, pixel_scale: [2]f32) -> [2]f32 {
	offset: [2]f32
	for scale, axis in pixel_scale {
		// A collapsed native axis needs no correction and cannot be divided back into drawing units.
		if scale != 0 {
			output_position := point[axis] * scale
			offset[axis] = (math.round(output_position) - output_position) / scale
		}
	}
	return offset
}

// Combine per-draw placement with the current scope.
// current_scope * T(pos) * R(rotation) * S(scale) * T(-origin * size).
@(private)
calculate_draw_transform :: proc(pos, size, scale: [2]f32, rotation: f32, origin: [2]f32) -> matrix[3, 3]f32 {
	cosine := math.cos(rotation)
	sine   := math.sin(rotation)
	x_axis := [2]f32{cosine, sine} * scale.x
	y_axis := [2]f32{-sine, cosine} * scale.y

	origin_offset := origin * size
	offset := pos - x_axis * origin_offset.x - y_axis * origin_offset.y
	placement := matrix[3, 3]f32{
		x_axis.x, y_axis.x, offset.x,
		x_axis.y, y_axis.y, offset.y,
		0,        0,        1,
	}
	return Gfx.transform_stack[Gfx.transform_depth] * placement
}


// Drawing state --------------------------------------------------------------------------------

// Set the color for subsequent drawing, using RGBA components from 0 to 255.
set_draw_color :: proc(color: Color) {
	Gfx.color = sdl.FColor(cast([4]f32)color / 255)
}

// Set how subsequent draws blend with the pixels already drawn.
set_draw_blend_mode :: proc(mode: sdl.BlendMode) {
	Gfx.blend_mode = mode
}

// Set pixel snapping for subsequent texture, rectangle and text draws.
set_pixel_snapping :: proc(enabled: bool) {
	Gfx.pixel_snapping = enabled
}


// Transforms -----------------------------------------------------------------------------------

// Operations accumulate by postmultiplication: M = M * operation.
// Root changes persist across frames. Balanced scopes restore the parent space.

// Begin a nested coordinate space that inherits the current transform.
transform_begin :: proc() {
	ensure(Gfx.transform_depth < MAX_TRANSFORM_DEPTH, "ngdk.transform_begin: nesting limit reached (32); check for missing transform_end calls.")

	Gfx.transform_stack[Gfx.transform_depth + 1] = Gfx.transform_stack[Gfx.transform_depth]
	Gfx.transform_depth += 1
}

// Return to the coordinate space saved by the matching transform_begin.
transform_end :: proc() {
	ensure(Gfx.transform_depth > 0, "ngdk.transform_end: called without a matching transform_begin.")

	Gfx.transform_depth -= 1
}

// Reset the current transform to identity without changing its saved parent.
transform_reset :: proc() {
	Gfx.transform_stack[Gfx.transform_depth] = 1
}

// Move subsequent drawing by offset in the current coordinate space.
transform_translate :: proc(#no_broadcast offset: [2]f32) {
	translation := matrix[3, 3]f32{
		1, 0, offset.x,
		0, 1, offset.y,
		0, 0, 1,
	}

	Gfx.transform_stack[Gfx.transform_depth] *= translation
}

// Apply another rotation around the current origin, with angle given in radians.
transform_rotate :: proc(angle: f32) {
	cosine := math.cos(angle)
	sine   := math.sin(angle)

	rotation := matrix[3, 3]f32{
		cosine, -sine,  0,
		sine,   cosine, 0,
		0,      0,      1,
	}

	Gfx.transform_stack[Gfx.transform_depth] *= rotation
}

// Multiply the current coordinate scale by factors.
transform_scale :: proc(factors: [2]f32) {
	scaling := matrix[3, 3]f32{
		factors.x, 0,         0,
		0,         factors.y, 0,
		0,         0,         1,
	}

	Gfx.transform_stack[Gfx.transform_depth] *= scaling
}


// Coordinate conversion -------------------------------------------------------------------------

// Convert a point from the current local coordinates to window coordinates.
local_to_window :: proc(#no_broadcast point: [2]f32) -> [2]f32 {
	render_point := Gfx.transform_stack[Gfx.transform_depth] * [3]f32{point.x, point.y, 1}

	window_point: [2]f32
	_ = sdl.RenderCoordinatesToWindow(SDL_Renderer, render_point.x, render_point.y, &window_point.x, &window_point.y)
	return window_point * window_coordinate_scale()
}

// Convert a window position, such as mouse_position(), into the current local coordinates.
window_to_local :: proc(#no_broadcast point: [2]f32) -> [2]f32 {
	native_point := point / window_coordinate_scale()
	render_point: [2]f32
	_ = sdl.RenderCoordinatesFromWindow(SDL_Renderer, native_point.x, native_point.y, &render_point.x, &render_point.y)

	return (linalg.inverse(Gfx.transform_stack[Gfx.transform_depth]) * [3]f32{render_point.x, render_point.y, 1}).xy
}


// Texture resources -------------------------------------------------------------------------------

@(private)
load_texture_from_file :: proc(path: string) -> ^Texture {
	path_c, allocation_error := strings.clone_to_cstring(path, Runtime.allocator)
	if allocation_error != nil {
		reason, _ := fmt.enum_value_to_string(allocation_error)
		sdl.SetError("Could not allocate memory for the texture path (%.*s)", c.int(len(reason)), raw_data(reason))
		fmt.eprintfln("ngdk.load_texture: could not load '%s': %s", path, sdl.GetError())
		return nil
	}
	defer delete(path_c, Runtime.allocator)

	texture := image.LoadTexture(SDL_Renderer, path_c)
	if texture == nil {
		fmt.eprintfln("ngdk.load_texture: could not load '%s': %s", path, sdl.GetError())
	}
	return texture
}

// The decoder closes the stream before returning and retains no source bytes.
@(private)
load_texture_from_memory :: proc(data: []u8) -> ^Texture {
	stream := sdl.IOFromConstMem(raw_data(data), uint(len(data)))
	if stream == nil {
		fmt.eprintfln("ngdk.load_texture: could not load an image from %d bytes: %s", len(data), sdl.GetError())
		return nil
	}

	texture := image.LoadTexture_IO(SDL_Renderer, stream, true)
	if texture == nil {
		fmt.eprintfln("ngdk.load_texture: could not load an image from %d bytes: %s", len(data), sdl.GetError())
	}
	return texture
}

// Load an image file or encoded image bytes as a texture; returns nil on failure.
// Release it with destroy_texture, or leave it for shutdown.
load_texture :: proc {
	load_texture_from_file,
	load_texture_from_memory,
}

// Create an RGBA texture for pixel uploads; returns nil on failure. Initial pixels are undefined.
create_texture :: proc(#no_broadcast size: [2]i32) -> ^Texture {
	texture := sdl.CreateTexture(SDL_Renderer, .RGBA32, .STATIC, size.x, size.y)
	if texture == nil {
		fmt.eprintfln("ngdk.create_texture: could not create a %d x %d texture: %s", size.x, size.y, sdl.GetError())
	}
	return texture
}

// Upload tightly packed RGBA pixels to a texture or one of its regions.
// Nil textures and empty regions are no-ops.
update_texture :: proc(texture: ^Texture, pixels: []Color, region: Maybe(sdl.Rect) = nil) {
	if texture == nil {
		return
	}

	dst, has_region := region.(sdl.Rect)
	if !has_region {
		dst = {0, 0, texture.w, texture.h}
	}
	ensure(dst.w >= 0 && dst.h >= 0, "ngdk.update_texture: region width and height must be nonnegative.")
	ensure(dst.x >= 0 && dst.y >= 0 && i64(dst.x) + i64(dst.w) <= i64(texture.w) && i64(dst.y) + i64(dst.h) <= i64(texture.h), "ngdk.update_texture: update region must lie completely within the texture.")
	if dst.w == 0 || dst.h == 0 {
		return
	}

	// SDL receives raw memory, so establish the slice's format, length and row pitch here.
	ensure(texture.format == .RGBA32, "ngdk.update_texture: texture must use RGBA32 for uploads from []Color.")
	ensure(i64(len(pixels)) >= i64(dst.w) * i64(dst.h), "ngdk.update_texture: pixel slice is too short; supply one color for each pixel in the update region.")
	row_bytes := i64(dst.w) * size_of(Color)
	ensure(row_bytes <= i64(max(c.int)), "ngdk.update_texture: update region is too wide for SDL's row pitch; upload narrower regions.")

	if !sdl.UpdateTexture(texture, &dst, raw_data(pixels), c.int(row_bytes)) {
		fmt.eprintfln("ngdk.update_texture: could not upload region {%d, %d, %d, %d}: %s", dst.x, dst.y, dst.w, dst.h, sdl.GetError())
	}
}

// Release a texture.
destroy_texture :: proc(texture: ^Texture) {
	if texture != nil {
		sdl.DestroyTexture(texture)
	}
}


// Render targets -------------------------------------------------------------------------------

// Create an RGBA texture that can receive drawing; returns nil on failure.
// Initial pixels are undefined.
create_render_target :: proc(#no_broadcast size: [2]i32) -> ^Texture {
	texture := sdl.CreateTexture(SDL_Renderer, .RGBA32, .TARGET, size.x, size.y)
	if texture == nil {
		fmt.eprintfln("ngdk.create_render_target: could not create a %d x %d render target: %s", size.x, size.y, sdl.GetError())
	}
	return texture
}

// Direct subsequent drawing to texture. Pass nil to draw to the window.
set_render_target :: proc(texture: ^Texture) {
	ensure(Gfx.clip_depth == 0 || texture == Gfx.clip_target, "ngdk.set_render_target: end the clipping scopes before selecting another render target.")

	if !sdl.SetRenderTarget(SDL_Renderer, texture) {
		fmt.eprintln("ngdk.set_render_target: could not select the render target:", sdl.GetError())
		os.exit(1)
	}
}


// Clipping -------------------------------------------------------------------------------------

// Begin a nested clip in viewport-relative coordinates, intersecting the current clip.
// The current transform does not affect rect. End the scope before switching render targets.
clip_begin :: proc(rect: sdl.Rect) {
	ensure(Gfx.clip_depth < MAX_CLIP_DEPTH, "ngdk.clip_begin: nesting limit reached (32); check for missing clip_end calls.")
	ensure(rect.w >= 0 && rect.h >= 0, "ngdk.clip_begin: clip width and height must be nonnegative; use zero to hide all drawing.")

	target, _ := sdl.GetRenderTarget(SDL_Renderer).(^Texture)
	if Gfx.clip_depth == 0 {
		Gfx.clip_target = target
	} else {
		ensure(target == Gfx.clip_target, "ngdk.clip_begin: render target changed inside the clipping scope; restore its target before nesting another scope.")
	}

	// Save native state, including an enclosing clip established through SDL.
	Gfx.clip_stack[Gfx.clip_depth] = nil
	effective := rect
	if sdl.RenderClipEnabled(SDL_Renderer) {
		previous: sdl.Rect
		_ = sdl.GetRenderClipRect(SDL_Renderer, &previous)
		Gfx.clip_stack[Gfx.clip_depth] = previous
		if !sdl.GetRectIntersection(rect, previous, &effective) {
			effective = {}
		}
	}

	// An enabled empty rectangle clips everything. Passing nil would disable clipping.
	if !sdl.SetRenderClipRect(SDL_Renderer, &effective) {
		fmt.eprintln("ngdk.clip_begin: could not apply the clipping rectangle:", sdl.GetError())
		os.exit(1)
	}
	Gfx.clip_depth += 1
}

// Restore the clipping state saved by the matching clip_begin.
clip_end :: proc() {
	ensure(Gfx.clip_depth > 0, "ngdk.clip_end: called without a matching clip_begin.")
	target, _ := sdl.GetRenderTarget(SDL_Renderer).(^Texture)
	ensure(target == Gfx.clip_target, "ngdk.clip_end: render target changed inside the clipping scope; restore its target before ending the scope.")

	saved_rect, was_enabled := Gfx.clip_stack[Gfx.clip_depth - 1].(sdl.Rect)
	rect: ^sdl.Rect
	if was_enabled {
		rect = &saved_rect
	}
	if !sdl.SetRenderClipRect(SDL_Renderer, rect) {
		fmt.eprintln("ngdk.clip_end: could not restore the clipping rectangle:", sdl.GetError())
		os.exit(1)
	}
	Gfx.clip_depth -= 1
}


// Shape drawing ---------------------------------------------------------------------------------

// Draw a filled rectangle using the current drawing state.
// Rotation is in radians; origin is a fraction of the rectangle's size.
draw_rect :: proc(rect: sdl.FRect, rotation: f32 = 0, origin: [2]f32 = 0) {
	size := [2]f32{rect.w, rect.h}
	rect_to_render := calculate_draw_transform({rect.x, rect.y}, size, 1, rotation, origin)
	if Gfx.pixel_snapping {
		offset := pixel_snapping_offset({rect_to_render[0, 2], rect_to_render[1, 2]}, render_pixel_scale())
		rect_to_render[0, 2] += offset.x
		rect_to_render[1, 2] += offset.y
	}

	// Quad: transformed corners and the current drawing color.
	tl := (rect_to_render * [3]f32{0, 0, 1}).xy
	tr := (rect_to_render * [3]f32{size.x, 0, 1}).xy
	br := (rect_to_render * [3]f32{size.x, size.y, 1}).xy
	bl := (rect_to_render * [3]f32{0, size.y, 1}).xy

	vertices := [4]sdl.Vertex{
		{position = sdl.FPoint(tl), color = Gfx.color},
		{position = sdl.FPoint(tr), color = Gfx.color},
		{position = sdl.FPoint(br), color = Gfx.color},
		{position = sdl.FPoint(bl), color = Gfx.color},
	}
	indices := [6]c.int{0, 1, 2, 0, 2, 3}

	// Untextured geometry uses the renderer's blend mode.
	if !sdl.SetRenderDrawBlendMode(SDL_Renderer, Gfx.blend_mode) {
		fmt.eprintfln("ngdk.draw_rect: could not apply draw blend mode %v: %s", Gfx.blend_mode, sdl.GetError())
		return
	}
	if !sdl.RenderGeometry(SDL_Renderer, nil, raw_data(vertices[:]), 4, raw_data(indices[:]), 6) {
		fmt.eprintln("ngdk.draw_rect: could not submit rectangle geometry:", sdl.GetError())
	}
}


// Texture drawing -------------------------------------------------------------------------------

// Draw a rectangular region of texture at pos, with src measured in texture pixels.
// Rotation is in radians; origin is a fraction of the region's size.
draw_texture_region :: proc(texture: ^Texture, src: sdl.Rect, #no_broadcast pos: [2]f32, scale: [2]f32 = 1, rotation: f32 = 0, origin: [2]f32 = 0) {
	if texture == nil {
		return
	}

	src_size := [2]f32{f32(src.w), f32(src.h)}
	region_to_render := calculate_draw_transform(pos, src_size, scale, rotation, origin)
	if Gfx.pixel_snapping {
		offset := pixel_snapping_offset({region_to_render[0, 2], region_to_render[1, 2]}, render_pixel_scale())
		region_to_render[0, 2] += offset.x
		region_to_render[1, 2] += offset.y
	}

	// Quad: transformed corners and normalized source coordinates.
	tl := (region_to_render * [3]f32{0, 0, 1}).xy
	tr := (region_to_render * [3]f32{src_size.x, 0, 1}).xy
	br := (region_to_render * [3]f32{src_size.x, src_size.y, 1}).xy
	bl := (region_to_render * [3]f32{0, src_size.y, 1}).xy

	texture_width  := f32(texture.w)
	texture_height := f32(texture.h)
	u0 := f32(src.x) / texture_width
	v0 := f32(src.y) / texture_height
	u1 := f32(src.x + src.w) / texture_width
	v1 := f32(src.y + src.h) / texture_height

	// Vertex RGBA supplies tint; geometry ignores native texture color and alpha modulation.
	vertices := [4]sdl.Vertex{
		{position = sdl.FPoint(tl), color = Gfx.color, tex_coord = {u0, v0}},
		{position = sdl.FPoint(tr), color = Gfx.color, tex_coord = {u1, v0}},
		{position = sdl.FPoint(br), color = Gfx.color, tex_coord = {u1, v1}},
		{position = sdl.FPoint(bl), color = Gfx.color, tex_coord = {u0, v1}},
	}
	indices := [6]c.int{0, 1, 2, 0, 2, 3}

	if !sdl.SetTextureBlendMode(texture, Gfx.blend_mode) {
		fmt.eprintfln("ngdk.draw_texture_region: could not apply draw blend mode %v: %s", Gfx.blend_mode, sdl.GetError())
		return
	}
	if !sdl.RenderGeometry(SDL_Renderer, texture, raw_data(vertices[:]), 4, raw_data(indices[:]), 6) {
		fmt.eprintln("ngdk.draw_texture_region: could not draw the texture region:", sdl.GetError())
	}
}

// Draw a texture at pos using the current transform and tint.
// Rotation is in radians; origin is a fraction of the texture's size.
draw_texture :: proc(texture: ^Texture, #no_broadcast pos: [2]f32, scale: [2]f32 = 1, rotation: f32 = 0, origin: [2]f32 = 0) {
	if texture == nil {
		return
	}

	draw_texture_region(texture, sdl.Rect{0, 0, texture.w, texture.h}, pos, scale, rotation, origin)
}


// Clearing and presentation ---------------------------------------------------------------------

// Clear the entire current drawing target to color.
render_clear :: proc(color: Color) {
	_ = sdl.SetRenderDrawColor(SDL_Renderer, expand_values(color))
	if !sdl.RenderClear(SDL_Renderer) {
		fmt.eprintln("ngdk.render_clear: could not clear the rendering target:", sdl.GetError())
	}
}

// Display the rendered frame in the window.
render_present :: proc() {
	_ = sdl.RenderPresent(SDL_Renderer)
}
