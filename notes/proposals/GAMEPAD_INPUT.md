# Gamepad input and stick deadzones

**Status:** implemented. See [gamepad.odin](../../ngdk/gamepad.odin) and the [gamepad reference](../../docs/ref/gamepad.md).

Based on [pad.pdf](C:/Users/theja/Desktop/pad.pdf), the subsequent naming, deadzone and failure-policy refinements, [Newt's gamepad source](C:/dev/newt_dev/src/api_gamepad.odin), the current [input](../../ngdk/input.odin) and [runtime](../../ngdk/ngdk.odin), [AGENTS.md](../../AGENTS.md), [error conventions](../../docs/error%20conventions.md) and [review checklist](../../docs/review%20checklist.md).

The native implementation references below target SDL 3.4.2 and the installed Odin bindings in [vendor/sdl3](C:/code/tools/Odin/vendor/sdl3/sdl3_gamepad.odin). Additional implementation choices are listed at the bottom.

## Contract

Provide eight stable controller slots, automatic discovery and disconnection handling, button transitions, normalized analog input, trigger-threshold queries, identification and rumble. Existing `init`, `update` and `shutdown` own their lifetime and frame coordination.

Use `Gamepad*` type names and `pad_*` query and rumble names. The deadzone setter is `set_pad_deadzone`, following the existing setting convention.

Preserve these Newt rules:

- A new controller occupies the first empty slot. Removing one leaves other slots in place.
- A valid empty slot produces inactive input. It is normal for no controllers to be connected.
- Face-button identifiers describe positions; controller-specific labels are separate.
- Trigger predicates compare consecutive update samples against the supplied threshold.
- Rumble strengths are normalized and duration is expressed in seconds.

Refine the model for NGDK:

- Slots are zero-based, with slot zero as the default.
- Button identifiers, types and labels use native enum aliases instead of Lua strings.
- Button press/release events are retained independently, like current keyboard and mouse transitions.
- Held buttons and sticks read SDL's state directly.
- Newly opened controllers establish a trigger baseline without manufacturing a trigger press.
- Stick queries apply one shared scaled radial deadzone, initially `0.2`, and always limit vector length to one. Zero removes the ignored center region while retaining that length limit.
- Gamepad subsystem initialization failure reports and leaves slots empty; the remaining application setup continues.
- A rumble duration that rounds to zero milliseconds stops rumble by submitting zero strengths.
- The native gamepad handle is available for SDL operations.

Controller slots identify devices managed by the library. Assigning those controllers to players remains application behavior.

## Public surface

Declare these in `ngdk/gamepad.odin`:

```odin
MAX_GAMEPADS :: 8

GamepadButton      :: sdl.GamepadButton
GamepadButtonLabel :: sdl.GamepadButtonLabel
GamepadType        :: sdl.GamepadType

GamepadSide :: enum {
	LEFT,
	RIGHT,
}
```

These are aliases, without `distinct`, conversion tables or another resource wrapper. `GamepadSide` is the small domain enum shared by stick and trigger queries; there is no separate `StickAxis` type.

```text
pad_count() -> int
pad_is_connected(pad: int = 0) -> bool
pad_name(pad: int = 0) -> string
pad_type(pad: int = 0) -> GamepadType
pad_button_label(button: GamepadButton, pad: int = 0) -> GamepadButtonLabel
pad_handle(pad: int = 0) -> ^sdl.Gamepad

pad_down(buttons: ..GamepadButton, pad: int = 0) -> bool
pad_pressed(buttons: ..GamepadButton, pad: int = 0) -> bool
pad_released(buttons: ..GamepadButton, pad: int = 0) -> bool

set_pad_deadzone(deadzone: f32)
pad_stick(side: GamepadSide, pad: int = 0) -> [2]f32
pad_trigger(side: GamepadSide, pad: int = 0) -> f32
pad_trigger_down(side: GamepadSide, threshold: f32 = 0.5, pad: int = 0) -> bool
pad_trigger_pressed(side: GamepadSide, threshold: f32 = 0.5, pad: int = 0) -> bool
pad_trigger_released(side: GamepadSide, threshold: f32 = 0.5, pad: int = 0) -> bool

pad_start_rumble(low: f32, high: f32, duration: f32, pad: int = 0)
pad_stop_rumble(pad: int = 0)
```

The button queries use the same ANY rule as keyboard queries. No supplied buttons means false. `pad` follows a variadic parameter and is therefore named when supplied:

```odin
jump_pressed := gd.pad_pressed(.SOUTH)
menu_pressed := gd.pad_pressed(.START, .BACK)
second_player_jump := gd.pad_pressed(.SOUTH, pad = 1)

movement := gd.pad_stick(.LEFT)
acceleration := gd.pad_trigger(.RIGHT)
fire_pressed := gd.pad_trigger_pressed(.RIGHT, 0.25)
```

Odin's installed [fmt.caprintf](C:/code/tools/Odin/core/fmt/fmt.odin:400) provides an existing example of defaulted parameters following variadic arguments. No overload set is needed.

### Button repertoire

Use the complete installed native enum:

| Group | Values |
|---|---|
| Face | `SOUTH`, `EAST`, `WEST`, `NORTH` |
| D-pad | `DPAD_UP`, `DPAD_DOWN`, `DPAD_LEFT`, `DPAD_RIGHT` |
| Menu | `BACK`, `GUIDE`, `START` |
| Stick clicks | `LEFT_STICK`, `RIGHT_STICK` |
| Shoulders | `LEFT_SHOULDER`, `RIGHT_SHOULDER` |
| Paddles | `LEFT_PADDLE1`, `LEFT_PADDLE2`, `RIGHT_PADDLE1`, `RIGHT_PADDLE2` |
| Additional | `TOUCHPAD`, `MISC1` through `MISC6` |

The native `INVALID` sentinel is also visible through the alias. It is not an input button and is never inserted into transition sets. Normal queries for it produce false or an unknown label; no custom button-validation layer is needed. Applications supply declared enum values, rather than manufacturing arbitrary values through casts.

## Data and ownership

Extend the existing anonymous `Input` state in `input.odin`. The resulting shape is:

```odin
@(private)
Input := struct {
	key_down:     bit_set[Keycode],
	key_pressed:  bit_set[Keycode],
	key_released: bit_set[Keycode],
	key_repeated: bit_set[Keycode],

	// Masks retain SDL's native button numbering. Public queries swap right and middle.
	mouse_pressed:  u32,
	mouse_released: u32,
	mouse_wheel:    [2]f32,

	pad_deadzone: f32,
	gamepads: [MAX_GAMEPADS]struct {
		handle: ^sdl.Gamepad,

		pressed:  bit_set[GamepadButton],
		released: bit_set[GamepadButton],

		triggers:          [GamepadSide]f32,
		previous_triggers: [GamepadSide]f32,
	},

	// Capacity and the initialization allocator persist; used bytes belong to the current update.
	text_buffer: [dynamic]u8,
}{}
```

Each nonempty slot owns one successful `OpenGamepad` reference. Close it on removal or shutdown. The rest of the record is value storage; clearing a released slot restores all its inactive values together.

`pressed` and `released` retain events that would be lost through final-state queries. The two trigger arrays retain the samples required by threshold comparisons. Sticks, held buttons, connection count, device metadata and processed deadzone results need no additional retained copies.

Use `bit_set[GamepadButton]` without forcing a backing integer. The native enum includes `INVALID = -1`; Odin supports the inferred enum range, but rejects a negative lower bound with an explicit backing type. Membership and insertion handle the enum representation. Do not transmute these sets into SDL masks. [Official type checker](https://github.com/odin-lang/Odin/blob/master/src/check_type.cpp#L1660-L1728)

Gamepad storage introduces no Odin allocation. SDL owns the allocations behind native handles and the temporary array returned by `GetGamepads`; release that array with `sdl.free`. `Runtime.allocator` and the existing input text buffer keep their present contracts.

Use `int` for slot indices/counts, native `sdl.JoystickID` for incoming device IDs, and `f32` for normalized controls and their thresholds. Use `f64` only as a local intermediate when converting rumble seconds to native milliseconds, as detailed below.

## Source organization and private operations

| File | Work |
|---|---|
| `ngdk/gamepad.odin` | Public types/capacity, private slot lookup and acquisition, connection queries, digital queries, analog queries/settings and rumble. |
| `ngdk/input.odin` | Extend `Input` and add the native gamepad cases to `input_handle_event`. |
| `ngdk/ngdk.odin` | Initialize/discover controllers, reset transitions/copy trigger history, sample triggers after polling and close owned handles during shutdown. |
| `docs/ref/gamepad.md` | Reference the public surface, ordinary usage, slot behavior, analog ranges, deadzone processing and borrowed handles. |
| `docs/ref/api_ref.md` | Link the gamepad reference and identify the new native aliases. |

`gamepad.odin` is another file in the existing package. Keep its order as public data definitions, private primitive operations, then public connection, button, analog and rumble operations. Existing input dispatch remains centralized in `input_handle_event`; another event-dispatch procedure is unnecessary.

The new file needs `core:math` and `vendor:sdl3`. Enumeration uses the existing `core:c` import in `ngdk.odin` for SDL's count output. No additional dependency is introduced.

Two private operations earn their boundaries:

```text
find_gamepad_slot(id: sdl.JoystickID) -> Maybe(int)
open_gamepad(id: sdl.JoystickID)
```

### `find_gamepad_slot`

Resolve the ID with `sdl.GetGamepadFromID`, then scan the eight slots for that handle. Return the matching index or nil. A nil native result must return nil before comparing slots, otherwise it could match an empty slot.

This is shared by duplicate detection, removal and button events. Missing IDs are expected for devices that could not be opened or exceed capacity. It does not report an error.

This uses SDL's existing ID lookup instead of storing another ID or calling `GetGamepadID` for every occupied candidate. SDL 3.4.2 keeps an opened handle in its list until it is closed, so lookup also works while processing a removal event. [Native lookup contract](https://wiki.libsdl.org/SDL3/SDL_GetGamepadFromID), [lookup and removal implementation](https://github.com/libsdl-org/SDL/blob/release-3.4.2/src/joystick/SDL_gamepad.c#L3874-L3891)

Callers extract the optional index with an honestly named assertion flag such as `tracked` or `already_open`. No sentinel index, parallel ID map or named lookup-result struct is needed.

### `open_gamepad`

This operation owns the invariant that one device occupies at most one slot, and publishes its initial trigger samples with its handle:

1. Return if the ID is already tracked.
2. Find the first empty slot directly in the fixed table. Return if all slots are occupied.
3. Call `sdl.OpenGamepad(id)`. On failure, report the device ID and native reason, then leave the slot empty.
4. Read and normalize both triggers into that slot. Set `previous_triggers` equal to `triggers`.
5. Assign the successfully acquired handle to the slot. Its button sets are already empty.

Use the same operation during startup enumeration and `GAMEPAD_ADDED`. Do not add a preliminary `IsGamepad` check: both sources already identify mapped gamepads, and `OpenGamepad` handles failure if a device disappears before it can be opened.

Keep the simple trigger divisions inline at acquisition and frame sampling. A one-expression trigger normalizer, free-slot accessor, generic button-query helper or shared public-argument checker would obscure already clear operations.

## Initialization

In the existing input setup in `init`:

1. Initialize `Input` with `pad_deadzone = 0.2` and create its text buffer as before.
2. Call `sdl.Init({.GAMEPAD})`. The window/renderer creation has already established video. This explicitly adds gamepad support; `.GAMEPAD` also initializes joystick support.
3. If subsystem initialization fails, report, leave slots empty and skip gamepad event setup and discovery. Continue the rest of `init`; do not return from the whole procedure.
4. When subsystem initialization succeeds, enable gamepad events with `sdl.SetGamepadEventsEnabled(true)`, as Newt does.
5. In that same success branch, obtain the connected IDs through `sdl.GetGamepads`. On failure, report and continue initialization with empty slots. On success, pass each ID to `open_gamepad` and free the native list afterward.

Finish the remaining existing initialization normally, including drawing and font setup, whether gamepad initialization succeeds or fails. Keyboard and mouse input remain available. Discovering no controllers is successful startup; it needs no error or fallback device.

Explicit discovery makes controllers available before the first `update`. SDL also queues added events for controllers connected during subsystem initialization. The duplicate check in `open_gamepad` prevents those events from registering a controller again or resetting its history. [Startup events](https://wiki.libsdl.org/SDL3/SDL_GamepadDeviceEvent), [enumeration ownership](https://wiki.libsdl.org/SDL3/SDL_GetGamepads)

No additional readiness field or retry timer is needed. Empty slots already give inactive query results and are skipped by native trigger sampling and handle cleanup. A failed subsystem initialization is not retried automatically. If the subsystem is running, a subsequent native added event can cause another device-acquisition attempt after an earlier open failure.

## Update and native events

### Beginning the interval

Alongside the existing input reset, visit the fixed table and:

- Clear `pressed` and `released`.
- Copy `triggers` to `previous_triggers`.

These are ordinary assignments for all eight records, including empty ones. They require neither native queries nor an extra lifecycle procedure.

### Event processing

Add these cases directly to `input_handle_event(event: sdl.Event)`:

| Event | Work |
|---|---|
| `GAMEPAD_ADDED` | Pass `event.gdevice.which` to `open_gamepad`. |
| `GAMEPAD_REMOVED` | Find the tracked slot, close its handle and clear the entire slot. An untracked ID is ignored. |
| `GAMEPAD_BUTTON_DOWN` | Find the slot and insert `GamepadButton(event.gbutton.button)` into `pressed`. |
| `GAMEPAD_BUTTON_UP` | Find the slot and insert the button into `released`. |

Native button events carry the documented native button enum. Their values need a cast, not a string translation table. Untracked devices are ignored. Axis events need no retained copy because sticks are queried directly and trigger samples are taken after polling.

Clearing a removed slot cancels its accumulated transitions and history. It does not manufacture releases. If another device takes that slot in the same update, it starts with empty button sets and its own trigger baseline. This preserves the rule that an empty slot always produces inactive input.

Keep forwarding every native event through the existing application event handler, after library processing. The removal callback therefore runs after the library has released its handle. Do not retain a borrowed handle across removal.

### After polling

For each occupied slot, query `.LEFT_TRIGGER` and `.RIGHT_TRIGGER`, convert each native value with `f32(value) / 32767`, and write `triggers`. Complete this before consulting the quit handler, so that handler sees the completed update state.

Do not copy `triggers` to `previous_triggers` again here. A newly opened slot has already initialized both samples, so connecting with a held trigger does not create a crossing.

Ordinary frame queries run after `update` returns. During a native event callback, button flags reflect events processed so far, while the final trigger sample has not yet been taken. No additional callback-time snapshot system is introduced.

The existing event loop performs native updates. There is no extra `sdl.UpdateGamepads()` call after polling, unlike Newt. [Automatic gamepad updates](https://wiki.libsdl.org/SDL3/SDL_UpdateGamepads)

Leave native focus/background-input behavior and mapping support with SDL. This feature adds no background-input hint or separate focus-loss reset policy. Remapping does not invalidate a second held-button cache because there is none.

## Slot queries and digital buttons

Slots are `0..<MAX_GAMEPADS`. Slot zero remains the default even if it is empty and another slot is occupied. Never silently select a different controller.

`pad_is_connected` returns whether its managed slot has a handle. `pad_count` derives occupancy by scanning the table; neither requires a native enumeration. These describe the managed table, refreshed by `update`, rather than separately sampling physical connection state.

Count is not an iteration bound: slots zero and two can be occupied while count is two. Applications can scan `0..<gd.MAX_GAMEPADS` and query each slot. Reconnection reuses the first empty slot, without guaranteeing the same physical controller receives its old slot.

Connections beyond capacity are left unopened. A controller ignored while the table was full is not automatically rediscovered when another disconnects; a later added event can acquire it. This is the existing fixed-capacity Newt policy, made explicit.

For a valid empty slot:

| Query | Result |
|---|---|
| `pad_is_connected`, button and trigger predicates | `false` |
| `pad_stick` | `{0, 0}` |
| `pad_trigger` | `0` |
| `pad_name` | `""` |
| `pad_type`, `pad_button_label` | `.UNKNOWN` |
| `pad_handle` | `nil` |

`pad_name`, `pad_type` and `pad_button_label` otherwise query their corresponding native functions. The name borrows SDL storage; it is not an allocated string result. Odin's native C-string conversion already maps nil to an empty string, so an extra native-name nil branch is unnecessary. [Installed conversion](C:/code/tools/Odin/base/runtime/internal.odin:590)

`pad_handle` borrows the slot's native resource. The application may use it for SDL queries and effects, but must not close that borrowed reference. Its validity ends when the slot is removed or shutdown releases it. Copy a name if independently owned lifetime is needed.

`pad_down` first handles an empty slot, then queries supplied buttons through `sdl.GetGamepadButton` until one is held. `pad_pressed` and `pad_released` directly test their respective sets. Empty records already have empty sets, so those two queries need no additional connection check.

Button flags remain independent and are not consumed. A press and release collected in the same interval can both be true while `pad_down` is false. This changes Newt's snapshot-comparison behavior to match NGDK's keyboard/mouse transitions.

Direct queries read SDL's maintained state, not a new hardware poll on every call. They still incur native calls and controller-mapping work. Do not cache them based on an unmeasured performance prediction.

## Stick normalization and deadzones

`pad_stick` selects `.LEFTX`/`.LEFTY` or `.RIGHTX`/`.RIGHTY`, queries the two axes, and normalizes each component:

- Negative native values divide by `32768`.
- Nonnegative native values divide by `32767`.

Both extremes then reach exactly `-1` and `1`; positive Y points downward. These ranges come from the gamepad API. Additional per-component clamps from Newt are unnecessary. [Native axis ranges](https://wiki.libsdl.org/SDL3/SDL_GetGamepadAxis)

`set_pad_deadzone` assigns `Input.pad_deadzone` after an earned `ensure` that `0 <= deadzone < 1`. Its description should state that it affects both analog sticks on every managed controller. It does not affect triggers. A value of one removes the usable range and makes the rescaling denominator zero; invalid values are rejected, not silently adjusted.

The setting takes effect on the next query. It is not sampled during `update` and requires no cache invalidation. Default `0.2` is the selected starting policy, not a claim of hardware calibration.

After `stick` contains the normalized `[2]f32` vector, keep the processing local to `pad_stick`:

```odin
magnitude := math.sqrt(stick.x * stick.x + stick.y * stick.y)
if magnitude <= Input.pad_deadzone {
	return {}
}

strength := (min(magnitude, 1) - Input.pad_deadzone) / (1 - Input.pad_deadzone)
return stick * (strength / magnitude)
```

The deadzone test proves the remaining magnitude is positive. When the deadzone is zero, a centered stick still returns through that test. No special zero-deadzone branch, epsilon or safe-normalize fallback is required. Preserve the original magnitude for direction normalization; only the magnitude used to calculate output strength is limited to one.

With a deadzone of `0.2`, magnitudes `0.2`, `0.4` and `1` produce strengths `0`, `0.25` and `1`. Direction is preserved. Vector length is limited to one at every valid deadzone setting.

Zero removes center suppression and deadzone rescaling. Vectors already within unit length remain unchanged; larger vectors are reduced to unit length while preserving direction:

```text
deadzone = 0
{0, 0}     -> {0, 0}
{0.3, 0.4} -> {0.3, 0.4}
{1, 1}     -> approximately {0.707, 0.707}
```

Applications needing unprocessed native axis values can use SDL through `pad_handle`.

This owns a useful input calculation, without allocating or storing processed results. The approach has established precedent in [Unity's stick deadzone](https://docs.unity3d.com/Packages/com.unity.inputsystem@1.4/manual/Processors.html#stick-deadzone) and [Microsoft's circular-deadzone example](https://learn.microsoft.com/en-us/windows/win32/xinput/getting-started-with-xinput#dead-zone); their wider configuration systems are not part of this proposal.

## Trigger queries

All trigger queries read the same retained samples. Do not make `pad_trigger` query SDL directly while the predicates use a different sampled value.

`pad_trigger` returns the selected current sample. The three predicates use a threshold greater than zero and at most one, defaulting to `0.5`:

| Query | Condition |
|---|---|
| `pad_trigger_down` | `current >= threshold` |
| `pad_trigger_pressed` | `previous < threshold && current >= threshold` |
| `pad_trigger_released` | `previous >= threshold && current < threshold` |

Retain Newt's threshold precondition using a direct `ensure` in each predicate. A positive threshold also makes a cleared slot naturally inactive without another nil guard. There is no shared threshold-check helper or stored per-trigger threshold.

Acquisition with an already held trigger, for example `0.8`, establishes `previous = current = 0.8`: value `0.8`, down true at the default threshold, and pressed false.

These queries describe crossings between samples, not every analog event in the interval. A squeeze and release entirely between samples can be missed. Changing the supplied threshold changes the comparison against those same samples; queries do not retain their callers' previous thresholds.

## Rumble commands

Keep strength values in `0..1` and nonnegative duration in seconds. Calculate the rounded native millisecond count and validate its representability with the other conversion preconditions, before returning for an empty or unsupported slot. Use direct `ensure` calls. Invalid values are misuse, independently of whether a controller happens to be present.

For a valid request:

1. Return quietly if the selected slot is empty.
2. Read `sdl.GetGamepadProperties(handle)`. If it returns zero, report that reading rumble support failed and return.
3. Read `PROP_GAMEPAD_CAP_RUMBLE_BOOLEAN` with a false default. Return quietly when standard rumble is unsupported.
4. If the checked millisecond count is zero, use zero for both native strengths. Otherwise, convert strengths to the nearest native `u16` values over `0..65535`.
5. Convert the already-checked whole millisecond count to `u32` and call `sdl.RumbleGamepad`.
6. If submission fails for this supported device, report the slot and native reason, then return normally.

The capability query distinguishes unsupported hardware from an attempted effect failing. The property-ID check is earned: SDL can allocate the property group lazily and return zero. Keep this state native rather than retaining a capability flag or property ID in each slot. [Property contract](https://wiki.libsdl.org/SDL3/SDL_GetGamepadProperties)

Use `math.round(f64(duration) * 1000)` as the local millisecond calculation. Require its result to fit `u32` before conversion. Widening before multiplication avoids an `f32` rounding step producing an out-of-range native count. Strength rounding remains comfortably within `f32` precision for `u16`.

`pad_stop_rumble(pad)` calls `pad_start_rumble(0, 0, 0, pad)`. SDL defines zero strengths as stopping the effect. This shares the full capability, reporting and submission rule without another private rumble helper. Use a diagnostic such as `could not set rumble for gamepad slot %d: %s`, which describes either operation accurately.

SDL owns effect replacement, timing and backend duration limits. No timer is retained or decremented by NGDK. Event processing continues through the existing update loop. [Native rumble contract](https://wiki.libsdl.org/SDL3/SDL_RumbleGamepad)

### Zero-duration behavior

A duration that rounds to zero milliseconds stops the current effect. Submit zero for both strengths and zero milliseconds, even when the requested strengths were nonzero. Apply this rule after rounding so a tiny positive duration, such as `0.0001` seconds, also stops rather than starting an indefinite effect.

This deliberately refines Newt's direct forwarding. In SDL 3.4.2, zero milliseconds with nonzero strengths does not schedule automatic expiration. Supplying zero strengths makes the timed-command contract predictable and reuses SDL's ordinary stop operation. It requires no minimum-duration substitution or library-owned timer. [Expiration implementation](https://github.com/libsdl-org/SDL/blob/release-3.4.2/src/joystick/SDL_joystick.c#L1919-L1956)

## Error and empty-state rules

| Condition | Behavior |
|---|---|
| Gamepad subsystem cannot initialize | Report, leave slots empty, skip gamepad discovery and continue the rest of initialization. |
| Enumerating initial controllers fails | Report and continue setup with empty slots; do not skip the rest of initialization. |
| Opening a device fails | Report once for that attempt and leave the slot empty. |
| No controller, unsupported button/axis or untracked native event | Defined inactive result; no diagnostic. |
| All controller slots are occupied | Leave additional devices unopened. |
| Unsupported standard rumble | Quiet no-op. |
| Valid rumble duration rounds to zero milliseconds | Submit zero strengths to stop the current effect. |
| Reading rumble support or submitting a supported effect fails | Report and return from the command. |
| Invalid deadzone, threshold or rumble conversion input | Earned `ensure`, with wording stating the valid range. |
| Out-of-range slot index | Caller error; use ordinary array indexing and Odin's existing bounds checks. |

A valid disconnected slot is not an invalid index. Do not clamp indices, choose another pad, turn invalid indices into inactive input, or add a checked slot-getter procedure. Disabling Odin's bounds checks does not make invalid indices supported usage.

Use the existing `report_error` path for operational failures, immediately passing native reasons. Suitable contextual bodies include:

```text
could not initialize gamepad input: <native reason>
could not list connected gamepads: <native reason>
could not open gamepad device <id>: <native reason>
could not read rumble support for gamepad slot <slot>: <native reason>
could not set rumble for gamepad slot <slot>: <native reason>
```

The reporter supplies the prefix and retained SDL error. Successful calls do not clear it. An expected empty query is not a failure, and no success boolean is added to the public commands.

Range-check messages should state the required input directly, for example `Gamepad deadzone must be at least 0 and less than 1` and `Gamepad trigger threshold must be greater than 0 and at most 1`. Rumble messages distinguish the low-frequency strength, high-frequency strength and duration. Keep these earned precondition failures on the existing panic path, outside the operational reporter.

## Shutdown

Close each occupied gamepad slot while SDL is still initialized. Delete the existing text buffer, then reset `Input = {}` so native handles and all input state are discarded together. Keep the existing final `sdl.Quit()`; no separate public input shutdown or matching gamepad-subsystem shutdown API is introduced.

The existing initialization contract and single shutdown path determine lifetime. Do not add partially initialized-resource recovery, reference counts above SDL, rumble cancellation timers or a second resource registry.

## Comments, reference and verification

Use the current short public procedure comments, without signature comments. Describe the user-facing operation. Keep detailed slot, lifetime, analog and zero-duration rules in the reference, with internal comments reserved for real flow boundaries and invariants.

The reference should show ordinary input examples and explain:

- Zero-based slots, holes, capacity and controller/player assignment.
- ANY button queries, named pad selection, and independent transition flags.
- Shared deadzone scope and the consistent unit-length limit, including at deadzone zero.
- Sampled trigger crossings and the baseline on connection.
- Rumble strength/duration units, unsupported-device behavior and zero milliseconds.
- Borrowed native handles and names.

Follow existing reference formatting. Update the API index and the stale gamepad paragraph in `notes/EXPLORATION.md` when implementing. Leave unrelated proposals and the implementation record alone.

For implementation verification, run one library check and rebuild the existing hello executable. If hardware is available, use a short manual pass for button transitions, the two sticks, trigger crossings, rumble and unplug/reconnect behavior. Inspect a held trigger during connection and more than one occupied slot. Small scratch validation is permitted where it resolves a specific uncertainty, then removed. No persistent test suite or separate harness is proposed.

Check the deadzone arithmetic at the default and zero settings, including centered and diagonal vectors. Verify that rounded zero-millisecond rumble requests submit zero strengths, and that the subsystem-failure branch reaches the remaining initialization. Review every changed procedure and the surrounding runtime ordering visually. Without controller hardware, state that physical input, disconnection and rumble were not exercised rather than inferring success from compilation.

## Inferred implementation choices

These are implementation recommendations beyond the discussed contract. The consistent stick-length limit, nonfatal gamepad initialization and zero-millisecond stopping rule are accepted refinements from the subsequent review, incorporated above.

1. **Placement:** add `gamepad.odin` for the new domain, retain all input state under `Input`, and add the small event cases directly to the existing dispatcher. Use a separate gamepad reference page in the same package reference.
2. **Capacity spelling:** use public `MAX_GAMEPADS`, following Newt and the full `Gamepad*` type names, while procedure names use `pad_*`.
3. **Native ID lookup:** use `GetGamepadFromID` plus handle comparison, refining the earlier suggestion of repeatedly deriving candidate IDs. No stored ID or lookup map is needed.
4. **Private boundaries:** retain only the shared slot search and acquisition operations initially. Keep reset, sampling and shutdown loops explicit in their existing runtime phases.
5. **Initialization placement:** keep gamepad event setup and startup enumeration inside the native-initialization success branch in the existing input setup block. Continue the remaining setup after a failure, using empty slots without retaining another readiness field.
6. **Capacity and removal:** follow Newt's simple fixed-table policy, including ignoring excess connections without automatic backfill, clearing transition history on removal, and not retaining a failed-device/retry list.
7. **Argument policy:** use native array bounds checks for slot misuse and direct earned range checks for deadzone, threshold and rumble conversion inputs. A valid empty slot remains ordinary usage.
8. **Rumble integration:** query native capability at command time, report a failed property query or supported submission, and implement stop through the public start operation with zero strengths. Use `f64` locally for milliseconds and check representability before the native cast. Apply the agreed zero-strength rule after rounding, without another procedure or retained state.
9. **Scope of this document:** specify the full gamepad milestone with the shared deadzone setting from `pad.pdf` and the subsequent reviewed behavior. The PDF's earlier per-query deadzone argument is superseded.
