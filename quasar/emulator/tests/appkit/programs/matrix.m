/* AppKit A12d: NSMatrix (docs/FRAMEWORKS.md §7e). The first part checks
 * the grid against AppKit's documented behaviour (making cells from a
 * prototype or a class, the frames and hit testing, rows and columns
 * added, inserted and removed, selection in each mode, the actions, the
 * refusals); the second is driven by matrix.script: a radio matrix
 * (clicks, a press moved to another cell, a press released outside, a
 * disabled cell, a double click, the arrow keys), a list matrix (Shift
 * and Command clicks, a double click) and a highlight matrix of a check
 * box and a plain cell. The
 * cells drawn have no titles, so the snapshots (light, then dark) need no
 * fonts. */
#include <AppKit/AppKit.h>
#include <objc/runtime.h>
#include <stdio.h>

static const char *R(NSRect r) {
    static char buf[8][48];
    static int k;
    k = (k + 1) % 8;
    snprintf(buf[k], sizeof buf[k], "(%g %g %g %g)", r.origin.x, r.origin.y, r.size.width, r.size.height);
    return buf[k];
}
static const char *states(NSMatrix *m) {
    static char buf[4][64];
    static int k;
    k = (k + 1) % 4;
    int n = 0;
    for (NSInteger r = 0; r < m.numberOfRows; r++) {
        for (NSInteger c = 0; c < m.numberOfColumns; c++) buf[k][n++] = [m cellAtRow:r column:c].state ? '1' : '0';
        if (r + 1 < m.numberOfRows) buf[k][n++] = '/';
    }
    buf[k][n] = 0;
    return buf[k];
}
static const char *tags(NSArray *cells) {
    static char buf[64];
    int n = 0;
    for (NSCell *c in cells) n += snprintf(buf + n, sizeof buf - n, "%s%ld", n ? "," : "", (long)c.tag);
    if (!n) snprintf(buf, sizeof buf, "none");
    return buf;
}
static void raises(const char *what, void (^b)(void)) {
    @try {
        b();
        printf("%s: no exception\n", what);
    } @catch (NSException *e) {
        printf("%s: %s\n", what, e.name.UTF8String);
    }
}

@interface Target : NSObject
@property NSInteger hits;
@property (copy) NSString *last;
@end
@implementation Target
- (void)matrixAction:(id)sender { self.hits++; self.last = @"matrix"; }
- (void)cellAction:(id)sender { self.hits++; self.last = @"cell"; }
@end

