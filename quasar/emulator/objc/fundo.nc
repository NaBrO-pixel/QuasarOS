// emulator.objc.fundo: NSUndoManager (docs/FOUNDATION.md F6d), from
// Apple's "Undo Architecture" guide and Foundation's documentation.
//
// Actions are registered with registerUndoWithTarget:selector:object:,
// registerUndoWithTarget:handler: or through prepareWithInvocationTarget:
// (the next message the manager does not itself answer is recorded as an
// NSInvocation). Targets are not retained, objects, invocations and
// blocks are. Actions go into the innermost open group; groups nest
// (beginUndoGrouping/endUndoGrouping) and a closed outermost group goes
// onto the undo stack (empty groups are dropped). With groupsByEvent (the
// default) a registration with no group open opens one, closed when the
// current run loop is about to wait or exits (a CFRunLoopObserver in the
// common modes) or by undo. undo closes that group when it is the only
// one open (nested groups raise NSInternalInconsistencyException), takes
// the top group off the undo stack and performs its actions in reverse
// order inside a group whose registrations go onto the redo stack; redo
// is the mirror image. A registration outside undo and redo clears the
// redo stack. levelsOfUndo (0, unlimited, by default) drops the oldest
// groups. Action names give the menu titles ("Undo <name>", "Redo
// <name>"; English). The eight NSUndoManager notifications are posted
// on the default center; registration can be disabled and enabled in
// matched pairs (an unmatched enable raises).
//
// Planned: undoNestedGroup, runLoopModes, setActionIsDiscardable: and
// NSUndoManagerGroupIsDiscardableKey, localized menu titles.
@mode(controlled) module emulator.objc.fundo;
import emulator.libraries.cf.base;
import emulator.libraries.cf.buf;
import emulator.libraries.cf.object;
import emulator.libraries.cf.runloop;
import emulator.libraries.cf.string;
import emulator.objc.arc;
import emulator.objc.blocks;
import emulator.objc.classes;
import emulator.objc.dispatch;
import emulator.objc.fbase;
import emulator.objc.fnotify;
import emulator.objc.nsobject;

u64 rd(u64 o, u64 off) { return base.load64(o + off); }
void wr(u64 o, u64 off, u64 v) { base.store64(o + off, v); }
u64 sel(str s) { return fbase.sel(s); }
u64 retain(u64 o) { return o == 0 ? 0 : arc.quasar_objc_retain(o); }
void release(u64 o) { if (o != 0) arc.quasar_objc_release(o); }
u64 count(u64 a) { return dispatch.send0(a, sel("count")); }
u64 item(u64 a, u64 i) { return dispatch.send1(a, sel("objectAtIndex:"), i); }
u64 last(u64 a) { return dispatch.send0(a, sel("lastObject")); }
void add_to(u64 a, u64 o) { u64 x = dispatch.send1(a, sel("addObject:"), o); }
u64 new_array() { return dispatch.send0(dispatch.send0(fbase.cls(fbase.NSMUTABLEARRAY), sel("alloc")), sel("init")); }

// ---- the notification names -----------------------------------------------------------------

