/* Foundation's errors (milestone O5), each ending the program the way
 * macOS does: an uncaught NSException, chosen by the first argument:
 *   t  @throw of an NSException made by +exceptionWithName:reason:userInfo:
 *   r  +[NSException raise:format:]
 *   i  an array index out of range
 *   m  an array mutated while for-in enumerates it
 *   n  nil inserted into an array
 *   c  a mutating message to an immutable array
 *   f  a message nothing implements or forwards (no method signature)
 *   s  a method signature from a type encoding that does not parse
 *   a  an NSInvocation argument index out of range
 *   u  an exception that only a @finally sees: uncaught, the @finally not
 *      run (no handler was found, as on macOS)
 *   w  an exception no @catch takes (a @catch for a subclass)
 *   l  NSLog with %@ of a guest object (exits 0)
 *   p  NSAutoreleasePool and autorelease under manual reference counting
 *      (exits 0)
 * Built without ARC, with -fobjc-exceptions. */
#include <stdio.h>
#include <Foundation/Foundation.h>

static long live;

@interface Probe : NSObject
@end
@implementation Probe
- (instancetype)init {
    if ((self = [super init])) live++;
    return self;
}
- (void)dealloc {
    live--;
    [super dealloc];
}
- (NSString *)description { return @"<a probe>"; }
@end

int main(int argc, char **argv) {
    char mode = argc > 1 ? argv[1][0] : '?';
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    NSArray *a = [NSArray arrayWithObjects:@"a", @"b", @"c", nil];
    NSMutableArray *m = [NSMutableArray arrayWithObjects:@"x", @"y", nil];
    switch (mode) {
    case 't':
        @throw [NSException exceptionWithName:@"QuasarTest" reason:@"thrown on purpose" userInfo:nil];
    case 'r':
        [NSException raise:NSInternalInconsistencyException format:@"%d things went %@", 2, @"wrong"];
        break;
    case 'i':
        printf("%p\n", (void *)[a objectAtIndex:5]);
        break;
    case 'm':
        for (NSString *s in m) [m addObject:s];
        break;
    case 'n':
        [m addObject:nil];
        break;
    case 'c':
        [(NSMutableArray *)a addObject:@"d"];
        break;
    case 'f':
        [(NSMutableString *)[[[Probe alloc] init] autorelease] appendString:@"x"];
        break;
    case 's':
        [NSMethodSignature signatureWithObjCTypes:"v16@0:8{broken"];
        break;
    case 'a': {
        NSInvocation *inv = [NSInvocation invocationWithMethodSignature:[NSMethodSignature signatureWithObjCTypes:"v16@0:8"]];
        int x = 0;
        [inv setArgument:&x atIndex:2];
        break;
    }
    case 'u':
        @try {
            [a objectAtIndex:9];
        } @finally {
            printf("finally (not expected)\n");
        }
        break;
    case 'w':
        @try {
            @throw [NSException exceptionWithName:@"Plain" reason:@"not a subclass" userInfo:nil];
        } @catch (NSMutableArray *x) {
            printf("wrong catch\n");
        }
        break;
    case 'l': {
        Probe *p = [[Probe alloc] init];
        NSLog(@"logged %@ and %@", p, a);
        [p release];
        break;
    }
    case 'p': {
        for (int k = 0; k < 3; k++) {
            NSAutoreleasePool *inner = [[NSAutoreleasePool alloc] init];
            [[[Probe alloc] init] autorelease];
            [[[Probe alloc] init] autorelease];
            printf("inside pool %d: %ld live\n", k, live);
            [inner drain];
            printf("after drain %d: %ld live\n", k, live);
        }
        NSString *s = [[NSString alloc] initWithFormat:@"%@-%d", @"str", 1];
        printf("%s retainCount %lu\n", [s UTF8String], (unsigned long)[s retainCount]);
        [s retain];
        printf("after retain %lu\n", (unsigned long)[s retainCount]);
        [s release];
        [s release];
        break;
    }
    default:
        return 2;
    }
    [pool drain];
    printf("live %ld\n", live);
    return 0;
}
