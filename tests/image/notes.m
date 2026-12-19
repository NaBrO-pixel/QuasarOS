/* The image test's Objective-C bundle (Notes.app, tests/image/run.sh):
 * built with the SDK from the quasar-sdk package and started by the
 * launcher in the guest (tests/image/guest-checks.sh). It uses classes,
 * properties, ARC, blocks, Foundation's collections and exceptions, and
 * writes what it found to standard output and to $HOME/notes-report.txt,
 * which the guest checks (the launcher starts it in a terminal, whose
 * screen the checks cannot read). */
#include <stdio.h>
#include <stdlib.h>
#include <Foundation/Foundation.h>

@interface Note : NSObject
@property (nonatomic, copy) NSString *text;
@property (nonatomic) NSInteger priority;
@end
@implementation Note
- (NSString *)description { return [NSString stringWithFormat:@"%ld:%@", (long)self.priority, self.text]; }
@end

int main(void) {
    @autoreleasepool {
        NSMutableArray *notes = [NSMutableArray array];
        NSArray *texts = @[ @"water the plants", @"call Ada", @"read Middlemarch" ];
        [texts enumerateObjectsUsingBlock:^(NSString *s, NSUInteger i, BOOL *stop) {
            (void)stop;
            Note *n = [Note new];
            n.text = s;
            n.priority = (NSInteger)(3 - i);
            [notes addObject:n];
        }];
        [notes sortUsingComparator:^NSComparisonResult(Note *a, Note *b) {
            return a.priority < b.priority ? NSOrderedAscending : a.priority > b.priority ? NSOrderedDescending : NSOrderedSame;
        }];
        NSString *caught = @"none";
        @try {
            (void)notes[7];
        } @catch (NSException *e) {
            caught = e.name;
        }
        NSString *report = [NSString stringWithFormat:@"notes: %@ | caught: %@ | runtime: Quasar Objective-C",
                                                      [notes componentsJoinedByString:@", "], caught];
        printf("%s\n", report.UTF8String);
        const char *home = getenv("HOME");
        if (home == NULL) return 1;
        char path[512];
        snprintf(path, sizeof path, "%s/notes-report.txt", home);
        FILE *f = fopen(path, "w");
        if (f == NULL) return 1;
        fprintf(f, "%s\n", report.UTF8String);
        fclose(f);
    }
    return 0;
}
