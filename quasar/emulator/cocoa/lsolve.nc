// emulator.cocoa.lsolve: the Auto Layout constraint solver (docs/APPKIT.md
// A7, AD-11; docs/FRAMEWORKS.md §7g), written for Quasar from the
// documented behaviour of Auto Layout and the published linear
// programming methods (the simplex method with Bland's rule; lexicographic
// optimisation of goals by priority), not from any other solver's code.
//
// A system has nv real variables and linear constraints
//     sum(coef[j] * x[j]) + constant  REL  0      (REL: =, <=, >=)
// each with a priority. Priority 1000 (required) must hold; the others may
// be violated by an error, and a constraint of a higher priority is
// satisfied as well as it can be before any of a lower one is considered
// (lexicographic: no amount of lower-priority error buys any of a higher
// one). Within one priority the sum of the errors is made smallest.
//
// Unsatisfiable required constraints: when the required constraints
// together have no solution, they are taken in the order they were added
// and each one that cannot hold together with those kept before it is
// broken (left out and marked; broken() says which) - the layout engine
// logs it, as AppKit does, and goes on. A variable the constraints leave
// free (an ambiguous layout) comes out as 0 plus what the basis gives;
// the result is deterministic.
//
// The method: each free variable is the difference of two non-negative
// columns; an optional constraint gets error columns (= two, <= and >=
// one) and an inequality a slack column. Phase 1 finds a basis satisfying
// the required constraints (artificial columns, Bland's rule). Then, for
// each priority from the highest, the sum of that priority's errors is
// minimised from the current basis, and the columns left with a positive
// reduced cost are barred from entering (they stay 0, which keeps that
// optimum while the lower priorities are minimised). Dense tableau: the
// systems Auto Layout makes for a window are small.
@mode(controlled) module emulator.cocoa.lsolve;
import emulator.libraries.cf.base;

public constexpr u64 EQ = 0;
public constexpr u64 LE = 1;
public constexpr u64 GE = 2;
public constexpr f64 REQUIRED = 1000.0;
constexpr f64 EPS = 1.0e-9;
constexpr u64 MAX_PIVOTS = 200000;

// ---- the system --------------------------------------------------------------------------------
//
// +0 nv, +8 the number of rows, +16 their capacity, +24 the rows (40 bytes
// each: +0 relation, +8 priority, +16 constant, +24 the coefficients (nv
// f64), +32 1 when broken), +32 the values (nv f64).
constexpr u64 S_NV = 0;
constexpr u64 S_N = 8;
constexpr u64 S_CAP = 16;
constexpr u64 S_ROWS = 24;
constexpr u64 S_VALUES = 32;
constexpr u64 S_SIZE = 40;
constexpr u64 ROW = 40;

f64 rd(u64 a, u64 i) { return bitcast::<f64>(base.load64(a + i * 8)); }
void wr(u64 a, u64 i, f64 v) { base.store64(a + i * 8, bitcast::<u64>(v)); }
f64 absf(f64 x) { return x < 0.0 ? 0.0 - x : x; }

public u64 create(u64 nv) {
    u64 s = base.mem_zalloc(usize(S_SIZE));
    base.store64(s + S_NV, nv);
    base.store64(s + S_VALUES, base.mem_zalloc(usize(nv * 8 + 8)));
    return s;
}
public void destroy(u64 s) {
    if (s == 0) return;
    u64 rows = base.load64(s + S_ROWS);
    for (u64 i = 0; i < base.load64(s + S_N); i++) base.mem_free(base.load64(rows + i * ROW + 24));
    if (rows != 0) base.mem_free(rows);
    base.mem_free(base.load64(s + S_VALUES));
    base.mem_free(s);
}
public u64 variables(u64 s) { return base.load64(s + S_NV); }
public u64 count(u64 s) { return base.load64(s + S_N); }
u64 row_at(u64 s, u64 i) { return base.load64(s + S_ROWS) + i * ROW; }

