package gdl

import "core:fmt"
import "core:os"
import sdl "vendor:sdl3"


// Key identifiers ===============================================================================

// Logical keys, translated from SDL keycodes. UNKNOWN never acquires input state.
Keycode :: enum {
	UNKNOWN,

	A, B, C, D, E, F, G, H, I, J, K, L, M,
	N, O, P, Q, R, S, T, U, V, W, X, Y, Z,

	NUM_0, NUM_1, NUM_2, NUM_3, NUM_4,
	NUM_5, NUM_6, NUM_7, NUM_8, NUM_9,

	SPACE, TAB, ENTER, BACKSPACE, INSERT, DELETE, ESCAPE,

	UP, DOWN, LEFT, RIGHT,
	HOME, END, PAGE_UP, PAGE_DOWN,

	LEFT_SHIFT, RIGHT_SHIFT,
	LEFT_CTRL, RIGHT_CTRL,
	LEFT_ALT, RIGHT_ALT,
	LEFT_SUPER, RIGHT_SUPER,

	F1, F2, F3, F4, F5, F6,
	F7, F8, F9, F10, F11, F12,

	F13, F14, F15, F16, F17, F18,
	F19, F20, F21, F22, F23, F24,

	APOSTROPHE, COMMA, MINUS, PERIOD, SLASH, SEMICOLON, EQUALS,
	LEFT_BRACKET, RIGHT_BRACKET, BACKSLASH, GRAVE,

	KP_0, KP_1, KP_2, KP_3, KP_4,
	KP_5, KP_6, KP_7, KP_8, KP_9,

	KP_PERIOD, KP_COMMA, KP_DIVIDE, KP_MULTIPLY,
	KP_MINUS, KP_PLUS, KP_ENTER, KP_EQUALS,

	CAPS_LOCK, NUM_LOCK, SCROLL_LOCK, PRINT_SCREEN, PAUSE, MENU,
}


// State ========================================================================================

@(private)
Input := struct {
	key_down:     [Keycode]bool,
	key_pressed:  [Keycode]bool,
	key_released: [Keycode]bool,
	key_repeated: [Keycode]bool,

	// Masks retain SDL's native button numbering. Public queries swap right and middle.
	mouse_pressed:  u32,
	mouse_released: u32,
	mouse_wheel:    [2]f32,

	// Capacity and the initialization allocator persist; used bytes belong to the current update.
	text_buffer: [dynamic]u8,
}{}


// Native translation ============================================================================

