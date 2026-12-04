# Milestone 2: graphics resources, clipping and allocation

Implementation proposal for the decisions discussed in `k2 milestone discuss.pdf`, `k2 milestone discuss2.pdf`, `k2 milestone discuss3.pdf` and the subsequent allocator and blending discussions. Font-cache research is recorded separately in [FONT_CACHE_EXPLORATION.md](FONT_CACHE_EXPLORATION.md).

The current [source](../../ngdk/), [error conventions](../../docs/error%20conventions.md), [review checklist](../../docs/review%20checklist.md) and [AGENTS.md](../../AGENTS.md) govern the implementation. Recommendations introduced by this proposal are collected in the final inference list.

## Scope and existing model

Keep the current single window and renderer, native SDL texture pointers, fixed-size `Font` resources, application-owned loop and immediate drawing state.

This milestone adds file/memory loading overloads, raw pixel uploads, render targets, nested clipping and a configurable retained allocator. Color modulation and blend-mode selection retain their existing behavior.

Font source ownership changes because memory loading requires it. Glyph packing, warming, lookup and layout algorithms remain separate work.

## Public surface

Signatures below use reference notation. Array-size arguments retain the existing `#no_broadcast` convention.

```text
init(title: string, window_size: [2]int, window_flags: sdl.WindowFlags = {}, allocator: mem.Allocator = context.allocator)

load_texture(path: string) -> ^sdl.Texture
load_texture(data: []u8) -> ^sdl.Texture

load_font(path: string, size: f32) -> ^Font
load_font(data: []u8, size: f32) -> ^Font

create_texture(size: [2]int) -> ^sdl.Texture
update_texture(texture: ^sdl.Texture, pixels: []sdl.Color, region: Maybe(sdl.Rect) = nil) -> bool

create_render_target(size: [2]int) -> ^sdl.Texture
set_render_target(texture: ^sdl.Texture)

clip_begin(rect: sdl.Rect)
clip_end()
```

`load_texture` and `load_font` become explicit Odin procedure groups, selecting concrete file or memory procedures at compile time. A string is a filesystem path; a byte slice is the encoded contents of an image or font file.

`update_texture` is one procedure with an optional region. Omitting it updates the full texture. A supplied region is a destination rectangle in whole texture pixels. This supports both discussed call forms without a second forwarding procedure.

```odin
texture := gd.load_texture("assets/player.png")
embedded_texture := gd.load_texture(#load("assets/player.png"))
font := gd.load_font(font_bytes, 24)

raw_texture := gd.create_texture({64, 32})
gd.update_texture(raw_texture, pixels)
gd.update_texture(raw_texture, region_pixels, sdl.Rect{16, 8, 32, 16})
```

Resource creation returns `nil` after reporting failure. Existing `draw_texture`, `draw_texture_region` and `destroy_texture` consume all three texture creation paths. The same destruction and shutdown ownership applies to file-loaded and memory-loaded fonts.

## Retained data

### Runtime

Add `allocator: mem.Allocator` to the existing private `Runtime` value. It remembers the allocator chosen by `init`.

Replace the existing initialization-time `Runtime = {}` with a reset that records the chosen allocator before the window-title allocation. Remove the later reset that would otherwise erase it. Keep the allocator available until all owned Odin storage has been released during shutdown; the shutdown reset of `Runtime` must occur afterward.

### Graphics

Add these fields to the existing private `Gfx` value:

```odin
clip_stack: [MAX_CLIP_DEPTH]struct {
	rect:    sdl.Rect,
	enabled: bool,
},
clip_depth:  int,
clip_target: ^sdl.Texture,
```

Propose a private `MAX_CLIP_DEPTH :: 32`, independent of transform depth.

Reset `Gfx` during initialization before assigning its initial color, blend mode and identity transform. This establishes zero clipping depth as well as the existing drawing defaults.

Each entry saves the native clip before that scope begins. `enabled` distinguishes disabled clipping from an enabled empty rectangle. `clip_target` saves the owner of the active scopes; `nil` identifies the window. All nested scopes share that target.