// Adds a constraint (constant REL 0 until terms are added); its index.
public u64 add(u64 s, u64 rel, f64 priority, f64 constant) {
    u64 n = base.load64(s + S_N);
    u64 cap = base.load64(s + S_CAP);
    if (n == cap) {
        u64 nc = cap == 0 ? 16 : cap * 2;
        u64 rows = base.load64(s + S_ROWS);
        rows = rows == 0 ? base.mem_zalloc(usize(nc * ROW)) : base.mem_grow(rows, usize(nc * ROW));
        base.store64(s + S_ROWS, rows);
        base.store64(s + S_CAP, nc);
    }
    u64 r = row_at(s, n);
    base.store64(r, rel <= GE ? rel : EQ);
    base.store64(r + 8, bitcast::<u64>(priority >= REQUIRED ? REQUIRED : (priority < 1.0 ? 1.0 : priority)));
    base.store64(r + 16, bitcast::<u64>(constant));
    base.store64(r + 24, base.mem_zalloc(usize(variables(s) * 8 + 8)));
    base.store64(r + 32, 0);
    base.store64(s + S_N, n + 1);
    return n;
}
// Adds coef * x[v] to constraint i (terms on one variable add up).
public void term(u64 s, u64 i, u64 v, f64 coef) {
    if (i >= count(s) || v >= variables(s)) return;
    u64 c = base.load64(row_at(s, i) + 24);
    wr(c, v, rd(c, v) + coef);
}
// Adds k to constraint i's constant (a term with a constant part: a
// baseline, layout.nc).
public void add_constant(u64 s, u64 i, f64 k) {
    if (i >= count(s)) return;
    u64 r = row_at(s, i);
    base.store64(r + 16, bitcast::<u64>(bitcast::<f64>(base.load64(r + 16)) + k));
}
public bool broken(u64 s, u64 i) { return i < count(s) && base.load64(row_at(s, i) + 32) != 0; }
public f64 value(u64 s, u64 v) { return v < variables(s) ? rd(base.load64(s + S_VALUES), v) : 0.0; }
f64 prio(u64 s, u64 i) { return bitcast::<f64>(base.load64(row_at(s, i) + 8)); }
bool required(u64 s, u64 i) { return prio(s, i) >= REQUIRED; }

// ---- the tableau -------------------------------------------------------------------------------
//
// m rows of w = ncols + 1 f64 (the last the right-hand side); basis[m];
// barred[ncols] (1: may not enter); kind[ncols] (0 a variable's half, 1
// an error of priority prio[col], 2 slack, 3 artificial).
struct Tab {
    u64 m;
    u64 ncols;
    u64 t;
    u64 basis;
    u64 barred;
    u64 kind;
    u64 cprio;
}
f64 at(const Tab* k, u64 i, u64 j) { unsafe { return rd((*k).t, i * ((*k).ncols + 1) + j); } }
void put(const Tab* k, u64 i, u64 j, f64 v) { unsafe { wr((*k).t, i * ((*k).ncols + 1) + j, v); } }

void pivot(const Tab* k, u64 r, u64 c) {
    u64 m = 0;
    u64 w = 0;
    unsafe {
        m = (*k).m;
        w = (*k).ncols + 1;
    }
    f64 p = at(k, r, c);
    for (u64 j = 0; j < w; j++) put(k, r, j, at(k, r, j) / p);
    for (u64 i = 0; i < m; i++) {
        if (i == r) continue;
        f64 f = at(k, i, c);
        if (absf(f) < EPS) continue;
        for (u64 j = 0; j < w; j++) {
            f64 x = at(k, i, j) - f * at(k, r, j);
            put(k, i, j, absf(x) < EPS ? 0.0 : x);
        }
    }
    unsafe { base.store64((*k).basis + r * 8, c); }
}

