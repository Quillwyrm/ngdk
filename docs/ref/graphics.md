# graphics

Textures, rectangles, render targets, clipping, drawing state, transforms, coordinate conversion, and frame presentation.

## Type Index

* [`Color`](#color)
* [`Texture`](#texture)

## Procedures

**Drawing State**

* [`set_draw_color`](#set_draw_color)
* [`set_draw_blend_mode`](#set_draw_blend_mode)
* [`set_pixel_snapping`](#set_pixel_snapping)

**Transforms**

* [`transform_begin`](#transform_begin)
* [`transform_end`](#transform_end)
* [`transform_reset`](#transform_reset)
* [`transform_translate`](#transform_translate)
* [`transform_rotate`](#transform_rotate)
* [`transform_scale`](#transform_scale)

**Coordinate Conversion**

* [`local_to_window`](#local_to_window)
* [`window_to_local`](#window_to_local)

**Texture Resources**

* [`load_texture`](#load_texture)
* [`create_texture`](#create_texture)
* [`update_texture`](#update_texture)
* [`destroy_texture`](#destroy_texture)

**Render Targets**

* [`set_render_target`](#set_render_target)

**Clipping**

* [`clip_begin`](#clip_begin)
* [`clip_end`](#clip_end)

**Shape Drawing**

* [`draw_rect`](#draw_rect)

**Texture Drawing**

* [`draw_texture`](#draw_texture)
* [`draw_texture_region`](#draw_texture_region)

**Clearing and Presentation**

* [`render_clear`](#render_clear)
* [`render_present`](#render_present)

## Types

### Color

```odin
Color :: sdl.Color
```

A native SDL RGBA color with components from 0 to 255. Use `gd.Color` in application declarations.

### Texture

```odin
Texture :: sdl.Texture
```

A native SDL texture. Resource operations use `^Texture`; pointers can also be passed directly to SDL.

## Drawing State

Drawing color and blend mode apply to rectangles, textures and [text drawing](text.md#text-drawing) and persist until changed. The initial color is opaque white; the initial blend mode is `sdl.BLENDMODE_BLEND`.

### set_draw_color

```odin
set_draw_color(color: Color)
```

Sets the fill color for rectangles and the tint for texture and text draws, with RGBA components from 0 to 255. Native texture color and alpha modulation do not affect these draws.

### set_draw_blend_mode

```odin
set_draw_blend_mode(mode: sdl.BlendMode)
```

Sets blending for subsequent rectangle, texture and text draws. Drawing applies this mode to the native renderer or texture and leaves it there.

Custom blend modes depend on renderer support. If applying the mode fails, drawing reports a diagnostic and stops that draw.

### set_pixel_snapping

```odin
set_pixel_snapping(enabled: bool)
```

Enables pixel snapping for rectangle, texture and text drawing. Disabled initially. Text also has a [separate setting](text.md#set_text_pixel_snapping), enabled initially; text snaps when either setting is enabled.

Snaps each texture or rectangle's transformed local top-left to the active target's physical pixel grid, after applying its origin and transforms. Text snaps each line independently. Application positions, dimensions and transforms are preserved. Coordinate conversions continue to use the unsnapped transform.

Snapping applies under rotation and scaling, but does not make arbitrary transformed geometry pixel-perfect. Filtering remains independent. For pixel-art placement:

```odin
gd.set_default_texture_filter(.NEAREST)
gd.set_pixel_snapping(true)
```

## Transforms

Translation, rotation and scaling accumulate in the current coordinate space, so order matters. Root changes persist across frames. A scope saves only the transform; color, blend mode, snapping and font settings are independent.

Translating before scaling keeps the local origin at `{320, 180}` in the parent space and draws at twice the scale:

```odin
gd.transform_begin()
gd.transform_translate({320, 180})
gd.transform_scale(2)
gd.draw_texture(texture, {0, 0})
gd.transform_end()
```

### transform_begin

```odin
transform_begin()
```

Begins a nested coordinate space inheriting the current transform.

#### Error Cases

At most 32 nested transform scopes may be active. Exceeding the limit is a programming error.

### transform_end

```odin
transform_end()
```

Restores the transform saved by the matching `transform_begin`.

#### Error Cases

Calling this without an active scope is a programming error.

### transform_reset

```odin
transform_reset()
```

Resets the current transform to identity. Ending the scope still restores its parent.

### transform_translate

```odin
transform_translate(offset: [2]f32)
```

Translates subsequent drawing by the two-component `offset` in the current coordinate space.

### transform_rotate

```odin
transform_rotate(angle: f32)
```

Adds a rotation around the current origin. `angle` is in radians; positive angles rotate clockwise in the usual Y-down drawing space.

### transform_scale

```odin
transform_scale(factors: [2]f32)
```

Multiplies the current coordinate scale by `factors`. A scalar applies uniform scaling; a vector scales each axis independently.

## Coordinate Conversion

These conversions include the current transform and the window's SDL viewport, render scale and logical presentation. Window coordinates match [`window_size`](window.md#window_size) and [`mouse_position`](input.md#mouse_position): DPI-independent units by default, or physical pixels when automatic DPI handling is disabled.

Selecting a texture target does not change this window mapping. The conversions do not account for where that texture is later drawn in the window.

### local_to_window

```odin
local_to_window(point: [2]f32) -> [2]f32
```

Converts a point from the current local drawing coordinates into window coordinates.

### window_to_local

```odin
window_to_local(point: [2]f32) -> [2]f32
```

Converts a window position into the current local drawing coordinates. A transform with zero scale on either axis cannot be reversed.

## Texture Resources

Textures are native SDL resources associated with [`SDL_Renderer`](runtime.md#sdl_renderer). Remaining textures are released at shutdown.

### load_texture

```odin
load_texture(path: string) -> ^Texture
load_texture(data: []u8) -> ^Texture
```

Loads an image file or encoded image bytes using the current [default texture filter](runtime.md#set_default_texture_filter). Returns `nil` on failure. Release it early with [`destroy_texture`](#destroy_texture), or leave it for shutdown.

The byte slice is borrowed only during loading and can be released afterward. Use `#load` to embed an image:

```odin
texture := gd.load_texture(#load("assets/player.png"))
```

### create_texture

```odin
create_texture(size: [2]i32, access: sdl.TextureAccess = .STATIC) -> ^Texture
```

Creates an `RGBA32` texture with the selected access mode, using the current default texture filter. `size` is `{width, height}` in whole texture pixels, independently of window DPI. Returns `nil` on failure.

| Access | Pixel writes |
|---|---|
| `.STATIC` (default) | Upload an existing RGBA buffer with `update_texture`. Cannot be locked. |
| `.STREAMING` | Generate RGBA pixels into memory obtained through SDL locking. Also supports `update_texture`. |
| `.TARGET` | Select with `set_render_target` and issue drawing commands. |

```odin
image := gd.create_texture({64, 64})
layer := gd.create_texture({64, 64}, .STREAMING)
target := gd.create_texture({640, 360}, .TARGET)
```

The access argument can also be named, for example `access = .STREAMING`. It selects capabilities at creation; it does not schedule updates. Static textures can still be updated.

Initial pixels are undefined. Initialize the required pixels before sampling the texture. Release it with `destroy_texture`, or leave it for shutdown.

#### Streaming writes

Pass a streaming texture directly to [`sdl.LockTexture`](https://wiki.libsdl.org/SDL3/SDL_LockTexture), fill the returned memory, then call `sdl.UnlockTexture` to apply the changes. The same native texture pointer works with NGDK drawing and destruction.

The lock supplies a pointer to the selected region and a row pitch in bytes. Respect that pitch and initialize every pixel in the locked region; previous contents are not guaranteed. The writable memory is borrowed until unlock. This lets an application generate colours directly without an application-owned RGBA upload buffer.

SDL recommends streaming locks for frequent updates. The actual performance depends on the renderer. See [SDL's update guidance](https://wiki.libsdl.org/SDL3/SDL_UpdateTexture).

### update_texture

```odin
update_texture(texture: ^Texture, pixels: []Color, region: Maybe(sdl.Rect) = nil)
```

Uploads tightly packed RGBA pixels. Omitting `region` updates the full texture; a supplied rectangle selects the destination region in whole texture pixels.

Supply at least one color per pixel in that region, with no gaps between rows. Extra trailing colors are ignored. The slice is borrowed only during the call, and its alpha representation is preserved.

```odin
texture := gd.create_texture({64, 32})
gd.update_texture(texture, pixels)
gd.update_texture(texture, region_pixels, sdl.Rect{16, 8, 32, 16})
```

Compatible native SDL textures are supported, including streaming textures and render targets. The texture must use `sdl.PixelFormat.RGBA32`. Image loading chooses its own format; use `create_texture` when you need a known RGBA32 upload destination.

A `nil` texture or a zero-area region is a no-op. Native upload failure reports a diagnostic.

#### Error Cases

An incompatible format, insufficient pixels, an out-of-bounds region, negative region dimensions or a row too wide for SDL's integer pitch is a programming error.

### destroy_texture

```odin
destroy_texture(texture: ^Texture)
```

Releases a texture. Passing `nil` has no effect. Do not use the pointer after destruction.

## Render Targets

Render targets are native textures that can receive texture and text drawing. They use the same drawing operations and resource lifetime as other textures.

Create a render target through [`create_texture`](#create_texture) with `.TARGET` access:

```odin
target := gd.create_texture({640, 360}, .TARGET)
```

Initial pixels are undefined. Select and clear the target, or draw every required pixel, before sampling it.

Target dimensions remain texture pixels regardless of window DPI. Use [`window_pixel_size`](window.md#window_pixel_size) when the target should match the window's full pixel resolution.

### set_render_target

```odin
set_render_target(texture: ^Texture)
```

Directs subsequent drawing to a render-target texture. Pass `nil` to draw to the window. Transform, tint, blend mode and text settings remain in effect. Each target has its own native viewport, scale, logical presentation and clip state.

End active clipping scopes before selecting a different target. Native target-selection failure reports a diagnostic and exits, because the drawing destination may no longer be reliable.

To save and restore the native target:

```odin
previous_target, _ := sdl.GetRenderTarget(gd.SDL_Renderer).(^gd.Texture)
gd.set_render_target(target)
// Draw into target.
gd.set_render_target(previous_target)
```

### Transparent Targets

Ordinary alpha-blended drawing over transparent black produces premultiplied content. Select premultiplied blending when drawing that result:

```odin
gd.set_render_target(target)
gd.render_clear({0, 0, 0, 0})
// Draw ordinary textures and text with the normal blend mode.
gd.set_render_target(nil)

gd.set_draw_blend_mode(sdl.BLENDMODE_BLEND_PREMULTIPLIED)
gd.set_draw_color({255, 255, 255, 255})
gd.draw_texture(target, {0, 0})
gd.set_draw_blend_mode(sdl.BLENDMODE_BLEND)
```

Tint remains literal RGBA modulation. To fade premultiplied content, reduce all four tint channels together, for example `{128, 128, 128, 128}` for roughly half-opacity white. Restore the appropriate tint and blend mode before drawing ordinary images or text.

## Clipping

Clipping limits rectangle, texture and text drawing to a rectangle. It does not affect `render_clear`.

### clip_begin

```odin
clip_begin(rect: sdl.Rect)
```

Begins a nested clip, intersecting `rect` with any existing native clip. Coordinates are relative to the current SDL viewport and follow SDL's render scale and logical presentation. The drawing transform does not affect the rectangle.

Width and height must be nonnegative. A zero-area clip hides drawing until the scope ends.

#### Error Cases

At most 32 clipping scopes may be active. Negative dimensions, exceeding the nesting limit or changing render targets inside a scope is a programming error. Failure to apply the native clip reports a diagnostic and exits.

### clip_end

```odin
clip_end()
```

Restores the rectangle and enabled state saved by the matching `clip_begin`, including a clip established through direct SDL calls. It does not restore viewport or render-scale changes.

#### Error Cases

Calling without an active scope, or while a different render target is selected, is a programming error. Failure to restore the native clip reports a diagnostic and exits.

## Shape Drawing

### draw_rect

```odin
draw_rect(rect: sdl.FRect, rotation: f32 = 0, origin: [2]f32 = 0)
```

Draws a filled rectangle using the current drawing color, blend mode and transform. `rect.w` and `rect.h` give its dimensions; `rect.x` and `rect.y` place the specified origin. Rotation is in radians.

Origin is a fraction of the rectangle's size: `0` places its top-left at `{rect.x, rect.y}`, while `0.5` places its center there. A scalar origin applies to both axes.

```odin
gd.draw_rect({20, 30, 100, 40})
gd.draw_rect(bounds)
gd.draw_rect({320, 180, 100, 40}, angle, 0.5)
```

Zero dimensions draw nothing. Negative dimensions extend along the corresponding negative local axis.

## Texture Drawing

Draws use the current transform, tint and blend mode. `pos` is a two-component position in local drawing coordinates. `scale` and `origin` accept a scalar for both axes or a two-component vector. Rotation is in radians.

`origin` is a fraction of the unscaled texture or region size: `{0, 0}` is the top-left, `0.5` is the center, and `{1, 1}` is the bottom-right. It determines the point placed at `pos` and the rotation pivot.

### draw_texture

```odin
draw_texture(texture: ^Texture, pos: [2]f32, scale: [2]f32 = 1, rotation: f32 = 0, origin: [2]f32 = 0)
```

Draws the full texture at `pos`. A `nil` texture is ignored.

For example, draw at twice the size with the texture's center at `pos`:

```odin
gd.draw_texture(texture, pos, 2, origin = 0.5)
```

### draw_texture_region

```odin
draw_texture_region(texture: ^Texture, src: sdl.Rect, pos: [2]f32, scale: [2]f32 = 1, rotation: f32 = 0, origin: [2]f32 = 0)
```

Draws a rectangular region of a texture at `pos`. `src` is a rectangle in whole texture pixels. Scale and origin are relative to the source region's size. A `nil` texture is ignored.

## Clearing and Presentation

### render_clear

```odin
render_clear(color: Color)
```

Clears the entire current render target to `color`, independently of clipping, the current transform and tint.

### render_present

```odin
render_present()
```

Presents the rendered frame in the window. Restore the window target first with `set_render_target(nil)`. Call after drawing the frame; this is separate from `update`.

Failure reports a diagnostic and returns.
