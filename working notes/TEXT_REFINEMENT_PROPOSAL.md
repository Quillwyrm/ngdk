# Text implementation refinements

Status: proposal for review. No implementation changes are included in this document.

This proposal follows the audit of [text.odin](../ngdk/text.odin), especially allocation, private procedure contracts, layout modes and failure handling. [AGENTS.md](../AGENTS.md), [review checklist.md](<../review checklist.md>) and [error conventions.md](<../error conventions.md>) govern the work.

The current source is the baseline. [TEXT_PROPOSAL.md](TEXT_PROPOSAL.md) describes the earlier milestone and still says it is unimplemented, although the milestone now exists. Its captured-allocator policy, combined metrics/image acquisition, runtime layout flags and kerning-failure propagation conflict with the refinements proposed here. Those portions should not govern a later implementation of this document. This revision also incorporates the final tab direction in `refine.pdf` and the subsequent metrics-first acquisition discussion.

## 1. What changes and why

| Current implementation | Proposed refinement | Reason |
|---|---|---|
| `Text.allocator` captures the initialization allocator | Use ordinary context allocation | Remove an additional allocation policy that current usage does not require. State the matching-allocator responsibility explicitly. |
| `Font.scale_mode` | `Font.texture_filter` | Describe nearest/linear texture filtering using the package's existing vocabulary. Preserve its load-time snapshot. |
| `font_glyph` combines cached metrics and image upload | Metrics-only `get_or_create_glyph`, followed by `upload_glyph` when accepted drawing placement needs an image | Resolve wrapping before image acquisition, reusing the same cache-entry pointer. |
| Layout and fitting each calculate a tab advance | Use the native tab glyph, or synthesize an invisible cached tab when absent | Put fallback metrics in acquisition so layout and fitting use the ordinary glyph advance. |
| Private comments omit behavior or describe only pointer restrictions | Short contract comments above substantial private operations | Explain inputs, results, mutations and the important lifetime rule before local implementation details. |
| Runtime `emit_geometry` and `wrapped` choices | Compile-time geometry and wrapping choices | Public callers already determine which work is required. Exclude the other work from each generated path. |
| Wrapping checkpoints updated for unrestricted text | Compile those declarations and updates only into wrapped paths | Unrestricted layout has no use for separator-break checkpoints or trailing-separator trimming. |
| `glyph_gap` returns a success flag | Return the spacing adjustment directly | Remove kerning-specific diagnostic propagation under the explicit policy in section 7. |
| Constructor errors name the initialization allocator and discard its error | Report the failed memory allocation and actual allocator error | Supply a useful reason through both the loader diagnostic and `get_error()`. |

Public procedure names and parameters remain as implemented. Allocation, native-tab handling and exceptional kerning behavior have explicit policy changes below. The purpose is to improve the representation and execution paths, rather than preserve the current private signatures.

## 2. Ordinary allocation and resource lifetime

### Proposed allocation contract

Use the same persistent `context.allocator` for initialization, font loading, font destruction and shutdown. In ordinary application code this is the default heap allocator and requires no allocator setup.

Allocate font records with ordinary `new(Font)`. Initialize their maps and atlas arrays with ordinary `make`. Release the record with ordinary `free(font)`, after releasing its contents. Initialize the shared text arrays under the context active in `init`.

Remove `Text.allocator`, its initialization assignment and explicit uses as an allocation/free argument. Keep `core:mem` because atlas upload uses its pointer and copy operations.

This is a narrower guarantee than the current implementation. A caller cannot load a font through one allocator and later destroy its raw record through a different allocator. Applications that replace the normal context allocator must honor the documented rule; the library will not store an additional allocator per font or reset the caller's context.

### What Odin already remembers

| Allocation | Allocator behavior |
|---|---|
| Raw `Font` record | `new` uses the current allocator; `free` uses the current allocator. The pointer contains no allocator metadata. |
| Glyph map | Remembers its allocator for subsequent growth and deletion. |
| Atlas-page array | Remembers its allocator for subsequent growth and deletion. |
| Shared font/geometry/index arrays | Remember the allocator selected during initialization. |
| SDL_ttf font, glyph surface and SDL texture | Native resource allocation and cleanup, independent of Odin containers. |

