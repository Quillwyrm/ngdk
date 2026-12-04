# Implementation overview

Nimble Game Dev Kit (NGDK) is one Odin package in [ngdk/](../ngdk/), with one window and renderer used on the main thread. The application owns its loop, simulation and drawing order.

The [API reference](ref/api_ref.md) records the public surface. [Error conventions](<error conventions.md>) describe failure handling, and [the project vision](../VISION.md) describes the intended scope.

## Source layout

| Source | Responsibility |
|---|---|
| [ngdk.odin](../ngdk/ngdk.odin) | Native window and renderer, initialization and shutdown, timing, event and quit handlers, renderer defaults |
| [graphics.odin](../ngdk/graphics.odin) | Drawing state, transform scopes, coordinate conversion, texture resources and drawing, clearing and presentation |
| [text.odin](../ngdk/text.odin) | Font resources, glyph metrics and atlas images, line planning, measurement and text geometry |
| [input.odin](../ngdk/input.odin) | Logical key translation, keyboard and mouse queries, committed text input |
| [window.odin](../ngdk/window.odin) | Window properties, transition events and controls, system cursor cache |
| [system.odin](../ngdk/system.odin) | Clipboard text and URL operations |

## State and frame flow

Private anonymous `Runtime`, `Gfx`, `Text`, `Input` and `Window` values group the retained state. Native window, mouse and cursor properties are queried directly where no additional history is needed.

`init` establishes the native environment, input storage, drawing state and built-in font. `update` measures elapsed time, clears transient state, processes queued events and forwards each event after internal handling. Quit requests are combined and the quit handler is consulted once after polling. Rejected requests are discarded; accepted quitting remains recorded until shutdown. Clearing and presentation are application calls.

Transform scopes inherit the current matrix and restore their parent on exit. Transform operations accumulate, so their order matters. Tint and blend mode are independent of those scopes. Texture and text drawing both generate geometry using that drawing state.

## Text flow

A font owns its native SDL_ttf font, cached glyph metrics and shelf-packed atlas textures. Glyph metrics are acquired as needed; images are uploaded when accepted drawing placement needs them.

Measurement and drawing share a metrics-only line planner. Drawing then walks each accepted line to build geometry, keeping wrapping decisions separate from image acquisition and vertices. Completed geometry is aligned, transformed and submitted in consecutive texture runs that preserve source order. Working buffers retain capacity; the repeating index pattern retains its contents between draws.

## Ownership and allocation

`SDL_Window` and `SDL_Renderer` are borrowed native handles. Release fonts and textures early with `destroy_font` and `destroy_texture`, or leave remaining resources for shutdown. A font's native handle is borrowed for queries; changing its rasterization settings after loading would leave the cached glyphs out of date.

Use the same persistent `context.allocator` for initialization, font loading, font destruction and shutdown. The ordinary default heap satisfies this. Maps and dynamic arrays retain their allocators, while raw font records are allocated with `new` and freed through the cleanup caller's context. Keep the allocator usable until the retained storage is released. SDL resources use native allocation separately.

`text_input` borrows storage until the next update or shutdown. Clipboard retrieval returns a caller-owned copy using its supplied allocator. `get_error` borrows SDL's error storage; copy borrowed strings when retaining them beyond their documented lifetime.