These are saved historical values. They cannot be recovered from SDL after changing the current clip. Texture dimensions, formats and the ordinary active render target remain native queries.

When depth returns to zero, the saved target is inactive. The next outermost `clip_begin` replaces it; no clearing operation is needed on every pop.

### Fonts

Add two fields to `Font`:

```odin
source_io:    ^sdl.IOStream,
source_bytes: []u8,
```

For memory-loaded fonts, these own the read-only stream and the copied encoded bytes backing it. File-loaded fonts leave both fields empty because SDL_ttf owns its file stream. The built-in font can retain its existing automatic stream ownership over executable-lifetime `#load` data.

The allocator is retained once in `Runtime`, rather than on every font. Existing glyph maps, atlas-page arrays and reusable geometry buffers keep their present representations.

## Allocation policy

`init` accepts an allocator defaulting to `context.allocator`. Ordinary calls remain unchanged; an application can supply `allocator = my_allocator` without changing its context.

Use that retained allocator for NGDK-owned Odin allocations:

| Storage | Creation and release |
|---|---|
| Font records | `new(Font, Runtime.allocator)` and `free(font, Runtime.allocator)` |
| Font glyph maps and atlas arrays | Pass the retained allocator to `make`; containers retain it for growth and deletion |
| Text geometry, indices and font ownership list | Initialize with the retained allocator |
| Input text buffer | Initialize with the retained allocator; retain capacity as today |
| Copied font source bytes | Clone and delete with the retained allocator |
| Temporary internal C strings | Clone and delete with the retained allocator within the call |

Applying the same policy to temporary C strings makes the explicit allocator cover internal Odin allocations consistently. It also allows native-resource operations to work when the caller's current allocator differs from the initialization choice. This extension to short-lived internal storage is an inferred choice.

Caller-owned outputs remain a separate boundary: `clipboard_get_text` continues allocating its returned copy through its supplied allocator. SDL-managed resources continue using SDL's allocation facilities.

The allocator and its backing storage must remain usable until shutdown, and support the allocation operations used by these containers. Retaining the allocator value does not extend its backing memory's lifetime or make allocations automatically disappear.

Pass allocator arguments explicitly at the existing allocation sites. Keep `append`, `map_entry` and container deletion direct: initialized containers already retain their allocator. No new allocation helper is needed.

## File and memory loading

### Procedure groups

Keep the public names and introduce concrete private bodies:

```odin
load_texture :: proc {
	load_texture_from_file,
	load_texture_from_memory,
}

load_font :: proc {
	load_font_from_file,
	load_font_from_memory,
}
```

The file bodies retain the existing native loading paths and public diagnostic names. Their C-string allocation and release use the retained allocator. File loading need not first read the file into an Odin byte slice.

`#load` remains explicit application code. Its compile-time embedding is distinct from decoding and native resource creation after initialization.

### Texture bytes

The memory texture loader borrows its input for the duration of the call:

1. Open a read-only stream with `sdl.IOFromConstMem(raw_data(data), uint(len(data)))`.
2. On stream creation failure, report the byte count and native reason, then return `nil`.
3. Call `image.LoadTexture_IO(SDL_Renderer, stream, true)`.
4. Report a `nil` result once and return it.

SDL_image documents that this call consumes everything it needs and closes the stream before returning, including on failure. The caller can release or reuse the encoded byte buffer after the call. NGDK retains no encoded image copy.

The native image loader continues choosing the texture's format. Consequently, a successfully loaded texture is not automatically compatible with the typed RGBA upload operation below.

### Font bytes

A font's stream can be read after loading. `IOFromConstMem` does not copy the bytes, so the public memory loader must establish ownership of their storage.

Propose this direct flow:

1. Copy `data` with `slice.clone(data, Runtime.allocator)`.
2. Open `source_io` over the copy.
3. Open the native font with `ttf.OpenFontIO(source_io, false, size)`.
4. Transfer the native font, stream and copied bytes together to `font_create`.

