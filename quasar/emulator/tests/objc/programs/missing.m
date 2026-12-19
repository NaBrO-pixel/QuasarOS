/* Foundation classes that Quasar does not provide (docs/OBJC_RUNTIME.md,
 * milestone O7): NSDate and NSFileManager, declared here as macOS's
 * headers would. The program links against a stand-in Foundation that
 * has them; Quasar refuses it at load (status 5) and names them. */
#include <Foundation/Foundation.h>

@interface NSDate : NSObject
+ (instancetype)date;
@end
@interface NSFileManager : NSObject
+ (NSFileManager *)defaultManager;
@end

int main(void) {
    @autoreleasepool {
        NSLog(@"%@ %@", [NSDate date], [NSFileManager defaultManager]);
    }
    return 0;
}
