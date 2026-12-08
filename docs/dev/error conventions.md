# Error and Diagnostic Policy

## Principles

- Ordinary game code should not require routine error-handling branches.
- Failures should be observable, not silently concealed.
- Expose failure results when the intended caller needs to decide how to proceed.
- Terminate when continued execution would violate an essential invariant.
- Do not introduce error machinery without a concrete requirement.

The failure policy of an operation is determined by its semantics, not by the return types of the underlying native functions.

## Failure conventions

| Condition | Behaviour |
|---|---|
| Essential initialization fails | Report and exit with status 1. |
| A checked NGDK-owned Odin allocation fails | Report and exit with status 1. |
| Programming error or broken invariant | Enforce an earned check with `ensure`, or `panic` when already detected. |
| Resource acquisition fails | Report and return a documented empty value. |
| A supported empty resource is consumed | No-op, without repeating the diagnostic. |
| An ordinary command or draw submission fails | Report and return, provided the underlying state remains usable. |
| A public operation's failure requires an intended caller decision | Return a documented failure value. |
| A native failure condition is excluded by established preconditions | No redundant check. |

An empty value is only valid where the operation explicitly defines its meaning. Do not introduce arbitrary defaults, fallback resources or silent substitutions.

Name the intended caller decision before adding a public success flag. Resource acquisition supplies a usable resource or an empty value the caller can act on. Ordinary commands such as texture uploads and text-input activation report failures without a public success result. A possible failure or hypothetical retry is insufficient reason to expose a boolean.

Private status results serve the library's own control flow. Returning failure to stop layout or drawing before using unavailable glyph data is a concrete use; it does not require a public failure result.

## Allocation failures

Failed internal Odin allocations are terminal, including temporary C strings, retained source bytes, font records, container growth and reusable buffers. This rule takes precedence over the ordinary resource-load or command result at those allocation sites. The same failure rule applies when a custom allocator is supplied.

Keep necessary allocation checks: Odin operations such as `append` can fail without stopping execution. Report the actual allocator error locally and exit. Do not roll back partial construction, release acquired resources or propagate a recoverable failure before termination.

Caller-owned outputs follow their documented contracts. `clipboard_get_text(allocator)` reports a failed copy allocation and returns an empty string; its result belongs to the caller.

Native failures keep their existing operation-specific behavior, even when caused by native memory exhaustion. Do not parse SDL error strings to classify native allocation failures.

## Diagnostics

Use the private `report_error` procedure in `ngdk.odin` for reported failures. It formats the message, publishes it through `sdl.SetError` and prints the stored message to stderr. A visible or captured terminal is the expected development environment.

Printed and retrievable diagnostics have the same wording:

```text
ngdk: could not load texture 'player.png': <native reason>
```

Call sites supply the failed operation, relevant input and reason. The reporter adds `ngdk:`. Describe the operation rather than requiring a procedure name in every diagnostic.

A diagnostic should identify:

- The failed operation.
- Relevant input, such as an asset path.
- The reason for failure.

When SDL reports failure, pass its reason from `sdl.GetError()` immediately. The native return value establishes failure; the error string explains it. For a failure originating in Odin or NGDK, supply the actual local reason instead of appending an unrelated old SDL error.

Report a failure once, at the point where sufficient context is available.

Private routines may set an unprefixed cause through `sdl.SetError` without printing when their caller supplies the useful context. For example, `create_bitmap_font` supplies the cause for a mapping that exceeds image capacity; its caller reports the path or byte count and cell dimensions. Do not report at both levels or wrap an already-published diagnostic again.

The reporter formats borrowed native reasons into independent storage before replacing SDL's error buffer. Use a fixed native format string when publishing. Its temporary C string is allocated and released through Odin's standard heap allocator, independently of the caller's allocator and NGDK's resource allocator. SDL owns the retained copy. `SetError` returns false by convention; its result is not a publication-success flag.

Diagnostic formatting may itself fail during heap exhaustion. Accept that limitation without emergency buffers or secondary reporting paths.

The stored message has no added trailing newline. Printing adds the output newline.

## Error retrieval

`ngdk.get_error()` returns the latest diagnostic as an Odin `string`, borrowing SDL's error storage. After a reported NGDK failure, this is the complete `ngdk:` message, including the operation, relevant input and reason. NGDK and direct SDL calls share this storage; direct SDL calls can replace it with a native message.

- Retrieve the explanation immediately after an operation returns a failure value, such as `nil`.
- Successful operations do not deliberately clear the message. Later SDL/NGDK calls can replace it, even when they succeed. Never use the presence of a message as a failure test.
- Copy the string with `strings.clone` if it must survive further SDL/NGDK calls. The caller owns that copy and releases it when finished.

A public operation returning operational failure must leave its complete diagnostic in this shared storage. Preserve native reasons within that message. Cleanup must not replace the explanation before the caller can retrieve it.

Earned checks using `ensure` or `panic` retain their existing behavior outside the reporter. Existing nonfatal diagnostics, such as invalid mouse-button queries, use the reporter and retain their existing empty result. Essential startup failures call the reporter and then exit rather than return failure.

These lifetime and retrieval rules follow [SDL_GetError](https://wiki.libsdl.org/SDL3/SDL_GetError). Library-originated messages use [SDL_SetError](https://wiki.libsdl.org/SDL3/SDL_SetError).

## Native error checking

Inspect the native operation's actual contract and failure conditions.

Check results when failure is possible under valid usage and handling that failure is necessary to uphold the library's contract.

A known failure path does not establish a requirement to compensate for it. Identify the circumstance, consequence and benefit before adding ownership or recovery responsibilities.

Do not mechanically check every native return value. Trust established preconditions and existing runtime checks. Do not duplicate native validation without a reason.

If required setup fails, abandon the dependent operation instead of continuing with the previous state. For example, a failed texture blend-mode change must stop that draw rather than submit it with the old mode.

## State and ownership

When an operation reports success, its documented guarantees must hold.

Do not publish partially initialized resources or continue using outputs from failed operations.

When execution continues after failure, the remaining state must be usable according to its documented contract. When execution terminates, recovery and rollback are unnecessary.

## Termination

Use `ensure(condition, message)` for mandatory precondition or invariant checks. Use `panic(message)` when a branch has already identified a programming error. Both use Odin's panic handler, which prints a diagnostic and traps by default.

Checks must still earn their existence. This convention does not require validation of every argument or duplicate checks for failures excluded by established preconditions.

Use `report_error` followed by `os.exit(1)` for explicitly terminal operational failures. The reporter itself returns normally and does not choose control flow.

`assert` is for optional development-time verification. It can be removed with `-disable-assert`; `ensure` remains active. Do not rely on removable assertions for mandatory failure handling.

## Abstraction discipline

Use native failure values, ordinary Odin return values and existing diagnostic facilities.

Do not introduce custom error objects, separate NGDK error state, logging infrastructure, callbacks, propagation layers or fallible variants without a demonstrated requirement.

When introducing an operation, establish its failure contract before implementing its failure handling. If the existing policy does not determine a sensible outcome, the contract is underspecified. Resolve it explicitly rather than inventing behaviour.
