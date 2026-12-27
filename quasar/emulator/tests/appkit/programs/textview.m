/* AppKit A7d: TextKit 1 - NSTextStorage, NSTextContainer, NSLayoutManager,
 * NSText and NSTextView (docs/FRAMEWORKS.md §7h). The first part uses the
 * classes directly (with the negative cases); the scripted part types,
 * moves with the standard key bindings, deletes, transposes, undoes and
 * redoes, copies and pastes, and selects with clicks, double and triple
 * clicks and a drag; a probe view prints the text views' state. The
 * snapshots (light, then dark) draw the text in the clear colour, so they
 * show the backgrounds, the selection and the insertion point. */
#include <AppKit/AppKit.h>
#include <stdio.h>

static const char *R(NSRect r) {
    static char buf[4][80];
    static int k;
    k = (k + 1) % 4;
    snprintf(buf[k], sizeof buf[k], "(%g %g %g %g)", r.origin.x, r.origin.y, r.size.width, r.size.height);
    return buf[k];
}
static const char *G(NSRange r) {
    static char buf[4][48];
    static int k;
    k = (k + 1) % 4;
    snprintf(buf[k], sizeof buf[k], "(%lu %lu)", (unsigned long)r.location, (unsigned long)r.length);
    return buf[k];
}
/* A string with its newlines and tabs shown. */
static const char *Q(NSString *s) {
    static char buf[4][256];
    static int k;
    k = (k + 1) % 4;
    if (!s) return "nil";
    const char *u = s.UTF8String;
    size_t j = 0;
    for (size_t i = 0; u[i] && j + 3 < sizeof buf[k]; i++) {
        if (u[i] == '\n') {
            buf[k][j++] = '\\';
            buf[k][j++] = 'n';
        } else if (u[i] == '\t') {
            buf[k][j++] = '\\';
            buf[k][j++] = 't';
        } else
            buf[k][j++] = u[i];
    }
    buf[k][j] = 0;
    return buf[k];
}
static void raises(const char *what, void (^b)(void)) {
    @try {
        b();
        printf("%s: no exception\n", what);
    } @catch (NSException *e) {
        printf("%s: %s\n", what, e.name.UTF8String);
    }
}
static NSDictionary *plain(void) { return @{NSFontAttributeName : [NSFont userFontOfSize:12]}; }

/* ---- NSTextStorage ------------------------------------------------------------------------- */

@interface StorageWatcher : NSObject <NSTextStorageDelegate>
@end
@implementation StorageWatcher
- (void)textStorage:(NSTextStorage *)ts willProcessEditing:(NSTextStorageEditActions)m range:(NSRange)r changeInLength:(NSInteger)d {
    printf("  will process: mask %lu range %s delta %ld\n", (unsigned long)m, G(r), (long)d);
}
- (void)textStorage:(NSTextStorage *)ts didProcessEditing:(NSTextStorageEditActions)m range:(NSRange)r changeInLength:(NSInteger)d {
    printf("  did process: mask %lu range %s delta %ld (text \"%s\")\n", (unsigned long)m, G(r), (long)d, Q(ts.string));
}
@end

