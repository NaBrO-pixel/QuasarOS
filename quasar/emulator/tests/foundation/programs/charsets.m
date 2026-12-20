/* NSCharacterSet and NSMutableCharacterSet (docs/FOUNDATION.md F1), built
 * with -fobjc-arc and -fobjc-exceptions: the predefined sets on
 * characters named in Apple's documentation and the Unicode Character
 * Database, sets from strings and ranges, mutable editing, inversion,
 * supersets, the bitmap representation, toll-free bridging with
 * CFCharacterSet both ways, and the errors each raises (caught and
 * printed by name). */
#include <stdio.h>
#include <Foundation/Foundation.h>
#include <CoreFoundation/CoreFoundation.h>

static void raises(const char *what, void (^block)(void)) {
    @try {
        block();
        printf("%s: no exception\n", what);
    } @catch (NSException *e) {
        printf("%s: %s\n", what, e.name.UTF8String);
    }
}

/* The members of s among the characters of probe, as text. */
static void members(const char *name, NSCharacterSet *s) {
    static const UTF32Char probe[] = {'a', 'Z', '7', ' ', '\t', '\n', 0xa0, 0x85, 0x2028, ',', '$', '+',
                                      0xe9, 0x301, 0x1c5, 0x664, 0x1f600, 0x378, 0x7f, 0x200b, 0xac00};
    printf("%-22s", name);
    for (unsigned i = 0; i < sizeof probe / sizeof probe[0]; i++) printf("%c", [s longCharacterIsMember:probe[i]] ? 'x' : '.');
    printf("\n");
}

static void predefined(void) {
    printf("%-22s%s\n", "", "aZ7 tnNLP,$+eMTdSuCzH");
    members("control", NSCharacterSet.controlCharacterSet);
    members("whitespace", NSCharacterSet.whitespaceCharacterSet);
    members("whitespaceAndNewline", NSCharacterSet.whitespaceAndNewlineCharacterSet);
    members("newline", NSCharacterSet.newlineCharacterSet);
    members("decimalDigit", NSCharacterSet.decimalDigitCharacterSet);
    members("letter", NSCharacterSet.letterCharacterSet);
    members("lowercaseLetter", NSCharacterSet.lowercaseLetterCharacterSet);
    members("uppercaseLetter", NSCharacterSet.uppercaseLetterCharacterSet);
    members("capitalizedLetter", NSCharacterSet.capitalizedLetterCharacterSet);
    members("nonBase", NSCharacterSet.nonBaseCharacterSet);
    members("decomposable", NSCharacterSet.decomposableCharacterSet);
    members("alphanumeric", NSCharacterSet.alphanumericCharacterSet);
    members("punctuation", NSCharacterSet.punctuationCharacterSet);
    members("symbol", NSCharacterSet.symbolCharacterSet);
    members("illegal", NSCharacterSet.illegalCharacterSet);
    printf("shared %d\n", NSCharacterSet.letterCharacterSet == NSCharacterSet.letterCharacterSet);
    printf("unichar member %d %d\n", [NSCharacterSet.uppercaseLetterCharacterSet characterIsMember:'Q'],
           [NSCharacterSet.uppercaseLetterCharacterSet characterIsMember:'q']);
}

