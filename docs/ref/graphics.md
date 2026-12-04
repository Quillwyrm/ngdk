# graphics

Texture resources, drawing state, transforms, coordinate conversion, and frame presentation.

All procedures on this page belong to the `ngdk` package (imported as `gd` in signatures).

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

Tint and blend mode are shared by texture and [text drawing](text.md#text-drawing). Both persist until changed and are independent of the transform stack. The initial tint is opaque white; the initial blend mode is `sdl.BLENDMODE_BLEND`.

### set_draw_color

```odin
gd.set_draw_color(color: sdl.Color)
```

Sets the RGBA tint for subsequent texture and text draws, with components from 0 to 255. This replaces the current tint. It does not change the clear color.

---

### set_draw_blend_mode

```odin
gd.set_draw_blend_mode(mode: sdl.BlendMode)
```

Sets the blend mode applied to subsequent texture and text drawing. Texture drawing also sets the native texture blend mode; the previous native mode is not restored.

## Transforms

Transforms accumulate in the current coordinate space. Each operation is applied relative to the existing space, so order matters. For example, translating and then rotating rotates subsequent drawing around the translated origin. Root changes persist across frames. A scope saves only the transform, not color, blend mode, or font settings.

### transform_begin

```odin
gd.transform_begin()
```

Begins a nested coordinate space inheriting the current transform.

#### Error Cases

At most 32 nested transform scopes may be active. Exceeding the limit is a programming error.

---

### transform_end

```odin
gd.transform_end()
```

Restores the transform saved by the matching `transform_begin`.

#### Error Cases

Calling this without an active scope is a programming error.

---

### transform_reset

```odin
gd.transform_reset()
```

Resets the current transform to identity without changing its saved parent. This does not reset SDL renderer coordinate settings.

---

### transform_translate

```odin
gd.transform_translate(offset: [2]f32)
```

Translates subsequent drawing by the two-component `offset` in the current coordinate space.

---

### transform_rotate

```odin
gd.transform_rotate(angle: f32)
```

Adds a rotation around the current origin. `angle` is in radians; positive angles rotate clockwise in the usual Y-down drawing space.

---

### transform_scale

```odin
gd.transform_scale(factors: [2]f32)
```

Multiplies the current coordinate scale by `factors`. A scalar applies uniform scaling; a vector scales each axis independently.

## Coordinate Conversion

These procedures account for both the current NGDK transform and SDL's render-to-window coordinate mapping. Window coordinates are not necessarily renderer pixels.

### local_to_window

```odin
gd.local_to_window(point: [2]f32) -> [2]f32
```

Converts a point from the current local drawing coordinates into window coordinates.

---

### window_to_local

```odin
gd.window_to_local(point: [2]f32) -> [2]f32
```

Converts a window position, such as the result of [`mouse_position`](input.md#mouse_position), into the current local drawing coordinates. The current transform must be invertible; a zero scale on either axis prevents a valid inverse.

## Texture Resources

Textures are native SDL resources associated with `SDL_Renderer`. Destroy them explicitly to release them early, or leave them for renderer destruction at shutdown. A destroyed pointer is no longer valid; set it to `nil` yourself if you intend to reuse the variable.

### load_texture

```odin
gd.load_texture(path: string) -> ^sdl.Texture
```

Loads an image file as a native SDL texture using the current default texture filter. Returns `nil` on failure and reports a diagnostic. Release the texture with [`destroy_texture`](#destroy_texture) or leave it for shutdown.

---

### destroy_texture

```odin
gd.destroy_texture(texture: ^sdl.Texture)
```

Releases a texture. Passing `nil` has no effect. Do not use the pointer after destruction.

## Texture Drawing

Draws use the current transform, color and blend mode. `pos` is a two-component position in local drawing coordinates. `scale` may be a scalar for uniform scaling or a two-component vector. Rotation is in radians. `origin` is a fraction of the unscaled texture or region size: `{0, 0}` is the top-left, `0.5` is the center, and `{1, 1}` is the bottom-right. It determines the point placed at `pos` and the rotation pivot.

### draw_texture

```odin
gd.draw_texture(texture: ^sdl.Texture, pos: [2]f32, scale: [2]f32 = 1, rotation: f32 = 0, origin: [2]f32 = 0)
```

Draws the full texture at `pos`, using the current transform, tint and blend mode. A `nil` texture is ignored. NGDK drawing uses its own tint rather than native texture color and alpha modulation.

---

### draw_texture_region

```odin
gd.draw_texture_region(texture: ^sdl.Texture, src: sdl.Rect, pos: [2]f32, scale: [2]f32 = 1, rotation: f32 = 0, origin: [2]f32 = 0)
```

Draws a rectangular region of a texture at `pos`. `src` is an SDL rectangle in texture pixels. Scale and origin are relative to the source region, not the full texture. A `nil` texture is ignored. Native texture color and alpha modulation are not used.

## Clearing and Presentation

### render_clear

```odin
gd.render_clear(color: sdl.Color)
```

Clears the entire current render target to `color`. This does not use the current transform or draw tint, and does not change NGDK's selected tint.

---

### render_present

```odin
gd.render_present()
```

Presents the rendered frame in the window. Call after drawing the frame; this is separate from `update`.