static void storage(void) {
    printf("== NSTextStorage\n");
    NSTextStorage *ts = [[NSTextStorage alloc] initWithString:@"Hello" attributes:plain()];
    StorageWatcher *w = [StorageWatcher new];
    ts.delegate = w;
    id obs = [NSNotificationCenter.defaultCenter addObserverForName:NSTextStorageDidProcessEditingNotification object:ts queue:nil
                                                         usingBlock:^(NSNotification *n) { printf("  notification %s\n", n.name.UTF8String); }];
    printf("is a mutable attributed string %d, length %lu, mask %lu, edited range %s\n", [ts isKindOfClass:NSMutableAttributedString.class],
           (unsigned long)ts.length, (unsigned long)ts.editedMask, G(ts.editedRange));
    printf("append:\n");
    [ts appendAttributedString:[[NSAttributedString alloc] initWithString:@" world" attributes:plain()]];
    printf("replace:\n");
    [ts replaceCharactersInRange:NSMakeRange(0, 5) withString:@"Goodbye"];
    printf("attribute:\n");
    [ts addAttribute:NSForegroundColorAttributeName value:NSColor.redColor range:NSMakeRange(0, 4)];
    printf("nested editing (two changes, processed once):\n");
    [ts beginEditing];
    [ts beginEditing];
    [ts deleteCharactersInRange:NSMakeRange(0, 4)];
    [ts endEditing];
    printf("  inner end: mask %lu range %s delta %ld\n", (unsigned long)ts.editedMask, G(ts.editedRange), (long)ts.changeInLength);
    [ts insertAttributedString:[[NSAttributedString alloc] initWithString:@">> " attributes:plain()] atIndex:0];
    [ts endEditing];
    printf("after: mask %lu\n", (unsigned long)ts.editedMask);
    raises("unbalanced endEditing", ^{ [ts endEditing]; });
    raises("addLayoutManager: with a string", ^{ [ts addLayoutManager:(NSLayoutManager *)@"x"]; });
    [NSNotificationCenter.defaultCenter removeObserver:obs];
}

/* ---- NSTextContainer and NSLayoutManager ------------------------------------------------- */

