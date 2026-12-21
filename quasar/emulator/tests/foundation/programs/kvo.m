/* Key-value observing (docs/FOUNDATION.md F6b): automatic notification
 * by setters and by setValue:forKey:, -class unchanged, manual
 * notification, dependent keys, the four options, key paths, removal and
 * its refusals. Written for Quasar's tests. */
#import <Foundation/Foundation.h>
#include <stdio.h>
#include <string.h>
#include <objc/runtime.h>

static void expect_raise(const char *what, void (^b)(void)) {
    @try {
        b();
        printf("%s: no exception\n", what);
    } @catch (NSException *e) {
        printf("%s: %s\n", what, e.name.UTF8String);
    }
}

@interface Person : NSObject {
    int _manual;
}
@property (copy) NSString *first;
@property (copy) NSString *last;
@property (readonly) NSString *full;
@property int age;
@property double height;
@property float ratio;
@property BOOL member;
@property (strong) Person *friend;
@property int quiet;
@end
@implementation Person
- (NSString *)full { return [NSString stringWithFormat:@"%@ %@", self.first, self.last]; }
+ (NSSet *)keyPathsForValuesAffectingFull { return [NSSet setWithObjects:@"first", @"last", nil]; }
+ (BOOL)automaticallyNotifiesObserversOfQuiet { return NO; }
- (int)manual { return _manual; }
- (void)setManual:(int)m {
    [self willChangeValueForKey:@"manual"];
    _manual = m;
    [self didChangeValueForKey:@"manual"];
}
+ (BOOL)automaticallyNotifiesObserversForKey:(NSString *)key {
    if ([key isEqual:@"manual"]) return NO;
    return [super automaticallyNotifiesObserversForKey:key];
}
@end

/* Only the dependent key is observed on this class; secret has no
 * accessors (key-value coding writes the ivar). */
@interface Card : NSObject {
    NSString *_secret;
}
@property (copy) NSString *title;
@property (readonly) NSString *label;
@end
@implementation Card
- (NSString *)label { return [@"card: " stringByAppendingString:self.title ?: @"-"]; }
+ (NSSet *)keyPathsForValuesAffectingLabel { return [NSSet setWithObject:@"title"]; }
@end

static void *CTX = &CTX;

@interface Watcher : NSObject
@property (strong) NSMutableString *log;
@end
@implementation Watcher
- (instancetype)init {
    self = [super init];
    _log = [NSMutableString string];
    return self;
}
- (void)observeValueForKeyPath:(NSString *)path ofObject:(id)obj change:(NSDictionary *)change context:(void *)ctx {
    [self.log appendFormat:@"[%@", path];
    if (change[NSKeyValueChangeNotificationIsPriorKey]) [self.log appendString:@" prior"];
    if (change[NSKeyValueChangeOldKey]) [self.log appendFormat:@" old=%@", change[NSKeyValueChangeOldKey]];
    if (change[NSKeyValueChangeNewKey]) [self.log appendFormat:@" new=%@", change[NSKeyValueChangeNewKey]];
    if ([change[NSKeyValueChangeKindKey] integerValue] != NSKeyValueChangeSetting) [self.log appendString:@" kind?"];
    if (ctx != CTX) [self.log appendString:@" ctx?"];
    [self.log appendString:@"]"];
}
- (const char *)take {
    NSString *s = [self.log copy];
    [self.log setString:@""];
    return s.UTF8String;
}
@end

static int person_deallocs;
@interface Temp : NSObject
@property int v;
@end
@implementation Temp
- (void)dealloc { person_deallocs++; }
@end

