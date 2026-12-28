/* AppKit A11a: Cocoa bindings and value transformers (docs/APPKIT.md A11).
 * The first part checks NSValueTransformer, key-value validation and
 * bind:toObject:withKeyPath:options: against the behaviour Apple
 * documents (model to view, placeholders, transformers, the markers,
 * unbinding, the exceptions); the second is driven by bindings.script:
 * text fields that set the model when editing ends (one validated) or at
 * each change, a stepper paired with a text field, a checkbox and a
 * slider. With arguments, Sparkle 1.16.0's SUStatus.nib and
 * SUAutomaticUpdateAlert.nib (committed in tests/appkit/nibs) are loaded
 * first, for owners whose properties their bindings show (the second
 * also binds to the shared NSUserDefaultsController). Also
 * NSUserDefaultsController and NSController (A11b). Prints only; needs
 * no fonts. */
#include <AppKit/AppKit.h>
#include <objc/runtime.h>
#include <stdio.h>

static const char *s(id x) { return x ? [x description].UTF8String : "(nil)"; }

@interface Model : NSObject
@property (copy) NSString *name;
@property (copy) NSString *note;
@property NSInteger count;
@property double level;
@property BOOL flag;
@property (strong) id thing;
@property (strong) NSImage *icon;
@property (strong) Model *child;
@end
@implementation Model
- (BOOL)validateName:(id *)io error:(NSError **)e {
    if ([*io isEqual:@"bad"]) {
        if (e) *e = [NSError errorWithDomain:@"Q" code:1 userInfo:@{NSLocalizedDescriptionKey : @"bad name"}];
        return NO;
    }
    if ([*io isEqual:@"lower"]) *io = @"LOWER";
    return YES;
}
@end

@interface Upper : NSValueTransformer
@end
@implementation Upper
+ (Class)transformedValueClass { return NSString.class; }
- (id)transformedValue:(id)v { return [v uppercaseString]; }
- (id)reverseTransformedValue:(id)v { return [v lowercaseString]; }
@end

static void exception(const char *what, void (^b)(void)) {
    @try {
        b();
        printf("%s: no exception\n", what);
    } @catch (NSException *e) {
        printf("%s: %s\n", what, e.name.UTF8String);
    }
}

static void transformers(void) {
    NSArray *names = [NSValueTransformer.valueTransformerNames sortedArrayUsingSelector:@selector(compare:)];
    printf("names: %s\n", [names componentsJoinedByString:@" "].UTF8String);
    NSValueTransformer *neg = [NSValueTransformer valueTransformerForName:NSNegateBooleanTransformerName];
    printf("negate: YES -> %d, NO -> %d, nil -> %d, reverse YES -> %d, reversible %d, class %s\n",
           [[neg transformedValue:@YES] boolValue], [[neg transformedValue:@NO] boolValue], [[neg transformedValue:nil] boolValue],
           [[neg reverseTransformedValue:@YES] boolValue], [neg.class allowsReverseTransformation],
           class_getName([neg.class transformedValueClass]));
    NSValueTransformer *isnil = [NSValueTransformer valueTransformerForName:NSIsNilTransformerName];
    NSValueTransformer *notnil = [NSValueTransformer valueTransformerForName:NSIsNotNilTransformerName];
    printf("is nil: nil -> %d, x -> %d, reversible %d; is not nil: nil -> %d, x -> %d\n", [[isnil transformedValue:nil] boolValue],
           [[isnil transformedValue:@"x"] boolValue], [isnil.class allowsReverseTransformation],
           [[notnil transformedValue:nil] boolValue], [[notnil transformedValue:@"x"] boolValue]);
    exception("is nil reversed", ^{ [isnil reverseTransformedValue:@YES]; });
    NSValueTransformer *keyed = [NSValueTransformer valueTransformerForName:NSKeyedUnarchiveFromDataTransformerName];
    NSData *d = [keyed reverseTransformedValue:@[ @"a", @2 ]];
    printf("keyed: data %d, back %s\n", [d isKindOfClass:NSData.class], s([[keyed transformedValue:d] componentsJoinedByString:@","]));
    NSValueTransformer *plain = [NSValueTransformer new];
    printf("base: same value %d, class %s, reversible %d\n", [plain transformedValue:@"v"] == (id)@"v",
           class_getName(NSValueTransformer.transformedValueClass), NSValueTransformer.allowsReverseTransformation);
    NSValueTransformer *u = [NSValueTransformer valueTransformerForName:@"Upper"];
    printf("by class name: %s %s, the same again %d, registered %d\n", class_getName(u.class), s([u transformedValue:@"abc"]),
           [NSValueTransformer valueTransformerForName:@"Upper"] == u, [NSValueTransformer.valueTransformerNames containsObject:@"Upper"]);
    [NSValueTransformer setValueTransformer:plain forName:@"mine"];
    printf("set: %d; ", [NSValueTransformer valueTransformerForName:@"mine"] == plain);
    [NSValueTransformer setValueTransformer:nil forName:@"mine"];
    printf("removed: %s; unknown: %s; not a transformer class: %s\n", s([NSValueTransformer valueTransformerForName:@"mine"]),
           s([NSValueTransformer valueTransformerForName:@"Nope"]), s([NSValueTransformer valueTransformerForName:@"NSString"]));
}

