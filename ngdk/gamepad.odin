package ngdk

import "core:math"
import sdl "vendor:sdl3"


// Gamepad identifiers ---------------------------------------------------------------------------

MAX_GAMEPADS :: 8

GamepadButton      :: sdl.GamepadButton
GamepadButtonLabel :: sdl.GamepadButtonLabel
GamepadType        :: sdl.GamepadType

GamepadSide :: enum {
	LEFT,
	RIGHT,
}


// Slot ownership --------------------------------------------------------------------------------

// Resolve event IDs through SDL, then find the slot that owns the opened handle.
@(private)
find_gamepad_slot :: proc(id: sdl.JoystickID) -> Maybe(int) {
	handle := sdl.GetGamepadFromID(id)
	if handle == nil {
		return nil
	}

	for gamepad, slot in Input.gamepads {
		if gamepad.handle == handle {
			return slot
		}
	}
	return nil
}

// Acquire one device in the first empty slot, ignoring duplicate added events.
@(private)
open_gamepad :: proc(id: sdl.JoystickID) {
	_, already_open := find_gamepad_slot(id).(int)
	if already_open {
		return
	}

	for &gamepad in Input.gamepads {
		if gamepad.handle != nil {
			continue
		}

		handle := sdl.OpenGamepad(id)
		if handle == nil {
			report_error("could not open gamepad device %d: %s", id, sdl.GetError())
			return
		}

		// Seed both samples so a trigger held during connection is not a new press.
		gamepad.triggers[.LEFT]  = f32(sdl.GetGamepadAxis(handle, .LEFT_TRIGGER)) / 32767
		gamepad.triggers[.RIGHT] = f32(sdl.GetGamepadAxis(handle, .RIGHT_TRIGGER)) / 32767
		gamepad.previous_triggers = gamepad.triggers
		gamepad.handle = handle
		return
	}
}


// Connections -----------------------------------------------------------------------------------

// Return the number of occupied gamepad slots.
pad_count :: proc() -> int {
	count := 0
	for gamepad in Input.gamepads {
		if gamepad.handle != nil {
			count += 1
		}
	}
	return count
}

// True if the slot has a controller, as of the last update.
pad_is_connected :: proc(pad: int = 0) -> bool {
	return Input.gamepads[pad].handle != nil
}

// Return the controller's name, or an empty string for an empty slot.
// The name borrows native storage; copy it to retain it independently.
pad_name :: proc(pad: int = 0) -> string {
	handle := Input.gamepads[pad].handle
	if handle == nil {
		return ""
	}
	return string(sdl.GetGamepadName(handle))
}

// Return the controller type, or UNKNOWN for an empty slot.
pad_type :: proc(pad: int = 0) -> GamepadType {
	handle := Input.gamepads[pad].handle
	if handle == nil {
		return .UNKNOWN
	}
	return sdl.GetGamepadType(handle)
}

// Return the controller-specific label for a positional button, or UNKNOWN if unavailable.
pad_button_label :: proc(button: GamepadButton, pad: int = 0) -> GamepadButtonLabel {
	handle := Input.gamepads[pad].handle
	if handle == nil {
		return .UNKNOWN
	}
	return sdl.GetGamepadButtonLabel(handle, button)
}

// Borrow the native gamepad handle for SDL calls, or nil for an empty slot.
// Do not close it; removal or shutdown releases the library's reference.
pad_handle :: proc(pad: int = 0) -> ^sdl.Gamepad {
	return Input.gamepads[pad].handle
}


// Buttons ---------------------------------------------------------------------------------------

// True while any supplied button is held.
pad_down :: proc(buttons: ..GamepadButton, pad: int = 0) -> bool {
	handle := Input.gamepads[pad].handle
	if handle == nil {
		return false
	}

	for button in buttons {
		if sdl.GetGamepadButton(handle, button) {
			return true
		}
	}
	return false
}

// True if any supplied button was pressed during the last update.
pad_pressed :: proc(buttons: ..GamepadButton, pad: int = 0) -> bool {
	for button in buttons {
		if button in Input.gamepads[pad].pressed {
			return true
		}
	}
	return false
}

// True if any supplied button was released during the last update.
pad_released :: proc(buttons: ..GamepadButton, pad: int = 0) -> bool {
	for button in buttons {
		if button in Input.gamepads[pad].released {
			return true
		}
	}
	return false
}


// Analog input ----------------------------------------------------------------------------------

// Set the ignored center region for both sticks on every controller, initially 0.2.
// Values must be at least 0 and less than 1. Triggers are unaffected.
set_pad_deadzone :: proc(deadzone: f32) {
	ensure(deadzone >= 0 && deadzone < 1, "ngdk.set_pad_deadzone: deadzone must be at least 0 and less than 1.")
	Input.pad_deadzone = deadzone
}