static void layout(void) {
    printf("== NSTextContainer\n");
    NSTextContainer *c0 = [NSTextContainer new];
    printf("init: size (%g %g), padding %g, tracks %d %d, layout manager %d\n", c0.size.width, c0.size.height, c0.lineFragmentPadding,
           c0.widthTracksTextView, c0.heightTracksTextView, c0.layoutManager == nil);

    printf("== NSLayoutManager\n");
    NSTextStorage *ts = [[NSTextStorage alloc] initWithString:@"Hello world\nSecond line" attributes:plain()];
    NSLayoutManager *lm = [NSLayoutManager new];
    NSTextContainer *tc = [[NSTextContainer alloc] initWithSize:NSMakeSize(300, 1000)];
    [lm addTextContainer:tc];
    [ts addLayoutManager:lm];
    printf("storage %d, containers %lu, container's manager %d, storage's managers %lu\n", lm.textStorage == ts,
           (unsigned long)lm.textContainers.count, tc.layoutManager == lm, (unsigned long)ts.layoutManagers.count);
    printf("glyphs %lu, range %s, used %s\n", (unsigned long)lm.numberOfGlyphs, G([lm glyphRangeForTextContainer:tc]),
           R([lm usedRectForTextContainer:tc]));
    NSRange eff;
    NSRect f0 = [lm lineFragmentRectForGlyphAtIndex:0 effectiveRange:&eff];
    printf("line 0: %s %s, used %s\n", R(f0), G(eff), R([lm lineFragmentUsedRectForGlyphAtIndex:0 effectiveRange:NULL]));
    NSRect f1 = [lm lineFragmentRectForGlyphAtIndex:13 effectiveRange:&eff];
    printf("line 1: %s %s\n", R(f1), G(eff));
    printf("extra fragment %s (none: no final newline)\n", R(lm.extraLineFragmentRect));
    NSPoint loc = [lm locationForGlyphAtIndex:6];
    printf("glyph 6 at (%g %g); container %d\n", loc.x, loc.y, [lm textContainerForGlyphAtIndex:6 effectiveRange:NULL] == tc);
    CGFloat frac = -1;
    NSUInteger g = [lm glyphIndexForPoint:NSMakePoint(loc.x + 1, f0.size.height / 2) inTextContainer:tc fractionOfDistanceThroughGlyph:&frac];
    printf("glyph at that point %lu, fraction in (0 1) %d\n", (unsigned long)g, frac > 0 && frac < 1);
    printf("character at the far right of line 0: %lu (before the newline)\n",
           (unsigned long)[lm characterIndexForPoint:NSMakePoint(290, f0.size.height / 2) inTextContainer:tc fractionOfDistanceBetweenInsertionPoints:NULL]);
    printf("character below the text: %lu\n", (unsigned long)[lm characterIndexForPoint:NSMakePoint(5, 500) inTextContainer:tc fractionOfDistanceBetweenInsertionPoints:NULL]);
    NSRect br = [lm boundingRectForGlyphRange:NSMakeRange(6, 10) inTextContainer:tc];
    printf("bounding rect of 6..16 spans both lines %d, from x %d\n", br.size.height == f0.size.height + f1.size.height, br.origin.x <= 5.5);
    printf("indices: %lu %lu %s\n", (unsigned long)[lm characterIndexForGlyphAtIndex:7], (unsigned long)[lm glyphIndexForCharacterAtIndex:7],
           G([lm glyphRangeForCharacterRange:NSMakeRange(2, 3) actualCharacterRange:NULL]));
    printf("default line height %d\n", [lm defaultLineHeightForFont:[NSFont userFontOfSize:12]] == f0.size.height);

    printf("a final newline makes an extra fragment:\n");
    [ts appendAttributedString:[[NSAttributedString alloc] initWithString:@"\n" attributes:plain()]];
    NSRect ex = lm.extraLineFragmentRect;
    printf("extra fragment at the bottom %d, as wide as the container %d, container %d\n", ex.origin.y == f1.origin.y + f1.size.height,
           ex.size.width == 300, lm.extraLineFragmentTextContainer == tc);
    printf("narrow container (wrapping):\n");
    tc.size = NSMakeSize(60, 1000);
    NSUInteger lines = 0;
    for (NSUInteger i = 0; i < lm.numberOfGlyphs; lines++) {
        [lm lineFragmentRectForGlyphAtIndex:i effectiveRange:&eff];
        i = NSMaxRange(eff);
    }
    printf("  %lu line fragments, used width <= 60 %d\n", (unsigned long)lines, [lm usedRectForTextContainer:tc].size.width <= 60);
    printf("padding 0:\n");
    tc.lineFragmentPadding = 0;
    printf("  glyph 0 at x %g\n", [lm locationForGlyphAtIndex:0].x);
    printf("both paddings count against the width:\n");
    NSTextStorage *one = [[NSTextStorage alloc] initWithString:@"Hello world" attributes:plain()];
    NSLayoutManager *lm1 = [NSLayoutManager new];
    NSTextContainer *tc1 = [[NSTextContainer alloc] initWithSize:NSMakeSize(1000, 1000)];
    [lm1 addTextContainer:tc1];
    [one addLayoutManager:lm1];
    CGFloat w1 = [lm1 usedRectForTextContainer:tc1].size.width;
    tc1.size = NSMakeSize(w1 - 2, 1000);
    [lm1 lineFragmentRectForGlyphAtIndex:0 effectiveRange:&eff];
    printf("  two points too narrow: the first line ends at %lu (wrapped %d)\n", (unsigned long)NSMaxRange(eff), NSMaxRange(eff) < 11);
    tc1.size = NSMakeSize(w1, 1000);
    [lm1 lineFragmentRectForGlyphAtIndex:0 effectiveRange:&eff];
    printf("  wide enough: one line %d\n", NSMaxRange(eff) == 11);
    raises("line fragment beyond the glyphs", ^{ [lm lineFragmentRectForGlyphAtIndex:500 effectiveRange:NULL]; });
    raises("insert a string as a container", ^{ [lm insertTextContainer:(NSTextContainer *)@"x" atIndex:0]; });
    raises("insert a container beyond the end", ^{ [lm insertTextContainer:[NSTextContainer new] atIndex:5]; });
    NSTextContainer *other = [NSTextContainer new];
    printf("a second container gets no text: %s\n", G(([lm addTextContainer:other], [lm glyphRangeForTextContainer:other])));
    [lm removeTextContainerAtIndex:1];
    printf("removed: containers %lu, its manager nil %d\n", (unsigned long)lm.textContainers.count, other.layoutManager == nil);
    [ts removeLayoutManager:lm];
    printf("removed from the storage: storage nil %d, glyphs %lu\n", lm.textStorage == nil, (unsigned long)lm.numberOfGlyphs);
}

/* ---- NSTextView, programmatically --------------------------------------------------------- */

