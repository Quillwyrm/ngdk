# window

Window properties, state, transitions, window control, and system cursors.

All procedures on this page belong to the `ngdk` package (imported as `gd` in signatures).

## Procedures

**Window Properties**
* [`window_size`](#window_size)
* [`window_position`](#window_position)

**Window State**
* [`window_is_focused`](#window_is_focused)
* [`window_is_minimized`](#window_is_minimized)
* [`window_is_maximized`](#window_is_maximized)
* [`window_is_fullscreen`](#window_is_fullscreen)
* [`window_is_resizable`](#window_is_resizable)
* [`window_is_bordered`](#window_is_bordered)
* [`window_is_visible`](#window_is_visible)

**Window Transitions**
* [`window_moved`](#window_moved)
* [`window_resized`](#window_resized)
* [`window_focus_gained`](#window_focus_gained)
* [`window_focus_lost`](#window_focus_lost)
* [`window_minimized`](#window_minimized)
* [`window_maximized`](#window_maximized)
* [`window_restored`](#window_restored)

**Window Control**
* [`set_window_size`](#set_window_size)
* [`set_window_position`](#set_window_position)
* [`set_window_title`](#set_window_title)
* [`set_window_icon`](#set_window_icon)
* [`set_window_fullscreen`](#set_window_fullscreen)
* [`set_window_bordered`](#set_window_bordered)
* [`set_window_resizable`](#set_window_resizable)
* [`maximize_window`](#maximize_window)
* [`minimize_window`](#minimize_window)
* [`restore_window`](#restore_window)
* [`show_window`](#show_window)
* [`hide_window`](#hide_window)

**Cursor Control**
* [`set_cursor`](#set_cursor)
* [`show_cursor`](#show_cursor)
* [`hide_cursor`](#hide_cursor)
* [`cursor_is_visible`](#cursor_is_visible)

## Window Properties

Sizes are client-area sizes in window coordinates; desktop positions are distinct from drawing coordinates.

### window_size

```odin
gd.window_size() -> [2]int
```

Returns the client-area size as `{width, height}` in window coordinates.

---

### window_position

```odin
gd.window_position() -> [2]int
```

Returns the window's desktop position as `{x, y}`.

## Window State

These queries report current native window properties, rather than events from the last update.

### window_is_focused

```odin
gd.window_is_focused() -> bool
```

Returns `true` if the window has keyboard focus.

---

### window_is_minimized

```odin
gd.window_is_minimized() -> bool
```

Returns `true` if the window is minimized.

---

### window_is_maximized

```odin
gd.window_is_maximized() -> bool
```

Returns `true` if the window is maximized.

---

### window_is_fullscreen

```odin
gd.window_is_fullscreen() -> bool
```

Returns `true` if the window is fullscreen.

---

### window_is_resizable

```odin
gd.window_is_resizable() -> bool
```

Returns `true` if the user can resize the window.

---

### window_is_bordered

```odin
gd.window_is_bordered() -> bool
```

Returns `true` if the window border and title bar are enabled.

---

### window_is_visible

```odin
gd.window_is_visible() -> bool
```

Returns `true` if the window is not hidden.

## Window Transitions

These flags are cleared at the start of `update` and set when the corresponding event is received for the NGDK window. Multiple transitions may be reported during one update.

### window_moved

```odin
gd.window_moved() -> bool
```

Returns `true` if the window moved during the last update.

---

### window_resized

```odin
gd.window_resized() -> bool
```

Returns `true` if the window was resized during the last update.

---

### window_focus_gained

```odin
gd.window_focus_gained() -> bool
```

Returns `true` if the window gained keyboard focus during the last update.

---

### window_focus_lost

```odin
gd.window_focus_lost() -> bool
```

Returns `true` if the window lost keyboard focus during the last update.

---

### window_minimized

```odin
gd.window_minimized() -> bool
```

Returns `true` if the window became minimized during the last update.

---

### window_maximized

```odin
gd.window_maximized() -> bool
```

Returns `true` if the window became maximized during the last update.

---

### window_restored

```odin
gd.window_restored() -> bool
```

Returns `true` if the window was restored during the last update.

## Window Control

Window changes are requests to the underlying window system. Query window state or observe transition events to determine the resulting state.

### set_window_size

```odin
gd.set_window_size(size: [2]int)
```

Requests a client-area size of `{width, height}` in window coordinates. Reports a diagnostic on native failure.

---

### set_window_position

```odin
gd.set_window_position(pos: [2]int)
```

Requests a desktop position of `{x, y}`. Reports a diagnostic on native failure.

---

### set_window_title

```odin
gd.set_window_title(title: string)
```

Sets the window title from UTF-8 text.

---

### set_window_icon

```odin
gd.set_window_icon(path: string)
```

Loads an image file and applies it as the window icon. Reports a diagnostic if loading or applying the icon fails. The temporary image resource is released by NGDK.

---

### set_window_fullscreen

```odin
gd.set_window_fullscreen(enabled: bool)
```

Requests a switch between fullscreen and windowed mode. Reports a diagnostic on native failure.

---

### set_window_bordered

```odin
gd.set_window_bordered(enabled: bool)
```

Enables or disables the window border and title bar.

---

### set_window_resizable

```odin
gd.set_window_resizable(enabled: bool)
```

Allows or prevents resizing by the user.

---

### maximize_window

```odin
gd.maximize_window()
```

Requests that the window be maximized. The window must be resizable. Reports a diagnostic on native failure.

---

### minimize_window

```odin
gd.minimize_window()
```

Requests that the window be minimized. Reports a diagnostic on native failure.

---

### restore_window

```odin
gd.restore_window()
```

Requests that the window be restored from a minimized or maximized state. Reports a diagnostic on native failure.

---

### show_window

```odin
gd.show_window()
```

Shows the window.

---

### hide_window

```odin
gd.hide_window()
```

Hides the window.

## Cursor Control

System cursor shapes are SDL values. Cursor resources created by NGDK are released at shutdown.

### set_cursor

```odin
gd.set_cursor(shape: sdl.SystemCursor)
```

Selects an SDL system cursor shape, creating the cursor on first use. Reports a diagnostic if creation fails. Use a valid `sdl.SystemCursor` value.

---

### show_cursor

```odin
gd.show_cursor()
```

Shows the mouse cursor.

---

### hide_cursor

```odin
gd.hide_cursor()
```

Hides the mouse cursor.

---

### cursor_is_visible

```odin
gd.cursor_is_visible() -> bool
```

Returns `true` if the mouse cursor is set to be shown.
