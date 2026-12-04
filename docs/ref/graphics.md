# graphics

Texture resources, drawing state, transforms, coordinate conversion, and frame presentation.

## Procedures

**Drawing State**

* [`set_draw_color`](#set_draw_color)
* [`set_draw_blend_mode`](#set_draw_blend_mode)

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
* [`destroy_texture`](#destroy_texture)

**Texture Drawing**

* [`draw_texture`](#draw_texture)
* [`draw_texture_region`](#draw_texture_region)

**Clearing and Presentation**

* [`render_clear`](#render_clear)
* [`render_present`](#render_present)

## Drawing State

Tint and blend mode apply to texture and [text drawing](text.md#text-drawing) and persist until changed. The initial tint is opaque white; the initial blend mode is `sdl.BLENDMODE_BLEND`.

### set_draw_color

```odin
set_draw_color(color: sdl.Color)
```

Sets the RGBA tint for subsequent texture and text draws, with components from 0 to 255. Native texture color and alpha modulation do not affect these draws.

### set_draw_blend_mode

```odin
set_draw_blend_mode(mode: sdl.BlendMode)
```

Sets blending for subsequent texture and text draws. Drawing applies this mode to the native textures and leaves it there.

## Transforms

Translation, rotation and scaling accumulate in the current coordinate space, so order matters. Root changes persist across frames. A scope saves only the transform; color, blend mode and font settings are independent.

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

These conversions include both the current transform and SDL's drawing-to-window mapping. Window coordinates match those returned by [`mouse_position`](input.md#mouse_position).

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
load_texture(path: string) -> ^sdl.Texture
```

Loads an image file using the current [default texture filter](runtime.md#set_default_texture_filter). Returns `nil` on failure. Release it early with [`destroy_texture`](#destroy_texture), or leave it for shutdown.

### destroy_texture

```odin
destroy_texture(texture: ^sdl.Texture)
```

Releases a texture. Passing `nil` has no effect. Do not use the pointer after destruction.

## Texture Drawing

Draws use the current transform, tint and blend mode. `pos` is a two-component position in local drawing coordinates. `scale` and `origin` accept a scalar for both axes or a two-component vector. Rotation is in radians.

`origin` is a fraction of the unscaled texture or region size: `{0, 0}` is the top-left, `0.5` is the center, and `{1, 1}` is the bottom-right. It determines the point placed at `pos` and the rotation pivot.

### draw_texture

```odin
draw_texture(texture: ^sdl.Texture, pos: [2]f32, scale: [2]f32 = 1, rotation: f32 = 0, origin: [2]f32 = 0)
```

Draws the full texture at `pos`. A `nil` texture is ignored.

For example, draw at twice the size with the texture's center at `pos`:

```odin
gd.draw_texture(texture, pos, 2, origin = 0.5)
```

### draw_texture_region

```odin
draw_texture_region(texture: ^sdl.Texture, src: sdl.Rect, pos: [2]f32, scale: [2]f32 = 1, rotation: f32 = 0, origin: [2]f32 = 0)
```

Draws a rectangular region of a texture at `pos`. `src` is a rectangle in whole texture pixels. Scale and origin are relative to the source region's size. A `nil` texture is ignored.

## Clearing and Presentation

### render_clear

```odin
render_clear(color: sdl.Color)
```

Clears the entire current render target to `color`, independently of the current transform and tint.

### render_present

```odin
render_present()
```

Presents the rendered frame in the window. Call after drawing the frame; this is separate from `update`.
