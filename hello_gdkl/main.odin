package main

import "core:math"
import gd "../ngdk"

main :: proc() {
	gd.init("hello NGDK", {640, 360})
	defer gd.shutdown()

	gd.set_default_texture_filter(.NEAREST)

	// Each integer selects a color from the palette: 0 = transparent, 1 = black, 2 = white.
	bitmap := [11][19]int{
		{0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0},
		{0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 1, 0, 0, 0},
		{0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 2, 1, 2, 1, 0, 0, 0},
		{0, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 2, 1, 2, 1, 1, 1, 0},
		{0, 1, 2, 2, 2, 1, 2, 2, 2, 1, 2, 2, 2, 1, 2, 1, 2, 1, 0},
		{0, 1, 2, 1, 2, 1, 2, 1, 2, 1, 2, 1, 2, 1, 2, 2, 1, 1, 0},
		{0, 1, 2, 1, 2, 1, 2, 2, 2, 1, 2, 2, 2, 1, 2, 1, 2, 1, 0},
		{0, 1, 1, 1, 1, 1, 1, 1, 2, 1, 1, 1, 1, 1, 1, 1, 1, 1, 0},
		{0, 0, 0, 0, 0, 1, 2, 2, 2, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0},
		{0, 0, 0, 0, 0, 1, 1, 1, 1, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0},
		{0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0},
	}
	palette := [3]gd.Color{
		{0, 0, 0, 0},
		{0, 0, 0, 255},
		{255, 255, 255, 255},
	}

	// Convert the grid into a flat array of RGBA pixels for uploading.
	pixels: [len(bitmap) * len(bitmap[0])]gd.Color
	for row, y in bitmap {
		for color, x in row {
			pixels[y * len(row) + x] = palette[color]
		}
	}

	// Upload once. The texture is reused for drawing and released by shutdown.
	logo := gd.create_texture({len(bitmap[0]), len(bitmap)})
	gd.update_texture(logo, pixels[:])

	position := [2]f32{80, 120}

	// update collects this frame's input and timing before the loop body runs.
	for gd.update() {
		// Scale movement by elapsed time to keep a constant speed across frame rates.
		step := 120 * gd.delta_time()
		if gd.key_down(.LEFT, .A)  { position.x -= step }
		if gd.key_down(.RIGHT, .D) { position.x += step }
		if gd.key_down(.UP, .W)    { position.y -= step }
		if gd.key_down(.DOWN, .S)  { position.y += step }

		if gd.key_pressed(.ESCAPE) { gd.request_quit() }

		// Offset the color channels to slowly cycle through dark background colors.
		time := gd.elapsed_time()
		gd.render_clear({u8(40 + 20 * math.sin(time * 0.4)), u8(45 + 20 * math.sin(time * 0.4 + 2)), u8(55 + 20 * math.sin(time * 0.4 + 4)), 255})

		// Use a centered anchor for the heading and a fixed position for the instructions.
		gd.set_letter_spacing(8)
		gd.draw_text("HELLO NGDK", {320, 0}, origin = {0.5, 0})
		gd.set_letter_spacing(0)
		gd.draw_text("Arrow keys / WASD move the logo. Esc quits.", {20, 320})
		gd.draw_texture(logo, position, 8)
		gd.render_present()
	}
}
