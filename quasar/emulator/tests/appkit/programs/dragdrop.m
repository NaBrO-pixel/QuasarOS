/* AppKit A8d: drag and drop between views and windows of an application
 * (docs/FRAMEWORKS.md §7i), driven by its AD-10 script.
 *
 * Window A (content 300x200 at screen 100,100): the source (0..100 x
 * 0..100) begins a session at its first drag with two strings; "copy"
 * (150..250 x 0..100) takes strings and asks for Copy or Move (Copy
 * comes first), and has an unregistered subview at 50..90 x 50..90 (a
 * drop there goes to "copy"); "urls" (150..250
 * x 100..200) takes only file URLs; "refuses" (0..100 x 100..200)
 * takes strings and answers None. Window B (content 300x200 at screen
 * 500,100): "move" (0..100 x 0..100) asks for Move and implements only
 * draggingEntered: and performDragOperation: (the defaults: the entered
 * operation stays, prepare says YES), "fails" (100..200 x
 * 0..100) asks for Copy and fails in performDragOperation:, "plain"
 * (200..300 x 0..100) implements no destination method. Window C (content
 * 40x30 at screen 500,100, in front of B) takes nothing: a drop on it,
 * over B's "move", finds no destination. The source
 * allows Copy and Move within the application; after a Move it clears
 * its text. */
#include <AppKit/AppKit.h>
#include <stdio.h>