static void validation(void) {
    Model *m = [Model new];
    id v = @"bad";
    NSError *e = nil;
    BOOL ok = [m validateValue:&v forKey:@"name" error:&e];
    printf("validate bad: %d, error %s\n", ok, s(e.localizedDescription));
    v = @"lower";
    ok = [m validateValue:&v forKey:@"name" error:&e];
    printf("validate lower: %d -> %s; ", ok, s(v));
    v = @7;
    printf("no validator: %d; ", [m validateValue:&v forKey:@"count" error:NULL]);
    m.child = [Model new];
    v = @"bad";
    printf("key path: %d; ", [m validateValue:&v forKeyPath:@"child.name" error:NULL]);
    m.child = nil;
    printf("through nil: %d\n", [m validateValue:&v forKeyPath:@"child.name" error:NULL]);
}

static void bindings(void) {
    Model *m = [Model new];
    m.name = @"Ann";
    NSTextField *f = [[NSTextField alloc] initWithFrame:NSMakeRect(0, 0, 100, 22)];
    [f bind:NSValueBinding toObject:m withKeyPath:@"name" options:nil];
    printf("value: \"%s\"; ", s(f.stringValue));
    m.name = @"Bob";
    printf("model changed: \"%s\"\n", s(f.stringValue));
    NSDictionary *info = [f infoForBinding:NSValueBinding];
    printf("info: object %d, key path %s, options %lu, keys %s\n", info[NSObservedObjectKey] == m, s(info[NSObservedKeyPathKey]),
           (unsigned long)[info[NSOptionsKey] count],
           [[info.allKeys sortedArrayUsingSelector:@selector(compare:)] componentsJoinedByString:@" "].UTF8String);
    printf("no such binding: %s\n", s([f infoForBinding:NSHiddenBinding]));
    [f bind:NSValueBinding toObject:m withKeyPath:@"name" options:@{NSNullPlaceholderBindingOption : @"None"}];
    m.name = nil;
    printf("null placeholder: \"%s\", placeholder \"%s\"; options %lu\n", s(f.stringValue), s(f.placeholderString),
           (unsigned long)[[f infoForBinding:NSValueBinding][NSOptionsKey] count]);
    [f bind:NSValueBinding toObject:m withKeyPath:@"name"
            options:@{NSValueTransformerBindingOption : [Upper new], NSValueTransformerNameBindingOption : NSNegateBooleanTransformerName}];
    m.name = @"mixed";
    printf("a transformer instance (wins over a name): \"%s\"\n", s(f.stringValue));
    [f bind:NSValueBinding toObject:m withKeyPath:@"name" options:@{NSValueTransformerNameBindingOption : @"Upper"}];
    printf("a transformer name: \"%s\"\n", s(f.stringValue));
    {
        Model *nm = [Model new];
        NSButton *nb = [NSButton checkboxWithTitle:@"n" target:nil action:nil];
        [nb bind:NSValueBinding toObject:nm withKeyPath:@"flag" options:@{NSValueTransformerNameBindingOption : NSNegateBooleanTransformerName}];
        printf("negated checkbox: flag NO shows %ld; ", (long)nb.state);
        [nb performClick:nil];
        printf("clicked: state %ld, flag set back through the reverse transformation %d\n", (long)nb.state, nm.flag);
        [nb unbind:NSValueBinding];
        Model *ma = [Model new], *mb = [Model new];
        ma.name = @"first";
        mb.name = @"second";
        NSTextField *rf = [[NSTextField alloc] initWithFrame:NSMakeRect(0, 0, 100, 22)];
        [rf bind:NSValueBinding toObject:ma withKeyPath:@"name" options:nil];
        [rf bind:NSValueBinding toObject:mb withKeyPath:@"name" options:nil];
        ma.name = @"first changed";
        printf("bound again: \"%s\" (the first binding removed: its change not shown); ", s(rf.stringValue));
        mb.name = @"second changed";
        printf("\"%s\"\n", s(rf.stringValue));
        [rf unbind:NSValueBinding];
        NSButton *ib = [NSButton checkboxWithTitle:@"i" target:nil action:nil];
        [ib bind:NSValueBinding toObject:nm withKeyPath:@"thing" options:@{NSValueTransformerNameBindingOption : NSIsNilTransformerName}];
        printf("is-nil checkbox: thing nil shows %ld; ", (long)ib.state);
        [ib performClick:nil];
        printf("clicked: state %ld, thing (not set back: the transformer is not reversible) %s\n", (long)ib.state, s(nm.thing));
        [ib unbind:NSValueBinding];
    }

    printf("exposed: text field %s; button %s; object %s\n",
           [[f.exposedBindings sortedArrayUsingSelector:@selector(compare:)] componentsJoinedByString:@" "].UTF8String,
           [[[NSButton new].exposedBindings sortedArrayUsingSelector:@selector(compare:)] componentsJoinedByString:@" "].UTF8String,
           [[NSObject new].exposedBindings componentsJoinedByString:@" "].UTF8String);
    [Model exposeBinding:@"thing"];
    [Model exposeBinding:@"thing"];
    printf("exposed by Model: %s; value classes: %s %s %s %s\n", [m.exposedBindings componentsJoinedByString:@" "].UTF8String,
           class_getName([f valueClassForBinding:NSValueBinding]), class_getName([f valueClassForBinding:NSHiddenBinding]),
           class_getName([[NSImageView new] valueClassForBinding:NSValueBinding]), class_getName([m valueClassForBinding:@"thing"]));

    NSTextField *g = [[NSTextField alloc] initWithFrame:NSMakeRect(0, 0, 100, 22)];
    [g bind:NSHiddenBinding toObject:m withKeyPath:@"thing" options:@{NSValueTransformerNameBindingOption : NSIsNilTransformerName}];
    printf("hidden (is nil): %d; ", g.hidden);
    m.thing = @1;
    printf("thing set: %d; ", g.hidden);
    [g bind:@"hidden2" toObject:m withKeyPath:@"flag" options:nil];
    m.flag = YES;
    printf("hidden2 flag (OR): %d; ", g.hidden);
    [g unbind:@"hidden2"];
    printf("hidden2 unbound: %d\n", g.hidden);
    [g bind:NSEnabledBinding toObject:m withKeyPath:@"flag" options:nil];
    [g bind:@"enabled2" toObject:m withKeyPath:@"thing" options:@{NSValueTransformerNameBindingOption : NSIsNotNilTransformerName}];
    printf("enabled AND: %d; ", g.enabled);
    m.thing = nil;
    printf("thing nil: %d; ", g.enabled);
    m.thing = @2;
    m.flag = NO;
    printf("flag NO: %d\n", g.enabled);
    [g bind:NSEditableBinding toObject:m withKeyPath:@"flag" options:nil];
    printf("editable: %d; ", g.editable);
    [g bind:NSToolTipBinding toObject:m withKeyPath:@"name" options:nil];
    printf("tool tip: %s\n", s(g.toolTip));

    NSButton *b = [NSButton buttonWithTitle:@"x" target:nil action:nil];
    [b bind:NSTitleBinding toObject:m withKeyPath:@"name" options:nil];
    NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 50, 50) styleMask:NSWindowStyleMaskTitled
                                                backing:NSBackingStoreBuffered defer:YES];
    w.releasedWhenClosed = NO;
    [w bind:NSTitleBinding toObject:m withKeyPath:@"name" options:nil];
    m.name = @"Title";
    printf("titles: button %s, window %s\n", s(b.title), s(w.title));
    NSButton *box = [NSButton checkboxWithTitle:@"c" target:nil action:nil];
    [box bind:NSValueBinding toObject:m withKeyPath:@"flag" options:nil];
    m.flag = YES;
    printf("checkbox: %ld; ", (long)box.state);
    m.flag = NO;
    printf("%ld\n", (long)box.state);
    NSProgressIndicator *p = [[NSProgressIndicator alloc] initWithFrame:NSMakeRect(0, 0, 100, 20)];
    p.indeterminate = NO;
    [p bind:NSMaxValueBinding toObject:m withKeyPath:@"count" options:nil];
    [p bind:NSValueBinding toObject:m withKeyPath:@"level" options:nil];
    m.count = 40;
    m.level = 12.5;
    printf("progress: %.1f of %.1f\n", p.doubleValue, p.maxValue);
    NSStepper *st = [[NSStepper alloc] initWithFrame:NSMakeRect(0, 0, 19, 28)];
    st.maxValue = 100;
    [st bind:NSValueBinding toObject:m withKeyPath:@"count" options:nil];
    NSSlider *sl = [[NSSlider alloc] initWithFrame:NSMakeRect(0, 0, 100, 20)];
    [sl bind:NSMinValueBinding toObject:m withKeyPath:@"level" options:nil];
    printf("stepper: %.0f; slider min: %.1f\n", st.doubleValue, sl.minValue);
    NSImageView *iv = [NSImageView new];
    [iv bind:NSValueBinding toObject:m withKeyPath:@"icon" options:nil];
    m.icon = [[NSImage alloc] initWithSize:NSMakeSize(4, 4)];
    printf("image view: %d; ", iv.image == m.icon);
    m.icon = nil;
    printf("nil: %d\n", iv.image == nil);
    NSTextView *tv = [[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, 100, 50)];
    [tv bind:NSValueBinding toObject:m withKeyPath:@"note" options:@{NSContinuouslyUpdatesValueBindingOption : @YES}];
    m.note = @"first";
    printf("text view: %s; ", s(tv.string));
    tv.string = @"typed";
    [tv didChangeText];
    printf("changed (continuously): model %s\n", s(m.note));

    Model *m2 = [Model new];
    [m2 bind:@"name" toObject:m withKeyPath:@"name" options:nil];
    m.name = @"follow";
    printf("generic (setValue:forKey:): %s; ", s(m2.name));
    [m2 bind:@"name" toObject:m withKeyPath:@"child.name" options:nil];
    m.child = [Model new];
    m.child.name = @"nested";
    printf("a key path: %s\n", s(m2.name));

    NSTextField *h = [[NSTextField alloc] initWithFrame:NSMakeRect(0, 0, 100, 22)];
    [h bind:NSValueBinding toObject:m withKeyPath:@"thing"
            options:@{NSNoSelectionPlaceholderBindingOption : @"(none)", NSMultipleValuesPlaceholderBindingOption : @"(many)"}];
    m.thing = NSNoSelectionMarker;
    printf("no selection: \"%s\" placeholder \"%s\", editable %d; ", s(h.stringValue), s(h.placeholderString), h.editable);
    m.thing = @"x";
    printf("a value: \"%s\", editable %d\n", s(h.stringValue), h.editable);
    m.thing = NSMultipleValuesMarker;
    printf("multiple values: placeholder \"%s\", editable %d; ", s(h.placeholderString), h.editable);
    [h bind:NSValueBinding toObject:m withKeyPath:@"thing" options:@{NSAllowsEditingMultipleValuesSelectionBindingOption : @NO}];
    printf("not allowed: editable %d; ", h.editable);
    [h unbind:NSValueBinding];
    h.editable = YES;
    [h bind:NSValueBinding toObject:m withKeyPath:@"thing"
            options:@{NSConditionallySetsEditableBindingOption : @NO, NSNotApplicablePlaceholderBindingOption : @"n/a"}];
    m.thing = NSNotApplicableMarker;
    printf("not conditional: editable %d, placeholder \"%s\"\n", h.editable, s(h.placeholderString));
    printf("markers: %s %s %s; controller markers %d %d %d %d\n", s(NSNoSelectionMarker), s(NSMultipleValuesMarker),
           s(NSNotApplicableMarker), NSIsControllerMarker(NSNoSelectionMarker), NSIsControllerMarker(NSMultipleValuesMarker),
           NSIsControllerMarker(NSNotApplicableMarker), NSIsControllerMarker(@"x"));

    [f unbind:NSValueBinding];
    NSString *before = f.stringValue;
    m.name = @"Zed";
    printf("unbound: unchanged %d, info %s; unbinding again: ", [f.stringValue isEqual:before], s([f infoForBinding:NSValueBinding]));
    [f unbind:NSValueBinding];
    printf("ok\n");
    @autoreleasepool {
        NSTextField *gone = [[NSTextField alloc] initWithFrame:NSMakeRect(0, 0, 10, 10)];
        [gone bind:NSValueBinding toObject:m withKeyPath:@"name" options:nil];
    }
    m.name = @"after";
    printf("a freed bound view: model still changes: %s\n", s(m.name));
    exception("bind to nil", ^{ [f bind:NSValueBinding toObject:nil withKeyPath:@"name" options:nil]; });
    exception("nil key path", ^{ [f bind:NSValueBinding toObject:m withKeyPath:nil options:nil]; });
    exception("unknown transformer name", ^{
        [f bind:NSValueBinding toObject:m withKeyPath:@"name" options:@{NSValueTransformerNameBindingOption : @"Nope"}];
    });
    printf("after the refused bind: info %s\n", s([f infoForBinding:NSValueBinding]));
    exception("an undefined key", ^{ [f bind:NSValueBinding toObject:m withKeyPath:@"nothing" options:nil]; });
}