int main(void) {
    @autoreleasepool {
        Person *p = [Person new];
        p.first = @"Ann";
        p.last = @"Lee";
        Watcher *w = [Watcher new];
        Class before = object_getClass(p);
        NSKeyValueObservingOptions both = NSKeyValueObservingOptionNew | NSKeyValueObservingOptionOld;
        [p addObserver:w forKeyPath:@"first" options:both context:CTX];
        printf("class still Person: %d; isa changed: %d (%s)\n", [p class] == [Person class], object_getClass(p) != before, class_getName(object_getClass(p)));
        p.first = @"Bo";
        printf("setter: %s\n", [w take]);
        [p setValue:@"Cy" forKey:@"first"];
        printf("setValue:forKey: : %s\n", [w take]);
        p.last = @"Ng";
        printf("another key: \"%s\"\n", [w take]);

        /* Scalars: int, double, float, BOOL; options one by one. */
        [p addObserver:w forKeyPath:@"age" options:NSKeyValueObservingOptionNew context:CTX];
        [p addObserver:w forKeyPath:@"height" options:NSKeyValueObservingOptionOld context:CTX];
        [p addObserver:w forKeyPath:@"ratio" options:both context:CTX];
        [p addObserver:w forKeyPath:@"member" options:0 context:CTX];
        p.age = 30;
        p.height = 1.5;
        p.ratio = 0.5f;
        p.member = YES;
        printf("scalars: %s\n", [w take]);
        printf("values kept: %d %.2f %.2f %d\n", p.age, p.height, p.ratio, p.member);
        [p setValue:@31 forKey:@"age"];
        printf("scalar by KVC: %s\n", [w take]);

        /* Initial and prior. */
        [p addObserver:w forKeyPath:@"last" options:NSKeyValueObservingOptionInitial | NSKeyValueObservingOptionNew context:CTX];
        printf("initial: %s\n", [w take]);
        [p removeObserver:w forKeyPath:@"last"];
        [p addObserver:w forKeyPath:@"last" options:NSKeyValueObservingOptionPrior | both context:CTX];
        p.last = @"Ho";
        printf("prior: %s\n", [w take]);
        [p removeObserver:w forKeyPath:@"last" context:CTX];

        /* Dependent keys. */
        [p addObserver:w forKeyPath:@"full" options:both context:CTX];
        p.last = @"Yu";
        printf("dependent: %s\n", [w take]);
        [p removeObserver:w forKeyPath:@"full"];

        Card *card = [Card new];
        [card addObserver:w forKeyPath:@"label" options:NSKeyValueObservingOptionNew context:CTX];
        card.title = @"one";
        printf("dependent only: %s\n", [w take]);
        [card addObserver:w forKeyPath:@"secret" options:both context:CTX];
        [card setValue:@"s1" forKey:@"secret"];
        printf("ivar written by KVC: %s\n", [w take]);
        [card removeObserver:w forKeyPath:@"label"];
        [card removeObserver:w forKeyPath:@"secret"];

        /* Manual notification, and automatic notification turned off. */
        [p addObserver:w forKeyPath:@"manual" options:both context:CTX];
        p.manual = 5;
        printf("manual: %s\n", [w take]);
        [p addObserver:w forKeyPath:@"quiet" options:both context:CTX];
        p.quiet = 9;
        printf("automatic off: \"%s\"\n", [w take]);
        [p willChangeValueForKey:@"quiet"];
        [p didChangeValueForKey:@"quiet"];
        printf("then by hand: %s\n", [w take]);

        /* Key paths: the end of the path changes, then the middle. */
        Person *f1 = [Person new], *f2 = [Person new];
        f1.first = @"F1";
        f2.first = @"F2";
        p.friend = f1;
        [p addObserver:w forKeyPath:@"friend.first" options:both context:CTX];
        f1.first = @"F1b";
        printf("path end: %s\n", [w take]);
        p.friend = f2;
        printf("path middle: %s\n", [w take]);
        f1.first = @"old friend";
        f2.first = @"F2b";
        printf("moved to the new value: %s\n", [w take]);
        p.friend = nil;
        printf("to nil: %s\n", [w take]);
        [p removeObserver:w forKeyPath:@"friend.first"];
        p.friend = f1;
        printf("removed: \"%s\"\n", [w take]);

        /* Two observers in order; removal of one. */
        Watcher *w2 = [Watcher new];
        [p addObserver:w2 forKeyPath:@"first" options:NSKeyValueObservingOptionNew context:CTX];
        p.first = @"Di";
        printf("two observers: %s %s\n", [w take], [w2 take]);
        [p removeObserver:w forKeyPath:@"first"];
        p.first = @"Ed";
        printf("one removed: \"%s\" %s\n", [w take], [w2 take]);

        /* Refusals. */
        expect_raise("remove twice", ^{ [p removeObserver:w forKeyPath:@"first"]; });
        expect_raise("remove with another context", ^{ [p removeObserver:w2 forKeyPath:@"first" context:NULL]; });
        NSObject *plain = [NSObject new];
        Temp *t = [Temp new];
        [t addObserver:plain forKeyPath:@"v" options:0 context:NULL];
        expect_raise("an observer that does not handle it", ^{ t.v = 1; });
        [t removeObserver:plain forKeyPath:@"v"];
        expect_raise("nil key path", ^{ [p addObserver:w forKeyPath:(NSString *)nil options:0 context:NULL]; });

        /* An observed object freed: its observances go with it. */
        @autoreleasepool {
            Temp *gone = [Temp new];
            [gone addObserver:w forKeyPath:@"v" options:0 context:NULL];
            gone.v = 2;
            [gone removeObserver:w forKeyPath:@"v"];
            gone = nil;
        }
        printf("freed after observing: %d, notified %s\n", person_deallocs, [w take]);
        [p removeObserver:w2 forKeyPath:@"first"];
        [p removeObserver:w forKeyPath:@"age"];
        [p removeObserver:w forKeyPath:@"height"];
        [p removeObserver:w forKeyPath:@"ratio"];
        [p removeObserver:w forKeyPath:@"member"];
        [p removeObserver:w forKeyPath:@"manual"];
        [p removeObserver:w forKeyPath:@"quiet"];
        p.age = 1;
        printf("all removed: \"%s\"\n", [w take]);
    }
    return 0;
}
