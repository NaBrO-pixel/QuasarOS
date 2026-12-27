/* AppKit A7b: NSTableView (view-based), NSTableColumn, NSTableHeaderView,
 * NSTableRowView, NSTableCellView and NSOutlineView (docs/FRAMEWORKS.md
 * §7f). The first part checks a 10,000-row table and an outline directly;
 * the second is driven by tables.script (clicks, Shift and Command
 * clicks, keys, double click, header sorting, scrolling, disclosure).
 * The snapshots (light, then dark) have no text. */
#include <AppKit/AppKit.h>
#include <stdio.h>

static const char *R(NSRect r) {
    static char buf[4][96];
    static int k;
    k = (k + 1) % 4;
    snprintf(buf[k], sizeof buf[k], "(%.0f %.0f %.0f %.0f)", r.origin.x, r.origin.y, r.size.width, r.size.height);
    return buf[k];
}
static const char *IDX(NSIndexSet *s) {
    static char buf[256];
    int n = 0;
    buf[0] = 0;
    for (NSUInteger i = s.firstIndex; i != NSNotFound && n < 200; i = [s indexGreaterThanIndex:i])
        n += snprintf(buf + n, sizeof buf - n, n ? " %lu" : "%lu", (unsigned long)i);
    return n ? buf : "none";
}

static int SWATCHES;   /* cell views made */
@interface Swatch : NSView
@property NSInteger row, column;
@end
@implementation Swatch
- (void)drawRect:(NSRect)dirty {
    CGFloat t = (self.row % 5) / 5.0;
    [[NSColor colorWithCalibratedRed:0.2 + 0.6 * t green:0.25 + 0.2 * self.column blue:0.8 - 0.5 * t alpha:1] setFill];
    NSRectFill(NSInsetRect(self.bounds, 2, 3));
}
@end

/* A data source and delegate for n rows, with optional variable heights. */
@interface Rows : NSObject <NSTableViewDataSource, NSTableViewDelegate>
@property NSInteger count;
@property BOOL tall;
@property int viewRequests, selectionChanges, sortChanges;
@property (strong) NSMutableArray *order;   /* sorted by column "n" */
@end
@implementation Rows
- (NSInteger)numberOfRowsInTableView:(NSTableView *)t { return self.count; }
- (NSView *)tableView:(NSTableView *)t viewForTableColumn:(NSTableColumn *)c row:(NSInteger)row {
    self.viewRequests++;
    Swatch *s = [t makeViewWithIdentifier:c.identifier owner:self];
    if (!s) {
        s = [[Swatch alloc] initWithFrame:NSMakeRect(0, 0, 10, 10)];
        s.identifier = c.identifier;
        SWATCHES++;
    }
    s.row = self.order ? [self.order[row] integerValue] : row;
    s.column = [t.tableColumns indexOfObject:c];
    [s setNeedsDisplay:YES];
    return s;
}
- (CGFloat)tableView:(NSTableView *)t heightOfRow:(NSInteger)row { return row % 2 ? 40 : 20; }
- (BOOL)respondsToSelector:(SEL)s {
    if (s == @selector(tableView:heightOfRow:)) return self.tall;
    return [super respondsToSelector:s];
}
- (BOOL)tableView:(NSTableView *)t shouldSelectRow:(NSInteger)row { return row != 3; }
- (void)tableViewSelectionDidChange:(NSNotification *)n {
    self.selectionChanges++;
    NSTableView *t = n.object;
    if (t.window) printf("selection: %s (clicked row %ld)\n", IDX(t.selectedRowIndexes), (long)t.clickedRow);
}
- (void)tableView:(NSTableView *)t sortDescriptorsDidChange:(NSArray *)old {
    self.sortChanges++;
    NSSortDescriptor *d = t.sortDescriptors.firstObject;
    printf("sort: %s %s (was %lu descriptors)\n", d.key.UTF8String, d.ascending ? "ascending" : "descending", (unsigned long)old.count);
    NSMutableArray *o = [NSMutableArray array];
    for (NSInteger i = 0; i < self.count; i++) [o addObject:@(d.ascending ? i : self.count - 1 - i)];
    self.order = o;
    [t reloadData];
}
- (void)doubleClicked:(NSTableView *)t {
    printf("double action: row %ld, column %ld\n", (long)t.clickedRow, (long)t.clickedColumn);
    static int times;
    if (++times == 2) t.window.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
}
@end

