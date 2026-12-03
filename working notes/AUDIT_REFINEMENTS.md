# Post-implementation audit refinements

Status: implemented. The source now uses metrics-only line planning followed by separate measurement and drawing. The library check and sample build passed; the changed procedures and comments have been reviewed.

Grounded in the current `ngdk` source, [AGENTS.md](../AGENTS.md), [review checklist.md](<../review checklist.md>) and [error conventions.md](<../error conventions.md>). The earlier [text refinement proposal](TEXT_REFINEMENT_PROPOSAL.md) was implemented despite its stale proposal status. The two compile-time layout flags from that design have now been replaced by the line-at-a-time flow described here.

## Agreed refinements

### 1. Describe text input as a completed-update query

Clarify the `text_input` tooltip: read the combined text after `update`; the returned string borrows the input buffer and remains usable until the next update or shutdown. Copy it to retain it longer.

An event handler already receives the individual native text event. Reading the accumulated frame text for each event is generally the wrong operation: events containing `a` and `b` produce successive accumulated results `a` and `ab`, which would duplicate input if both were appended by the handler.

The audit initially gave the handler lifetime case too much prominence. This calls for a clearer ordinary-use contract, not another buffer, an allocating query, or additional runtime protection. No input implementation change is proposed.

Source: [input.odin](../ngdk/input.odin), `text_input` and `input_handle_event`.

### 2. Use Odin's enum-name query for allocator diagnostics

Replace the fixed formatting buffers in `font_create` and `load_font` with `fmt.enum_value_to_string`. It retrieves the existing name of a valid allocator-error value without allocating a formatted string.

For example, after the existing cleanup:

```odin
reason, _ := fmt.enum_value_to_string(allocation_error)
sdl.SetError("Could not allocate memory for the font (%.*s)", c.int(len(reason)), raw_data(reason))
```

Keep the actual allocator error in the message. Keep formatting local to each failure branch. Preserve cleanup before publishing the final SDL error, and report once where the public operation's context is available.

This replaces unnecessary formatting storage and staging; the previous `fmt.bprintf` approach also avoided heap allocation. It is not an allocation-safety fix.

Source: [text.odin](../ngdk/text.odin); official [fmt.enum_value_to_string](C:/code/tools/Odin/core/fmt/fmt.odin:1691).

### 3. Bring the older resource diagnostics into the same convention

Update allocation failures in `load_texture` and `clipboard_get_text`. Their printed diagnostics currently include the allocator error, but `get_error()` receives only a generic description referring to the selected Odin allocator.

Store a reason that identifies the failed memory operation and includes the actual allocator error. For example, texture-path allocation should report memory for the texture path and the particular error, rather than describe which allocator was selected.

Use the same enum-name operation above. Preserve each operation's existing return value, ownership, cleanup and single-report behavior. This does not extend error-storage requirements to every void command or introduce an error-formatting helper.

Sources: [graphics.odin](../ngdk/graphics.odin), `load_texture`; [system.odin](../ngdk/system.odin), `clipboard_get_text`.

### 4. Make surviving layout checkpoints explicit

The current checkpoint groups have different meanings:

- `content_*` records the end after the most recent non-separator character.
- `break_offset` identifies where scanning can restart on the next line.
- `break_width` and `break_quads` preserve where the current line ends if the unfinished word moves to that next line.

The quad values are absolute end positions in the shared quad array, including earlier lines. They are not counts local to the current line.

The recommended design below removes the quad checkpoints entirely. Its remaining wrapping checkpoints are `wrap_restart_offset`, `wrap_end_offset` and `wrap_line_width`: the next line's source start, the preceding line's source end, and that preceding line's width. Explain those saved positions together beside their declarations. Do not preserve the old geometry counters merely to rename them.

### 5. Clarify the comments that explain actual invariants

Above the geometry buffers, state the relationship: four vertices correspond to each entry in `quad_textures`. The initialized index pattern persists across draws and grows when necessary.

If the existing two-part alignment calculation remains, replace the vague comment about completing alignment with its actual relationship:

```odin
// Each line already subtracts alignment * line_width.
// Add alignment * block_width before applying the block's placement.
```

Clarify `glyph_metrics`: it reports native font metrics and does not include the synthesized tab advance used by text layout. Keep that query native; this is a tooltip refinement, not a change to caching or tab behavior.

