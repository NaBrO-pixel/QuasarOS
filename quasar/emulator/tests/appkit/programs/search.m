/* AppKit A12c: NSSearchField and NSSearchFieldCell (docs/FRAMEWORKS.md
 * §7e). The first part checks the cell and field against AppKit's
 * documented behaviour (the buttons, their rectangles, the recent
 * searches and their autosave, copies, the predicate binding and its
 * refusals); the second is driven by search.script: an incremental field
 * (its search sent once typing pauses), one that sends each change and one
 * that sends only the whole string, the search and cancel buttons, the
 * delegate and the predicate binding. The fields are emptied before the
 * snapshots (light, then dark), so these need no fonts. Run with HOME set
 * to an empty directory (the user defaults). */
#include <AppKit/AppKit.h>
#include <objc/runtime.h>
#include <stdio.h>

static const char *s(NSString *x) { return x ? x.UTF8String : "(nil)"; }
static const char *R(NSRect r) {
    static char buf[8][48];
    static int k;
    k = (k + 1) % 8;
    snprintf(buf[k], sizeof buf[k], "(%g %g %g %g)", r.origin.x, r.origin.y, r.size.width, r.size.height);
    return buf[k];
}
static const char *list(NSArray *a) { return a.count ? [a componentsJoinedByString:@","].UTF8String : "(none)"; }
static void raises_why(const char *what, void (^b)(void)) {
    @try {
        b();
        printf("%s: no exception\n", what);
    } @catch (NSException *e) {
        printf("%s: %s (%s)\n", what, e.name.UTF8String, e.reason.UTF8String);
    }
}
static void raises(const char *what, void (^b)(void)) {
    @try {
        b();
        printf("%s: no exception\n", what);
    } @catch (NSException *e) {
        printf("%s: %s\n", what, e.name.UTF8String);
    }
}

@interface Model : NSObject
@property (strong) NSPredicate *filter;
@end
@implementation Model
@end

static void model(void) {
    NSSearchField *f = [[NSSearchField alloc] initWithFrame:NSMakeRect(0, 0, 200, 22)];
    NSSearchFieldCell *c = f.cell;
    printf("cell %s (a text field cell %d), editable %d, bezeled %d, maximumRecents %ld, whole %d, immediately %d, recents %lu\n",
           class_getName(c.class), [c isKindOfClass:NSTextFieldCell.class], f.editable, f.bezeled, (long)f.maximumRecents,
           f.sendsWholeSearchString, f.sendsSearchStringImmediately, (unsigned long)f.recentSearches.count);
    printf("search button %s %s target the cell %d; cancel button %s target the cell %d\n", class_getName(c.searchButtonCell.class),
           sel_getName(c.searchButtonCell.action), c.searchButtonCell.target == c,
           sel_getName(c.cancelButtonCell.action), c.cancelButtonCell.target == c);
    NSRect b = f.bounds;
    printf("rects: search %s cancel %s text %s; the field's %s %s %s\n", R([c searchButtonRectForBounds:b]),
           R([c cancelButtonRectForBounds:b]), R([c searchTextRectForBounds:b]), R(f.searchButtonBounds), R(f.cancelButtonBounds),
           R(f.searchTextBounds));

    /* The room for the buttons: 20 points each side of a text field cell's size. */
    NSTextFieldCell *t = [[NSTextFieldCell alloc] initTextCell:@"Search me"];
    t.bezeled = YES;
    t.font = c.font;
    c.stringValue = @"Search me";
    printf("cell size: %.0f wider than a text field cell's, as high %d\n", c.cellSize.width - t.cellSize.width,
           c.cellSize.height == t.cellSize.height);
    c.stringValue = @"";

    /* Recent searches. */
    f.recentSearches = @[ @"a", @"b", @"a", @"c" ];
    printf("recents: %s; ", list(f.recentSearches));
    f.maximumRecents = 2;
    printf("at most 2: %s (the cell's %s); ", list(f.recentSearches), list(c.recentSearches));
    f.maximumRecents = -3;
    printf("-3: %ld, %lu left\n", (long)f.maximumRecents, (unsigned long)f.recentSearches.count);
    raises("a recent search that is not a string", ^{ f.recentSearches = @[ @"x", @1 ]; });
    f.maximumRecents = 10;
    f.recentSearches = @[ @"one", @"two" ];
    f.recentsAutosaveName = @"Q";
    f.recentSearches = @[ @"one", @"two", @"three" ];
    NSArray *saved = [NSUserDefaults.standardUserDefaults arrayForKey:@"QuasarSearchFieldRecents Q"];
    NSSearchField *g = [[NSSearchField alloc] initWithFrame:NSMakeRect(0, 0, 100, 22)];
    g.recentsAutosaveName = @"Q";
    printf("autosaved: %s; another field named Q reads %s; name %s\n", list(saved), list(g.recentSearches), s(g.recentsAutosaveName));
    NSSearchFieldCell *k = [c copy];
    printf("a copy: its buttons aim at it %d %d (not at the original %d), recents %s\n", k.searchButtonCell.target == k,
           k.cancelButtonCell.target == k, k.searchButtonCell.target == c, list(k.recentSearches));
    NSButtonCell *mine = [[NSButtonCell alloc] init];
    c.cancelButtonCell = mine;
    printf("own cancel button %d; ", c.cancelButtonCell == mine);
    [c resetCancelButtonCell];
    printf("reset: %s aimed at the cell %d\n", sel_getName(c.cancelButtonCell.action), c.cancelButtonCell.target == c);
    raises("a search button that is not a button cell", ^{ c.searchButtonCell = (NSButtonCell *)[[NSTextFieldCell alloc] init]; });

    /* The predicate binding. */
    Model *m = [Model new];
    printf("exposes predicate %d, value class %s\n", [f.exposedBindings containsObject:NSPredicateBinding],
           class_getName([f valueClassForBinding:NSPredicateBinding]));
    raises_why("predicate without a format", ^{ [f bind:NSPredicateBinding toObject:m withKeyPath:@"filter" options:nil]; });
    raises_why("predicate with a format that is not a string", ^{
        [f bind:NSPredicateBinding toObject:m withKeyPath:@"filter" options:@{NSPredicateFormatBindingOption : @42}];
    });
    printf("not bound after them: %d\n", [f infoForBinding:NSPredicateBinding] == nil);
    raises("predicate with a bad format", ^{
        [f bind:NSPredicateBinding toObject:m withKeyPath:@"filter" options:@{NSPredicateFormatBindingOption : @"name CONTAINS"}];
    });
    [f bind:NSPredicateBinding toObject:m withKeyPath:@"filter"
        options:@{NSPredicateFormatBindingOption : @"name CONTAINS[c] $value", NSDisplayNameBindingOption : @"Name"}];
    NSDictionary *info = [f infoForBinding:NSPredicateBinding];
    printf("bound: %s, options %lu, model untouched %d\n", s(info[NSObservedKeyPathKey]), (unsigned long)[info[NSOptionsKey] count],
           m.filter == nil);
    [f unbind:NSPredicateBinding];
    printf("unbound: %d\n", [f infoForBinding:NSPredicateBinding] == nil);
}