/* The plain data source: values, no views (cell views with labels). */
@interface Values : NSObject <NSTableViewDataSource>
@end
@implementation Values
- (NSInteger)numberOfRowsInTableView:(NSTableView *)t { return 3; }
- (id)tableView:(NSTableView *)t objectValueForTableColumn:(NSTableColumn *)c row:(NSInteger)row {
    return [NSString stringWithFormat:@"%@-%ld", c.identifier, (long)row];
}
@end

/* The outline's tree. */
@interface Node : NSObject
@property (copy) NSString *name;
@property (strong) NSArray *children;
@property NSInteger tint;
@end
@implementation Node
+ (Node *)node:(NSString *)name tint:(NSInteger)tint children:(NSArray *)c {
    Node *n = [Node new];
    n.name = name;
    n.tint = tint;
    n.children = c;
    return n;
}
@end
@interface Tree : NSObject <NSOutlineViewDataSource, NSOutlineViewDelegate>
@property (strong) NSArray *roots;
@property int expanded, collapsed;
@property BOOL refuseC;
@end
@implementation Tree
- (NSInteger)outlineView:(NSOutlineView *)o numberOfChildrenOfItem:(Node *)item { return (item ? item.children : self.roots).count; }
- (id)outlineView:(NSOutlineView *)o child:(NSInteger)i ofItem:(Node *)item { return (item ? item.children : self.roots)[i]; }
- (BOOL)outlineView:(NSOutlineView *)o isItemExpandable:(Node *)item { return item.children.count > 0; }
- (NSView *)outlineView:(NSOutlineView *)o viewForTableColumn:(NSTableColumn *)c item:(Node *)item {
    Swatch *s = [o makeViewWithIdentifier:@"node" owner:self];
    if (!s) {
        s = [[Swatch alloc] initWithFrame:NSMakeRect(0, 0, 10, 10)];
        s.identifier = @"node";
    }
    s.row = item.tint;
    s.column = 1;
    [s setNeedsDisplay:YES];
    return s;
}
- (BOOL)outlineView:(NSOutlineView *)o shouldExpandItem:(Node *)item { return !(self.refuseC && [item.name isEqualToString:@"C"]); }
- (void)outlineViewItemDidExpand:(NSNotification *)n {
    self.expanded++;
    Node *item = n.userInfo[@"NSObject"];
    NSOutlineView *o = n.object;
    if (o.window) printf("expanded %s: %ld rows\n", item.name.UTF8String, (long)o.numberOfRows);
}
- (void)outlineViewItemDidCollapse:(NSNotification *)n {
    self.collapsed++;
    Node *item = n.userInfo[@"NSObject"];
    NSOutlineView *o = n.object;
    if (o.window) printf("collapsed %s: %ld rows\n", item.name.UTF8String, (long)o.numberOfRows);
}
- (void)outlineViewSelectionDidChange:(NSNotification *)n {
    NSOutlineView *o = n.object;
    Node *item = [o itemAtRow:o.selectedRow];
    if (o.window) printf("outline selection: row %ld (%s)\n", (long)o.selectedRow, item ? item.name.UTF8String : "none");
}
@end

static NSTableColumn *column(NSString *ident, CGFloat w) {
    NSTableColumn *c = [[NSTableColumn alloc] initWithIdentifier:ident];
    c.width = w;
    return c;
}
static Tree *tree(void) {
    Tree *t = [Tree new];
    t.roots = @[
        [Node node:@"A" tint:0 children:@[ [Node node:@"A1" tint:1 children:@[]],
                                           [Node node:@"A2" tint:2 children:@[ [Node node:@"A2a" tint:3 children:@[]] ]] ]],
        [Node node:@"B" tint:4 children:@[]],
        [Node node:@"C" tint:1 children:@[ [Node node:@"C1" tint:2 children:@[]] ]]
    ];
    return t;
}