@interface Refuser : NSObject <NSTextViewDelegate>
@property int calls;
@end
@implementation Refuser
- (BOOL)textView:(NSTextView *)tv shouldChangeTextInRange:(NSRange)r replacementString:(NSString *)s {
    self.calls++;
    printf("  delegate asked: %s with \"%s\"\n", G(r), Q(s));
    return ![s isEqualToString:@"!"];
}
- (void)textDidBeginEditing:(NSNotification *)n { printf("  began editing\n"); }
- (void)textDidChange:(NSNotification *)n { printf("  changed: \"%s\"\n", Q([n.object string])); }
- (BOOL)textView:(NSTextView *)tv doCommandBySelector:(SEL)s {
    if (s == @selector(insertTab:)) {
        printf("  delegate took %s\n", sel_getName(s));
        return YES;
    }
    return NO;
}
@end

static void textview(void) {
    printf("== NSTextView\n");
    NSTextView *tv = [[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, 200, 100)];
    NSTextContainer *tc = tv.textContainer;
    printf("network: container %d, manager %d, storage %d, first text view %d\n", tc.textView == tv, tv.layoutManager == tc.layoutManager,
           tv.textStorage == tv.layoutManager.textStorage, tv.layoutManager.firstTextView == tv);
    printf("defaults: editable %d selectable %d rich %d draws %d undo %d vres %d hres %d flipped %d\n", tv.editable, tv.selectable, tv.richText,
           tv.drawsBackground, tv.allowsUndo, tv.verticallyResizable, tv.horizontallyResizable, tv.isFlipped);
    printf("min (%g %g), container (%g x big %d), tracks width %d, inset (%g %g), origin (%g %g)\n", tv.minSize.width, tv.minSize.height,
           tc.size.width, tc.size.height >= 1e6, tc.widthTracksTextView, tv.textContainerInset.width, tv.textContainerInset.height,
           tv.textContainerOrigin.x, tv.textContainerOrigin.y);
    printf("font %s %g, typing attributes %lu\n", tv.font.fontName.UTF8String, tv.font.pointSize, (unsigned long)tv.typingAttributes.count);
    tv.string = @"one two three";
    printf("string \"%s\", selection %s, frame %s\n", Q(tv.string), G(tv.selectedRange), R(tv.frame));
    tv.string = @"a\nb\nc\nd\ne\nf\ng\nh\ni\nj";
    CGFloat line = [tv.layoutManager defaultLineHeightForFont:tv.font];
    printf("ten lines: the frame follows %d\n", tv.frame.size.height == 10 * line);
    tv.verticallyResizable = NO;
    tv.string = @"x";
    printf("not resizable: height stays %g\n", tv.frame.size.height);
    tv.verticallyResizable = YES;
    tv.minSize = NSMakeSize(0, 0);
    [tv sizeToFit];
    printf("min 0, sized to fit: %g lines\n", tv.frame.size.height / line);
    tv.horizontallyResizable = YES;
    tc.widthTracksTextView = NO;
    tc.size = NSMakeSize(1e7, 1e7);
    tv.string = @"wide";
    printf("horizontally resizable: width = used + 0 inset %d\n", tv.frame.size.width == [tv.layoutManager usedRectForTextContainer:tc].size.width);
    tv.horizontallyResizable = NO;
    tc.widthTracksTextView = YES;
    tv.frame = NSMakeRect(0, 0, 200, 100);
    printf("width follows the frame again: container width %g\n", tc.size.width);
    tv.textContainerInset = NSMakeSize(4, 6);
    printf("inset (4 6): container width %g, origin (%g %g)\n", tc.size.width, tv.textContainerOrigin.x, tv.textContainerOrigin.y);

    tv.string = @"the quick brown fox jumps over the lazy dog and keeps running far away";
    printf("a long line wraps in the 192-point container: %d lines\n", (int)(([tv.layoutManager usedRectForTextContainer:tc].size.height + 0.5) / line));
    NSScrollView *sv = [NSTextView scrollableTextView];
    sv.frame = NSMakeRect(0, 0, 200, 100);
    NSTextView *inside = (NSTextView *)sv.documentView;
    CGFloat before = inside.frame.size.width;
    sv.frame = NSMakeRect(0, 0, 300, 100);
    printf("scrollable text view: width %g, after the scroll view grows %g (its autoresizing mask %lu)\n", before, inside.frame.size.width,
           (unsigned long)inside.autoresizingMask);
    NSScrollView *plainScroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, 0, 200, 100)];
    NSTextView *fixed = [[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, 50, 20)];
    plainScroll.documentView = fixed;
    printf("a text view without the mask in a clip view: %s (its width kept, the clip view's height)\n", R(fixed.frame));
    printf("attributes:\n");
    tv.string = @"abc def";
    [tv setTextColor:NSColor.blueColor range:NSMakeRange(0, 3)];
    tv.selectedRange = NSMakeRange(5, 0);
    printf("  colour at 5 blue %d; at 1 blue %d\n", [tv.textColor isEqual:NSColor.blueColor],
           [[tv.textStorage attribute:NSForegroundColorAttributeName atIndex:1 effectiveRange:NULL] isEqual:NSColor.blueColor]);
    tv.richText = NO;
    [tv setFont:[NSFont userFontOfSize:20] range:NSMakeRange(0, 1)];
    printf("  plain text: a ranged font applies to all %d\n", [[tv.textStorage attribute:NSFontAttributeName atIndex:6 effectiveRange:NULL] pointSize] == 20);
    tv.richText = YES;
    tv.font = [NSFont userFontOfSize:12];
    tv.alignment = NSTextAlignmentCenter;
    printf("  alignment %ld, typing paragraph style centred %d\n", (long)tv.alignment,
           [tv.typingAttributes[NSParagraphStyleAttributeName] alignment] == NSTextAlignmentCenter);
    tv.alignment = NSTextAlignmentLeft;

    printf("selection and editing commands:\n");
    tv.string = @"one two three\nfour five";
    tv.selectedRange = NSMakeRange(0, 0);
    [tv moveWordForward:nil];
    printf("  word forward %s\n", G(tv.selectedRange));
    [tv moveWordForwardAndModifySelection:nil];
    printf("  extend by a word %s\n", G(tv.selectedRange));
    [tv moveRight:nil];
    printf("  right collapses to the end %s\n", G(tv.selectedRange));
    [tv moveToEndOfParagraph:nil];
    printf("  paragraph end %s\n", G(tv.selectedRange));
    [tv moveDown:nil];
    printf("  down (the second paragraph is shorter) %s\n", G(tv.selectedRange));
    [tv moveToBeginningOfLine:nil];
    [tv moveToEndOfLineAndModifySelection:nil];
    printf("  line selected %s\n", G(tv.selectedRange));
    [tv moveToBeginningOfDocumentAndModifySelection:nil];
    printf("  extended to the start %s\n", G(tv.selectedRange));
    [tv selectWord:nil];
    printf("  selectWord %s\n", G(tv.selectedRange));
    tv.selectedRange = NSMakeRange(4, 0);
    [tv selectParagraph:nil];
    printf("  selectParagraph %s\n", G(tv.selectedRange));
    tv.selectedRange = NSMakeRange(7, 0);
    [tv deleteWordBackward:nil];
    printf("  delete a word back: \"%s\" %s\n", Q(tv.string), G(tv.selectedRange));
    [tv insertText:@"2"];
    [tv transpose:nil];
    printf("  insert and transpose: \"%s\" %s\n", Q(tv.string), G(tv.selectedRange));
    [tv moveToEndOfDocument:nil];
    [tv insertNewline:nil];
    [tv insertText:[[NSAttributedString alloc] initWithString:@"six"]];
    [tv deleteToBeginningOfParagraph:nil];
    printf("  newline, attributed insert, delete to the paragraph start: \"%s\"\n", Q(tv.string));
    tv.selectedRange = NSMakeRange(0, 0);
    [tv deleteToEndOfParagraph:nil];
    [tv deleteToEndOfParagraph:nil];
    printf("  ^K twice (the line, then its newline): \"%s\"\n", Q(tv.string));
    [tv replaceCharactersInRange:NSMakeRange(0, 4) withString:@"FOUR"];
    printf("  replaceCharactersInRange: \"%s\"\n", Q(tv.string));
    printf("  insertion index right of the first line (inset 4 6): %lu\n",
           (unsigned long)[tv characterIndexForInsertionAtPoint:NSMakePoint(1000, 6 + line / 2)]);
    tv.string = @"long line here\nab\nlong line here";
    tv.selectedRange = NSMakeRange(14, 0);
    [tv moveDown:nil];
    NSRange mid = tv.selectedRange;
    [tv moveDown:nil];
    printf("  down twice through a short line: %s then %s (the column kept)\n", G(mid), G(tv.selectedRange));
    tv.string = @"the quick brown fox jumps over the lazy dog and keeps running far away";
    tv.selectedRange = NSMakeRange(0, 0);
    [tv moveToEndOfLine:nil];
    NSRange wrapEnd;
    [tv.layoutManager lineFragmentRectForGlyphAtIndex:0 effectiveRange:&wrapEnd];
    printf("  end of a wrapped line: %s, before the space it broke at %d\n", G(tv.selectedRange),
           tv.selectedRange.location == NSMaxRange(wrapEnd) - 1 && [tv.string characterAtIndex:tv.selectedRange.location] == ' ');
    tv.string = @"one two three";
    tv.selectedRange = NSMakeRange(8, 0);
    [tv moveWordBackward:nil];
    printf("  a word back from after a space: %s\n", G(tv.selectedRange));
    tv.string = @"abc";
    [tv setTextColor:NSColor.redColor range:NSMakeRange(0, 1)];
    tv.selectedRange = NSMakeRange(1, 0);
    [tv insertText:@"X"];
    printf("  typed after a red a: \"%s\", X red %d, c red %d\n", Q(tv.string),
           [[tv.textStorage attribute:NSForegroundColorAttributeName atIndex:1 effectiveRange:NULL] isEqual:NSColor.redColor],
           [[tv.textStorage attribute:NSForegroundColorAttributeName atIndex:3 effectiveRange:NULL] isEqual:NSColor.redColor]);
    tv.string = @"ab\ncd\n";
    tv.selectedRange = NSMakeRange(6, 0);
    [tv moveUp:nil];
    printf("  up from the extra line fragment at the end: %s\n", G(tv.selectedRange));
    raises("setSelectedRange: beyond", ^{ tv.selectedRange = NSMakeRange(3, 50); });
    raises("replaceCharactersInRange: beyond", ^{ [tv replaceCharactersInRange:NSMakeRange(40, 1) withString:@""]; });

    printf("the delegate:\n");
    Refuser *d = [Refuser new];
    tv.delegate = d;
    tv.string = @"ab";
    tv.selectedRange = NSMakeRange(2, 0);
    [tv insertText:@"c"];
    [tv insertText:@"!"];
    printf("  refused \"!\": \"%s\" (%d asks)\n", Q(tv.string), d.calls);
    [tv doCommandBySelector:@selector(insertTab:)];
    [tv doCommandBySelector:@selector(insertNewline:)];
    printf("  tab taken by the delegate, newline done: \"%s\"\n", Q(tv.string));
    tv.delegate = nil;
    tv.editable = NO;
    printf("not editable: shouldChange %d, selectable %d\n", [tv shouldChangeTextInRange:NSMakeRange(0, 0) replacementString:@"x"], tv.selectable);
    [tv insertText:@"x"];
    printf("  insertText: ignored: \"%s\"\n", Q(tv.string));
    tv.selectable = NO;
    printf("not selectable: accepts first responder %d\n", tv.acceptsFirstResponder);
}

