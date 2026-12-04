# system

Clipboard text and opening URLs through the operating system.

All procedures on this page belong to the `ngdk` package (imported as `gd` in signatures).

## Procedures

**Clipboard**
* [`clipboard_has_text`](#clipboard_has_text)
* [`clipboard_get_text`](#clipboard_get_text)
* [`clipboard_set_text`](#clipboard_set_text)

**URLs**
* [`open_url`](#open_url)

## Clipboard

### clipboard_has_text

```odin
gd.clipboard_has_text() -> bool
```

Returns whether the clipboard contains nonempty text.

---

### clipboard_get_text

```odin
gd.clipboard_get_text(allocator: mem.Allocator = context.allocator) -> string
```

Returns a copy of the clipboard text, or an empty string if no text could be retrieved.

#### Ownership

The returned allocation belongs to the caller. Release it with the allocator supplied to this procedure, which defaults to `context.allocator`. Unlike `text_input`, this is not a borrowed string.

---

### clipboard_set_text

```odin
gd.clipboard_set_text(text: string)
```

Sets the clipboard's text content. An empty string clears it. Reports a diagnostic on failure.

## URLs

### open_url

```odin
gd.open_url(url: string)
```

Requests that a URL be opened in the system's associated application. Reports a diagnostic if the request fails; it does not wait for the external application to finish.