static void model(void) {
    NSScrollView *s = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, 0, 300, 200)];
    s.hasVerticalScroller = YES;
    NSTableView *t = [[NSTableView alloc] initWithFrame:NSMakeRect(0, 0, 100, 100)];
    [t addTableColumn:column(@"a", 60)];
    [t addTableColumn:column(@"b", 60)];
    [t addTableColumn:column(@"c", 80)];
    Rows *rows = [Rows new];
    rows.count = 10000;
    t.dataSource = rows;
    t.delegate = rows;
    s.documentView = t;
    printf("table: %ld rows, %ld columns, row height %.0f, spacing %.0f x %.0f, flipped %d, header %s\n", (long)t.numberOfRows,
           (long)t.numberOfColumns, t.rowHeight, t.intercellSpacing.width, t.intercellSpacing.height, t.isFlipped,
           R(t.headerView.frame));
    printf("frame %s in a clip view %s, header shown above it %d\n", R(t.frame), R(s.contentView.frame),
           t.headerView.superview != nil && t.headerView.superview != s.contentView);
    printf("rectOfRow:5 %s, rectOfColumn:1 %s, frameOfCellAtColumn:2 row:1 %s\n", R([t rectOfRow:5]), R([t rectOfColumn:1]),
           R([t frameOfCellAtColumn:2 row:1]));
    printf("rowAtPoint (10, 130) %ld, columnAtPoint (70, 0) %ld, (500, 0) %ld, row past the end %ld\n",
           (long)[t rowAtPoint:NSMakePoint(10, 130)], (long)[t columnAtPoint:NSMakePoint(70, 0)],
           (long)[t columnAtPoint:NSMakePoint(500, 0)], (long)[t rowAtPoint:NSMakePoint(10, 300000)]);
    NSRange vr = [t rowsInRect:t.visibleRect];
    __block int available = 0;
    [t enumerateAvailableRowViewsUsingBlock:^(NSTableRowView *rv, NSInteger row) { available++; }];
    printf("visible rows %lu+%lu, row views %d, cell views asked %d, made %d\n", (unsigned long)vr.location, (unsigned long)vr.length,
           available, rows.viewRequests, SWATCHES);
    [t scrollRowToVisible:5000];
    vr = [t rowsInRect:t.visibleRect];
    available = 0;
    [t enumerateAvailableRowViewsUsingBlock:^(NSTableRowView *rv, NSInteger row) { available++; }];
    printf("row 5000 shown: visible rows %lu+%lu, row views %d, cell views made %d (reused), row 5000's view %s\n",
           (unsigned long)vr.location, (unsigned long)vr.length, available, SWATCHES,
           [t viewAtColumn:1 row:5000 makeIfNecessary:NO] ? "present" : "missing");
    printf("row 10's view without making it: %s\n", [t viewAtColumn:0 row:10 makeIfNecessary:NO] ? "present" : "nil");
    NSView *cell = [t viewAtColumn:2 row:4998 makeIfNecessary:NO];
    printf("rowForView %ld, columnForView %ld\n", (long)[t rowForView:cell], (long)[t columnForView:cell]);

    printf("selection: %s, selectedRow %ld\n", IDX(t.selectedRowIndexes), (long)t.selectedRow);
    NSMutableIndexSet *three = [NSMutableIndexSet indexSet];
    [three addIndex:2];
    [three addIndex:4];
    [three addIndex:7];
    [t selectRowIndexes:three byExtendingSelection:NO];
    printf("single selection given three rows: %s\n", IDX(t.selectedRowIndexes));
    t.allowsMultipleSelection = YES;
    [t selectRowIndexes:three byExtendingSelection:NO];
    [t selectRowIndexes:[NSIndexSet indexSetWithIndex:20000] byExtendingSelection:YES];
    printf("multiple: %s (a row past the end ignored), %ld selected, row 4 selected %d\n", IDX(t.selectedRowIndexes),
           (long)t.numberOfSelectedRows, [t isRowSelected:4]);
    [t deselectRow:4];
    [t selectAll:nil];
    printf("deselect 4, then select all: %ld selected; notifications %d\n", (long)t.numberOfSelectedRows, rows.selectionChanges);
    [t deselectAll:nil];
    [t deselectAll:nil];
    printf("deselect all twice: %ld selected, notifications %d (no change, no notification)\n", (long)t.numberOfSelectedRows,
           rows.selectionChanges);
    [t selectRowIndexes:[NSIndexSet indexSetWithIndex:9998] byExtendingSelection:NO];
    rows.count = 100;
    [t noteNumberOfRowsChanged];
    printf("rows cut to 100: %ld rows, selection %s, frame height %.0f\n", (long)t.numberOfRows, IDX(t.selectedRowIndexes), t.frame.size.height);
    @try {
        [t moveColumn:0 toColumn:5];
        printf("no exception\n");
    } @catch (NSException *e) {
        printf("moveColumn:toColumn: 5: %s\n", e.name.UTF8String);
    }
    [t moveColumn:0 toColumn:2];
    printf("columns after moving the first last: %s %s %s, column \"a\" at %ld\n", ((NSTableColumn *)t.tableColumns[0]).identifier.UTF8String,
           ((NSTableColumn *)t.tableColumns[1]).identifier.UTF8String, ((NSTableColumn *)t.tableColumns[2]).identifier.UTF8String, (long)[t columnWithIdentifier:@"a"]);
    NSTableColumn *b = [t tableColumnWithIdentifier:@"b"];
    b.minWidth = 30;
    b.width = 5;
    printf("width below the minimum: %.0f; hidden column b: ", b.width);
    b.hidden = YES;
    printf("rectOfColumn:0 %s, table width %.0f\n", R([t rectOfColumn:0]), t.frame.size.width);
    b.hidden = NO;

    /* Variable heights: 20 and 40 alternately. */
    rows.tall = YES;
    [t reloadData];
    printf("variable heights: rectOfRow:3 %s, rowAtPoint y 75 -> %ld, y 90 -> %ld, 100 rows tall %.0f\n", R([t rectOfRow:3]),
           (long)[t rowAtPoint:NSMakePoint(5, 75)], (long)[t rowAtPoint:NSMakePoint(5, 90)], t.frame.size.height);
    rows.tall = NO;

    /* Sorting by a prototype; setting the same descriptors again does not ask. */
    t.sortDescriptors = @[ [NSSortDescriptor sortDescriptorWithKey:@"n" ascending:NO] ];
    t.sortDescriptors = @[ [NSSortDescriptor sortDescriptorWithKey:@"n" ascending:NO] ];
    printf("sort changes %d\n", rows.sortChanges);

    /* Without a view method: cell views with labels for the values. */
    NSTableView *v = [[NSTableView alloc] initWithFrame:NSMakeRect(0, 0, 200, 100)];
    [v addTableColumn:column(@"x", 90)];
    Values *values = [Values new];
    v.dataSource = values;
    NSTableCellView *cv = [v viewAtColumn:0 row:2 makeIfNecessary:YES];
    printf("value cell: %s, object value %s, label \"%s\"\n", [cv isKindOfClass:[NSTableCellView class]] ? "NSTableCellView" : "other",
           [cv.objectValue UTF8String], cv.textField.stringValue.UTF8String);

    /* The outline. */
    NSOutlineView *o = [[NSOutlineView alloc] initWithFrame:NSMakeRect(0, 0, 200, 300)];
    NSTableColumn *oc = column(@"name", 150);
    [o addTableColumn:oc];
    Tree *tr = tree();
    o.dataSource = tr;
    o.delegate = tr;
    printf("outline: %ld rows, outline column is the first %d, indentation %.0f\n", (long)o.numberOfRows, o.outlineTableColumn == oc,
           o.indentationPerLevel);
    Node *A = tr.roots[0], *A2 = A.children[1], *C = tr.roots[2];
    [o expandItem:A];
    printf("A expanded: %ld rows, A2 at row %ld level %ld, parent of A2 is A %d, A expanded %d, B expandable %d\n", (long)o.numberOfRows,
           (long)[o rowForItem:A2], (long)[o levelForRow:[o rowForItem:A2]], [o parentForItem:A2] == A, [o isItemExpanded:A],
           [o isExpandable:tr.roots[1]]);
    [o selectRowIndexes:[NSIndexSet indexSetWithIndex:[o rowForItem:tr.roots[1]]] byExtendingSelection:NO];
    [o expandItem:nil expandChildren:YES];
    printf("all expanded: %ld rows, A2a level %ld, B still selected at row %ld\n", (long)o.numberOfRows,
           (long)[o levelForItem:A2.children[0]], (long)o.selectedRow);
    NSRect f2 = [o frameOfCellAtColumn:0 row:[o rowForItem:A2.children[0]]];
    printf("A2a's cell indented: %s\n", R(f2));
    [o collapseItem:A collapseChildren:YES];
    printf("A collapsed with children: %ld rows, A2 expanded %d; expand/collapse notes %d/%d\n", (long)o.numberOfRows, [o isItemExpanded:A2],
           tr.expanded, tr.collapsed);
    [o collapseItem:C];
    tr.refuseC = YES;
    [o expandItem:C];
    printf("C refused by the delegate: expanded %d, rows %ld, row of an absent item %ld\n", [o isItemExpanded:C], (long)o.numberOfRows,
           (long)[o rowForItem:A2]);
}