// Minimises the cost given by cost(col) from the current basis (Bland's
// rule); returns the optimum, and fills the reduced costs into red.
f64 minimise(const Tab* k, u64 costs, u64 red) {
    u64 m = 0;
    u64 n = 0;
    u64 basis = 0;
    u64 barred = 0;
    unsafe {
        m = (*k).m;
        n = (*k).ncols;
        basis = (*k).basis;
        barred = (*k).barred;
    }
    u64 pivots = 0;
    while (true) {
        // Reduced costs d_j = c_j - sum_i c_basis(i) * t[i][j].
        for (u64 j = 0; j < n; j++) wr(red, j, rd(costs, j));
        for (u64 i = 0; i < m; i++) {
            f64 cb = rd(costs, base.load64(basis + i * 8));
            if (cb == 0.0) continue;
            for (u64 j = 0; j < n; j++) wr(red, j, rd(red, j) - cb * at(k, i, j));
        }
        u64 enter = n;
        for (u64 j = 0; j < n; j++) {
            if (base.load8(barred + j) == 0 && rd(red, j) < 0.0 - EPS) {
                enter = j;
                break;
            }
        }
        if (enter == n || pivots >= MAX_PIVOTS) break;
        u64 leave = m;
        f64 best = 0.0;
        for (u64 i = 0; i < m; i++) {
            f64 a = at(k, i, enter);
            if (a <= EPS) continue;
            f64 ratio = at(k, i, n) / a;
            if (leave == m || ratio < best - EPS || (absf(ratio - best) <= EPS && base.load64(basis + i * 8) < base.load64(basis + leave * 8))) {
                leave = i;
                best = ratio;
            }
        }
        if (leave == m) break;   // unbounded: cannot happen for these goals
        pivot(k, leave, enter);
        pivots++;
    }
    f64 z = 0.0;
    for (u64 i = 0; i < m; i++) z += rd(costs, base.load64(basis + i * 8)) * at(k, i, n);
    return z;
}

