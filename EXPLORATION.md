# Future exploration

Recorded discussion topics and open decisions. Inclusion here does not establish priority or authorize implementation. The framework name is provisional.

The current foundation is one cohesive core package with native SDL interoperability, texture drawing, transforms, shared drawing state, input and frame coordination. [IMPL_RECORD.md](IMPL_RECORD.md) describes the implementation, [VISION.md](VISION.md) its purpose, and [error conventions.md](<error conventions.md>) the chosen failure policy.

## Text rendering

Explore drawing ordinary strings from reusable glyph images and metrics, calculating glyph positions during drawing. The retained unit under discussion is the glyph, rather than a resource for every distinct string.

Text should participate in the same drawing color and transform semantics as textures. The discussed scope is codepoint decoding and glyph placement, including newlines; general contextual shaping and bidirectional layout were outside that scope.

Font lifetime, glyph loading, atlas organization and the public drawing interface still need investigation. SDL_ttf is the rasterization facility discussed, and Karl2D's glyph placement and font cache are useful implementation references.

## Input and event processing

Implemented: logical keyboard queries with separate press/repeat state, numbered mouse buttons, window-relative mouse position, accumulated wheel movement and borrowed committed text input. `update` owns queue consumption and forwards every native event to an optional application handler.

Gamepads and convenient window queries remain separate discussion topics. The current input vocabulary, transient-state lifetime and event interface are recorded in the implementation record.

## Frame coordination and timing

Implemented: `update` establishes input and elapsed frame time, records close requests and returns whether to continue. Its boolean is a loop condition. Clearing and presentation are explicit. Initialization retains native SDL window flags, enables VSync and starts with linear filtering. Renderer configuration uses separate `set_vsync(bool)` and `set_default_texture_filter(sdl.ScaleMode)` operations.

Frame-rate limiting and independently callable constituent operations remain possible areas of exploration when there is a concrete use.

The application retains its main loop and simulation timing. One update defines one input interval regardless of how many simulation steps follow. Repeated queries do not consume events, so the application decides how simulation steps use those interval results.

## Sprites and atlases

Above the existing pixel-region drawing primitive, explore an atlas or sprite representation that can select a cell by index using defined cell dimensions. Establish what metadata it owns and how selection relates to the existing placement semantics.

Sprite animation was also mentioned as a possible higher-level facility. No representation or animation contract was selected.

## Common resource workflows

Continue assessing which loading, destruction and other common operations belong in the framework's ordinary interface. Small operations can earn their place by completing a workflow the framework owns.

Keep native resources accessible for direct SDL use. Decisions should follow repeated application needs and clear ownership, rather than an aim to reproduce SDL's API comprehensively.

## Audio

Sound loading and playback were raised as a likely future domain. The backend, resource model and public operations have not been selected.

## Memory and allocation lifetimes

Investigate allocation choices as library-owned data appears. Font metadata and glyph caches have different lifetimes from temporary glyph vertices or formatted labels.

Discussed options include retaining an allocator for persistent allocations, reusing buffers and using an arena for temporary data. A dedicated frame arena is still an option to assess, with an explicit owner and reset point. Odin allocator choices do not automatically govern native SDL allocations.

## Gameplay hot reload

Explore replacing gameplay code while preserving running application state and multimedia resources. Two arrangements were discussed: keep the framework resident outside the reloadable gameplay module, or retain framework state and reconnect the new module to it.

Persistent data layouts and procedure pointers into unloaded code constrain what can survive a reload. Reloading behaviour while restarting for incompatible data changes was discussed as a useful possible boundary. No reload architecture has been chosen.

## Additional facilities and package boundaries

GUI, grids and pathfinding were discussed as possible additions. A GUI could consume the core drawing and input facilities. Grid and pathfinding facilities may have independent utility without a multimedia environment.

Assess their boundaries when their actual data and dependencies are known. The single core package does not establish a universal taxonomy for every future facility.

## Odin features and implementation references

Continue studying Odin-native approaches in Karl2D, alongside Newt's familiar workflows and raylib's application interface. Their source informs decisions without making their architecture a requirement.

Specific language facilities discussed were:

- `#optional_ok` when the status conveys information the returned value cannot express. The current texture loader's nil result already communicates failure.
- `#caller_location` for diagnostics that identify the application call site, with explicit forwarding where needed.
- `@(require_results)` where discarding a result would lose the operation's purpose.
- Explicit allocator selection and allocator vetting as allocation ownership becomes relevant.

## Project naming

The project is named Nimble Game Dev Kit, shortened to NGDK. Its package is `ngdk`; the sample uses `gd` as an import alias.
