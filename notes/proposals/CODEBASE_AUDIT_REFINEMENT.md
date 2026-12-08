# Codebase audit refinement

**Status:** implemented in the source and maintained documentation, including the subsequent agreement to keep the font-filter question only in exploration notes.

Based on the codebase audit, the subsequent GPT review, and the current source. Follow [AGENTS.md](../../AGENTS.md), the [review checklist](../review%20checklist.md) and the [error conventions](../../docs/dev/error%20conventions.md).

## Purpose

Make text drawing consume the data its planner has already prepared, make presentation failure observable, clarify internal units and font ownership, and correct the identified documentation drift.

The public signatures, retained state and resource model stay as implemented. The source changes concern one redundant acquisition path, one discarded native result, names and comments. Font-cache optimization remains separate research in [FONT_CACHE_EXPLORATION.md](FONT_CACHE_EXPLORATION.md).

## Consume planned glyphs directly

In `draw_text_block`, each line first passes through `find_text_line`. A successful result establishes that every character in the accepted byte range has usable cached metrics:

- Native characters have an entry under their codepoint, or use the canonical `MISSING_GLYPH_KEY` entry.
- A synthesized native tab has its own cached advance before planning succeeds.
- Bitmap construction has already prepared mapped glyphs, synthetic whitespace and the canonical replacement.
- Ignored control characters are skipped during both planning and geometry generation.

The wrapped planner can inspect characters beyond the accepted range. That does not weaken the guarantee for characters inside the range. Separator trimming also leaves the accepted characters' metrics available.

The geometry pass currently calls `get_or_create_glyph` again and checks its nil result. Acquisition has already succeeded for this range. Replace that call and its failure branch with the existing cache lookup semantics, inline:

```odin
// Planning acquired these metrics; absent codepoints use the cached replacement.
glyph, found := &font.glyphs[codepoint]
if !found {
	glyph = &font.glyphs[MISSING_GLYPH_KEY]
}
```

This removes the unnecessary acquisition path and repeated native glyph-presence query when consuming a missing character. The replacement is the established missing-glyph behavior, not a new fallback for broken state. Do not add another nil check or assertion after this lookup.

Keep `get_or_create_glyph` and its returning failures in line planning and prefix fitting, where native metrics may need acquiring. The bitmap branch of `glyph_metrics` can keep its existing use of this procedure to select a prepared mapped or fallback record; it requires no failure branch. Keep the line planner's success result and the caller branch that abandons the draw after failed planning.

Image acquisition is a later operation. Keep the existing `upload_glyph` check: cached metrics do not guarantee an uploaded image, available atlas storage or a successful native texture lock. Drawing still abandons the string before submission if that acquisition fails.

No glyph-map insertion occurs while consuming an accepted line. `upload_glyph` can grow the atlas list, but does not alter the glyph map. Consume each returned glyph pointer within the current character. Planning a later line may grow the map; geometry buffers retain vertex values and texture pointers, not pointers into glyph records.

## Make internal units explicit where they coexist

Cached metrics and local text geometry use font pixels. Native font pixels reflect the current rasterization density; bitmap font pixels are authored image pixels. Public widths, positions, measurements and additional spacing use drawing units.

Keep the existing arithmetic and conversion locations. In particular, wrapping and prefix fitting must continue comparing widths after division by `raster_scale`, so a measured public width remains an exact fit under the same calculation.

Apply the following naming changes in `text.odin`:

| Location | Current name | Proposed name |
|---|---|---|
| `find_text_line` result and its internal uses | `width` | `width_pixels` |
| Wrapped-line checkpoint | `wrap_line_width` | `wrap_line_width_pixels` |
| Measurement and drawing callers | `line_width` | `line_width_pixels` |
| Block measurement and drawing | `block_width` | `block_width_pixels` |
| Local raw font height in those operations | `font_height` | `font_height_pixels` |
| Local raw ascent in drawing | `ascent` | `ascent_pixels` |
| Baseline advance including additional spacing | `line_step` | `line_step_pixels` |
| Local converted spacing in `glyph_gap` | `letter_spacing` | `letter_spacing_pixels` |

The local `font_height` currently has different units from the public `font_height()` query. Naming the local quantity explicitly removes that particular ambiguity.

Keep `wrap_width`, public `pos`, `raster_scale`, `scale`, `rotation` and `origin` as they are. Existing `fit_width_pixels` and `size_pixels` already express their units. Keep the final measurement `height` in drawing units; do not introduce an intermediate value merely to give it a pixel suffix.

Local pen and quad coordinates can remain concise within the font-pixel phase. Preserve a short phase comment explaining their units. Do not mechanically suffix every rendering variable, change public parameter names or introduce coordinate wrapper types.

## Clarify native font construction and record ownership

Rename the private `font_create` procedure to `create_native_font`.

Its inputs are an already-open `^ttf.Font`, its nominal size and optional owned source bytes. It allocates and initializes the resource record, captures the native texture-filter default and registers the font in `Text.fonts`. Every normal return supplies a complete font. Its callers are built-in font initialization and the file and memory native-font loaders.

The resulting signature is:

```odin
create_native_font :: proc(handle: ^ttf.Font, size: f32, source_bytes: []u8 = nil) -> ^Font
```

This names the distinction from `create_bitmap_font`. Update all three source callers. Keep construction, allocation failure and ownership behavior unchanged. Historical proposals can retain the names that existed when they were written.

Keep `Font` as one plain resource record. Beside `handle`, add a brief comment stating that the native handle is borrowed for queries and nil for bitmap fonts. Separate the remaining storage with a short comment such as `Internal font storage; do not modify or copy ownership.` Keep the explanation of retained source-byte lifetime where that field is declared.