// Return stick movement after the radial deadzone, with length at most one. Positive Y points down.
pad_stick :: proc(side: GamepadSide, pad: int = 0) -> [2]f32 {
	handle := Input.gamepads[pad].handle
	if handle == nil {
		return {}
	}

	x_axis: sdl.GamepadAxis = .LEFTX
	y_axis: sdl.GamepadAxis = .LEFTY
	if side == .RIGHT {
		x_axis = .RIGHTX
		y_axis = .RIGHTY
	}

	stick := [2]f32{f32(sdl.GetGamepadAxis(handle, x_axis)), f32(sdl.GetGamepadAxis(handle, y_axis))}
	for &value in stick {
		value /= 32768 if value < 0 else 32767
	}

	// Keep the original magnitude for direction; limit only the output strength.
	magnitude := math.sqrt(stick.x * stick.x + stick.y * stick.y)
	if magnitude <= Input.pad_deadzone {
		return {}
	}

	strength := (min(magnitude, 1) - Input.pad_deadzone) / (1 - Input.pad_deadzone)
	return stick * (strength / magnitude)
}

// Return the trigger's sampled pressure from 0 to 1.
pad_trigger :: proc(side: GamepadSide, pad: int = 0) -> f32 {
	return Input.gamepads[pad].triggers[side]
}

// True while trigger pressure meets the threshold.
pad_trigger_down :: proc(side: GamepadSide, threshold: f32 = 0.5, pad: int = 0) -> bool {
	ensure(threshold > 0 && threshold <= 1, "ngdk.pad_trigger_down: threshold must be greater than 0 and at most 1.")
	return Input.gamepads[pad].triggers[side] >= threshold
}

// True if the trigger crossed up to threshold during the last update.
pad_trigger_pressed :: proc(side: GamepadSide, threshold: f32 = 0.5, pad: int = 0) -> bool {
	ensure(threshold > 0 && threshold <= 1, "ngdk.pad_trigger_pressed: threshold must be greater than 0 and at most 1.")
	return Input.gamepads[pad].previous_triggers[side] < threshold && Input.gamepads[pad].triggers[side] >= threshold
}

// True if the trigger crossed below threshold during the last update.
pad_trigger_released :: proc(side: GamepadSide, threshold: f32 = 0.5, pad: int = 0) -> bool {
	ensure(threshold > 0 && threshold <= 1, "ngdk.pad_trigger_released: threshold must be greater than 0 and at most 1.")
	return Input.gamepads[pad].previous_triggers[side] >= threshold && Input.gamepads[pad].triggers[side] < threshold
}


// Rumble ----------------------------------------------------------------------------------------

// Rumble at low/high strengths from 0 to 1 for duration seconds, replacing any current effect.
// A duration rounding to zero milliseconds stops rumble. Unsupported controllers do nothing.
pad_start_rumble :: proc(low: f32, high: f32, duration: f32, pad: int = 0) {
	ensure(low >= 0 && low <= 1, "ngdk.pad_start_rumble: low-frequency strength must be between 0 and 1.")
	ensure(high >= 0 && high <= 1, "ngdk.pad_start_rumble: high-frequency strength must be between 0 and 1.")
	ensure(duration >= 0, "ngdk.pad_start_rumble: duration must be nonnegative seconds.")

	duration_ms := math.round(f64(duration) * 1000)
	ensure(duration_ms <= f64(max(u32)), "ngdk.pad_start_rumble: duration in seconds exceeds the supported range.")

	handle := Input.gamepads[pad].handle
	if handle == nil {
		return
	}

	properties := sdl.GetGamepadProperties(handle)
	if properties == 0 {
		report_error("could not read rumble support for gamepad slot %d: %s", pad, sdl.GetError())
		return
	}
	if !sdl.GetBooleanProperty(properties, sdl.PROP_GAMEPAD_CAP_RUMBLE_BOOLEAN, false) {
		return
	}

	// Zero milliseconds must stop, rather than start an effect with no native expiration.
	low_strength, high_strength: u16
	if duration_ms != 0 {
		low_strength  = u16(math.round(low * 65535))
		high_strength = u16(math.round(high * 65535))
	}
	if !sdl.RumbleGamepad(handle, low_strength, high_strength, u32(duration_ms)) {
		report_error("could not set rumble for gamepad slot %d: %s", pad, sdl.GetError())
	}
}

// Stop the controller's current rumble effect.
pad_stop_rumble :: proc(pad: int = 0) {
	pad_start_rumble(0, 0, 0, pad)
}
