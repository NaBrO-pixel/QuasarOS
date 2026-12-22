/* The image test's Objective-C bundle (Notes.app, tests/image/run.sh):
 * built with the SDK from the quasar-sdk package and started by the
 * launcher in the guest (tests/image/guest-checks.sh). It uses classes,
 * properties, ARC, blocks, Foundation's collections and exceptions,
 * NSUserDefaults (kept in FD-4's Preferences), a repeating NSTimer in the
 * run loop and a file in FD-4's library (Application Support), and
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
        /* Defaults: the top note, written, synchronized and read back. */
        NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
        [defaults setObject:[notes.firstObject text] forKey:@"TopNote"];
        [defaults synchronize];
        NSString *top = [defaults stringForKey:@"TopNote"];

        /* A timer that ticks three times in the run loop. */
        __block int ticks = 0;
        NSTimer *timer = [NSTimer scheduledTimerWithTimeInterval:0.02 repeats:YES block:^(NSTimer *t) {
            if (++ticks == 3) [t invalidate];
        }];
        while (timer.valid) [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:1]];

        /* The notes in a file in Application Support. */
        NSFileManager *fm = [NSFileManager defaultManager];
        NSURL *support = [[fm URLsForDirectory:NSApplicationSupportDirectory inDomains:NSUserDomainMask] firstObject];
        NSURL *dir = [support URLByAppendingPathComponent:@"Notes"];
        NSError *error = nil;
        NSString *lines = @"none";
        if ([fm createDirectoryAtURL:dir withIntermediateDirectories:YES attributes:nil error:&error]) {
            NSURL *file = [dir URLByAppendingPathComponent:@"notes.txt"];
            NSString *text = [[notes valueForKey:@"text"] componentsJoinedByString:@"\n"];
            if ([text writeToURL:file atomically:YES encoding:NSUTF8StringEncoding error:&error]) {
                NSString *back = [NSString stringWithContentsOfURL:file encoding:NSUTF8StringEncoding error:&error];
                lines = [NSString stringWithFormat:@"%lu lines", (unsigned long)[back componentsSeparatedByString:@"\n"].count];
            }
        }

        NSString *report = [NSString stringWithFormat:@"notes: %@ | caught: %@ | defaults: %@ | timer: %d ticks | library file: %@ | runtime: Quasar Objective-C",
                                                      [notes componentsJoinedByString:@", "], caught, top, ticks, lines];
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
