package main

import "core:fmt"
import gd "../ngdk"

main :: proc() {
	gd.init("NGDK Graphics sample", {960, 640})
	defer gd.shutdown()

	character := gd.load_texture("assets/character_yellow_front.png")
	block := gd.load_texture("assets/block_green.png")

	position := [2]f32{0, 0}
	angle: f32
	zoom: f32 = 1
	tinted := false

	help_text :: "WASD: move   Q/E: rotate   Scroll: zoom\nLeft click: place   Space: tint   Esc: quit\nThe player label shares the character's transform and tint. This overlay stays in window coordinates."

	for gd.update() {
		// Input and movement -------------------------------------------------------------------

		if gd.key_pressed(.ESCAPE) {
			break
		}

		dt := gd.delta_time()
		if gd.key_down(.W) { position.y -= 180 * dt }
		if gd.key_down(.S) { position.y += 180 * dt }
		if gd.key_down(.A) { position.x -= 180 * dt }
		if gd.key_down(.D) { position.x += 180 * dt }

		if gd.key_down(.Q) { angle -= 2 * dt }
		if gd.key_down(.E) { angle += 2 * dt }

		zoom = clamp(zoom + gd.mouse_wheel_delta().y * 0.1, 0.25, 3)
		if gd.key_pressed(.SPACE) {
			tinted = !tinted
		}

		// World -------------------------------------------------------------------------------

		gd.render_clear({24, 28, 40, 255})
		if tinted {
			gd.set_draw_color({255, 160, 160, 255})
		} else {
			gd.set_draw_color({255, 255, 255, 255})
		}

		// Center and zoom the world. Mouse conversion uses this same current space.
		gd.transform_begin()
			gd.transform_translate({480, 320})
			gd.transform_scale(zoom)

			if gd.mouse_pressed(1) {
				position = gd.window_to_local(gd.mouse_position())
			}

			for y in -2 ..= 2 {
				for x in -3 ..= 3 {
					gd.draw_texture(block, {f32(x * 64), f32(y * 64)}, origin = 0.5)
				}
			}

			// Text and texture inherit the same character space.
			gd.transform_begin()
				gd.transform_translate(position)
				gd.transform_rotate(angle)
				gd.draw_texture(character, {0, 0}, origin = 0.5)
				gd.draw_text("player", {0, -52}, origin = {0.5, 1})
			gd.transform_end()

			// Draw arguments add placement within the current world space.
			gd.draw_texture_region(block, {0, 0, 32, 32}, {-280, -200}, 2, -angle, 0.5)
		gd.transform_end()


		// Window overlay ----------------------------------------------------------------------

		gd.set_draw_color({255, 255, 255, 255})
		gd.set_letter_spacing(1)
		gd.draw_text("Textures + text", {24, 24}, 2)
		gd.set_letter_spacing(0)

		// Format live values without allocating a string each frame.
		status_buffer: [192]u8
		status := fmt.bprintf(status_buffer[:], "Position: %.0f, %.0f\nRotation: %.2f rad\nZoom: %.2fx", position.x, position.y, angle, zoom)
		gd.set_text_alignment(.RIGHT)
		gd.draw_text(status, {936, 24}, origin = {1, 0})
		gd.set_text_alignment(.LEFT)

		// Anchor the wrapped block above the bottom margin, regardless of its line count.
		gd.set_line_spacing(4)
		gd.draw_text_wrap(help_text, {24, 616}, 560, origin = {0, 1})
		gd.set_line_spacing(0)

		gd.render_present()
	}
}