/* ---- undo ------------------------------------------------------------------------------------ */

@interface UndoOwner : NSObject <NSWindowDelegate>
@property (strong) NSUndoManager *um;
@end
@implementation UndoOwner
- (NSUndoManager *)windowWillReturnUndoManager:(NSWindow *)w { return self.um; }
@end

static void undo(void) {
    printf("== undo\n");
    NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 200, 100) styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered
                                                  defer:NO];
    NSTextView *tv = [[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, 200, 100)];
    [w.contentView addSubview:tv];
    NSUndoManager *um = w.undoManager;
    printf("window's undo manager %d, the same each time %d, the text view's %d\n", um != nil, um == w.undoManager, tv.undoManager == um);
    printf("allowsUndo NO: nothing registered %d\n", ([tv insertText:@"x"], !um.canUndo));
    tv.allowsUndo = YES;
    tv.string = @"";
    um.groupsByEvent = NO;
    for (NSString *s in @[ @"a", @"b", @"c" ]) {
        [um beginUndoGrouping];
        [tv insertText:s];
        [um endUndoGrouping];
    }
    [um beginUndoGrouping];
    [tv deleteBackward:nil];
    [um endUndoGrouping];
    printf("typed abc, deleted c: \"%s\", undo name \"%s\"\n", Q(tv.string), um.undoActionName.UTF8String);
    [um undo];
    printf("undo: \"%s\" %s\n", Q(tv.string), G(tv.selectedRange));
    [um undo];
    printf("undo (the typing, one action): \"%s\" %s, can undo %d\n", Q(tv.string), G(tv.selectedRange), um.canUndo);
    [um redo];
    printf("redo: \"%s\" %s\n", Q(tv.string), G(tv.selectedRange));
    [um beginUndoGrouping];
    tv.selectedRange = NSMakeRange(1, 1);
    [tv insertText:@"XY"];
    [um endUndoGrouping];
    [um beginUndoGrouping];
    [tv insertText:@"Z"];
    [um endUndoGrouping];
    printf("replaced b with XY then Z: \"%s\"\n", Q(tv.string));
    [um undo];
    printf("undo: \"%s\"\n", Q(tv.string));
    printf("the window's undo: %d\n", [w tryToPerform:@selector(undo:) with:nil]);
    printf("after it (the typing of abc undone): \"%s\", can redo %d\n", Q(tv.string), um.canRedo);
    printf("the window's redo: %d\n", [w tryToPerform:@selector(redo:) with:nil]);
    printf("after it: \"%s\"\n", Q(tv.string));
    UndoOwner *o = [UndoOwner new];
    o.um = [NSUndoManager new];
    w.delegate = o;
    printf("the delegate's undo manager: %d\n", tv.undoManager == o.um);
    w.delegate = nil;
    [w close];
}

