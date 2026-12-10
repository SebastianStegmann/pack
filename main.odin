package main

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:time"
import "core:slice"
import "core:mem"

// ---------------------------------------------------------------------------
// Main
// Takes INSTANCE, gets the modules and container
// Gives modules and time limit to algorithm
// Returns Result and passes it to visualizer
// ---------------------------------------------------------------------------


Result :: struct {
    best_lay: Layout,
    best_seq: State,
    best_profit: f64,
    elapsed_time: f64,
    algorithm: string,
    best_time: f64,
}


main :: proc() {
    when ODIN_DEBUG {
        track: mem.Tracking_Allocator
        mem.tracking_allocator_init(&track, context.allocator)
        context.allocator = mem.tracking_allocator(&track)

        defer {
            if len(track.allocation_map) > 0 {
                fmt.eprintf("=== %v allocations not freed: ===\n", len(track.allocation_map))
                for _, entry in track.allocation_map {
                    fmt.eprintf("- %v bytes @ %v\n", entry.size, entry.location)
                }
            }
            if len(track.bad_free_array) > 0 {
                fmt.eprintf("=== %v incorrect frees: ===\n", len(track.bad_free_array))
                for entry in track.bad_free_array {
                    fmt.eprintf("- %p @ %v\n", entry.memory, entry.location)
                }
            }
            mem.tracking_allocator_destroy(&track)
        }
    }

    container, modules, ok := load_instance(INSTANCE)

    if !ok do return

    defer delete(modules)

    runs :: 2
    percent :: 25
    rotation :: false

    time_limit := seed_time(len(modules), percent, rotation)

    total_area := 0
    for m in modules do total_area += m.w * m.h

    avg_time: f64
    avg_best_profit: f64
    // overall_best_cost: f64
    // result: Result
    best_result: Result 
    defer destroy_result(&best_result)

    destroy_result :: proc(r: ^Result) {
        delete(r.best_lay.x)
        delete(r.best_lay.y)
        delete(r.best_seq.pos)
        delete(r.best_seq.neg)
        delete(r.best_seq.rotated)
    }

    fmt.println("instance:", INSTANCE, "runs:", runs, "time limit:", time_limit, "rotation:", rotation)

    fmt.println("container:", container, "first module:", modules[0])
    for r in 0..<runs {
        result := simulated_annealing(modules[:], container, time_limit, .Pisinger, rotation)
        // result = hillclimber(modules[:], time_limit, .Murata)

        fmt.println(result.best_profit)
        avg_time += result.elapsed_time
        avg_best_profit += result.best_profit

        if result.best_profit > best_result.best_profit || r == 0 {
            destroy_result(&best_result)
            best_result = result
        } else {
            destroy_result(&result)
        }

    }

    fmt.println("Avg time: ", avg_time / runs)
    fmt.println("Avg best profit: ", avg_best_profit / runs)
    fmt.println("Best observed profit: ", best_result.best_profit)
    fmt.println("Best solution found at: ", best_result.best_time)

    fmt.println("results:", best_result)

    visualize2D(modules[:], container, best_result, total_area)
}

seed_time :: proc(n, percent: int, rotation: bool) -> f64 {
    t: f64
    switch n {
    case 30:  t = percent == 25 ? 60  : 240
    case 50:  t = percent == 25 ? 120 : 240
    case 100: t = percent == 25 ? 240 : 600
    case:     t = 600
    }
    if rotation do t = min(2 * t, 600)
    return t
}


// ---------------------------------------------------------------------------
// Load data
// ---------------------------------------------------------------------------


INSTANCE :: "data/ep2/ep2-30-S-R-25.2kp"

Container :: struct {
    w, h: int,
}

Module :: struct {
    id, w, h, p: int,
}

field :: proc(parts: []string, i: int) -> int {
    v, _ := strconv.parse_int(parts[i])
    return v
}


// Format:
// rect, id, w, h, p
load_instance :: proc(path: string) -> (container: Container, modules: [dynamic]Module, ok: bool) {
    data, err := os.read_entire_file(path, context.allocator)
    if err != nil {
        fmt.eprintln("could not read", path, err)
        return
    }
    defer delete(data)

    it := string(data)

    // read container
    c : string
    c, _ = strings.split_lines_iterator(&it)
    c_split := strings.split(c, ", ")
    defer delete(c_split)

    container = Container{field(c_split, 1), field(c_split, 2)}

    for line in strings.split_lines_iterator(&it) {

        // assumes every file is formatted correctly
        parts := strings.split(line, ", ")
        defer delete(parts)

        m := Module{field(parts, 1), field(parts, 2), field(parts, 3), field(parts, 4)}
        append(&modules, m)
    }
    return container, modules, len(modules) >= 2
}