Using `closeio = false` gives NGDK one explicit ownership rule for this stream on every return path. SDL_ttf 3.2.2's `OpenFontIO` creates a properties object before handing the stream to its font constructor; automatic closing is not established on every failure before that handoff. Explicit stream ownership avoids guessing whether a failed open already closed it.

Extend the existing constructor's ownership boundary to accept:

```text
font_create(handle: ^ttf.Font, source_io: ^sdl.IOStream = nil, source_bytes: []u8 = nil) -> ^Font
```

It consumes all supplied resources on success or failure. File and built-in font construction can continue supplying only the native handle. Register a font in `Text.fonts` only after its record and containers are initialized, as today.

Failure cleanup follows the resources actually acquired:

| Failure | Cleanup before returning `nil` |
|---|---|
| Source byte allocation | Nothing has been acquired |
| Memory stream creation | Delete the copied bytes |
| Native font open | Close the stream, then delete the bytes |
| `font_create` | Constructor closes/releases everything transferred to it |

On destruction, release atlas textures and containers, close the native font, close an owned `source_io` if present, delete `source_bytes`, then free the record. The native font must close before the stream or its backing bytes.

All owned memory streams here are read-only memory streams. Closing a valid such stream performs native cleanup without filesystem flushing; it does not need a second resource-error reporting path. Preserve the original failure explanation. For an Odin allocation failure, establish the new SDL error after cleanup, following the current constructor's pattern.

The built-in font need not acquire a redundant copy of its embedded data. Its existing stream is automatically closed by its native font, and the embedded bytes live for the executable's lifetime. Its `Font` record and cache containers still use the retained allocator.

### Diagnostics

Keep one contextual diagnostic at the public loader body. For memory inputs, identify the source by byte count, and include point size for fonts:

```text
ngdk.load_texture: could not load an image from 2048 bytes: <reason>
ngdk.load_font: could not load a font from 16384 bytes at size 24: <reason>
```

Native return values establish failure. Preserve native error explanations. When an Odin allocation fails, use the existing allocator-error-to-string pattern and `sdl.SetError` before reporting and returning `nil`.

## Texture creation and pixel uploads

### Creation

Propose `sdl.CreateTexture(SDL_Renderer, .RGBA32, .STATIC, width, height)` for `create_texture` and `.TARGET` access for `create_render_target`.

`RGBA32` describes RGBA byte order on the running platform. It matches the installed binding's `sdl.Color`, a distinct four-byte array. `RGBA8888` is a packed integer format and is not a substitute for that byte-order contract.

Use `[2]int` in the public interface and convert directly to `c.int` at the native boundary, matching current size APIs. Dimensions must fit that native integer type; no additional representability check is proposed. Native texture creation handles invalid or unsupported native dimensions and resource failure. Keep its result and diagnostic rather than duplicating SDL's resource-creation validation.

A newly created texture's pixels are undefined. Upload the required pixels before sampling a raw texture, and clear or fully render into a new target before using it. Creation does not allocate a separate blank image or silently clear a target.

Native creation supplies the renderer's current default texture filtering. Drawing already establishes the blend mode, so neither constructor needs a redundant blend-mode assignment.

### Upload contract

For a nonempty update:

- The texture must expose `sdl.PixelFormat.RGBA32`.
- The destination rectangle must have nonnegative dimensions and lie completely within the texture.
- Pixels are tightly packed for the destination rectangle, beginning at `pixels[0]`.
- At least `region.w * region.h` colors must be supplied. Extra trailing colors are ignored.
- The input slice is borrowed only during the call. Uploading neither retains it nor changes its alpha representation.

Omitting `region` uses `{0, 0, texture.w, texture.h}`. A zero-area region is a successful no-op. A `nil` texture is also a quiet successful no-op, following the existing empty-texture consumption convention. Returning `true` means the operation completed according to its contract, including these no-ops. The zero-area and slice-length details are inferred choices.

