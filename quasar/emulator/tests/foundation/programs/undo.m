/* NSUndoManager (docs/FOUNDATION.md F6d): the three ways to register,
 * groups and nesting, undo and redo, grouping by run loop pass, levels,
 * action names and menu titles, disabling, removal, notifications and
 * the refusals. Written for Quasar's tests. */
#import <Foundation/Foundation.h>
#include <stdio.h>

static void expect_raise(const char *what, void (^b)(void)) {
    @try {
        b();
        printf("%s: no exception\n", what);
    } @catch (NSException *e) {
        printf("%s: %s\n", what, e.name.UTF8String);
    }
}

static int doc_deallocs;
@interface Doc : NSObject
@property (strong) NSUndoManager *um;
@property (copy) NSString *title;
@property int count;
@property (strong) NSMutableArray *log;
@end
@implementation Doc
- (instancetype)init {
    self = [super init];
    _log = [NSMutableArray array];
    _title = @"";
    return self;
}
- (void)dealloc { doc_deallocs++; }
/* Undoable through registerUndoWithTarget:selector:object:. */
- (void)setTitleUndoably:(NSString *)t {
    [self.um registerUndoWithTarget:self selector:@selector(setTitleUndoably:) object:self.title];
    [self.um setActionName:@"Title"];
    self.title = t;
}
/* Undoable through prepareWithInvocationTarget:. */
- (void)setCount:(int)c by:(NSString *)who {
    [[self.um prepareWithInvocationTarget:self] setCount:self.count by:@"undo"];
    [self.log addObject:[NSString stringWithFormat:@"%d by %@", c, who]];
    self.count = c;
}
@end

static NSMutableArray *notes;

