/* AppKit test (docs/APPKIT.md A11c): NSObjectController and
 * NSArrayController (content, arrangedObjects with sorting and filtering,
 * the selection with its markers, adding, inserting and removing, the
 * flags, what observers hear), their bindings (contentObject,
 * contentArray set back when objects are added or removed), controls
 * bound to the selection, and a table whose content, selectionIndexes and
 * column values are bound to an array controller. With arguments,
 * Sparkle's SUUpdatePermissionPrompt nibs (committed in tests/appkit/nibs)
 * are loaded for an owner: their array controller's contentArray and the
 * table columns bound to its arrangedObjects. Prints only; needs no fonts. */
#import <AppKit/AppKit.h>
#include <stdio.h>

static const char *s(id o) { return o ? [[o description] UTF8String] : "(nil)"; }

@interface Person : NSObject
@property (copy) NSString *name;
@property NSInteger age;
+ (instancetype)named:(NSString *)n age:(NSInteger)a;
@end
@implementation Person
+ (instancetype)named:(NSString *)n age:(NSInteger)a {
    Person *p = [Person new];
    p.name = n;
    p.age = a;
    return p;
}
- (NSString *)description { return self.name; }
@end

@interface Group : NSObject
@property (copy) NSArray *people;
@property (strong) Person *leader;
@end
@implementation Group
@end

@interface Counter : NSObject
@property int seen;
@property (strong) NSMutableArray *keys;
@end
@implementation Counter
- (instancetype)init {
    self = [super init];
    _keys = [NSMutableArray array];
    return self;
}
- (void)observeValueForKeyPath:(NSString *)k ofObject:(id)o change:(NSDictionary *)c context:(void *)x {
    self.seen++;
    if (![self.keys containsObject:k]) [self.keys addObject:k];
}
@end

static const char *names(NSArray *a) { return [[a valueForKey:@"name"] componentsJoinedByString:@","].UTF8String; }
static const char *ix(NSIndexSet *i) {
    NSMutableArray *a = [NSMutableArray array];
    [i enumerateIndexesUsingBlock:^(NSUInteger n, BOOL *stop) { [a addObject:@(n)]; }];
    return [a componentsJoinedByString:@","].UTF8String;
}

static void objectController(void) {
    NSObjectController *c = [NSObjectController new];
    printf("object controller: content %s, editable %d, prepares %d, canAdd %d, canRemove %d, a controller %d\n", s(c.content),
           c.editable, c.automaticallyPreparesContent, c.canAdd, c.canRemove, [c isKindOfClass:NSController.class]);
    printf("no content: selection.name %s, NSIsControllerMarker %d, selectedObjects %lu\n", s([c valueForKeyPath:@"selection.name"]),
           NSIsControllerMarker([c valueForKeyPath:@"selection.name"]), (unsigned long)c.selectedObjects.count);
    Person *p = [Person named:@"Ada" age:36];
    c.content = p;
    printf("content Ada: selection.name %s, selection.age %s, canRemove %d\n", s([c valueForKeyPath:@"selection.name"]),
           s([c valueForKeyPath:@"selection.age"]), c.canRemove);
    [c setValue:@"Ada L." forKeyPath:@"selection.name"];
    printf("set through the selection: %s\n", p.name.UTF8String);
    NSTextField *f = [[NSTextField alloc] initWithFrame:NSMakeRect(0, 0, 100, 22)];
    [f bind:NSValueBinding toObject:c withKeyPath:@"selection.name" options:@{NSNoSelectionPlaceholderBindingOption : @"none"}];
    printf("field bound to selection.name: \"%s\"; ", f.stringValue.UTF8String);
    p.name = @"Ada Lovelace";
    printf("the object changed: \"%s\"; ", f.stringValue.UTF8String);
    c.content = nil;
    printf("no content: \"%s\" placeholder \"%s\", editable %d\n", f.stringValue.UTF8String, s(f.placeholderString), f.editable);
    [f unbind:NSValueBinding];

    id made = [c newObject];
    printf("newObject: %s; ", s([made class]));
    c.objectClass = Person.class;
    [c add:nil];
    printf("objectClass Person, add: content %s, class %s\n", s(c.content), s([c.content class]));
    [c remove:nil];
    printf("remove: content %s\n", s(c.content));
    c.editable = NO;
    [c add:nil];
    printf("not editable: canAdd %d, add: does nothing: %s\n", c.canAdd, s(c.content));
    c.editable = YES;
    c.automaticallyPreparesContent = YES;
    [c prepareContent];
    printf("prepareContent: a %s\n", s([c.content class]));

    Group *g = [Group new];
    g.leader = [Person named:@"Grace" age:85];
    NSObjectController *bc = [NSObjectController new];
    bc.objectClass = Person.class;
    [bc bind:NSContentObjectBinding toObject:g withKeyPath:@"leader" options:nil];
    printf("contentObject bound: %s; ", s(bc.content));
    g.leader = [Person named:@"Alan" age:41];
    printf("the model changed: %s; ", s(bc.content));
    [bc remove:nil];
    printf("remove: through the binding, the model's leader %s\n", s(g.leader));
    [bc unbind:NSContentObjectBinding];
}