@interface StatusOwner : NSObject
@property (strong) NSWindow *window;
@property (strong) NSButton *actionButton;
@property (strong) NSProgressIndicator *progressBar;
@property (strong) NSTextField *statusTextField;
@property (copy) NSString *title;
@property (copy) NSString *statusText;
@property (copy) NSString *buttonTitle;
@property (copy) NSString *windowTitle;
@property double progressValue;
@property double maxProgressValue;
@property (strong) NSImage *applicationIcon;
@end
@implementation StatusOwner
@end

static void show_status(const char *when, StatusOwner *o) {
    BOOL icon = NO;
    for (NSView *v in [o.window.contentView subviews])
        if ([v isKindOfClass:NSImageView.class] && [(NSImageView *)v image] == o.applicationIcon) icon = YES;
    printf("SUStatus %s: window \"%s\"; button \"%s\"; progress %.0f of %.0f; status \"%s\" hidden %d; icon %d;", when,
           s(o.window.title), s(o.actionButton.title), o.progressBar.doubleValue, o.progressBar.maxValue,
           s(o.statusTextField.stringValue), o.statusTextField.hidden, icon);
    for (NSView *v in [o.window.contentView subviews])
        if ([v isKindOfClass:NSTextField.class] && v != o.statusTextField) printf(" title field \"%s\"", s([(NSTextField *)v stringValue]));
    printf("\n");
}

