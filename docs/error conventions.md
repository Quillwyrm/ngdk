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
| Programming error or broken invariant | Enforce an earned check with `ensure`, or `panic` when already detected. |
| Resource acquisition fails | Report and return a documented empty value. |
| A supported empty resource is consumed | No-op, without repeating the diagnostic. |
| An ordinary command or draw submission fails | Report and return, provided the underlying state remains usable. |
| A public operation's failure requires an intended caller decision | Return a documented failure value. |
| A native failure condition is excluded by established preconditions | No redundant check. |

An empty value is only valid where the operation explicitly defines its meaning. Do not introduce arbitrary defaults, fallback resources or silent substitutions.

Name the intended caller decision before adding a public success flag. Resource acquisition supplies a usable resource or an empty value the caller can act on. Ordinary commands such as texture uploads and text-input activation report failures without a public success result. A possible failure or hypothetical retry is insufficient reason to expose a boolean.

Private status results serve the library's own control flow. Returning failure to stop layout or drawing before using unavailable glyph data is a concrete use; it does not require a public failure result.

## Diagnostics

Use `fmt.eprintln` or `fmt.eprintfln` to report failures to stderr. A visible or captured terminal is the expected development environment.

A diagnostic should identify:

- The failed operation.
- Relevant input, such as an asset path.
- The reason for failure.

When SDL reports failure, obtain its diagnostic through `sdl.GetError()` immediately. The native return value establishes failure; the error string explains it. Never use the presence of an SDL error string as a failure test.

Report a failure once, at the point where sufficient context is available.

## Error retrieval

`ngdk.get_error()` returns the failure reason as an Odin `string`, borrowing SDL's error storage. NGDK and direct SDL calls share this storage; NGDK does not maintain a separate last-error value. The printed diagnostic adds the operation and relevant input to that reason.

- Retrieve the explanation immediately after an operation returns a failure value, such as `nil`.
- Successful operations do not necessarily clear the message. Later SDL/NGDK calls can replace it, even when they succeed. Never use the presence of a message as a failure test.
- Copy the string with `strings.clone` if it must survive further SDL/NGDK calls. The caller owns that copy and releases it when finished.

An operation returning operational failure must leave a relevant explanation in this shared storage. Preserve native SDL explanations. For failures originating in NGDK, use `sdl.SetError` before reporting and returning failure. Cleanup and reporting must not replace the explanation before the caller can retrieve it.

Programming errors use `ensure` or `panic`; they do not need to populate error storage. Essential startup failures report and exit rather than return failure.

These lifetime and retrieval rules follow [SDL_GetError](https://wiki.libsdl.org/SDL3/SDL_GetError). Library-originated messages use [SDL_SetError](https://wiki.libsdl.org/SDL3/SDL_SetError).

## Native error checking

Inspect the native operation's actual contract and failure conditions.

Check results when failure is possible under valid usage and handling that failure is necessary to uphold the library's contract.

Do not mechanically check every native return value. Trust established preconditions and existing runtime checks. Do not duplicate native validation without a reason.

If required setup fails, abandon the dependent operation instead of continuing with the previous state. For example, a failed texture blend-mode change must stop that draw rather than submit it with the old mode.

## State and ownership

When an operation reports success, its documented guarantees must hold.

Do not publish partially initialized resources or continue using outputs from failed operations.

When execution continues after failure, the remaining state must be usable according to its documented contract. When execution terminates, recovery and rollback are unnecessary.

## Termination

Use `ensure(condition, message)` for mandatory precondition or invariant checks. Use `panic(message)` when a branch has already identified a programming error. Both use Odin's panic handler, which prints a diagnostic and traps by default.

Checks must still earn their existence. This convention does not require validation of every argument or duplicate checks for failures excluded by established preconditions.

Use a diagnostic followed by `os.exit(1)` for explicitly terminal operational failures.

`assert` is for optional development-time verification. It can be removed with `-disable-assert`; `ensure` remains active. Do not rely on removable assertions for mandatory failure handling.

## Abstraction discipline

Use native failure values, ordinary Odin return values and existing diagnostic facilities.

Do not introduce custom error objects, separate NGDK error state, logging infrastructure, callbacks, propagation layers or fallible variants without a demonstrated requirement.

When introducing an operation, establish its failure contract before implementing its failure handling. If the existing policy does not determine a sensible outcome, the contract is underspecified. Resolve it explicitly rather than inventing behaviour.
