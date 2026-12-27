/* Quasar SDK sample: Checklist, an AppKit application built in code (no
 * interface file), under ARC (docs/APPKIT.md A4–A8).
 *
 * A window with a text field and an Add button, a table whose rows have
 * a check box and a title, a count of the items, and a Remove Done button
 * that asks first in an alert sheet. The List menu adds an item (Command-N
 * moves to the field) and saves the list as text through a save panel
 * (Command-S). The items are kept in the user defaults and the window's
 * frame is saved under an autosave name, so both come back at the next
 * start. Each change is also written to standard output.
 *
 *   quasar-cc -fobjc-arc -o checklist checklist.m -framework AppKit -framework Foundation -lobjc
 *   quasar run ./checklist
 *
 * On the desktop it opens a window. With the offscreen backend it is
 * driven by a script of clicks and keys (docs/FRAMEWORKS.md §7c), as the
 * SDK's tests do with checklist.script:
 *
 *   QUASAR_APPKIT_SCRIPT=checklist.script quasar run ./checklist */
#include <stdio.h>
#include <AppKit/AppKit.h>

static NSString *const ItemsKey = @"Items";

@interface Checklist : NSObject <NSApplicationDelegate, NSTableViewDataSource, NSTableViewDelegate>
@property (strong) NSWindow *window;
@property (strong) NSTextField *field;
@property (strong) NSTableView *table;
@property (strong) NSTextField *status;
@property (strong) NSButton *removeButton;
@property (strong) NSMutableArray *items;   /* dictionaries: title, done */
@end

@implementation Checklist

- (NSUInteger)doneCount {
    NSUInteger n = 0;
    for (NSDictionary *item in self.items) n += [item[@"done"] boolValue];
    return n;
}

/* The count under the table, the Remove Done button's state, and the
 * defaults, after every change. */
- (void)changed {
    NSUInteger done = [self doneCount];
    self.status.stringValue = [NSString stringWithFormat:@"%lu items, %lu done", (unsigned long)self.items.count, (unsigned long)done];
    self.removeButton.enabled = done > 0;
    [[NSUserDefaults standardUserDefaults] setObject:self.items forKey:ItemsKey];
    printf("  %s\n", self.status.stringValue.UTF8String);
}

