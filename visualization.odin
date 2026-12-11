package main

import "core:fmt"
import rl "vendor:raylib"


// ---------------------------------------------------------------------------
// 2D visualization
// ---------------------------------------------------------------------------

visualize2D :: proc(modules: []Module, container: Container, results: Result, total_area: int) {
    rl.SetConfigFlags({.WINDOW_RESIZABLE, .MSAA_4X_HINT})
    rl.SetTraceLogLevel(.WARNING)
    rl.InitWindow(1200, 900, fmt.ctprintf("Visualizer – %s", results.algorithm))
    defer rl.CloseWindow()
    rl.SetTargetFPS(60)

    for !rl.WindowShouldClose() {

        lay := results.best_lay
        margin  :: 40
        text_h  :: 90
        avail_w := f32(rl.GetScreenWidth()) - 2 * margin
        avail_h := f32(rl.GetScreenHeight()) - 2 * margin - text_h
        scale   := min(avail_w / f32(lay.w), avail_h / f32(lay.h))
        ox      := f32(margin)
        oy      := f32(margin + text_h)

        rl.BeginDrawing()
        rl.ClearBackground(rl.RAYWHITE)

        cont := rl.Rectangle{ox, oy, f32(container.w) * scale, f32(container.h) * scale}

        
        for m, i in modules {
            w, h := dims(m, results.best_seq.rotated[i])
            r := rl.Rectangle{
                ox + f32(lay.x[i]) * scale,
                oy + f32(lay.y[i]) * scale,
                f32(w) * scale,
                f32(h) * scale,
            }

            // grey all modules outside container
            inside := lay.x[i] + w <= container.w && lay.y[i] + h <= container.h
            col := inside ? rl.ColorFromHSV(f32(i) * 137.5, 0.45, 0.95) : rl.Fade(rl.LIGHTGRAY, 0.5)

            rl.DrawRectangleRec(r, col)
            rl.DrawRectangleLinesEx(r, 1, inside ? rl.DARKGRAY : rl.GRAY)

            // add number if big enough
            if r.width > 14 && r.height > 12 {
                rl.DrawText(fmt.ctprintf("%d", i), i32(r.x) + 3, i32(r.y) + 2, 10, rl.BLACK)
            }
        }

        rl.DrawRectangleLinesEx(cont, 3, rl.RED)

        rl.DrawText(
            fmt.ctprintf("container %d x %d  |  profit %.0f  |  elapsed %.1f s",
                container.w, container.h, results.best_profit, results.elapsed_time),
            margin, 15, 20, rl.BLACK,
        )

        rl.EndDrawing()
        free_all(context.temp_allocator)
    }
}


// ---------------------------------------------------------------------------
// 3D visualization
// ---------------------------------------------------------------------------
// visualize3D :: proc(modules: []Module, container: Container, results: Result, total_area: int) {
//     rl.SetConfigFlags({.WINDOW_RESIZABLE, .MSAA_4X_HINT})
//     rl.SetTraceLogLevel(.WARNING)
//     rl.InitWindow(1200, 900, fmt.ctprintf("Visualizer – %s", results.algorithm))
//     defer rl.CloseWindow()
//     rl.SetTargetFPS(60)

//     camera := rl.Camera3D{
//         position   = {14, 12, 14},
//         target     = {0, 0, 0},
//         up         = {0, 1, 0},
//         fovy       = 45,
//         projection = .PERSPECTIVE,
//     }


//     for !rl.WindowShouldClose() {
//         rl.UpdateCamera(&camera, .ORBITAL if rl.IsMouseButtonDown(.LEFT) else .CUSTOM)
//         if rl.IsKeyPressed(.SPACE) do show_outside = !show_outside
//         // camera.fovy = clamp(camera.fovy - rl.GetMouseWheelMove() * 2, 10, 90)

//         rl.BeginDrawing()
//         rl.ClearBackground(rl.RAYWHITE)
//         rl.BeginMode3D(camera)

//         // container (y is up in raylib, which matches our height axis)
//         size := rl.Vector3{f32(container.w), f32(container.h), f32(container.d)} * scale
//         rl.DrawCubeWiresV(size / 2 - centre, size, rl.RED)

//         for m, i in modules {
//             inside := lay.x[i] + m.w <= container.w && lay.y[i] + m.h <= container.h && lay.z[i] + m.d <= container.d
//             if !inside && !show_outside do continue

//             s := rl.Vector3{f32(m.w), f32(m.h), f32(m.d)} * scale
//             corner := rl.Vector3{f32(lay.x[i]), f32(lay.y[i]), f32(lay.z[i])} * scale
//             pos := corner + s / 2 - centre

//             col := inside ? rl.ColorFromHSV(f32(i) * 137.5, 0.45, 0.95) : rl.Fade(rl.LIGHTGRAY, 0.3)
//             rl.DrawCubeV(pos, s, col)
//             rl.DrawCubeWiresV(pos, s, inside ? rl.DARKGRAY : rl.GRAY)
//         }

//         rl.EndMode3D()
//         rl.DrawText(fmt.ctprintf("container %d x %d x %d  |  profit %.0f  |  space: show boxes outside",
//             container.w, container.h, container.d, result.best_profit), 20, 15, 20, rl.BLACK)
//         rl.EndDrawing()
//         free_all(context.temp_allocator)
        
//     }

// }

