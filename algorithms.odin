package main

import "core:slice"
import "core:math/rand"
import "core:fmt"
import "core:math"
import "core:time"

State :: struct {
    pos, neg:   []int,
    rotated:    []bool,
} 


Layout :: struct {
    x, y:       []int,
    w, h:       int, // bounding box of all modules, may exceed container size
}


Move_Kind :: enum {
    Swap_Pos,       // swap modules a and b in pos only
    Swap_Neg,       // swap modules a and b in neg only
    Swap_Both,      // swap modules a and b in pos and neg
    Rotate,         // swap width and height of module
}


Move :: struct {
    kind:           Move_Kind,
    a, b:           int,
}


Search :: struct {
    modules:        []Module,
    container:      Container,
    cur, best:      State,
    lay, best_lay:  Layout,
    eval:           Eval_Scratch,
    cur_profit:     f64,
    best_profit:    f64,
    total_moves:    int,
    accepted:       int,
    done:           bool,
    best_time:      f64,
}


// ---------------------------------------------------------------------------
// General algorithm stuff
// ---------------------------------------------------------------------------

make_eval_scratch :: proc(kind: Evaluator, n: int, container: Container) -> (es: Eval_Scratch) {
    es.kind = kind
    es.container = container
    switch kind {
    case .Murata:       
        es.rank_n = make([]int, n)
    case .Pisinger: 
        es.W   = make([]int, n + 2)
        es.H   = make([]int, n + 2)
        es.X   = make([]int, n + 2)
        es.Y   = make([]int, n + 2)
        es.pos = make([]int, n + 2)
        es.at  = make([]int, n + 2)
        es.nxt = make([]int, n + 2)
        es.prv = make([]int, n + 2)
    }
    return
}

destroy_eval_scratch :: proc(sc: ^Eval_Scratch) {
    delete(sc.rank_n); delete(sc.W); delete(sc.H); delete(sc.X); delete(sc.Y);
    delete(sc.pos); delete(sc.at); delete(sc.nxt); delete(sc.prv)
}

// ---------------------------------------------------------------------------

make_state :: proc(n: int) -> State {
    return {make([]int, n), make([]int, n), make([]bool, n)}
}

copy_state :: proc(dst: ^State, src: State) {
    copy(dst.pos, src.pos)
    copy(dst.neg, src.neg)
    copy(dst.rotated, src.rotated)
}

// destroy_state :: proc(s: ^State) {
//     delete(s.a); delete(s.b); delete(s.c)
// }

// ---------------------------------------------------------------------------

make_layout :: proc(n: int) -> Layout {
    return {x = make([]int, n), y = make([]int, n)}
}

copy_layout :: proc(dst: ^Layout, src: Layout) {
    copy(dst.x, src.x)
    copy(dst.y, src.y)
    dst.w, dst.h = src.w, src.h
}

// destroy_layout :: proc(l: ^Layout) {
//     delete(l.x); delete(l.y); delete(l.z)
// }
// ---------------------------------------------------------------------------
// Moves
// ---------------------------------------------------------------------------

swap_ids :: proc(seq: []int, a, b: int) {
    ia, ib := -1, -1
    for v, k in seq {
        if v == a do ia = k
        if v == b do ib = k
    }
    seq[ia], seq[ib] = seq[ib], seq[ia]
}

apply_move :: proc(s: ^State, m: Move) {
    switch m.kind {
    case .Swap_Pos:
        swap_ids(s.pos, m.a, m.b)
    case .Swap_Neg:
        swap_ids(s.neg, m.a, m.b)
    case .Swap_Both:
        swap_ids(s.pos, m.a, m.b)
        swap_ids(s.neg, m.a, m.b)
    case .Rotate:
        s.rotated[m.a] = !s.rotated[m.a]
    }
}