static u64[8] NAMES = {};
public constexpr u32 COUNT = 8;
constexpr usize CHECKPOINT = 0;
constexpr usize WILL_UNDO = 1;
constexpr usize WILL_REDO = 2;
constexpr usize DID_UNDO = 3;
constexpr usize DID_REDO = 4;
constexpr usize DID_OPEN = 5;
constexpr usize WILL_CLOSE = 6;
constexpr usize DID_CLOSE = 7;
str<'static> plain_name(u32 i) {
    switch (i) {
        case 0: return "NSUndoManagerCheckpointNotification";
        case 1: return "NSUndoManagerWillUndoChangeNotification";
        case 2: return "NSUndoManagerWillRedoChangeNotification";
        case 3: return "NSUndoManagerDidUndoChangeNotification";
        case 4: return "NSUndoManagerDidRedoChangeNotification";
        case 5: return "NSUndoManagerDidOpenUndoGroupNotification";
        case 6: return "NSUndoManagerWillCloseUndoGroupNotification";
        default: return "NSUndoManagerDidCloseUndoGroupNotification";
    }
}
public str<'static> symbol_name(u32 i) {
    switch (i) {
        case 0: return "_NSUndoManagerCheckpointNotification";
        case 1: return "_NSUndoManagerWillUndoChangeNotification";
        case 2: return "_NSUndoManagerWillRedoChangeNotification";
        case 3: return "_NSUndoManagerDidUndoChangeNotification";
        case 4: return "_NSUndoManagerDidRedoChangeNotification";
        case 5: return "_NSUndoManagerDidOpenUndoGroupNotification";
        case 6: return "_NSUndoManagerWillCloseUndoGroupNotification";
        default: return "_NSUndoManagerDidCloseUndoGroupNotification";
    }
}
public u64 address(u32 i) { unsafe { return u64(addr(&NAMES[usize(i)])); } }
public optional<u64> lookup(str n) {
    for (u32 i = 0; i < COUNT; i++) {
        if (n == symbol_name(i)) return some(address(i));
    }
    return none;
}
void post(u64 um, usize which) {
    u64 n = 0;
    unsafe { n = NAMES[which]; }
    fnotify.post_name(n, um, 0);
}

// ---- groups and actions ---------------------------------------------------------------------
//
// A group (_QuasarUndoGroup, 24 bytes): +8 its items (an NSMutableArray of
// actions and groups), +16 its action name (or 0).
// An action (_QuasarUndoAction, 40 bytes): +8 kind (1 selector, 2
// invocation, 3 block), +16 the target (not retained), +24 the selector,
// +32 the object, invocation or block (retained; a block copied).

static u64 C_GROUP = 0;
static u64 C_ACTION = 0;
u64 c_group() { unsafe { return C_GROUP; } }
u64 c_action() { unsafe { return C_ACTION; } }
bool is_group(u64 o) { return fbase.kind_of(o, c_group()); }

// A new group (+1).
u64 new_group() {
    u64 g = nsobject.create(c_group(), 0);
    wr(g, 8, new_array());
    return g;
}
u64 items(u64 g) { return rd(g, 8); }
void set_name(u64 g, u64 n) {
    u64 old = rd(g, 16);
    wr(g, 16, n == 0 ? 0 : dispatch.send0(n, sel("copy")));
    release(old);
}
extern "C" void quasar_QuasarUndoGroup_dealloc(u64 g, u64 cmd) {
    release(rd(g, 8));
    release(rd(g, 16));
    nsobject.dispose(g);
}
extern "C" void quasar_QuasarUndoAction_dealloc(u64 a, u64 cmd) {
    if (rd(a, 8) == 3) {
        blocks.quasar_Block_release(rd(a, 32));
    } else {
        release(rd(a, 32));
    }
    nsobject.dispose(a);
}
// A new action (+1).
u64 new_action(u64 kind, u64 target, u64 s, u64 payload) {
    u64 a = nsobject.create(c_action(), 0);
    wr(a, 8, kind);
    wr(a, 16, target);
    wr(a, 24, s);
    wr(a, 32, kind == 3 ? blocks.quasar_Block_copy(payload) : retain(payload));
    return a;
}
void run_action(u64 a) {
    u64 t = rd(a, 16);
    u64 k = rd(a, 8);
    if (k == 1) {
        u64 x = dispatch.send1(t, rd(a, 24), rd(a, 32));
    } else if (k == 2) {
        u64 inv = rd(a, 32);
        u64 x = dispatch.send1(inv, sel("invokeWithTarget:"), t);
    } else {
        u64 b = rd(a, 32);
        u64 x = base.call2(base.load64(b + 16), b, t);
    }
}
// Performs group g's actions, last first.
void perform(u64 g) {
    u64 its = items(g);
    u64 i = count(its);
    while (i > 0) {
        i--;
        u64 o = item(its, i);
        if (is_group(o)) {
            perform(o);
        } else {
            run_action(o);
        }
    }
}
// Removes target's actions from group g (and nested groups); whether g is
// left empty.
bool strip(u64 g, u64 target) {
    u64 its = items(g);
    u64 i = count(its);
    while (i > 0) {
        i--;
        u64 o = item(its, i);
        bool gone = is_group(o) ? strip(o, target) : rd(o, 16) == target;
        if (gone) {
            u64 x = dispatch.send1(its, sel("removeObjectAtIndex:"), i);
        }
    }
    return count(its) == 0;
}

