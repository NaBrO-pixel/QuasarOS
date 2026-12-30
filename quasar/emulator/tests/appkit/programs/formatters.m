/* AppKit A13b: a cell's formatter (NSCell and NSControl formatter,
 * docs/FRAMEWORKS.md §7e). The first part checks the value shown through
 * the formatter, strings converted when set (and kept when they cannot
 * be), the formatter set on a cell whose value is a string, a formatter
 * answering nil, the refusal of an object that is not a formatter and a
 * copied cell. The second, driven by formatters.script, edits three
 * fields: a number formatter's field whose delegate accepts only "keep"
 * when the formatter fails (a valid number taken, an invalid string
 * refused on Return and on Tab, "keep" taken as the value); a field whose
 * formatter gives the editor another string than the one shown; and a
 * field without a delegate, which keeps the editing while its text
 * cannot be converted. Text is drawn, so there are no snapshots
 * (fields.m's snapshots cover how fields draw). */
#include <AppKit/AppKit.h>
#include <objc/runtime.h>
#include <stdio.h>

static const char *s(id x) { return x ? [x description].UTF8String : "(nil)"; }
static const char *k(id x) { return x ? ([x isKindOfClass:NSString.class] ? "string" : ([x isKindOfClass:NSNumber.class] ? "number" : "other")) : "nil"; }
static void raises(const char *what, void (^b)(void)) {
    @try {
        b();
        printf("%s: no exception\n", what);
    } @catch (NSException *e) {
        printf("%s: %s\n", what, e.name.UTF8String);
    }
}

/* Shows "<v>", gives the editor "v", reads "v" or "<v>" back as a string
 * of upper case letters; anything else fails with an error. */
@interface Angle : NSFormatter
@end
@implementation Angle
- (NSString *)stringForObjectValue:(id)o { return [o isKindOfClass:NSString.class] ? [NSString stringWithFormat:@"<%@>", o] : nil; }
- (NSString *)editingStringForObjectValue:(id)o { return [o isKindOfClass:NSString.class] ? o : nil; }
- (BOOL)getObjectValue:(id *)o forString:(NSString *)str errorDescription:(NSString **)err {
    NSString *t = [str stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"<>"]];
    if (t.length > 0 && [t isEqualToString:t.uppercaseString]) {
        *o = t;
        return YES;
    }
    if (err) *err = @"not upper case";
    return NO;
}
@end
/* Answers nil for everything. */
@interface Nothing : NSFormatter
@end
@implementation Nothing
- (NSString *)stringForObjectValue:(id)o { return nil; }
@end

/* Foundation's formatter has en_US_POSIX's data for every locale (FD-6):
 * the decimal style shows no grouping. */
static NSNumberFormatter *decimal(void) {
    NSNumberFormatter *f = [NSNumberFormatter new];
    f.locale = [NSLocale localeWithLocaleIdentifier:@"en_US"];
    f.numberStyle = NSNumberFormatterDecimalStyle;
    return f;
}

static void model(void) {
    NSTextField *t = [[NSTextField alloc] initWithFrame:NSMakeRect(0, 0, 100, 22)];
    printf("no formatter: %s\n", s(t.formatter));
    t.objectValue = @1234.5;
    printf("a number without formatter: \"%s\"\n", s(t.stringValue));
    NSNumberFormatter *f = decimal();
    t.formatter = f;
    printf("the control's formatter is the cell's: %d; shown \"%s\", value %s %s\n", t.formatter == f && t.cell.formatter == f,
           s(t.stringValue), k(t.objectValue), s(t.objectValue));
    t.stringValue = @"2000.5";
    printf("setStringValue: \"2000.5\": value %s %s, intValue %d, shown \"%s\"\n", k(t.objectValue), s(t.objectValue), t.intValue,
           s(t.stringValue));
    t.stringValue = @"abc";
    printf("setStringValue: \"abc\": value %s %s, doubleValue %g\n", k(t.objectValue), s(t.objectValue), t.doubleValue);
    t.formatter = nil;
    t.stringValue = @"42";
    printf("without formatter \"42\" stays %s; ", k(t.objectValue));
    t.formatter = f;
    printf("a formatter set converts it: %s %s\n", k(t.objectValue), s(t.objectValue));
    t.formatter = [Nothing new];
    printf("a formatter answering nil: \"%s\" (value %s)\n", s(t.stringValue), s(t.objectValue));
    raises("a formatter that is not a formatter", ^{ t.formatter = (NSFormatter *)@"x"; });
    t.formatter = f;
    NSCell *c = [t.cell copy];
    printf("a copied cell keeps the formatter: %d, shows \"%s\"\n", c.formatter == f, s(c.stringValue));
}

@interface Delegate : NSObject <NSTextFieldDelegate>
@end
@implementation Delegate
- (BOOL)control:(NSControl *)c didFailToFormatString:(NSString *)str errorDescription:(NSString *)err {
    BOOL take = [str isEqualToString:@"keep"];
    printf("didFailToFormatString %ld \"%s\" (%s): %s\n", (long)c.tag, str.UTF8String, err ? err.UTF8String : "no error",
           take ? "YES" : "NO");
    return take;
}
@end

@interface App : NSObject <NSApplicationDelegate>
@property (strong) NSWindow *window;
@property (strong) NSTextField *t1, *t2, *t3;
@property (strong) Delegate *delegate;
@end
@implementation App
- (NSTextField *)field:(CGFloat)y tag:(NSInteger)tag {
    NSTextField *f = [[NSTextField alloc] initWithFrame:NSMakeRect(20, y, 200, 22)];
    f.tag = tag;
    f.target = self;
    f.action = @selector(acted:);
    [self.window.contentView addSubview:f];
    return f;
}
- (void)applicationDidFinishLaunching:(NSNotification *)n {
    self.window = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 300, 200) styleMask:NSWindowStyleMaskTitled
                                                backing:NSBackingStoreBuffered defer:NO];
    self.delegate = [Delegate new];
    self.t1 = [self field:150 tag:1];
    self.t1.formatter = decimal();
    self.t1.objectValue = @1234.5;
    self.t1.delegate = self.delegate;
    self.t2 = [self field:110 tag:2];
    self.t2.formatter = [Angle new];
    self.t2.objectValue = @"AB";
    self.t3 = [self field:70 tag:3];
    self.t3.formatter = decimal();
    self.t3.objectValue = @7;
    self.t1.nextKeyView = self.t2;
    self.t2.nextKeyView = self.t3;
    NSButton *probe = [NSButton buttonWithTitle:@"" target:self action:@selector(probe:)];
    probe.frame = NSMakeRect(240, 10, 40, 20);
    [self.window.contentView addSubview:probe];
    [self.window makeKeyAndOrderFront:nil];
}
- (void)acted:(NSTextField *)f { printf("action %ld: %s %s\n", (long)f.tag, k(f.objectValue), s(f.objectValue)); }
- (void)probe:(id)sender {
    NSResponder *r = self.window.firstResponder;
    /* objectValue while edited validates the editing without asking the
     * delegate: an invalid string leaves the old value. */
    printf("probe: first responder %ld; 1 \"%s\" (%s %s); 2 \"%s\" (%s); 3 \"%s\" (%s %s)\n",
           (long)([r isKindOfClass:NSView.class] ? ((NSView *)r).tag : -1), s(self.t1.stringValue), k(self.t1.objectValue),
           s(self.t1.objectValue), s(self.t2.stringValue),
           s(self.t2.objectValue), s(self.t3.stringValue), k(self.t3.objectValue), s(self.t3.objectValue));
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