The region's row pitch is its width times `size_of(sdl.Color)`. A region update does not accept a view whose rows retain the stride of a larger source image. Callers needing that native operation can supply pitch directly to SDL.

Check the conditions that the typed interface owns before passing raw memory to SDL: region bounds, pixel count, compatible format and a row pitch representable by `c.int`. Calculate rectangle endpoints, pixel counts and row bytes using `i64` arithmetic from the native `c.int` fields; these sums and positive products fit in `i64`. Compare the supplied slice length after converting it to `i64`, and narrow the pitch only after checking it. Indices and slice lengths otherwise use ordinary Odin `int`.

The procedure's order is direct: return for a `nil` texture, resolve the optional region, check its dimensions and bounds, return for zero area, check the format and source storage, then submit. No native call needs an empty pixel pointer. Do not add pointer-validity or texture-ownership tracking around the native handle.

For example, an update of a 32-by-16 region needs at least 512 colors, with a 128-byte row pitch, regardless of the surrounding texture's dimensions.

### Native upload path

Use `sdl.UpdateTexture` with the resolved rectangle, pixel pointer and calculated pitch. This supports compatible native static, streaming and target textures without identifying them as NGDK-created resources.

The proposal deliberately chooses direct upload for an already prepared pixel slice. SDL's general guidance recommends streaming locks for frequent updates, but locking this interface's destination would require copying the caller's completed image into another writable buffer. In SDL 3.4.2's OpenGL backend, unlocking then calls the same update routine over that buffer. The Direct3D11 backend also has a direct update path. Locking is not established as a faster implementation for this particular interface.

This is a source-grounded strategy choice, not a benchmark claim. Direct pixel generation into locked memory is a different interface and can be assessed if an application needs it. `.STATIC` creation avoids requesting streaming backing storage that this operation does not use.

Return the native upload result. On failure, report the destination region and the native reason once, leaving that reason available through `get_error`. A false result does not promise that a backend left every destination pixel unchanged.

Bad region bounds, a short slice, an incompatible pixel format or an unrepresentable pitch are programming errors at this typed-memory boundary. Use direct earned checks with actionable messages, for example:

```text
ngdk.update_texture: pixel slice is too short; supply one color for each pixel in the update region.
ngdk.update_texture: texture must use RGBA32 for uploads from []sdl.Color.
```

These checks do not require a generic validator or formatted-message allocation on successful calls.

## Render-target selection and composition

### Selection

`set_render_target` calls `sdl.SetRenderTarget` using the implicit renderer. `nil` selects the window. SDL retains each target's viewport, scale, logical presentation and clipping state. NGDK's transform, color, blend mode and text settings continue to apply across selection.

While a clipping scope is active, reject selecting a target other than its saved owner. Selecting that same target is harmless. Native SDL calls remain available; `clip_begin` and `clip_end` check the actual current target at their boundaries.

There is no NGDK target getter. The installed Odin binding returns `Maybe(^sdl.Texture)`, so a save/restore example for the plain-pointer setter is:

```odin
previous_target, _ := sdl.GetRenderTarget(gd.SDL_Renderer).(^sdl.Texture)
gd.set_render_target(target)
// Draw into target.
gd.set_render_target(previous_target)
```

The absent optional value becomes the pointer's zero value, correctly identifying the window. It is not an arbitrary fallback target.

Propose terminal reporting if the native target-selection call fails. SDL 3.4.2 assigns its target/view before backend selection and subsequent viewport/clip queueing can fail. Returning normally after that failure would promise a drawing destination that has not been established reliably. Report the native explanation and exit with status 1; do not attempt rollback or add a success-returning variant. This operation-specific failure policy is an inference for review.

`render_clear` keeps clearing the entire current target, independently of clipping. `render_present` still presents the window; restore the window target before presenting.

Window/local conversion does not infer where an offscreen texture will later be drawn. The existing conversion procedures are not a mechanism for reversing a subsequent `draw_texture` placement. This milestone adds no retained placement history or automatic input mapping for render targets.

