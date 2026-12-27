/* AppKit A8c: a document-based application (docs/FRAMEWORKS.md §7i).
 * tests/appkit/run.sh builds it into Notes.app, whose Info.plist names
 * the document types (first Viewer: .nview, a class that does not
 * exist, in the Viewer role; then Note: .note and .txt, NoteDocument, an
 * Editor), and runs it with HOME set to a fresh
 * directory (the file panels start there). The script creates, edits,
 * saves, closes (answering the "save changes" sheet each way), reopens,
 * reverts and saves as; the "checks" probe tests the API directly,
 * negative cases included.
 *
 * A document's window (300x120) has the probes edit, undo, save, close,
 * control (bottom row: makes the control window key) and revert, save
 * as, save to, report (top row); the control window (240x60) has new,
 * open, report and checks. */
#include <AppKit/AppKit.h>
#include <objc/runtime.h>
#include <stdio.h>

static NSString *HOME;
static const char *S(NSString *s) { return s ? s.UTF8String : "nil"; }
static const char *C(Class c) { return c ? class_getName(c) : "nil"; }
static const char *F(NSString *name) {
    NSString *s = [NSString stringWithContentsOfFile:[HOME stringByAppendingPathComponent:name] encoding:NSUTF8StringEncoding error:NULL];
    return s ? [NSString stringWithFormat:@"\"%@\"", s].UTF8String : "(none)";
}
static void raises(const char *what, void (^b)(void)) {
    @try {
        b();
        printf("%s: no exception\n", what);
    } @catch (NSException *e) {
        printf("%s: %s\n", what, e.name.UTF8String);
    }
}

@interface Probe : NSView
@property (copy) void (^clicked)(void);
@end
@implementation Probe
- (void)drawRect:(NSRect)r {
    [NSColor.systemBlueColor setFill];
    NSRectFill(NSInsetRect(self.bounds, 2, 2));
}
- (BOOL)acceptsFirstMouse:(NSEvent *)e { return YES; }
- (void)mouseDown:(NSEvent *)e {
    if (self.clicked) self.clicked();
}
@end
static void probe(NSWindow *w, NSRect r, void (^b)(void)) {
    Probe *p = [[Probe alloc] initWithFrame:r];
    p.clicked = b;
    [w.contentView addSubview:p];
}