@(private)
keycode_from_sdl :: proc(keycode: sdl.Keycode) -> Keycode {
	switch keycode {
	case sdl.K_A:            return .A
	case sdl.K_B:            return .B
	case sdl.K_C:            return .C
	case sdl.K_D:            return .D
	case sdl.K_E:            return .E
	case sdl.K_F:            return .F
	case sdl.K_G:            return .G
	case sdl.K_H:            return .H
	case sdl.K_I:            return .I
	case sdl.K_J:            return .J
	case sdl.K_K:            return .K
	case sdl.K_L:            return .L
	case sdl.K_M:            return .M
	case sdl.K_N:            return .N
	case sdl.K_O:            return .O
	case sdl.K_P:            return .P
	case sdl.K_Q:            return .Q
	case sdl.K_R:            return .R
	case sdl.K_S:            return .S
	case sdl.K_T:            return .T
	case sdl.K_U:            return .U
	case sdl.K_V:            return .V
	case sdl.K_W:            return .W
	case sdl.K_X:            return .X
	case sdl.K_Y:            return .Y
	case sdl.K_Z:            return .Z

	case sdl.K_0:            return .NUM_0
	case sdl.K_1:            return .NUM_1
	case sdl.K_2:            return .NUM_2
	case sdl.K_3:            return .NUM_3
	case sdl.K_4:            return .NUM_4
	case sdl.K_5:            return .NUM_5
	case sdl.K_6:            return .NUM_6
	case sdl.K_7:            return .NUM_7
	case sdl.K_8:            return .NUM_8
	case sdl.K_9:            return .NUM_9

	case sdl.K_SPACE:        return .SPACE
	case sdl.K_TAB:          return .TAB
	case sdl.K_RETURN:       return .ENTER
	case sdl.K_BACKSPACE:    return .BACKSPACE
	case sdl.K_INSERT:       return .INSERT
	case sdl.K_DELETE:       return .DELETE
	case sdl.K_ESCAPE:       return .ESCAPE

	case sdl.K_UP:           return .UP
	case sdl.K_DOWN:         return .DOWN
	case sdl.K_LEFT:         return .LEFT
	case sdl.K_RIGHT:        return .RIGHT
	case sdl.K_HOME:         return .HOME
	case sdl.K_END:          return .END
	case sdl.K_PAGEUP:       return .PAGE_UP
	case sdl.K_PAGEDOWN:     return .PAGE_DOWN

	case sdl.K_LSHIFT:       return .LEFT_SHIFT
	case sdl.K_RSHIFT:       return .RIGHT_SHIFT
	case sdl.K_LCTRL:        return .LEFT_CTRL
	case sdl.K_RCTRL:        return .RIGHT_CTRL
	case sdl.K_LALT:         return .LEFT_ALT
	case sdl.K_RALT:         return .RIGHT_ALT
	case sdl.K_LGUI:         return .LEFT_SUPER
	case sdl.K_RGUI:         return .RIGHT_SUPER

	case sdl.K_F1:           return .F1
	case sdl.K_F2:           return .F2
	case sdl.K_F3:           return .F3
	case sdl.K_F4:           return .F4
	case sdl.K_F5:           return .F5
	case sdl.K_F6:           return .F6
	case sdl.K_F7:           return .F7
	case sdl.K_F8:           return .F8
	case sdl.K_F9:           return .F9
	case sdl.K_F10:          return .F10
	case sdl.K_F11:          return .F11
	case sdl.K_F12:          return .F12

	case sdl.K_F13:          return .F13
	case sdl.K_F14:          return .F14
	case sdl.K_F15:          return .F15
	case sdl.K_F16:          return .F16
	case sdl.K_F17:          return .F17
	case sdl.K_F18:          return .F18
	case sdl.K_F19:          return .F19
	case sdl.K_F20:          return .F20
	case sdl.K_F21:          return .F21
	case sdl.K_F22:          return .F22
	case sdl.K_F23:          return .F23
	case sdl.K_F24:          return .F24

	case sdl.K_APOSTROPHE:   return .APOSTROPHE
	case sdl.K_COMMA:        return .COMMA
	case sdl.K_MINUS:        return .MINUS
	case sdl.K_PERIOD:       return .PERIOD
	case sdl.K_SLASH:        return .SLASH
	case sdl.K_SEMICOLON:    return .SEMICOLON
	case sdl.K_EQUALS:       return .EQUALS
	case sdl.K_LEFTBRACKET:  return .LEFT_BRACKET
	case sdl.K_RIGHTBRACKET: return .RIGHT_BRACKET
	case sdl.K_BACKSLASH:    return .BACKSLASH
	case sdl.K_GRAVE:        return .GRAVE

	case sdl.K_KP_0:         return .KP_0
	case sdl.K_KP_1:         return .KP_1
	case sdl.K_KP_2:         return .KP_2
	case sdl.K_KP_3:         return .KP_3
	case sdl.K_KP_4:         return .KP_4
	case sdl.K_KP_5:         return .KP_5
	case sdl.K_KP_6:         return .KP_6
	case sdl.K_KP_7:         return .KP_7
	case sdl.K_KP_8:         return .KP_8
	case sdl.K_KP_9:         return .KP_9

	case sdl.K_KP_PERIOD:    return .KP_PERIOD
	case sdl.K_KP_COMMA:     return .KP_COMMA
	case sdl.K_KP_DIVIDE:    return .KP_DIVIDE
	case sdl.K_KP_MULTIPLY:  return .KP_MULTIPLY
	case sdl.K_KP_MINUS:     return .KP_MINUS
	case sdl.K_KP_PLUS:      return .KP_PLUS
	case sdl.K_KP_ENTER:     return .KP_ENTER
	case sdl.K_KP_EQUALS:    return .KP_EQUALS

	case sdl.K_CAPSLOCK:     return .CAPS_LOCK
	case sdl.K_NUMLOCKCLEAR: return .NUM_LOCK
	case sdl.K_SCROLLLOCK:   return .SCROLL_LOCK
	case sdl.K_PRINTSCREEN:  return .PRINT_SCREEN
	case sdl.K_PAUSE:        return .PAUSE
	case sdl.K_APPLICATION:  return .MENU
	}
	return .UNKNOWN
}


@(private)
mouse_button_mask :: proc(button: int) -> u32 {
	if button < 1 || button > 32 {
		fmt.eprintfln("gdl mouse query: invalid button %d; expected 1..32 (left=1, right=2, middle=3).", button)
		return 0
	}

	native_button := button
	switch button {
	case 2:
		native_button = 3
	case 3:
		native_button = 2
	}
	return u32(1) << uint(native_button - 1)
}


// Event processing ==============================================================================