- (void)add:(id)sender {
    NSString *title = [self.field.stringValue stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    if (title.length == 0) {
        printf("nothing to add\n");
        NSBeep();
        return;
    }
    [self.items addObject:[@{ @"title" : title, @"done" : @NO } mutableCopy]];
    self.field.stringValue = @"";
    [self.table reloadData];
    [self.table scrollRowToVisible:self.table.numberOfRows - 1];
    printf("added \"%s\"\n", title.UTF8String);
    [self changed];
}

- (void)focusField:(id)sender {
    [self.window makeFirstResponder:self.field];
}

- (void)toggle:(NSButton *)box {
    NSInteger row = [self.table rowForView:box];
    if (row < 0) return;
    NSMutableDictionary *item = self.items[row];
    item[@"done"] = @(box.state == NSControlStateValueOn);
    printf("\"%s\" %s\n", [item[@"title"] UTF8String], box.state == NSControlStateValueOn ? "done" : "not done");
    [self changed];
}

/* Asks in a sheet; only Remove (the first button, Return) removes. */
- (void)removeDone:(id)sender {
    NSUInteger done = [self doneCount];
    NSAlert *alert = [NSAlert new];
    alert.messageText = [NSString stringWithFormat:@"Remove %lu done item%s?", (unsigned long)done, done == 1 ? "" : "s"];
    alert.informativeText = @"This cannot be undone.";
    [alert addButtonWithTitle:@"Remove"];
    [alert addButtonWithTitle:@"Cancel"];
    printf("asking: %s\n", alert.messageText.UTF8String);
    [alert beginSheetModalForWindow:self.window completionHandler:^(NSModalResponse response) {
        if (response != NSAlertFirstButtonReturn) {
            printf("kept them\n");
            return;
        }
        [self.items filterUsingPredicate:[NSPredicate predicateWithFormat:@"done == NO"]];
        [self.table reloadData];
        printf("removed\n");
        [self changed];
    }];
}

- (void)saveDocumentAs:(id)sender {
    NSSavePanel *panel = [NSSavePanel savePanel];
    panel.allowedFileTypes = @[ @"txt" ];
    panel.nameFieldStringValue = @"Checklist";
    if ([panel runModal] != NSModalResponseOK) {
        printf("not saved\n");
        return;
    }
    NSMutableString *text = [NSMutableString string];
    for (NSDictionary *item in self.items) [text appendFormat:@"[%@] %@\n", [item[@"done"] boolValue] ? @"x" : @" ", item[@"title"]];
    NSError *error = nil;
    if ([text writeToURL:panel.URL atomically:YES encoding:NSUTF8StringEncoding error:&error])
        printf("saved %s\n", panel.URL.lastPathComponent.UTF8String);
    else
        [[NSAlert alertWithError:error] runModal];
}

/* Remove Done and Save are offered only when they have something to do. */
- (BOOL)validateMenuItem:(NSMenuItem *)item {
    if (item.action == @selector(saveDocumentAs:)) return self.items.count > 0;
    return YES;
}

- (NSInteger)numberOfRowsInTableView:(NSTableView *)t {
    return (NSInteger)self.items.count;
}

- (NSView *)tableView:(NSTableView *)t viewForTableColumn:(NSTableColumn *)column row:(NSInteger)row {
    NSDictionary *item = self.items[row];
    if ([column.identifier isEqualToString:@"done"]) {
        NSButton *box = [t makeViewWithIdentifier:@"done" owner:self];
        if (box == nil) {
            box = [NSButton checkboxWithTitle:@"" target:self action:@selector(toggle:)];
            box.identifier = @"done";
        }
        box.state = [item[@"done"] boolValue] ? NSControlStateValueOn : NSControlStateValueOff;
        return box;
    }
    NSTextField *label = [t makeViewWithIdentifier:@"title" owner:self];
    if (label == nil) {
        label = [NSTextField labelWithString:@""];
        label.identifier = @"title";
    }
    label.stringValue = item[@"title"];
    return label;
}

- (NSMenu *)mainMenu {
    NSMenu *bar = [NSMenu new];
    NSMenuItem *appItem = [bar addItemWithTitle:@"Checklist" action:NULL keyEquivalent:@""];
    NSMenu *app = [[NSMenu alloc] initWithTitle:@"Checklist"];
    [app addItemWithTitle:@"Quit Checklist" action:@selector(terminate:) keyEquivalent:@"q"];
    appItem.submenu = app;
    NSMenuItem *listItem = [bar addItemWithTitle:@"List" action:NULL keyEquivalent:@""];
    NSMenu *list = [[NSMenu alloc] initWithTitle:@"List"];
    [list addItemWithTitle:@"New Item" action:@selector(focusField:) keyEquivalent:@"n"].target = self;
    [list addItemWithTitle:@"Save As Text…" action:@selector(saveDocumentAs:) keyEquivalent:@"s"].target = self;
    listItem.submenu = list;
    return bar;
}

- (void)applicationDidFinishLaunching:(NSNotification *)n {
    self.items = [NSMutableArray array];
    for (NSDictionary *item in [[NSUserDefaults standardUserDefaults] arrayForKey:ItemsKey])
        [self.items addObject:[item mutableCopy]];
    NSApp.mainMenu = [self mainMenu];

    self.window = [[NSWindow alloc] initWithContentRect:NSMakeRect(200, 200, 360, 300)
                                              styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskResizable
                                                backing:NSBackingStoreBuffered
                                                  defer:NO];
    self.window.title = @"Checklist";
    self.window.minSize = NSMakeSize(300, 200);
    NSView *content = self.window.contentView;

    self.field = [NSTextField textFieldWithString:@""];
    self.field.placeholderString = @"New item";
    self.field.frame = NSMakeRect(20, 258, 230, 24);
    self.field.target = self;
    self.field.action = @selector(add:);
    self.field.autoresizingMask = NSViewWidthSizable | NSViewMinYMargin;
    [content addSubview:self.field];

    NSButton *add = [NSButton buttonWithTitle:@"Add" target:self action:@selector(add:)];
    add.frame = NSMakeRect(260, 256, 80, 28);
    add.autoresizingMask = NSViewMinXMargin | NSViewMinYMargin;
    [content addSubview:add];

    self.table = [[NSTableView alloc] initWithFrame:NSMakeRect(0, 0, 320, 186)];
    NSTableColumn *done = [[NSTableColumn alloc] initWithIdentifier:@"done"];
    done.width = 24;
    NSTableColumn *title = [[NSTableColumn alloc] initWithIdentifier:@"title"];
    title.width = 280;
    [self.table addTableColumn:done];
    [self.table addTableColumn:title];
    self.table.headerView = nil;
    self.table.rowHeight = 24;
    self.table.usesAlternatingRowBackgroundColors = YES;
    self.table.dataSource = self;
    self.table.delegate = self;
    NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(20, 60, 320, 186)];
    scroll.hasVerticalScroller = YES;
    scroll.documentView = self.table;
    scroll.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    [content addSubview:scroll];

    self.removeButton = [NSButton buttonWithTitle:@"Remove Done" target:self action:@selector(removeDone:)];
    self.removeButton.frame = NSMakeRect(20, 16, 120, 28);
    [content addSubview:self.removeButton];
    self.status = [NSTextField labelWithString:@""];
    self.status.frame = NSMakeRect(150, 20, 190, 20);
    self.status.alignment = NSTextAlignmentRight;
    self.status.autoresizingMask = NSViewWidthSizable;
    [content addSubview:self.status];

    [self.window setFrameAutosaveName:@"Checklist"];
    printf("Checklist: %lu items kept from the last time, content %.0f x %.0f\n", (unsigned long)self.items.count,
           content.frame.size.width, content.frame.size.height);
    for (NSDictionary *item in self.items) printf("  [%s] %s\n", [item[@"done"] boolValue] ? "x" : " ", [item[@"title"] UTF8String]);
    [self.table reloadData];
    [self changed];
    [self.window makeKeyAndOrderFront:nil];
    [self.window makeFirstResponder:self.field];
}

- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)app {
    return YES;
}

- (void)applicationWillTerminate:(NSNotification *)n {
    [[NSUserDefaults standardUserDefaults] synchronize];
    printf("quitting with %lu items\n", (unsigned long)self.items.count);
}

@end

int main(int argc, const char *argv[]) {
    Checklist *delegate;
    @autoreleasepool {
        delegate = [Checklist new];
        [NSApplication sharedApplication].delegate = delegate;
    }
    return NSApplicationMain(argc, argv);
}