static void model(void) {
    /* Defaults. */
    NSMatrix *e = [[NSMatrix alloc] initWithFrame:NSMakeRect(0, 0, 50, 50)];
    printf("plain: mode %lu, cell class %s, %ldx%ld, empty selection %d, autosizes %d, by rect %d, flipped %d, selected %ld %ld\n",
           (unsigned long)e.mode, class_getName(e.cellClass), (long)e.numberOfRows, (long)e.numberOfColumns, e.allowsEmptySelection,
           e.autosizesCells, e.isSelectionByRect, e.isFlipped, (long)e.selectedRow, (long)e.selectedColumn);
    [e addRow];
    printf("addRow on an empty matrix: %ldx%ld, a %s whose control view is the matrix %d\n", (long)e.numberOfRows,
           (long)e.numberOfColumns, class_getName([e cellAtRow:0 column:0].class), [e cellAtRow:0 column:0].controlView == e);

    /* From a prototype. */
    NSButtonCell *proto = [[NSButtonCell alloc] init];
    [proto setButtonType:NSButtonTypeRadio];
    proto.title = @"Option";
    NSMatrix *m = [[NSMatrix alloc] initWithFrame:NSMakeRect(0, 0, 200, 100) mode:NSRadioModeMatrix prototype:proto
                                     numberOfRows:3 numberOfColumns:2];
    NSCell *c00 = [m cellAtRow:0 column:0];
    printf("prototype: %ldx%ld, copies %d %d, %s titled %s, out of range nil %d\n", (long)m.numberOfRows, (long)m.numberOfColumns,
           c00 != proto, c00 != [m cellAtRow:0 column:1], class_getName(c00.class), c00.title.UTF8String,
           [m cellAtRow:3 column:0] == nil);
    m.cellSize = NSMakeSize(60, 20);
    m.intercellSpacing = NSMakeSize(4, 2);
    printf("frames: %s %s\n", R([m cellFrameAtRow:0 column:0]), R([m cellFrameAtRow:2 column:1]));
    NSInteger r = -9, c = -9;
    BOOL in = [m getRow:&r column:&c forPoint:NSMakePoint(70, 25)];
    printf("point (70 25): %d row %ld column %ld; ", in, (long)r, (long)c);
    in = [m getRow:&r column:&c forPoint:NSMakePoint(62, 5)];
    printf("in the spacing (62 5): %d; outside (500 5): %d\n", in, [m getRow:&r column:&c forPoint:NSMakePoint(500, 5)]);
    [m sizeToCells];
    printf("sizeToCells: %s\n", R(m.frame));
    m.autosizesCells = YES;
    [m setFrameSize:NSMakeSize(128, 68)];
    printf("autosized to (128 68): cell size %g %g; ", m.cellSize.width, m.cellSize.height);
    m.autosizesCells = NO;
    [m setFrameSize:NSMakeSize(500, 500)];
    printf("turned off, kept: %g %g\n", m.cellSize.width, m.cellSize.height);

    /* Radio selection. */
    for (NSInteger i = 0; i < 6; i++) [m.cells[i] setTag:10 + i];
    [m selectCellAtRow:1 column:1];
    printf("selected (1 1): states %s, selectedCell tag %ld, row %ld column %ld\n", states(m), (long)m.selectedCell.tag,
           (long)m.selectedRow, (long)m.selectedColumn);
    [m selectCellAtRow:2 column:0];
    printf("then (2 0): %s; ", states(m));
    m.allowsEmptySelection = NO;
    [m deselectAllCells];
    [m selectCellAtRow:-1 column:-1];
    printf("no empty selection, deselect and -1: %s; ", states(m));
    m.allowsEmptySelection = YES;
    [m deselectAllCells];
    printf("allowed: %s, selected row %ld\n", states(m), (long)m.selectedRow);
    printf("selectCellWithTag: 13 %d (%s), 99 %d; cellWithTag: 14 at ", [m selectCellWithTag:13], states(m), [m selectCellWithTag:99]);
    [m getRow:&r column:&c ofCell:[m cellWithTag:14]];
    printf("%ld %ld; a cell not in it %d\n", (long)r, (long)c, [m getRow:&r column:&c ofCell:proto]);
    [m setState:NSControlStateValueOn atRow:0 column:0];
    printf("setState on (0 0) in radio mode: %s, selected tag %ld\n", states(m), (long)m.selectedCell.tag);

    /* Rows and columns. */
    [m selectCellWithTag:14];
    [m insertRow:0];
    printf("insertRow:0: %ldx%ld, selected row %ld (tag %ld), new cell tag %ld\n", (long)m.numberOfRows, (long)m.numberOfColumns,
           (long)m.selectedRow, (long)m.selectedCell.tag, (long)[m cellAtRow:0 column:0].tag);
    [m removeRow:0];
    [m removeColumn:0];
    printf("removeRow:0, removeColumn:0: %ldx%ld, tags %s, selected row %ld column %ld\n", (long)m.numberOfRows,
           (long)m.numberOfColumns, tags(m.cells), (long)m.selectedRow, (long)m.selectedColumn);
    NSMatrix *w = [[NSMatrix alloc] initWithFrame:NSZeroRect mode:NSRadioModeMatrix cellClass:NSActionCell.class numberOfRows:1
                                  numberOfColumns:3];
    [w selectCellAtRow:0 column:2];
    [w removeColumn:1];
    printf("removeColumn:1 before the selected column 2: selected column %ld; ", (long)w.selectedColumn);
    [w selectCellAtRow:0 column:1];
    [w removeColumn:1];
    printf("removing the selected column: %ld\n", (long)w.selectedColumn);
    [m addColumn];
    [m renewRows:2 columns:3];
    printf("addColumn, renewRows:2 columns:3: %ldx%ld, tags kept %ld %ld\n", (long)m.numberOfRows, (long)m.numberOfColumns,
           (long)[m cellAtRow:0 column:0].tag, (long)[m cellAtRow:1 column:0].tag);
    NSCell *x = [[NSCell alloc] initTextCell:@"x"];
    [m putCell:x atRow:1 column:2];
    printf("putCell: %d, its control view %d\n", [m cellAtRow:1 column:2] == x, x.controlView == m);
    [m addRowWithCells:@[ [NSCell new], [NSCell new], [NSCell new] ]];
    printf("addRowWithCells: %ldx%ld\n", (long)m.numberOfRows, (long)m.numberOfColumns);
    raises("selectCellAtRow:9", ^{ [m selectCellAtRow:9 column:0]; });
    raises("removeRow:9", ^{ [m removeRow:9]; });
    raises("insertColumn:-1", ^{ [m insertColumn:-1]; });
    raises("addRowWithCells: of 2", ^{ [m addRowWithCells:@[ [NSCell new], [NSCell new] ]]; });
    raises("addRowWithCells: with a string", ^{ [m addRowWithCells:@[ [NSCell new], @"no", [NSCell new] ]]; });
    raises("putCell: a string", ^{ [m putCell:(NSCell *)@"no" atRow:0 column:0]; });
    raises("setMode:7", ^{ m.mode = 7; });
    raises("setCellClass: NSString", ^{ m.cellClass = NSString.class; });
    raises("setPrototype: a string", ^{ m.prototype = (NSCell *)@"no"; });
    printf("after the refusals: %ldx%ld\n", (long)m.numberOfRows, (long)m.numberOfColumns);

    /* A class's cells, list mode, values, actions. */
    NSMatrix *l = [[NSMatrix alloc] initWithFrame:NSZeroRect mode:NSListModeMatrix cellClass:NSActionCell.class numberOfRows:2
                                  numberOfColumns:2];
    printf("cellClass: %s, list mode %lu\n", class_getName([l cellAtRow:1 column:1].class), (unsigned long)l.mode);
    for (NSInteger i = 0; i < 4; i++) {
        [l.cells[i] setTag:i];
        [l.cells[i] setStringValue:[NSString stringWithFormat:@"v%ld", (long)i]];
    }
    [l selectAll:nil];
    printf("selectAll: %s, selected cells %s; ", states(l), tags(l.selectedCells));
    [l deselectAllCells];
    [l selectCellAtRow:1 column:0];
    printf("then (1 0): %s, selected %s, stringValue %s, integer %ld\n", states(l), tags(l.selectedCells),
           l.stringValue.UTF8String, (long)[l.selectedCell tag]);
    l.stringValue = @"changed";
    printf("setStringValue: the selected cell's %s\n", [l cellAtRow:1 column:0].stringValue.UTF8String);
    [m selectAll:nil];
    printf("selectAll in radio mode does nothing: %s\n", states(m));
    Target *t = [Target new];
    l.target = t;
    l.action = @selector(matrixAction:);
    [l sendAction];
    printf("sendAction: %s; ", t.last.UTF8String);
    [l.selectedCell setTarget:t];
    [l.selectedCell setAction:@selector(cellAction:)];
    [l sendAction];
    printf("with the cell's action: %s; ", t.last.UTF8String);
    l.doubleAction = @selector(matrixAction:);
    [l sendDoubleAction];
    printf("sendDoubleAction: %s (%ld)\n", t.last.UTF8String, (long)t.hits);
}