Keep the public `//#` signature convention and two trailing spaces. Keep private comments focused on the operation, mutation and important invariant. Follow the resulting algorithm when writing phase comments rather than retaining obsolete descriptions.

### 6. Remove the identified redundant staging

- Inline the one-use `point` temporary into the final `vertex.position` assignment in `draw_text_block`. It adds no distinct coordinate-space meaning or saved value.
- Pass `Text.indices` directly to `raw_data`; the intervening `[:]` slice is unnecessary for a dynamic array.
- Remove the allocator-diagnostic buffers through the enum-name change above.

Keep locals that name units or coordinate spaces, reuse work, supply addressable native outputs, or preserve candidate/saved state. In particular, candidate glyph positions, proposed atlas placement, and wrapping checkpoints are not redundant merely because their expressions are short.

## Retained state and existing behavior

The audit did not identify a package field whose removal clearly improves the current model:

- Window transition flags retain events that final native window flags cannot reconstruct, including losing and regaining focus within one update.
- Replacing the stored delta with a subtraction would require retaining another timestamp instead. Querying the clock in `delta_time` would change its meaning.
- A font's texture filter preserves its loading-time setting before atlas pages exist. The renderer's later default cannot recover that setting.
- Atlas row height summarizes previous packing decisions. Reconstructing it requires examining prior glyph placements.
- The font list enables shutdown to release remaining owned fonts. Native renderer ownership already handles remaining textures.

Preserve the existing allocation contract, resource failure conventions, native handles, tab fallback, missing-glyph cache, texture-run ordering and reusable index pattern. No additional guards, fallback resources or retained caches are established by this audit.

## Layout organization

### What is being questioned

One loop handles measuring and drawing, both with and without wrapping. Variables and updates become conditional on which job it is doing. Odin's two constant boolean parameters produce four compiled versions, but a reader still has to follow those interleaved combinations in the source.

The scan also prepares drawing data before the final line break is settled. A later character can make wrapping discard an earlier word prefix's vertices and restart that word on the next line. Those vertices have not been submitted to SDL; already acquired glyph images remain cached.

The complexity being questioned is several responsibilities interleaved, with checkpoints needed to undo speculative work. Eliminating runtime mode branches does not establish that this is the clearest implementation.

The earlier suggestion to add more compile-time conditions around drawing-only widths is therefore not a settled implementation instruction. Reassess the data flow before increasing the number of conditional fragments. Replacing `when` with `if` alone would retain the combined responsibilities.

### Concrete alternatives

| Approach | What it preserves or simplifies | Cost |
|---|---|---|
| 1. Keep the combined scan and improve its organization | One maintained algorithm; drawing data is generated during the same layout walk | Conditional bookkeeping and geometry rollback remain |
| 2. Separate unrestricted and wrapped scans | Each scan becomes more direct; word-break checkpoints stay within wrapping | Some decoding and placement rules repeat; measurement and drawing still need coordination within each scan |
| 3. Determine each line first, then generate its drawing data | Measurement uses the same line decisions; drawing processes accepted lines without geometry rollback | Drawing walks the accepted characters again, repeating decoding, cache lookup and pair-spacing work |

Option 3 is now the recommendation, with the concrete flow below. A line-at-a-time result is enough; a retained line table, positioned-glyph array, new line type or iterator machinery is unnecessary.

### Data and procedure boundaries

Replace the mixed `layout_text` scan with one metrics-only primitive:

```odin
find_text_line :: proc(font: ^Font, text: string, start_offset: int, wrap_width: f32) -> (end_offset: int, next_offset: int, width: f32, success: bool)
```

This is the implemented signature. All offsets are UTF-8 byte offsets into the supplied string.

| Result | Meaning |
|---|---|
| `end_offset` | Exclusive end of this line's accepted source range, beginning at `start_offset` |
| `next_offset` | Start of the next line; `-1` means there are no more lines |
| `width` | This line's advance, including current letter spacing and native kerning |
| `success` | False after metrics acquisition has reported a failure; callers discard the result |

Private `wrap_width == 0` means unrestricted layout; positive values constrain wrapping. Public wrapped procedures retain their positive-width precondition. This avoids an additional wrapping boolean.

The primitive uses only metrics and source positions. It does not acquire images, access the geometry buffers, query ascent for drawing, or return glyph-map pointers. It allocates no line storage; acquiring uncached metrics can still grow the existing glyph cache.