/* A click switches the window to the dark appearance. */
@interface Dark : NSView
@end
@implementation Dark
- (void)mouseDown:(NSEvent *)e {
    self.window.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
    [self.window.contentView setNeedsDisplay:YES];
}
@end

@interface App : NSObject <NSApplicationDelegate, NSSearchFieldDelegate>
@property (strong) NSWindow *window;
@property (strong) Model *model;
@property (strong) NSArray *fields;
@end
@implementation App
- (void)applicationDidFinishLaunching:(NSNotification *)n {
    self.window = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 300, 200) styleMask:NSWindowStyleMaskTitled
                                                backing:NSBackingStoreBuffered defer:NO];
    self.model = [Model new];
    NSMutableArray *a = [NSMutableArray array];
    for (int i = 0; i < 3; i++) {
        NSSearchField *f = [[NSSearchField alloc] initWithFrame:NSMakeRect(20, 150 - 40 * i, 200, 22)];
        f.tag = i + 1;
        f.target = self;
        f.action = @selector(searched:);
        f.delegate = self;
        [self.window.contentView addSubview:f];
        [a addObject:f];
    }
    self.fields = a;
    [self.window.contentView addSubview:[[Dark alloc] initWithFrame:NSMakeRect(20, 10, 40, 20)]];
    [a[1] setSendsSearchStringImmediately:YES];
    [a[2] setSendsWholeSearchString:YES];
    [a[0] bind:NSPredicateBinding toObject:self.model withKeyPath:@"filter"
        options:@{NSPredicateFormatBindingOption : @"name CONTAINS[c] $value"}];
    [self.window makeKeyAndOrderFront:nil];
}
- (void)searched:(NSSearchField *)f {
    printf("action %ld: \"%s\"", (long)f.tag, s(f.stringValue));
    if (f.tag == 1) printf(", filter %s", self.model.filter ? s(self.model.filter.predicateFormat) : "nil");
    printf("\n");
}
- (void)searchFieldDidStartSearching:(NSSearchField *)f { printf("%ld started searching\n", (long)f.tag); }
- (void)searchFieldDidEndSearching:(NSSearchField *)f { printf("%ld ended searching\n", (long)f.tag); }
- (void)applicationWillTerminate:(NSNotification *)n {
    for (NSSearchField *f in self.fields) printf("field %ld: \"%s\", recents %s\n", (long)f.tag, s(f.stringValue), list(f.recentSearches));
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
