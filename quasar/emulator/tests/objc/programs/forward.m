/* NSMethodSignature, NSInvocation and forwarding (milestone O5), built
 * with -fobjc-arc: a proxy that forwards every message it does not
 * implement to a target through -forwardInvocation:, for methods that
 * take and return integers, chars and shorts, doubles and floats, small
 * structures in registers, a large structure through objc_msgSend_stret,
 * enough arguments to need the stack, and objects; invocations built by
 * hand, with -retainArguments; signatures parsed from type encodings. */
#include <stdio.h>
#include <Foundation/Foundation.h>

typedef struct { int i; float f; } Pair;
typedef struct { double x, y, z; } Vec;
typedef struct { long a; double b; } Mixed;

static long live;

@interface Target : NSObject
@property (nonatomic) int calls;
- (int)add:(int)a to:(int)b;
- (double)scale:(double)x by:(float)k;
- (long)widen:(char)c short:(short)s;
- (Pair)pairWith:(int)i f:(float)f;
- (NSRange)rangeFrom:(NSUInteger)loc length:(NSUInteger)len;
- (Mixed)mixed:(Mixed)m;
- (Vec)vec:(double)x y:(double)y z:(double)z;
- (Vec)twice:(Vec)v;
- (long)sum:(long)a :(long)b :(long)c :(long)d :(long)e :(long)f :(long)g :(long)h;
- (double)dsum:(double)a :(double)b :(double)c :(double)d :(double)e :(double)f :(double)g :(double)h :(double)i :(double)j;
- (NSString *)describe:(id)o;
+ (int)classAnswer;
@end
@implementation Target
- (instancetype)init {
    if ((self = [super init])) live++;
    return self;
}
- (void)dealloc { live--; }
- (int)add:(int)a to:(int)b { self.calls++; return a + b; }
- (double)scale:(double)x by:(float)k { return x * k; }
- (long)widen:(char)c short:(short)s { return (long)c * 1000 + s; }
- (Pair)pairWith:(int)i f:(float)f { return (Pair){i * 2, f / 2}; }
- (NSRange)rangeFrom:(NSUInteger)loc length:(NSUInteger)len { return NSMakeRange(loc + 1, len + 1); }
- (Mixed)mixed:(Mixed)m { return (Mixed){m.a + 1, m.b * 2}; }
- (Vec)vec:(double)x y:(double)y z:(double)z { return (Vec){x, y, z}; }
- (Vec)twice:(Vec)v { return (Vec){v.x * 2, v.y * 2, v.z * 2}; }
- (long)sum:(long)a :(long)b :(long)c :(long)d :(long)e :(long)f :(long)g :(long)h { return a + b + c + d + e + f + g + h; }
- (double)dsum:(double)a :(double)b :(double)c :(double)d :(double)e :(double)f :(double)g :(double)h :(double)i :(double)j {
    return a + b + c + d + e + f + g + h + i + j;
}
- (NSString *)describe:(id)o { return [NSString stringWithFormat:@"[%@]", o]; }
+ (int)classAnswer { return 42; }
- (NSString *)description { return @"a target"; }
@end

@interface Proxy : NSObject
@property (nonatomic, strong) id target;
@property (nonatomic) int forwarded;
@end
@implementation Proxy
- (instancetype)init {
    if ((self = [super init])) live++;
    return self;
}
- (void)dealloc { live--; }
- (NSMethodSignature *)methodSignatureForSelector:(SEL)sel {
    NSMethodSignature *s = [super methodSignatureForSelector:sel];
    return s ? s : [self.target methodSignatureForSelector:sel];
}
- (void)forwardInvocation:(NSInvocation *)inv {
    self.forwarded++;
    [inv invokeWithTarget:self.target];
}
@end

@interface ClassProxy : NSObject
@end
@implementation ClassProxy
+ (NSMethodSignature *)methodSignatureForSelector:(SEL)sel { return [Target methodSignatureForSelector:sel]; }
+ (void)forwardInvocation:(NSInvocation *)inv { [inv invokeWithTarget:[Target class]]; }
@end