static void arrayController(void) {
    NSArrayController *a = [NSArrayController new];
    printf("array controller: content %lu, arranged %lu, selection %s (index %ld), editable %d, avoids empty %d, preserves %d, "
           "selects inserted %d, clears filter %d, multiple marker %d, rearranges %d\n",
           (unsigned long)[a.content count], (unsigned long)[a.arrangedObjects count], ix(a.selectionIndexes),
           (long)(a.selectionIndex == NSNotFound ? -1 : (long)a.selectionIndex), a.editable, a.avoidsEmptySelection,
           a.preservesSelection, a.selectsInsertedObjects, a.clearsFilterPredicateOnInsertion,
           a.alwaysUsesMultipleValuesMarker, a.automaticallyRearrangesObjects);
    Counter *k = [Counter new];
    [a addObserver:k forKeyPath:@"arrangedObjects" options:0 context:NULL];
    [a addObserver:k forKeyPath:@"selectionIndexes" options:0 context:NULL];
    Person *ada = [Person named:@"Ada" age:36], *bob = [Person named:@"Bob" age:41], *cy = [Person named:@"Cy" age:36],
           *dee = [Person named:@"Dee" age:29];
    a.content = @[ bob, dee, ada, cy ];
    printf("content set: arranged %s, selection %s (the first: it avoids an empty selection), heard %d (%s)\n", names(a.arrangedObjects),
           ix(a.selectionIndexes), k.seen, [[k.keys sortedArrayUsingSelector:@selector(compare:)] componentsJoinedByString:@" "].UTF8String);
    [a setSelectionIndex:2];
    a.sortDescriptors = @[ [NSSortDescriptor sortDescriptorWithKey:@"name" ascending:YES] ];
    printf("sorted by name: %s, the selection kept on %s (index %lu)\n", names(a.arrangedObjects), names(a.selectedObjects),
           (unsigned long)a.selectionIndex);
    a.filterPredicate = [NSPredicate predicateWithFormat:@"age < 40"];
    printf("filtered age < 40: %s, selection %s\n", names(a.arrangedObjects), names(a.selectedObjects));
    printf("arrangeObjects: of others: %s\n", names([a arrangeObjects:@[ [Person named:@"Zed" age:1], [Person named:@"Al" age:2] ]]));
    a.filterPredicate = nil;
    a.preservesSelection = NO;
    [a setSelectionIndex:1];
    a.sortDescriptors = @[ [NSSortDescriptor sortDescriptorWithKey:@"name" ascending:NO] ];
    printf("not preserving, sorted down: %s, selection index 1 is now %s\n", names(a.arrangedObjects), names(a.selectedObjects));
    a.preservesSelection = YES;
    a.sortDescriptors = @[];

    [a setSelectionIndexes:[NSIndexSet indexSetWithIndexesInRange:NSMakeRange(0, 4)]];
    printf("all selected: selection.name %s, selection.age %s; ", s([a valueForKeyPath:@"selection.name"]),
           s([a valueForKeyPath:@"selection.age"]));
    [a setSelectedObjects:@[ ada, cy ]];
    printf("Ada and Cy: selection.age %s, selection.name %s; ", s([a valueForKeyPath:@"selection.age"]),
           s([a valueForKeyPath:@"selection.name"]));
    a.alwaysUsesMultipleValuesMarker = YES;
    printf("always the marker: selection.age %s\n", s([a valueForKeyPath:@"selection.age"]));
    a.alwaysUsesMultipleValuesMarker = NO;
    [a setValue:@50 forKeyPath:@"selection.age"];
    printf("set through the selection: Ada %ld, Cy %ld, Bob %ld\n", (long)ada.age, (long)cy.age, (long)bob.age);

    NSTextField *f = [[NSTextField alloc] initWithFrame:NSMakeRect(0, 0, 100, 22)];
    [f bind:NSValueBinding toObject:a withKeyPath:@"selection.name"
            options:@{NSMultipleValuesPlaceholderBindingOption : @"several", NSNoSelectionPlaceholderBindingOption : @"none"}];
    printf("field on selection.name: \"%s\" placeholder \"%s\"; ", f.stringValue.UTF8String, s(f.placeholderString));
    [a setSelectedObjects:@[ bob ]];
    printf("Bob: \"%s\"; ", f.stringValue.UTF8String);
    bob.name = @"Robert";
    printf("renamed: \"%s\"; ", f.stringValue.UTF8String);
    a.avoidsEmptySelection = NO;
    [a setSelectionIndexes:[NSIndexSet indexSet]];
    printf("none: \"%s\" placeholder \"%s\"\n", f.stringValue.UTF8String, s(f.placeholderString));
    [f unbind:NSValueBinding];
    a.avoidsEmptySelection = YES;

    k.seen = 0;
    a.filterPredicate = [NSPredicate predicateWithFormat:@"age > 100"];
    Person *eve = [Person named:@"Eve" age:22];
    [a addObject:eve];
    printf("addObject: Eve: the filter cleared %d, arranged %s, Eve selected %d, heard %d\n", a.filterPredicate == nil,
           names(a.arrangedObjects), [a.selectedObjects isEqual:@[ eve ]], k.seen);
    [a setSelectionIndex:1];
    a.objectClass = Person.class;
    [a insert:nil];
    printf("insert: at the selection: %lu objects, index 1 is new %d, selected %d; ", (unsigned long)[a.arrangedObjects count],
           [a.arrangedObjects[1] name] == nil, a.selectionIndex == 1);
    [a remove:nil];
    printf("remove: %s\n", names(a.arrangedObjects));
    [a removeObjectAtArrangedObjectIndex:0];
    printf("removed index 0: %s, selection %s\n", names(a.arrangedObjects), names(a.selectedObjects));
    a.selectsInsertedObjects = NO;
    [a addObjects:@[ ada, bob ]];
    printf("not selecting inserted: %s, selection %s; ", names(a.arrangedObjects), names(a.selectedObjects));
    [a setSelectionIndex:0];
    printf("next %d previous %d; ", a.canSelectNext, a.canSelectPrevious);
    [a selectNext:nil];
    [a selectNext:nil];
    printf("next twice: %s; ", names(a.selectedObjects));
    [a selectPrevious:nil];
    printf("previous: %s; ", names(a.selectedObjects));
    [a setSelectionIndex:[a.arrangedObjects count] - 1];
    [a selectNext:nil];
    printf("the last: next %d previous %d, selectNext: stays %s\n", a.canSelectNext, a.canSelectPrevious, names(a.selectedObjects));
    a.editable = NO;
    printf("not editable: canAdd %d canInsert %d canRemove %d; ", a.canAdd, a.canInsert, a.canRemove);
    NSUInteger before = [a.arrangedObjects count];
    [a remove:nil];
    [a add:nil];
    [a insert:nil];
    printf("add:, insert: and remove: do nothing %d\n", [a.arrangedObjects count] == before);
    [a removeObserver:k forKeyPath:@"arrangedObjects"];
    [a removeObserver:k forKeyPath:@"selectionIndexes"];

    // contentArray, set back.
    Group *g = [Group new];
    g.people = @[ ada, bob ];
    NSArrayController *b = [NSArrayController new];
    [b bind:NSContentArrayBinding toObject:g withKeyPath:@"people" options:nil];
    printf("contentArray bound: %s; ", names(b.arrangedObjects));
    g.people = @[ cy, dee, ada ];
    printf("the model changed: %s; ", names(b.arrangedObjects));
    [b addObject:eve];
    printf("added Eve: the model %s; ", names(g.people));
    [b removeObject:dee];
    printf("removed Dee: the model %s\n", names(g.people));
    printf("info: %s %s\n", s([b infoForBinding:NSContentArrayBinding][NSObservedKeyPathKey]),
           [[b.exposedBindings sortedArrayUsingSelector:@selector(compare:)] componentsJoinedByString:@" "].UTF8String);
    [b unbind:NSContentArrayBinding];
}