// Builds the tableau for the rows not broken (all, or only the required
// ones and only those in use[] when use != 0), runs phase 1 and, unless
// feasibility is all that is wanted, the priorities. Returns whether the
// required rows hold; fills the values when solved.
bool run(u64 s, u64 use, bool only_feasible) {
    u64 nv = variables(s);
    u64 nr = count(s);
    // Which rows, and their columns.
    u64 m = 0;
    u64 ncols = nv * 2;
    for (u64 i = 0; i < nr; i++) {
        if (base.load64(row_at(s, i) + 32) != 0) continue;
        if (use != 0 && base.load8(use + i) == 0) continue;
        if (only_feasible && !required(s, i)) continue;
        m++;
        u64 rel = base.load64(row_at(s, i));
        if (!required(s, i)) ncols += rel == EQ ? 2 : 1;
        if (rel != EQ) ncols++;
    }
    ncols += m;   // the artificials
    Tab k = Tab{m, ncols, base.mem_zalloc(usize(m * (ncols + 1) * 8 + 8)), base.mem_zalloc(usize(m * 8 + 8)),
                base.mem_zalloc(usize(ncols + 1)), base.mem_zalloc(usize(ncols + 1)), base.mem_zalloc(usize(ncols * 8 + 8))};
    const Tab* kp = &k;
    u64 col = nv * 2;
    u64 ri = 0;
    for (u64 i = 0; i < nr; i++) {
        u64 r = row_at(s, i);
        if (base.load64(r + 32) != 0) continue;
        if (use != 0 && base.load8(use + i) == 0) continue;
        if (only_feasible && !required(s, i)) continue;
        u64 rel = base.load64(r);
        u64 coefs = base.load64(r + 24);
        // a.x + c REL 0  ->  a.x (+ error and slack columns) = -c
        for (u64 v = 0; v < nv; v++) {
            f64 a = rd(coefs, v);
            put(kp, ri, v * 2, a);
            put(kp, ri, v * 2 + 1, 0.0 - a);
        }
        if (!required(s, i)) {
            f64 p = prio(s, i);
            // = : a.x + c - e+ + e- = 0; <= : a.x + c - e+ <= 0; >= : a.x + c + e- >= 0
            if (rel == EQ || rel == LE) {
                put(kp, ri, col, -1.0);
                base.store8(k.kind + col, 1);
                wr(k.cprio, col, p);
                col++;
            }
            if (rel == EQ || rel == GE) {
                put(kp, ri, col, 1.0);
                base.store8(k.kind + col, 1);
                wr(k.cprio, col, p);
                col++;
            }
        }
        if (rel == LE) {
            put(kp, ri, col, 1.0);
            base.store8(k.kind + col, 2);
            col++;
        } else if (rel == GE) {
            put(kp, ri, col, -1.0);
            base.store8(k.kind + col, 2);
            col++;
        }
        f64 rhs = 0.0 - bitcast::<f64>(base.load64(r + 16));
        if (rhs < 0.0) {
            for (u64 j = 0; j < col; j++) put(kp, ri, j, 0.0 - at(kp, ri, j));
            rhs = 0.0 - rhs;
        }
        put(kp, ri, ncols, rhs);
        ri++;
    }
    // Phase 1: an artificial for each row.
    u64 costs = base.mem_zalloc(usize(ncols * 8 + 8));
    u64 red = base.mem_zalloc(usize(ncols * 8 + 8));
    for (u64 i = 0; i < m; i++) {
        u64 a = col + i;
        put(kp, i, a, 1.0);
        base.store8(k.kind + a, 3);
        wr(costs, a, 1.0);
        base.store64(k.basis + i * 8, a);
    }
    f64 infeasibility = minimise(kp, costs, red);
    bool ok = infeasibility <= 1.0e-7;
    if (ok && !only_feasible) {
        // Artificials out of the basis where they can be, and barred.
        for (u64 i = 0; i < m; i++) {
            if (base.load8(k.kind + base.load64(k.basis + i * 8)) != 3) continue;
            for (u64 j = 0; j < col; j++) {
                if (absf(at(kp, i, j)) > EPS) {
                    pivot(kp, i, j);
                    break;
                }
            }
        }
        for (u64 j = col; j < ncols; j++) base.store8(k.barred + j, 1);
        // The priorities, from the highest.
        f64 level = REQUIRED;
        while (true) {
            f64 next = 0.0;
            for (u64 j = 0; j < ncols; j++) {
                if (base.load8(k.kind + j) == 1 && rd(k.cprio, j) < level && rd(k.cprio, j) > next) next = rd(k.cprio, j);
            }
            if (next == 0.0) break;
            level = next;
            for (u64 j = 0; j < ncols; j++) wr(costs, j, base.load8(k.kind + j) == 1 && rd(k.cprio, j) == level ? 1.0 : 0.0);
            f64 z = minimise(kp, costs, red);
            for (u64 j = 0; j < ncols; j++) {
                if (rd(red, j) > EPS) base.store8(k.barred + j, 1);
            }
        }
        // The values.
        u64 vals = base.load64(s + S_VALUES);
        for (u64 v = 0; v < nv; v++) wr(vals, v, 0.0);
        for (u64 i = 0; i < m; i++) {
            u64 b = base.load64(k.basis + i * 8);
            if (b >= nv * 2) continue;
            f64 x = at(kp, i, ncols);
            u64 v = b / 2;
            wr(vals, v, rd(vals, v) + (b % 2 == 0 ? x : 0.0 - x));
        }
        for (u64 v = 0; v < nv; v++) {
            // Round away the arithmetic's dust.
            f64 x = rd(vals, v);
            f64 r = f64(i64(x * 1000000.0 + (x < 0.0 ? -0.5 : 0.5))) / 1000000.0;
            wr(vals, v, r == 0.0 ? 0.0 : r);
        }
    }
    base.mem_free(costs);
    base.mem_free(red);
    base.mem_free(k.t);
    base.mem_free(k.basis);
    base.mem_free(k.barred);
    base.mem_free(k.kind);
    base.mem_free(k.cprio);
    return ok;
}

// Solves the system: marks the required constraints that must be broken
// (see the top) and computes the values. Returns how many were broken.
public u64 solve(u64 s) {
    u64 nr = count(s);
    for (u64 i = 0; i < nr; i++) base.store64(row_at(s, i) + 32, 0);
    u64 broken_n = 0;
    if (!run(s, 0, true)) {
        // Keep the required rows in order while they stay feasible.
        u64 use = base.mem_zalloc(usize(nr + 1));
        for (u64 i = 0; i < nr; i++) {
            if (!required(s, i)) continue;
            base.store8(use + i, 1);
            if (!run(s, use, true)) {
                base.store8(use + i, 0);
                base.store64(row_at(s, i) + 32, 1);
                broken_n++;
            }
        }
        base.mem_free(use);
    }
    bool ok = run(s, 0, false);
    return broken_n;
}