static void sustatus(const char *path) {
    StatusOwner *o = [StatusOwner new];
    o.title = @"Downloading update";
    o.buttonTitle = @"Cancel";
    o.windowTitle = @"Updating";
    o.maxProgressValue = 100;
    o.progressValue = 0;
    o.applicationIcon = [[NSImage alloc] initWithSize:NSMakeSize(8, 8)];
    NSData *d = [NSData dataWithContentsOfFile:[NSString stringWithUTF8String:path]];
    NSNib *nib = [[NSNib alloc] initWithNibData:d bundle:nil];
    NSArray *tops = nil;
    BOOL ok = [nib instantiateWithOwner:o topLevelObjects:&tops];
    printf("SUStatus: loaded %d, %lu top-level objects, outlets %d\n", ok, (unsigned long)tops.count,
           o.window != nil && o.actionButton != nil && o.progressBar != nil && o.statusTextField != nil);
    show_status("loaded", o);
    o.statusText = @"3 of 10 MB";
    o.progressValue = 30;
    o.maxProgressValue = 40;
    o.title = @"Extracting";
    o.buttonTitle = @"Install";
    o.windowTitle = @"Ready";
    show_status("changed", o);
    o.statusText = nil;
    show_status("no status", o);
    [o.window orderOut:nil];
}

