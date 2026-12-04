# window

Window properties, state, transitions, window control, and system cursors.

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
window_size() -> [2]int
```

Returns the client-area size as `{width, height}` in window coordinates.

### window_position

```odin
window_position() -> [2]int
```

Returns the window's desktop position as `{x, y}`.

## Window State

These queries report current native window properties, rather than events from the last update.

### window_is_focused

```odin
window_is_focused() -> bool
```

Returns `true` if the window has keyboard focus.

### window_is_minimized

```odin
window_is_minimized() -> bool
```

Returns `true` if the window is minimized.

### window_is_maximized

```odin
window_is_maximized() -> bool
```

Returns `true` if the window is maximized.

### window_is_fullscreen

```odin
window_is_fullscreen() -> bool
```

Returns `true` if the window is fullscreen.

### window_is_resizable

```odin
window_is_resizable() -> bool
```

Returns `true` if the user can resize the window.

### window_is_bordered

```odin
window_is_bordered() -> bool
```

Returns `true` if the window border and title bar are enabled.

### window_is_visible

```odin
window_is_visible() -> bool
```

Returns `true` if the window is not hidden.

## Window Transitions

These queries report events from the last update. Flags remain true until the next update; multiple transitions may be reported together.

### window_moved

```odin
window_moved() -> bool
```

Returns `true` if the window moved during the last update.

### window_resized

```odin
window_resized() -> bool
```

Returns `true` if the window was resized during the last update.

### window_focus_gained

```odin
window_focus_gained() -> bool
```

Returns `true` if the window gained keyboard focus during the last update.

### window_focus_lost

```odin
window_focus_lost() -> bool
```

Returns `true` if the window lost keyboard focus during the last update.

### window_minimized

```odin
window_minimized() -> bool
```

Returns `true` if the window became minimized during the last update.

### window_maximized

```odin
window_maximized() -> bool
```

Returns `true` if the window became maximized during the last update.

### window_restored

```odin
window_restored() -> bool
```

Returns `true` if the window was restored during the last update.

## Window Control

Window changes are requests to the underlying window system. Query window state or observe transition events to determine the result. Failed requests report a diagnostic.

### set_window_size

```odin
set_window_size(size: [2]int)
```

Requests a client-area size of `{width, height}` in window coordinates.

### set_window_position

```odin
set_window_position(pos: [2]int)
```

Requests a desktop position of `{x, y}`.

### set_window_title

```odin
set_window_title(title: string)
```

Sets the window title from UTF-8 text.

### set_window_icon

```odin
set_window_icon(path: string)
```

Loads an image file and uses it as the window icon.

### set_window_fullscreen

```odin
set_window_fullscreen(enabled: bool)
```

Requests a switch between fullscreen and windowed mode.

### set_window_bordered

```odin
set_window_bordered(enabled: bool)
```

Enables or disables the window border and title bar.

### set_window_resizable

```odin
set_window_resizable(enabled: bool)
```

Allows or prevents resizing by the user.

### maximize_window

```odin
maximize_window()
```

Requests that the window be maximized. The window must be resizable.

### minimize_window

```odin
minimize_window()
```

Requests that the window be minimized.

### restore_window

```odin
restore_window()
```

Requests that the window be restored from a minimized or maximized state.

### show_window

```odin
show_window()
```

Shows the window.

### hide_window

```odin
hide_window()
```

Hides the window.

## Cursor Control

### set_cursor

```odin
set_cursor(shape: sdl.SystemCursor)
```

Selects a system cursor shape.

| Shape | Appearance |
|---|---|
| `.DEFAULT` | Default pointer, usually an arrow. |
| `.TEXT` | Text-selection cursor. |
| `.POINTER` | Link pointer, usually a hand. |
| `.CROSSHAIR` | Crosshair. |
| `.WAIT` | Waiting or busy cursor. |
| `.PROGRESS` | Busy but still interactive. |
| `.NOT_ALLOWED` | Action not permitted. |
| `.MOVE` | Move in any direction. |
| `.NS_RESIZE`, `.EW_RESIZE` | Vertical or horizontal resize. |
| `.NWSE_RESIZE`, `.NESW_RESIZE` | Diagonal resize. |
| `.N_RESIZE`, `.NE_RESIZE`, `.E_RESIZE`, `.SE_RESIZE`, `.S_RESIZE`, `.SW_RESIZE`, `.W_RESIZE`, `.NW_RESIZE` | Resize from a specific edge or corner. |

### show_cursor

```odin
show_cursor()
```

Shows the mouse cursor.

### hide_cursor

```odin
hide_cursor()
```

Hides the mouse cursor.

### cursor_is_visible

```odin
cursor_is_visible() -> bool
```

Returns `true` if the mouse cursor is set to be shown.
