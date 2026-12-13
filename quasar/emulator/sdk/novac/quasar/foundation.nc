// quasar.foundation: NovaC bindings for Foundation's C functions in
// Quasar (docs/FRAMEWORKS.md §5). NSString results are CFStrings.
// Objective-C classes are not available (docs/OBJC_RUNTIME.md).
@mode(controlled) module quasar.foundation;
import quasar.corefoundation;

public typedef u64 NSUInteger;
@repr(C) public struct NSRange {
    public NSUInteger location;
    public NSUInteger length;
}
public NSRange NSMakeRange(NSUInteger location, NSUInteger length) { return NSRange{.location = location, .length = length}; }
public NSUInteger NSMaxRange(NSRange r) { return r.location + r.length; }

public typedef u64 NSSearchPathDirectory;
public typedef u64 NSSearchPathDomainMask;
public constexpr NSSearchPathDirectory NSApplicationDirectory = 1;
public constexpr NSSearchPathDirectory NSLibraryDirectory = 5;
public constexpr NSSearchPathDirectory NSDocumentDirectory = 9;
public constexpr NSSearchPathDirectory NSCachesDirectory = 13;
public constexpr NSSearchPathDirectory NSApplicationSupportDirectory = 14;
public constexpr NSSearchPathDomainMask NSUserDomainMask = 1;
public constexpr NSSearchPathDomainMask NSLocalDomainMask = 2;
public constexpr NSSearchPathDomainMask NSSystemDomainMask = 8;

extern "C" {
    // NSLog(format, ...): format is a CFString (`corefoundation.CFSTR(c"...")`).
    public void NSLog(corefoundation.CFStringRef format, ...);
    public corefoundation.CFStringRef NSHomeDirectory();
    public corefoundation.CFStringRef NSTemporaryDirectory();
    public corefoundation.CFStringRef NSUserName();
    public corefoundation.CFStringRef NSFullUserName();
    public corefoundation.CFArrayRef NSSearchPathForDirectoriesInDomains(NSSearchPathDirectory directory, NSSearchPathDomainMask domains, corefoundation.Boolean expand_tilde);
    public NSRange NSUnionRange(NSRange a, NSRange b);
    public NSRange NSIntersectionRange(NSRange a, NSRange b);
    public NSUInteger NSPageSize();
    public NSUInteger NSLogPageSize();
    public NSUInteger NSRoundUpToMultipleOfPageSize(NSUInteger bytes);
    public NSUInteger NSRoundDownToMultipleOfPageSize(NSUInteger bytes);
    public u64 NSRealMemoryAvailable();
}