Drawing and measurement can run under a different current allocator: the retained containers already know where to obtain their storage. Their backing allocators must still be alive. The raw font record is not allocated or freed during an ordinary draw.

Removing the saved allocator does not introduce automatic cleanup. `destroy_font` still releases the native font, atlas textures, map, page array and record. Shutdown still releases remaining fonts and shared buffers before the renderer is destroyed.

Keep the existing initialization-allocator lifetime note because input and text buffers retain that allocator. Extend the relevant loader/destruction/shutdown notes with the matching-allocator requirement for font records. Do not replace the lifetime note with an inaccurate claim that everything always uses the heap.

### Why choose this policy

The inspected Obel source uses ordinary `new`, `make` and `free` under the application's allocation context. That is sufficient for the normal allocation model being used here. Capturing one allocator is a legitimate alternative when independence from later caller allocators is required; that extra guarantee has not been established as a requirement for this library.

Newt supplies a different precedent: its Lua entries reset the context, and its application font records are Lua userdata. It does not establish the allocation contract for this native Odin surface.

## 3. Keep the filter snapshot, clarify its name

Rename `Font.scale_mode` to `texture_filter`. Keep its native `sdl.ScaleMode` type.

At font loading, read the renderer's default texture filter. Apply that value to every atlas page subsequently created for this font.

For example, a font loaded while the default is nearest keeps nearest filtering even if the application later changes the default to linear for other resources. Otherwise a font's old and new atlas pages could use different filters and make characters from the same font look inconsistent.

This field preserves a resource setting across lazy page creation. It is unrelated to the scale passed to `draw_text`, and it cannot be derived from an atlas at loading time because no atlas may exist yet.

## 4. Separate cached metrics from image upload

### Cached glyph records

Replace `font_glyph` with metrics-only `get_or_create_glyph`. It takes the font and source codepoint and returns a pointer to the cached record, or nil after a reported metrics-acquisition failure.

1. Return the existing record on a cache hit.
2. On a cache miss, acquire metrics and create the cache entry.
3. Use the canonical missing-glyph entry for unavailable ordinary codepoints. An unavailable tab uses the distinct synthesized record described below.
4. Leave image acquisition to accepted drawing placement.

The operation neither rasterizes glyph images nor creates atlas textures. It has no image boolean, runtime or compile-time. Drawing, full measurement and prefix fitting use the same metrics acquisition operation.

The returned pointer refers directly to the map entry. Consume it before another insertion into that map. Native font queries and growth of the separate atlas array do not invalidate it. Copying the entry into a second working record is unnecessary.

### Image acquisition and upload

Add private `upload_glyph`, taking the font, original source codepoint and existing cache-entry pointer. It returns true after successful image publication, or reports the acquisition failure once and returns false.

Call it only after the current placement has been accepted, when the glyph has nonzero image bounds and its texture is absent. Already-uploaded and image-free glyphs skip the procedure entirely. These facts are established at the call site; do not repeat their checks inside the upload operation.

Move the existing native image acquisition, image-type check, shelf placement and padded upload into this boundary. Preserve publication after successful upload: update the entry's texture/source rectangle and the shelf cursor only after unlocking. A failed upload leaves the metrics usable and image absent; a later drawing call can retry.

The upload operation receives the record it must modify. It performs no lookup or insertion in the font's glyph map. For native image selection, use `ttf.FontHasGlyph` to choose `GetGlyphImage` for a supported source codepoint or `GetGlyphImageForIndex` with index zero for the canonical missing glyph. This adds an availability query only when an image actually needs acquiring, not for every already-uploaded glyph. No missing flag or native-index field is added to `CachedGlyph`.

Because upload inserts nothing into the glyph map, the entry pointer remains valid through this operation. Atlas-array growth affects different storage. This separation gives wrapping a decision point between metrics and image acquisition without a second cache lookup per drawn character.

### Native tabs and synthesized tab metrics

Resolve tabs in `get_or_create_glyph`:

