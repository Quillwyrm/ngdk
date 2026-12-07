# Future exploration

Open research topics, not implementation commitments. The [implementation overview](../docs/implementation.md) describes the current code; [VISION.md](../VISION.md) describes its purpose.

## Rendering and display

- [HiDPI support](hidpi-notes.md): coordinate policy and glyph rasterization at different display scales remain unresolved.
- Decide whether configuring the built-in font's filter matters. The current runtime has a TODO beside its creation.

## Input and event processing

Gamepad input is implemented with stable controller slots, button transitions, normalized analog input and rumble. See the [gamepad reference](../docs/ref/gamepad.md) for the current surface.

## Frame coordination and timing

Explore frame-rate limiting when there is a concrete use. Whether event polling and timing need to be callable separately from `update` is also an open question.

## Sprites and atlases

Above the existing pixel-region drawing primitive, explore an atlas or sprite representation that can select a cell by index using defined cell dimensions. Establish what metadata it owns and how selection relates to the existing placement semantics.

Sprite animation was also mentioned as a possible higher-level facility. No representation or animation contract was selected.

## Audio

Sound loading and playback were raised as a likely future domain. The backend, resource model and public operations have not been selected.

## Memory and allocation lifetimes

A dedicated frame allocator remains a possible topic if transient application data needs a shared lifetime. Establish its owner and reset point before introducing one. Existing allocation and resource lifetimes are described in the implementation overview.

## Gameplay hot reload

Explore replacing gameplay code while preserving running application state and multimedia resources. Two arrangements were discussed: keep the framework resident outside the reloadable gameplay module, or retain framework state and reconnect the new module to it.

Persistent data layouts and procedure pointers into unloaded code constrain what can survive a reload. Reloading behaviour while restarting for incompatible data changes was discussed as a useful possible boundary. No reload architecture has been chosen.

## Additional facilities and package boundaries

GUI, grids and pathfinding were discussed as possible additions. A GUI could consume the core drawing and input facilities. Grid and pathfinding facilities may have independent utility without a multimedia environment.

Assess their boundaries when their actual data and dependencies are known. The single core package does not establish a universal taxonomy for every future facility.



discussion with connor abotu bmp fots:

oh also using the bmp way u get more consistant measurment and shit i get you
i may do some bmp font abstraction like; load_bmp_font(path, size, chars_string) draw_text_bmp(text, pos, ..)
where chars_string is like, literally string of the codepage/chars in order the atlas has them
interested?
Crombus — 7:55 PM
yeah that could be cool.
Quillwyrm — 7:55 PM
you still might do single calls to draw text for glyphs depending on ur rendering setup but yeah, could still be cool
generally usefull regardless of ur situation i guess
