package main

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:time"
import "core:slice"
import "core:mem"
import "core:math"
import "core:math/rand" 

// ---------------------------------------------------------------------------
// Main
// Takes INSTANCE, gets the modules and container
// Gives modules and time limit to algorithm
// Returns Result and passes it to visualizer
// ---------------------------------------------------------------------------

// Settings

INSTANCE :: "data/ep2/ep2-30-S-R-25.2kp"
TIME :: 0 // used for testing, set to 0 to use same time as paper
TIME_FRACTION :: 0.5
RUNS :: 1
VISUALIZE :: false
ROTATION :: false

Result :: struct {
    best_lay:       Layout,
    best_seq:       State,
    best_profit:    f64,
    elapsed_time:   f64,
    algorithm:      string,
    best_time:      f64,
    moves:          int,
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

    instance := INSTANCE
    batch := len(os.args) > 1
    if batch do instance = os.args[1]

    container, modules, ok := load_instance(instance)

    if !ok do return

    defer delete(modules)

    n := len(modules)

    time_limit := TIME == 0 ? seed_time(n, instance_percent(instance), ROTATION) * TIME_FRACTION : TIME

    total_area := 0
    for m in modules do total_area += m.w * m.h

    // find bound
    //2d
    info, _ := instance2_info(instance)
    bound := info.bound

    // avg_time: f64
    // avg_best_profit: f64
    // best_result: Result 

    profits: [RUNS]f64
    best_time_sum, moves_sum: f64
    best_result: Result
    // defer destroy_result(&best_result)

    destroy_result :: proc(r: ^Result) {
        delete(r.best_lay.x)
        delete(r.best_lay.y)
        delete(r.best_seq.pos)
        delete(r.best_seq.neg)
        delete(r.best_seq.rotated)
    }

    fmt.println("instance:", instance, "runs:", RUNS, "time limit:", time_limit, "s", "fraction:", TIME_FRACTION, "rotation:", ROTATION)

    fmt.println("container:", container)
    for r in 0..<RUNS {
        rand.reset(u64(r + 1)) // seed same for every run

        result := simulated_annealing(modules[:], container, time_limit, .Pisinger, ROTATION)

        profits[r] = result.best_profit
        best_time_sum += result.best_time
        moves_sum += f64(result.moves)
        fmt.printf("run %2d: profit %.0f  (best found after %.2f s, %d runs)\n", r + 1, result.best_profit, result.best_time, result.moves)

        if result.best_profit > best_result.best_profit || r == 0 {
            destroy_result(&best_result)
            best_result = result
        } else {
            destroy_result(&result)
        }
    }

    // statistics over the runs
    best, worst, sum := profits[0], profits[0], 0.0
    for p in profits {
        best = max(best, p)
        worst = min(worst, p)
        sum += p
    }

    avg := sum / RUNS
    sq := 0.0
    for p in profits do sq += (p - avg) * (p - avg)
    std := math.sqrt(sq / (RUNS - 1)) // sample standard deviation

    fmt.println()
    fmt.printf("best %.0f  avg %.1f  worst %.0f  std %.1f\n", best, avg, worst, std)
    fmt.printf("avg time to best %.1f s  avg evaluations per run %.0f\n", best_time_sum / RUNS, moves_sum / RUNS)
    if bound > 0 {
        gap :: proc(v: f64, bound: int) -> f64 { return 100 - v / f64(bound) * 100 }
        fmt.printf("gap to bound (%%): best %.2f  avg %.2f  worst %.2f\n", gap(best, bound), gap(avg, bound), gap(worst, bound))
    }


    if VISUALIZE do visualize2D(modules[:], container, best_result, total_area)
}



// ---------------------------------------------------------------------------
// Load data
// ---------------------------------------------------------------------------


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


instance_percent :: proc(path: string) -> int {
    switch {
    case strings.contains(path, "-25."): return 25
    case strings.contains(path, "-75."): return 75
    case strings.contains(path, "-50."): return 50
    case strings.contains(path, "-90."): return 90
    }
    return 0
}


seed_time :: proc(n, percent: int, rotation := false) -> f64 {
    small_bin := percent == 25 || percent == 50

    t: f64
    switch n {
    // 3D
    case 20:  t = 120
    case 40:  t = small_bin ? 120 : 300
    case 60:  t = small_bin ? 300 : 600
    // 2D
    case 30:  t = small_bin ? 60  : 240
    case 50:  t = small_bin ? 120 : 240
    case 100: t = small_bin ? 240 : 600
    case 200: t = 600
    }

    if rotation do t = min(2 * t, 600) // 2D with rotation, Table 6
    return t
}
