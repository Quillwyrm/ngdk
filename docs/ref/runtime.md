# runtime

Application initialization, frame coordination, renderer settings, event handlers, and diagnostics.

All procedures on this page belong to the `ngdk` package (imported as `gd` in signatures).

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

Both handles are borrowed and valid only while NGDK is initialized. Use them for direct SDL calls. NGDK owns their lifetime; do not destroy or replace them yourself.

### SDL_Window

```odin
SDL_Window: ^sdl.Window
```

The native window.

---

### SDL_Renderer

```odin
SDL_Renderer: ^sdl.Renderer
```

The native renderer.

## Startup and Shutdown

### init

```odin
gd.init(title: string, window_size: [2]int, window_flags: sdl.WindowFlags = {})
```

Creates the window and renderer and initializes input, drawing and text. `window_size` is `{width, height}` in window coordinates. `window_flags` accepts SDL window flags, such as `{.RESIZABLE}`. VSync starts enabled.

#### Error Cases

Initialization failure reports a diagnostic and exits with status 1. Calling `init` while already initialized is a programming error.

---

### shutdown

```odin
gd.shutdown()
```

Closes the window, releases remaining NGDK fonts, textures associated with the renderer, and cursor resources, and shuts down SDL. Calling it when not initialized has no effect. Previously borrowed handles and text input strings are invalid after shutdown.

## Frame Coordination

The application controls its own loop. Call `update` once per frame before querying input or running the simulation. Clearing and presentation are explicit drawing operations.

### update

```odin
gd.update() -> bool
```

Updates elapsed time, clears transient input and window state, and processes pending SDL events. Returns `true` to continue, or `false` when quitting has been accepted.

Quit requests from SDL or [`request_quit`](#request_quit) are combined and resolved after event processing. A rejected request is discarded. Once quitting is accepted, subsequent calls continue to return `false` until shutdown.

This procedure does not clear or present the renderer.

---

### delta_time

```odin
gd.delta_time() -> f32
```

Returns elapsed seconds between the starts of consecutive `update` calls. The first update returns a delta of zero.

---

### request_quit

```odin
gd.request_quit()
```

Queues a quit request. The next quit decision in `update` accepts it unless the registered quit handler returns `false`. Does not immediately destroy the window or terminate the application.

## Renderer Defaults

### set_vsync

```odin
gd.set_vsync(enabled: bool)
```

Enables or disables synchronization of presentation with the display refresh rate. It does not set a simulation tick rate.

---

### set_default_texture_filter

```odin
gd.set_default_texture_filter(mode: sdl.ScaleMode)
```

Sets the SDL scale filter for subsequently created textures. Existing textures are not changed. A font retains the filter in effect when it is loaded, including for glyph textures created later.

## Handlers

### set_event_handler

```odin
gd.set_event_handler(handler: proc(event: ^sdl.Event))
```

Registers a callback for each SDL event processed by `update`. NGDK processes the event before invoking the callback. The event pointer is borrowed for the duration of the call; do not retain it. Pass `nil` to remove the callback.

---

### set_quit_handler

```odin
gd.set_quit_handler(handler: proc() -> bool)
```

Registers a callback that returns `true` to accept quitting or `false` to cancel the request. Called once at the end of an update containing one or more quit requests. Pass `nil` to accept requests automatically.

## Diagnostics

### get_error

```odin
gd.get_error() -> string
```

Returns the current SDL error message as a borrowed string. Retrieve it immediately after an operation reports failure. Successful calls do not necessarily clear the message; later SDL or NGDK calls may replace it. Copy it if it must be retained. A nonempty message alone does not indicate failure.