@interface Watcher : NSObject
@property int seen;
@end
@implementation Watcher
- (void)observeValueForKeyPath:(NSString *)k ofObject:(id)o change:(NSDictionary *)c context:(void *)x {
    self.seen++;
}
@end

@interface Editor : NSObject
@property BOOL agrees;
@property int discarded;
@end
@implementation Editor
- (BOOL)commitEditing { return self.agrees; }
- (void)discardEditing { self.discarded++; }
@end

static void defaults_controllers(void) {
    NSUserDefaults *ud = NSUserDefaults.standardUserDefaults;
    [ud removeObjectForKey:@"QBindFlag"];
    [ud removeObjectForKey:@"QBindName"];
    NSUserDefaultsController *dc = NSUserDefaultsController.sharedUserDefaultsController;
    printf("shared: the same %d, standard defaults %d, applies immediately %d, initial values %s, a controller %d\n",
           dc == NSUserDefaultsController.sharedUserDefaultsController, dc.defaults == ud, dc.appliesImmediately,
           s(dc.initialValues), [dc isKindOfClass:NSController.class]);
    NSButton *box = [NSButton checkboxWithTitle:@"c" target:nil action:nil];
    [box bind:NSValueBinding toObject:dc withKeyPath:@"values.QBindFlag" options:nil];
    printf("checkbox: %ld; ", (long)box.state);
    [ud setBool:YES forKey:@"QBindFlag"];
    printf("the defaults set YES: %ld; ", (long)box.state);
    [dc.values setValue:@NO forKey:@"QBindFlag"];
    printf("set through values: defaults %d, checkbox %ld\n", [ud boolForKey:@"QBindFlag"], (long)box.state);
    [box performClick:nil];
    printf("clicked: defaults %d\n", [ud boolForKey:@"QBindFlag"]);

    NSUserDefaultsController *c = [[NSUserDefaultsController alloc] initWithDefaults:nil initialValues:@{@"QBindName" : @"initial"}];
    c.appliesImmediately = NO;
    Watcher *w = [Watcher new];
    [c addObserver:w forKeyPath:@"hasUnappliedChanges" options:0 context:NULL];
    NSTextField *f = [[NSTextField alloc] initWithFrame:NSMakeRect(0, 0, 100, 22)];
    [f bind:NSValueBinding toObject:c withKeyPath:@"values.QBindName" options:nil];
    printf("initial value: \"%s\", defaults %s\n", s(f.stringValue), s([ud objectForKey:@"QBindName"]));
    [c.values setValue:@"changed" forKey:@"QBindName"];
    printf("changed, not applied: field \"%s\", unapplied %d, defaults %s, heard %d\n", s(f.stringValue), c.hasUnappliedChanges,
           s([ud objectForKey:@"QBindName"]), w.seen);
    [c revert:nil];
    printf("revert: field \"%s\", unapplied %d, heard %d\n", s(f.stringValue), c.hasUnappliedChanges, w.seen);
    [c.values setValue:@"saved" forKey:@"QBindName"];
    [c save:nil];
    printf("save: field \"%s\", unapplied %d, defaults %s\n", s(f.stringValue), c.hasUnappliedChanges, s([ud objectForKey:@"QBindName"]));
    Watcher *vw = [Watcher new];
    [c.values addObserver:vw forKeyPath:@"QBindName" options:0 context:NULL];
    [ud setObject:@"unrelated" forKey:@"QBindOther"];
    [ud setObject:@"saved" forKey:@"QBindName"];
    printf("another key changed, and this one set to its own value: heard %d; ", vw.seen);
    [ud setObject:@"outside" forKey:@"QBindName"];
    printf("changed outside: heard %d\n", vw.seen);
    [c.values removeObserver:vw forKeyPath:@"QBindName"];
    [ud removeObjectForKey:@"QBindOther"];
    printf("the defaults changed outside: field \"%s\"; ", s(f.stringValue));
    [c.values setValue:@"pending" forKey:@"QBindName"];
    Watcher *pw = [Watcher new];
    [c.values addObserver:pw forKeyPath:@"QBindName" options:0 context:NULL];
    [ud setObject:@"outside2" forKey:@"QBindName"];
    [c.values removeObserver:pw forKeyPath:@"QBindName"];
    printf("with a change pending: field \"%s\", heard %d\n", s(f.stringValue), pw.seen);
    [c revertToInitialValues:nil];
    printf("revert to initial values: field \"%s\", defaults %s, unapplied %d\n", s(f.stringValue), s([ud objectForKey:@"QBindName"]),
           c.hasUnappliedChanges);
    c.appliesImmediately = YES;
    [c.values setValue:nil forKey:@"QBindName"];
    printf("nil through values: %s\n", s([ud objectForKey:@"QBindName"]));
    [c removeObserver:w forKeyPath:@"hasUnappliedChanges"];
    [f unbind:NSValueBinding];

    Editor *e1 = [Editor new], *e2 = [Editor new];
    e1.agrees = YES;
    [c objectDidBeginEditing:e1];
    [c objectDidBeginEditing:e2];
    [c objectDidBeginEditing:e2];
    printf("editors: editing %d, commit %d; ", c.editing, [c commitEditing]);
    e2.agrees = YES;
    printf("all agree: %d; ", [c commitEditing]);
    [c discardEditing];
    printf("discarded %d %d; ", e1.discarded, e2.discarded);
    [c objectDidEndEditing:e1];
    [c objectDidEndEditing:e2];
    printf("ended: editing %d, commit %d\n", c.editing, [c commitEditing]);
    [ud removeObjectForKey:@"QBindFlag"];
}

