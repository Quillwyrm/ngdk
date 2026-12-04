package main

import "core:fmt"
import sdl "vendor:sdl3"
import ttf "vendor:sdl3/ttf"

main :: proc() {
    assert(sdl.Init({.VIDEO}))
    defer sdl.Quit()

    assert(ttf.Init())
    defer ttf.Quit()

    // WINDOW & RENDERER

    window := sdl.CreateWindow("High DPI Example", 800, 600, {.HIGH_PIXEL_DENSITY})
    assert(window != nil)
    defer sdl.DestroyWindow(window)

    renderer := sdl.CreateRenderer(window, nil)
    assert(renderer != nil)
    defer sdl.DestroyRenderer(renderer)

    // PIXEL DENSITY

    density := sdl.GetWindowPixelDensity(window)

    sdl.SetRenderScale(renderer, density, density)

    fmt.println("Pixel density:", density)

    // TEXT

    FONT_SIZE :: 24

    font := ttf.OpenFont("EnterCommand.ttf", f32(FONT_SIZE) * density)
    assert(font != nil)
    defer ttf.CloseFont(font)

    text := "I like dogs!!"

    surface := ttf.RenderText_Blended(font, raw_data(text), len(text), {255, 255, 255, 255})
    assert(surface != nil)

    texture := sdl.CreateTextureFromSurface(renderer, surface)
    assert(texture != nil)
    defer sdl.DestroyTexture(texture)

    text_rect := sdl.FRect{x = 20,
        y = 20,
        w = f32(surface.w) / density,
        h = f32(surface.h) / density,
    }

    sdl.DestroySurface(surface)

    // RUNTIME

    running := true

    for running {
        event: sdl.Event

        for sdl.PollEvent(&event) {
            if event.type == .QUIT {
                running = false
            }
        }

        // MOUSE

        mouse_x, mouse_y: f32
        _ = sdl.GetMouseState(&mouse_x, &mouse_y)

        x, y: f32
        sdl.RenderCoordinatesFromWindow(renderer, mouse_x, mouse_y, &x, &y)

        mouse_rect := sdl.FRect{x - 10, y - 10, 20, 20}

        // DRAW

        sdl.SetRenderDrawColor(renderer, 30, 30, 30, 255)
        sdl.RenderClear(renderer)

        sdl.RenderTexture(renderer, texture, nil, &text_rect)

        sdl.SetRenderDrawColor(renderer, 200, 100, 100, 255)
        sdl.RenderFillRect(renderer, &mouse_rect)

        sdl.RenderPresent(renderer)
        sdl.Delay(16)
    }
}
