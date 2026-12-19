/* clang turns [Thing alloc] into a call to objc_alloc, which comes with
 * NSObject (docs/OBJC_RUNTIME.md, milestone O3): the link must fail. */
#include <objc/runtime.h>

__attribute__((objc_root_class))
@interface Thing {
    Class isa;
}
+ (id)alloc;
@end
@implementation Thing
+ (id)alloc { return class_createInstance(self, 0); }
@end

int main(void) { return [Thing alloc] ? 0 : 1; }
