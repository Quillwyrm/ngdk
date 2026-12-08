# window

Window dimensions, DPI handling, state, transitions, window control, and system cursors.

## Procedures

**Window Properties**

* [`window_size`](#window_size)
* [`window_pixel_size`](#window_pixel_size)
* [`window_dpi_scale`](#window_dpi_scale)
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

* [`set_auto_dpi`](#set_auto_dpi)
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

Window sizes and mouse positions use DPI-independent units by default. At 200% scaling, a width of 100 units occupies 200 pixels before application transforms. [`set_auto_dpi(false)`](#set_auto_dpi) selects physical-pixel window units.

Sizes describe the client area. Desktop positions use native OS coordinates.

### window_size

```odin
window_size() -> [2]f32
```

Returns the actual client-area size as `{width, height}` in public window units. Fractional dimensions are preserved.

### window_pixel_size

```odin
window_pixel_size() -> [2]i32
```

Returns the actual client-area dimensions in pixels, regardless of the selected drawing target. Use it to size a full-resolution render target:

```odin
target := gd.create_texture(gd.window_pixel_size(), .TARGET)
```

### window_dpi_scale

```odin
window_dpi_scale() -> f32
```

Returns pixels per public window unit. This is the applied DPI factor, which is one when automatic DPI handling is disabled, even on a high-density display.

For a 1600 by 1200 pixel client area at display scale two, `window_size()` returns `{800, 600}` and this query returns `2`. Disabling automatic DPI handling leaves the pixel dimensions unchanged; `window_size()` then returns `{1600, 1200}` and this query returns `1`.

The factor excludes application transforms and manual SDL renderer scaling. `1 / window_dpi_scale()` expresses one physical pixel in ordinary window units, before those additional transformations.

### window_position

```odin
window_position() -> [2]i32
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

Returns `true` if the native window dimensions, pixel dimensions or display scale changed during the last update. Text measurements can change after a DPI transition even when the size in public window units stays the same.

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

### set_auto_dpi

```odin
set_auto_dpi(enabled: bool)
```

Enables DPI-independent window coordinates and matching font resolution. Enabled by default. Disabling selects physical-pixel window coordinates, nominal font rasterization sizes and window renderer scale one.

The mode changes immediately without resizing the window. Existing font pointers remain valid. Repeating the current mode has no effect.

Disable automatic handling before configuring a custom SDL window renderer scale or fixed logical presentation. Subsequent display changes leave those manual settings in place. Mouse/window queries still convert native coordinates into pixels where necessary.

SDL and the OS determine window dimensions during monitor transitions; the application handles layout using the resulting dimensions and text measurements. Failure to apply the DPI configuration reports a diagnostic and exits.

### set_window_size

```odin
set_window_size(size: [2]i32)
```

Requests whole-number client dimensions of `{width, height}` in the current public window units. DPI conversion may require rounding to native integer dimensions. The window system may apply the request asynchronously or constrain the result. Read `window_size()` for the actual unrounded drawing extent.

### set_window_position

```odin
set_window_position(pos: [2]i32)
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