- If the font contains a tab glyph, acquire its native metrics normally.
- Otherwise, get the space glyph's metrics and cache a distinct invisible record under `'\t'`, with advance equal to four times the space advance.
- Copy the space advance into a local value before inserting the tab record. The insertion can invalidate the space-entry pointer.
- Keep the synthetic record's image bounds zero and texture absent. It naturally skips upload and geometry emission.

After acquisition, layout and prefix fitting use the returned advance for tabs exactly as for other characters. Remove their separate four-space calculations. Retain tab recognition for control acceptance and wrapping separators, and retain the existing no-kerning-across-tabs spacing rule.

Remove the current blanket `codepoint != '\t'` condition from geometry emission. A native tab with a visible image follows ordinary drawing; the synthetic tab has no image area and requires no special exclusion. Ordinary letter spacing still applies once at each character boundary.

There are no tab stops or tab-width settings. An application implementing editor layout can position separate text runs itself.

Keep the public native-query contracts: `font_has_glyph('\t')` reports whether the font itself contains a tab, and `glyph_metrics('\t')` returns native metrics. Neither promises synthesized layout metrics. `measure_text` and `measure_text_fit` use the cached layout record and therefore agree with drawing. Do not populate the rendering cache from the native property queries to conceal this distinction.

The current original proposal already specifies one fixed-width tab character rather than four literal space placements. The PDF's drift criticism concerns an older version. The change here is native-tab preference and fallback ownership within acquisition.

## 5. Separate the actual work at compile time

### The two choices

Every public entry point already determines whether it builds drawing geometry and whether it wraps:

| Entry point | Build geometry | Wrap |
|---|---|---|
| `measure_text` | No | No |
| `measure_text_wrap` | No | Yes |
| `draw_text` | Yes | No |
| `draw_text_wrap` | Yes | Yes |

Use Odin constant procedure parameters for these two choices, with `when` selecting the relevant code. Candidate private names are `BUILD_GEOMETRY` and `WRAPPED`. These are compile-time inputs, not stored state or public options.

Odin's own `core:container/bit_array` uses a constant boolean parameter and `when` for two versions of one iterator. The same language mechanism applies to these four existing uses. It produces separate compiled paths from one maintained source algorithm.

`draw_text_block` receives/forwards the wrapping choice as a compile-time parameter. It always builds geometry. Glyph acquisition has no image-mode variants: all paths acquire metrics through `get_or_create_glyph`, and only the geometry-building path can call `upload_glyph` after accepting placement.

The numeric width is a runtime layout value in wrapped calls. Unrestricted callers may still pass zero for the unused width argument, but width zero no longer determines which algorithm is selected. Positive wrapping width remains a documented public precondition.

### Exclude declarations and updates, not just the final branch

Natural layout needs the source byte offset, pen, previous character, line count and completed line widths.

Only wrapped layout needs:

- Whether the current line has non-separator content.
- The width immediately after the last content character.
- The latest usable separator boundary, its source offset and its preceding width.
- Overflow handling, word-prefix restart and trailing-separator trimming.

Only geometry-building paths need:

- Font ascent and baseline placement for visible quads.
- Alignment arithmetic that mutates vertex ranges.
- Glyph-image acquisition, UV calculation and quad construction.
- Geometry counts at line, content and separator checkpoints.

Place those declarations, updates and blocks inside the corresponding compile-time branches. Group meaningful phases rather than scattering small `when` blocks around individual statements. Measurement must not read or mutate the shared vertex/texture arrays or acquire images. Unrestricted drawing must not maintain word-break checkpoints. Tab advances come from the cached record; only acquisition handles a missing tab.

`measure_text_fit` remains its own first-line scan. It uses the same metrics acquisition and character-gap rule; it does not need the complete multiline/wrapping machinery or image upload.

### Per-character drawing flow

After handling line breaks and ignored controls:

1. Get or create the cached metrics record.
2. Calculate the character gap, candidate position and next pen position.
3. Resolve wrapping. If this character triggers a break, finish/restart the line before acquiring its image.
4. For an accepted character with nonzero image bounds, upload the image only if its texture is absent.
5. Append a quad if the record has an image, then commit the pen/source position and relevant checkpoints. Image-free characters still contribute their advance.