/* ---- the scripted window ---- */

@interface App : NSObject <NSApplicationDelegate>
@property (strong) NSWindow *window;
@property (strong) Rows *rows;
@property (strong) Tree *tree;
@property (strong) NSTableView *table;
@end
@implementation App
- (void)applicationDidFinishLaunching:(NSNotification *)n {
    self.window = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 420, 260) styleMask:NSWindowStyleMaskTitled
                                                backing:NSBackingStoreBuffered defer:NO];
    NSScrollView *s = [[NSScrollView alloc] initWithFrame:NSMakeRect(10, 10, 250, 240)];
    s.hasVerticalScroller = YES;
    s.borderType = NSLineBorder;
    NSTableView *t = [[NSTableView alloc] initWithFrame:NSMakeRect(0, 0, 100, 100)];
    [t addTableColumn:column(@"a", 60)];
    NSTableColumn *b = column(@"b", 60);
    b.sortDescriptorPrototype = [NSSortDescriptor sortDescriptorWithKey:@"n" ascending:YES];
    [t addTableColumn:b];
    [t addTableColumn:column(@"c", 80)];
    t.allowsMultipleSelection = YES;
    t.usesAlternatingRowBackgroundColors = YES;
    t.gridStyleMask = NSTableViewSolidVerticalGridLineMask;
    self.rows = [Rows new];
    self.rows.count = 10000;
    t.dataSource = self.rows;
    t.delegate = self.rows;
    t.target = self.rows;
    t.doubleAction = @selector(doubleClicked:);
    s.documentView = t;
    self.table = t;
    [self.window.contentView addSubview:s];

    NSScrollView *os = [[NSScrollView alloc] initWithFrame:NSMakeRect(270, 10, 140, 240)];
    os.borderType = NSLineBorder;
    NSOutlineView *o = [[NSOutlineView alloc] initWithFrame:NSMakeRect(0, 0, 100, 100)];
    o.headerView = nil;
    [o addTableColumn:column(@"name", 120)];
    self.tree = tree();
    o.dataSource = self.tree;
    o.delegate = self.tree;
    os.documentView = o;
    [self.window.contentView addSubview:os];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(scrolled:)
                                                 name:NSViewBoundsDidChangeNotification object:s.contentView];
    [self.window makeKeyAndOrderFront:nil];
    printf("window: table clip %s, header clip height %.0f, outline rows %ld\n", R(s.contentView.frame),
           t.headerView.superview.frame.size.height, (long)o.numberOfRows);
}
- (void)scrolled:(NSNotification *)n { [self report]; }
- (void)report {
    NSRange vr = [self.table rowsInRect:self.table.visibleRect];
    __block int available = 0;
    [self.table enumerateAvailableRowViewsUsingBlock:^(NSTableRowView *rv, NSInteger row) { available++; }];
    printf("visible rows %lu+%lu, row views %d, cell views made %d\n", (unsigned long)vr.location, (unsigned long)vr.length, available, SWATCHES);
}
@end

static App *APP;

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        model();
        SWATCHES = 0;
        fflush(stdout);
        APP = [App new];
        [NSApplication sharedApplication].delegate = APP;
    }
    return NSApplicationMain(argc, argv);
}