static void signatures(void) {
    NSMethodSignature *s = [NSMethodSignature signatureWithObjCTypes:"{CGRect={CGPoint=dd}{CGSize=dd}}16@0:8r*16^{Node}24"];
    printf("args %lu return %s length %lu\n", (unsigned long)s.numberOfArguments, s.methodReturnType,
           (unsigned long)s.methodReturnLength);
    for (NSUInteger i = 0; i < s.numberOfArguments; i++) printf("  arg %lu: %s\n", (unsigned long)i, [s getArgumentTypeAtIndex:i]);
    NSMethodSignature *t = [Target instanceMethodSignatureForSelector:@selector(pairWith:f:)];
    printf("pairWith:f: return %s length %lu, frame %lu\n", t.methodReturnType, (unsigned long)t.methodReturnLength,
           (unsigned long)t.frameLength);
    printf("oneway %d, unknown %d\n", [NSMethodSignature signatureWithObjCTypes:"Vv16@0:8"].isOneway,
           [Target instanceMethodSignatureForSelector:@selector(nothingHere)] == nil);
    printf("equal %d\n", [s isEqual:[NSMethodSignature signatureWithObjCTypes:"{CGRect={CGPoint=dd}{CGSize=dd}}16@0:8r*16^{Node}24"]]);
}

static void by_hand(Target *t) {
    NSMethodSignature *s = [t methodSignatureForSelector:@selector(add:to:)];
    NSInvocation *inv = [NSInvocation invocationWithMethodSignature:s];
    inv.target = t;
    inv.selector = @selector(add:to:);
    int a = 40, b = 2;
    [inv setArgument:&a atIndex:2];
    [inv setArgument:&b atIndex:3];
    [inv invoke];
    int r = 0;
    [inv getReturnValue:&r];
    printf("by hand: %d (calls %d)\n", r, t.calls);
    int back = 0;
    [inv getArgument:&back atIndex:3];
    printf("argument 3 is %d, target ok %d, selector %s\n", back, inv.target == t, sel_getName(inv.selector));

    NSInvocation *v = [NSInvocation invocationWithMethodSignature:[t methodSignatureForSelector:@selector(vec:y:z:)]];
    v.selector = @selector(vec:y:z:);
    double x = 1.5, y = -2, z = 3.25;
    [v setArgument:&x atIndex:2];
    [v setArgument:&y atIndex:3];
    [v setArgument:&z atIndex:4];
    [v invokeWithTarget:t];
    Vec out;
    [v getReturnValue:&out];
    printf("stret by hand: %.2f %.2f %.2f\n", out.x, out.y, out.z);

    NSInvocation *d = [NSInvocation invocationWithMethodSignature:[t methodSignatureForSelector:@selector(describe:)]];
    d.selector = @selector(describe:);
    d.target = t;
    [d retainArguments];
    long before = live;
    @autoreleasepool {
        Target *arg = [Target new];
        [d setArgument:&arg atIndex:2];
    }
    printf("retained %d, argument kept %d\n", d.argumentsRetained, live == before + 1);
    [d invoke];
    __unsafe_unretained NSString *res = nil;
    [d getReturnValue:&res];
    printf("object result %s\n", res.UTF8String);
}

static void forwarding(Target *t) {
    Proxy *p = [Proxy new];
    p.target = t;
    Target *f = (Target *)p;
    printf("add %d\n", [f add:2 to:3]);
    printf("scale %.3f\n", [f scale:1.5 by:0.5f]);
    printf("widen %ld\n", [f widen:-3 short:-7]);
    Pair pr = [f pairWith:21 f:5.0f];
    printf("pair %d %.2f\n", pr.i, pr.f);
    NSRange r = [f rangeFrom:4 length:9];
    printf("range %lu %lu\n", (unsigned long)r.location, (unsigned long)r.length);
    Mixed m = [f mixed:(Mixed){41, 1.25}];
    printf("mixed %ld %.2f\n", m.a, m.b);
    Vec v = [f vec:1 y:2 z:3];
    printf("vec %.1f %.1f %.1f\n", v.x, v.y, v.z);
    Vec w = [f twice:(Vec){0.5, 1.5, 2.5}];
    printf("twice %.1f %.1f %.1f\n", w.x, w.y, w.z);
    printf("sum %ld\n", [f sum:1 :2 :3 :4 :5 :6 :7 :8]);
    printf("dsum %.1f\n", [f dsum:1 :2 :3 :4 :5 :6 :7 :8 :9 :10]);
    printf("describe %s\n", [f describe:@[ @1, @2 ]].UTF8String);
    printf("responds %d, forwarded %d, target calls %d\n", [p respondsToSelector:@selector(add:to:)], p.forwarded, t.calls);
    printf("class method %d\n", [(Class)[ClassProxy class] classAnswer]);
}

int main(void) {
    @autoreleasepool {
        signatures();
        Target *t = [Target new];
        by_hand(t);
        forwarding(t);
    }
    printf("live %ld\n", live);
    return 0;
}
