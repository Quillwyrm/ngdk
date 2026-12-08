# Texture access proposal

Status: implemented. The current contract is documented in [the graphics reference](../ref/graphics.md#create_texture).

## Purpose

Allow applications to choose how they write a created texture. Before this change, NGDK created static upload textures through `create_texture` and target textures through a separate `create_render_target`. Applications that generate pixels directly, such as PXED expanding palette indices into RGBA colours, also need streaming textures.

Use SDL's existing access enum and native texture type. One creation operation can cover all three access modes without new resource types or retained state.

## Proposed API

```odin
create_texture :: proc(#no_broadcast size: [2]i32, access: sdl.TextureAccess = .STATIC) -> ^Texture {
	texture := sdl.CreateTexture(SDL_Renderer, .RGBA32, access, size.x, size.y)
	if texture == nil {
		report_error("could not create %dx%d %v texture: %s", size.x, size.y, access, sdl.GetError())
	}
	return texture
}
```

Call forms:

```odin
image := gd.create_texture({64, 64})
layer := gd.create_texture({64, 64}, .STREAMING)
target := gd.create_texture({640, 360}, .TARGET)
```

The second argument is positional or named. `access = .STREAMING` has the same meaning as `.STREAMING`. Omitting it selects `.STATIC`, preserving existing `create_texture(size)` calls.

## Access semantics

| Access | Intended writes | Relevant rule |
|---|---|---|
| `.STATIC` | Upload colours from an existing buffer with `update_texture`. | Cannot be locked. Static does not mean immutable. |
| `.STREAMING` | Generate colours into memory obtained through SDL locking. | Also accepts `update_texture`; every locked pixel must be initialized before unlock. |
| `.TARGET` | Select with `set_render_target` and issue drawing commands. | Clear or initialize the required pixels before sampling the result. |

All three are persistent native SDL textures. Access is chosen at creation; it does not schedule updates or change the ordinary texture drawing interface.

The existing guarantees remain: RGBA32 format, whole texture-pixel dimensions, the current default texture filter, and undefined initial pixels. Dimensions are independent of window DPI. Release with `destroy_texture`, or leave the resource for renderer teardown at shutdown.

## Streaming workflow

The application creates through NGDK, locks a region through `sdl.LockTexture`, writes its generated RGBA colours, unlocks through `sdl.UnlockTexture`, and draws through NGDK.

`Texture` aliases `sdl.Texture`, so the same pointer works with both APIs. No conversion or ownership transfer occurs at that boundary.

The lock supplies a pixel pointer and a row pitch measured in bytes. The pointer addresses the selected region. Respect the supplied pitch, initialize the complete locked region, and finish using the borrowed memory before unlocking. Previous texture contents are not guaranteed to be present in that memory.

For PXED, indexed pixels and the palette remain authoritative. Its upload operation expands them directly into the locked memory. NGDK does not acquire palette or brush-preview policy, and PXED does not need an additional application-owned RGBA upload buffer.

SDL recommends locking streaming textures for frequent updates. This proposal does not claim that one upload path is faster on every renderer.

## Consolidate creation

Remove `create_render_target`. Its current implementation only chooses `.TARGET` for the same RGBA32 creation operation. Replace calls and examples with `create_texture(size, .TARGET)`.

Do not retain a compatibility alias. This is a deliberate public API change in the developing library. `set_render_target` remains the separate operation that selects the drawing destination.

An alternative is adding a third named creation procedure, `create_streaming_texture`, beside the existing two. The recommendation is the single creation procedure because the native enum already describes the complete choice and avoids three parallel implementations.

## Failures

Preserve the current resource-acquisition policy: report a native creation failure and return nil. Include the requested access mode and dimensions in the diagnostic.

Use SDL's existing validation. This change does not add argument guards, fallback access modes, retries, or allocation handling. Failed creation publishes no resource.

## Source and documentation changes

1. In `ngdk/graphics.odin`, add the access parameter to `create_texture`, pass it to SDL, update its comment and diagnostic, and remove `create_render_target`.
2. In `docs/ref/graphics.md`, document the parameter, access modes, initialization and native locking workflow. Remove the old target-creation entry and describe target creation through `create_texture` in the render-target section.
3. In `docs/ref/window.md`, change the full-resolution render-target example to `create_texture(gd.window_pixel_size(), .TARGET)`.
4. In `docs/dev/implementation.md`, record the shared creation operation and direct SDL access for streaming writes.
5. Search NGDK source and docs for remaining references to the removed procedure. The current hello example uses the default static call and requires no change.

Texture loading, drawing, `update_texture`, destruction, target selection and internal glyph-atlas creation keep their existing contracts. Glyph atlases explicitly use ARGB8888, so they should not be redirected through an RGBA32-only creation operation.

This proposal does not add lock/unlock wrappers or new public types. The existing native operations already supply the writable-memory contract. Any later abstraction must remove concrete work beyond renaming those calls.

## Verification when implemented

Build the existing hello example with `-vet`, review the changed procedure and surrounding layout, and confirm that source and docs contain no remaining uses of `create_render_target`. No new test framework is warranted for passing an existing SDL enum through the creation call.

## Sources

- Current implementation: [graphics.odin](../../ngdk/graphics.odin).
- [SDL texture access modes](https://wiki.libsdl.org/SDL3/SDL_TextureAccess).
- [SDL texture update guidance](https://wiki.libsdl.org/SDL3/SDL_UpdateTexture).
- [SDL locking contract](https://wiki.libsdl.org/SDL3/SDL_LockTexture).