static NSWindow *CONTROL;
@interface NoteDocument : NSDocument
@property (strong) NSMutableString *text;
@end
@implementation NoteDocument
- (instancetype)init {
    if ((self = [super init])) self.text = [NSMutableString string];
    return self;
}
- (BOOL)readFromData:(NSData *)data ofType:(NSString *)type error:(NSError **)err {
    NSString *s = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    if (!s || [s hasPrefix:@"BAD"]) {
        if (err) *err = [NSError errorWithDomain:NSCocoaErrorDomain code:259 userInfo:@{NSLocalizedDescriptionKey : @"Not a note."}];
        return NO;
    }
    self.text = [s mutableCopy];
    return YES;
}
- (NSData *)dataOfType:(NSString *)type error:(NSError **)err {
    if ([self.text containsString:@"unsavable"]) {
        if (err) *err = [NSError errorWithDomain:NSCocoaErrorDomain code:512 userInfo:@{NSLocalizedDescriptionKey : @"This note cannot be saved."}];
        return nil;
    }
    return [self.text dataUsingEncoding:NSUTF8StringEncoding];
}
- (void)setTextUndoably:(NSString *)t {
    [self.undoManager registerUndoWithTarget:self selector:@selector(setTextUndoably:) object:[self.text copy]];
    self.text = [t mutableCopy];
}
- (void)report {
    NSWindow *w = ((NSWindowController *)self.windowControllers.firstObject).window;
    printf("  %s: text \"%s\", edited %d, file %s, type %s, window \"%s\" edited %d, current %d\n", S(self.displayName), S(self.text),
           self.documentEdited, S(self.fileURL.lastPathComponent), S(self.fileType), S(w.title), w.documentEdited,
           NSDocumentController.sharedDocumentController.currentDocument == self);
}
- (void)makeWindowControllers {
    NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(300, 200, 300, 120)
                                              styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskResizable
                                                backing:NSBackingStoreBuffered
                                                  defer:NO];
    w.releasedWhenClosed = NO;
    NSWindowController *wc = [[NSWindowController alloc] initWithWindow:w];
    [self addWindowController:wc];
    __weak NoteDocument *me = self;
    __weak NSWindow *ww = w;
    probe(w, NSMakeRect(0, 0, 60, 60), ^{
        [me setTextUndoably:[me.text stringByAppendingString:@" one"]];
        printf("edit: \"%s\"\n", S(me.text));
    });
    probe(w, NSMakeRect(60, 0, 60, 60), ^{
        [me.undoManager undo];
        printf("undo: \"%s\", edited %d\n", S(me.text), me.documentEdited);
    });
    probe(w, NSMakeRect(120, 0, 60, 60), ^{ [NSApp sendAction:@selector(saveDocument:) to:nil from:nil]; });
    probe(w, NSMakeRect(180, 0, 60, 60), ^{ [ww performClose:nil]; });
    probe(w, NSMakeRect(240, 0, 60, 60), ^{ [CONTROL makeKeyAndOrderFront:nil]; });
    probe(w, NSMakeRect(0, 60, 60, 60), ^{ [NSApp sendAction:@selector(revertDocumentToSaved:) to:nil from:nil]; });
    probe(w, NSMakeRect(60, 60, 60, 60), ^{ [NSApp sendAction:@selector(saveDocumentAs:) to:nil from:nil]; });
    probe(w, NSMakeRect(120, 60, 60, 60), ^{ [NSApp sendAction:@selector(saveDocumentTo:) to:nil from:nil]; });
    probe(w, NSMakeRect(180, 60, 60, 60), ^{
        printf("report:\n");
        [me report];
    });
}
@end

