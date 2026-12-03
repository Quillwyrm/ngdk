package gdl

import "core:c"
import "core:fmt"
import "core:strings"
import sdl "vendor:sdl3"
import image "vendor:sdl3/image"


// State ========================================================================================

@(private)
Window := struct {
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


// Event processing =============================================================================

@(private)
window_handle_event :: proc(event: ^sdl.WindowEvent) {
	if event.windowID != sdl.GetWindowID(SDL_Window) {
		return
	}

	#partial switch event.type {
	case .WINDOW_MOVED:
		Window.moved = true
	case .WINDOW_RESIZED:
		Window.resized = true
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


// Window properties =============================================================================

//# window_size() -> [2]int  
// Return the client-area size as {width, height} in window coordinates, not framebuffer pixels.
window_size :: proc() -> [2]int {
	size: [2]c.int
	_ = sdl.GetWindowSize(SDL_Window, &size.x, &size.y)
	return {int(size.x), int(size.y)}
}


//# window_position() -> [2]int  
// Return the window's desktop position as {x, y}. Coordinates may be negative.
window_position :: proc() -> [2]int {
	position: [2]c.int
	_ = sdl.GetWindowPosition(SDL_Window, &position.x, &position.y)
	return {int(position.x), int(position.y)}
}


// Window state ==================================================================================

//# window_is_focused() -> bool  
// True if the window has keyboard focus.
window_is_focused :: proc() -> bool {
	return .INPUT_FOCUS in sdl.GetWindowFlags(SDL_Window)
}


//# window_is_minimized() -> bool  
// True if the window is minimized.
window_is_minimized :: proc() -> bool {
	return .MINIMIZED in sdl.GetWindowFlags(SDL_Window)
}


//# window_is_maximized() -> bool  
// True if the window is maximized.
// A requested change may be reported before it appears on screen.
window_is_maximized :: proc() -> bool {
	return .MAXIMIZED in sdl.GetWindowFlags(SDL_Window)
}


//# window_is_fullscreen() -> bool  
// True if the window is fullscreen.
// A requested change may be reported before it appears on screen.
window_is_fullscreen :: proc() -> bool {
	return .FULLSCREEN in sdl.GetWindowFlags(SDL_Window)
}


//# window_is_resizable() -> bool  
// True if the user can resize the window.
window_is_resizable :: proc() -> bool {
	return .RESIZABLE in sdl.GetWindowFlags(SDL_Window)
}


//# window_is_bordered() -> bool  
// True if the window border and title bar are enabled.
window_is_bordered :: proc() -> bool {
	return .BORDERLESS not_in sdl.GetWindowFlags(SDL_Window)
}


//# window_is_visible() -> bool  
// True if the window is not hidden. It may still be minimized or covered by other windows.
window_is_visible :: proc() -> bool {
	return .HIDDEN not_in sdl.GetWindowFlags(SDL_Window)
}


// Window transitions =============================================================================

//# window_moved() -> bool  
// True if the window moved during the last update. Checking does not clear the result.
window_moved :: proc() -> bool {
	return Window.moved
}


//# window_resized() -> bool  
// True if the window was resized during the last update. Checking does not clear the result.
window_resized :: proc() -> bool {
	return Window.resized
}


//# window_focus_gained() -> bool  
// True if the window gained keyboard focus during the last update.
// Checking does not clear the result.
window_focus_gained :: proc() -> bool {
	return Window.focus_gained
}


//# window_focus_lost() -> bool  
// True if the window lost keyboard focus during the last update.
// Checking does not clear the result.
window_focus_lost :: proc() -> bool {
	return Window.focus_lost
}


//# window_minimized() -> bool  
// True if the window became minimized during the last update. Checking does not clear the result.
window_minimized :: proc() -> bool {
	return Window.minimized
}


//# window_maximized() -> bool  
// True if the window became maximized during the last update. Checking does not clear the result.
window_maximized :: proc() -> bool {
	return Window.maximized
}


//# window_restored() -> bool  
// True if the window was restored during the last update. Checking does not clear the result.
window_restored :: proc() -> bool {
	return Window.restored
}


// Window control =================================================================================

//# set_window_size(size: [2]int)  
// Request a client-area size of {width, height} in window coordinates.
// Dimensions must be positive and fit c.int. The window system may adjust the size or apply it later.
set_window_size :: proc(#no_broadcast size: [2]int) {
	if !sdl.SetWindowSize(SDL_Window, c.int(size.x), c.int(size.y)) {
		fmt.eprintfln("gdl.set_window_size: could not resize window to %d x %d: %s", size.x, size.y, sdl.GetError())
	}
}


//# set_window_position(pos: [2]int)  
// Request a desktop position of {x, y}; negative coordinates are allowed.
// Components must fit c.int. The window system may adjust the position or apply it later.
set_window_position :: proc(#no_broadcast pos: [2]int) {
	if !sdl.SetWindowPosition(SDL_Window, c.int(pos.x), c.int(pos.y)) {
		fmt.eprintfln("gdl.set_window_position: could not move window to {%d, %d}: %s", pos.x, pos.y, sdl.GetError())
	}
}


//# set_window_title(title: string)  
// Set the window title from UTF-8 text.
set_window_title :: proc(title: string) {
	title_c, allocation_error := strings.clone_to_cstring(title)
	if allocation_error != nil {
		fmt.eprintfln("gdl.set_window_title: could not allocate the window title (%v).", allocation_error)
		return
	}
	defer delete(title_c)

	_ = sdl.SetWindowTitle(SDL_Window, title_c)
}


//# set_window_icon(path: string)  
// Load and apply a window icon from an image file.
set_window_icon :: proc(path: string) {
	path_c, allocation_error := strings.clone_to_cstring(path)
	if allocation_error != nil {
		fmt.eprintfln("gdl.set_window_icon: could not allocate the icon path for '%s' (%v).", path, allocation_error)
		return
	}
	defer delete(path_c)

	icon := image.Load(path_c)
	if icon == nil {
		fmt.eprintfln("gdl.set_window_icon: could not load icon '%s': %s", path, sdl.GetError())
		return
	}
	defer sdl.DestroySurface(icon)

	if !sdl.SetWindowIcon(SDL_Window, icon) {
		fmt.eprintfln("gdl.set_window_icon: could not apply icon '%s': %s", path, sdl.GetError())
	}
}


//# set_window_fullscreen(enabled: bool)  
// Switch between fullscreen and windowed modes.
// The change may take effect after the call returns.
set_window_fullscreen :: proc(enabled: bool) {
	if !sdl.SetWindowFullscreen(SDL_Window, enabled) {
		fmt.eprintfln("gdl.set_window_fullscreen: could not %s fullscreen: %s", "enable" if enabled else "disable", sdl.GetError())
	}
}


//# set_window_bordered(enabled: bool)  
// Enable or disable the window border and title bar.
set_window_bordered :: proc(enabled: bool) {
	_ = sdl.SetWindowBordered(SDL_Window, enabled)
}


//# set_window_resizable(enabled: bool)  
// Allow or prevent resizing by the user.
set_window_resizable :: proc(enabled: bool) {
	_ = sdl.SetWindowResizable(SDL_Window, enabled)
}


//# maximize_window()  
// Maximize the window. The window must be resizable.
// The change may take effect after the call returns.
maximize_window :: proc() {
	if !sdl.MaximizeWindow(SDL_Window) {
		fmt.eprintln("gdl.maximize_window: could not maximize window:", sdl.GetError())
	}
}


//# minimize_window()  
// Minimize the window. The change may take effect after the call returns.
minimize_window :: proc() {
	if !sdl.MinimizeWindow(SDL_Window) {
		fmt.eprintln("gdl.minimize_window: could not minimize window:", sdl.GetError())
	}
}


//# restore_window()  
// Restore the window from a minimized or maximized state.
// The change may take effect after the call returns.
restore_window :: proc() {
	if !sdl.RestoreWindow(SDL_Window) {
		fmt.eprintln("gdl.restore_window: could not restore window:", sdl.GetError())
	}
}


//# show_window()  
// Show the window.
show_window :: proc() {
	_ = sdl.ShowWindow(SDL_Window)
}


//# hide_window()  
// Hide the window without destroying it.
hide_window :: proc() {
	_ = sdl.HideWindow(SDL_Window)
}


// Cursor control =================================================================================

//# set_cursor(shape: sdl.SystemCursor)  
// Select the mouse cursor shape.
set_cursor :: proc(shape: sdl.SystemCursor) {
	cursor := Window.system_cursors[shape]
	if cursor == nil {
		cursor = sdl.CreateSystemCursor(shape)
		if cursor == nil {
			fmt.eprintfln("gdl.set_cursor: could not create system cursor %v: %s", shape, sdl.GetError())
			return
		}
		Window.system_cursors[shape] = cursor
	}

	_ = sdl.SetCursor(cursor)
}


//# show_cursor()  
// Show the mouse cursor.
show_cursor :: proc() {
	_ = sdl.ShowCursor()
}


//# hide_cursor()  
// Hide the mouse cursor.
hide_cursor :: proc() {
	_ = sdl.HideCursor()
}


//# cursor_is_visible() -> bool  
// True if the mouse cursor is set to be shown.
cursor_is_visible :: proc() -> bool {
	return sdl.CursorVisible()
}
