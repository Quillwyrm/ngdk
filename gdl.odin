// One window and renderer, used on the main thread. Call init before using the package.
// Update establishes input and timing; the application owns its loop, simulation and drawing.
package gdl

import "core:c"
import "core:fmt"
import "core:os"
import "core:strings"
import sdl "vendor:sdl3"


// Native resources ==============================================================================

// Use these borrowed handles for direct SDL calls. Do not replace or destroy them; shutdown releases them.
SDL_Window:   ^sdl.Window
SDL_Renderer: ^sdl.Renderer


// Runtime state =================================================================================

@(private)
Runtime := struct {
	quit_accepted:  bool,
	last_update_ns: Maybe(u64),
	delta_time:     f32,

	event_handler: proc(event: ^sdl.Event),
	quit_handler:  proc() -> bool,
}{}


// Diagnostics ===================================================================================

//# get_error() -> string  
// Return the current error message.
// Read it immediately after a failure. Later calls, including direct SDL calls, can overwrite the text.
// Copy the string to keep it. An existing message does not mean the last call failed.
get_error :: proc() -> string {
	return string(sdl.GetError())
}


// Renderer settings =============================================================================

//# set_vsync(enabled: bool)  
// Enable or disable synchronization with the display's refresh rate (VSync).
set_vsync :: proc(enabled: bool) {
	_ = sdl.SetRenderVSync(SDL_Renderer, 1 if enabled else 0)
}


//# set_default_texture_filter(mode: sdl.ScaleMode)  
// Set filtering for subsequently created textures; existing textures keep their mode.
// Accepts .NEAREST, .LINEAR or .PIXELART.
set_default_texture_filter :: proc(mode: sdl.ScaleMode) {
	_ = sdl.SetDefaultTextureScaleMode(SDL_Renderer, mode)
}


// Handlers ======================================================================================

// Register handlers after init. Do not poll events, call update or call shutdown from a handler.

//# set_event_handler(handler: proc(event: ^sdl.Event))  
// Register a callback for every SDL event received during update.
// Input and window events are handled before the callback. Event data is valid only for that call.
// Pass nil to remove the callback. It stays registered until replaced or shutdown.
// Replacing it takes effect from the next invocation.
set_event_handler :: proc(handler: proc(event: ^sdl.Event)) {
	Runtime.event_handler = handler
}


//# set_quit_handler(handler: proc() -> bool)  
// Register a callback that decides whether to quit.
// Called once after event processing when quitting was requested; return true to allow it or false to keep running.
// Pass nil to accept quit requests automatically. The callback stays registered until replaced or shutdown.
set_quit_handler :: proc(handler: proc() -> bool) {
	Runtime.quit_handler = handler
}


// Frame coordination ============================================================================

//# delta_time() -> f32  
// Return elapsed seconds between update starts.
// The first update reports zero; elapsed time is not clamped.
delta_time :: proc() -> f32 {
	return Runtime.delta_time
}


//# update() -> bool  
// Update input, window events and frame timing.
// Return true to continue, or false after a quit request has been accepted.
// Event callbacks run during processing; the quit callback runs afterwards if quitting was requested.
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

	clear(&Input.text_buffer)

	Window.moved        = false
	Window.resized      = false
	Window.focus_gained = false
	Window.focus_lost   = false
	Window.minimized    = false
	Window.maximized    = false
	Window.restored     = false

	// Process and forward events, combining quit requests for this update.
	quit_requested: bool
	event: sdl.Event
	for sdl.PollEvent(&event) {
		#partial switch event.type {
		case .QUIT:
			quit_requested = true
		case .WINDOW_CLOSE_REQUESTED:
			if event.window.windowID == sdl.GetWindowID(SDL_Window) {
				quit_requested = true
			}
		}

		if event.type >= .WINDOW_FIRST && event.type <= .WINDOW_LAST {
			window_handle_event(&event.window)
		}

		input_handle_event(&event)
		if Runtime.event_handler != nil {
			Runtime.event_handler(&event)
		}
	}

	// Decide once, after the interval's state is complete.
	if quit_requested {
		if Runtime.quit_handler == nil || Runtime.quit_handler() {
			Runtime.quit_accepted = true
		}
	}

	return !Runtime.quit_accepted
}


// Lifetime ======================================================================================

//# init(title: string, window_size: [2]int, window_flags: sdl.WindowFlags = {})  
// Open a window and prepare drawing, input and timing. Dimensions must be positive and fit c.int.
// Starts with no transform, white tint, normal alpha blending, VSync enabled and linear texture filtering.
// The context.allocator used here must remain usable until shutdown.
// Failure prints the reason and exits with status 1. Call shutdown before initializing again.
init :: proc(title: string, window_size: [2]int, window_flags: sdl.WindowFlags = {}) {
	ensure(SDL_Renderer == nil, "gdl.init: already initialized; call gdl.shutdown first.")

	title_c, allocation_error := strings.clone_to_cstring(title)
	if allocation_error != nil {
		fmt.eprintfln("gdl.init: could not allocate the window title (%v).", allocation_error)
		os.exit(1)
	}
	defer delete(title_c)

	if !sdl.CreateWindowAndRenderer(title_c, c.int(window_size.x), c.int(window_size.y), window_flags, &SDL_Window, &SDL_Renderer) {
		fmt.eprintln("gdl.init: could not create the window and renderer:", sdl.GetError())
		os.exit(1)
	}

	set_vsync(true)

	Runtime = {}
	Window = {}

	Input = {}
	Input.text_buffer = make([dynamic]u8)

	Gfx.color      = {1, 1, 1, 1}
	Gfx.blend_mode = sdl.BLENDMODE_BLEND

	Gfx.transform_depth    = 0
	Gfx.transform_stack[0] = 1
}


//# shutdown()  
// Close the window, free remaining textures and shut down SDL.
// Finish other SDL work first. Calling while inactive does nothing.
shutdown :: proc() {
	if SDL_Renderer == nil {
		return
	}

	delete(Input.text_buffer)
	Input.text_buffer = {}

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
