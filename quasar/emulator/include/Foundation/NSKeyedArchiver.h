/* Quasar SDK: NSCoder, NSKeyedArchiver, NSKeyedUnarchiver and the NSCoding
 * protocols (docs/FOUNDATION.md F4d). Written for Quasar from Apple's
 * public documentation of Foundation; not an Apple header. Declares only
 * what Quasar implements: unkeyed coding, delegates and
 * -classForKeyedArchiver are planned. */
#ifndef QUASAR_NSKEYEDARCHIVER_H
#define QUASAR_NSKEYEDARCHIVER_H

#include <Foundation/NSObjCRuntime.h>
#include <Foundation/NSPropertyList.h>
#include <Foundation/NSGeometry.h>

@class NSString, NSData, NSMutableData, NSSet, NSError, NSCoder;

@protocol NSCoding
- (void)encodeWithCoder:(NSCoder *)coder;
- (instancetype)initWithCoder:(NSCoder *)coder;
@end

@protocol NSSecureCoding <NSCoding>
@property (class, readonly) BOOL supportsSecureCoding;
@end

typedef NSInteger NSDecodingFailurePolicy;
enum {
    NSDecodingFailurePolicyRaiseException = 0,
    NSDecodingFailurePolicySetErrorAndReturn = 1
};

enum {
    NSCoderReadCorruptError = 4864,
    NSCoderValueNotFoundError = 4865,
    NSCoderInvalidValueError = 4866
};

extern NSString *const NSInvalidArchiveOperationException;
extern NSString *const NSInvalidUnarchiveOperationException;
extern NSString *const NSKeyedArchiveRootObjectKey;

@interface NSCoder : NSObject
@property (readonly) BOOL allowsKeyedCoding;
@property (readonly) BOOL requiresSecureCoding;
- (void)encodeObject:(id)object forKey:(NSString *)key;
- (void)encodeConditionalObject:(id)object forKey:(NSString *)key;
- (void)encodeBool:(BOOL)value forKey:(NSString *)key;
- (void)encodeInt:(int)value forKey:(NSString *)key;
- (void)encodeInt32:(int)value forKey:(NSString *)key;
- (void)encodeInt64:(long long)value forKey:(NSString *)key;
- (void)encodeInteger:(NSInteger)value forKey:(NSString *)key;
- (void)encodeFloat:(float)value forKey:(NSString *)key;
- (void)encodeDouble:(double)value forKey:(NSString *)key;
- (void)encodeBytes:(const unsigned char *)bytes length:(NSUInteger)length forKey:(NSString *)key;
- (BOOL)containsValueForKey:(NSString *)key;
- (id)decodeObjectForKey:(NSString *)key;
- (id)decodeObjectOfClass:(Class)cls forKey:(NSString *)key;
- (id)decodeObjectOfClasses:(NSSet *)classes forKey:(NSString *)key;
- (BOOL)decodeBoolForKey:(NSString *)key;
- (int)decodeIntForKey:(NSString *)key;
- (int)decodeInt32ForKey:(NSString *)key;
- (long long)decodeInt64ForKey:(NSString *)key;
- (NSInteger)decodeIntegerForKey:(NSString *)key;
- (float)decodeFloatForKey:(NSString *)key;
- (double)decodeDoubleForKey:(NSString *)key;
- (const unsigned char *)decodeBytesForKey:(NSString *)key returnedLength:(NSUInteger *)lengthp;
@end

/* Points, sizes and rectangles, encoded as NSStringFromPoint and its
 * siblings write them (APPKIT.md AD-13). */
@interface NSCoder (NSGeometryCoding)
- (void)encodePoint:(NSPoint)point forKey:(NSString *)key;
- (void)encodeSize:(NSSize)size forKey:(NSString *)key;
- (void)encodeRect:(NSRect)rect forKey:(NSString *)key;
- (NSPoint)decodePointForKey:(NSString *)key;
- (NSSize)decodeSizeForKey:(NSString *)key;
- (NSRect)decodeRectForKey:(NSString *)key;
@end

@interface NSKeyedArchiver : NSCoder
+ (NSData *)archivedDataWithRootObject:(id)object requiringSecureCoding:(BOOL)requiresSecureCoding error:(NSError **)error;
+ (NSData *)archivedDataWithRootObject:(id)rootObject;
+ (BOOL)archiveRootObject:(id)rootObject toFile:(NSString *)path;
- (instancetype)init;
- (instancetype)initRequiringSecureCoding:(BOOL)requiresSecureCoding;
- (instancetype)initForWritingWithMutableData:(NSMutableData *)data;
@property (readwrite) BOOL requiresSecureCoding;
@property NSPropertyListFormat outputFormat;
@property (readonly, strong) NSData *encodedData;
- (void)finishEncoding;
@end

@interface NSKeyedUnarchiver : NSCoder
+ (id)unarchivedObjectOfClass:(Class)cls fromData:(NSData *)data error:(NSError **)error;
+ (id)unarchivedObjectOfClasses:(NSSet *)classes fromData:(NSData *)data error:(NSError **)error;
+ (id)unarchiveTopLevelObjectWithData:(NSData *)data error:(NSError **)error;
+ (id)unarchiveObjectWithData:(NSData *)data;
+ (id)unarchiveObjectWithFile:(NSString *)path;
- (instancetype)initForReadingFromData:(NSData *)data error:(NSError **)error;
- (instancetype)initForReadingWithData:(NSData *)data;
@property (readwrite) BOOL requiresSecureCoding;
@property NSDecodingFailurePolicy decodingFailurePolicy;
@property (readonly, strong) NSError *error;
- (void)finishDecoding;
@end

#endif