### Transparent content

Rendering ordinary alpha-blended content over transparent black produces accumulated premultiplied RGB. Drawing that result with ordinary alpha blending multiplies RGB by alpha again. Opaque targets do not have this double-alpha problem.

Keep the source representation explicit through the existing blend-mode API:

```odin
gd.set_render_target(target)
gd.render_clear({0, 0, 0, 0})
// Draw ordinary textures and text using the normal blend mode.
gd.set_render_target(nil)

gd.set_draw_blend_mode(sdl.BLENDMODE_BLEND_PREMULTIPLIED)
gd.set_draw_color({255, 255, 255, 255})
gd.draw_texture(target, {0, 0})
gd.set_draw_blend_mode(sdl.BLENDMODE_BLEND)
```

A target's access mode does not identify its pixel representation. Clearing to a non-premultiplied color, replacing pixels without blending or uploading pixels can produce different contents. Selection and creation must not silently choose a sampling blend mode from the texture's target capability.

Draw color remains literal RGBA modulation for predefined and custom blend modes. Texture and text drawing forward that color unchanged. The developer selects the blend mode and tint appropriate for the source pixels.

To fade premultiplied content, multiply all four tint channels by the desired opacity. With premultiplied blending selected, roughly half-opacity white is:

```odin
gd.set_draw_color({128, 128, 128, 128})
```

Restore the appropriate color and blend mode before drawing ordinary straight-alpha images or text. This is usage of the existing API; it requires no new tint calculation in either drawing path.

## Clipping scopes

### Coordinate rule

`clip_begin` accepts a rectangle in SDL's current viewport-relative drawing coordinates. NGDK's matrix does not transform it. SDL's own render scale and logical presentation still affect the resulting pixel clip; viewport-relative does not mean physical desktop or window pixels.

An enclosing native clip participates in the first scope too. Save and query SDL's actual state, rather than assuming clipping starts disabled.

### Begin

1. Check that another entry fits and that the requested width and height are nonnegative. Zero dimensions are valid.
2. Query the actual native target. At depth zero, save it as `clip_target`; at nested depths, require it to match the saved owner.
3. Save whether native clipping is enabled and, if enabled, its rectangle into the next stack entry.
4. Start the effective rectangle from the requested rectangle. If a native clip is enabled, intersect them with `sdl.GetRectIntersection`.
5. If there is no intersection, explicitly use an empty rectangle. Do not pass `nil`, which would disable clipping.
6. Apply the effective native clip. Increment depth only after it is established.

Nonnegative dimensions are an earned check: SDL 3.4.2 treats a negative clip dimension as disabling clipping. That behavior is incompatible with this operation's intersecting-scope contract.

### End

1. Require an active scope.
2. Query the actual native target and require it to match `clip_target`.
3. Restore the saved rectangle if clipping was enabled, or pass `nil` if it was disabled.
4. Decrement depth after restoration.

The saved rectangle is relevant even when empty. Disabled clipping and clipping everything are different states.

Propose terminal reporting on failure to install or restore the native clip. SDL updates its recorded clipping state and then queues the command; queue allocation can fail. Continuing without the scope's promised clipping would break the rendering-state invariant. Report and exit, with no rollback machinery. This is an inference alongside the target-selection policy.

### Boundary diagnostics

Use fixed, actionable messages for stack and target misuse:

```text
ngdk.clip_begin: nesting limit reached (32); check for missing clip_end calls.
ngdk.clip_begin: clip width and height must be nonnegative; use zero to hide all drawing.
ngdk.clip_end: called without a matching clip_begin.
ngdk.clip_end: render target changed inside the clipping scope; restore its target before ending the scope.
ngdk.set_render_target: end the clipping scopes before selecting another render target.
```

Checks at scope boundaries cannot detect a direct SDL switch away and back between those boundaries. The library does not promise to intercept every native operation. Direct changes to viewport or render scale also require callers to understand SDL's coordinate semantics; the scope saves clipping, not all renderer state.