// ---- the manager ----------------------------------------------------------------------------
//
// NSUndoManager (88 bytes): +8 undo stack, +16 redo stack (NSMutableArrays
// of groups, oldest first), +24 the open groups (outermost first), +32
// state (0, 1 undoing, 2 redoing), +40 the disable count, +48
// levelsOfUndo, +56 groupsByEvent, +64 the prepared invocation target,
// +72 the run loop observer (or 0), +80 whether the outermost open group
// was opened by a registration.

constexpr u64 SIZE = 88;
constexpr u64 NORMAL = 0;
constexpr u64 UNDOING = 1;
constexpr u64 REDOING = 2;

extern "C" u64 quasar_NSUndoManager_init(u64 um, u64 cmd) {
    wr(um, 8, new_array());
    wr(um, 16, new_array());
    wr(um, 24, new_array());
    wr(um, 56, 1);
    return um;
}
extern "C" void quasar_NSUndoManager_dealloc(u64 um, u64 cmd) {
    u64 ob = rd(um, 72);
    if (ob != 0) {
        runloop.quasar_CFRunLoopObserverInvalidate(ob);
        object.release(ob);
    }
    release(rd(um, 8));
    release(rd(um, 16));
    release(rd(um, 24));
    nsobject.dispose(um);
}
u64 level(u64 um) { return count(rd(um, 24)); }

void inconsistent(str what) { fbase.raise(fbase.INTERNAL_INCONSISTENCY, what); }

void trim(u64 um) {
    u64 n = rd(um, 48);
    if (n == 0) return;
    u64 s = rd(um, 8);
    while (count(s) > n) {
        u64 x = dispatch.send1(s, sel("removeObjectAtIndex:"), 0);
    }
}

void begin_group(u64 um, bool user) {
    if (user && rd(um, 32) == NORMAL) post(um, CHECKPOINT);
    u64 g = new_group();
    add_to(rd(um, 24), g);
    release(g);
    if (user) post(um, DID_OPEN);
}
void end_group(u64 um, bool user) {
    u64 open = rd(um, 24);
    if (count(open) == 0) inconsistent("endUndoGrouping called with no matching beginUndoGrouping");
    if (user) {
        if (rd(um, 32) == NORMAL) post(um, CHECKPOINT);
        post(um, WILL_CLOSE);
    }
    u64 g = retain(last(open));
    u64 x = dispatch.send0(open, sel("removeLastObject"));
    if (count(items(g)) != 0) {
        if (count(open) == 0) {
            add_to(rd(um, 32) == UNDOING ? rd(um, 16) : rd(um, 8), g);
            trim(um);
        } else {
            add_to(items(last(open)), g);
        }
    }
    if (count(open) == 0) wr(um, 80, 0);
    release(g);
    if (user) post(um, DID_CLOSE);
}

// The run loop observer: closes a group a registration opened.
extern "C" void quasar_undo_observer(u64 ob, u64 activity, u64 um) {
    if (rd(um, 80) != 0 && level(um) == 1 && rd(um, 32) == NORMAL) end_group(um, true);
}
void watch_run_loop(u64 um) {
    if (rd(um, 72) != 0) return;
    u64[5] ctx = {};
    ctx[1] = um;
    u64 ob = 0;
    unsafe { ob = runloop.quasar_CFRunLoopObserverCreate(0, runloop.BEFORE_WAITING | runloop.EXIT, 1, 0, base.fn_addr(quasar_undo_observer), u64(addr(&ctx[0]))); }
    runloop.quasar_CFRunLoopAddObserver(runloop.quasar_CFRunLoopGetCurrent(), ob, runloop.common_modes());
    wr(um, 72, ob);
}