@interface Dark : NSView
@end
@implementation Dark
- (void)mouseDown:(NSEvent *)e {
    self.window.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
}
@end

@interface App : NSObject <NSApplicationDelegate>
@property (strong) NSWindow *window;
@property (strong) NSMatrix *radio, *list, *checks;
@end
@implementation App
- (NSMatrix *)matrix:(NSRect)f mode:(NSMatrixMode)mode proto:(NSCell *)p rows:(NSInteger)r cols:(NSInteger)c size:(NSSize)z
             spacing:(NSSize)s {
    NSMatrix *m = [[NSMatrix alloc] initWithFrame:f mode:mode prototype:p numberOfRows:r numberOfColumns:c];
    m.cellSize = z;
    m.intercellSpacing = s;
    m.target = self;
    for (NSInteger i = 0; i < r * c; i++) [m.cells[i] setTag:i];
    [self.window.contentView addSubview:m];
    return m;
}
- (void)applicationDidFinishLaunching:(NSNotification *)n {
    self.window = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 300, 200) styleMask:NSWindowStyleMaskTitled
                                                backing:NSBackingStoreBuffered defer:NO];
    NSButtonCell *radio = [NSButtonCell new];
    [radio setButtonType:NSButtonTypeRadio];
    radio.title = @"";
    self.radio = [self matrix:NSMakeRect(20, 80, 100, 95) mode:NSRadioModeMatrix proto:radio rows:4 cols:1
                         size:NSMakeSize(100, 20) spacing:NSMakeSize(0, 5)];
    self.radio.action = @selector(radioChanged:);
    self.radio.doubleAction = @selector(radioDouble:);
    self.radio.allowsEmptySelection = NO;
    [self.radio selectCellAtRow:0 column:0];
    [[self.radio cellAtRow:3 column:0] setEnabled:NO];
    NSActionCell *plain = [NSActionCell new];
    plain.title = @"";
    self.list = [self matrix:NSMakeRect(150, 110, 105, 45) mode:NSListModeMatrix proto:plain rows:2 cols:2
                        size:NSMakeSize(50, 20) spacing:NSMakeSize(5, 5)];
    self.list.action = @selector(listChanged:);
    self.list.doubleAction = @selector(listDouble:);
    NSButtonCell *check = [NSButtonCell new];
    [check setButtonType:NSButtonTypeSwitch];
    check.title = @"";
    self.checks = [self matrix:NSMakeRect(150, 40, 105, 20) mode:NSHighlightModeMatrix proto:check rows:1 cols:2
                          size:NSMakeSize(50, 20) spacing:NSMakeSize(5, 0)];
    self.checks.action = @selector(checksChanged:);
    /* The second is a plain cell: highlight mode turns it on and off. */
    NSActionCell *on_off = [NSActionCell new];
    on_off.title = @"";
    on_off.tag = 1;
    [self.checks putCell:on_off atRow:0 column:1];
    [self.window.contentView addSubview:[[Dark alloc] initWithFrame:NSMakeRect(20, 10, 40, 20)]];
    [self.window makeKeyAndOrderFront:nil];
    [self.window makeFirstResponder:self.radio];
}
- (void)radioChanged:(NSMatrix *)m { printf("radio: row %ld, states %s\n", (long)m.selectedRow, states(m)); }
- (void)radioDouble:(NSMatrix *)m { printf("radio: double click on row %ld\n", (long)m.selectedRow); }
- (void)listChanged:(NSMatrix *)m { printf("list: selected %s, key row %ld column %ld\n", tags(m.selectedCells), (long)m.selectedRow, (long)m.selectedColumn); }
- (void)listDouble:(NSMatrix *)m {
    printf("list: double click on %ld\n", (long)m.selectedCell.tag);
    /* The script then clicks this disabled cell: nothing changes. */
    [[m cellAtRow:0 column:0] setEnabled:NO];
}
- (void)checksChanged:(NSMatrix *)m { printf("checks: %s, clicked %ld\n", states(m), (long)m.selectedCell.tag); }
- (void)applicationWillTerminate:(NSNotification *)n {
    printf("end: radio %s, list %s, checks %s\n", states(self.radio), states(self.list), states(self.checks));
}
@end

static App *APP;
int main(int argc, const char *argv[]) {
    @autoreleasepool {
        model();
        fflush(stdout);
        APP = [App new];
        [NSApplication sharedApplication].delegate = APP;
    }
    return NSApplicationMain(argc, argv);
}