static void editing(void) {
    NSCharacterSet *vowels = [NSCharacterSet characterSetWithCharactersInString:@"aeiou\U0001F600"];
    members("vowels", vowels);
    printf("vowel e %d x %d emoji %d\n", [vowels characterIsMember:'e'], [vowels characterIsMember:'x'],
           [vowels longCharacterIsMember:0x1f600]);
    NSCharacterSet *digits = [NSCharacterSet characterSetWithRange:NSMakeRange('0', 10)];
    printf("range 0 %d 9 %d : %d\n", [digits characterIsMember:'0'], [digits characterIsMember:'9'], [digits characterIsMember:':']);
    printf("superset %d %d\n", [NSCharacterSet.decimalDigitCharacterSet isSupersetOfSet:digits],
           [digits isSupersetOfSet:NSCharacterSet.decimalDigitCharacterSet]);
    NSCharacterSet *notDigits = digits.invertedSet;
    printf("inverted 5 %d a %d max %d\n", [notDigits characterIsMember:'5'], [notDigits characterIsMember:'a'],
           [notDigits longCharacterIsMember:0x10ffff]);
    printf("planes %d %d %d\n", [vowels hasMemberInPlane:0], [vowels hasMemberInPlane:1], [vowels hasMemberInPlane:2]);

    NSMutableCharacterSet *m = [NSMutableCharacterSet alphanumericCharacterSet];
    printf("mutable from class %d\n", [m isKindOfClass:[NSMutableCharacterSet class]]);
    [m addCharactersInString:@"_-"];
    [m removeCharactersInRange:NSMakeRange('0', 10)];
    printf("identifier _ %d - %d 5 %d k %d\n", [m characterIsMember:'_'], [m characterIsMember:'-'], [m characterIsMember:'5'],
           [m characterIsMember:'k']);
    NSMutableCharacterSet *e = [[NSMutableCharacterSet alloc] init];
    [e addCharactersInRange:NSMakeRange('a', 26)];
    [e removeCharactersInString:@"aeiou"];
    [e formIntersectionWithCharacterSet:[NSCharacterSet characterSetWithCharactersInString:@"abcdef"]];
    members("consonants a-f", e);
    [e formUnionWithCharacterSet:digits];
    [e invert];
    printf("inverted union b %d 3 %d z %d\n", [e characterIsMember:'b'], [e characterIsMember:'3'], [e characterIsMember:'z']);
    NSCharacterSet *frozen = [e copy];
    NSMutableCharacterSet *thawed = [frozen mutableCopy];
    [thawed addCharactersInString:@"b"];
    printf("copies %d %d %d\n", [frozen isEqual:e], [frozen characterIsMember:'b'], [thawed characterIsMember:'b']);

    NSData *bitmap = vowels.bitmapRepresentation;
    NSCharacterSet *again = [NSCharacterSet characterSetWithBitmapRepresentation:bitmap];
    printf("bitmap %lu equal %d\n", (unsigned long)bitmap.length, [again isEqual:vowels]);
}

static void bridging(void) {
    CFCharacterSetRef space = CFCharacterSetGetPredefined(kCFCharacterSetWhitespace);
    printf("CF predefined is NS %d\n", (__bridge NSCharacterSet *)space == NSCharacterSet.whitespaceCharacterSet);
    CFMutableCharacterSetRef cm = CFCharacterSetCreateMutable(NULL);
    CFCharacterSetAddCharactersInString(cm, CFSTR("xyz"));
    NSMutableCharacterSet *nm = (__bridge_transfer NSMutableCharacterSet *)cm;
    [nm addCharactersInString:@"w"];
    printf("bridged w %d x %d CF z %d a %d\n", [nm characterIsMember:'w'], [nm characterIsMember:'x'],
           CFCharacterSetIsCharacterMember((__bridge CFCharacterSetRef)nm, 'z'),
           CFCharacterSetIsCharacterMember((__bridge CFCharacterSetRef)nm, 'a'));
    printf("type id %d\n", CFGetTypeID((__bridge CFTypeRef)nm) == CFCharacterSetGetTypeID());
    CFCharacterSetRef r = CFCharacterSetCreateWithCharactersInRange(NULL, CFRangeMake(0x41, 3));
    printf("CF range B %d D %d\n", CFCharacterSetIsLongCharacterMember(r, 'B'), CFCharacterSetIsLongCharacterMember(r, 'D'));
    CFRelease(r);
}

static void errors(void) {
    raises("immutable add", ^{ [(NSMutableCharacterSet *)NSCharacterSet.letterCharacterSet addCharactersInString:@"x"]; });
    raises("immutable invert", ^{
        [(NSMutableCharacterSet *)[NSCharacterSet characterSetWithCharactersInString:@"x"] invert];
    });
    raises("nil string", ^{ (void)[NSCharacterSet characterSetWithCharactersInString:(NSString *_Nonnull)nil]; });
    raises("range past U+10FFFF", ^{ (void)[NSCharacterSet characterSetWithRange:NSMakeRange(0x10fff0, 32)]; });
    raises("add range past U+10FFFF", ^{ [[NSMutableCharacterSet new] addCharactersInRange:NSMakeRange(0x110000, 1)]; });
    raises("superset of nil", ^{ (void)[NSCharacterSet.letterCharacterSet isSupersetOfSet:(NSCharacterSet *_Nonnull)nil]; });
    raises("bad bitmap", ^{ (void)[NSCharacterSet characterSetWithBitmapRepresentation:[NSData dataWithBytes:"abc" length:3]]; });
    raises("union with a string", ^{ [[NSMutableCharacterSet new] formUnionWithCharacterSet:(NSCharacterSet *)@"x"]; });
    printf("letters still %d\n", [NSCharacterSet.letterCharacterSet characterIsMember:'x']);
}

int main(void) {
    @autoreleasepool {
        predefined();
        editing();
        bridging();
        errors();
    }
    return 0;
}
