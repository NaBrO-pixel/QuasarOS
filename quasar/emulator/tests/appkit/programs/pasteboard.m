/* NSPasteboard without a window system (docs/APPKIT.md A5): pasteboards
 * by name, change counts, types, strings, data, URLs, and what is
 * refused. Offscreen, the general pasteboard is per process too. */
#import <AppKit/AppKit.h>
#include <stdio.h>

static void show_types(const char *what, NSPasteboard *pb) {
    printf("%s:", what);
    for (NSString *t in pb.types) printf(" %s", t.UTF8String);
    printf("\n");
}

int main(void) {
    @autoreleasepool {
        printf("type names: %s %s %s %s\n", NSPasteboardTypeString.UTF8String, NSPasteboardTypePNG.UTF8String,
               NSPasteboardTypeFileURL.UTF8String, NSPasteboardTypeHTML.UTF8String);
        printf("pasteboard names: %s %s %s\n", NSPasteboardNameGeneral.UTF8String, NSPasteboardNameFind.UTF8String,
               NSPasteboardNameDrag.UTF8String);
        NSPasteboard *g = NSPasteboard.generalPasteboard;
        printf("general is shared: %d, named %s\n", g == NSPasteboard.generalPasteboard, g.name.UTF8String);
        printf("general by name is the same: %d\n", [NSPasteboard pasteboardWithName:NSPasteboardNameGeneral] == g);
        NSPasteboard *u1 = [NSPasteboard pasteboardWithUniqueName];
        NSPasteboard *u2 = [NSPasteboard pasteboardWithUniqueName];
        printf("unique pasteboards differ: %d, names differ: %d\n", u1 != u2, ![u1.name isEqualToString:u2.name]);
        NSPasteboard *f = [NSPasteboard pasteboardWithName:@"com.example.test"];
        printf("named again is the same: %d\n", [NSPasteboard pasteboardWithName:@"com.example.test"] == f);

        // Change counts: each clearContents and declareTypes: counts one.
        NSInteger c0 = f.changeCount;
        NSInteger c1 = [f clearContents];
        NSInteger c2 = [f clearContents];
        printf("clearContents counts: %ld %ld (from %ld)\n", (long)(c1 - c0), (long)(c2 - c0), (long)c0);
        printf("empty: %lu types, string %s\n", (unsigned long)f.types.count, [f stringForType:NSPasteboardTypeString] ? "yes" : "nil");

        // A string, then data of another type.
        printf("setString: %d\n", [f setString:@"héllo, wörld" forType:NSPasteboardTypeString]);
        printf("string: %s\n", [f stringForType:NSPasteboardTypeString].UTF8String);
        NSData *d = [f dataForType:NSPasteboardTypeString];
        printf("as data: %lu bytes (UTF-8)\n", (unsigned long)d.length);
        unsigned char png[8] = {0x89, 'P', 'N', 'G', '\r', '\n', 0x1a, '\n'};
        printf("setData: %d\n", [f setData:[NSData dataWithBytes:png length:8] forType:NSPasteboardTypePNG]);
        printf("adding data does not count: %d\n", f.changeCount == c2);
        show_types("types in order", f);
        printf("PNG back: %lu bytes, equal %d\n", (unsigned long)[f dataForType:NSPasteboardTypePNG].length,
               [[f dataForType:NSPasteboardTypePNG] isEqualToData:[NSData dataWithBytes:png length:8]]);
        printf("available of TIFF, PNG: %s\n",
               [f availableTypeFromArray:@[ NSPasteboardTypeTIFF, NSPasteboardTypePNG ]].UTF8String);
        printf("available of TIFF, HTML: %s\n",
               [f availableTypeFromArray:@[ NSPasteboardTypeTIFF, NSPasteboardTypeHTML ]] ? "found" : "nil");
        printf("a missing type: %s\n", [f dataForType:NSPasteboardTypeRTF] ? "found" : "nil");
        printf("a private type: %d, back %s\n", [f setString:@"private" forType:@"com.example.private"],
               [f stringForType:@"com.example.private"].UTF8String);
        printf("setData of nil removes: %d, then %s\n", [f setData:nil forType:@"com.example.private"],
               [f stringForType:@"com.example.private"] ? "found" : "nil");

        // declareTypes:owner: empties and declares; addTypes: keeps.
        NSInteger c3 = [f declareTypes:@[ NSPasteboardTypeHTML ] owner:nil];
        printf("declareTypes counts: %d; string now %s\n", c3 == c2 + 1, [f stringForType:NSPasteboardTypeString] ? "found" : "nil");
        [f setString:@"<b>x</b>" forType:NSPasteboardTypeHTML];
        NSInteger c4 = [f addTypes:@[ NSPasteboardTypeString ] owner:nil];
        printf("addTypes does not count: %d\n", c4 == c3);
        [f setString:@"x" forType:NSPasteboardTypeString];
        show_types("declared then added", f);

        // Objects: strings and URLs.
        [f clearContents];
        printf("writeObjects: %d\n", [f writeObjects:@[ @"first", [NSURL fileURLWithPath:@"/tmp/a b.txt"] ]]);
        show_types("written", f);
        NSArray *strings = [f readObjectsForClasses:@[ [NSString class] ] options:nil];
        printf("strings: %lu, %s\n", (unsigned long)strings.count, [strings.firstObject UTF8String]);
        NSArray *urls = [f readObjectsForClasses:@[ [NSURL class] ] options:nil];
        printf("URLs: %lu, %s\n", (unsigned long)urls.count, [[urls.firstObject absoluteString] UTF8String]);
        printf("can read a URL: %d; a number: %d\n", [f canReadObjectForClasses:@[ [NSURL class] ] options:nil],
               [f canReadObjectForClasses:@[ [NSNumber class] ] options:nil]);
        printf("numbers: %s\n", [f readObjectsForClasses:@[ [NSNumber class] ] options:nil].count == 0 ? "none" : "some");
        printf("writeObjects of a number: %d\n", [f writeObjects:@[ @42 ]]);
        // Several of a type: the first is the type's; all are read back,
        // until the program sets data itself.
        [f clearContents];
        [f writeObjects:@[ @"one", @"two", [NSURL URLWithString:@"https://example.org/"], @"three" ]];
        NSArray *all = [f readObjectsForClasses:@[ [NSString class], [NSURL class] ] options:nil];
        printf("several: string \"%s\", %lu read: %s\n", [f stringForType:NSPasteboardTypeString].UTF8String, (unsigned long)all.count,
               [[all componentsJoinedByString:@" "] UTF8String]);
        [f setString:@"own" forType:NSPasteboardTypeString];
        printf("after setString: %lu: %s\n", (unsigned long)[f readObjectsForClasses:@[ [NSString class] ] options:nil].count,
               [[f readObjectsForClasses:@[ [NSString class] ] options:nil].firstObject UTF8String]);

        // Each pasteboard is its own.
        [g clearContents];
        [g setString:@"general" forType:NSPasteboardTypeString];
        printf("general: %s; test still: %s\n", [g stringForType:NSPasteboardTypeString].UTF8String,
               [f stringForType:NSPasteboardTypeString].UTF8String);
        printf("nil type: %d\n", [f setString:@"x" forType:(NSString * _Nonnull)nil]);
    }
    return 0;
}