static const char *S(NSString *s) { return s ? s.UTF8String : "nil"; }
static const char *OP(NSDragOperation op) {
    switch (op) {
        case NSDragOperationNone: return "None";
        case NSDragOperationCopy: return "Copy";
        case NSDragOperationMove: return "Move";
        case NSDragOperationLink: return "Link";
        default: return "other";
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

@interface Source : NSView <NSDraggingSource>
@property (copy) NSString *text;
@property BOOL dragging;
@property int drags;
@end
@implementation Source
- (BOOL)acceptsFirstMouse:(NSEvent *)e { return YES; }
- (void)mouseDown:(NSEvent *)e {
    self.dragging = NO;
    printf("source: mouse down\n");
}
- (void)mouseDragged:(NSEvent *)e {
    if (self.dragging) {
        printf("source: a drag after the session began\n");
        return;
    }
    self.dragging = YES;
    NSDraggingItem *a = [[NSDraggingItem alloc] initWithPasteboardWriter:self.text];
    a.draggingFrame = NSMakeRect(10, 10, 40, 20);
    NSDraggingItem *b = [[NSDraggingItem alloc] initWithPasteboardWriter:@"second"];
    [b setDraggingFrame:NSMakeRect(10, 40, 40, 20) contents:nil];
    NSDraggingSession *s = [self beginDraggingSessionWithItems:@[ a, b ] event:e source:self];
    printf("source: began, sequence %ld, location (%g %g), pasteboard \"%s\", item frame (%g %g %g %g), item \"%s\"\n",
           (long)s.draggingSequenceNumber, s.draggingLocation.x, s.draggingLocation.y, S([s.draggingPasteboard stringForType:NSPasteboardTypeString]),
           a.draggingFrame.origin.x, a.draggingFrame.origin.y, a.draggingFrame.size.width, a.draggingFrame.size.height, S(a.item));
}
- (void)mouseUp:(NSEvent *)e { printf("source: mouse up (not during a drag)\n"); }
- (NSDragOperation)draggingSession:(NSDraggingSession *)s sourceOperationMaskForDraggingContext:(NSDraggingContext)c {
    self.drags++;
    return c == NSDraggingContextWithinApplication ? NSDragOperationCopy | NSDragOperationMove : NSDragOperationNone;
}
- (void)draggingSession:(NSDraggingSession *)s willBeginAtPoint:(NSPoint)p { printf("source: will begin at (%g %g)\n", p.x, p.y); }
- (void)draggingSession:(NSDraggingSession *)s movedToPoint:(NSPoint)p { printf("source: moved to (%g %g)\n", p.x, p.y); }
- (void)draggingSession:(NSDraggingSession *)s endedAtPoint:(NSPoint)p operation:(NSDragOperation)op {
    printf("source: ended at (%g %g), %s\n", p.x, p.y, OP(op));
    if (op == NSDragOperationMove) self.text = @"";
    self.dragging = NO;
}
@end

@interface Target : NSView
@property (copy) NSString *name;
@property NSDragOperation answer;
@property BOOL performs;
@property (copy) NSString *got;
@end
@implementation Target
- (NSDragOperation)draggingEntered:(id<NSDraggingInfo>)info {
    printf("%s: entered at (%g %g) in window %s, sequence %ld, mask %lu, items %ld, source is a Source %d\n", S(self.name), info.draggingLocation.x,
           info.draggingLocation.y, S(info.draggingDestinationWindow.title), (long)info.draggingSequenceNumber,
           (unsigned long)info.draggingSourceOperationMask, (long)info.numberOfValidItemsForDrop, [info.draggingSource isKindOfClass:[Source class]]);
    return self.answer;
}
- (NSDragOperation)draggingUpdated:(id<NSDraggingInfo>)info {
    printf("%s: updated at (%g %g)\n", S(self.name), info.draggingLocation.x, info.draggingLocation.y);
    return self.answer;
}
- (void)draggingExited:(id<NSDraggingInfo>)info { printf("%s: exited\n", S(self.name)); }
- (BOOL)prepareForDragOperation:(id<NSDraggingInfo>)info {
    printf("%s: prepare\n", S(self.name));
    return YES;
}
- (BOOL)performDragOperation:(id<NSDraggingInfo>)info {
    NSArray *strings = [info.draggingPasteboard readObjectsForClasses:@[ [NSString class] ] options:nil];
    self.got = [info.draggingPasteboard stringForType:NSPasteboardTypeString];
    printf("%s: perform: \"%s\" (%lu strings); %s\n", S(self.name), S(self.got), (unsigned long)strings.count, self.performs ? "YES" : "NO");
    return self.performs;
}
- (void)concludeDragOperation:(id<NSDraggingInfo>)info { printf("%s: conclude\n", S(self.name)); }
- (void)draggingEnded:(id<NSDraggingInfo>)info { printf("%s: ended\n", S(self.name)); }
@end

/* A destination with only the two methods it needs. */
@interface Bare : NSView
@end
@implementation Bare
- (NSDragOperation)draggingEntered:(id<NSDraggingInfo>)info {
    printf("move: entered at (%g %g) in window %s\n", info.draggingLocation.x, info.draggingLocation.y, S(info.draggingDestinationWindow.title));
    return NSDragOperationMove | NSDragOperationLink;
}
- (BOOL)performDragOperation:(id<NSDraggingInfo>)info {
    printf("move: perform: \"%s\"\n", S([info.draggingPasteboard stringForType:NSPasteboardTypeString]));
    return YES;
}
@end

static Target *target(NSWindow *w, NSString *name, NSRect r, NSDragOperation answer, BOOL performs, NSArray *types) {
    Target *t = [[Target alloc] initWithFrame:r];
    t.name = name;
    t.answer = answer;
    t.performs = performs;
    [t registerForDraggedTypes:types];
    [w.contentView addSubview:t];
    return t;
}
static NSWindow *window(NSRect r, NSString *title) {
    NSWindow *w = [[NSWindow alloc] initWithContentRect:r styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
    w.title = title;
    return w;
}

@interface App : NSObject <NSApplicationDelegate>
@property (strong) NSWindow *a, *b, *c;
@property (strong) Source *source;
@end
@implementation App
- (void)applicationDidFinishLaunching:(NSNotification *)n {
    self.b = window(NSMakeRect(500, 100, 300, 200), @"B");
    self.a = window(NSMakeRect(100, 100, 300, 200), @"A");
    self.source = [[Source alloc] initWithFrame:NSMakeRect(0, 0, 100, 100)];
    self.source.text = @"hello";
    [self.a.contentView addSubview:self.source];
    Target *copy = target(self.a, @"copy", NSMakeRect(150, 0, 100, 100), NSDragOperationCopy | NSDragOperationMove, YES, @[ NSPasteboardTypeString ]);
    [copy addSubview:[[NSView alloc] initWithFrame:NSMakeRect(50, 50, 40, 40)]];
    target(self.a, @"urls", NSMakeRect(150, 100, 100, 100), NSDragOperationCopy, YES, @[ NSPasteboardTypeFileURL ]);
    target(self.a, @"refuses", NSMakeRect(0, 100, 100, 100), NSDragOperationNone, YES, @[ NSPasteboardTypeString ]);
    Bare *move = [[Bare alloc] initWithFrame:NSMakeRect(0, 0, 100, 100)];
    [move registerForDraggedTypes:@[ NSPasteboardTypeString ]];
    [self.b.contentView addSubview:move];
    target(self.b, @"fails", NSMakeRect(100, 0, 100, 100), NSDragOperationCopy, NO, @[ NSPasteboardTypeString ]);
    NSView *plain = [[NSView alloc] initWithFrame:NSMakeRect(200, 0, 100, 100)];
    [plain registerForDraggedTypes:@[ NSPasteboardTypeString ]];
    [self.b.contentView addSubview:plain];
    [self.b orderFront:nil];
    self.c = window(NSMakeRect(500, 100, 40, 30), @"C");
    [self.c orderFront:nil];
    [self.a makeKeyAndOrderFront:nil];

    [copy registerForDraggedTypes:@[ NSPasteboardTypeString, @"org.quasaros.test" ]];
    printf("copy's types: %s\n", S([copy.registeredDraggedTypes componentsJoinedByString:@","]));
    NSView *v = [NSView new];
    printf("a new view's types: %lu\n", (unsigned long)v.registeredDraggedTypes.count);
    [v registerForDraggedTypes:@[ @"x" ]];
    [v unregisterDraggedTypes];
    printf("after unregister: %lu\n", (unsigned long)v.registeredDraggedTypes.count);
    raises("nil pasteboard writer", ^{ (void)[[NSDraggingItem alloc] initWithPasteboardWriter:(id)nil]; });
    NSEvent *e = [NSEvent mouseEventWithType:NSEventTypeLeftMouseDragged location:NSMakePoint(5, 5) modifierFlags:0 timestamp:0
                                windowNumber:self.a.windowNumber context:nil eventNumber:0 clickCount:1 pressure:1];
    NSDraggingItem *item = [[NSDraggingItem alloc] initWithPasteboardWriter:@"x"];
    raises("no items", ^{ [self.source beginDraggingSessionWithItems:@[] event:e source:self.source]; });
    raises("nil source", ^{ [self.source beginDraggingSessionWithItems:@[ item ] event:e source:(id)nil]; });
    raises("a view without a window", ^{ [v beginDraggingSessionWithItems:@[ item ] event:e source:self.source]; });
}
- (void)applicationWillTerminate:(NSNotification *)n {
    printf("source text at the end \"%s\", mask asked %d times\n", S(self.source.text), self.source.drags);
}
@end

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        static App *app;
        app = [App new];
        [NSApplication sharedApplication].delegate = app;
    }
    return NSApplicationMain(argc, argv);
}