## Failure contracts

Apply the existing error policy to the actual operation:

| Operation or condition | Proposed behavior |
|---|---|
| Existing essential initialization, including built-in font | Report and exit, as today |
| Texture/font resource acquisition | Report once, return `nil`, preserve or establish `get_error` |
| Valid pixel upload rejected by SDL | Report once, return `false`, preserve the native reason |
| Successful upload, zero-area upload or supported empty texture | Return `true` |
| Invalid upload buffer/format/region | Earned programming-error check |
| Clip overflow/underflow, negative clip size or target mismatch | Earned programming-error check |
| Native target selection or clip installation/restoration fails | Proposed terminal report and exit; state cannot be promised |

Do not add per-draw initialization checks, pointer-validity checks, replacement textures or duplicated native access-mode validation. `SetRenderTarget` itself rejects a non-target texture. Genuine internal allocation failures retain their current resource-acquisition or terminal conventions according to the existing operation.

## Source organization

Keep the existing cohesive package and section hierarchy.

| File | Changes |
|---|---|
| `ngdk.odin` | Import `core:mem`; optional initialization allocator; initialize internal containers with it; retain it through shutdown cleanup |
| `graphics.odin` | Clipping state and scopes; concrete texture loader bodies and group; texture creation/update; target selection |
| `text.odin` | Owned memory-font source fields and cleanup; concrete font loader bodies and group; retained allocation |
| `window.odin`, `system.odin` | Use the retained allocator for internal C-string copies and their matching release |

Maintain data first, followed by primitive/resource operations, composite operations and public entries. Keep readable signatures and calls on one line, one blank line between ordinary procedures, and short comments explaining ownership or substantial control-flow steps.

The new loader bodies are concrete implementations required by the public overloads. `font_create` and `font_release` continue owning a real resource boundary. Optional upload regions keep upload logic in one procedure. Native texture creation, state queries and intersection calls do not need individual naming helpers.

When source implementation is authorized, public references need the new signatures, byte lifetimes, pixel layout, clipping coordinates, blend usage and revised allocator lifetime. The current reference index and implementation overview still tell callers to preserve their allocator context across font operations; that wording becomes stale with this change. This proposal does not edit those current-behavior documents in advance.

## Deferred font-cache work

Keep current lazy glyph acquisition, packing, lookup, kerning and layout behavior throughout this milestone. The allocator and byte-loading changes above concern font ownership and remain in scope. Optimization ideas and supporting notes are in [FONT_CACHE_EXPLORATION.md](FONT_CACHE_EXPLORATION.md) for a separate investigation afterward.

## Research references

Checked the installed Odin bindings and current sample DLL metadata: SDL 3.4.2, SDL_image 3.4.0 and SDL_ttf 3.2.2. Native implementation claims below use pinned versions where available. SDL_image's byte-loading lifetime is documented in its installed API headers and official reference.

