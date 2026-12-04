# NGDK API Reference

Nimble Game Dev Kit (NGDK) is a single Odin package for native 2D game and tool development with SDL3.

## Core

- [runtime](runtime.md) - Initialization, frame timing, event and quit handling, renderer defaults, native handles, and diagnostics.
- [window](window.md) - Window properties, state, transitions, window controls, and cursors.
- [system](system.md) - Clipboard text and URLs.

## Input

- [input](input.md) - Logical keyboard keys, mouse buttons and movement, wheel deltas, and text input.

## Graphics

- [graphics](graphics.md) - Drawing state, transforms, coordinate conversion, textures, rectangles, render targets, clipping, clearing, and presentation.
- [text](text.md) - Fonts, text drawing, wrapping, measurement, and glyph queries.

## Conventions

All pages describe the `ngdk` package, grouped by functionality. `Font` and `Keycode` are package types. `sdl`, `ttf` and `mem` refer to `vendor:sdl3`, `vendor:sdl3/ttf` and `core:mem`, respectively. Examples use `gd` as the import alias.

Use the API on the main thread, with one window and renderer. Call `init` before using it and `shutdown` when finished.

`init` retains its allocator for internal Odin allocations and cleanup. The default is `context.allocator`; the normal heap is suitable. Keep the allocator and its backing storage usable until shutdown. Caller-owned outputs, such as clipboard text, retain their own allocation contract.

The application owns its main loop, simulation and drawing order. Call `update` before using the current frame's input and timing. Clearing and presentation are explicit calls to `render_clear` and `render_present`. See the [sample application](../../sample/main.odin) for a complete example.

## Errors

Failures are reported to stderr. Initialization failures exit with status 1. Resource loaders return `nil` on failure; other failure results and programming errors are described alongside their procedures.

Use [`get_error`](runtime.md#get_error) immediately after an operation returns a failure value to read the reason. It borrows SDL's error storage; later calls may change it. A nonempty message alone does not indicate failure.
