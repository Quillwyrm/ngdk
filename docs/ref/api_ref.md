# NGDK API Reference

Nimble Game Dev Kit (NGDK) is a single Odin package for native 2D game and tool development with SDL3. The application owns its main loop, simulation, and drawing order.

### Core

- [runtime](runtime.md) - Initialization, frame timing, event and quit handling, renderer defaults, native handles, and diagnostics.
- [window](window.md) - Window properties, state, transitions, window controls, and cursors.
- [system](system.md) - Clipboard text and URLs.

### Input

- [input](input.md) - Logical keyboard keys, mouse buttons and movement, wheel deltas, and text input.

### Graphics

- [graphics](graphics.md) - Drawing state, transforms, coordinate conversion, textures, clearing, and presentation.
- [text](text.md) - Fonts, text drawing, wrapping, measurement, and glyph queries.

## Conventions

All reference pages describe the same `ngdk` package, grouped by functionality. Signatures use the import alias `gd`, as in the sample application. They show parameter names, types, default values and return types; they are reference notation, not literal procedure declarations. `Font` and `Keycode` are NGDK types. `sdl`, `ttf` and `mem` refer to `vendor:sdl3`, `vendor:sdl3/ttf` and `core:mem`, respectively.

Use NGDK on the main thread, with one window and renderer. Call `init` before using the API and `shutdown` when finished. Use a persistent `context.allocator` for initialization, font loading, font destruction and shutdown. The normal heap allocator is suitable; keep the allocator available for the lifetime of retained resources.

The application calls `update` before using the current frame's input and timing, then performs simulation and drawing. `render_clear` and `render_present` are explicit operations. See the [sample application](../sample/main.odin) for a complete example.

## Errors

Essential initialization failures report a diagnostic and terminate with status 1. Programming errors such as unbalanced transform scopes trigger mandatory runtime checks. Resource loaders return `nil` on reported failure; `nil` textures are safe to draw. Other procedures document meaningful failure values where applicable. Some native commands return no status to the application; a successful return from a void procedure is not a confirmation of an external window-system change.

Use [`get_error`](runtime.md#get_error) immediately after an operation returns a failure value. It borrows SDL's error storage; it is not an independent NGDK error flag. Later calls may change it.
