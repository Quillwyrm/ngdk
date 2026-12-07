# HiDPI Support

Historical research notes. The implemented coordinate policy and public controls are described in the [window reference](../docs/ref/window.md); the implementation design is recorded in [HIDPI_SUPPORT.md](proposals/HIDPI_SUPPORT.md).

## Problem

High-density displays can have more physical pixels than window-coordinate units. On a Retina display, a 1280x720 window may have a 2560x1440 framebuffer. Without compensation, drawing can appear smaller than intended. Scaling low-resolution glyphs can also produce blurry text.

## SDL3

- `.HIGH_PIXEL_DENSITY`: request a high-resolution window framebuffer.
- `GetWindowPixelDensity`: physical pixels per window-coordinate unit.
- `GetWindowDisplayScale`: expected content scale, accounting for pixel density and OS scaling preferences.
- `SetRenderScale`: scale drawing coordinates to the render output.
- `.WINDOW_PIXEL_SIZE_CHANGED` and `.WINDOW_DISPLAY_SCALE_CHANGED`: relevant events for updating scaling.

## Original research direction

Aim for automatic HiDPI support without platform-specific application code.

- Investigate setting the initial renderer scale in `init` and updating it in `update`.
- Prefer display scale for DPI-aware content sizing across platforms, rather than pixel density alone.
- Preserve application control over physical-pixel rendering and fixed logical presentation.
- Existing coordinate-conversion procedures already delegate SDL coordinate mapping to SDL.
- Investigate separating nominal font size from rasterization resolution in the existing glyph cache. Rasterize at higher resolution and compensate in glyph placement and metrics. Changing rasterization size requires refreshing or selecting the appropriate cached glyphs.

The default now uses DPI-independent window units, with physical-pixel units available by disabling automatic DPI handling. Retina and monitor-transition behavior still needs hardware validation.

Reference: [SDL3 High DPI](https://wiki.libsdl.org/SDL3/README-highdpi).