Replace the old `layout_text` operation with the following boundaries:

- `find_text_line` owns line boundaries, widths and wrapping decisions.
- Private `measure_text_block(font, text, wrap_width) -> [2]f32` consumes those lines and aggregates block dimensions for the two public measurement calls.
- `draw_text_block` consumes those same lines, builds accepted glyphs, then performs the existing block placement and submission. Remove its compile-time wrapping parameter.
- `measure_text_fit` keeps its existing first-line prefix scan. Its stopping rule differs from complete-line wrapping and needs no new mode in the line primitive.

`get_or_create_glyph`, `upload_glyph` and `glyph_gap` retain their current responsibilities. No geometry callback, layout configuration, pen object or new public procedure is needed.

### One explicit unrestricted path, then the wrapped path

Start `find_text_line` with the unrestricted case. It scans until an explicit break or the end, accumulating advances. After returning from that case, the remaining body handles wrapping. These are ordinary procedure branches; there are no constant procedure parameters or `when` fragments in the new layout flow.

This keeps wrapping checkpoints out of the unrestricted path. The two paths repeat the short decoding, control filtering, CRLF consumption and advance expressions. Keep that direct repetition: glyph acquisition and pair spacing remain shared, while another decoder/step helper would hide a small local sequence.

For unrestricted text:

- Include trailing spaces and tabs in both the accepted source range and the advance.
- Exclude the explicit line-break characters from the range, but consume them in `next_offset`.
- Preserve the current ignored-control behavior and source decoding.
- Accumulate advances in the existing arithmetic order: current pen, character gap, then glyph advance.

For wrapped text, retain only the source/metric checkpoints:

- `end_offset` and `width` describe the end after the last accepted non-separator character.
- `wrap_restart_offset` advances through a separator run after content.
- `wrap_end_offset` and `wrap_line_width` preserve the accepted line before that separator run.
- `pen_x` includes the characters scanned so far, including separators; `previous` supplies the pair-spacing input.

No separate `has_content` flag is needed. `end_offset > start_offset` proves that a non-separator character was accepted. This works for invisible or zero-advance characters because the source byte offset still advances.

On overflow of a non-separator after content:

1. If a separator checkpoint exists, return the saved preceding line end/width and the restart offset after the separator run.
2. Otherwise return the current accepted line end/width and restart at the overflowing character, splitting the word.

Accept the first non-separator even when it exceeds the constraint, preserving the current progress rule and indentation behavior. Separators alone do not cause an automatic break. At an explicit break or the end, return the last non-separator end/width, excluding trailing separators from wrapped drawing and alignment.

These are source decisions. There is no geometry to truncate and no uploaded word prefix to discard.

### End of text and blank lines

The block consumers handle an entirely empty string before asking for a line: unrestricted measurement returns `{0, 0}`, wrapped measurement returns `{wrap_width, 0}`, and drawing emits nothing.

For nonempty text, begin at offset zero and continue while the returned next offset is nonnegative. Offset `len(text)` is a valid request for the final blank line after a trailing explicit break. That line returns `end_offset == len(text)`, width zero and `next_offset == -1`.

| Source | Line results |
|---|---|
| `a` | `[0, 1)`, then finished |
| `a\n` | `[0, 1)` with next offset 2; then `[2, 2)`, finished |
| `\r\n` | `[0, 0)` with next offset 2; then `[2, 2)`, finished |
| `\n\n` | Three empty lines |
| Ignored controls only | One line with zero advance, preserving the current nonempty-source line height |

CRLF is consumed together. CR and LF separately each cause one explicit break. Successful automatic breaks always advance beyond the starting offset: content has already been accepted before a split, or a separator after content supplies the restart position. The callers establish valid source bounds; this does not require new range/progress guards in production.

### Measurement flow

`measure_text_block` repeatedly calls `find_text_line` and counts the resulting lines. It never touches vertex, quad-texture or index storage.

For unrestricted text, initialize the longest width from the first line, then take subsequent maxima. Do not clamp it to zero: negative spacing retains its current literal behavior. Wrapped block width remains the supplied constraint.

For a nonempty block, preserve the existing height formula:

```text
font_height + (line_count - 1) * (font_line_skip + additional_line_spacing)
```

The line primitive always returns its actual width. Wrapped measurement does not use that value, but shares the same line operation with drawing. Accept that small amount of scalar bookkeeping instead of reintroducing a consumer flag to remove it. This supersedes the earlier instruction to eliminate every drawing-related width assignment from wrapped measurement.