// progress goes from 0 (hot) to 1 (cold). As in the paper, pos-only swaps
// are favoured early and rotations late
random_move :: proc(n: int, rotation: bool) -> Move {
    // picks a first, 0 1 _2_ 3 4
    // we then pick b from n - 1 list, 0 1 _2_ 3  
    // if b is the same or bigger than a we +1, so it's never the same as a
    a := rand.int_max(n)
    b := rand.int_max(n - 1)
    if b >= a do b += 1

    kinds := rotation ? 4 : 3
    switch rand.int_max(kinds) {
        case 0:
            return {.Swap_Pos, a, b}
        case 1:
            return {.Swap_Neg, a, b}
        case 2:
            return {.Swap_Both, a, b}
    }
    return {.Rotate, a, b}
}

// ---------------------------------------------------------------------------
// Sequence pair -> packing
// ---------------------------------------------------------------------------

dims :: proc(m: Module, rotated: bool) -> (w, h: int) {
    if rotated do return m.h, m.w
    return m.w, m.h
}

INF :: max(int) / 2

shades :: proc(X, Y, W, H: []int, a, b: int) -> bool {
    return X[b] + W[b] <= X[a] + W[a] && Y[b] + H[b] <= Y[a] + H[a]
}

contour_outside :: proc(es: ^Eval_Scratch, c: Container, S, T: int) -> bool {
    for q := S; q != T; q = es.nxt[q] {
        r := es.nxt[q]
        corner_x := es.X[q] + es.W[q]
        corner_y := es.Y[r] + es.H[r]
        if corner_x < c.w && corner_y < c.h do return false
    }
    return true
}

evaluate_seminorm :: proc(modules: []Module, s: State, lay: ^Layout, es: ^Eval_Scratch) {
    n := len(modules)
    
    S := n
    T := n + 1

    W, H, X, Y := es.W, es.H, es.X, es.Y //from eval scratch
    pos, at, nxt, prv := es.pos, es.at, es.nxt, es.prv // eval scratch

    // reset everything, this scratch is reused every call
    for m, id in modules {
        W[id], H[id] = dims(m, s.rotated[id])
        X[id] = es.container.w // we do this for the early stop, every modules starts outside the container. 
                            // when it stops early, we don't need to move modules outside
                            // so the remaining unmoved containers do not need to be moved as not to be counted as profit
    }

    // make infinite borders
    W[S], H[S] = 0, INF
    W[T], H[T] = INF, 0

    X[S], Y[S] = 0, 0
    X[T], Y[T] = 0, 0

    pos[S] = 0
    for m, k in s.pos do pos[m] = k + 1
    pos[T] = n + 1

    // setup for contour
    slice.fill(at, -1)
    at[0] = S
    at[n + 1] = T
    nxt[S] = T
    prv[T] = S

    lay.w, lay.h = 0, 0
    for h in s.neg {
        // predecessor scan
        p := pos[h] - 1
        for at[p] == -1 do p -= 1
        i := at[p]
        j := nxt[i]

        // insert h between i and j
        // update relation between prev and h
        prv[h] = i
        nxt[i] = h
        // update relation between h and next
        nxt[h] = j
        prv[j] = h
        // add h to contour
        at[pos[h]] = h

        // place in the corner
        X[h] = X[i] + W[i]
        Y[h] = Y[j] + H[j]

        // walking backwards from h in contour
        q := i
        for shades(X, Y, W, H, h, q) {  // never starts if its not shading left one
            r := prv[q]                 // look at next one
            nxt[r] = h                  // r and h now point at each other since we removed q
            prv[h] = r                  // 
            at[pos[q]] = -1             // q is no longer extreme
            q = r                       // resets so we look at next left
        }

        // walking forwards
        q = j 
        for shades(X, Y, W, H, h, q) {
            r := nxt[q]
            prv[r] = h
            nxt[h] = r
            at[pos[q]] = -1
            q = r
        }


        lay.w = max(lay.w, X[h] + W[h])
        lay.h = max(lay.h, Y[h] + H[h])

        if contour_outside(es, es.container, S, T) do break 
    }

    copy(lay.x, X[:n]) // copies modules from X excluding S and T
    copy(lay.y, Y[:n])
}