Keep the normal acceptance and publication steps local in the scan. Do not call metrics acquisition a second time for image upload, and do not introduce a positioned-glyph array or extra retained state to bridge the phases.

Acceptance is provisional at the character level. A later character may cause the current word's earlier quads to be discarded. Images acquired for that prefix remain cached. This ordering avoids acquiring the currently rejected character's image before its placement is resolved; it does not eliminate all speculative acquisition.

### Cost and limits

This removes runtime decisions about which of the four operations is being performed. It does not remove work intrinsic to the selected operation: decoding, cache lookup, pair spacing, glyph placement or SDL submission.

There can be four compiled layout variants and two common drawing variants. Metrics acquisition and image upload each have one implementation, with no image-mode specialization. This trades some generated layout code size for separate execution paths without maintaining handwritten copies of the algorithm. No particular frame-time improvement is claimed.

Do not introduce a layout configuration object, callback, iterator protocol or a new set of wrapper procedures around these choices.

## 6. Retain geometry as the drawing layout's working data

Continue generating glyph rectangles in text-local coordinates as drawing layout progresses. Here, geometry means four CPU-side vertices for each visible glyph; it has not yet been submitted to SDL.

At line completion, adjust that line's vertices for alignment. Once the complete block's dimensions are known, apply block alignment, normalized origin, per-call placement and the inherited transform. Submit consecutive equal-texture runs in source order.

Keep the existing two-part alignment rule: subtract alignment times line width when completing a line; add alignment times block width during final placement. It avoids retaining a line table when the longest unrestricted line is discovered later.

This representation has a concrete cost: wrapping can discard the unfinished word's quads and revisit its prefix on the next line. Keep that flow local and visibly separate from accepted character placement. Image acquisition happens after accepting each character's placement, but images for an earlier accepted word prefix may still remain cached when a later character triggers wrapping.

The alternative line-table design would store source ranges and widths, then perform another positioning walk to generate geometry. Positioned-glyph records would add another per-glyph representation before vertices. Neither is a free simplification. Retaining direct local geometry is the recommendation here because the rectangles are already required for drawing and support alignment without another representation.

Preserve the reusable index prefix across draws. Vertex and quad-texture arrays clear at draw entry; indices retain their initialized length and contents until shutdown. Preserve the existing shelf representation, canonical missing glyph and native texture pointers.

## 7. Distinguish earned failure checks from optional pair correction

### Actual resource acquisition

Keep checks for acquiring native metrics/images, creating an atlas, and locking its upload region. These operations can fail with a live font and correct application code. A failed acquisition cannot supply the resource or outputs that following code requires.

Keep `layout_text`'s private success result for these failures. A nil result from `get_or_create_glyph` or false from `upload_glyph` abandons the calculation after the acquisition point reports once. Drawing submits none of that call's incomplete geometry. Measurement returns its documented empty result and never calls upload. A later operation may retry an image that was not successfully uploaded.

Whole-string failure behavior is a chosen drawing contract, not a memory-safety requirement or a rule imposed by the general error document. The alternative would be to continue drawing around missing images or submit a prefix. This proposal retains abandonment of the current draw because it gives one clear result for acquisition failure and already requires only a direct private return signal. It adds no rollback system or public success flag.

Keep the existing distinctions for other failures:

- Essential text initialization failure reports and exits.
- Application font loading failure reports and returns nil.
- Lazy Odin cache/geometry allocation failure reports the actual error and exits, as specified by the text milestone.
- Geometry submission failure reports and stops the remaining runs, leaving earlier submitted work intact.
- Missing ordinary codepoints quietly use the canonical missing glyph; missing tabs use their synthesized spacing record.
- Empty strings and documented nil destruction remain ordinary operations.

Do not infer new precondition guards from this review. Existing atlas-fit tests, empty-glyph handling and buffer bounds required by the algorithm are actual data decisions, rather than checks for hypothetical API misuse.

### Pair spacing

Keep `glyph_gap` as the shared spacing primitive. Its inputs are the font and previous/current source codepoints. Return the horizontal adjustment directly as `f32`:

