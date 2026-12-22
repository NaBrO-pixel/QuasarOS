/* NSAttributedString and NSMutableAttributedString (docs/FOUNDATION.md F7c). */
#import <Foundation/Foundation.h>
#include <stdio.h>
#include <objc/runtime.h>

/* One line per run: [loc,len] text {key=value,...} with sorted keys. */
static void dump(const char *label, NSAttributedString *a) {
    printf("%s (%lu):", label, (unsigned long)a.length);
    NSUInteger i = 0;
    while (i < a.length) {
        NSRange r;
        NSDictionary *d = [a attributesAtIndex:i effectiveRange:&r];
        NSMutableArray *kv = [NSMutableArray array];
        for (NSString *k in [d.allKeys sortedArrayUsingSelector:@selector(compare:)]) [kv addObject:[NSString stringWithFormat:@"%@=%@", k, d[k]]];
        printf(" [%lu,%lu \"%s\" {%s}]", (unsigned long)r.location, (unsigned long)r.length,
               [a.string substringWithRange:r].UTF8String, [kv componentsJoinedByString:@","].UTF8String);
        i = NSMaxRange(r);
    }
    printf("\n");
}
static void raises(const char *what, void (^b)(void)) {
    @try {
        b();
        printf("%s: no exception\n", what);
    } @catch (NSException *e) {
        printf("%s: %s\n", what, e.name.UTF8String);
    }
}

