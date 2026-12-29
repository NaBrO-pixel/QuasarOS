/* AppKit A12d: NSTokenField and NSTokenFieldCell (docs/FRAMEWORKS.md
 * §7e). The first part checks the field's value (arrays, strings and
 * nil), the tokenizing characters, the delegate's represented objects,
 * display strings and styles, copies and the refusals; the second is
 * driven by tokens.script: typing tokenized at commas, on Return and when
 * Tab ends the editing, the delegate refusing and filtering tokens,
 * Delete removing the last token, a paste holding two commas. The
 * fields with text are emptied before the snapshots (light, then dark):
 * what remains are tokens whose display strings are empty, in four
 * styles, so they need no fonts. */
#include <AppKit/AppKit.h>
#include <objc/runtime.h>
#include <stdio.h>

static const char *s(NSString *x) { return x ? x.UTF8String : "(nil)"; }
static const char *list(NSArray *a) {
    NSMutableArray *m = [NSMutableArray array];
    for (id o in a) [m addObject:[o description]];
    return [m componentsJoinedByString:@"|"].UTF8String;
}
static void raises(const char *what, void (^b)(void)) {
    @try {
        b();
        printf("%s: no exception\n", what);
    } @catch (NSException *e) {
        printf("%s: %s\n", what, e.name.UTF8String);
    }
}

/* Upper-cases editing strings, shows them in angle brackets, refuses "BAD"
 * as an object and filters "SKIP" out when added; "SQ" tokens are squared. */
@interface Upper : NSObject <NSTokenFieldDelegate>
@property NSInteger asked;
@end
@implementation Upper
- (id)tokenField:(NSTokenField *)f representedObjectForEditingString:(NSString *)e {
    if ([e isEqualToString:@"bad"]) return nil;
    return e.uppercaseString;
}
- (NSString *)tokenField:(NSTokenField *)f displayStringForRepresentedObject:(id)o { return [NSString stringWithFormat:@"<%@>", o]; }
- (NSArray *)tokenField:(NSTokenField *)f shouldAddObjects:(NSArray *)objs atIndex:(NSUInteger)i {
    self.asked++;
    printf("shouldAddObjects %s at %lu\n", list(objs), (unsigned long)i);
    return [objs filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"SELF != 'SKIP'"]];
}
- (NSTokenStyle)tokenField:(NSTokenField *)f styleForRepresentedObject:(id)o {
    return [o isEqual:@"SQ"] ? NSTokenStyleSquared : NSTokenStyleRounded;
}
@end

static void model(void) {
    NSTokenField *f = [[NSTokenField alloc] initWithFrame:NSMakeRect(0, 0, 200, 22)];
    NSCharacterSet *def = NSTokenField.defaultTokenizingCharacterSet;
    printf("cell %s (a text field cell %d), editable %d, style %lu, delay %g (default %g), set is the default %d, comma %d, semicolon %d, value %s\n",
           class_getName(f.cell.class), [f.cell isKindOfClass:NSTextFieldCell.class], f.editable, (unsigned long)f.tokenStyle,
           f.completionDelay, NSTokenField.defaultCompletionDelay, f.tokenizingCharacterSet == def, [def characterIsMember:','],
           [def characterIsMember:';'], class_getName([f.objectValue class]));
    NSSize empty = f.cell.cellSize;
    f.objectValue = @[ @"a", @"b" ];
    printf("an array: %lu tokens, stringValue \"%s\", wider %d\n", (unsigned long)[f.objectValue count], s(f.stringValue),
           f.cell.cellSize.width > empty.width);
    f.stringValue = @" x, y ,,z ";
    printf("a string: %s\n", list(f.objectValue));
    f.objectValue = @5;
    printf("an object: %s (%s); ", list(f.objectValue), s(f.stringValue));
    f.objectValue = nil;
    printf("nil: %lu\n", (unsigned long)[f.objectValue count]);
    f.tokenizingCharacterSet = [NSCharacterSet characterSetWithCharactersInString:@";"];
    f.stringValue = @"p;q,r";
    printf("tokenizing at semicolons: %s; ", list(f.objectValue));
    f.tokenizingCharacterSet = nil;
    printf("set to nil: the default %d\n", f.tokenizingCharacterSet == def);
    f.completionDelay = 0.5;
    f.tokenStyle = NSTokenStyleSquared;
    printf("delay %g, style %lu (the cell's %lu)\n", f.completionDelay, (unsigned long)f.tokenStyle,
           (unsigned long)[(NSTokenFieldCell *)f.cell tokenStyle]);
    raises("tokenStyle 7", ^{ f.tokenStyle = 7; });
    raises("a tokenizing set that is not a set", ^{ f.tokenizingCharacterSet = (NSCharacterSet *)@","; });

    Upper *u = [Upper new];
    f.delegate = u;
    f.stringValue = @"one, bad ,skip";
    printf("with a delegate: %s, shown \"%s\", shouldAddObjects asked %ld\n", list(f.objectValue), s(f.stringValue), (long)u.asked);
    NSTokenFieldCell *copy = [f.cell copy];
    f.objectValue = @[];
    NSTokenField *g = [[NSTokenField alloc] initWithFrame:NSMakeRect(0, 0, 200, 22)];
    g.cell = copy;
    printf("a copy of the cell keeps its tokens: %s (the field now %lu)\n", list(g.objectValue), (unsigned long)[f.objectValue count]);
}