int main(void) {
    @autoreleasepool {
        NSUndoManager *um = [NSUndoManager new];
        Doc *d = [Doc new];
        d.um = um;
        printf("defaults: groupsByEvent %d, levels %lu, level %ld, canUndo %d, canRedo %d, enabled %d, titles \"%s\" \"%s\"\n", um.groupsByEvent, (unsigned long)um.levelsOfUndo, (long)um.groupingLevel, um.canUndo, um.canRedo, um.isUndoRegistrationEnabled, um.undoMenuItemTitle.UTF8String, um.redoMenuItemTitle.UTF8String);

        /* A selector action, grouped by event: the registration opens a
         * group that undo closes. */
        [d setTitleUndoably:@"One"];
        printf("after a change: title %s, level %ld, canUndo %d, undo name %s, menu %s\n", d.title.UTF8String, (long)um.groupingLevel, um.canUndo, um.undoActionName.UTF8String, um.undoMenuItemTitle.UTF8String);
        [um undo];
        printf("undone: title \"%s\", level %ld, canUndo %d, canRedo %d, redo name %s, menu %s\n", d.title.UTF8String, (long)um.groupingLevel, um.canUndo, um.canRedo, um.redoActionName.UTF8String, um.redoMenuItemTitle.UTF8String);
        [um redo];
        printf("redone: title %s, canUndo %d, canRedo %d, undo name %s\n", d.title.UTF8String, um.canUndo, um.canRedo, um.undoActionName.UTF8String);
        [um undo];
        printf("undone again: title \"%s\"\n", d.title.UTF8String);
        [um removeAllActions];

        /* Explicit groups: several changes undone as one, last first. */
        [um beginUndoGrouping];
        [d setTitleUndoably:@"A"];
        [d setTitleUndoably:@"B"];
        [d setCount:1 by:@"user"];
        [d setCount:2 by:@"user"];
        [um setActionName:@"Edits"];
        [um endUndoGrouping];
        printf("grouped: title %s count %d, level %ld, undo name %s\n", d.title.UTF8String, d.count, (long)um.groupingLevel, um.undoActionName.UTF8String);
        [um undo];
        printf("group undone: title \"%s\" count %d; log %s\n", d.title.UTF8String, d.count, [d.log componentsJoinedByString:@", "].UTF8String);
        [um redo];
        printf("group redone: title %s count %d; redo name \"%s\", undo name %s\n", d.title.UTF8String, d.count, um.redoActionName.UTF8String, um.undoActionName.UTF8String);
        [um undo];
        [d setTitleUndoably:@"New"];
        printf("a new change clears redo: canRedo %d\n", um.canRedo);
        [um undo];
        [um removeAllActions];
        [d.log removeAllObjects];

        /* The redo group keeps the undone group's name. */
        [d setCount:7 by:@"user"];
        [um setActionName:@"Count"];
        [um undo];
        printf("redo name: %s, menu %s\n", um.redoActionName.UTF8String, um.redoMenuItemTitle.UTF8String);
        [um removeAllActions];
        [d.log removeAllObjects];

        /* Nested groups. */
        [um beginUndoGrouping];
        [d setCount:10 by:@"outer"];
        [um beginUndoGrouping];
        [d setCount:11 by:@"inner"];
        printf("nested: level %ld\n", (long)um.groupingLevel);
        expect_raise("undo with nested groups open", ^{ [um undo]; });
        [um endUndoGrouping];
        [d setCount:12 by:@"outer"];
        [um endUndoGrouping];
        [um undo];
        printf("nested undone: count %d; log %s\n", d.count, [d.log componentsJoinedByString:@", "].UTF8String);
        [um removeAllActions];

        /* Block actions; empty groups are dropped. */
        __block int value = 5;
        [um beginUndoGrouping];
        [um endUndoGrouping];
        printf("an empty group: canUndo %d\n", um.canUndo);
        [um beginUndoGrouping];
        [um registerUndoWithTarget:d handler:^(Doc *target) {
            printf("handler: target is d %d, undoing %d\n", target == d, target.um.isUndoing);
            int old = value;
            value = 5;
            [target.um registerUndoWithTarget:target handler:^(id t2) { value = old; }];
        }];
        value = 6;
        [um endUndoGrouping];
        [um undo];
        printf("block undone: %d, canRedo %d\n", value, um.canRedo);
        [um redo];
        printf("block redone: %d\n", value);
        [um removeAllActions];

        /* Levels of undo. */
        um.levelsOfUndo = 2;
        for (int i = 1; i <= 4; i++) {
            [um beginUndoGrouping];
            [d setCount:100 + i by:@"lv"];
            [um endUndoGrouping];
        }
        int undos = 0;
        while (um.canUndo) {
            [um undo];
            undos++;
        }
        printf("levels 2: %d undos, count %d\n", undos, d.count);
        um.levelsOfUndo = 0;
        [um removeAllActions];

        /* Disabling registration. */
        [um disableUndoRegistration];
        [um disableUndoRegistration];
        [d setTitleUndoably:@"Hidden"];
        [um enableUndoRegistration];
        printf("disabled twice, enabled once: enabled %d, canUndo %d\n", um.isUndoRegistrationEnabled, um.canUndo);
        [um enableUndoRegistration];
        printf("enabled: %d\n", um.isUndoRegistrationEnabled);
        expect_raise("an unmatched enable", ^{ [um enableUndoRegistration]; });
        [um removeAllActions];

        /* Removing one target's actions. */
        Doc *other = [Doc new];
        other.um = um;
        [um beginUndoGrouping];
        [d setTitleUndoably:@"d1"];
        [other setTitleUndoably:@"o1"];
        [um endUndoGrouping];
        [um beginUndoGrouping];
        [other setTitleUndoably:@"o2"];
        [um endUndoGrouping];
        [um removeAllActionsWithTarget:other];
        [um undo];
        printf("other's actions removed: d \"%s\", other %s, canUndo %d\n", d.title.UTF8String, other.title.UTF8String, um.canUndo);
        [um removeAllActions];
        [um beginUndoGrouping];
        [um beginUndoGrouping];
        [other setTitleUndoably:@"o3"];
        [um endUndoGrouping];
        [um endUndoGrouping];
        [um removeAllActionsWithTarget:other];
        printf("inside a nested group too: canUndo %d\n", um.canUndo);
        [um removeAllActions];

        /* Grouping by run loop pass. */
        [d setTitleUndoably:@"loop1"];
        [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
        printf("after a run loop pass: level %ld\n", (long)um.groupingLevel);
        [d setTitleUndoably:@"loop2"];
        [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
        [um undo];
        printf("one pass undone: %s\n", d.title.UTF8String);
        [um undo];
        printf("the other: \"%s\"\n", d.title.UTF8String);
        [um removeAllActions];

        /* groupsByEvent off. */
        um.groupsByEvent = NO;
        expect_raise("registration with no group and groupsByEvent off", ^{ [d setTitleUndoably:@"x"]; });
        um.groupsByEvent = YES;
        [um removeAllActions];

        /* Notifications. */
        notes = [NSMutableArray array];
        NSArray *names = @[NSUndoManagerCheckpointNotification, NSUndoManagerWillUndoChangeNotification, NSUndoManagerDidUndoChangeNotification, NSUndoManagerWillRedoChangeNotification, NSUndoManagerDidRedoChangeNotification, NSUndoManagerDidOpenUndoGroupNotification, NSUndoManagerWillCloseUndoGroupNotification, NSUndoManagerDidCloseUndoGroupNotification];
        NSMutableArray *tokens = [NSMutableArray array];
        for (NSString *n in names) {
            [tokens addObject:[[NSNotificationCenter defaultCenter] addObserverForName:n object:um queue:nil usingBlock:^(NSNotification *note) {
                NSString *s = [note.name stringByReplacingOccurrencesOfString:@"NSUndoManager" withString:@""];
                [notes addObject:[s stringByReplacingOccurrencesOfString:@"Notification" withString:@""]];
            }]];
        }
        [um beginUndoGrouping];
        [d setTitleUndoably:@"n"];
        [um endUndoGrouping];
        [um undo];
        [um redo];
        BOOL r = um.canRedo;
        printf("notifications: %s (canRedo %d)\n", [notes componentsJoinedByString:@" "].UTF8String, r);
        for (id t in tokens) [[NSNotificationCenter defaultCenter] removeObserver:t];
        [um removeAllActions];

        /* Menu titles and refusals. */
        printf("titles: %s, %s, %s\n", [um undoMenuTitleForUndoActionName:@"Typing"].UTF8String, [um redoMenuTitleForUndoActionName:@"Typing"].UTF8String, [um undoMenuTitleForUndoActionName:@""].UTF8String);
        expect_raise("an unmatched end", ^{ [um endUndoGrouping]; });
        expect_raise("redo with a group open", ^{
            [um beginUndoGrouping];
            @try {
                [um redo];
            } @finally {
                [um endUndoGrouping];
            }
        });
        expect_raise("a NULL selector", ^{ [um registerUndoWithTarget:d selector:NULL object:nil]; });
        expect_raise("an unknown message with no target prepared", ^{ [(id)um performSelector:@selector(nonesuch)]; });
        printf("undo with nothing to undo: ");
        [um undo];
        printf("level %ld, canUndo %d\n", (long)um.groupingLevel, um.canUndo);

        /* Targets are not retained. */
        @autoreleasepool {
            Doc *t = [Doc new];
            t.um = nil;
            [um beginUndoGrouping];
            [um registerUndoWithTarget:t selector:@selector(setTitle:) object:@"x"];
            [um endUndoGrouping];
            [um removeAllActionsWithTarget:t];
            t = nil;
        }
        printf("an unretained target freed: %d\n", doc_deallocs);
        d.um = nil;
        other.um = nil;
    }
    printf("freed: %d\n", doc_deallocs);
    return 0;
}