The `size`, `cell_size`, source bytes, glyph cache, atlas pages and captured filter remain in the same record. No new type, accessor or encapsulation mechanism is needed. Keep the supported resource operations in the public reference and the tooltip comments brief.

## Report failed presentation

`render_present` currently discards `sdl.RenderPresent`'s result. SDL 3.4.2 returns false if a texture target is still selected on this window renderer. Forgetting to restore the window is a plausible development mistake, and the failed native operation already supplies its explanation. [Versioned implementation](https://github.com/libsdl-org/SDL/blob/release-3.4.2/src/render/SDL_render.c#L5162-L5195), [public contract](https://wiki.libsdl.org/SDL3/SDL_RenderPresent).

Use the existing report-and-return convention:

```odin
// Display the rendered frame in the window.
render_present :: proc() {
	if !sdl.RenderPresent(SDL_Renderer) {
		report_error("could not present frame: %s", sdl.GetError())
	}
}
```

The failed presentation leaves the application's resources available. Report once and return normally. The application can restore the window target with `set_render_target(nil)` before its next presentation.

Do not query the target in advance, automatically restore it, add a public boolean or terminate. This change observes the result of the requested operation and uses the existing diagnostic storage and printing path.

SDL 3.4.2 does not propagate every backend presentation failure through this result. Keep that implementation limitation in this development proposal; do not promise more failure detection than SDL supplies. The existing error policy already covers the new branch and needs no policy rewrite.

## Synchronize the identified documentation

Make the following bounded corrections during implementation:

| File | Correction |
|---|---|
| `docs/dev/implementation.md` | Add the gamepad source entry and briefly describe fixed slots, retained transitions and trigger history. Distinguish lazy native glyphs from bitmap glyphs prepared at loading. Correct memory-font ownership: NGDK retains the source bytes; SDL_ttf owns and closes the stream. Closing the font precedes releasing the bytes. Remove the unsupported claim that NGDK retains file paths. Record terminal internal Odin allocation failure consistently with the existing error policy. |
| `docs/ref/runtime.md` | Specify that native fonts capture the default texture filter when loaded; bitmap fonts start with nearest filtering. Changing the default does not alter existing fonts, including the built-in font. |
| `docs/ref/graphics.md` | State that `render_present` reports failure and returns. Keep the instruction to restore the window target first. Clarify that coordinate conversions use the window's viewport, scale and logical presentation even while a texture target is selected, alongside the existing statement that they do not account for its later placement. |
| `notes/EXPLORATION.md` | Remove the obsolete unresolved-HiDPI bullet and its broken link. Preserve the question about configuring the built-in font's filter. |

SDL's window-coordinate conversions explicitly select the window view rather than the selected texture's view. This is a documentation clarification of current behavior, not a conversion change. [Versioned conversion implementation](https://github.com/libsdl-org/SDL/blob/release-3.4.2/src/render/SDL_render.c#L2806-L2851).

Keep the API reference focused on using the operations. Do not copy the cache-pointer proof, native backend details or development rationale into public procedure descriptions. Do not broadly rewrite completed proposals or unrelated documentation.

## Retire the HiDPI prototype

Delete root `hpd.odin` during implementation. It is the standalone exploratory SDL/SDL_ttf program, not part of the `ngdk` package or the maintained hello application. Its display-density approach and font path do not describe current library usage.

Keep the existing hello application and its assets. This refinement does not require another example or diagnostic program.

## Built-in font filtering remains an open question

Remove the source TODO and retain the question in `notes/EXPLORATION.md`, without its reference to that TODO. The built-in font captures the native default during initialization. Later `set_default_texture_filter` calls affect subsequently created resources; they do not change the built-in font's captured choice or future atlas-page policy.

The unresolved question is whether configuring that existing built-in font deserves an operation. Existing behavior is complete; this is future feature exploration. Removing the source TODO does not settle that API question or introduce a control.

## Implementation review and validation

Preserve the current file boundaries, section hierarchy and one-blank-line procedure spacing. Keep the cache consumption inline in the geometry loop, with its short invariant comment. Keep error control flow at the presentation call site.

After implementation, run the package check, perform one short runtime pass through wrapped and unwrapped text with native and bitmap fonts, and rebuild the existing hello executable. Include missing characters and tabs in that pass. Review both line-planning paths against the direct cache lookup, including canonical replacement and synthesized tab entries. Review changed names around each conversion so that renaming does not move arithmetic or alter rounding. Visually review each changed procedure and its surrounding comments.

No new test suite, benchmark or allocation-failure harness is needed. Remove temporary validation files afterward.

Completed validation: the package check, focused runtime pass and hello build passed. Pixel readback confirmed output from both text paths and selection of the bitmap replacement cell. Presentation with a texture target selected reported the native failure and left that target selected. Temporary source, image and executable files were removed.

## Inferences and explicit proposal choices

1. **Exact unit names:** the rename table makes the agreed unit clarification concrete. It is an implementation naming choice, not a change in numeric representation or layout behavior.
2. **Presentation wording and continuation:** use `could not present frame: <native reason>` and return normally, following the existing command-failure policy. No separate misuse check is inferred.
3. **Documentation treatment:** synchronize the identified portions of `docs/dev/implementation.md` rather than leave the overview marked stale. Keep historical proposals as historical records.
4. **Prototype retirement:** deleting `hpd.odin` is included as the resolution of the audit finding.
5. **Filtering:** the agreed follow-up removes the source TODO and retains the question solely in exploration notes. No font-filter API decision is inferred.
