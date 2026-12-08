# runtime

Application initialization, frame coordination, renderer settings, event handlers, and diagnostics.

## Handle Index

* [`SDL_Window`](#sdl_window)
* [`SDL_Renderer`](#sdl_renderer)

## Procedures

**Startup and Shutdown**

* [`init`](#init)
* [`shutdown`](#shutdown)

**Frame Coordination**

* [`update`](#update)
* [`delta_time`](#delta_time)
* [`elapsed_time`](#elapsed_time)
* [`request_quit`](#request_quit)

**Renderer Defaults**

* [`set_vsync`](#set_vsync)
* [`set_default_texture_filter`](#set_default_texture_filter)

**Handlers**

* [`set_event_handler`](#set_event_handler)
* [`set_quit_handler`](#set_quit_handler)

**Diagnostics**

* [`get_error`](#get_error)

## Native Handles

Both handles are borrowed and valid between `init` and `shutdown`. Use them for direct SDL calls; do not destroy or replace them yourself.

Native SDL coordinates and font metrics may differ from the [public window units](window.md#window-properties).

### SDL_Window

```odin
SDL_Window: ^sdl.Window
```

The native window.

### SDL_Renderer

```odin
SDL_Renderer: ^sdl.Renderer
```

The native renderer.

## Startup and Shutdown

### init

```odin
init(title: string, window_size: [2]i32, window_flags: sdl.WindowFlags = {}, allocator: mem.Allocator = context.allocator)
```

Creates the window and renderer and initializes input, drawing and text. `window_size` requests `{width, height}` in whole DPI-independent units. `window_flags` accepts SDL window flags, such as `{.RESIZABLE}`. High-density output, automatic DPI handling and VSync start enabled.

The initial size request follows the window system's constraints. Read [`window_size`](window.md#window_size) for actual dimensions. Use [`set_auto_dpi`](window.md#set_auto_dpi) to select physical-pixel window coordinates after initialization.

The allocator defaults to the caller's `context.allocator` and is retained for internal Odin allocations and cleanup. Keep it and its backing storage usable until shutdown. Later calls can use a different context allocator. Failed internal Odin allocations report and exit with status 1. SDL resources still use native allocation.

#### Error Cases

Failure of essential window, renderer or font setup reports a diagnostic and exits with status 1. A failed initial resize reports and continues with the actual dimensions. Gamepad setup failure reports and leaves controller slots empty; keyboard and mouse input remain available. Calling `init` while already initialized is a programming error.

### shutdown

```odin
shutdown()
```

Closes the window, releases remaining owned resources and shuts down SDL. Calling it when not initialized has no effect. Font and texture pointers, native handles and borrowed text input are invalid afterward.

## Frame Coordination

The application controls its own loop. Call `update` once per frame before querying input or running the simulation. Clearing and presentation are explicit drawing operations.

### update

```odin
update() -> bool
```

Collects input and window events and updates frame timing. Returns `true` to continue, or `false` when quitting has been accepted.

Quit requests from SDL or [`request_quit`](#request_quit) are combined and resolved after event processing. A rejected request is discarded. Once quitting is accepted, subsequent calls continue to return `false` until shutdown.

### delta_time

```odin
delta_time() -> f32
```

Returns elapsed seconds between the starts of consecutive `update` calls, or zero for the first update.

### elapsed_time

```odin
elapsed_time() -> f64
```

Returns seconds since SDL initialization, including fractional seconds. This clock advances independently of `update` and application simulation.

### request_quit

```odin
request_quit()
```

Requests that `update` return `false`, unless the quit handler cancels. Calls made between updates are handled by the next update.

## Renderer Defaults

### set_vsync

```odin
set_vsync(enabled: bool)
```

Enables or disables synchronization of presentation with the display refresh rate.

### set_default_texture_filter

```odin
set_default_texture_filter(mode: sdl.ScaleMode)
```

Sets filtering for subsequently created textures and native fonts. Existing resources, including the built-in font, keep their filter. Bitmap fonts start with nearest filtering.

| Mode | Filtering |
|---|---|
| `.NEAREST` | Nearest-pixel sampling for sharp pixel edges. |
| `.LINEAR` | Linear filtering for smooth scaling. |
| `.PIXELART` | Nearest-pixel sampling with improved scaling for pixel art. |

## Handlers

### set_event_handler

```odin
set_event_handler(handler: proc(event: ^sdl.Event))
```

Registers a callback for every SDL event processed by `update`, after internal input and window handling. The event pointer is borrowed for the call. Pass `nil` to remove the callback.

### set_quit_handler

```odin
set_quit_handler(handler: proc() -> bool)
```

Registers a callback that returns `true` to allow quitting or `false` to cancel. Called once after event processing when quitting has been requested. Pass `nil` to accept requests automatically.

## Diagnostics

### get_error

```odin
get_error() -> string
```

Returns the latest diagnostic as a borrowed string from SDL's error storage. Reported library failures include the operation, relevant inputs and reason, prefixed with `ngdk:`. Direct SDL calls share the storage and can replace it with a native message.

Read it immediately after an operation reports failure. Successful calls do not deliberately clear the message, and later calls may replace it. A nonempty message alone does not indicate failure.

Copy the string to retain it across later calls.
