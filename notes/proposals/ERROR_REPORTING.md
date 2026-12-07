# Contextual error reporting

**Status:** implemented in `ngdk/`, with the error policy and runtime reference updated. Incorporates the accepted standard-heap allocator refinement.

Based on [eerd.pdf](C:/Users/theja/Desktop/eerd.pdf), the current [source](../../ngdk/), [AGENTS.md](../../AGENTS.md), [error conventions](../../docs/error%20conventions.md) and [review checklist](../../docs/review%20checklist.md).

## Contract

An error reported by NGDK has one complete diagnostic. Publish it to SDL's error storage and print that same message to stderr.

Use this wording:

```text
ngdk: <failed operation and relevant inputs>: <reason>
```

For example:

```text
ngdk: could not load texture 'player.png': <native reason>
ngdk: could not load font 'menu.ttf' at size 18: <native reason>
ngdk: could not resize window to 1280x720: <native reason>
```

The reason can be part of the operation description when there is no separate underlying failure, as with an invalid mouse-button number. Include paths, dimensions, codepoints or other existing inputs where they help explain the failure. Procedure names are not required.

Retain the existing decisions about which failures are checked, which operations return an empty resource, which commands abandon their work and which failures terminate. This refinement changes how an existing diagnostic is composed, published and printed.

## State and public surface

Use SDL's existing error storage. Add no NGDK error field or retained formatting buffer.

`get_error()` remains:

```odin
get_error :: proc() -> string {
	return string(sdl.GetError())
}
```

After an NGDK-reported failure, it exposes the complete `ngdk:` diagnostic. Direct SDL calls share the same storage and can replace it with a native message.

Keep the current retrieval rules:

- The result borrows SDL's storage. Copy it if it must survive later calls.
- A later call can replace the message, including during an operation that ultimately succeeds.
- Successful operations do not deliberately clear the message.
- A nonempty message is not a success/failure indicator.

There are no new public procedures, success flags or error types.

## `report_error` in `ngdk/ngdk.odin`

Place one private procedure in the existing Diagnostics section, before `get_error`.

```odin
// Publish and print one diagnostic, formatting borrowed native reasons before replacing SDL's storage.
@(private)
report_error :: proc(format: string, args: ..any) {
	allocator := runtime.heap_allocator()
	body := fmt.caprintf(format, ..args, allocator = allocator)
	defer delete(body, allocator)

	sdl.SetError("ngdk: %s", body)
	fmt.eprintln(sdl.GetError())
}
```

It receives an Odin format string and arguments, formats the variable message body into an independently owned C string, publishes the prefixed message, prints the stored result and releases the local string. It returns normally. Return values, cleanup and `os.exit(1)` remain explicit at the call sites.

Printing `sdl.GetError()` after publication ensures stderr uses the actual stored message. The stored diagnostic has no added trailing newline; `eprintln` supplies the output newline.

Import `base:runtime` in `ngdk.odin` for Odin's [standard heap allocator](C:/code/tools/Odin/base/runtime/heap_allocator.odin:6). Pass that allocator explicitly to [fmt.caprintf](C:/code/tools/Odin/core/fmt/fmt.odin:400) and `delete`. This keeps diagnostic formatting independent of a caller's exhausted arena, panic allocator or allocator without individual frees, and independent of NGDK's resource allocator.

The formatted C string is call-local storage. SDL retains its own copy; no additional allocator state or frame reset is required. This does not introduce a recovery system for exhaustion of the standard heap itself.

### Independent formatting is necessary