- No previous character: zero.
- Either character is a tab: additional letter spacing only.
- Otherwise: native kerning plus additional letter spacing.

Remove its separate success result, diagnostic branch and the corresponding checks in full layout and prefix fitting.

This needs an explicit policy: use SDL_ttf's kerning output directly without propagating its boolean. In the inspected SDL_ttf 3.2.2 implementation the output starts at zero, so an unexpected native kerning failure contributes zero native adjustment and layout continues. Letter spacing still applies. This does not substitute zero for failed glyph metrics or images.

The inspected TrueType and CFF implementations support this simplification for ordinary valid fonts. They do not prove that every FreeType format or future implementation is incapable of failure. This is deliberately less strict handling of an optional pair adjustment, rather than a claim that all native return values may be ignored.

## 8. Improve failure reasons without adding an error layer

Replace allocator-selection terminology with the failed memory operation and its actual error. For example:

```text
Could not allocate memory for the font (Out_Of_Memory)
Could not allocate memory to track loaded fonts (Mode_Not_Implemented)
```

These illustrate distinct actual allocator results. Do not label every allocator error as exhausted memory. `load_font` already supplies the path, requested size and operation when it prints the reason.

Preserve the actual error in both constructor branches instead of discarding it. Format the short reason with `fmt.bprintf` into a local fixed buffer, then copy that string into SDL's error storage using SDL's supported string formatting. A precision-limited `%.*s` conversion can consume its pointer and length without an extra allocated CString. Do not pass Odin's `%v` formatting to SDL's C formatter.

Use a buffer large enough for the fixed phrase and the known allocator-enum spellings. User paths do not enter that buffer. Keep this formatting local at the actual failure branches; it does not justify an error object, generic formatting helper, persistent error buffer or another allocation while handling allocation failure.

Complete cleanup before publishing the final locally generated SDL error, then let the public loader report once. Preserve native SDL failure reasons as currently required by `get_error()`.

Apply the same wording criterion to the font-path allocation failure: identify memory for the path and retain the actual error, rather than referring to the caller's allocator selection. Unrelated texture/system error strings are outside this refinement.

## 9. Comments, organization and readability

Add short contract comments to the substantial private operations:

| Operation | What its comment must explain |
|---|---|
| `font_create` | Takes ownership of the native font on both success and failure; registers a complete resource last. |
| `font_release` | Releases one font's contents and record; does not change selection or the ownership list. |
| `get_or_create_glyph` | Retrieves/acquires metrics, resolves missing glyphs and tab fallback, returns nil on acquisition failure and exposes a temporary map-entry pointer. |
| `upload_glyph` | Acquires and uploads an image for the supplied nonempty record with no texture, publishes after success, and returns false after reporting failure. Performs no glyph-map insertion. |
| `glyph_gap` | Returns the adjustment before the current character, including kerning/letter-spacing and the first-character/tab rules. |
| `layout_text` | Computes dimensions; its compile-time geometry variant also fills local vertex/texture buffers. Explains failure result and units. |
| `draw_text_block` | Lays out the selected font, applies final placement and submits ordered texture runs; its wrapping choice is compile-time. |

The comment should explain the operation before describing restrictions. Use two or three clear sentences where sufficient; the table is not a requirement to transcribe every item as a separate comment line. Local comments should explain checkpoints, publication order and coordinate arithmetic where they are otherwise hard to see.

Keep the file ordered as data/state, resource primitives, metrics acquisition, image upload, spacing/layout, common drawing, then public resource/state/measurement/query/drawing entries. Keep natural blank-line groups, one-line readable signatures/calls and the established section markers. Public tooltip signatures retain their `//#` form and two trailing spaces.

Do not extract helpers for font resolution, alignment-factor conversion, rectangle fit, quad append, checkpoint reset or SDL error printing. The existing ownership/acquisition/layout boundaries remain candidates judged against the resulting code, not an inventory that must be mechanically implemented.

## 10. Implementation scope and review

Implementation should affect `ngdk/text.odin` and text-related initialization, cleanup and tooltip wording in `ngdk/ngdk.odin`. The font assets and graphics implementation require no changes for these refinements.