// Adds action a (+1, consumed) to the innermost open group.
void enlist(u64 um, u64 a) {
    if (rd(um, 40) != 0) {
        release(a);
        return;
    }
    if (level(um) == 0) {
        if (rd(um, 56) == 0) {
            release(a);
            inconsistent("-[NSUndoManager registerUndo...]: there is no open undo group and groupsByEvent is off; call beginUndoGrouping first");
        }
        begin_group(um, true);
        wr(um, 80, 1);
        watch_run_loop(um);
    }
    add_to(items(last(rd(um, 24))), a);
    release(a);
    if (rd(um, 32) == NORMAL) {
        u64 x = dispatch.send0(rd(um, 16), sel("removeAllObjects"));
    }
}

extern "C" void quasar_NSUndoManager_registerSelector(u64 um, u64 cmd, u64 target, u64 s, u64 obj) {
    if (s == 0) fbase.raise(fbase.INVALID_ARGUMENT, "-[NSUndoManager registerUndoWithTarget:selector:object:]: NULL selector");
    enlist(um, new_action(1, target, s, obj));
}
extern "C" void quasar_NSUndoManager_registerHandler(u64 um, u64 cmd, u64 target, u64 b) {
    if (b == 0) fbase.raise(fbase.INVALID_ARGUMENT, "-[NSUndoManager registerUndoWithTarget:handler:]: nil handler");
    enlist(um, new_action(3, target, 0, b));
}
extern "C" u64 quasar_NSUndoManager_prepare(u64 um, u64 cmd, u64 target) {
    wr(um, 64, target);
    return um;
}
extern "C" u64 quasar_NSUndoManager_methodSignatureForSelector(u64 um, u64 cmd, u64 s) {
    u64 t = rd(um, 64);
    if (t != 0) return dispatch.send1(t, cmd, s);
    return dispatch.send1(um, sel("_quasar_ownSignature:"), s);
}
extern "C" void quasar_NSUndoManager_forwardInvocation(u64 um, u64 cmd, u64 inv) {
    u64 t = rd(um, 64);
    if (t == 0) {
        u64 x = dispatch.send1(um, sel("_quasar_ownForward:"), inv);
        return;
    }
    wr(um, 64, 0);
    u64 y = dispatch.send1(inv, sel("setTarget:"), 0);
    u64 z = dispatch.send0(inv, sel("retainArguments"));
    enlist(um, new_action(2, t, 0, inv));
}

extern "C" void quasar_NSUndoManager_beginUndoGrouping(u64 um, u64 cmd) { begin_group(um, true); }
extern "C" void quasar_NSUndoManager_endUndoGrouping(u64 um, u64 cmd) { end_group(um, true); }
extern "C" i64 quasar_NSUndoManager_groupingLevel(u64 um, u64 cmd) { return i64(level(um)); }

