package ngdk

import "core:os"
import "core:strings"
import sdl "vendor:sdl3"


// Clipboard ------------------------------------------------------------------------------------

// True if the clipboard contains nonempty text.
clipboard_has_text :: proc() -> bool {
	return sdl.HasClipboardText()
}

// Return a copy of the clipboard text, or an empty string if no text could be retrieved.
// Free the result with the same allocator.
clipboard_get_text :: proc(allocator := context.allocator) -> string {
	native_text := sdl.GetClipboardText()
	if native_text == nil {
		report_error("could not get clipboard text: %s", sdl.GetError())
		return ""
	}
	defer sdl.free(cast(rawptr)native_text)

	text, allocation_error := strings.clone_from_cstring(cstring(native_text), allocator)
	if allocation_error != nil {
		report_error("could not allocate memory for clipboard text (%v)", allocation_error)
		return ""
	}
	return text
}

// Set the clipboard's text content. Empty text clears it.
clipboard_set_text :: proc(text: string) {
	text_c, allocation_error := strings.clone_to_cstring(text, Runtime.allocator)
	if allocation_error != nil {
		report_error("could not set clipboard text: could not allocate memory (%v)", allocation_error)
		os.exit(1)
	}
	defer delete(text_c, Runtime.allocator)

	if !sdl.SetClipboardText(text_c) {
		report_error("could not set clipboard text: %s", sdl.GetError())
	}
}


// URLs -----------------------------------------------------------------------------------------

// Open a URL in the system's associated application.
open_url :: proc(url: string) {
	url_c, allocation_error := strings.clone_to_cstring(url, Runtime.allocator)
	if allocation_error != nil {
		report_error("could not open URL '%s': could not allocate memory for its text (%v)", url, allocation_error)
		os.exit(1)
	}
	defer delete(url_c, Runtime.allocator)

	if !sdl.OpenURL(url_c) {
		report_error("could not open URL '%s': %s", url, sdl.GetError())
	}
}
