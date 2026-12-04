# GRAPHICS

## Drawing state

**set_draw_color(color: sdl.Color)**  
Tint subsequent drawing with color, using RGBA components from 0 to 255.

**set_draw_blend_mode(mode: sdl.BlendMode)**  
Set how subsequent draws blend with the pixels already drawn.

## Transforms

**transform_begin()**  
Begin a nested coordinate space that inherits the current transform.

**transform_end()**  
Return to the coordinate space saved by the matching transform_begin.

**transform_reset()**  
Reset the current transform to identity without changing its saved parent.

**transform_translate(offset: [2]f32)**  
Move subsequent drawing by offset in the current coordinate space.

**transform_rotate(angle: f32)**  
Apply another rotation around the current origin, with angle given in radians.

**transform_scale(factors: [2]f32)**  
Multiply the current coordinate scale by factors.

## Coordinate conversion

**local_to_window(point: [2]f32) -> [2]f32**  
Convert a point from the current local coordinates to window coordinates.

**window_to_local(point: [2]f32) -> [2]f32**  
Convert a window position, such as mouse_position(), into the current local coordinates.

## Texture resources

**load_texture(path: string) -> ^sdl.Texture**  
Load an image file as a texture; returns nil on failure. Release it with destroy_texture, or leave it for shutdown.

**destroy_texture(texture: ^sdl.Texture)**  
Release a texture.

## Texture drawing

**draw_texture(texture: ^sdl.Texture, pos: [2]f32, scale: [2]f32 = 1, rotation: f32 = 0, origin: [2]f32 = 0)**  
Draw a texture at pos using the current transform and tint. Rotation is in radians; origin is a fraction of the texture's size.

**draw_texture_region(texture: ^sdl.Texture, src: sdl.Rect, pos: [2]f32, scale: [2]f32 = 1, rotation: f32 = 0, origin: [2]f32 = 0)**  
Draw a rectangular region of texture at pos, with src measured in texture pixels. Rotation is in radians; origin is a fraction of the region's size.

## Clearing and presentation

**render_clear(color: sdl.Color)**  
Clear the entire current drawing target to color.

**render_present()**  
Display the rendered frame in the window.

# TEXT

## Font resources

**load_font(path: string, size: f32) -> ^Font**  
Load a font at size points; returns nil on failure. Release it with destroy_font, or leave it for shutdown.

**destroy_font(font: ^Font)**  
Release a font and its cached glyphs. If selected, restore the built-in font.

## Font selection and spacing

**set_font(font: ^Font)**  
Select the font for drawing and for queries that omit a font. Pass nil to restore the built-in font.

**set_text_alignment(alignment: ttf.HorizontalAlignment)**  
Set how lines align within a text block.

**set_letter_spacing(spacing: f32)**  
Set additional horizontal spacing between characters, before scaling.

**set_line_spacing(spacing: f32)**  
Set additional vertical spacing between lines, before scaling.

## Text drawing

**draw_text(text: string, pos: [2]f32, scale: [2]f32 = 1, rotation: f32 = 0, origin: [2]f32 = 0)**  
Draw UTF-8 text at pos using the selected font. Rotation is in radians; origin is a fraction of the complete text block's size.

**draw_text_wrap(text: string, pos: [2]f32, width: f32, scale: [2]f32 = 1, rotation: f32 = 0, origin: [2]f32 = 0)**  
Draw UTF-8 text wrapped to a positive width before scaling, using the selected font. Rotation is in radians; origin is a fraction of the complete text block's size.

## Text measurement

**measure_text(text: string, font: ^Font = nil) -> [2]f32**  
Return the text's advance width and layout height before scaling.

**measure_text_wrap(text: string, width: f32, font: ^Font = nil) -> [2]f32**  
Return the supplied positive width and the text's layout height before scaling.

**measure_text_fit(text: string, width: f32, font: ^Font = nil) -> (fit_width: f32, byte_count: int)**  
Return the advance and UTF-8 byte count of the first line's prefix that fits width.

## Font metrics and glyph queries

**font_height(font: ^Font = nil) -> int**  
Return the font's height in pixels.

**font_ascent(font: ^Font = nil) -> int**  
Return the distance above the baseline in pixels.

**font_descent(font: ^Font = nil) -> int**  
Return the distance below the baseline in pixels, normally negative.

**font_line_skip(font: ^Font = nil) -> int**  
Return the font's normal distance between text baselines, in pixels.

**font_has_glyph(codepoint: rune, font: ^Font = nil) -> bool**  
Return whether the font contains codepoint.

**glyph_metrics(codepoint: rune, font: ^Font = nil) -> (min_x: int, max_x: int, min_y: int, max_y: int, advance: int)**  
Return the glyph's native bounds and horizontal advance in pixels. Bounds are relative to the baseline, with Y increasing upward.

# INPUT

## Keyboard

**key_down(key: Keycode) -> bool**  
True while key is held, as of the last update.

**key_pressed(key: Keycode) -> bool**  
True if key was pressed during the last update, excluding automatic repeats.

**key_released(key: Keycode) -> bool**  
True if key was released during the last update.

**key_repeated(key: Keycode) -> bool**  
True if key received an automatic repeat during the last update.

## Mouse

**mouse_down(button: int) -> bool**  
True while button is held. Buttons: 1 left, 2 right, 3 middle.

