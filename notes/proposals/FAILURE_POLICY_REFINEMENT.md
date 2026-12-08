# Allocation failures and native resource ownership

**Status:** implemented in the source, error policy, review checklist and API reference.

Based on [theatre.pdf](C:/Users/theja/Desktop/theatre.pdf), the subsequent discussion, and the current source. Follow [AGENTS.md](../../AGENTS.md), the [review checklist](../../docs/review%20checklist.md) and the [error conventions](../../docs/error%20conventions.md).

## Purpose and reasoning

Remove responsibilities that NGDK does not need to assume: recovery from its own allocation exhaustion, and explicit font-stream ownership solely to compensate for an exceptional SDL_ttf cleanup failure.

The current font constructors roll back partial construction and return nil after Odin allocation failures. Later glyph-cache and drawing-buffer growth already terminate on the same class of failure. Consequently, callers cannot rely on recoverable allocation exhaustion throughout a font's lifetime. Construction is carrying recovery obligations that the rest of the text system does not provide.

Retaining an allocator remains useful. It establishes where internal storage is allocated and how it is released. It does not imply a recoverable memory budget, resource eviction or an ability to continue after that allocator runs out.

The stream decision has a different cause. SDL_ttf already supports automatic stream closing. Explicitly retaining the stream prevents a leak in one internal opening-failure path, but preventing that exceptional dependency leak is not a reliability requirement of this toolkit. Identifying a possible native failure does not, by itself, justify taking ownership of its consequences.

This proposal supersedes the explicit-stream-ownership and recoverable-constructor-allocation guidance in [BITMAP_FONTS.md](BITMAP_FONTS.md). Its bitmap-font behavior remains unchanged. Font-cache optimization remains separate research.

## Failure contract

| Condition | Result |
|---|---|
| Essential initialization fails | Report and exit with status 1, as now. |
| A checked NGDK-owned Odin allocation fails | Report the allocation error and exit with status 1. |
| An asset cannot be loaded or a native resource cannot be acquired during ordinary use | Keep the operation's existing reported failure value, normally nil. |
| A bitmap mapping exceeds the image's complete-cell capacity | Report with loading context and return nil. |
| The caller-owned clipboard-string allocation fails | Keep reporting and returning an empty string. |
| An ordinary native command fails | Keep reporting and returning according to the existing operation's contract. |
| Rumble capabilities cannot be retrieved | Treat rumble as unavailable and return without a separate NGDK diagnostic. |
| Application misuse violates an earned precondition | Keep the existing `ensure` or `panic`. |

The allocation rule includes internal temporary C strings, retained source-byte copies, font records, maps, ownership lists and reusable buffers. Ownership determines the rule, rather than whether an allocation happens inside a public loader or drawing operation.

Native failures keep their existing classification, even if native allocation exhaustion caused them. Do not parse SDL error strings to distinguish native out-of-memory failures from other failures. For example, a failed `ttf.OpenFont` during an ordinary load still reports and returns nil; failure to open the built-in font during initialization remains terminal.

Public procedure signatures remain unchanged. `Font.source_io` is removed from the resource record. Native handles, allocator selection, ordinary resource ownership and shutdown behavior remain available as before.

## Checked allocations and direct control flow

Keep checks that prevent execution from consuming unavailable storage. Change their outcome where they currently attempt recovery. The implementation pattern already exists in input and text:

```odin
font, allocation_error := new(Font, Runtime.allocator)
if allocation_error != nil {
	report_error("could not allocate memory for the font (%v)", allocation_error)
	os.exit(1)
}
```

Use the existing reporter and an explicit exit at the allocation site. Preserve useful diagnostics and the actual allocator error. Do not route terminal failures through `sdl.SetError` merely to have an outer procedure report them. Do not add allocation wrappers, a terminal-error helper, allocator adapters or new package state.

