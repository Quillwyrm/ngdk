// One window and renderer, used on the main thread. Call init before using the package.
// Update establishes input and timing; the application owns its loop, simulation and drawing.
package ngdk

import "base:runtime"
import "core:c"
import "core:fmt"
import "core:math"
import "core:mem"
import "core:os"
import "core:strings"
import sdl "vendor:sdl3"
import ttf "vendor:sdl3/ttf"


// Native resources ------------------------------------------------------------------------------

// Borrowed native window and renderer handles for direct SDL calls.
SDL_Window:   ^sdl.Window
SDL_Renderer: ^sdl.Renderer


// Runtime state ---------------------------------------------------------------------------------

@(private)
Runtime := struct {
	allocator: mem.Allocator,

	quit_requested: bool,
	quit_accepted:  bool,
	last_update_ns: Maybe(u64),
	delta_time:     f32,

	event_handler: proc(event: ^sdl.Event),
	quit_handler:  proc() -> bool,
}{}


// Diagnostics -----------------------------------------------------------------------------------

// Publish and print one diagnostic, formatting borrowed native reasons before replacing SDL's storage.
@(private)
report_error :: proc(format: string, args: ..any) {
	allocator := runtime.heap_allocator()
	body := fmt.caprintf(format, ..args, allocator = allocator)
	defer delete(body, allocator)

	sdl.SetError("ngdk: %s", body)
	fmt.eprintln(sdl.GetError())
}

// Return the latest diagnostic, borrowing SDL's error storage.
// Copy the string to retain it across later calls.
get_error :: proc() -> string {
	return string(sdl.GetError())
}


// Renderer settings -----------------------------------------------------------------------------

// Enable or disable synchronization with the display's refresh rate (VSync).
set_vsync :: proc(enabled: bool) {
	_ = sdl.SetRenderVSync(SDL_Renderer, 1 if enabled else 0)
}

// Set filtering for subsequently created textures.
set_default_texture_filter :: proc(mode: sdl.ScaleMode) {
	_ = sdl.SetDefaultTextureScaleMode(SDL_Renderer, mode)
}


// Handlers --------------------------------------------------------------------------------------

// Register a callback for each SDL event processed by update; the event is borrowed for the call.
// Pass nil to remove the callback.
set_event_handler :: proc(handler: proc(event: ^sdl.Event)) {
	Runtime.event_handler = handler
}

// Register a callback that returns true to allow quitting or false to cancel.
// Pass nil to accept quit requests automatically.
set_quit_handler :: proc(handler: proc() -> bool) {
	Runtime.quit_handler = handler
}


// Frame coordination ----------------------------------------------------------------------------

// Return elapsed seconds between update starts.
delta_time :: proc() -> f32 {
	return Runtime.delta_time
}

// Return seconds since SDL initialization, independently of update.
elapsed_time :: proc() -> f64 {
	return f64(sdl.GetTicksNS()) / sdl.NS_PER_SECOND
}

// Request that update return false, unless the quit handler cancels.
request_quit :: proc() {
	Runtime.quit_requested = true
}

// Update input, window events and frame timing.
// Return true to continue, or false when quitting.
update :: proc() -> bool {
	current_update_ns := sdl.GetTicksNS()
	previous_update_ns, has_previous_update := Runtime.last_update_ns.(u64)
	if has_previous_update {
		Runtime.delta_time = f32(f64(current_update_ns - previous_update_ns) / sdl.NS_PER_SECOND)
	}
	Runtime.last_update_ns = current_update_ns

	// Begin a new update interval, retaining held keys and text storage.
	Input.key_pressed  = {}
	Input.key_released = {}
	Input.key_repeated = {}

	Input.mouse_pressed  = 0
	Input.mouse_released = 0
	Input.mouse_wheel    = {}

	for &gamepad in Input.gamepads {
		gamepad.pressed  = {}
		gamepad.released = {}
		gamepad.previous_triggers = gamepad.triggers
	}

	clear(&Input.text_buffer)

	Window.moved        = false
	Window.resized      = false
	Window.focus_gained = false
	Window.focus_lost   = false
	Window.minimized    = false
	Window.maximized    = false
	Window.restored     = false

	// Process and forward events, combining quit requests for this update.
	event: sdl.Event
	for sdl.PollEvent(&event) {
		#partial switch event.type {
		case .QUIT:
			Runtime.quit_requested = true
		case .WINDOW_CLOSE_REQUESTED:
			if event.window.windowID == sdl.GetWindowID(SDL_Window) {
				Runtime.quit_requested = true
			}
		}

		if event.type >= .WINDOW_FIRST && event.type <= .WINDOW_LAST {
			window_handle_event(event.window)
		}

		input_handle_event(event)
		if Runtime.event_handler != nil {
			Runtime.event_handler(&event)
		}
	}

	// Sample triggers after all connection events, preserving each device's previous sample.
	for &gamepad in Input.gamepads {
		if gamepad.handle != nil {
			gamepad.triggers[.LEFT]  = f32(sdl.GetGamepadAxis(gamepad.handle, .LEFT_TRIGGER)) / 32767
			gamepad.triggers[.RIGHT] = f32(sdl.GetGamepadAxis(gamepad.handle, .RIGHT_TRIGGER)) / 32767
		}
	}

	// Decide once, after the interval's state is complete.
	if Runtime.quit_requested {
		Runtime.quit_requested = false
		if Runtime.quit_handler == nil || Runtime.quit_handler() {
			Runtime.quit_accepted = true
		}
	}

	return !Runtime.quit_accepted
}