int main(void) {
    @autoreleasepool {
        NSAttributedString *plain = [[NSAttributedString alloc] initWithString:@"plain"];
        dump("plain", plain);
        NSAttributedString *empty = [[NSAttributedString alloc] init];
        dump("empty", empty);
        NSAttributedString *bold = [[NSAttributedString alloc] initWithString:@"bold" attributes:@{@"weight": @700}];
        dump("bold", bold);
        printf("string %s, class of copy is the same object %d, mutable copy class %s\n", bold.string.UTF8String,
               [bold copy] == bold, class_getName([[bold mutableCopy] class]));

        NSMutableAttributedString *m = [[NSMutableAttributedString alloc] initWithString:@"Hello, wonderful world"];
        dump("start", m);
        [m addAttribute:@"color" value:@"red" range:NSMakeRange(0, 5)];
        dump("add color 0-5", m);
        [m addAttribute:@"weight" value:@700 range:NSMakeRange(3, 10)];
        dump("add weight 3-13", m);
        [m addAttributes:@{@"color": @"blue", @"size": @12} range:NSMakeRange(7, 9)];
        dump("add color+size 7-16", m);
        [m removeAttribute:@"color" range:NSMakeRange(0, 22)];
        dump("remove color", m);
        [m setAttributes:@{@"size": @12} range:NSMakeRange(0, 7)];
        dump("set size 0-7", m);
        [m setAttributes:nil range:NSMakeRange(16, 6)];
        dump("set nil 16-22", m);
        [m removeAttribute:@"weight" range:NSMakeRange(0, 22)];
        dump("remove weight (joins runs)", m);

        printf("reading:\n");
        NSMutableAttributedString *r = [[NSMutableAttributedString alloc] initWithString:@"aaabbbcccddd"];
        [r addAttribute:@"k" value:@1 range:NSMakeRange(0, 6)];
        [r addAttribute:@"j" value:@2 range:NSMakeRange(3, 6)];
        dump("runs", r);
        NSRange er;
        id v = [r attribute:@"k" atIndex:4 effectiveRange:&er];
        printf("  k at 4: %s over [%lu,%lu]\n", [v description].UTF8String, (unsigned long)er.location, (unsigned long)er.length);
        v = [r attribute:@"k" atIndex:1 effectiveRange:&er];
        printf("  k at 1: %s over [%lu,%lu]\n", [v description].UTF8String, (unsigned long)er.location, (unsigned long)er.length);
        v = [r attribute:@"k" atIndex:9 effectiveRange:&er];
        printf("  k at 9: %s over [%lu,%lu]\n", v ? "value" : "nil", (unsigned long)er.location, (unsigned long)er.length);
        v = [r attribute:@"j" atIndex:0 effectiveRange:NULL];
        printf("  j at 0 (no range): %s\n", v ? "value" : "nil");
        v = [r attribute:@"k" atIndex:4 longestEffectiveRange:&er inRange:NSMakeRange(2, 3)];
        printf("  k at 4 within [2,3]: [%lu,%lu]\n", (unsigned long)er.location, (unsigned long)er.length);
        NSDictionary *d = [r attributesAtIndex:5 longestEffectiveRange:&er inRange:NSMakeRange(4, 8)];
        printf("  attributes at 5 within [4,8]: %lu keys over [%lu,%lu]\n", (unsigned long)d.count, (unsigned long)er.location, (unsigned long)er.length);
        d = [r attributesAtIndex:1 longestEffectiveRange:&er inRange:NSMakeRange(0, 2)];
        printf("  attributes at 1 within [0,2]: [%lu,%lu]\n", (unsigned long)er.location, (unsigned long)er.length);
        d = [r attributesAtIndex:11 effectiveRange:&er];
        printf("  attributes at 11: %lu keys over [%lu,%lu]\n", (unsigned long)d.count, (unsigned long)er.location, (unsigned long)er.length);
        dump("substring 2-9", [r attributedSubstringFromRange:NSMakeRange(2, 7)]);
        dump("substring empty", [r attributedSubstringFromRange:NSMakeRange(12, 0)]);
        printf("  substring class %s\n", class_getName([[r attributedSubstringFromRange:NSMakeRange(0, 1)] class]));

        printf("enumeration:\n");
        [r enumerateAttributesInRange:NSMakeRange(1, 10) options:0 usingBlock:^(NSDictionary *attrs, NSRange range, BOOL *stop) {
            printf("  attrs [%lu,%lu] %lu keys\n", (unsigned long)range.location, (unsigned long)range.length, (unsigned long)attrs.count);
        }];
        [r enumerateAttributesInRange:NSMakeRange(0, 12) options:NSAttributedStringEnumerationReverse usingBlock:^(NSDictionary *attrs, NSRange range, BOOL *stop) {
            printf("  reverse [%lu,%lu]\n", (unsigned long)range.location, (unsigned long)range.length);
        }];
        __block int calls = 0;
        [r enumerateAttributesInRange:NSMakeRange(0, 12) options:0 usingBlock:^(NSDictionary *attrs, NSRange range, BOOL *stop) {
            calls++;
            if (calls == 2) *stop = YES;
        }];
        printf("  stopped after %d\n", calls);
        [r enumerateAttribute:@"k" inRange:NSMakeRange(0, 12) options:0 usingBlock:^(id value, NSRange range, BOOL *stop) {
            printf("  k [%lu,%lu] %s\n", (unsigned long)range.location, (unsigned long)range.length, value ? [value description].UTF8String : "nil");
        }];
        [r enumerateAttribute:@"j" inRange:NSMakeRange(4, 7) options:NSAttributedStringEnumerationReverse usingBlock:^(id value, NSRange range, BOOL *stop) {
            printf("  j reverse [%lu,%lu] %s\n", (unsigned long)range.location, (unsigned long)range.length, value ? [value description].UTF8String : "nil");
        }];
        calls = 0;
        [empty enumerateAttributesInRange:NSMakeRange(0, 0) options:0 usingBlock:^(NSDictionary *attrs, NSRange range, BOOL *stop) { calls++; }];
        printf("  empty string: %d calls\n", calls);

        printf("editing:\n");
        NSMutableAttributedString *e = [[NSMutableAttributedString alloc] initWithString:@"abcdef"];
        [e addAttribute:@"x" value:@1 range:NSMakeRange(0, 3)];
        [e addAttribute:@"y" value:@2 range:NSMakeRange(3, 3)];
        dump("base", e);
        NSMutableAttributedString *edge = [e mutableCopy];
        [edge replaceCharactersInRange:NSMakeRange(3, 2) withString:@"__"];
        dump("replace 3-5 at a run's start (the first replaced character's)", edge);
        [e replaceCharactersInRange:NSMakeRange(2, 2) withString:@"XYZ"];
        dump("replace 2-4 (takes the first replaced character's)", e);
        [e replaceCharactersInRange:NSMakeRange(5, 0) withString:@"+"];
        dump("insert at 5 (takes the one before)", e);
        [e replaceCharactersInRange:NSMakeRange(0, 0) withString:@"^"];
        dump("insert at 0 (takes the one after)", e);
        [e deleteCharactersInRange:NSMakeRange(1, 3)];
        dump("delete 1-4", e);
        NSAttributedString *ins = [[NSAttributedString alloc] initWithString:@"[ins]" attributes:@{@"z": @3}];
        [e insertAttributedString:ins atIndex:2];
        dump("insert attributed at 2", e);
        [e appendAttributedString:[[NSAttributedString alloc] initWithString:@"!" attributes:@{@"y": @2}]];
        dump("append matching attributes (joins)", e);
        [e replaceCharactersInRange:NSMakeRange(0, 2) withAttributedString:e];
        dump("replace with itself", e);
        [e setAttributedString:bold];
        dump("set to bold", e);
        [e beginEditing];
        [e deleteCharactersInRange:NSMakeRange(0, 4)];
        [e endEditing];
        dump("delete all", e);
        [e replaceCharactersInRange:NSMakeRange(0, 0) withString:@"new"];
        dump("insert into empty", e);
        printf("  string tracks edits: %s\n", e.string.UTF8String);
        NSMutableAttributedString *u = [[NSMutableAttributedString alloc] initWithString:@"x\U0001F600y" attributes:@{@"a": @1}];
        [u addAttribute:@"b" value:@2 range:NSMakeRange(1, 2)];
        dump("surrogate pair", u);

        printf("equality and copies:\n");
        NSMutableAttributedString *p = [[NSMutableAttributedString alloc] initWithString:@"same"];
        [p addAttribute:@"k" value:@1 range:NSMakeRange(0, 2)];
        NSMutableAttributedString *q = [[NSMutableAttributedString alloc] initWithString:@"same"];
        [q addAttribute:@"k" value:@1 range:NSMakeRange(0, 1)];
        printf("  differ %d\n", [p isEqualToAttributedString:q]);
        [q addAttribute:@"k" value:@1 range:NSMakeRange(1, 1)];
        printf("  same after joining %d, isEqual %d, hash equal %d\n", [p isEqualToAttributedString:q], [p isEqual:q], p.hash == q.hash);
        [q addAttribute:@"k" value:@2 range:NSMakeRange(1, 1)];
        printf("  value differs %d\n", [p isEqualToAttributedString:q]);
        NSMutableAttributedString *p2 = [[NSMutableAttributedString alloc] initWithString:@"same"];
        [p2 addAttribute:@"k" value:@2 range:NSMakeRange(0, 2)];
        printf("  same runs, other value %d\n", [p isEqualToAttributedString:p2]);
        printf("  not an attributed string %d, nil %d\n", [p isEqual:@"same"], [p isEqualToAttributedString:nil]);
        NSAttributedString *frozen = [p copy];
        [p addAttribute:@"k" value:@9 range:NSMakeRange(0, 4)];
        dump("copy keeps its runs", frozen);
        printf("  copy class %s, from attributed string %d\n", class_getName([frozen class]),
               [[[NSAttributedString alloc] initWithAttributedString:frozen] isEqual:frozen]);
        NSMutableAttributedString *mc = [frozen mutableCopy];
        [mc deleteCharactersInRange:NSMakeRange(0, 1)];
        printf("  mutable copy edits alone: %s / %s\n", mc.string.UTF8String, frozen.string.UTF8String);
        NSMutableString *src = [NSMutableString stringWithString:@"src"];
        NSAttributedString *fromMutable = [[NSAttributedString alloc] initWithString:src];
        [src appendString:@"!"];
        printf("  copies its string: %s\n", fromMutable.string.UTF8String);
        printf("description:\n%s\n", [r attributedSubstringFromRange:NSMakeRange(0, 6)].description.UTF8String);

        printf("refusals:\n");
        raises("attributes past the end", ^{ [r attributesAtIndex:12 effectiveRange:NULL]; });
        raises("attribute past the end", ^{ [r attribute:@"k" atIndex:99 effectiveRange:NULL]; });
        raises("substring past the end", ^{ [r attributedSubstringFromRange:NSMakeRange(10, 3)]; });
        raises("add past the end", ^{ [r addAttribute:@"k" value:@1 range:NSMakeRange(11, 2)]; });
        raises("add a nil value", ^{ [r addAttribute:@"k" value:(id)nil range:NSMakeRange(0, 1)]; });
        raises("add a nil name", ^{ [r addAttribute:(id)nil value:@1 range:NSMakeRange(0, 1)]; });
        raises("replace past the end", ^{ [r replaceCharactersInRange:NSMakeRange(13, 0) withString:@"x"]; });
        raises("replace with nil", ^{ [r replaceCharactersInRange:NSMakeRange(0, 0) withString:(id)nil]; });
        raises("insert past the end", ^{ [r insertAttributedString:bold atIndex:13]; });
        raises("enumerate past the end", ^{ [r enumerateAttributesInRange:NSMakeRange(0, 13) options:0 usingBlock:^(NSDictionary *a, NSRange g, BOOL *s) {}]; });
        raises("init with nil", ^{ (void)[[NSAttributedString alloc] initWithString:(id)nil]; });
        raises("delete past the end", ^{ [r deleteCharactersInRange:NSMakeRange(12, 1)]; });
        dump("unchanged after refusals", r);
    }
    return 0;
}