**mouse_pressed(button: int) -> bool**  
True if button was pressed during the last update. Buttons: 1 left, 2 right, 3 middle.

**mouse_released(button: int) -> bool**  
True if button was released during the last update. Buttons: 1 left, 2 right, 3 middle.

**mouse_position() -> [2]f32**  
Return the mouse position relative to the window as {x, y}. Use window_to_local to convert it into the current local drawing coordinates.

**mouse_wheel_delta() -> [2]f32**  
Return scroll movement from the last update as {horizontal, vertical}.

## Text input

**start_text_input() -> bool**  
Start collecting UTF-8 text for text_input; returns false on failure.

**stop_text_input()**  
Stop collecting text input.

**text_input() -> string**  
Return the UTF-8 text collected during the last completed update. Copy the string to keep it beyond the next update.

# WINDOW

## Window properties

**window_size() -> [2]int**  
Return the client-area size as {width, height} in window coordinates.

**window_position() -> [2]int**  
Return the window's desktop position as {x, y}.

## Window state

**window_is_focused() -> bool**  
True if the window has keyboard focus.

**window_is_minimized() -> bool**  
True if the window is minimized.

**window_is_maximized() -> bool**  
True if the window is maximized.

**window_is_fullscreen() -> bool**  
True if the window is fullscreen.

**window_is_resizable() -> bool**  
True if the user can resize the window.

**window_is_bordered() -> bool**  
True if the window border and title bar are enabled.

**window_is_visible() -> bool**  
True if the window is not hidden.

## Window transitions

**window_moved() -> bool**  
True if the window moved during the last update.

**window_resized() -> bool**  
True if the window was resized during the last update.

**window_focus_gained() -> bool**  
True if the window gained keyboard focus during the last update.

**window_focus_lost() -> bool**  
True if the window lost keyboard focus during the last update.

**window_minimized() -> bool**  
True if the window became minimized during the last update.

**window_maximized() -> bool**  
True if the window became maximized during the last update.

**window_restored() -> bool**  
True if the window was restored during the last update.

## Window control

**set_window_size(size: [2]int)**  
Request a client-area size of {width, height} in window coordinates.

**set_window_position(pos: [2]int)**  
Request a desktop position of {x, y}.

**set_window_title(title: string)**  
Set the window title from UTF-8 text.

**set_window_icon(path: string)**  
Load and apply a window icon from an image file.

**set_window_fullscreen(enabled: bool)**  
Switch between fullscreen and windowed modes.

**set_window_bordered(enabled: bool)**  
Enable or disable the window border and title bar.

**set_window_resizable(enabled: bool)**  
Allow or prevent resizing by the user.

**maximize_window()**  
Maximize the window. The window must be resizable.

**minimize_window()**  
Minimize the window.

**restore_window()**  
Restore the window from a minimized or maximized state.

**show_window()**  
Show the window.

**hide_window()**  
Hide the window.

## Cursor control

**set_cursor(shape: sdl.SystemCursor)**  
Select the mouse cursor shape.

**show_cursor()**  
Show the mouse cursor.

**hide_cursor()**  
Hide the mouse cursor.

**cursor_is_visible() -> bool**  
True if the mouse cursor is set to be shown.

# SYSTEM

## Clipboard

**clipboard_has_text() -> bool**  
True if the clipboard contains nonempty text.

**clipboard_get_text(allocator: mem.Allocator = context.allocator) -> string**  
Return a copy of the clipboard text, or an empty string if no text could be retrieved. Free the result with the same allocator.

**clipboard_set_text(text: string)**  
Set the clipboard's text content. Empty text clears it.

## URLs

**open_url(url: string)**  
Open a URL in the system's associated application.

# TYPES AND NATIVE HANDLES

**Font**  
A fixed-size font with cached glyph metrics and images.

**Keycode**  
Logical keys used by the input queries.

## Native handles

**SDL_Window: ^sdl.Window**  
Borrowed native window handle for direct SDL calls.

**SDL_Renderer: ^sdl.Renderer**  
Borrowed native renderer handle for direct SDL calls.

# RUNTIME

## Startup and shutdown

**init(title: string, window_size: [2]int, window_flags: sdl.WindowFlags = {})**  
Open a window and initialize drawing, text, input and timing. Exit if initialization fails.

**shutdown()**  
Close the window, release owned resources and shut down SDL.

## Frame coordination

**update() -> bool**  
Update input, window events and frame timing. Return true to continue, or false when quitting.

**delta_time() -> f32**  
Return elapsed seconds between update starts.

**request_quit()**  
Request that update return false, unless the quit handler cancels.

## Renderer defaults

**set_vsync(enabled: bool)**  
Enable or disable synchronization with the display's refresh rate (VSync).

**set_default_texture_filter(mode: sdl.ScaleMode)**  
Set filtering for subsequently created textures.

## Handlers

**set_event_handler(handler: proc(event: ^sdl.Event))**  
Register a callback for each SDL event processed by update; the event is borrowed for the call. Pass nil to remove the callback.

**set_quit_handler(handler: proc() -> bool)**  
Register a callback that returns true to allow quitting or false to cancel. Pass nil to accept quit requests automatically.

## Errors

**get_error() -> string**  
Return the current error message. Copy the string to retain it across later calls.