Preserve current public text semantics except the explicit native-tab preference in section 4. Preserve codepoint decoding, other control handling, explicit blank lines, indentation, wrapping, trailing whitespace, negative spacing, alignment, origin and transforms. Update the tab tooltip to describe native tab metrics with the four-space fallback. Preserve font selection/destruction and the native handle access contract.

Review the resulting paths directly: ordinary measurement contains neither wrap checkpoints nor geometry work; wrapped measurement contains no geometry work; only drawing variants can upload images, after accepting placement. Already-uploaded glyphs perform no second cache lookup or upload call. All matching dimensions follow the same placement rules. Check synthetic tabs, native tabs and canonical missing glyphs against the stated acquisition rules without introducing new public query behavior.

A focused compile check and disposable manual validation are enough when implementing. Do not add a test suite, harness, benchmark project, sample changes, DLL staging or implementation-record work as part of this proposal.

## Proposed policy choices requiring review

1. **Allocation:** ordinary context allocation replaces the captured initialization allocator. Matching raw font allocation/free is the application's responsibility; use one persistent allocator for init/load/destroy/shutdown.
2. **Layout modes:** use compile-time geometry/wrapping choices. This is a concrete recommendation following the overhead discussion, not a claim that runtime booleans are inherently bad.
3. **Kerning failure:** stop propagating native kerning failure and use its initialized adjustment. This changes an exceptional failure path; the inspected ordinary font drivers support the choice without proving every native format infallible.
4. **Acquisition failure:** retain the private layout success flag and abandonment of the current draw for actual glyph/image/atlas acquisition failure. This behavior is selected for this operation, not mandated as a universal atomic-drawing policy.
5. **Geometry representation:** retain direct local glyph quads as drawing layout's working data. A line-table rewrite is not part of the recommendation.
6. **Acquisition ordering:** acquire metrics, resolve placement/wrapping, then conditionally upload through the same cache-entry pointer. This replaces combined metrics/image acquisition and removes its image flag and specialized variants.
7. **Tabs:** prefer a native tab glyph; otherwise cache an invisible four-space-width tab. Keep no kerning across tab boundaries, ordinary boundary letter spacing and whitespace wrapping. Public glyph-property queries continue to report native font properties.

## Source grounding

- [Current text implementation](../ngdk/text.odin) and [runtime](../ngdk/ngdk.odin): actual fields, callers, allocations, failure handling and submission flow.
- [Odin allocation builtins](C:/code/tools/Odin/base/runtime/core_builtin.odin:452): raw pointer/string cleanup, container allocator retention, `new` and `make`.
- [Odin constant-parameter example](C:/code/tools/Odin/core/container/bit_array/bit_array.odin:111): constant boolean parameter and `when` branches.
- [Odin buffer formatting](C:/code/tools/Odin/core/fmt/fmt.odin:285) and [SDL error binding](C:/code/tools/Odin/vendor/sdl3/sdl3_error.odin:7): local formatting and native error storage.
- [SDL_ttf glyph image bindings](C:/code/tools/Odin/vendor/sdl3/ttf/sdl3_ttf.odin:189): native availability and codepoint/index image acquisition used by the separate upload operation.
- [refine.pdf](C:/Users/theja/Desktop/refine.pdf): the final native-tab/four-space-fallback direction and the proposed metrics-before-image ordering, developed into the concrete flow above.
- [Obel source](</C:/dev/orpg_dev/_prior art src/obel/obel.odin:428>) and [Newt graphics source](C:/dev/newt_dev/src/api_graphics.odin:1007): ordinary context allocation versus Lua entry context reset. Related precedent, not identical resource semantics.
- [SDL_ttf 3.2.2 glyph metrics and kerning](https://github.com/libsdl-org/SDL_ttf/blob/release-3.2.2/src/SDL_ttf.c#L3016-L3075), [FreeType TrueType kerning](https://github.com/freetype/freetype/blob/VER-2-13-3/src/truetype/ttdriver.c), and [CFF kerning](https://github.com/freetype/freetype/blob/VER-2-13-3/src/cff/cffdrivr.c): the bounded native evidence for the proposed kerning policy.