On acquisition failure, return the existing documented empty measurement result after the acquisition point has reported once.

### Drawing flow

At entry, clear vertices and quad textures while preserving the initialized indices. Select the font and read ascent, line spacing and alignment once for this draw.

For each planned line:

1. Calculate its baseline and alignment offset from the returned width.
2. Decode only the accepted source range, restarting the pen and previous character for this line.
3. Retrieve each cached glyph and calculate its unshifted position using the existing gap/advance rule.
4. Upload an absent image only for a nonempty glyph that will actually be drawn.
5. Append its quad with the line alignment applied to the vertex coordinates. Commit the pen and previous character; image-free characters still advance.

The drawing walk contains no wrapping decisions or candidate-next-pen variable. The planner contains no geometry operations. Apply line alignment while constructing the corners, keeping the pen arithmetic unshifted and preserving the existing arithmetic order for each corner. This removes the later loop that adjusts a completed line's vertices.

The planner may insert metrics into the glyph map. It finishes before the drawing walk acquires entry pointers. Drawing consumes each entry before the next lookup; upload still performs no glyph-map insertion. No entry pointer is retained across planning another line.

Accumulate block width and line count as in measurement. Once all lines are accepted and their geometry is built, apply the existing block alignment offset, normalized origin, per-call placement and inherited transform. Keep ordered texture-run submission and reusable indices.

An image failure abandons this draw before submission, preserving the current whole-draw failure behavior. The next draw clears the shared working arrays. Submission failure still reports and stops the remaining runs without undoing prior submissions.

### Cost and focused validation

Drawing adds a walk over each accepted source range. It repeats decoding, cached-metrics lookup and pair-spacing work. The metrics planner can also revisit a word prefix after wrapping, as the current scan does. Preserve the canonical missing-glyph representation; do not add aliases or positioned-glyph records to avoid those lookups.

In exchange, the source has one metrics-only line operation and a drawing walk over accepted text. Geometry rollback counters, per-line geometry truncation, the separate content flag and both compile-time mode parameters disappear. No package state, retained line arrays or new resource lifetimes are added.

The earlier design pass used a disposable prototype to compare these line rules with the previous implementation. That scratch code and executable were removed. Implementation was subsequently applied directly to the production source.

Implementation verification: `odin check ngdk -no-entry-point` and `odin build sample -out:sample/test.exe` passed. The changed procedures were reviewed for source flow, checkpoint meaning, blank-line handling, alignment, failure handling and comment wording. No new prototype, test suite or benchmark was added during implementation.

## Decisions carried into implementation

These details were recorded during the design pass and are now implemented:

1. **Line result:** use four named return values; no line struct or retained line table.
2. **Completion:** use private next offset `-1` for finished, preserving `len(text)` for a final blank line.
3. **Wrapping selection:** private width zero selects the direct unrestricted path; there is no additional wrapping flag.
4. **Direct paths:** repeat the small decoding/control sequence in unrestricted and wrapped planning rather than extracting another step operation.
5. **Derived content state:** use the accepted source end to determine whether content exists, removing the separate boolean.
6. **Shared line width:** wrapped measurement receives a width it does not consume. Avoid another mode parameter merely to remove those scalar assignments.
7. **Alignment:** apply the per-line offset during quad construction, removing the completed-line mutation pass.
8. **Trimmed whitespace images:** wrapped trailing separators are excluded before drawing. Their images are no longer acquired just to discard their quads. Visible output stays the same; cache population and failures caused solely by acquiring such unused images can differ.

The layout bodies, comments and local expression cleanups can change to match this flow. Public signatures, font ownership, allocation policy, native metric queries, tab and missing-glyph rules, dimensions, origins and transforms retain their established behavior.

## Implementation notes and departures

The implementation follows the recorded design. The additional local details are:

- The block-placement translation local is named `offset_pixels`, distinguishing it from the source byte `offset` now used in the drawing walk.
- `system.odin` imports `core:c` for the native integer precision argument in the new SDL error formatting.

Source changes are in `text.odin`, allocation diagnostics in `graphics.odin` and `system.odin`, and the `text_input` tooltip in `input.odin`. The sample executable was rebuilt. Public signatures and package state are unchanged; implementation records, sample source and font assets were left alone.