evaluate_n2 :: proc(modules: []Module, s: State, lay: ^Layout, rank_n: []int) {
    // rank[id] = where is module [id]

    for id, i in s.neg do rank_n[id] = i

    lay.w, lay.h = 0, 0
    // b: what module, bi: what position in pos seq
    for b, bi in s.pos {
        // get module size, possible rotated
        bw, bh := dims(modules[b], s.rotated[b])
        // reset coordinates
        x, y := 0, 0
        // look at every module places before current
        // as these can only affect the modules position
        // coordinates of first module is 0, so this doesnt run first time
        for a in s.pos[:bi] {
            aw, ah := dims(modules[a], s.rotated[a])
            // we already know a comes before p in pos
            // so check position in neg
            if rank_n[a] < rank_n[b] {
                x = max(x, lay.x[a] + aw) // a before b in both: a left of b
            } else {
                y = max(y, lay.y[a] + ah) // a before in pos, after in neg: a above b
            }
        }
        // set the x and y coordinates for the b module
        lay.x[b], lay.y[b] = x, y
        // increase layout size if the added module made it bigger
        lay.w = max(lay.w, x + bw)
        lay.h = max(lay.h, y + bh)
    }
}

Evaluator :: enum {
    Murata,
    Pisinger,
}

Eval_Scratch :: struct {
    kind: Evaluator,
    rank_n: []int,                  // murata
    container: Container,           // pisinger
    W, H, X, Y: []int,              // Pisinger, n + 2 (with sentinels)
    pos, at, nxt, prv: []int,       // Pisinger contour

}

evaluate :: proc(modules: []Module, s: State, lay: ^Layout, es: ^Eval_Scratch)  {
    switch es.kind {
    case .Murata:
        evaluate_n2(modules, s, lay, es.rank_n)
    case .Pisinger:
        evaluate_seminorm(modules, s, lay, es)
    }
}

// old cost procedure
// profit :: proc(lay: Layout) -> f64 {
//     return f64(lay.w) * f64(lay.h)
// }

profit :: proc(modules: []Module, s: State, lay: Layout, c: Container) -> f64 {
    total := 0
    for m, i in modules {
        w, h := dims(m, s.rotated[i])   // use rotated dims, not m.w/m.h
        if lay.x[i] + w <= c.w && lay.y[i] + h <= c.h {
            total += m.p
        }
    }
    return f64(total)
}


// ---------------------------------------------------------------------------
// Simulated annealing
// ---------------------------------------------------------------------------


Annealer :: struct {
    using search:   Search,
    temp, t0:       f64,
    t_min, alpha:   f64,
    moves_per_temp: int,
    moves_at_temp:  int,
    rotation:       bool,
}


simulated_annealing :: proc(modules: []Module, container: Container, time_limit: f64, evaluator: Evaluator, rotation: bool) -> Result {
    an: Annealer
    init_annealer(&an, modules[:], container, evaluator, rotation)
    defer destroy_annealer(&an)


    time_start := time.tick_now()
    anneal(&an, time_limit, time_start)

    lay := Layout{
        x = slice.clone(an.best_lay.x),
        y = slice.clone(an.best_lay.y),
        w = an.best_lay.w,
        h = an.best_lay.h,
    }
    seq := State{
        pos     = slice.clone(an.best.pos),
        neg     = slice.clone(an.best.neg),
        rotated = slice.clone(an.best.rotated),
    }

    return {lay, seq, an.best_profit, time.duration_seconds(time.tick_since(time_start)), "Simulated annealing", an.best_time, an.total_moves}
}

