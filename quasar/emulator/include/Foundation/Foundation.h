/* Quasar SDK: Foundation (docs/FRAMEWORKS.md §5, docs/OBJC_RUNTIME.md
 * milestone O5). Written for Quasar from Apple's public documentation;
 * not an Apple header.
 *
 * In C, the functions are declared with the toll-free bridged CFStringRef
 * and CFArrayRef where Foundation's own declarations use NSString * and
 * NSArray *: they are the same objects at run time. In Objective-C they
 * take and return NSString * and NSArray *, and the classes Quasar
 * implements are declared too. Objects the functions return are not owned
 * by the caller (do not release them). */
#ifndef QUASAR_FOUNDATION_H
#define QUASAR_FOUNDATION_H

#include <CoreFoundation/CoreFoundation.h>

#include <Foundation/NSObjCRuntime.h>
#include <dispatch/dispatch.h>

#ifdef __OBJC__
#include <Foundation/NSString.h>
#include <Foundation/NSValue.h>
#include <Foundation/NSNull.h>
#include <Foundation/NSEnumerator.h>
#include <Foundation/NSArray.h>
#include <Foundation/NSDictionary.h>
#include <Foundation/NSSet.h>
#include <Foundation/NSOrderedSet.h>
#include <Foundation/NSIndexSet.h>
#include <Foundation/NSCharacterSet.h>
#include <Foundation/NSError.h>
#include <Foundation/NSUUID.h>
#include <Foundation/NSSortDescriptor.h>
#include <Foundation/NSScanner.h>
#include <Foundation/NSDate.h>
#include <Foundation/NSTimeZone.h>
#include <Foundation/NSCalendar.h>
#include <Foundation/NSDateInterval.h>
#include <Foundation/NSFormatter.h>
#include <Foundation/NSISO8601DateFormatter.h>
#include <Foundation/NSNumberFormatter.h>
#include <Foundation/NSByteCountFormatter.h>
#include <Foundation/NSDateFormatter.h>
#include <Foundation/NSAttributedString.h>
#include <Foundation/NSTask.h>
#include <Foundation/NSLocale.h>
#include <Foundation/NSProcessInfo.h>
#include <Foundation/NSURL.h>
#include <Foundation/NSBundle.h>
#include <Foundation/NSData.h>
#include <Foundation/NSException.h>
#include <Foundation/NSAutoreleasePool.h>
#include <Foundation/NSMethodSignature.h>
#include <Foundation/NSInvocation.h>
#include <Foundation/NSRunLoop.h>
#include <Foundation/NSTimer.h>
#include <Foundation/NSNotification.h>
#include <Foundation/NSThread.h>
#include <Foundation/NSLock.h>
#include <Foundation/NSOperation.h>
#include <Foundation/NSKeyValueCoding.h>
#include <Foundation/NSKeyValueObserving.h>
#include <Foundation/NSExpression.h>
#include <Foundation/NSPredicate.h>
#include <Foundation/NSComparisonPredicate.h>
#include <Foundation/NSCompoundPredicate.h>
#include <Foundation/NSUndoManager.h>
#include <Foundation/NSValueTransformer.h>
#include <Foundation/NSTextCheckingResult.h>
#include <Foundation/NSRegularExpression.h>
#include <Foundation/NSAffineTransform.h>
typedef NSString *QuasarNSStringRef;
typedef NSArray *QuasarNSArrayRef;
#else
typedef CFStringRef QuasarNSStringRef;
typedef CFArrayRef QuasarNSArrayRef;
#endif

CF_EXTERN_C_BEGIN

#ifndef __OBJC__
/* The exception names (NSException.h declares them for Objective-C). */
extern const CFStringRef NSInvalidArgumentException;
extern const CFStringRef NSRangeException;
extern const CFStringRef NSGenericException;
extern const CFStringRef NSInternalInconsistencyException;
/* NSError's domains and user-info keys (NSError.h declares them for
 * Objective-C); they are the strings of CFError's constants. */