An allocation error does not automatically stop Odin execution. In particular, `append` can append fewer elements after failed growth and return the error. Dropping the check can silently truncate committed input or leave the geometry arrays inconsistent. The selected simplification removes recovery obligations, not detection of unavailable storage. [Installed append implementation](C:/code/tools/Odin/base/runtime/core_builtin.odin:860)

Current empty map and dynamic-array initialization need no new checks. The map initialization records its allocator; zero-capacity array initialization reaches a zero-byte allocation that returns without calling the allocator. Later growth is where these containers need storage. [Container initialization](C:/code/tools/Odin/base/runtime/core_builtin.odin:581), [zero-byte allocation](C:/code/tools/Odin/base/runtime/internal.odin:117)

Before a terminal exit, do not destroy a partially acquired texture or font, delete partial containers, undo publication, or call shutdown. Execution stops there. Cleanup remains required on successful destruction and on recoverable failure paths that return to the application.

### Allocation sites to change

| File and operation | Required change |
|---|---|
| `graphics.odin`: `load_texture_from_file` | Failed path-string allocation reports and exits instead of returning nil. Native image-loading failure still returns nil. |
| `window.odin`: `set_window_title`, `set_window_icon` | Failed title/path allocation reports and exits instead of abandoning the command. Native icon loading and application failures retain their current behavior. |
| `system.odin`: `clipboard_set_text`, `open_url` | Failed temporary C-string allocation reports and exits instead of returning. Their native command failures still report and return. Add the required `core:os` import. |
| `text.odin`: `load_font_from_file`, `load_font_from_memory` | Failed path allocation or retained-byte cloning reports and exits. Keep native loading failures recoverable. |
| `text.odin`: `font_create` | Failed record allocation or ownership-list growth reports and exits directly. Remove failure rollback, allocation-cause publication and nil returns. |
| `text.odin`: `create_bitmap_font` | Failed record, atlas-list, glyph-map or ownership-list allocation reports and exits directly. Remove their rollback and nil-return paths. Keep capacity mismatch recoverable. |

### Allocation sites already following the policy

Retain the existing report-and-exit branches in:

- `ngdk.odin`: initialization's window-title allocation.
- `input.odin`: committed-text buffer growth.
- `text.odin`: lazy glyph-map insertion, native atlas-list growth, vertex and texture-pointer buffers, line placements and drawing indices.

Do not restructure these paths merely to make them look uniform. Their local operations and data relationships remain clear. No recovery cleanup should be added before their existing exits.

### Caller-owned clipboard output

`clipboard_get_text(allocator)` returns a string owned by the caller and allocated with the explicitly supplied allocator. It does not retain that string in NGDK state.

Preserve its current behavior: report a failed copy and return an empty string. Preserve the deferred release of SDL's temporary clipboard text. This remains consistent with the established contract that an empty result means no text was retrieved.

The clipboard setter's temporary C string is internal storage and follows the terminal rule. The getter's returned string is caller-owned output and follows its existing result contract. No new allocator machinery is needed to express that distinction.

## Font construction and stream ownership

### Data and destruction

Remove `Font.source_io`. Retain `Font.source_bytes` with a short comment explaining that memory-loaded native fonts borrow those bytes until destruction.

Normal destruction remains:

1. Release owned atlas textures and glyph/container storage.
2. Close an existing native font. SDL_ttf closes its automatically owned stream as part of that operation.
3. Release the owned source bytes and font record through `Runtime.allocator`.

Keep the native-handle check in `font_release`: bitmap fonts are valid resources without a native handle. Remove manual stream closing. File-loaded and bitmap fonts continue to have no owned source-byte slice; the existing deletion operation needs no additional nil guard.

### Native constructor

The private signature becomes:

```odin
font_create :: proc(handle: ^ttf.Font, size: f32, source_bytes: []u8 = nil) -> ^Font
```

It receives an already-open native font, allocates its record, initializes its containers and settings, and registers the resource. Its remaining checked failures are internal Odin allocation failures, which terminate. Every normal return therefore supplies a complete non-nil font.

