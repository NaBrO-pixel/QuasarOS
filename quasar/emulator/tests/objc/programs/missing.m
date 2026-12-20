/* Foundation classes that Quasar does not provide (docs/OBJC_RUNTIME.md,
 * milestone O7): NSXMLDocument and NSUserNotification, outside
 * docs/FOUNDATION.md's plan, declared here as macOS's headers would. The
 * program links against a stand-in Foundation that has them; Quasar
 * refuses it at load (status 5) and names them. (Until F2a this used
 * NSDate and NSFileManager.) */
#include <Foundation/Foundation.h>

@interface NSXMLDocument : NSObject
+ (instancetype)document;
@end
@interface NSUserNotification : NSObject
+ (instancetype)new;
@end

int main(void) {
    @autoreleasepool {
        NSLog(@"%@ %@", [NSXMLDocument document], [NSUserNotification new]);
    }
    return 0;
}
