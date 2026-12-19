/* NSString is one of Foundation's classes (docs/OBJC_RUNTIME.md,
 * milestone O5): linked with libobjc only, without -framework
 * Foundation, the link must fail on its class symbol. */
#include <objc/NSObject.h>

@interface NSString : NSObject
@end

int main(void) { return [NSString class] != 0 ? 0 : 1; }
