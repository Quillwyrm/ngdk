# system

Clipboard text and opening URLs through the operating system.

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
clipboard_has_text() -> bool
```

Returns whether the clipboard contains nonempty text.

### clipboard_get_text

```odin
clipboard_get_text(allocator: mem.Allocator = context.allocator) -> string
```

Returns a copy of the clipboard text, or an empty string if no text could be retrieved.

A failed copy allocation reports a diagnostic and returns an empty string.

#### Ownership

The caller owns the string. Release it with the allocator passed to this procedure.

### clipboard_set_text

```odin
clipboard_set_text(text: string)
```

Sets the clipboard's text content. An empty string clears it.

## URLs

### open_url

```odin
open_url(url: string)
```

Requests that a URL be opened in the system's associated application. Returns without waiting for that application to finish.