static void table(void) {
    NSArrayController *a = [NSArrayController new];
    a.content = @[ [Person named:@"Ada" age:36], [Person named:@"Bob" age:41], [Person named:@"Cy" age:12] ];
    NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 300, 200) styleMask:NSWindowStyleMaskTitled
                                                backing:NSBackingStoreBuffered defer:NO];
    NSScrollView *sv = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, 0, 300, 200)];
    NSTableView *t = [[NSTableView alloc] initWithFrame:NSMakeRect(0, 0, 300, 200)];
    NSTableColumn *name = [[NSTableColumn alloc] initWithIdentifier:@"name"];
    NSTableColumn *age = [[NSTableColumn alloc] initWithIdentifier:@"age"];
    [t addTableColumn:name];
    [t addTableColumn:age];
    sv.documentView = t;
    w.contentView = sv;
    [t bind:NSContentBinding toObject:a withKeyPath:@"arrangedObjects" options:nil];
    [t bind:NSSelectionIndexesBinding toObject:a withKeyPath:@"selectionIndexes" options:nil];
    [name bind:NSValueBinding toObject:a withKeyPath:@"arrangedObjects.name" options:nil];
    [age bind:NSValueBinding toObject:a withKeyPath:@"arrangedObjects.age" options:nil];
    NSTableCellView *(^cell)(NSInteger, NSInteger) = ^(NSInteger c, NSInteger r) {
      return (NSTableCellView *)[t viewAtColumn:c row:r makeIfNecessary:YES];
    };
    printf("table: %ld rows; row 1: \"%s\" \"%s\", objectValue %s; selected %s\n", (long)t.numberOfRows,
           cell(0, 1).textField.stringValue.UTF8String, cell(1, 1).textField.stringValue.UTF8String, s(cell(0, 1).objectValue),
           ix(t.selectedRowIndexes));
    a.sortDescriptors = @[ [NSSortDescriptor sortDescriptorWithKey:@"age" ascending:YES] ];
    printf("sorted by age: row 0 \"%s\", selected %s (Ada kept)\n", cell(0, 0).textField.stringValue.UTF8String,
           ix(t.selectedRowIndexes));
    [a setSelectionIndex:2];
    printf("the controller selects 2: the table %s; ", ix(t.selectedRowIndexes));
    [t selectRowIndexes:[NSIndexSet indexSetWithIndex:0] byExtendingSelection:NO];
    printf("the table selects 0: the controller %s (%s)\n", ix(a.selectionIndexes), names(a.selectedObjects));
    [a addObject:[Person named:@"Dee" age:50]];
    printf("added: %ld rows, row 3 \"%s\", selected %s\n", (long)t.numberOfRows, cell(0, 3).textField.stringValue.UTF8String,
           ix(t.selectedRowIndexes));
    printf("exposed: table %s; column %s\n",
           [[t.exposedBindings sortedArrayUsingSelector:@selector(compare:)] componentsJoinedByString:@" "].UTF8String,
           [[name.exposedBindings sortedArrayUsingSelector:@selector(compare:)] componentsJoinedByString:@" "].UTF8String);
    [name unbind:NSValueBinding];
    [age unbind:NSValueBinding];
    [t unbind:NSSelectionIndexesBinding];
    [t unbind:NSContentBinding];
    printf("unbound: %ld rows\n", (long)t.numberOfRows);
    [w close];
}

