package ngdk

import "core:c"
import "core:fmt"
import "core:math"
import "core:os"
import "core:strings"
import sdl "vendor:sdl3"
import image "vendor:sdl3/image"


// State ----------------------------------------------------------------------------------------

@(private)
Window := struct {
	// The applied scale is shared by window drawing and font rasterization.
	auto_dpi:  bool,
	dpi_scale: f32,

	// Transitions collected during each update.
	moved:        bool,
	resized:      bool,
	focus_gained: bool,
	focus_lost:   bool,
	minimized:    bool,
	maximized:    bool,
	restored:     bool,

	system_cursors: [sdl.SystemCursor]^sdl.Cursor,
}{}


// Display scaling ------------------------------------------------------------------------------

// Return native-to-public window scale from actual per-axis pixel dimensions.
@(private)
window_coordinate_scale :: proc() -> [2]f32 {
	native_size: [2]c.int
	_ = sdl.GetWindowSize(SDL_Window, &native_size.x, &native_size.y)
	return cast([2]f32)window_pixel_size() / cast([2]f32)native_size / Window.dpi_scale
}

// Keep window rendering and font resolution in sync, preserving the selected drawing target.
@(private)
apply_window_dpi :: proc(scale: f32) {
	// SDL applies scale to the selected target; only the window receives DPI compensation.
	target, _ := sdl.GetRenderTarget(SDL_Renderer).(^Texture)
	if target != nil {
		if !sdl.SetRenderTarget(SDL_Renderer, nil) {
			fmt.eprintln("ngdk: could not select the window to change its display scale:", sdl.GetError())
			os.exit(1)
		}
	}
	if !sdl.SetRenderScale(SDL_Renderer, scale, scale) {
		fmt.eprintfln("ngdk: could not apply window drawing scale %g: %s", scale, sdl.GetError())
		os.exit(1)
	}
	if target != nil {
		if !sdl.SetRenderTarget(SDL_Renderer, target) {
			fmt.eprintln("ngdk: could not restore the texture drawing target after changing display scale:", sdl.GetError())
			os.exit(1)
		}
	}

	// Publish the new factor only after every font has discarded its previous-resolution glyphs.
	if scale != Window.dpi_scale {
		resize_fonts_for_dpi(scale)
	}
	Window.dpi_scale = scale
}


// Event processing -----------------------------------------------------------------------------

@(private)
window_handle_event :: proc(event: sdl.WindowEvent) {
	if event.windowID != sdl.GetWindowID(SDL_Window) {
		return
	}

	#partial switch event.type {
	case .WINDOW_MOVED:
		Window.moved = true
	case .WINDOW_RESIZED:
		Window.resized = true
	case .WINDOW_PIXEL_SIZE_CHANGED, .WINDOW_DISPLAY_SCALE_CHANGED:
		Window.resized = true
		if Window.auto_dpi {
			scale := sdl.GetWindowDisplayScale(SDL_Window)
			if scale != Window.dpi_scale {
				apply_window_dpi(scale)
			}
		}
	case .WINDOW_FOCUS_GAINED:
		Window.focus_gained = true
	case .WINDOW_FOCUS_LOST:
		Window.focus_lost = true
	case .WINDOW_MINIMIZED:
		Window.minimized = true
	case .WINDOW_MAXIMIZED:
		Window.maximized = true
	case .WINDOW_RESTORED:
		Window.restored = true
	}
}


// Window properties -----------------------------------------------------------------------------

// Return the client-area size as {width, height} in public window units.
window_size :: proc() -> [2]f32 {
	return cast([2]f32)window_pixel_size() / Window.dpi_scale
}

// Return the window's actual client-area size in pixels, regardless of the drawing target.
window_pixel_size :: proc() -> [2]i32 {
	size: [2]i32
	_ = sdl.GetWindowSizeInPixels(SDL_Window, &size.x, &size.y)
	return size
}

// Return pixels per public window unit; one when automatic DPI handling is disabled.
window_dpi_scale :: proc() -> f32 {
	return Window.dpi_scale
}

// Return the window's desktop position as {x, y}.
window_position :: proc() -> [2]i32 {
	position: [2]i32
	_ = sdl.GetWindowPosition(SDL_Window, &position.x, &position.y)
	return position
}


// Window state ----------------------------------------------------------------------------------

// True if the window has keyboard focus.
window_is_focused :: proc() -> bool {
	return .INPUT_FOCUS in sdl.GetWindowFlags(SDL_Window)
}

// True if the window is minimized.
window_is_minimized :: proc() -> bool {
	return .MINIMIZED in sdl.GetWindowFlags(SDL_Window)
}

// True if the window is maximized.
window_is_maximized :: proc() -> bool {
	return .MAXIMIZED in sdl.GetWindowFlags(SDL_Window)
}

// True if the window is fullscreen.
window_is_fullscreen :: proc() -> bool {
	return .FULLSCREEN in sdl.GetWindowFlags(SDL_Window)
}

// True if the user can resize the window.
window_is_resizable :: proc() -> bool {
	return .RESIZABLE in sdl.GetWindowFlags(SDL_Window)
}

// True if the window border and title bar are enabled.
window_is_bordered :: proc() -> bool {
	return .BORDERLESS not_in sdl.GetWindowFlags(SDL_Window)
}

// True if the window is not hidden.
window_is_visible :: proc() -> bool {
	return .HIDDEN not_in sdl.GetWindowFlags(SDL_Window)
}


// Window transitions -----------------------------------------------------------------------------

// True if the window moved during the last update.
window_moved :: proc() -> bool {
	return Window.moved
}