@interface Dark : NSView
@end
@implementation Dark
- (void)mouseDown:(NSEvent *)e {
    self.window.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
}
@end
@interface Blank : NSObject <NSTokenFieldDelegate>
@end
@implementation Blank
- (NSString *)tokenField:(NSTokenField *)f displayStringForRepresentedObject:(id)o { return @""; }
- (NSTokenStyle)tokenField:(NSTokenField *)f styleForRepresentedObject:(id)o { return [o integerValue]; }
@end

@interface App : NSObject <NSApplicationDelegate>
@property (strong) NSWindow *window;
@property (strong) NSTokenField *t1, *t2, *t3;
@property (strong) Upper *upper;
@property (strong) Blank *blank;
@end
@implementation App
- (NSTokenField *)field:(CGFloat)y tag:(NSInteger)t {
    NSTokenField *f = [[NSTokenField alloc] initWithFrame:NSMakeRect(20, y, 260, 22)];
    f.tag = t;
    f.target = self;
    f.action = @selector(acted:);
    [self.window.contentView addSubview:f];
    return f;
}
- (void)applicationDidFinishLaunching:(NSNotification *)n {
    self.window = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 300, 200) styleMask:NSWindowStyleMaskTitled
                                                backing:NSBackingStoreBuffered defer:NO];
    self.upper = [Upper new];
    self.blank = [Blank new];
    self.t1 = [self field:150 tag:1];
    self.t1.delegate = self.upper;
    self.t2 = [self field:110 tag:2];
    self.t3 = [self field:70 tag:3];
    self.t3.delegate = self.blank;
    self.t3.objectValue = @[ @0, @2, @3, @4, @1 ];
    [self.window.contentView addSubview:[[Dark alloc] initWithFrame:NSMakeRect(20, 10, 40, 20)]];
    NSButton *clear = [NSButton buttonWithTitle:@"" target:self action:@selector(clear:)];
    clear.frame = NSMakeRect(240, 10, 40, 20);
    [self.window.contentView addSubview:clear];
    /* The script pastes this into field 2: two tokens at once. */
    [NSPasteboard.generalPasteboard clearContents];
    [NSPasteboard.generalPasteboard setString:@"m,n,o" forType:NSPasteboardTypeString];
    [self.window makeKeyAndOrderFront:nil];
}
- (void)acted:(NSTokenField *)f { printf("action %ld: %s\n", (long)f.tag, list(f.objectValue)); }
- (void)clear:(id)sender {
    printf("before clearing: 1 %s; 2 %s\n", list(self.t1.objectValue), list(self.t2.objectValue));
    [self.window makeFirstResponder:nil];
    self.t1.objectValue = nil;
    self.t2.objectValue = nil;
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
