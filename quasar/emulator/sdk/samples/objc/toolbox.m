/* Text tools with F7's Foundation classes, under ARC (docs/FOUNDATION.md
 * F7): NSRegularExpression finds amounts and sizes in a log,
 * NSNumberFormatter and NSByteCountFormatter write them,
 * NSAttributedString marks them, and NSTask runs the host's sort(1)
 * through NSPipe.
 *
 *   quasar-cc -fobjc-arc -o toolbox toolbox.m -framework Foundation -lobjc
 *   quasar run ./toolbox */
#include <stdio.h>
#include <Foundation/Foundation.h>

int main(void) {
    @autoreleasepool {
        NSString *log = @"pear 1250.5 bytes=2048\napple 99.99 bytes=1500000\ncherry 12000 bytes=734003200\n";

        /* Lines of "name amount bytes=N". */
        NSError *error = nil;
        NSRegularExpression *re = [NSRegularExpression regularExpressionWithPattern:@"^(\\w+) ([0-9.]+) bytes=(\\d+)$"
                                                                            options:NSRegularExpressionAnchorsMatchLines error:&error];
        NSNumberFormatter *money = [[NSNumberFormatter alloc] init];
        money.numberStyle = NSNumberFormatterCurrencyStyle;
        NSNumberFormatter *spell = [[NSNumberFormatter alloc] init];
        spell.numberStyle = NSNumberFormatterSpellOutStyle;
        NSByteCountFormatter *bytes = [[NSByteCountFormatter alloc] init];
        NSArray *matches = [re matchesInString:log options:0 range:NSMakeRange(0, log.length)];
        printf("%lu lines matched\n", (unsigned long)matches.count);
        for (NSTextCheckingResult *m in matches) {
            NSString *name = [log substringWithRange:[m rangeAtIndex:1]];
            double amount = [[log substringWithRange:[m rangeAtIndex:2]] doubleValue];
            long long size = [[log substringWithRange:[m rangeAtIndex:3]] longLongValue];
            printf("  %-7s %-12s %-10s (%s)\n", name.UTF8String, [money stringFromNumber:@(amount)].UTF8String,
                   [bytes stringFromByteCount:size].UTF8String, [spell stringFromNumber:@((long)name.length)].UTF8String);
        }
        printf("template: %s", [re stringByReplacingMatchesInString:log options:0 range:NSMakeRange(0, log.length)
                                                       withTemplate:@"$1=$3"].UTF8String);

        /* The numbers marked in an attributed string. */
        NSMutableAttributedString *marked = [[NSMutableAttributedString alloc] initWithString:log];
        NSRegularExpression *digits = [NSRegularExpression regularExpressionWithPattern:@"\\d+" options:0 error:&error];
        for (NSTextCheckingResult *m in [digits matchesInString:log options:0 range:NSMakeRange(0, log.length)])
            [marked addAttribute:@"number" value:@YES range:m.range];
        __block int runs = 0;
        __block NSUInteger covered = 0;
        [marked enumerateAttribute:@"number" inRange:NSMakeRange(0, marked.length) options:0 usingBlock:^(id value, NSRange range, BOOL *stop) {
            if (value) {
                runs++;
                covered += range.length;
            }
            *stop = NO;
        }];
        printf("marked numbers: %d, %lu characters\n", runs, (unsigned long)covered);

        /* The names sorted by the host's sort(1). */
        NSTask *task = [[NSTask alloc] init];
        task.launchPath = @"/usr/bin/sort";
        NSPipe *in = [NSPipe pipe], *out = [NSPipe pipe];
        task.standardInput = in;
        task.standardOutput = out;
        if (![task launchAndReturnError:&error]) {
            printf("sort did not start: %s\n", error.localizedDescription.UTF8String);
            return 1;
        }
        NSString *names = [log stringByReplacingOccurrencesOfString:@" .*" withString:@""
                                                                                                    options:NSRegularExpressionSearch
                                                                                                      range:NSMakeRange(0, log.length)];
        [in.fileHandleForWriting writeData:[names dataUsingEncoding:NSUTF8StringEncoding]];
        [in.fileHandleForWriting closeFile];
        NSData *sorted = [out.fileHandleForReading readDataToEndOfFile];
        [task waitUntilExit];
        NSString *s = [[NSString alloc] initWithData:sorted encoding:NSUTF8StringEncoding];
        printf("sorted by %s: %s (status %d)\n", task.launchPath.UTF8String,
               [[s stringByTrimmingCharactersInSet:[NSCharacterSet newlineCharacterSet]] stringByReplacingOccurrencesOfString:@"\n" withString:@" "].UTF8String,
               task.terminationStatus);
    }
    return 0;
}