/* ---- key bindings ------------------------------------------------------------------------------ */

@interface Plain : NSResponder
@end
@implementation Plain
- (void)doCommandBySelector:(SEL)s { printf("  command %s\n", sel_getName(s)); }
- (void)insertText:(id)s { printf("  insert \"%s\"\n", Q(s)); }
@end

static NSEvent *key(NSString *chars, NSString *plainChars, NSEventModifierFlags flags) {
    return [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:flags timestamp:0 windowNumber:0 context:nil characters:chars
           charactersIgnoringModifiers:plainChars isARepeat:NO keyCode:0];
}
static NSString *U(unichar c) { return [NSString stringWithCharacters:&c length:1]; }

static void bindings(void) {
    printf("== interpretKeyEvents:\n");
    Plain *p = [Plain new];
    [p interpretKeyEvents:@[
        key(@"q", @"q", 0), key(U(NSLeftArrowFunctionKey), U(NSLeftArrowFunctionKey), NSEventModifierFlagShift),
        key(U(NSLeftArrowFunctionKey), U(NSLeftArrowFunctionKey), NSEventModifierFlagOption),
        key(U(NSUpArrowFunctionKey), U(NSUpArrowFunctionKey), NSEventModifierFlagCommand | NSEventModifierFlagShift),
        key(U(0x7f), U(0x7f), NSEventModifierFlagOption), key(@"\r", @"\r", 0), key(@"\t", @"\t", NSEventModifierFlagShift),
        key(U(5), @"e", NSEventModifierFlagControl), key(U(20), @"t", NSEventModifierFlagControl), key(U(11), @"k", NSEventModifierFlagControl),
        key(U(NSPageDownFunctionKey), U(NSPageDownFunctionKey), 0), key(@"s", @"s", NSEventModifierFlagCommand), key(U(NSF5FunctionKey), U(NSF5FunctionKey), 0)
    ]];
    printf("NSResponder's insertText: with no next responder beeps; with one it goes on:\n");
    NSResponder *r = [NSResponder new];
    r.nextResponder = p;
    [[NSResponder new] insertText:@"beep"];
    [r insertText:@"on"];
    printf("undoManager of a lone responder nil %d\n", r.undoManager == nil);
}

