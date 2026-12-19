/* An Objective-C root class with a class method, linked with
 * -undefined dynamic_lookup (the runtime's symbols are found by flat
 * lookup): it runs on Quasar's Objective-C runtime and exits 42.
 * tests/objc/runtime.sh has the runtime's own tests. */
__attribute__((objc_root_class))
@interface Thing
+ (int)answer;
@end

@implementation Thing
+ (int)answer { return 42; }
@end

int main(void) { return [Thing answer]; }