Remove the constructor's `source_io` parameter and assignment. Remove its allocation-failure calls to `ttf.CloseFont`, source-byte deletion, `font_release`, enum-to-string formatting, `sdl.SetError` and `return nil`. Report allocation errors locally with `%v`, then exit.

This changes three callers:

- `load_font_from_file`: after successful native opening, return `font_create(handle, size)` directly.
- `load_font_from_memory`: after successful native opening, return `font_create(handle, size, source_bytes)` directly.
- `init`: assign `Text.default_font` from `font_create`, then select it. Remove the now-unreachable nil-result branch, while keeping native built-in font acquisition checks.

Remove `core:fmt` from `text.odin` once the constructor error-formatting code is gone; it has no other current use in that file. Do not change the shared reporter's formatting or allocation policy.

### Memory-loading flow

Keep the current owned copy of the caller's bytes. SDL_ttf reads from the supplied stream beyond the opening call, so returning from the loader cannot release those bytes. The application may still reuse or release its original input slice immediately after loading.

The resulting flow is:

1. Clone the bytes through `Runtime.allocator`; report and exit if that Odin allocation fails.
2. Create a local `stream` with `sdl.IOFromConstMem` over the owned copy.
3. If stream creation fails, delete the copied bytes, report the native acquisition failure and return nil.
4. Call `ttf.OpenFontIO(stream, true, size * Window.dpi_scale)`.
5. If opening fails, delete the copied bytes, report the native failure and return nil. Do not manually close the stream after passing it to SDL_ttf.
6. Pass the native handle and owned bytes to `font_create`.

