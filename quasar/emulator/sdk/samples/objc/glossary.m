/* A glossary built from text with F1's Foundation classes, under ARC
 * (docs/FOUNDATION.md F1): NSScanner reads "term: definition" lines,
 * NSCharacterSet trims and splits, NSCountedSet counts words,
 * NSOrderedSet keeps first-seen order, NSSortDescriptor sorts, NSString
 * folds case and accents for an index, path methods name the output, and
 * NSError reports a malformed line.
 *
 *   quasar-cc -fobjc-arc -fobjc-exceptions -o glossary glossary.m -framework Foundation -lobjc
 *   quasar run ./glossary */
#include <stdio.h>
#include <Foundation/Foundation.h>

static NSString *const Source =
    @"Caf\u00e9: a small restaurant serving coffee\n"
    @"r\u00e9sum\u00e9: a summary of a career\n"
    @"  na\u00efve :  showing a lack of experience  \n"
    @"broken line without a colon\n"
    @"Coffee: a drink made from roasted seeds\n";

static NSString *parse(NSString *line, NSString **definition, NSError **error) {
    NSScanner *s = [NSScanner scannerWithString:line];
    NSString *term = nil;
    if (![s scanUpToString:@":" intoString:&term] || ![s scanString:@":" intoString:NULL]) {
        if (error) {
            *error = [NSError errorWithDomain:@"GlossaryDomain" code:1
                                     userInfo:@{NSLocalizedDescriptionKey : [NSString stringWithFormat:@"No colon in \"%@\"", line]}];
        }
        return nil;
    }
    NSCharacterSet *ws = [NSCharacterSet whitespaceCharacterSet];
    *definition = [[line substringFromIndex:s.scanLocation] stringByTrimmingCharactersInSet:ws];
    return [term stringByTrimmingCharactersInSet:ws];
}

int main(void) {
    @autoreleasepool {
        NSMutableOrderedSet *terms = [NSMutableOrderedSet orderedSet];
        NSMutableDictionary *definitions = [NSMutableDictionary dictionary];
        NSCountedSet *words = [NSCountedSet set];
        NSCharacterSet *separators = [[NSCharacterSet letterCharacterSet] invertedSet];

        for (NSString *line in [Source componentsSeparatedByCharactersInSet:[NSCharacterSet newlineCharacterSet]]) {
            if (line.length == 0) continue;
            NSString *definition = nil;
            NSError *error = nil;
            NSString *term = parse(line, &definition, &error);
            if (term == nil) {
                printf("skipped: %s\n", error.localizedDescription.UTF8String);
                continue;
            }
            [terms addObject:term];
            definitions[term] = definition;
            for (NSString *w in [definition componentsSeparatedByCharactersInSet:separators]) {
                if (w.length > 0) [words addObject:w.lowercaseString];
            }
        }

        NSSortDescriptor *byKey = [NSSortDescriptor sortDescriptorWithKey:nil ascending:YES
                                                               comparator:^NSComparisonResult(NSString *a, NSString *b) {
            NSString *fa = [a stringByFoldingWithOptions:NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch locale:nil];
            NSString *fb = [b stringByFoldingWithOptions:NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch locale:nil];
            return [fa compare:fb];
        }];
        printf("%lu terms, in the order read:", (unsigned long)terms.count);
        for (NSString *t in terms) printf(" %s", t.UTF8String);
        printf("\nsorted ignoring case and accents:\n");
        for (NSString *t in [terms.array sortedArrayUsingDescriptors:@[ byKey ]]) {
            printf("  %s: %s\n", t.uppercaseString.UTF8String, [definitions[t] UTF8String]);
        }
        printf("\"a\" appears %lu times; \"of\" %lu times\n", (unsigned long)[words countForObject:@"a"],
               (unsigned long)[words countForObject:@"of"]);

        NSString *out = [[@"~/glossaries" stringByAppendingPathComponent:@"words"] stringByAppendingPathExtension:@"txt"];
        printf("would write %s (extension %s)\n", out.UTF8String, out.pathExtension.UTF8String);
    }
    return 0;
}
