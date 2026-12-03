package ngdk

import "core:c"
import "core:fmt"
import "core:math"
import "core:math/linalg"
import "core:strings"
import sdl "vendor:sdl3"
import image "vendor:sdl3/image"


// State ========================================================================================

@(private)
MAX_TRANSFORM_DEPTH :: 32

@(private)
Gfx := struct {
	color:      sdl.FColor,
	blend_mode: sdl.BlendMode,

	// Affine local-to-render mappings use column vectors; the bottom row stays {0, 0, 1}.
	// Entry zero is root.
	transform_stack: [MAX_TRANSFORM_DEPTH + 1]matrix[3, 3]f32,
	transform_depth: int,
}{}


// Drawing state ================================================================================

//# set_draw_color(color: sdl.Color)  
// Tint subsequent drawing with color, using RGBA components from 0 to 255.
set_draw_color :: proc(color: sdl.Color) {
	Gfx.color = sdl.FColor(cast([4]f32)color / 255)
}

//# set_draw_blend_mode(mode: sdl.BlendMode)  
// Set how subsequent draws blend with the pixels already drawn.
set_draw_blend_mode :: proc(mode: sdl.BlendMode) {
	Gfx.blend_mode = mode
}


// Transforms ===================================================================================

// Operations accumulate by postmultiplication: M = M * operation.
// Root changes persist across frames. Balanced scopes restore the parent space.

//# transform_begin()  
// Begin a nested coordinate space that inherits the current transform.
transform_begin :: proc() {
	ensure(Gfx.transform_depth < MAX_TRANSFORM_DEPTH, "ngdk.transform_begin: nesting limit reached (32); check for missing transform_end calls.")

	Gfx.transform_stack[Gfx.transform_depth + 1] = Gfx.transform_stack[Gfx.transform_depth]
	Gfx.transform_depth += 1
}

//# transform_end()  
// Return to the coordinate space saved by the matching transform_begin.
transform_end :: proc() {
	ensure(Gfx.transform_depth > 0, "ngdk.transform_end: called without a matching transform_begin.")

	Gfx.transform_depth -= 1
}

//# transform_translate(offset: [2]f32)  
// Move subsequent drawing by offset in the current coordinate space.
transform_translate :: proc(#no_broadcast offset: [2]f32) {
	translation := matrix[3, 3]f32{
		1, 0, offset.x,
		0, 1, offset.y,
		0, 0, 1,
	}

	Gfx.transform_stack[Gfx.transform_depth] *= translation
}

//# transform_rotate(angle: f32)  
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

//# transform_scale(factors: [2]f32)  
// Multiply the current coordinate scale by factors.
transform_scale :: proc(factors: [2]f32) {
	scaling := matrix[3, 3]f32{
		factors.x, 0,         0,
		0,         factors.y, 0,
		0,         0,         1,
	}

	Gfx.transform_stack[Gfx.transform_depth] *= scaling
}


// Coordinate conversion =========================================================================

//# local_to_window(point: [2]f32) -> [2]f32  
// Convert a point from the current local coordinates to window coordinates.
local_to_window :: proc(#no_broadcast point: [2]f32) -> [2]f32 {
	render_point := Gfx.transform_stack[Gfx.transform_depth] * [3]f32{point.x, point.y, 1}

	window_point: [2]f32
	_ = sdl.RenderCoordinatesToWindow(SDL_Renderer, render_point.x, render_point.y, &window_point.x, &window_point.y)
	return window_point
}

//# window_to_local(point: [2]f32) -> [2]f32  
// Convert a window position, such as mouse_position(), into the current local coordinates.
window_to_local :: proc(#no_broadcast point: [2]f32) -> [2]f32 {
	render_point: [2]f32
	_ = sdl.RenderCoordinatesFromWindow(SDL_Renderer, point.x, point.y, &render_point.x, &render_point.y)

	return (linalg.inverse(Gfx.transform_stack[Gfx.transform_depth]) * [3]f32{render_point.x, render_point.y, 1}).xy
}


// Texture resources ===============================================================================