init_annealer :: proc(an: ^Annealer, modules: []Module, container: Container, evaluator: Evaluator, rotation: bool) {
    n := len(modules)
    an^ = {}
    an.modules = modules
    an.container = container
    an.cur = make_state(n)
    an.best = make_state(n)
    an.lay = make_layout(n)
    an.best_lay = make_layout(n)
    an.rotation = rotation
    // an.rank_n = make([]int, n)

    an.eval = make_eval_scratch(evaluator, n, an.container)



    // pos = neg: every module left of the next, one horizontal row.
    for i in 0 ..< n {
        an.cur.pos[i] = i
        an.cur.neg[i] = i
    }

    // i added this because the sequence starting in a row lead to 85% solved for 200 modules
    rand.shuffle(an.cur.neg)


    evaluate(modules, an.cur, &an.lay, &an.eval)
    // profit :: proc(modules: []Module, s: State, lay: Layout, c: Container)
    an.cur_profit = profit(an.modules, an.cur, an.lay, an.container)
    an.best_profit = an.cur_profit
    copy_state(&an.best, an.cur)
    copy_layout(&an.best_lay, an.lay)

    // see how much an average bad move decreases the profit
    // runs the changes, counts, then reverts
    sum, count := 0.0, 0
    for _ in 0 ..< 200 {
        mv := random_move(n, an.rotation)
        apply_move(&an.cur, mv)
        evaluate(modules, an.cur, &an.lay, &an.eval)
        d := profit(an.modules, an.cur, an.lay, an.container) - an.cur_profit
        if d < 0 {
            sum += -d
            count += 1
        }
        apply_move(&an.cur, mv)
    }

    // we took the average bad move
    // make it so average bad move has 90% chance of being accepted
    avg := count > 0 ? sum / f64(count) : an.cur_profit * 0.1


    // initial temp P = e^-delta E / T
    an.t0 = -avg / math.ln(f64(0.9))

    an.temp = an.t0

    // cool down to 10000x smaller than start temp
    an.t_min = an.t0 * 1e-4
    // cooling rate
    an.alpha = 0.95
    an.moves_per_temp = 100 * n
}




anneal :: proc(an: ^Annealer, time_limit: f64, time_start: time.Tick) {
    CHECK_EVERY :: 1024

    for !an.done {
         frac := time.duration_seconds(time.tick_since(time_start)) / time_limit
         if frac >= 1 {
            an.done = true
            break
        }
        an.temp = an.t0 * math.pow(an.t_min / an.t0, frac)
        for _ in 0 ..< CHECK_EVERY do anneal_step(an, time_start)
    }
    // for !an.done {
    //     for _ in 0 ..< CHECK_EVERY {
    //         if an.done do break
    //         anneal_step(an)
    //     }
    //     if time.duration_seconds(time.tick_since(time_start)) > time_limit {
    //         an.done = true
    //     }
    // }
    // we should consider reheating when it is done before time limit
    // or make the cooling schedule fit the time limit so it doesnt stop while hot
}


anneal_step :: proc(an: ^Annealer, time_start: time.Tick) {
    if an.done do return

    // Divides current temperature change with total temperature change
    progress := math.ln(an.t0 / an.temp) / math.ln(an.t0 / an.t_min)
    mv := random_move(len(an.modules), an.rotation)

    apply_move(&an.cur, mv)
    evaluate(an.modules, an.cur, &an.lay, &an.eval)
    p := profit(an.modules, an.cur, an.lay, an.container)
    delta := p - an.cur_profit

    // if delta <= 0 {
    if delta >= 0 || rand.float64() < math.exp(delta / an.temp) { // check if the rand.float < is correct and how we should do it
        an.cur_profit = p
        an.accepted += 1
        if p > an.best_profit {
            an.best_profit = p
            an.best_time = time.duration_seconds(time.tick_since(time_start))
            copy_state(&an.best, an.cur)
            copy_layout(&an.best_lay, an.lay)
        }
    } else {
        apply_move(&an.cur, mv) // undo
    }

    an.total_moves += 1
    // an.moves_at_temp += 1
    // if an.moves_at_temp >= an.moves_per_temp {
    //     an.moves_at_temp = 0
    //     an.temp *= an.alpha
    //     if an.temp < an.t_min do an.done = true
    // }
}


destroy_annealer :: proc(an: ^Annealer) {
    delete(an.cur.pos); delete(an.cur.neg); delete(an.cur.rotated)
    delete(an.best.pos); delete(an.best.neg); delete(an.best.rotated)
    delete(an.lay.x); delete(an.lay.y)
    delete(an.best_lay.x); delete(an.best_lay.y)
    destroy_eval_scratch(&an.eval)
}
