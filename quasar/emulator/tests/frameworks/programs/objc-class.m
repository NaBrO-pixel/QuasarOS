/* An Objective-C class: Quasar has no Objective-C runtime yet, so loading
 * must be refused with a reason. */
__attribute__((objc_root_class))
@interface Thing
+ (int)answer;
@end

@implementation Thing
+ (int)answer { return 42; }
@end

int main(void) { return [Thing answer]; }