@interface PromptOwner : NSObject
@property (strong) NSWindow *window;
@property (strong) NSTextField *descriptionTextField;
@property (strong) NSButton *moreInfoButton;
@property (strong) NSView *moreInfoView;
@property (strong) NSTableView *profileTableView;
@property (strong) NSImage *icon;
@property (copy) NSString *promptDescription;
@property BOOL shouldSendProfile, shouldAskAboutProfile, automaticallyDownloadUpdates;
@property (copy) NSArray *systemProfileInformationArray;
@end
@implementation PromptOwner
- (IBAction)finishPrompt:(id)sender {}
- (IBAction)toggleMoreInfo:(id)sender {}
@end

static void prompt(const char *path) {
    PromptOwner *o = [PromptOwner new];
    o.promptDescription = @"Check for updates automatically?";
    o.systemProfileInformationArray = @[
        @{@"displayKey" : @"Operating system", @"displayValue" : @"Debian"},
        @{@"displayKey" : @"CPU type", @"displayValue" : @"x86_64"}
    ];
    NSArray *tops = nil;
    NSNib *nib = [[NSNib alloc] initWithNibData:[NSData dataWithContentsOfFile:[NSString stringWithUTF8String:path]] bundle:nil];
    BOOL ok = [nib instantiateWithOwner:o topLevelObjects:&tops];
    NSArrayController *ac = nil;
    for (id x in tops)
        if ([x isKindOfClass:NSArrayController.class]) ac = x;
    // Sparkle 2's nib connects its table to no outlet: found among the
    // top-level views (its "more info" view is one).
    NSTableView *t = o.profileTableView;
    NSMutableArray *views = [NSMutableArray array];
    for (id x in tops)
        if ([x isKindOfClass:NSView.class]) [views addObject:x];
    while (t == nil && views.count > 0) {
        NSView *v = views.lastObject;
        [views removeLastObject];
        if ([v isKindOfClass:NSTableView.class]) t = (NSTableView *)v;
        [views addObjectsFromArray:v.subviews];
    }
    printf("%s: loaded %d, an array controller %d (editable %d, avoids empty %d, preserves %d, selects inserted %d, clears filter %d), "
           "arranged %lu; table %ld rows",
           [[NSString stringWithUTF8String:path] lastPathComponent].UTF8String, ok, ac != nil, ac.editable, ac.avoidsEmptySelection,
           ac.preservesSelection, ac.selectsInsertedObjects, ac.clearsFilterPredicateOnInsertion, (unsigned long)[ac.arrangedObjects count],
           (long)t.numberOfRows);
    for (NSInteger r = 0; r < t.numberOfRows; r++)
        printf("; \"%s\" = \"%s\"", [(NSTableCellView *)[t viewAtColumn:0 row:r makeIfNecessary:YES] textField].stringValue.UTF8String,
               [(NSTableCellView *)[t viewAtColumn:1 row:r makeIfNecessary:YES] textField].stringValue.UTF8String);
    o.systemProfileInformationArray = @[ @{@"displayKey" : @"Memory", @"displayValue" : @"8 GB"} ];
    printf("; the owner's array changed: %ld rows, \"%s\"\n", (long)t.numberOfRows,
           [(NSTableCellView *)[t viewAtColumn:1 row:0 makeIfNecessary:YES] textField].stringValue.UTF8String);
    [o.window orderOut:nil];
}

int main(int argc, char **argv) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        for (int i = 1; i < argc; i++) prompt(argv[i]);
        objectController();
        arrayController();
        table();
        fflush(stdout);
    }
    return 0;
}
