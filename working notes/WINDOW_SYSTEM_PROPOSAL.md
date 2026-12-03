# Window and system utilities: implementation proposal

Status: proposed, not implemented. This document describes the next milestone; the Odin source remains authoritative for existing behavior.

The agreed direction comes from `dabigone.pdf` and the subsequent decisions about quit handling, clipboard retrieval and state/handle naming. [AGENTS.md](../AGENTS.md) governs implementation style; [error conventions.md](<../error conventions.md>) governs failure handling. Additional policy choices are marked **I1–I10** and collected in the [inferences list](#inferences).

## Scope and source layout

Keep one `ngdk` package and its existing single-window, main-thread model.

| File | Work |
|---|---|
| `ngdk/ngdk.odin` | Rename the public SDL handles, store registered handlers, coordinate window events and quit decisions, initialize and release the new state. |
| `ngdk/window.odin` | Window event data and translation, native property queries and controls, icon loading, system cursor ownership. |
| `ngdk/system.odin` | Clipboard text and URL operations. No retained system state. |
| `ngdk/input.odin` | Keep existing input behavior; update native window references to `SDL_Window`. |
| `ngdk/graphics.odin` | Keep existing rendering behavior; update native renderer references to `SDL_Renderer`. |

In `window.odin`, order the code as state, private event translation, property/state/event queries, window commands, then cursor operations. Keep the icon-loading flow together within its public operation. In `system.odin`, group clipboard operations and URL opening. Runtime lifetime stays in `ngdk.odin`.

This milestone adds 38 public procedures and changes `update` to take no arguments. Native dialogs/message boxes, text rendering, shapes, HiDPI policy, advanced mouse facilities, gamepads and audio remain separate work.

## Data and ownership

Rename the public native pointers in `ngdk.odin`:

```odin
SDL_Window:   ^sdl.Window
SDL_Renderer: ^sdl.Renderer
```

These replace the current public `Window` and `Renderer` names. Their ownership is unchanged: NGDK creates and destroys them; applications borrow them for SDL interoperability through `gd.SDL_Window` and `gd.SDL_Renderer`.

Use `Window` for the private window-state group, alongside `Runtime`, `Input` and `Gfx`. The SDL prefixes distinguish native resources from the state NGDK adds. Update all existing native calls, initialization checks, creation outputs and shutdown references to use the renamed pointers.

`system.odin` needs no `System` state value. Clipboard contents are external, returned copies belong to callers, and URL opening retains no NGDK data.

Extend the existing anonymous `Runtime` value:

```odin
@(private)
Runtime := struct {
	quit_requested: bool,
	last_update_ns: Maybe(u64),
	delta_time:     f32,

	event_handler: proc(event: ^sdl.Event),
	quit_handler:  proc() -> bool,
}{}
```

`quit_requested` continues to mean an accepted quit request, not an unreviewed native event. Once accepted, it remains recorded until runtime reset. Fresh requests awaiting a decision belong to a local boolean in `update`. **I1**

Add one private anonymous window-state value:

```odin
@(private)
Window := struct {
	events: struct {
		moved:        bool,
		resized:      bool,
		focus_gained: bool,
		focus_lost:   bool,
		minimized:    bool,
		maximized:    bool,
		restored:     bool,
	},

	system_cursors: [sdl.SystemCursor]^sdl.Cursor,
}{}
```

The event group has an update lifetime; the cursor slots have an initialization-to-shutdown lifetime. The grouping allows `Window.events = {}` without erasing owned cursor handles.

The installed SDL cursor enum has 20 values. An enumerated array provides exactly one fixed slot per enum value without a separate count, map, translation table or dynamic allocation for bookkeeping. The native cursor allocations themselves remain SDL-owned allocations managed by NGDK.

Retain no copies of window size, position, title, flags, cursor visibility or current cursor selection. Query SDL when needed. Clipboard copies belong to callers; icon surfaces and C-string conversions are temporary.

## Runtime interface and control flow

| Procedure | Contract |
|---|---|
| `set_event_handler(handler: proc(event: ^sdl.Event))` | Replace the stored native-event handler. `nil` removes it. |
| `set_quit_handler(handler: proc() -> bool)` | Replace the stored quit-decision handler. `nil` restores automatic acceptance. |
| `update() -> bool` | Establish timing and input/window transitions, forward events, decide any fresh quit request, and return whether to continue. |

The setters assign their corresponding fields directly. The stored procedures use ordinary Odin calling conventions; NGDK invokes them directly rather than passing them to SDL. No callback type aliases or additional registration structure are needed.

### Update ordering

Preserve the current delta-time calculation at the start of `update`: integer nanosecond subtraction, conversion to `f32` seconds, zero on the first update, no clamp. The PDF's reset-before-timing outline does not require changing this established measurement point.

Then:

1. Reset the existing transient input arrays/masks/wheel and clear the reusable text buffer.
2. Set `Window.events = {}`.
3. Start a local `quit_requested_this_update: bool` at false.
4. Drain SDL events in their supplied order.
5. Consult the quit handler once if this update collected a quit request.
6. Return `!Runtime.quit_requested`.

During event processing:

- `.QUIT` sets the local request boolean.
- `.WINDOW_CLOSE_REQUESTED` sets it only when `event.window.windowID` identifies `SDL_Window`.
- The seven supported window-transition types dispatch `&event.window` to the private window-event operation described below.
- Call the existing `input_handle_event(&event)` for every event.
- Invoke the currently registered event handler, if present, after NGDK has processed that event.

The event handler receives every native event, including unsupported event types, events associated with other windows, and both native events generated by a close click. NGDK retains transitions only for its owned window. **I2**

After polling, the quit decision is:

```odin
if quit_requested_this_update {
	if Runtime.quit_handler == nil || Runtime.quit_handler() {
		Runtime.quit_requested = true
	}
}

return !Runtime.quit_requested
```

SDL 3.4.2 normally posts both `WINDOW_CLOSE_REQUESTED` and `QUIT` when the sole visible top-level window is closed. The local boolean combines those into one decision for the update. Rejecting does not set the accepted-quit field and does not leave a pending request for the next update. A later native request can ask again. [SDL window-event implementation](https://github.com/libsdl-org/SDL/blob/release-3.4.2/src/events/SDL_windowevents.c#L289)

The quit handler runs with the update's input and window-event collection complete. Returning false permits ordinary application logic and drawing, including application-owned confirmation UI. Returning true makes `update` return false; it does not destroy resources or exit the process. Applications can also leave their own loop directly, so no new programmatic close/cancel API is needed.

### Handler lifetime and mutation

Register handlers after `init`. Registrations persist until replaced, cleared or shutdown. Both handlers execute synchronously on the thread calling `update`.

The event and its referenced data are borrowed for the event-handler call. Application code copies anything it retains. For event-by-event details, inspect that event; interval queries are complete after polling, including inside the quit handler.

Read handler fields at their invocation sites. Replacing the event handler during a callback affects subsequent events; changing the quit handler during event processing affects the decision at the end of that update. No callback snapshot or deferred replacement queue is needed. **I3**

Both callbacks must leave the environment initialized and must not recursively call `update` or consume SDL's event queue. These preserve the existing update invariant; document them rather than adding reentrancy guards. **I3**

## Window properties, state and events

### Property queries and controls

The following are proposed public signatures. Commands return no result under **I4**.

| Procedure | Native operation and implementation |
|---|---|
| `window_size() -> [2]int` | `sdl.GetWindowSize`; addressable `[2]c.int` outputs, then convert components to `int`. |
| `window_position() -> [2]int` | `sdl.GetWindowPosition`; same output representation. |
| `set_window_size(#no_broadcast size: [2]int)` | `sdl.SetWindowSize(SDL_Window, c.int(size.x), c.int(size.y))`. |
| `set_window_position(#no_broadcast pos: [2]int)` | `sdl.SetWindowPosition` with component conversion to `c.int`. |
| `set_window_title(title: string)` | Convert with `strings.clone_to_cstring`, call `sdl.SetWindowTitle`, release the temporary C string. |
| `set_window_icon(path: string)` | Load an image surface, apply it, release it. Detailed below. |
| `set_window_fullscreen(enabled: bool)` | `sdl.SetWindowFullscreen`. |
| `set_window_bordered(enabled: bool)` | `sdl.SetWindowBordered`. |
| `set_window_resizable(enabled: bool)` | `sdl.SetWindowResizable`. |
| `maximize_window()` | `sdl.MaximizeWindow`. |
| `minimize_window()` | `sdl.MinimizeWindow`. |
| `restore_window()` | `sdl.RestoreWindow`. |
| `show_window()` | `sdl.ShowWindow`. |
| `hide_window()` | `sdl.HideWindow`. |

Window size is the client-area size in window coordinates, matching the coordinate system used by window-relative SDL input. It is not framebuffer pixel size. Position is SDL's desktop window position and can contain negative components.

Use signed `int` publicly to match `init` and ordinary Odin indexing/arithmetic; use `c.int` only at the native boundary. Input dimensions must be positive and all supplied components must fit `c.int`. SDL already validates dimensions; no duplicate NGDK bounds or clamping logic is proposed. Rejecting scalar broadcast for the two new setters is an explicit interface inference. **I5**

Window controls submit native requests. Preserve SDL's platform-dependent timing and restrictions: do not add `SyncWindow`, retry loops or a cache that pretends requested values are applied values. **I6** The installed [SDL video header](C:/code/tools/Odin/vendor/sdl3/include/SDL_video.h) documents these request semantics.

### Persistent state queries

Each query reads `sdl.GetWindowFlags(SDL_Window)` directly and tests one native flag:

| Query | Test |
|---|---|
| `window_is_focused() -> bool` | `.INPUT_FOCUS in flags` |
| `window_is_minimized() -> bool` | `.MINIMIZED in flags` |
| `window_is_maximized() -> bool` | `.MAXIMIZED in flags` |
| `window_is_fullscreen() -> bool` | `.FULLSCREEN in flags` |
| `window_is_resizable() -> bool` | `.RESIZABLE in flags` |
| `window_is_bordered() -> bool` | `.BORDERLESS not_in flags` |
| `window_is_visible() -> bool` | `.HIDDEN not_in flags` |

These mean SDL-reported state. `GetWindowFlags` includes pending flags, so they do not promise every OS transition has completed. Visible means not hidden; it does not mean unobscured or unminimized. [SDL flag-query implementation](https://github.com/libsdl-org/SDL/blob/release-3.4.2/src/video/SDL_video.c#L2705)

Keep each membership test direct, such as `return .INPUT_FOCUS in sdl.GetWindowFlags(SDL_Window)`. No private flag-query wrapper is needed.

### Transition queries

| Query | Native event | Retained field |
|---|---|---|
| `window_moved() -> bool` | `.WINDOW_MOVED` | `Window.events.moved` |
| `window_resized() -> bool` | `.WINDOW_RESIZED` | `Window.events.resized` |
| `window_focus_gained() -> bool` | `.WINDOW_FOCUS_GAINED` | `Window.events.focus_gained` |
| `window_focus_lost() -> bool` | `.WINDOW_FOCUS_LOST` | `Window.events.focus_lost` |
| `window_minimized() -> bool` | `.WINDOW_MINIMIZED` | `Window.events.minimized` |
| `window_maximized() -> bool` | `.WINDOW_MAXIMIZED` | `Window.events.maximized` |
| `window_restored() -> bool` | `.WINDOW_RESTORED` | `Window.events.restored` |

Retain Newt's boolean accumulation semantics: the event occurred at least once during this update. Queries do not consume results. Several occurrences still produce one true flag. Focus gained and lost, or minimized and restored, can both be true in the same interval.

One private `window_handle_event(event: ^sdl.WindowEvent)` operation compares the event's window ID with `sdl.GetWindowID(SDL_Window)`, then uses a partial switch to set the appropriate field. `update` calls it only for the seven window-transition event types, where `event.window` is the correct native event representation. This owns the seven-event translation and shared window-ID filtering; it is not a helper for an individual field access.

The reset belongs directly in `update`. Do not add a window begin-frame procedure. Actual resize dimensions remain available from `window_size`; individual event dimensions and ordering remain available through the event handler.

## Cursor ownership

| Procedure | Contract |
|---|---|
| `set_cursor(mode: sdl.SystemCursor)` | Select a lazily created, reusable system cursor. |
| `show_cursor()` | Call native `sdl.ShowCursor`. |
| `hide_cursor()` | Call native `sdl.HideCursor`. |
| `cursor_is_visible() -> bool` | Return native `sdl.CursorVisible`. |

`set_cursor` reads `Window.system_cursors[mode]`. If nil, call `sdl.CreateSystemCursor(mode)`. On success, publish the handle to that slot, then call `sdl.SetCursor`. `.DEFAULT` uses the same owned-cache path as the other enum values.

Creation can genuinely fail. Print the operation, requested mode and native reason, then return without selecting or publishing an invalid cursor. Leave the slot nil so a subsequent call can try again. The previously selected cursor remains selected. This nonterminal acquisition policy is **I7**.

The enum identifies a native system cursor; arbitrary integers cast to that enum are outside the contract. No duplicate enum validation is proposed. The cache stays private. Native interoperability must not destroy a NGDK-owned cached cursor obtained through SDL.

The selected cursor satisfies `SetCursor`'s native ownership check, so discard that bool. SDL 3.4.2 show/hide return true unconditionally; discard those bools too. Visibility is read from SDL, not retained separately.

At shutdown, iterate the fixed cache and call `sdl.DestroyCursor` on each slot. SDL accepts nil and restores its default when the active cursor is destroyed, so neither a nil guard nor an explicit default-selection step is necessary. Clear `Window` after releasing its resources. [SDL cursor implementation](https://github.com/libsdl-org/SDL/blob/release-3.4.2/src/events/SDL_mouse.c#L1648)

## String and image operations

### Shared string boundary

Window titles, icon paths, clipboard text supplied for setting and URLs use `strings.clone_to_cstring`. Keep conversion, its diagnostic, the native operation and deferred `delete` in each public procedure. The differing operation/input context does not justify a generic conversion or command-dispatch helper.

The temporary C strings use `context.allocator`, as existing `init` and `load_texture` do. Ordinary inputs must be suitable for SDL's UTF-8, NUL-terminated interfaces. Preserve the existing conversion behavior for embedded NUL: SDL sees text up to the first NUL. Additional validation or sanitization is not proposed. **I8**

If a temporary allocation fails, print the public operation and actual Odin allocator error, then return from that void command. The native command has not run. **I4**

### Window icon

Keep this full ownership flow inside `set_window_icon`:

1. Convert the path and defer deletion of the C string.
2. Call `image.Load(path_c)` from the already used `vendor:sdl3/image` package.
3. If nil, print the path and SDL reason and return.
4. Defer `sdl.DestroySurface(surface)`.
5. Call `sdl.SetWindowIcon(SDL_Window, surface)` and report failure with the path and native reason.

SDL makes its own converted copy of the icon; the loaded surface is released after the call. No NGDK icon cache, retained surface, texture conversion or additional image initialization is needed. A failed application does not promise the previous native icon remains intact. [SDL icon implementation](https://github.com/libsdl-org/SDL/blob/release-3.4.2/src/video/SDL_video.c#L2742)

### Clipboard and URL interface

The clipboard spellings below retain the names in the milestone and the explicitly supplied getter contract. This naming choice is **I9**.

| Procedure | Implementation and result |
|---|---|
| `clipboard_has_text() -> bool` | Return `sdl.HasClipboardText()`: whether nonempty clipboard text is available. |
| `clipboard_get_text(allocator := context.allocator) -> string` | Return an Odin-owned copy, or empty text when no text is retrieved. |
| `clipboard_set_text(text: string)` | Convert to a C string, call `sdl.SetClipboardText`, report detectable failure. Empty text clears native clipboard text. |
| `open_url(url: string)` | Convert to a C string, call `sdl.OpenURL`, report detectable failure. |

For `clipboard_get_text`:

1. Acquire the native `[^]u8` buffer with `sdl.GetClipboardText()`.
2. If the pointer itself is nil, report the native failure and return `""`. This independently detectable failure policy is **I10**.
3. Defer `sdl.free(cast(rawptr)native_text)`.
4. Call `strings.clone_from_cstring(cstring(native_text), allocator)` and inspect its actual allocator-error result.
5. If copying fails, set a relevant shared SDL error, print the operation and actual allocator error, then return `""`. **I10**
6. Otherwise return the copied string. The native buffer is freed before the caller receives it.

The supplied allocator controls the returned Odin copy, not SDL's intermediate allocation. Odin strings do not retain their allocator: callers use `delete(text, allocator = allocator)` with the same allocator, or release the owning arena according to that allocator's lifetime.

Empty native text follows the ordinary copy/free path. It produces empty Odin text without a special allocation, fallback object or success flag. Do not call `clipboard_has_text` first or inspect a preexisting SDL error to decide whether empty text was a failure. SDL intentionally substitutes allocated empty text in several failure/no-data paths. [SDL clipboard implementation](https://github.com/libsdl-org/SDL/blob/release-3.4.2/src/video/SDL_clipboard.c#L348)

Consequently, `clipboard_get_text` returning empty does not establish that `get_error()` contains a new failure explanation. Independently detected failures can be reported; ordinary empty results remain quiet. This is the accepted retrieval contract, not an exception invented by checking error-string contents.

`clipboard_set_text` and `open_url` return no status in this proposal. **I4** Newt's URL operation returns status; the proposed NGDK operation follows the ordinary command convention instead. SDL's URL result is worth checking internally because the platform may be unable to launch a handler. Successful dispatch does not establish that a web page loaded. [Installed SDL URL contract](C:/code/tools/Odin/vendor/sdl3/include/SDL_misc.h)

## Native checks and diagnostics

Use the existing live, owned top-level window and main-thread preconditions. The following split is grounded in SDL 3.4.2's implementation, rather than the mere presence of native booleans.

| Native calls | Handling | Reason |
|---|---|---|
| `GetWindowSize`, `GetWindowPosition` | Discard bool. | Failure is excluded by the live-window precondition. |
| `SetWindowTitle`, `SetWindowBordered`, `SetWindowResizable`, `ShowWindow`, `HideWindow` | Discard bool. | No operational false is propagated after valid top-level-window checks. |
| `SetWindowSize`, `SetWindowPosition`, `SetWindowFullscreen` | Check; print and return on failure. | Platform/backend requests can fail. |
| `MaximizeWindow`, `MinimizeWindow`, `RestoreWindow` | Check; print and return on failure. | Native support/restrictions can reject the operation. |
| `image.Load`, `SetWindowIcon` | Check; print and return on failure. | File/decoding, conversion/allocation or platform application can fail. |
| `CreateSystemCursor` | Check nil; print and return on failure. | Native resource creation can fail. |
| `SetCursor`, `ShowCursor`, `HideCursor` | Discard bool under the stated cursor invariants. | Valid owned cursor; show/hide unconditionally succeed in this SDL version. |
| `SetClipboardText`, `OpenURL` | Check; print and return on failure. | External platform operations can fail under valid usage. |
| Odin string allocations | Inspect allocator error. | Allocation can fail independently of native operations. |

The window checks are traceable to [SDL video operations](https://github.com/libsdl-org/SDL/blob/release-3.4.2/src/video/SDL_video.c#L2705). Use the native diagnostic for restrictions such as maximizing a non-resizable window; do not repeat native argument validation in NGDK.

Diagnostics use `fmt.eprintln` or `fmt.eprintfln`, naming the actual public operation and useful input. Examples of the intended wording:

```text
ngdk.set_window_size: could not resize window to 1280 x 720: <SDL reason>
ngdk.set_window_icon: could not load icon 'assets/icon.png': <SDL reason>
ngdk.set_window_icon: could not apply icon 'assets/icon.png': <SDL reason>
ngdk.set_cursor: could not create system cursor CROSSHAIR: <SDL reason>
ngdk.clipboard_set_text: could not set clipboard text: <SDL reason>
ngdk.open_url: could not open 'https://example.com': <SDL reason>
ngdk.clipboard_get_text: could not allocate a copy of clipboard text (<allocator error>).
```

Read native explanations immediately on detected failure, before cleanup. Preserve native error storage. For the independently detected clipboard-copy allocation failure, use `sdl.SetError("Could not allocate a copy of clipboard text with the requested Odin allocator")` before reporting and returning empty.

Void-command allocation failures need a direct diagnostic; they do not introduce a returned failure value or a separate error-state contract. Do not add an error-reporting helper, public caller-location parameters, generic nil-window guards or new panic paths. Existing earned checks remain in place.

## Initialization and shutdown

In `init`, alongside the existing runtime/input/graphics setup, initialize `Window = {}`. Existing `Runtime = {}` clears both registrations, the accepted-quit field and timing. Cursor acquisition stays lazy; initialization does not create the repertoire up front.

In the existing active `shutdown` path:

1. Release the existing text buffer.
2. Destroy each cached system cursor, then set `Window = {}`.
3. Set `Runtime = {}` to release registrations and reset runtime data.
4. Destroy `SDL_Renderer` and `SDL_Window`, clear those public pointers, and call `sdl.Quit` as before.

The existing inactive-shutdown early return stays. Place resource release directly in the owner of environment shutdown; no new subsystem init/shutdown procedures are needed.

The sample already calls `update()` without an argument. No compatibility overload is proposed for the removed event-handler parameter. Applications that used it register the procedure once after initialization. Native interop callers change `gd.Window` to `gd.SDL_Window` and `gd.Renderer` to `gd.SDL_Renderer`; `Window` is now private state.

## Newt reuse and Odin grounding

| Reference | What transfers |
|---|---|
| [Newt window data and event handling](../../newt_dev/src/api_window.odin) | Seven transition flags and their accumulation. Add NGDK's owned-window filtering and direct reset in `update`. |
| Same window source | Native getter/control operations; remove Lua argument conversion, registration and safety checks. Split combined flags into independent setters. |
| Same cursor source | Lazy acquisition, reuse and resource release. Replace 12 string tokens with the native enum-indexed array. |
| [Newt clipboard and URL operations](../../newt_dev/src/api_system.odin) | Native operations and native-buffer release. Replace Lua string copying with an explicit Odin allocation. URL result policy differs under I4. |
| [Current NGDK runtime](../ngdk/ngdk.odin) | Timing, interval reset, input dispatch, owned environment and accepted-quit storage. Handler registration and quit decisions are the agreed refinement. |

Use installed official Odin facilities directly:

- `[sdl.SystemCursor]^sdl.Cursor` is an [enumerated array](https://odin-lang.org/docs/overview/#enumerated-array).
- Native flags are SDL bit sets; use ordinary membership operations.
- [Core strings](C:/code/tools/Odin/core/strings/strings.odin) supplies `clone_to_cstring`, `clone_from_cstring` and their allocator-error results.
- [Builtin deletion](C:/code/tools/Odin/base/runtime/core_builtin.odin) supplies `delete` with an allocator argument for returned strings. Native buffers use `sdl.free`; native surfaces/cursors use their SDL destruction operations.
- The installed [video](C:/code/tools/Odin/vendor/sdl3/sdl3_video.odin), [events](C:/code/tools/Odin/vendor/sdl3/sdl3_events.odin), [mouse](C:/code/tools/Odin/vendor/sdl3/sdl3_mouse.odin), [clipboard](C:/code/tools/Odin/vendor/sdl3/sdl3_clipboard.odin) and [SDL_image](C:/code/tools/Odin/vendor/sdl3/image/sdl_image.odin) bindings define the actual types and calls used above.

Keep calls readable on one line. Separate conversion/acquisition, checking, ownership publication and native mutation with meaningful blank lines. Comments should explain lifetime, coordinate meaning or a non-obvious native contract; field reads and obvious assignments need no narration.

## Inferences

These are explicit proposal choices, not additional decisions attributed to the user. Source-established language/native facts and the subsequently accepted quit/clipboard contracts are distinguished from these choices throughout the document.

| ID | Inferred behavior or policy | Basis and consequence |
|---|---|---|
| **I1** | Keep accepted quitting sticky until runtime reset. | Preserves current NGDK behavior. Only fresh, undecided requests are local to one update. Later rejection never clears acceptance. |
| **I2** | Retain window transitions only for NGDK's owned window; still forward every native event. | Follows the single-window ownership model and existing close-event filtering. Newt's transition switch itself does not filter IDs. Global `.QUIT` remains an application quit request. |
| **I3** | Handler replacements take effect at the next invocation, including later in the same update. Both callbacks preserve the live, non-reentrant update invariant. | Direct procedure fields give this behavior without snapshots or deferred mutation. Extends the existing event-handler usage rules to the quit handler. |
| **I4** | All new window/cursor commands, `clipboard_set_text` and `open_url` return nothing. Detectable operational/allocation failures print and return; they do not terminate. | Applies the existing ordinary-command convention and avoids routine user branches. Individual return signatures were left to this proposal. In particular, this differs from Newt's status-returning URL operation. |
| **I5** | The two new vector setters use `#no_broadcast`; component range and positive dimensions are preconditions. | Size/position describe two-component values rather than scalar scale factors. Native `c.int` conversion and SDL validation remain explicit; no extra NGDK guards or clamping. |
| **I6** | Preserve native asynchronous window-request behavior without forcing synchronization. | Native interop and direct queries remain useful; setters do not promise immediate completion or exact platform acceptance. |
| **I7** | Cursor acquisition failure reports and leaves the previous selection intact; a nil cache slot permits a later retry. | Keeps drawing/application state usable without a replacement cursor, failure cache or additional status API. A new attempted call can report another failure. |
| **I8** | Reuse the current string-to-C-string boundary, including native first-NUL behavior, without adding embedded-NUL validation. | Matches current `init` and `load_texture`. Additional validation was not agreed. |
| **I9** | Retain `clipboard_has_text`, `clipboard_get_text`, `clipboard_set_text`. | These are the milestone's explicit clipboard spellings, including the latest getter contract. The final verb-first naming examples explicitly renamed window/cursor operations. |
| **I10** | Independently detected nil native clipboard allocation or Odin-copy allocation failure reports and returns empty. The NGDK-originated copy failure also sets shared SDL error storage. | Applies resource-acquisition conventions while preserving the accepted empty-means-no-text contract. Ordinary native empty text remains quiet and does not establish failure. |

The private state grouping and the single window-event translation procedure are implementation choices shown explicitly above. They add no public lifecycle or resource type.

## Documentation status

The existing implementation record is marked stale by renaming it to `IMPL_RECORD_DIRTY.md`; its contents are not updated as part of this proposal. It already contains drift from current source, and this proposed milestone is not implemented. This document must not be treated as an implementation record.

Source and documentation were inspected for this proposal. No code changes, compilation, probes or test work are part of this task.