// Undo (or redo when redo): the top group of the stack, performed.
void back(u64 um, bool redo) {
    if (rd(um, 32) != NORMAL) inconsistent(redo ? "redo was called while undoing or redoing" : "undo was called while undoing or redoing");
    u64 lv = level(um);
    if (lv > 1) inconsistent(redo ? "redo was called with too many nested undo groups" : "undo was called with too many nested undo groups");
    if (lv == 1) {
        if (redo) inconsistent("redo was called with an undo group open");
        end_group(um, true);
    }
    u64 stack = redo ? rd(um, 16) : rd(um, 8);
    if (count(stack) == 0) return;
    post(um, redo ? WILL_REDO : WILL_UNDO);
    u64 g = retain(last(stack));
    u64 x = dispatch.send0(stack, sel("removeLastObject"));
    wr(um, 32, redo ? REDOING : UNDOING);
    begin_group(um, false);
    set_name(last(rd(um, 24)), rd(g, 16));
    perform(g);
    end_group(um, false);
    wr(um, 32, NORMAL);
    release(g);
    post(um, redo ? DID_REDO : DID_UNDO);
}
extern "C" void quasar_NSUndoManager_undo(u64 um, u64 cmd) { back(um, false); }
extern "C" void quasar_NSUndoManager_redo(u64 um, u64 cmd) { back(um, true); }
// Whether the outermost open group (a registration's) has actions.
bool open_has_actions(u64 um) {
    u64 open = rd(um, 24);
    return rd(um, 32) == NORMAL && count(open) != 0 && count(items(item(open, 0))) != 0;
}
extern "C" u8 quasar_NSUndoManager_canUndo(u64 um, u64 cmd) { return count(rd(um, 8)) != 0 || open_has_actions(um) ? 1 : 0; }
extern "C" u8 quasar_NSUndoManager_canRedo(u64 um, u64 cmd) {
    post(um, CHECKPOINT);
    return count(rd(um, 16)) != 0 ? 1 : 0;
}
extern "C" u8 quasar_NSUndoManager_isUndoing(u64 um, u64 cmd) { return rd(um, 32) == UNDOING ? 1 : 0; }
extern "C" u8 quasar_NSUndoManager_isRedoing(u64 um, u64 cmd) { return rd(um, 32) == REDOING ? 1 : 0; }

extern "C" void quasar_NSUndoManager_disable(u64 um, u64 cmd) { wr(um, 40, rd(um, 40) + 1); }
extern "C" void quasar_NSUndoManager_enable(u64 um, u64 cmd) {
    if (rd(um, 40) == 0) inconsistent("-[NSUndoManager enableUndoRegistration] may only be invoked with matching call to disableUndoRegistration");
    wr(um, 40, rd(um, 40) - 1);
}
extern "C" u8 quasar_NSUndoManager_isEnabled(u64 um, u64 cmd) { return rd(um, 40) == 0 ? 1 : 0; }
extern "C" u64 quasar_NSUndoManager_levelsOfUndo(u64 um, u64 cmd) { return rd(um, 48); }
extern "C" void quasar_NSUndoManager_setLevelsOfUndo(u64 um, u64 cmd, u64 n) {
    wr(um, 48, n);
    trim(um);
}
extern "C" u8 quasar_NSUndoManager_groupsByEvent(u64 um, u64 cmd) { return u8(rd(um, 56)); }
extern "C" void quasar_NSUndoManager_setGroupsByEvent(u64 um, u64 cmd, u8 v) { wr(um, 56, v != 0 ? 1 : 0); }

extern "C" void quasar_NSUndoManager_removeAllActions(u64 um, u64 cmd) {
    u64 x = dispatch.send0(rd(um, 8), sel("removeAllObjects"));
    x = dispatch.send0(rd(um, 16), sel("removeAllObjects"));
    x = dispatch.send0(rd(um, 24), sel("removeAllObjects"));
    wr(um, 40, 0);
    wr(um, 80, 0);
}
void strip_stack(u64 s, u64 target) {
    u64 i = count(s);
    while (i > 0) {
        i--;
        if (strip(item(s, i), target)) {
            u64 x = dispatch.send1(s, sel("removeObjectAtIndex:"), i);
        }
    }
}
extern "C" void quasar_NSUndoManager_removeAllActionsWithTarget(u64 um, u64 cmd, u64 target) {
    strip_stack(rd(um, 8), target);
    strip_stack(rd(um, 16), target);
    u64 open = rd(um, 24);
    for (u64 i = 0; i < count(open); i++) {
        bool e = strip(item(open, i), target);
    }
}