//# load_texture(path: string) -> ^sdl.Texture  
// Load an image file as a texture; returns nil on failure.
// Release it with destroy_texture, or leave it for shutdown.
load_texture :: proc(path: string) -> ^sdl.Texture {
	path_c, allocation_error := strings.clone_to_cstring(path)
	if allocation_error != nil {
		reason, _ := fmt.enum_value_to_string(allocation_error)
		sdl.SetError("Could not allocate memory for the texture path (%.*s)", c.int(len(reason)), raw_data(reason))
		fmt.eprintfln("ngdk.load_texture: could not load '%s': %s", path, sdl.GetError())
		return nil
	}
	defer delete(path_c)

	texture := image.LoadTexture(SDL_Renderer, path_c)
	if texture == nil {
		fmt.eprintfln("ngdk.load_texture: could not load '%s': %s", path, sdl.GetError())
	}
	return texture
}

//# destroy_texture(texture: ^sdl.Texture)  
// Release a texture.
destroy_texture :: proc(texture: ^sdl.Texture) {
	if texture != nil {
		sdl.DestroyTexture(texture)
	}
}


// Texture drawing ===============================================================================

//# draw_texture_region(texture: ^sdl.Texture, src: sdl.Rect, pos: [2]f32, scale: [2]f32 = 1, rotation: f32 = 0, origin: [2]f32 = 0)  
// Draw a rectangular region of texture at pos.
// The source rectangle is measured in texture pixels.
draw_texture_region :: proc(texture: ^sdl.Texture, src: sdl.Rect, #no_broadcast pos: [2]f32, scale: [2]f32 = 1, rotation: f32 = 0, origin: [2]f32 = 0) {
	if texture == nil {
		return
	}

	// Placement: T(pos) * R(rotation) * S(scale) * T(-origin * region_size).
	cosine := math.cos(rotation)
	sine   := math.sin(rotation)
	x_axis := [2]f32{cosine, sine} * scale.x
	y_axis := [2]f32{-sine, cosine} * scale.y

	src_size := [2]f32{f32(src.w), f32(src.h)}
	origin_pixels := origin * src_size
	offset := pos - x_axis * origin_pixels.x - y_axis * origin_pixels.y
	placement := matrix[3, 3]f32{
		x_axis.x, y_axis.x, offset.x,
		x_axis.y, y_axis.y, offset.y,
		0,        0,        1,
	}
	region_to_render := Gfx.transform_stack[Gfx.transform_depth] * placement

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

	// Submission.
	_ = sdl.SetTextureBlendMode(texture, Gfx.blend_mode)
	if !sdl.RenderGeometry(SDL_Renderer, texture, raw_data(vertices[:]), 4, raw_data(indices[:]), 6) {
		fmt.eprintln("ngdk.draw_texture_region: SDL_RenderGeometry failed:", sdl.GetError())
	}
}

//# draw_texture(texture: ^sdl.Texture, pos: [2]f32, scale: [2]f32 = 1, rotation: f32 = 0, origin: [2]f32 = 0)  
// Draw a texture at pos using the current transform and tint.
draw_texture :: proc(texture: ^sdl.Texture, #no_broadcast pos: [2]f32, scale: [2]f32 = 1, rotation: f32 = 0, origin: [2]f32 = 0) {
	if texture == nil {
		return
	}

	draw_texture_region(texture, sdl.Rect{0, 0, texture.w, texture.h}, pos, scale, rotation, origin)
}


// Clearing and presentation =====================================================================

//# render_clear(color: sdl.Color)  
// Clear the entire current drawing target to color.
render_clear :: proc(color: sdl.Color) {
	_ = sdl.SetRenderDrawColor(SDL_Renderer, expand_values(color))
	if !sdl.RenderClear(SDL_Renderer) {
		fmt.eprintln("ngdk.render_clear: could not clear the rendering target:", sdl.GetError())
	}
}

//# render_present()  
// Display the rendered frame in the window.
render_present :: proc() {
	_ = sdl.RenderPresent(SDL_Renderer)
}