extern const CFStringRef NSCocoaErrorDomain;
extern const CFStringRef NSPOSIXErrorDomain;
extern const CFStringRef NSOSStatusErrorDomain;
extern const CFStringRef NSMachErrorDomain;
extern const CFStringRef NSLocalizedDescriptionKey;
extern const CFStringRef NSLocalizedFailureReasonErrorKey;
extern const CFStringRef NSLocalizedRecoverySuggestionErrorKey;
extern const CFStringRef NSUnderlyingErrorKey;
extern const CFStringRef NSURLErrorKey;
extern const CFStringRef NSFilePathErrorKey;
extern const CFStringRef NSDebugDescriptionErrorKey;
extern const CFStringRef NSLocalizedFailureErrorKey;
/* NSCalendar's identifiers and NSLocale's keys (NSCalendar.h and
 * NSLocale.h declare them for Objective-C). */
extern const CFStringRef NSCalendarIdentifierGregorian;
extern const CFStringRef NSCalendarIdentifierISO8601;
extern const CFStringRef NSLocaleIdentifier;
extern const CFStringRef NSLocaleLanguageCode;
extern const CFStringRef NSLocaleCountryCode;
extern const CFStringRef NSLocaleScriptCode;
extern const CFStringRef NSLocaleVariantCode;
extern const CFStringRef NSLocaleCalendarIdentifier;
extern const CFStringRef NSLocaleCalendar;
extern const CFStringRef NSLocaleDecimalSeparator;
extern const CFStringRef NSLocaleGroupingSeparator;
extern const CFStringRef NSLocaleUsesMetricSystem;
extern const CFStringRef NSLocaleMeasurementSystem;
extern const CFStringRef NSLocaleQuotationBeginDelimiterKey;
extern const CFStringRef NSLocaleQuotationEndDelimiterKey;
extern const CFStringRef NSLocaleAlternateQuotationBeginDelimiterKey;
extern const CFStringRef NSLocaleAlternateQuotationEndDelimiterKey;
/* NSFileManager's attribute keys and NSFileHandle's exception name
 * (NSFileManager.h and NSFileHandle.h declare them for Objective-C). */
extern const CFStringRef NSFileHandleOperationException;
extern const CFStringRef NSFileType;
extern const CFStringRef NSFileSize;
extern const CFStringRef NSFileModificationDate;
extern const CFStringRef NSFileCreationDate;
extern const CFStringRef NSFilePosixPermissions;
extern const CFStringRef NSFileOwnerAccountID;
extern const CFStringRef NSFileGroupOwnerAccountID;
extern const CFStringRef NSFileOwnerAccountName;
extern const CFStringRef NSFileGroupOwnerAccountName;
extern const CFStringRef NSFileReferenceCount;
extern const CFStringRef NSFileSystemNumber;
extern const CFStringRef NSFileSystemFileNumber;
extern const CFStringRef NSFileTypeDirectory;
extern const CFStringRef NSFileTypeRegular;
extern const CFStringRef NSFileTypeSymbolicLink;
extern const CFStringRef NSFileTypeCharacterSpecial;
extern const CFStringRef NSFileTypeBlockSpecial;
extern const CFStringRef NSFileTypeSocket;
extern const CFStringRef NSFileTypeUnknown;
/* NSUserDefaults' domain names (NSUserDefaults.h declares them for
 * Objective-C). */
extern const CFStringRef NSGlobalDomain;
extern const CFStringRef NSArgumentDomain;
extern const CFStringRef NSRegistrationDomain;
extern const CFStringRef NSUserDefaultsDidChangeNotification;
/* NSKeyedArchiver.h declares these for Objective-C. */
extern const CFStringRef NSInvalidArchiveOperationException;
extern const CFStringRef NSInvalidUnarchiveOperationException;
extern const CFStringRef NSKeyedArchiveRootObjectKey;
/* The run loop modes (NSRunLoop.h declares them for Objective-C). */
extern const CFStringRef NSDefaultRunLoopMode;
extern const CFStringRef NSRunLoopCommonModes;
/* NSThread's notifications (NSThread.h declares them for Objective-C). */
extern const CFStringRef NSWillBecomeMultiThreadedNotification;
extern const CFStringRef NSThreadWillExitNotification;
/* NSKeyValueCoding.h declares it for Objective-C. */
extern const CFStringRef NSUndefinedKeyException;
/* The change dictionary's keys (NSKeyValueObserving.h declares them for
 * Objective-C). */