| Source | What it establishes |
|---|---|
| [Odin overview: explicit procedure overloading](https://odin-lang.org/docs/overview/#explicit-procedure-overloading) | Procedure groups select concrete loader procedures |
| [Odin overview: allocators](https://odin-lang.org/docs/overview/#allocators) | Default allocator selection and allocator-retaining containers |
| [Installed Odin runtime](C:/code/tools/Odin/base/runtime/core_builtin.odin), [allocator implementation](C:/code/tools/Odin/base/runtime/internal.odin) | Actual `Maybe`, `new`, `make`, container deletion and raw `free` behavior |
| [Installed core slice implementation](C:/code/tools/Odin/core/slice/slice.odin) | Byte-slice cloning and its allocator-error result |
| [Installed SDL bindings](C:/code/tools/Odin/vendor/sdl3/sdl3_render.odin), [pixel types](C:/code/tools/Odin/vendor/sdl3/sdl3_pixels.odin), [rectangle calls](C:/code/tools/Odin/vendor/sdl3/sdl3_rect.odin) | Optional native target result, native argument types, RGBA32 and `sdl.Color`, value arguments marked `#by_ptr` for intersection |
| [SDL memory streams](https://wiki.libsdl.org/SDL3/SDL_IOFromConstMem), [SDL_image texture loading](https://wiki.libsdl.org/SDL3_image/IMG_LoadTexture_IO) | Borrowed source bytes and complete image decoding during the load |
| [SDL_ttf 3.2.2 source](https://github.com/libsdl-org/SDL_ttf/blob/release-3.2.2/src/SDL_ttf.c) | Stream ownership during construction and font reading lifetime |
| [SDL 3.4.2 renderer source](https://github.com/libsdl-org/SDL/blob/release-3.4.2/src/render/SDL_render.c) | Native target/clip state changes, command queue failures, texture updating and negative clip dimensions |
| [SDL texture creation](https://wiki.libsdl.org/SDL3/SDL_CreateTexture), [updating](https://wiki.libsdl.org/SDL3/SDL_UpdateTexture), [locking](https://wiki.libsdl.org/SDL3/SDL_LockTexture) | Undefined initial pixels, pixel format/pitch requirements and streaming-only locking |
| [SDL 3.4.2 OpenGL renderer](https://github.com/libsdl-org/SDL/blob/release-3.4.2/src/render/opengl/SDL_render_gl.c), [Direct3D11 renderer](https://github.com/libsdl-org/SDL/blob/release-3.4.2/src/render/direct3d11/SDL_render_d3d11.c) | Direct update and lock/unlock paths; source does not establish a universal speed advantage for locking supplied pixel data |
| [SDL blend equations](https://wiki.libsdl.org/SDL3/SDL_BlendMode), [clear semantics](https://wiki.libsdl.org/SDL3/SDL_RenderClear) | Premultiplied RGB composition and clearing independently of clipping |

## Inferred choices for review

These recommendations complete details the discussions did not fully fix. They are proposed behavior, not claims of prior approval.

| Choice | Recommendation and reason |
|---|---|
| Allocator's temporary-storage coverage | Use it for internal C-string copies too, so explicit allocation selection consistently covers NGDK-owned Odin memory. Caller-owned outputs retain their own contract. |
| Private allocator location | Add one field to existing `Runtime`, rather than introducing another state object or per-resource allocator fields. |
| Upload signature | One `region: Maybe(sdl.Rect) = nil` parameter supports whole and partial updates without forwarding overload bodies or an empty-rectangle sentinel. |
| Raw texture access and upload | `.STATIC` plus direct `UpdateTexture` for already supplied pixel data; support compatible native textures regardless of access mode. This is not a measured performance conclusion. |
| Source slice length | Require at least the region's pixel count; ignore surplus elements instead of rejecting usable storage. |
| Zero-area uploads | Quietly return `true`, extending the established successful no-op behavior for empty textures to empty update regions. |
| Invalid upload arguments | Treat incompatible format, invalid region, insufficient pixels and unrepresentable native pitch as programming errors at the raw-memory boundary. |
| Texture initialization | Preserve SDL's undefined initial contents; require callers to upload or clear before sampling instead of allocating an implicit blank image. |
| Font stream ownership | Memory fonts borrow the stream through SDL_ttf and own it explicitly in `Font`, alongside copied bytes. This gives one cleanup order across successful and failed construction. |
| Clip capacity and storage | Thirty-two fixed entries, each holding the previous rectangle and enabled flag; one target snapshot for all active scopes. |
| Clip dimensions | Reject negative width/height and allow zero, because SDL otherwise interprets negative dimensions as disabling clipping. |
| Target selection under a clip | Allow selecting the saved owner; reject selecting a different target. Query the actual native target at scope boundaries rather than policing every draw. |
| State-selection failure | Report and exit if native target or clip establishment fails. SDL can have changed its recorded state already, and the void scope/selection operations cannot promise a reliable result. |