// The group an action name applies to: the outermost open group, else
// the top of the undo stack.
u64 named_group(u64 um) {
    u64 open = rd(um, 24);
    if (count(open) != 0) return item(open, 0);
    return last(rd(um, 8));
}
extern "C" void quasar_NSUndoManager_setActionName(u64 um, u64 cmd, u64 n) {
    if (n == 0) fbase.raise(fbase.INVALID_ARGUMENT, "-[NSUndoManager setActionName:]: nil name");
    u64 g = named_group(um);
    if (g != 0) set_name(g, n);
}
u64 name_or_empty(u64 g) {
    if (g == 0 || rd(g, 16) == 0) return fbase.ar(string.from_str(""));
    return rd(g, 16);
}
extern "C" u64 quasar_NSUndoManager_undoActionName(u64 um, u64 cmd) {
    if (open_has_actions(um)) return name_or_empty(item(rd(um, 24), 0));
    return name_or_empty(last(rd(um, 8)));
}
extern "C" u64 quasar_NSUndoManager_redoActionName(u64 um, u64 cmd) { return name_or_empty(last(rd(um, 16))); }
u64 title(str verb, u64 n) {
    buf.Buf b = buf.make();
    buf.text(&mut b, verb);
    if (n != 0 && string.length(n) != 0) {
        buf.byte(&mut b, ' ');
        string.utf8(n, &mut b);
    }
    u64 s = string.from_bytes(b.p, b.len, string.ENC_UTF8);
    buf.release(&mut b);
    return fbase.ar(s);
}
extern "C" u64 quasar_NSUndoManager_undoMenuTitleFor(u64 um, u64 cmd, u64 n) { return title("Undo", n); }
extern "C" u64 quasar_NSUndoManager_redoMenuTitleFor(u64 um, u64 cmd, u64 n) { return title("Redo", n); }
extern "C" u64 quasar_NSUndoManager_undoMenuItemTitle(u64 um, u64 cmd) { return title("Undo", quasar_NSUndoManager_undoActionName(um, 0)); }
extern "C" u64 quasar_NSUndoManager_redoMenuItemTitle(u64 um, u64 cmd) { return title("Redo", quasar_NSUndoManager_redoActionName(um, 0)); }