extern const CFStringRef NSKeyValueChangeKindKey;
extern const CFStringRef NSKeyValueChangeNewKey;
extern const CFStringRef NSKeyValueChangeOldKey;
extern const CFStringRef NSKeyValueChangeIndexesKey;
extern const CFStringRef NSKeyValueChangeNotificationIsPriorKey;
/* NSUndoManager's notification names (NSUndoManager.h declares them for
 * Objective-C). */
extern const CFStringRef NSUndoManagerCheckpointNotification;
extern const CFStringRef NSUndoManagerWillUndoChangeNotification;
extern const CFStringRef NSUndoManagerWillRedoChangeNotification;
extern const CFStringRef NSUndoManagerDidUndoChangeNotification;
extern const CFStringRef NSUndoManagerDidRedoChangeNotification;
extern const CFStringRef NSUndoManagerDidOpenUndoGroupNotification;
extern const CFStringRef NSUndoManagerWillCloseUndoGroupNotification;
extern const CFStringRef NSUndoManagerDidCloseUndoGroupNotification;
/* The value transformer names (NSValueTransformer.h declares them for
 * Objective-C). */
extern const CFStringRef NSNegateBooleanTransformerName;
extern const CFStringRef NSIsNilTransformerName;
extern const CFStringRef NSIsNotNilTransformerName;
extern const CFStringRef NSKeyedUnarchiveFromDataTransformerName;
/* NSTask's notification name (NSTask.h declares it for Objective-C). */
extern const CFStringRef NSTaskDidTerminateNotification;
#endif
NSRange NSUnionRange(NSRange range1, NSRange range2);
NSRange NSIntersectionRange(NSRange range1, NSRange range2);

/* "date time program[pid:tid] message" on standard error. */
void NSLog(QuasarNSStringRef format, ...);
void NSLogv(QuasarNSStringRef format, __builtin_va_list args);

QuasarNSStringRef NSHomeDirectory(void);
QuasarNSStringRef NSTemporaryDirectory(void);
QuasarNSStringRef NSUserName(void);
QuasarNSStringRef NSFullUserName(void);

#include <Foundation/NSPathUtilities.h>
/* macOS locations (~/Documents, /Library/...), not translated to Linux ones. */
QuasarNSArrayRef NSSearchPathForDirectoriesInDomains(NSSearchPathDirectory directory, NSSearchPathDomainMask domainMask,
                                               Boolean expandTilde);

NSUInteger NSPageSize(void);
NSUInteger NSLogPageSize(void);
NSUInteger NSRoundUpToMultipleOfPageSize(NSUInteger bytes);
NSUInteger NSRoundDownToMultipleOfPageSize(NSUInteger bytes);
unsigned long long NSRealMemoryAvailable(void);

CF_EXTERN_C_END

#ifdef __OBJC__
/* The file classes (F3b). */
#include <Foundation/NSFileManager.h>
#include <Foundation/NSFileHandle.h>
/* Property lists (F4a) and JSON (F4b). */
#include <Foundation/NSPropertyList.h>
#include <Foundation/NSJSONSerialization.h>
/* Defaults (F4c). */
#include <Foundation/NSUserDefaults.h>
/* Keyed archiving (F4d). */
#include <Foundation/NSKeyedArchiver.h>
/* AppleScript's error path (REAL_APPLICATIONS.md RD-8). */
#include <Foundation/NSAppleScript.h>
/* Desktop services answered without the service (REAL_APPLICATIONS.md
 * RD-10). */
#include <Foundation/NSUserNotification.h>
#include <Foundation/NSAppleEventManager.h>
#include <Foundation/NSURLRequest.h>
#endif

#endif
