# Implementation overview

Nimble Game Dev Kit (NGDK) is one Odin package in [ngdk/](../../ngdk/), with one window and renderer used on the main thread. The application owns its loop, simulation and drawing order.

The [API reference](../ref/api_ref.md) records the public surface. [Error conventions](<error conventions.md>) describe failure handling, and [the project vision](vision.md) describes the intended scope.

## Source layout

| Source | Responsibility |
|---|---|
| [ngdk.odin](../../ngdk/ngdk.odin) | Native window and renderer, initialization and shutdown, timing, event and quit handlers, renderer defaults |
| [graphics.odin](../../ngdk/graphics.odin) | Drawing state, transform scopes, coordinate conversion, texture resources and uploads, render targets, clipping, drawing and presentation |
| [text.odin](../../ngdk/text.odin) | Font resources, glyph metrics and atlas images, line planning, measurement and text geometry |
| [input.odin](../../ngdk/input.odin) | Logical key translation, keyboard and mouse queries, committed text input |
| [gamepad.odin](../../ngdk/gamepad.odin) | Controller slots, buttons, sticks, triggers, identification and rumble |
| [window.odin](../../ngdk/window.odin) | Window properties, transition events and controls, system cursor cache |
| [system.odin](../../ngdk/system.odin) | Clipboard text and URL operations |

## State and frame flow

Private anonymous `Runtime`, `Gfx`, `Text`, `Input` and `Window` values group the retained state. Native window, mouse and cursor properties are queried directly where no additional history is needed.

`init` establishes the native environment, input storage, drawing state and built-in font. `update` measures elapsed time, clears transient state, processes queued events and forwards each event after internal handling. Quit requests are combined and the quit handler is consulted once after polling. Rejected requests are discarded; accepted quitting remains recorded until shutdown. Clearing and presentation are application calls.

Gamepads occupy eight fixed slots; disconnecting one leaves the others in place. Button transitions are retained from events, while held buttons and sticks are queried directly. Current and previous trigger samples support threshold-crossing queries.

Transform scopes inherit the current matrix and restore their parent on exit. Transform operations accumulate, so their order matters. Tint and blend mode are independent of those scopes. Texture and text drawing both generate geometry using that drawing state.

Render-target selection preserves the drawing state. Clipping scopes save the native clip rectangle and enabled state, intersect nested rectangles, and restore the previous clip on exit. All active clipping scopes belong to one render target.

`create_texture` creates RGBA32 textures with SDL's static, streaming or target access mode. Static is the default; target creation uses `.TARGET` through the same operation. Applications can lock streaming textures through SDL and write generated colours directly into the supplied memory, respecting its row pitch and initializing the complete locked region. Texture dimensions remain actual texture pixels regardless of window DPI.

## Text flow

A native font owns its SDL_ttf font, cached glyph metrics and shelf-packed atlas textures. Metrics are acquired as needed; images are uploaded when accepted drawing placement needs them. A bitmap font owns an authored atlas and fixed-cell glyph records prepared at loading.

Measurement and drawing share a metrics-only line planner. Drawing then consumes the cached metrics for each accepted line to build geometry, acquiring images as needed. Completed geometry is aligned, transformed and submitted in consecutive texture runs that preserve source order. Working buffers retain capacity; the repeating index pattern retains its contents between draws.

## Ownership and allocation

`SDL_Window` and `SDL_Renderer` are borrowed native handles. Release fonts and textures early with `destroy_font` and `destroy_texture`, or leave remaining resources for shutdown. A font's native handle is borrowed for queries; changing its rasterization settings after loading would leave the cached glyphs out of date.

`init` retains its supplied allocator in `Runtime`, defaulting to the caller's `context.allocator`. Internal Odin allocations and cleanup use it regardless of the allocator active during later calls. Maps and dynamic arrays retain it themselves; font records, copied font bytes and temporary C strings receive it explicitly. Keep the allocator and its backing storage usable until shutdown. SDL resources use native allocation separately.

Checked internal Odin allocation failures report and exit with status 1. Ordinary resource-loading failures return their documented empty result.

Memory texture loading borrows encoded bytes only during decoding. Memory font loading owns a copy of the encoded bytes until destruction. SDL_ttf owns the read-only stream over that copy and closes it when the font is closed, before NGDK releases the bytes. File loaders release their temporary C path strings before returning.

`text_input` borrows storage until the next update or shutdown. Clipboard retrieval returns a caller-owned copy using its supplied allocator. `get_error` borrows SDL's error storage; copy borrowed strings when retaining them beyond their documented lifetime.