@interface AlertOwner : NSObject
@property (strong) NSWindow *window;
@property (copy) NSString *titleText;
@property (copy) NSString *descriptionText;
@property (strong) NSImage *applicationIcon;
@end
@implementation AlertOwner
@end

static void automatic_update_alert(const char *path) {
    NSUserDefaults *ud = NSUserDefaults.standardUserDefaults;
    [ud setBool:YES forKey:@"SUAutomaticallyUpdate"];
    AlertOwner *o = [AlertOwner new];
    o.titleText = @"A new version is ready";
    o.descriptionText = @"It will be installed on quit.";
    NSArray *tops = nil;
    NSNib *nib = [[NSNib alloc] initWithNibData:[NSData dataWithContentsOfFile:[NSString stringWithUTF8String:path]] bundle:nil];
    BOOL ok = [nib instantiateWithOwner:o topLevelObjects:&tops];
    BOOL shared = NO;
    for (id t in tops)
        if (t == NSUserDefaultsController.sharedUserDefaultsController) shared = YES;
    NSButton *box = nil;
    for (NSView *v in [o.window.contentView subviews])
        if ([v isKindOfClass:NSButton.class] && [(NSButton *)v infoForBinding:NSValueBinding]) box = (NSButton *)v;
    printf("SUAutomaticUpdateAlert: loaded %d, the shared controller among %lu top-level objects %d; checkbox %ld", ok,
           (unsigned long)tops.count, shared, (long)box.state);
    for (NSView *v in [o.window.contentView subviews])
        if ([v isKindOfClass:NSTextField.class] && [(NSTextField *)v infoForBinding:NSValueBinding])
            printf("; \"%s\"", s([(NSTextField *)v stringValue]));
    [ud setBool:NO forKey:@"SUAutomaticallyUpdate"];
    printf("; the default set NO: %ld", (long)box.state);
    [box performClick:nil];
    printf("; clicked: the default %d\n", [ud boolForKey:@"SUAutomaticallyUpdate"]);
    [ud removeObjectForKey:@"SUAutomaticallyUpdate"];
    [o.window orderOut:nil];
}

