# gamepad

Controller discovery, button input, analog sticks and triggers, and rumble.

## Type Index

* [`GamepadButton`](#gamepadbutton)
* [`GamepadButtonLabel`](#gamepadbuttonlabel)
* [`GamepadType`](#gamepadtype)
* [`GamepadSide`](#gamepadside)

## Procedures

**Connections**

* [`pad_count`](#pad_count)
* [`pad_is_connected`](#pad_is_connected)
* [`pad_name`](#pad_name)
* [`pad_type`](#pad_type)
* [`pad_button_label`](#pad_button_label)
* [`pad_handle`](#pad_handle)

**Buttons**

* [`pad_down`](#pad_down)
* [`pad_pressed`](#pad_pressed)
* [`pad_released`](#pad_released)

**Analog Input**

* [`set_pad_deadzone`](#set_pad_deadzone)
* [`pad_stick`](#pad_stick)
* [`pad_trigger`](#pad_trigger)
* [`pad_trigger_down`](#pad_trigger_down)
* [`pad_trigger_pressed`](#pad_trigger_pressed)
* [`pad_trigger_released`](#pad_trigger_released)

**Rumble**

* [`pad_start_rumble`](#pad_start_rumble)
* [`pad_stop_rumble`](#pad_stop_rumble)

## Slots

```odin
MAX_GAMEPADS :: 8
```

Connected controllers occupy slots `0..<MAX_GAMEPADS`. A new controller takes the first empty slot. Disconnecting one leaves the other slots in place; reconnecting can assign a different slot. Slots identify controllers, leaving player assignment to the application.

Every `pad` argument defaults to zero, even when that slot is empty. Empty slots return inactive input, an empty name, unknown metadata and a nil native handle. Slot indices outside the supported range are programming errors.

Controllers are discovered during `init`; `update` handles later connections and disconnections. Failure to initialize gamepad support reports a diagnostic and lets the application continue. Controllers beyond capacity remain unopened; freeing a slot does not automatically discover those already ignored.

## Types

### GamepadButton

```odin
GamepadButton :: sdl.GamepadButton
```

Native positional button identifiers. `SOUTH`, `EAST`, `WEST` and `NORTH` describe face-button positions rather than printed labels. Use [`pad_button_label`](#pad_button_label) for the controller-specific label.

| Group | Values |
|---|---|
| Face | `SOUTH`, `EAST`, `WEST`, `NORTH` |
| D-pad | `DPAD_UP`, `DPAD_DOWN`, `DPAD_LEFT`, `DPAD_RIGHT` |
| Menu | `BACK`, `GUIDE`, `START` |
| Stick clicks | `LEFT_STICK`, `RIGHT_STICK` |
| Shoulders | `LEFT_SHOULDER`, `RIGHT_SHOULDER` |
| Paddles | `LEFT_PADDLE1`, `LEFT_PADDLE2`, `RIGHT_PADDLE1`, `RIGHT_PADDLE2` |
| Additional | `TOUCHPAD`, `MISC1` through `MISC6` |

The native `INVALID` sentinel is also available, but does not represent an input button. Buttons absent from a controller return inactive input.

### GamepadButtonLabel

```odin
GamepadButtonLabel :: sdl.GamepadButtonLabel
```

Native face-button labels: `A`, `B`, `X`, `Y`, `CROSS`, `CIRCLE`, `SQUARE` and `TRIANGLE`. `UNKNOWN` means no label is available.

### GamepadType

```odin
GamepadType :: sdl.GamepadType
```

Native controller types: `UNKNOWN`, `STANDARD`, `XBOX360`, `XBOXONE`, `PS3`, `PS4`, `PS5`, `NINTENDO_SWITCH_PRO`, `NINTENDO_SWITCH_JOYCON_LEFT`, `NINTENDO_SWITCH_JOYCON_RIGHT` and `NINTENDO_SWITCH_JOYCON_PAIR`.

### GamepadSide

```odin
GamepadSide :: enum {
	LEFT,
	RIGHT,
}
```

Selects the left or right stick or trigger.

## Connections

### pad_count

```odin
pad_count() -> int
```

Returns the number of occupied slots. This is not an iteration bound because slots can have gaps. To visit every connected controller:

```odin
for pad in 0..<gd.MAX_GAMEPADS {
	if gd.pad_is_connected(pad) {
		// Use this controller.
	}
}
```

### pad_is_connected

```odin
pad_is_connected(pad: int = 0) -> bool
```

Returns whether the slot has a controller. Connections are available after initialization and refreshed by each update.

### pad_name

```odin
pad_name(pad: int = 0) -> string
```

Returns the controller's name, or an empty string for an empty slot. The string borrows native storage; copy it to retain it independently.

### pad_type

```odin
pad_type(pad: int = 0) -> GamepadType
```

Returns the controller type, or `UNKNOWN` for an empty slot.

### pad_button_label

```odin
pad_button_label(button: GamepadButton, pad: int = 0) -> GamepadButtonLabel
```

Returns the controller-specific label for a positional button, or `UNKNOWN` if unavailable.

### pad_handle

```odin
pad_handle(pad: int = 0) -> ^sdl.Gamepad
```

Borrows the native gamepad handle for direct SDL calls, or returns nil for an empty slot. Do not close the borrowed handle. It becomes invalid on removal or shutdown; removal is processed before the application's native event callback.

## Buttons

Each query accepts any number of buttons and returns true when at least one matches. Passing no buttons returns false. Supply a nondefault slot with a named `pad` argument:

```odin
jump_pressed := gd.pad_pressed(.SOUTH)
menu_pressed := gd.pad_pressed(.START, .BACK)
second_player_jump := gd.pad_pressed(.SOUTH, pad = 1)
```

Queries do not consume input. Press and release flags are independent: a press and release collected in one update can both be true while the button is no longer held. Removing a controller clears its input without synthesizing releases.

### pad_down

```odin
pad_down(buttons: ..GamepadButton, pad: int = 0) -> bool
```

Returns whether any supplied button is currently held.

### pad_pressed

```odin
pad_pressed(buttons: ..GamepadButton, pad: int = 0) -> bool
```

Returns whether any supplied button was pressed during the last update.

### pad_released

```odin
pad_released(buttons: ..GamepadButton, pad: int = 0) -> bool
```

Returns whether any supplied button was released during the last update.

## Analog Input

Sticks return `{x, y}` with positive Y pointing downward. The shared radial deadzone suppresses small movements near the center and rescales the remaining movement smoothly to full strength. Vector length is always at most one, including when the deadzone is zero. It does not affect triggers.

Triggers return pressure from zero to one. Threshold queries compare consecutive update samples. A controller connected with a held trigger starts with that pressure without reporting a new press. A squeeze and release entirely between samples can be missed.

Call input queries after `update` for the completed frame. Inside a native event callback, button flags reflect events processed so far; the new trigger samples are collected after polling.

### set_pad_deadzone

```odin
set_pad_deadzone(deadzone: f32)
```

Sets the radial deadzone for both sticks on every controller, initially `0.2`. The setting takes effect on the next stick query. Zero disables the ignored center region while keeping the unit-length limit.

The value must be at least zero and less than one. Invalid values are programming errors.

### pad_stick

```odin
pad_stick(side: GamepadSide, pad: int = 0) -> [2]f32
```

Returns stick movement after deadzone processing, or `{0, 0}` for an empty slot. Use the native handle for unprocessed SDL axis values.

### pad_trigger

```odin
pad_trigger(side: GamepadSide, pad: int = 0) -> f32
```

Returns the sampled trigger pressure from zero to one, or zero for an empty slot.

### pad_trigger_down

```odin
pad_trigger_down(side: GamepadSide, threshold: f32 = 0.5, pad: int = 0) -> bool
```

Returns whether trigger pressure meets the threshold. Thresholds for all three predicates must be greater than zero and at most one; invalid values are programming errors.

### pad_trigger_pressed

```odin
pad_trigger_pressed(side: GamepadSide, threshold: f32 = 0.5, pad: int = 0) -> bool
```

Returns whether pressure crossed from below the threshold to meeting it during the last update.

### pad_trigger_released

```odin
pad_trigger_released(side: GamepadSide, threshold: f32 = 0.5, pad: int = 0) -> bool
```

Returns whether pressure crossed from meeting the threshold to below it during the last update.

## Rumble

### pad_start_rumble

```odin
pad_start_rumble(low: f32, high: f32, duration: f32, pad: int = 0)
```

Starts low- and high-frequency rumble, replacing the current effect. Strengths must be from zero to one and duration must be nonnegative seconds. Duration rounds to the nearest millisecond and must fit SDL's unsigned 32-bit millisecond count. Invalid inputs are programming errors.

A duration rounding to zero milliseconds stops rumble, including a tiny positive duration. Empty slots and controllers without standard rumble support do nothing. Failure to submit a supported effect reports a diagnostic.

### pad_stop_rumble

```odin
pad_stop_rumble(pad: int = 0)
```

Stops the controller's current rumble effect. Empty slots and controllers without standard rumble support do nothing.