`closeio = true` delegates stream closing to SDL_ttf. Successful destruction closes the font and stream before the retained bytes are released. The built-in font already uses this native ownership option; its embedded bytes have static lifetime and need no owned copy. [Documented stream ownership](https://wiki.libsdl.org/SDL3_ttf/TTF_OpenFontIO)

SDL_ttf 3.2.2 has an early properties-allocation failure that can leave the stream open even with automatic closing enabled. Later opening failures can close it. Accept the exceptional leaked stream rather than retaining ownership state or attempting ambiguous manual cleanup. Keep this version-specific rationale in development notes, not in the public API reference. [Versioned opening implementation](https://github.com/libsdl-org/SDL_ttf/blob/release-3.2.2/src/SDL_ttf.c#L2035-L2047)

### Bitmap constructor

`create_bitmap_font` still returns nil for a mapping with more characters than complete atlas cells. That is a malformed resource combination the application can correct or replace.

Keep that check before font allocation. Destroy the acquired texture, publish the capacity-mismatch cause after cleanup, and return nil. The loading caller still adds the path or byte count and cell dimensions through `report_error` once.

After capacity validation, record allocation and container growth are terminal on failure. Remove their calls to `font_release` or `sdl.DestroyTexture`, enum-error formatting, cause-only `SetError` calls and nil returns. Successful construction still attaches the atlas, prepares the mapped and synthetic glyph records, sets filtering and registers the completed font.

The public bitmap-loading implementations must retain their nil checks on `create_bitmap_font`. The native constructor's nil checks become redundant; the bitmap constructor's do not. No change to the constructor boundaries, glyph records, packing, layout or rendering algorithms is required.

## Rumble capabilities

In `pad_start_rumble`, retain the property query and the existing boolean-capability check, but remove the separate `properties == 0` diagnostic branch.

SDL 3.4.2's `SDL_GetBooleanProperty` returns the supplied default when its property group is zero. With `false` as the default, unavailable properties lead to the existing quiet return for unavailable rumble. That is sufficient for this optional effect. [Native property query](https://github.com/libsdl-org/SDL/blob/release-3.4.2/src/SDL_properties.c#L641-L655)

Keep reporting failure of the actual `sdl.RumbleGamepad` command. Keep strength validation, duration conversion, the range check and zero-duration stopping semantics. Do not cache capabilities, introduce another state flag or clear SDL's error storage.

## Checks and behavior to preserve

The pitch and rumble-duration checks stay. Both validate values NGDK computes before passing them across native numeric boundaries. SDL's rumble expiration limiting happens after receiving the integer duration and does not validate the earlier Odin conversion. [Native rumble implementation](https://github.com/libsdl-org/SDL/blob/release-3.4.2/src/joystick/SDL_joystick.c#L1919-L1955)

Likewise, preserve transform and clip balancing, clip-target consistency, upload format and slice-length checks, native handle acquisition checks, supported empty-resource behavior and glyph fallbacks. This proposal does not classify checks as removable merely because they concern errors.

Keep private glyph/layout success results that stop dependent work after a native acquisition failure. Terminal Odin allocation failure does not make native glyph acquisition infallible.

The shared `report_error` and `get_error` contract stays intact. Ordinary returning failures still publish a complete diagnostic. Terminal branches report locally and exit; they do not return an error for an outer caller to enrich. No new diagnostic state, callbacks or reporting guarantees are introduced.

## Policy and reference updates during implementation

Update [error conventions](../../docs/error%20conventions.md) alongside the source:

- Add the explicit terminal rule for checked internal Odin allocations and the caller-owned clipboard distinction.
- Specify that the allocation rule takes precedence over the ordinary resource-load or command result at those allocation sites.
- Keep cleanup obligations for failures that return; state that terminal paths require no rollback.
- Replace `font_create` as the cause-only reporting example with the bitmap capacity-mismatch path, which still has a useful returning cause.
- Add the review principle: a known failure path does not establish a requirement to compensate for it. Identify the circumstance, consequence and benefit before accepting additional ownership or recovery responsibilities.

Add the same short review principle to the [review checklist](../../docs/review%20checklist.md), without expanding it into a separate defensive-programming checklist.

In the maintained reference:

- `docs/ref/api_ref.md`: distinguish ordinary returning resource failures from terminal internal Odin allocation failures in the shared Errors section.
- `docs/ref/runtime.md`: state the allocator-exhaustion behavior beside `init`'s retained allocator contract.
- `docs/ref/system.md`: make the clipboard getter's caller-owned allocation failure behavior explicit.
- Keep individual loader descriptions brief; rely on the shared failure convention rather than adding allocation-policy paragraphs to every entry. No public procedure signatures change.

The earlier bitmap proposal's explicit-stream and recoverable-allocation instructions are historical and superseded here. In font-cache notes, the introductory reference to owned streams should become owned source bytes when this implementation lands. Do not rewrite the cache research or implementation record as part of this refinement.

## Implementation and review scope

Keep edits local to the affected procedures and policy/reference wording. Retain the existing source layout, short public comments and explicit local failure branches. Remove only comments and imports made stale by these changes. No allocation helpers, new state, resource registry, retry mechanism or native-failure classification system is part of the work.

Writing this proposal requires no builds or scratch program. After implementation, run the package check and rebuild the existing hello executable. Review the changed control flow and exercise valid memory-loaded font destruction, invalid font/image loading and bitmap mapping-capacity failure as needed. Check that native `font_create` callers no longer expect nil, while bitmap callers still do.

A permanent test suite, allocation-failure injection framework or reproduction of SDL_ttf's internal allocation bug is unnecessary for this change. Before completion, visually review every changed procedure and verify that recoverable exits still clean up their owned resources and terminal exits do not carry rollback code.

## Explicit proposal choices

These details make the implementation concrete without introducing a new subsystem:

1. **Terminal mechanism:** use the existing `report_error` followed by `os.exit(1)` at each checked internal allocation failure. Do not reclassify allocation exhaustion as application misuse or introduce a helper to choose the control flow.
2. **Clipboard boundary:** preserve the getter's current report-and-empty behavior for its caller-owned string. The internal-allocation policy does not change that existing contract.
3. **Diagnostic context:** keep allocation diagnostics local and useful, including the actual allocator error. Do not preserve constructor cause propagation solely to add the asset path to an already-terminal allocation failure.

