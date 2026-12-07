# input

Keyboard, mouse, mouse wheel, and committed UTF-8 text input.

## Type Index

* [`Keycode`](#keycode)

## Procedures

**Keyboard**

* [`key_down`](#key_down)
* [`key_pressed`](#key_pressed)
* [`key_released`](#key_released)
* [`key_repeated`](#key_repeated)

**Mouse**

* [`mouse_down`](#mouse_down)
* [`mouse_pressed`](#mouse_pressed)
* [`mouse_released`](#mouse_released)
* [`mouse_position`](#mouse_position)
* [`mouse_wheel_delta`](#mouse_wheel_delta)

**Text Input**

* [`start_text_input`](#start_text_input)
* [`stop_text_input`](#stop_text_input)
* [`text_input`](#text_input)

## Types

### Keycode

Logical identifiers used by the keyboard queries. Unmapped keys are ignored.

```odin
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
```

## Keyboard

Keys are logical [`Keycode`](#keycode) values rather than physical scancodes. Press, release and repeat queries are independent flags collected during `update`; more than one may be true for the same key in a frame. Losing focus or changing the keyboard layout clears held-key state without synthesizing releases.

Each keyboard query accepts any number of keys and returns true when at least one matches. Passing no keys returns false. Queries do not consume their state.

```odin
if gd.key_down(.LEFT, .A) { position.x -= step }
if gd.key_down(.LEFT_CTRL, .RIGHT_CTRL) && gd.key_pressed(.S) {
	// Save.
}
```

### key_down

```odin
key_down(keys: ..Keycode) -> bool
```

Returns whether any supplied key is held as of the last update.

### key_pressed

```odin
key_pressed(keys: ..Keycode) -> bool
```

Returns whether any supplied key was pressed during the last update, excluding automatic repeats.

### key_released

```odin
key_released(keys: ..Keycode) -> bool
```

Returns whether any supplied key was released during the last update.

### key_repeated

```odin
key_repeated(keys: ..Keycode) -> bool
```

Returns whether any supplied key received an automatic repeat during the last update. Does not include the initial press.

## Mouse

Mouse buttons are numbered 1 (left), 2 (right), 3 (middle), with support for button numbers through 32. Invalid numbers report a diagnostic and return `false`. Press and release flags and wheel movement are reset by each `update`.

### mouse_down

```odin
mouse_down(button: int) -> bool
```

Returns whether the mouse button is currently held.

### mouse_pressed

```odin
mouse_pressed(button: int) -> bool
```

Returns whether the mouse button was pressed during the last update.

### mouse_released

```odin
mouse_released(button: int) -> bool
```

Returns whether the mouse button was released during the last update.

### mouse_position

```odin
mouse_position() -> [2]f32
```

Returns the mouse position as `{x, y}` relative to the window, in the same units as [`window_size`](window.md#window_size). These are DPI-independent units by default, or physical pixels when automatic DPI handling is disabled. Use [`window_to_local`](graphics.md#window_to_local) to convert it to the current local drawing coordinates.

### mouse_wheel_delta

```odin
mouse_wheel_delta() -> [2]f32
```

Returns the accumulated scroll movement during the last update as `{horizontal, vertical}`. Returns `{0, 0}` when no movement was received.

## Text Input

Text input is separate from key state. It collects committed UTF-8 text, not key names or in-progress composition.

### start_text_input

```odin
start_text_input()
```

Enables collection of committed UTF-8 text for [`text_input`](#text_input). Failure reports a diagnostic.

### stop_text_input

```odin
stop_text_input()
```

Stops collecting text input. Does not clear text already collected during the current update interval.

### text_input

```odin
text_input() -> string
```

Returns the UTF-8 text collected during the last update, or an empty string if none was received.

#### Lifetime

The string is borrowed until the next update or shutdown. Copy it to retain the text.