@(private)
input_handle_event :: proc(event: ^sdl.Event) {
	#partial switch event.type {
	case .KEY_DOWN:
		key := keycode_from_sdl(event.key.key)
		if key != .UNKNOWN {
			Input.key_down[key] = true

			if event.key.repeat {
				Input.key_repeated[key] = true
			} else {
				Input.key_pressed[key] = true
			}
		}

	case .KEY_UP:
		key := keycode_from_sdl(event.key.key)
		if key != .UNKNOWN {
			Input.key_down[key] = false
			Input.key_released[key] = true
		}

	case .WINDOW_FOCUS_LOST, .KEYMAP_CHANGED:
		// Cancel holds without erasing transitions already collected in this interval.
		Input.key_down = {}

	case .MOUSE_BUTTON_DOWN, .MOUSE_BUTTON_UP:
		// Native events carry u8 button numbers; only 1..32 fit the state masks.
		if event.button.button >= 1 && event.button.button <= 32 {
			mask := u32(1) << (event.button.button - 1)
			if event.type == .MOUSE_BUTTON_DOWN {
				Input.mouse_pressed |= mask
			} else {
				Input.mouse_released |= mask
			}
		}

	case .MOUSE_WHEEL:
		Input.mouse_wheel += {event.wheel.x, event.wheel.y}

	case .TEXT_INPUT:
		if sdl.TextInputActive(SDL_Window) {
			_, allocation_error := append(&Input.text_buffer, string(event.text.text))
			if allocation_error != nil {
				fmt.eprintfln("gdl.update: could not store committed text input (%v).", allocation_error)
				os.exit(1)
			}
		}
	}
}


// Keyboard queries ==============================================================================

//# key_down(key: Keycode) -> bool  
// True while key is held, as of the last update.
// Focus loss and keyboard layout changes clear held keys.
key_down :: proc(key: Keycode) -> bool {
	return Input.key_down[key]
}


//# key_pressed(key: Keycode) -> bool  
// True if key was pressed during the last update. Automatic key repeats use key_repeated instead.
// The result lasts until the next update; checking does not clear it.
key_pressed :: proc(key: Keycode) -> bool {
	return Input.key_pressed[key]
}


//# key_released(key: Keycode) -> bool  
// True if key was released during the last update.
// The result lasts until the next update; checking does not clear it.
key_released :: proc(key: Keycode) -> bool {
	return Input.key_released[key]
}


//# key_repeated(key: Keycode) -> bool  
// True if key repeated while held during the last update, excluding the initial press.
// The result lasts until the next update; checking does not clear it.
key_repeated :: proc(key: Keycode) -> bool {
	return Input.key_repeated[key]
}


// Mouse queries =================================================================================

//# mouse_down(button: int) -> bool  
// True while button is held. Direct SDL event polling can change this between updates.
// Buttons: 1 left, 2 right, 3 middle; 4 through 32 keep their SDL button numbers.
// Invalid button numbers print an error and return false.
mouse_down :: proc(button: int) -> bool {
	return transmute(u32)sdl.GetMouseState(nil, nil) & mouse_button_mask(button) != 0
}


//# mouse_pressed(button: int) -> bool  
// True if button was pressed during the last update. Checking does not clear the result.
// Buttons: 1 left, 2 right, 3 middle; 4 through 32 keep their SDL button numbers.
// Invalid button numbers print an error and return false.
mouse_pressed :: proc(button: int) -> bool {
	return Input.mouse_pressed & mouse_button_mask(button) != 0
}


//# mouse_released(button: int) -> bool  
// True if button was released during the last update. Checking does not clear the result.
// Buttons: 1 left, 2 right, 3 middle; 4 through 32 keep their SDL button numbers.
// Invalid button numbers print an error and return false.
mouse_released :: proc(button: int) -> bool {
	return Input.mouse_released & mouse_button_mask(button) != 0
}


//# mouse_position() -> [2]f32  
// Return the mouse position relative to the window as {x, y}.
// Use window_to_local to convert it into the current local drawing coordinates.
mouse_position :: proc() -> [2]f32 {
	position: [2]f32
	_ = sdl.GetMouseState(&position.x, &position.y)
	return position
}


//# mouse_wheel_delta() -> [2]f32  
// Return the scroll movement collected during the last update as {horizontal, vertical}.
// Values can be fractional; checking does not clear them.
mouse_wheel_delta :: proc() -> [2]f32 {
	return Input.mouse_wheel
}


// Text input ====================================================================================

//# start_text_input() -> bool  
// Start collecting entered text as UTF-8 for text_input.
// Return true on success. Failure prints the reason, also available through get_error.
start_text_input :: proc() -> bool {
	if !sdl.StartTextInput(SDL_Window) {
		fmt.eprintln("gdl.start_text_input: could not enable text input:", sdl.GetError())
		return false
	}
	return true
}


//# stop_text_input()  
// Stop collecting new text. Text already collected remains available until the next update.
stop_text_input :: proc() {
	_ = sdl.StopTextInput(SDL_Window)
}


//# text_input() -> string  
// Return the UTF-8 text entered during the last update, or an empty string if none was entered.
// Reading does not clear it.
// The string is valid until the next update or shutdown; copy it to keep it longer.
text_input :: proc() -> string {
	return string(Input.text_buffer[:])
}