/* ---- the scripted application ---------------------------------------------------------------- */

@interface Probe : NSView
@property (copy) void (^clicked)(void);
@property (strong) NSColor *color;
@end
@implementation Probe
- (void)drawRect:(NSRect)r {
    [self.color setFill];
    NSRectFill(self.bounds);
}
- (void)mouseDown:(NSEvent *)e {
    if (self.clicked) self.clicked();
}
@end

@interface App : NSObject <NSApplicationDelegate, NSTextViewDelegate>
@property (strong) NSWindow *window;
@property (strong) NSTextView *a;
@property (strong) NSTextView *b;
@property (strong) NSScrollView *scroll;
@property int began, ended, changes, selections;
@end
@implementation App
- (void)textDidBeginEditing:(NSNotification *)n { self.began++; }
- (void)textDidEndEditing:(NSNotification *)n { self.ended++; }
- (void)textDidChange:(NSNotification *)n { self.changes++; }
- (void)textViewDidChangeSelection:(NSNotification *)n { self.selections++; }
- (void)probe {
    printf("probe: a \"%s\" %s; b \"%s\" %s; first %s; began %d ended %d changes %d selections>0 %d; a scrolled to %g, height %g\n", Q(self.a.string),
           G(self.a.selectedRange), Q(self.b.string), G(self.b.selectedRange),
           self.window.firstResponder == self.a ? "a" : (self.window.firstResponder == self.b ? "b" : "other"), self.began, self.ended, self.changes,
           self.selections > 0, self.scroll.contentView.bounds.origin.y, self.a.frame.size.height);
    self.selections = 0;
}
- (void)applicationDidFinishLaunching:(NSNotification *)n {
    self.window = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 320, 240) styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered
                                                  defer:NO];
    NSView *cv = self.window.contentView;
    self.scroll = [NSTextView scrollableTextView];
    self.scroll.frame = NSMakeRect(10, 90, 300, 140);
    self.a = (NSTextView *)self.scroll.documentView;
    self.a.delegate = self;
    self.a.allowsUndo = YES;
    self.a.textColor = NSColor.clearColor;
    [cv addSubview:self.scroll];
    printf("scrollable text view: document %d, vertical scroller %d, text view frame %s (the clip view's width and height)\n",
           [self.a isKindOfClass:NSTextView.class], self.scroll.hasVerticalScroller, R(self.a.frame));
    self.b = [[NSTextView alloc] initWithFrame:NSMakeRect(10, 40, 200, 40)];
    self.b.string = @"alpha beta gamma";
    [self.b.textStorage addAttribute:NSBackgroundColorAttributeName value:NSColor.systemYellowColor range:NSMakeRange(6, 4)];
    self.b.textColor = NSColor.clearColor;
    self.b.backgroundColor = NSColor.systemGreenColor;
    self.b.selectedRange = NSMakeRange(0, 5);
    [cv addSubview:self.b];
    Probe *p = [[Probe alloc] initWithFrame:NSMakeRect(230, 40, 80, 40)];
    p.color = NSColor.systemBlueColor;
    __weak App *me = self;
    p.clicked = ^{ [me probe]; };
    [cv addSubview:p];
    Probe *dark = [[Probe alloc] initWithFrame:NSMakeRect(230, 10, 80, 25)];
    dark.color = NSColor.systemRedColor;
    dark.clicked = ^{
        App *a = me;
        [a probe];
        a.window.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
        [a.window.contentView setNeedsDisplay:YES];
    };
    [cv addSubview:dark];
    [self.window makeKeyAndOrderFront:nil];
}
@end

static App *APP;
int main(int argc, const char *argv[]) {
    @autoreleasepool {
        storage();
        layout();
        textview();
        undo();
        bindings();
        fflush(stdout);
        APP = [App new];
        [NSApplication sharedApplication].delegate = APP;
    }
    return NSApplicationMain(argc, argv);
}
