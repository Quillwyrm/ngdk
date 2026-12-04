# Font cache exploration

Research notes extracted from the [Milestone 2 proposal](MILESTONE_2_GRAPHICS_RESOURCES.md) and its discussions. Explore these after the graphics/resource milestone. No cache optimization has been selected for implementation.

The milestone's retained allocator and owned source bytes/streams concern resource lifetime. They do not depend on choosing a new glyph cache, packer or layout algorithm.

## Current implementation

The current [text implementation](../../ngdk/text.odin) uses:

- Fixed-size fonts, each owning a glyph map and atlas pages.
- Lazy metric acquisition, followed by image acquisition when accepted drawing placement needs it.
- One canonical missing-glyph cache entry.
- Shelf packing into append-only pages, normally at least 512 by 512 pixels.
- Stable uploaded glyph positions, retained until the font is released.
- A shared metrics-only line planner for measurement and drawing. Drawing then decodes each accepted line again to acquire images and build geometry.
- Native kerning queries during both line planning and geometry construction.

Measurement can populate metrics without uploading images. Drawing buffers retain capacity, and the repeating index pattern is already reused between draws.

SDL_ttf also retains native glyph metrics and images. Destroying a temporary returned surface does not remove its internal cached image, so NGDK's atlas dimensions alone do not describe total font memory.

## Starting candidate

Investigate keeping fixed-size fonts and per-font pages, preparing printable ASCII during loading, adding other characters lazily and preserving uploaded glyph locations.

ASCII warming is a candidate, not an agreed change. The other private representations are also open to improvement when the evidence supports it. Preserve the public text behavior and agreement between drawing and measurement while assessing alternatives.

Warming, packing, atlas ownership, growth and eviction are separate choices. Preparing common glyphs at load time does not require a static-only font type, shared atlas or eviction system.

## Separate the costs

| Cost | What to establish |
|---|---|
| Resource loading | Time and temporary storage needed to prepare a font |
| First use | Work triggered when drawing a previously unseen character |
| Retained memory | Odin containers, native SDL_ttf data and renderer texture storage |
| Recurring drawing | Decoding, glyph lookup, kerning, geometry construction, transformation and submission |

Improved packing does not establish faster recurring layout. Warming shifts first-use work into loading but can retain glyphs that are never used. Compare alternatives on the characteristic they actually change.

## Explorations

| Topic | Concrete comparison | Relevant cost or constraint |
|---|---|---|
| ASCII warming | Current lazy acquisition versus preparing U+0020 through U+007E during font loading | Loading cost and retained data versus first-use drawing work; preserve missing-glyph behavior |
| Initial atlas size | Current 512-pixel minimum versus sizing from the initial glyph batch | Allocated and occupied area, page count and space for subsequent additions |
| Packing | Height-sorted shelves versus skyline on the same glyph sets | Resulting page sizes/count and additional retained packing state |
| Upload batching | Per-glyph uploads versus preparing an initial page temporarily on the CPU and uploading it together | Loading work, temporary storage and divergence from lazy uploading |
| ASCII indexing | The existing map versus prepared fixed slots for ASCII plus a map for other codepoints | Repeated lookup work, extra storage and coherent fallback handling |
| Kerning | Repeated native queries versus caching encountered native pair adjustments | Recurring layout work versus cache storage and lookups |
| Layout traversal | Current line planning followed by accepted-line geometry versus a representation that reuses placement work | Repeated decoding, lookup and kerning; clarity of wrapping and matching measurement behavior |

### Warming and initial packing

Warming must prepare metrics and drawable images to move rasterization and upload work out of the first draw. Acquiring metrics alone leaves that image work pending.

Size an initial atlas from actual padded glyph-image dimensions. Image dimensions can differ from metric bounds, and the existing transparent gutters must be included. A smaller first page may save memory but fill sooner, producing more pages and potentially more texture runs.

A known initial batch can be sorted by glyph height before shelf packing. Compare that result with skyline packing before deciding whether another packer earns its retained state and maintenance cost. A more compact diagram is not evidence of better results for the actual font sizes and character sets.

Bulk preparation may need temporary glyph images or a temporary CPU atlas. Establish that loading data flow before choosing buffers or helper boundaries. A temporary CPU page does not imply retaining a permanent CPU copy.

### Lookup and kerning

Preparing ASCII creates an opportunity for direct indexing. Assess the complete representation, including unavailable characters, the canonical missing glyph and the path for other Unicode codepoints. It is an additional storage path, not a free replacement for every map lookup.

SDL_ttf 3.2.2's public kerning path obtains glyph metrics and calls FreeType for the requested pair. It does not retain pair results in that path. This is a concrete reason to examine caching, not evidence of a measured bottleneck.

If caching pairs, retain the native correction only. Add current letter spacing afterward so changing that setting needs no cache invalidation. Include zero corrections; ordinary pairs without an adjustment still incur the native query otherwise.

### Layout traversal

The present line planner resolves wrapping from metrics before drawing processes accepted characters. That keeps image acquisition and geometry out of speculative wrapping work.

Reusing more placement work may reduce repeated decoding, map lookups or kerning calls, but can introduce retained intermediate data or more complicated rollback. Assess the resulting data and control flow directly. Preserve the shared layout rules rather than optimizing drawing and measurement into different answers.

## Atlas ownership, growth and eviction

Per-font append-only pages keep glyph locations stable and make font destruction release its pages directly. They can leave unused space across multiple fonts and retain every encountered glyph.

Karl2D's dynamic cache is a useful comparison: fonts and rasterization sizes share a growing atlas, with CPU pixel storage and eventual compaction. Its implementation targets retaining roughly half the atlas area, with special treatment for current-frame glyphs. That is not simply discarding half the glyph count.

A shared or evicting design may improve utilization or bound atlas size, while introducing movement, rebuilding, copying and later reacquisition. The fixed-size font model does not automatically need those policies. Explore them when intended usage exposes a concrete benefit, independently of warming or packer selection.

## Sources and grounding

- [Current text implementation](../../ngdk/text.odin): glyph acquisition, page packing, line planning and geometry flow. Re-read the source when this investigation starts; these notes describe the current baseline.
- [SDL_ttf 3.2.2 source](https://github.com/libsdl-org/SDL_ttf/blob/release-3.2.2/src/SDL_ttf.c): `Find_GlyphByIndex`, `TTF_GetGlyphImageForIndex` and `TTF_GetGlyphKerning` establish native caching, surface copying and the pair-query path.
- [Karl2D font cache](https://github.com/karl-zylinski/karl2d/blob/master/font_cache/font_cache.odin): related prior art for skyline packing, shared growth, kerning caching and compaction. Its dynamic-size resource model differs from NGDK's.
- [Installed rectangle-packing bindings](C:/code/tools/Odin/vendor/stb/rect_pack/stb_rect_pack.odin): `vendor:stb/rect_pack` is available if comparing that implementation is useful. Its availability does not select it as a dependency.
- [AGENTS.md](../../AGENTS.md) and [review checklist](../../docs/review%20checklist.md): assess ownership, retained state, helper boundaries and local readability alongside performance.

The eventual proposal should state which changes earn their cost, the resulting data and ownership, and which benefits were measured versus established from source. These notes prescribe no new cache fields, helper signatures or performance conclusions.