public void install() {
    unsafe {
        for (u32 i = 0; i < COUNT; i++) NAMES[usize(i)] = string.from_str(plain_name(i));
    }
    u64 root = nsobject.class_object();
    u64 g = fbase.define("_QuasarUndoGroup", root, 0, 24);
    u64 a = fbase.define("_QuasarUndoAction", root, 0, 40);
    u64 um = fbase.define("NSUndoManager", root, 0, u32(SIZE));
    unsafe {
        C_GROUP = g;
        C_ACTION = a;
    }
    fbase.set_cls(fbase.NSUNDOMANAGER, um);
    fbase.im(g, "dealloc", "v16@0:8", base.fn_addr(quasar_QuasarUndoGroup_dealloc));
    fbase.im(a, "dealloc", "v16@0:8", base.fn_addr(quasar_QuasarUndoAction_dealloc));
    // NSObject's own forwarding, kept under other names for the manager.
    // (install runs with classes.LOCK held: no runtime API here.)
    u64 sig = base.load64(classes.own_method(root, classes.sel_intern_str("methodSignatureForSelector:")) + 16);
    u64 fwd = base.load64(classes.own_method(root, classes.sel_intern_str("forwardInvocation:")) + 16);
    fbase.im(um, "_quasar_ownSignature:", "@24@0:8:16", sig);
    fbase.im(um, "_quasar_ownForward:", "v24@0:8@16", fwd);
    fbase.im(um, "init", "@16@0:8", base.fn_addr(quasar_NSUndoManager_init));
    fbase.im(um, "dealloc", "v16@0:8", base.fn_addr(quasar_NSUndoManager_dealloc));
    fbase.im(um, "registerUndoWithTarget:selector:object:", "v40@0:8@16:24@32", base.fn_addr(quasar_NSUndoManager_registerSelector));
    fbase.im(um, "registerUndoWithTarget:handler:", "v32@0:8@16@?24", base.fn_addr(quasar_NSUndoManager_registerHandler));
    fbase.im(um, "prepareWithInvocationTarget:", "@24@0:8@16", base.fn_addr(quasar_NSUndoManager_prepare));
    fbase.im(um, "methodSignatureForSelector:", "@24@0:8:16", base.fn_addr(quasar_NSUndoManager_methodSignatureForSelector));
    fbase.im(um, "forwardInvocation:", "v24@0:8@16", base.fn_addr(quasar_NSUndoManager_forwardInvocation));
    fbase.im(um, "beginUndoGrouping", "v16@0:8", base.fn_addr(quasar_NSUndoManager_beginUndoGrouping));
    fbase.im(um, "endUndoGrouping", "v16@0:8", base.fn_addr(quasar_NSUndoManager_endUndoGrouping));
    fbase.im(um, "groupingLevel", "q16@0:8", base.fn_addr(quasar_NSUndoManager_groupingLevel));
    fbase.im(um, "undo", "v16@0:8", base.fn_addr(quasar_NSUndoManager_undo));
    fbase.im(um, "redo", "v16@0:8", base.fn_addr(quasar_NSUndoManager_redo));
    fbase.im(um, "canUndo", "c16@0:8", base.fn_addr(quasar_NSUndoManager_canUndo));
    fbase.im(um, "canRedo", "c16@0:8", base.fn_addr(quasar_NSUndoManager_canRedo));
    fbase.im(um, "isUndoing", "c16@0:8", base.fn_addr(quasar_NSUndoManager_isUndoing));
    fbase.im(um, "isRedoing", "c16@0:8", base.fn_addr(quasar_NSUndoManager_isRedoing));
    fbase.im(um, "disableUndoRegistration", "v16@0:8", base.fn_addr(quasar_NSUndoManager_disable));
    fbase.im(um, "enableUndoRegistration", "v16@0:8", base.fn_addr(quasar_NSUndoManager_enable));
    fbase.im(um, "isUndoRegistrationEnabled", "c16@0:8", base.fn_addr(quasar_NSUndoManager_isEnabled));
    fbase.im(um, "levelsOfUndo", "Q16@0:8", base.fn_addr(quasar_NSUndoManager_levelsOfUndo));
    fbase.im(um, "setLevelsOfUndo:", "v24@0:8Q16", base.fn_addr(quasar_NSUndoManager_setLevelsOfUndo));
    fbase.im(um, "groupsByEvent", "c16@0:8", base.fn_addr(quasar_NSUndoManager_groupsByEvent));
    fbase.im(um, "setGroupsByEvent:", "v20@0:8c16", base.fn_addr(quasar_NSUndoManager_setGroupsByEvent));
    fbase.im(um, "removeAllActions", "v16@0:8", base.fn_addr(quasar_NSUndoManager_removeAllActions));
    fbase.im(um, "removeAllActionsWithTarget:", "v24@0:8@16", base.fn_addr(quasar_NSUndoManager_removeAllActionsWithTarget));
    fbase.im(um, "setActionName:", "v24@0:8@16", base.fn_addr(quasar_NSUndoManager_setActionName));
    fbase.im(um, "undoActionName", "@16@0:8", base.fn_addr(quasar_NSUndoManager_undoActionName));
    fbase.im(um, "redoActionName", "@16@0:8", base.fn_addr(quasar_NSUndoManager_redoActionName));
    fbase.im(um, "undoMenuItemTitle", "@16@0:8", base.fn_addr(quasar_NSUndoManager_undoMenuItemTitle));
    fbase.im(um, "redoMenuItemTitle", "@16@0:8", base.fn_addr(quasar_NSUndoManager_redoMenuItemTitle));
    fbase.im(um, "undoMenuTitleForUndoActionName:", "@24@0:8@16", base.fn_addr(quasar_NSUndoManager_undoMenuTitleFor));
    fbase.im(um, "redoMenuTitleForUndoActionName:", "@24@0:8@16", base.fn_addr(quasar_NSUndoManager_redoMenuTitleFor));
}