// True if window dimensions, pixel dimensions or display scale changed during the last update.
window_resized :: proc() -> bool {
	return Window.resized
}

// True if the window gained keyboard focus during the last update.
window_focus_gained :: proc() -> bool {
	return Window.focus_gained
}

// True if the window lost keyboard focus during the last update.
window_focus_lost :: proc() -> bool {
	return Window.focus_lost
}

// True if the window became minimized during the last update.
window_minimized :: proc() -> bool {
	return Window.minimized
}

// True if the window became maximized during the last update.
window_maximized :: proc() -> bool {
	return Window.maximized
}

// True if the window was restored during the last update.
window_restored :: proc() -> bool {
	return Window.restored
}


// Window control ---------------------------------------------------------------------------------

// Enable DPI-independent window units and matching font resolution, or disable to use pixels.
set_auto_dpi :: proc(enabled: bool) {
	if enabled == Window.auto_dpi {
		return
	}

	scale: f32 = 1
	if enabled {
		scale = sdl.GetWindowDisplayScale(SDL_Window)
	}
	apply_window_dpi(scale)
	Window.auto_dpi = enabled
}

// Request whole-number client dimensions in the current public window units.
set_window_size :: proc(#no_broadcast size: [2]i32) {
	native_size := cast([2]f32)size / window_coordinate_scale()
	if !sdl.SetWindowSize(SDL_Window, c.int(math.round(native_size.x)), c.int(math.round(native_size.y))) {
		fmt.eprintfln("ngdk.set_window_size: could not resize window to %d x %d: %s", size.x, size.y, sdl.GetError())
	}
}

// Request a desktop position of {x, y}.
set_window_position :: proc(#no_broadcast pos: [2]i32) {
	if !sdl.SetWindowPosition(SDL_Window, pos.x, pos.y) {
		fmt.eprintfln("ngdk.set_window_position: could not move window to {%d, %d}: %s", pos.x, pos.y, sdl.GetError())
	}
}

// Set the window title from UTF-8 text.
set_window_title :: proc(title: string) {
	title_c, allocation_error := strings.clone_to_cstring(title, Runtime.allocator)
	if allocation_error != nil {
		fmt.eprintfln("ngdk.set_window_title: could not allocate the window title (%v).", allocation_error)
		return
	}
	defer delete(title_c, Runtime.allocator)

	_ = sdl.SetWindowTitle(SDL_Window, title_c)
}

// Load and apply a window icon from an image file.
set_window_icon :: proc(path: string) {
	path_c, allocation_error := strings.clone_to_cstring(path, Runtime.allocator)
	if allocation_error != nil {
		fmt.eprintfln("ngdk.set_window_icon: could not allocate the icon path for '%s' (%v).", path, allocation_error)
		return
	}
	defer delete(path_c, Runtime.allocator)

	icon := image.Load(path_c)
	if icon == nil {
		fmt.eprintfln("ngdk.set_window_icon: could not load icon '%s': %s", path, sdl.GetError())
		return
	}
	defer sdl.DestroySurface(icon)

	if !sdl.SetWindowIcon(SDL_Window, icon) {
		fmt.eprintfln("ngdk.set_window_icon: could not apply icon '%s': %s", path, sdl.GetError())
	}
}

// Switch between fullscreen and windowed modes.
set_window_fullscreen :: proc(enabled: bool) {
	if !sdl.SetWindowFullscreen(SDL_Window, enabled) {
		fmt.eprintfln("ngdk.set_window_fullscreen: could not %s fullscreen: %s", "enable" if enabled else "disable", sdl.GetError())
	}
}

// Enable or disable the window border and title bar.
set_window_bordered :: proc(enabled: bool) {
	_ = sdl.SetWindowBordered(SDL_Window, enabled)
}

// Allow or prevent resizing by the user.
set_window_resizable :: proc(enabled: bool) {
	_ = sdl.SetWindowResizable(SDL_Window, enabled)
}

// Maximize the window. The window must be resizable.
maximize_window :: proc() {
	if !sdl.MaximizeWindow(SDL_Window) {
		fmt.eprintln("ngdk.maximize_window: could not maximize window:", sdl.GetError())
	}
}

// Minimize the window.
minimize_window :: proc() {
	if !sdl.MinimizeWindow(SDL_Window) {
		fmt.eprintln("ngdk.minimize_window: could not minimize window:", sdl.GetError())
	}
}

// Restore the window from a minimized or maximized state.
restore_window :: proc() {
	if !sdl.RestoreWindow(SDL_Window) {
		fmt.eprintln("ngdk.restore_window: could not restore window:", sdl.GetError())
	}
}

// Show the window.
show_window :: proc() {
	_ = sdl.ShowWindow(SDL_Window)
}

// Hide the window.
hide_window :: proc() {
	_ = sdl.HideWindow(SDL_Window)
}


// Cursor control ---------------------------------------------------------------------------------

// Select the mouse cursor shape.
set_cursor :: proc(shape: sdl.SystemCursor) {
	cursor := Window.system_cursors[shape]
	if cursor == nil {
		cursor = sdl.CreateSystemCursor(shape)
		if cursor == nil {
			fmt.eprintfln("ngdk.set_cursor: could not create system cursor %v: %s", shape, sdl.GetError())
			return
		}
		Window.system_cursors[shape] = cursor
	}

	_ = sdl.SetCursor(cursor)
}

// Show the mouse cursor.
show_cursor :: proc() {
	_ = sdl.ShowCursor()
}

// Hide the mouse cursor.
hide_cursor :: proc() {
	_ = sdl.HideCursor()
}

// True if the mouse cursor is set to be shown.
cursor_is_visible :: proc() -> bool {
	return sdl.CursorVisible()
}