Do not interpolate a borrowed `sdl.GetError()` result directly into `sdl.SetError`. SDL 3.4.2 formats into the same error buffer that `GetError` can return, and may resize it while doing so. [SDL error implementation](https://github.com/libsdl-org/SDL/blob/release-3.4.2/src/SDL_error.c#L36)

This call is safe:

```odin
report_error("could not load texture '%s': %s", path, sdl.GetError())
```

The native reason is consumed while building `body`, before the helper replaces SDL's storage. The fixed native format `"ngdk: %s"` then reads only that independent C string. It adds the constant prefix without another formatting allocation. Formatted content is never used as SDL's format string.

`SetError` returns false by convention. Do not treat that return value as a publication-success flag or add another error branch around it.

## Reporting sites and cause-only failures

### Native failure at the reporting site

Replace the existing contextual `eprint` call with `report_error`, passing the native reason immediately after the failed native operation:

```odin
texture := image.LoadTexture(SDL_Renderer, path_c)
if texture == nil {
	report_error("could not load texture '%s': %s", path, sdl.GetError())
}
return texture
```

Keep the existing failure check and control flow. Do not query a native reason before the operation has actually failed, or add checks for native failures already excluded by established preconditions.

### Failure originating in NGDK

Supply the actual local reason. For example, the texture-path allocation branch can report directly:

```odin
report_error("could not load texture '%s': could not allocate memory for its path (%v)", path, allocation_error)
```

That replaces the local `SetError` followed by a separate contextual print. There is no reason to append the previous SDL message to an Odin allocation failure. Formatting the allocator error with `%v` follows the existing diagnostics elsewhere in the package.

The unsupported-glyph-image branch likewise reports its own explanation directly, without first setting a separate reason at the same reporting site.

### Private routines that supply a cause to their caller

`font_create` currently returns nil after setting a reason for its caller. Its callers know whether the resource came from a file, encoded bytes or the built-in font. They provide the useful load context and report once.

Keep that division:

1. `font_create` performs its existing cleanup and sets an unprefixed cause through `sdl.SetError`.
2. It returns nil without printing.
3. The loader or initialization path calls `report_error` with its context and that cause.

Do not replace those cause-only `SetError` calls with `report_error`. Doing so would print prematurely and then wrap a published diagnostic again at the caller. No second set-only helper or additional failure result is needed.

Layout and glyph-image failures already stop their dependent work after reporting. Their callers should continue returning or abandoning the draw without printing a second diagnostic.

### Cleanup and message lifetime

Keep cleanup at the operation that owns the resource. An argument borrowed from SDL must remain valid until the helper formats it; the helper's C string remains independent until publication completes.

The current private font-construction allocation failures already clean up before setting their own cause. Preserve that order.

The memory-font loading failure closes an owned `IOFromConstMem` stream before reporting. In SDL 3.4.2, `CloseIO` delegates to its close callback; the unmodified memory stream's callback releases its storage without clearing the error. Retain this existing cleanup order rather than adding an unnecessary error-string copy. Include this path in the focused implementation check. [Memory-stream close](https://github.com/libsdl-org/SDL/blob/release-3.4.2/src/io/SDL_iostream.c#L793), [CloseIO](https://github.com/libsdl-org/SDL/blob/release-3.4.2/src/io/SDL_iostream.c#L1153)

The final `delete(body)` is an Odin allocation release. SDL retains its own copy of the published diagnostic.

## Existing behavior to preserve

| Existing path | Refinement |
|---|---|
| Resource acquisition reports and returns nil | Report through the helper, retaining the same nil result. |
| Ordinary command or draw reports and returns | Report through the helper, retaining the same return and state behavior. |
| Terminal operational failure reports and exits | Call the helper, then keep the explicit `os.exit(1)`. |
| Invalid mouse-button query reports and returns a zero mask | Use the helper and retain the zero mask and resulting false query. |
| Private font construction supplies a cause | Keep an unprefixed `SetError`; the caller publishes and prints the complete diagnostic. |
| `ensure` or `panic` enforces an earned invariant | Keep the existing check and panic behavior, outside this helper. |
| Supported empty resource is consumed | Keep the existing no-op without another diagnostic. |

Route all existing ordinary stderr error reports through the helper, including startup failures and the nonfatal mouse-button diagnostic. This does not add new reporting sites, argument guards or recovery behavior.

## Source changes

| File | Work |
|---|---|
| `ngdk.odin` | Add `report_error`; migrate startup and operational diagnostics; clarify the borrowed `get_error` comment. |
| `graphics.odin` | Migrate texture loading/creation/upload, render-target, clipping and draw diagnostics. Remove same-site set-then-print sequences. |
| `text.odin` | Migrate font loading, glyph acquisition/upload, geometry and DPI-resize reports. Retain cause-only publication in `font_create`. |
| `input.odin` | Migrate invalid mouse-button, committed-text allocation and text-input activation reports. |
| `window.odin` | Migrate DPI, icon, cursor and window-operation reports. |
| `system.odin` | Migrate clipboard and URL reports, including their local allocation failures. |

Keep the current file boundaries, procedure ordering and state. Remove imports that become unused after migration; retain `fmt` where it still formats private causes or implements the reporter.

Call-site format strings omit `ngdk:` and normally omit procedure names. Keep native reasons unchanged. Use the existing input values; do not add retained asset-path metadata solely for diagnostics.

## Policy and reference changes

Update `docs/error conventions.md` to establish the complete diagnostic as the shared published and printed message. Replace the current rule that only stderr gains operation and input context. Document the reporter, independent formatting, cause-only private failures and reporting once at the appropriate boundary.

Update the `get_error` entry in `docs/ref/runtime.md` and its source comment to describe the complete NGDK diagnostic when NGDK reports a failure, while retaining the shared-storage and borrowed-lifetime rules. Direct SDL errors may still have native wording.

The private reporter does not become an API-reference entry. Leave the implementation record and unrelated proposals unchanged.

## Implementation verification

Check the library and rebuild the existing hello executable after implementation. Visually review each migrated failure branch and its surrounding control flow.

Use temporary calls in the existing example to verify:

- A missing texture or font returns nil and exposes the same contextual message through stderr and `get_error()`.
- Invalid encoded font bytes retain the native reason after stream cleanup.
- A diagnosed invalid mouse button replaces an old SDL error with its own explanation, without appending that unrelated reason or changing query behavior.
- A message containing percent characters survives as literal diagnostic content.

Inspect the migration for duplicate prefixes, repeated reporting and new error-state clearing. Restore the example, remove scratch output and rebuild its normal executable. No test suite or separate harness is part of this refinement.

### Verification completed

The library check and hello example build pass. Temporary calls in the existing example verified five printed and retrieved diagnostics matched exactly: missing texture and font files, invalid encoded font data, an invalid mouse button and a long missing-file path. The longest message contained 2,923 characters; percent signs were preserved.

The missing-texture report also completed with the caller's panic allocator active. The invalid-font diagnostic preserved the independently captured native reason through stream cleanup. Direct SDL error replacement and retention of an owned copy behaved as documented.

The original example source was restored, its executable rebuilt, and the scratch executable and output removed.

## Inferred implementation choices

1. Select Odin's standard heap allocator locally for the call-local message body, passing it explicitly to both `fmt.caprintf` and `delete`. This incorporates the accepted allocator refinement after review. Persistent resource allocation continues following `Runtime.allocator`; no additional allocator configuration or diagnostic-allocation recovery system is introduced.
2. Materialize all variable content before publication, then add the fixed prefix with `sdl.SetError("ngdk: %s", body)`. This is the smaller alias-safe form of the PDF's separately formatted message followed by a literal-format `SetError` call; the diagnostic contract is identical.
3. Include the existing invalid mouse-button diagnostic in the shared publication convention while preserving its current nonfatal behavior.
4. Retain private cause-only `SetError` calls where the current caller supplies context and reports once. Publication of the complete diagnostic occurs before the public operation returns failure.