// Lifetime --------------------------------------------------------------------------------------

// Open a window with whole DPI-independent dimensions and initialize drawing, text, input and timing.
// Keep the allocator usable until shutdown. Exit if essential setup fails.
init :: proc(title: string, #no_broadcast window_size: [2]i32, window_flags: sdl.WindowFlags = {}, allocator: mem.Allocator = context.allocator) {
	ensure(SDL_Renderer == nil, "ngdk.init: already initialized; call ngdk.shutdown first.")

	Runtime = {allocator = allocator}

	title_c, allocation_error := strings.clone_to_cstring(title, Runtime.allocator)
	if allocation_error != nil {
		report_error("could not allocate memory for the window title (%v)", allocation_error)
		os.exit(1)
	}
	defer delete(title_c, Runtime.allocator)

	if !sdl.CreateWindowAndRenderer(title_c, window_size.x, window_size.y, window_flags + sdl.WINDOW_HIGH_PIXEL_DENSITY, &SDL_Window, &SDL_Renderer) {
		report_error("could not create window and renderer: %s", sdl.GetError())
		os.exit(1)
	}

	set_vsync(true)

	Window = {auto_dpi = true, dpi_scale = 1}

	Input = {pad_deadzone = 0.2}
	Input.text_buffer = make([dynamic]u8, Runtime.allocator)

	// Gamepad support is optional; a failure leaves keyboard and mouse input available.
	if !sdl.Init({.GAMEPAD}) {
		report_error("could not initialize gamepad input: %s", sdl.GetError())
	} else {
		sdl.SetGamepadEventsEnabled(true)

		count: c.int
		ids := sdl.GetGamepads(&count)
		if ids == nil {
			report_error("could not list connected gamepads: %s", sdl.GetError())
		} else {
			for id in ids[:count] {
				open_gamepad(id)
			}
			sdl.free(rawptr(ids))
		}
	}

	Gfx = {}
	Gfx.color      = {1, 1, 1, 1}
	Gfx.blend_mode = sdl.BLENDMODE_BLEND

	Gfx.transform_stack[0] = 1

	if !ttf.Init() {
		report_error("could not initialize font rendering: %s", sdl.GetError())
		os.exit(1)
	}

	Text = {alignment = .LEFT, pixel_snapping = true}

	Text.fonts         = make(type_of(Text.fonts), Runtime.allocator)
	Text.vertices      = make(type_of(Text.vertices), Runtime.allocator)
	Text.quad_textures = make(type_of(Text.quad_textures), Runtime.allocator)
	Text.indices       = make(type_of(Text.indices), Runtime.allocator)
	Text.lines         = make(type_of(Text.lines), Runtime.allocator)

	// The created window supplies its display scale. Establish drawing units before loading fonts.
	apply_window_dpi(sdl.GetWindowDisplayScale(SDL_Window))
	native_size := cast([2]f32)window_size / window_coordinate_scale()
	requested_size := [2]c.int{c.int(math.round(native_size.x)), c.int(math.round(native_size.y))}
	if requested_size != window_size {
		if !sdl.SetWindowSize(SDL_Window, requested_size.x, requested_size.y) {
			report_error("could not request initial window size %dx%d: %s", window_size.x, window_size.y, sdl.GetError())
		}
	}

	default_font_bytes :: #load("assets/EnterCommand.ttf")
	font_stream := sdl.IOFromConstMem(raw_data(default_font_bytes), len(default_font_bytes))
	if font_stream == nil {
		report_error("could not open built-in font data: %s", sdl.GetError())
		os.exit(1)
	}
	font_handle := ttf.OpenFontIO(font_stream, true, 16 * Window.dpi_scale)
	if font_handle == nil {
		report_error("could not open built-in font: %s", sdl.GetError())
		os.exit(1)
	}
	// TODO: decide if i care about setting default font filter
	Text.default_font = font_create(font_handle, 16)
	if Text.default_font == nil {
		report_error("could not prepare built-in font: %s", sdl.GetError())
		os.exit(1)
	}
	Text.font = Text.default_font
}

// Close the window, release owned resources and shut down SDL.
shutdown :: proc() {
	if SDL_Renderer == nil {
		return
	}

	for font in Text.fonts {
		font_release(font)
	}
	delete(Text.fonts)
	delete(Text.vertices)
	delete(Text.quad_textures)
	delete(Text.indices)
	delete(Text.lines)
	Text = {}
	ttf.Quit()

	for gamepad in Input.gamepads {
		if gamepad.handle != nil {
			sdl.CloseGamepad(gamepad.handle)
		}
	}
	delete(Input.text_buffer)
	Input = {}

	for cursor in Window.system_cursors {
		sdl.DestroyCursor(cursor)
	}
	Window = {}
	Runtime = {}

	sdl.DestroyRenderer(SDL_Renderer)
	sdl.DestroyWindow(SDL_Window)

	SDL_Renderer = nil
	SDL_Window = nil

	sdl.Quit()
}
