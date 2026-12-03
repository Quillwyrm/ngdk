package ngdk

import "core:c"
import "core:fmt"
import "core:strings"
import sdl "vendor:sdl3"


// Clipboard ====================================================================================

//# clipboard_has_text() -> bool  
// True if the clipboard contains nonempty text.
clipboard_has_text :: proc() -> bool {
	return sdl.HasClipboardText()
}

//# clipboard_get_text(allocator: mem.Allocator = context.allocator) -> string  
// Return a copy of the clipboard text, or an empty string if no text could be retrieved.
// Free the result with the same allocator.
clipboard_get_text :: proc(allocator := context.allocator) -> string {
	native_text := sdl.GetClipboardText()
	if native_text == nil {
		fmt.eprintln("ngdk.clipboard_get_text: could not retrieve clipboard text:", sdl.GetError())
		return ""
	}
	defer sdl.free(cast(rawptr)native_text)

	text, allocation_error := strings.clone_from_cstring(cstring(native_text), allocator)
	if allocation_error != nil {
		reason, _ := fmt.enum_value_to_string(allocation_error)
		sdl.SetError("Could not allocate memory for a copy of clipboard text (%.*s)", c.int(len(reason)), raw_data(reason))
		fmt.eprintln("ngdk.clipboard_get_text:", sdl.GetError())
		return ""
	}
	return text
}

//# clipboard_set_text(text: string)  
// Set the clipboard's text content. Empty text clears it.
clipboard_set_text :: proc(text: string) {
	text_c, allocation_error := strings.clone_to_cstring(text)
	if allocation_error != nil {
		fmt.eprintfln("ngdk.clipboard_set_text: could not allocate clipboard text (%v).", allocation_error)
		return
	}
	defer delete(text_c)

	if !sdl.SetClipboardText(text_c) {
		fmt.eprintln("ngdk.clipboard_set_text: could not set clipboard text:", sdl.GetError())
	}
}


// URLs =========================================================================================

//# open_url(url: string)  
// Open a URL in the system's associated application.
open_url :: proc(url: string) {
	url_c, allocation_error := strings.clone_to_cstring(url)
	if allocation_error != nil {
		fmt.eprintfln("ngdk.open_url: could not copy URL '%s' (%v).", url, allocation_error)
		return
	}
	defer delete(url_c)

	if !sdl.OpenURL(url_c) {
		fmt.eprintfln("ngdk.open_url: could not open '%s': %s", url, sdl.GetError())
	}
}