static NSWindow *WIN;
static Model *M;

@interface AppDelegate : NSObject <NSApplicationDelegate>
@end
@implementation AppDelegate
- (void)observeValueForKeyPath:(NSString *)k ofObject:(id)o change:(NSDictionary *)c context:(void *)x {
    printf("model: %s = %s\n", k.UTF8String, s([o valueForKey:k]));
}
- (void)applicationDidFinishLaunching:(NSNotification *)n {
    M = [Model new];
    M.name = @"start";
    for (NSString *k in @[ @"name", @"note", @"count", @"flag", @"level" ])
        [M addObserver:self forKeyPath:k options:0 context:NULL];
    WIN = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 300, 200)
                                      styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable
                                        backing:NSBackingStoreBuffered defer:NO];
    WIN.releasedWhenClosed = NO;
    NSView *c = WIN.contentView;
    NSTextField *f1 = [[NSTextField alloc] initWithFrame:NSMakeRect(20, 150, 200, 24)];
    f1.tag = 1;
    [f1 bind:NSValueBinding toObject:M withKeyPath:@"name" options:@{NSValidatesImmediatelyBindingOption : @YES}];
    NSTextField *f2 = [[NSTextField alloc] initWithFrame:NSMakeRect(20, 115, 200, 24)];
    f2.tag = 2;
    [f2 bind:NSValueBinding toObject:M withKeyPath:@"note" options:@{NSContinuouslyUpdatesValueBindingOption : @YES}];
    NSStepper *st = [[NSStepper alloc] initWithFrame:NSMakeRect(240, 76, 19, 28)];
    st.tag = 3;
    st.maxValue = 10;
    [st bind:NSValueBinding toObject:M withKeyPath:@"count" options:nil];
    NSTextField *f4 = [[NSTextField alloc] initWithFrame:NSMakeRect(160, 80, 60, 24)];
    f4.tag = 4;
    [f4 bind:NSValueBinding toObject:M withKeyPath:@"count" options:nil];
    NSButton *box = [NSButton checkboxWithTitle:@"" target:nil action:nil];
    box.tag = 5;
    box.frame = NSMakeRect(20, 80, 20, 20);
    [box bind:NSValueBinding toObject:M withKeyPath:@"flag" options:nil];
    NSSlider *sl = [[NSSlider alloc] initWithFrame:NSMakeRect(20, 30, 200, 22)];
    sl.tag = 6;
    sl.maxValue = 100;
    [sl bind:NSValueBinding toObject:M withKeyPath:@"level" options:nil];
    for (NSView *v in @[ f1, f2, st, f4, box, sl ]) [c addSubview:v];
    [WIN makeKeyAndOrderFront:nil];
    printf("window: field 1 \"%s\", field 4 \"%s\"\n", s(f1.stringValue), s(f4.stringValue));
    fflush(stdout);
}
- (void)applicationWillTerminate:(NSNotification *)n {
    NSView *c = WIN.contentView;
    printf("will terminate: field 1 \"%s\", field 2 \"%s\", field 4 \"%s\", stepper %.0f, checkbox %ld; model %s %s %ld %d %.0f\n",
           s([[c viewWithTag:1] stringValue]), s([[c viewWithTag:2] stringValue]), s([[c viewWithTag:4] stringValue]),
           [[c viewWithTag:3] doubleValue], (long)[(NSButton *)[c viewWithTag:5] state], s(M.name), s(M.note), (long)M.count,
           M.flag, M.level);
    fflush(stdout);
}
@end

static AppDelegate *DELEGATE;

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        if (argc > 1) sustatus(argv[1]);
        if (argc > 2) automatic_update_alert(argv[2]);
        transformers();
        validation();
        bindings();
        defaults_controllers();
        fflush(stdout);
        DELEGATE = [AppDelegate new];
        [NSApplication sharedApplication].delegate = DELEGATE;
    }
    return NSApplicationMain(argc, argv);
}