@interface App : NSObject <NSApplicationDelegate>
@property (strong) NSWindow *control;
@property BOOL closeAnswer;
@end
@implementation App
- (void)document:(NSDocument *)d shouldClose:(BOOL)ok contextInfo:(void *)info {
    printf("  shouldClose %d, context %s\n", ok, (const char *)info);
}
- (void)report {
    NSDocumentController *dc = NSDocumentController.sharedDocumentController;
    printf("report: %lu documents, current %s, edited %d; files first.note %s, second.txt %s, third.note %s, copy.note %s\n",
           (unsigned long)dc.documents.count, S([dc.currentDocument displayName]), dc.hasEditedDocuments, F(@"first.note"), F(@"second.txt"),
           F(@"third.note"), F(@"copy.note"));
    for (NoteDocument *d in dc.documents) [d report];
}
- (void)checks {
    NSDocumentController *dc = NSDocumentController.sharedDocumentController;
    printf("checks:\n");
    printf("shared: %s, the same %d, a new one is not shared %d\n", C(dc.class), dc == NSDocumentController.sharedDocumentController,
           [NSDocumentController new] != dc);
    printf("class names %s; default type %s\n", S([dc.documentClassNames componentsJoinedByString:@","]), S(dc.defaultType));
    printf("class for Note %s, Viewer %s, Nothing %s\n", C([dc documentClassForType:@"Note"]),
           C([dc documentClassForType:@"Viewer"]), C([dc documentClassForType:@"Nothing"]));
    printf("extensions of Note %s, of Nothing %lu\n", S([[dc fileExtensionsFromType:@"Note"] componentsJoinedByString:@","]),
           (unsigned long)[dc fileExtensionsFromType:@"Nothing"].count);
    NSError *e = nil;
    printf("type for X.NOTE %s, a.nview %s, a.png %s", S([dc typeForContentsOfURL:[NSURL fileURLWithPath:@"/x/X.NOTE"] error:NULL]),
           S([dc typeForContentsOfURL:[NSURL fileURLWithPath:@"/x/a.nview"] error:NULL]),
           S([dc typeForContentsOfURL:[NSURL fileURLWithPath:@"/x/a.png"] error:&e]));
    printf(" (error %s %ld)\n", S(e.domain), (long)e.code);
    e = nil;
    printf("untitled of Nothing %d (error %ld), of Viewer %d\n", [dc makeUntitledDocumentOfType:@"Nothing" error:&e] == nil, (long)e.code,
           [dc makeUntitledDocumentOfType:@"Viewer" error:NULL] == nil);
    NoteDocument *d = [dc makeUntitledDocumentOfType:@"Note" error:NULL];
    printf("an untitled Note: %s, type %s, in the documents %d, controllers %lu\n", C(d.class), S(d.fileType),
           [dc.documents containsObject:d], (unsigned long)d.windowControllers.count);
    [d updateChangeCount:NSChangeDone];
    [d updateChangeCount:NSChangeDone];
    [d updateChangeCount:NSChangeUndone];
    printf("done, done, undone: edited %d;", d.documentEdited);
    [d updateChangeCount:NSChangeUndone];
    printf(" undone: %d;", d.documentEdited);
    [d updateChangeCount:NSChangeUndone];
    printf(" undone again: %d;", d.documentEdited);
    [d updateChangeCount:NSChangeCleared];
    printf(" cleared: %d;", d.documentEdited);
    [d updateChangeCount:NSChangeDone | NSChangeDiscardable];
    printf(" discardable done: %d\n", d.documentEdited);
    d.hasUndoManager = NO;
    printf("no undo manager: %d; again: %d\n", d.undoManager == nil, (d.hasUndoManager = YES, d.undoManager != nil));
    [d updateChangeCount:NSChangeCleared];
    NSUndoManager *u = d.undoManager;
    [u beginUndoGrouping];
    [d setTextUndoably:@"a"];
    [u beginUndoGrouping];
    [d setTextUndoably:@"b"];
    [u endUndoGrouping];
    printf("a nested group closed: edited %d;", d.documentEdited);
    [u endUndoGrouping];
    printf(" the outer group: %d;", d.documentEdited);
    [u undo];
    printf(" undo: %d \"%s\";", d.documentEdited, S(d.text));
    [u redo];
    printf(" redo: %d \"%s\"\n", d.documentEdited, S(d.text));

    __block NSError *got = (NSError *)@"unset";
    [d saveToURL:[NSURL fileURLWithPath:@"/nonexistent/dir/x.note"] ofType:@"Note" forSaveOperation:NSSaveOperation completionHandler:^(NSError *err) { got = err; }];
    printf("save into a missing directory: error %d, file still %s, edited %d\n", got != nil && got != (id)@"unset", S(d.fileURL.path), d.documentEdited);
    NSURL *direct = [NSURL fileURLWithPath:[HOME stringByAppendingPathComponent:@"direct.note"]];
    [d saveToURL:direct ofType:@"Note" forSaveOperation:NSSaveOperation completionHandler:^(NSError *err) { got = err; }];
    printf("save: error nil %d, file %s, edited %d, content %s\n", got == nil, S(d.fileURL.lastPathComponent), d.documentEdited, F(@"direct.note"));
    d.text = [@"other" mutableCopy];
    e = nil;
    printf("save to: %d, file still %s, content %s\n",
           [d saveToURL:[NSURL fileURLWithPath:[HOME stringByAppendingPathComponent:@"to.note"]] ofType:@"Note" forSaveOperation:NSSaveToOperation error:&e],
           S(d.fileURL.lastPathComponent), F(@"to.note"));
    d.text = [@"unsavable" mutableCopy];
    e = nil;
    printf("save with dataOfType: failing: %d, error \"%s\"\n", [d saveToURL:direct ofType:@"Note" forSaveOperation:NSSaveOperation error:&e],
           S(e.localizedDescription));
    [d updateChangeCount:NSChangeDone];
    e = nil;
    printf("revert: %d \"%s\" edited %d\n", [d revertToContentsOfURL:direct ofType:@"Note" error:&e], S(d.text), d.documentEdited);
    [d canCloseDocumentWithDelegate:self shouldCloseSelector:@selector(document:shouldClose:contextInfo:) contextInfo:(void *)"unedited"];
    e = nil;
    printf("read a bad note: %d \"%s\"\n", [d readFromURL:[NSURL fileURLWithPath:[HOME stringByAppendingPathComponent:@"bad.note"]] ofType:@"Note" error:&e],
           S(e.localizedDescription));
    e = nil;
    printf("init with a missing file: %d, error %d\n",
           [[NoteDocument alloc] initWithContentsOfURL:[NSURL fileURLWithPath:@"/nonexistent.note"] ofType:@"Note" error:&e] == nil, e != nil);
    [dc openDocumentWithContentsOfURL:[NSURL fileURLWithPath:[HOME stringByAppendingPathComponent:@"bad.note"]]
                              display:NO
                    completionHandler:^(NSDocument *doc, BOOL already, NSError *err) {
                        printf("open a bad note: %d %d \"%s\"\n", doc == nil, already, S(err.localizedDescription));
                    }];
    NSDocument *open = dc.documents.firstObject;
    [dc openDocumentWithContentsOfURL:open.fileURL
                              display:NO
                    completionHandler:^(NSDocument *doc, BOOL already, NSError *err) {
                        printf("open one already open: the same %d, already %d, error nil %d\n", doc == open, already, err == nil);
                    }];
    NSDocument *plain = [NSDocument new];
    raises("NSDocument's dataOfType:", ^{ [plain dataOfType:@"Note" error:NULL]; });
    raises("NSDocument's readFromData:", ^{ [plain readFromData:[NSData data] ofType:@"Note" error:NULL]; });
    e = nil;
    printf("readFromURL: nil: %d %d; window for sheet nil %d; display name of a document with a name set: ", [plain readFromURL:nil ofType:@"Note" error:&e],
           e != nil, plain.windowForSheet == nil);
    plain.displayName = @"Named";
    printf("%s\n", S(plain.displayName));
    [dc removeDocument:d];
}
- (void)applicationDidFinishLaunching:(NSNotification *)n {
    printf("launched: %lu documents\n", (unsigned long)NSDocumentController.sharedDocumentController.documents.count);
    self.control = [[NSWindow alloc] initWithContentRect:NSMakeRect(20, 20, 240, 60) styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered
                                                   defer:NO];
    self.control.title = @"Control";
    CONTROL = self.control;
    __weak App *me = self;
    probe(self.control, NSMakeRect(0, 0, 60, 60), ^{ [NSApp sendAction:@selector(newDocument:) to:nil from:nil]; });
    probe(self.control, NSMakeRect(60, 0, 60, 60), ^{ [NSApp sendAction:@selector(openDocument:) to:nil from:nil]; });
    probe(self.control, NSMakeRect(120, 0, 60, 60), ^{ [me report]; });
    probe(self.control, NSMakeRect(180, 0, 60, 60), ^{ [me checks]; });
    [self.control orderFront:nil];
}
@end

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        HOME = NSHomeDirectory();
        [@"BAD" writeToFile:[HOME stringByAppendingPathComponent:@"bad.note"] atomically:NO encoding:NSUTF8StringEncoding error:NULL];
        [@"x" writeToFile:[HOME stringByAppendingPathComponent:@"pic.png"] atomically:NO encoding:NSUTF8StringEncoding error:NULL];
        static App *app;
        app = [App new];
        [NSApplication sharedApplication].delegate = app;
    }
    return NSApplicationMain(argc, argv);
}
