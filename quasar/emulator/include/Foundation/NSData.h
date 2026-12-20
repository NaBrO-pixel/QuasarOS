/* Quasar SDK: NSData and NSMutableData (docs/OBJC_RUNTIME.md §7, milestone O5).
 * Written for Quasar from Apple's public documentation of Foundation; not
 * an Apple header. Declares only what Quasar implements. */
#ifndef QUASAR_NSDATA_H
#define QUASAR_NSDATA_H

#include <Foundation/NSObjCRuntime.h>

@class NSString, NSURL, NSError;

typedef NSUInteger NSDataReadingOptions;
enum {
    NSDataReadingMappedIfSafe = 1 << 0,
    NSDataReadingUncached = 1 << 1,
    NSDataReadingMappedAlways = 1 << 3
};
typedef NSUInteger NSDataWritingOptions;
enum {
    NSDataWritingAtomic = 1 << 0,
    NSDataWritingWithoutOverwriting = 1 << 1
};

@interface NSData : NSObject
+ (instancetype)data;
+ (instancetype)dataWithBytes:(const void *)bytes length:(NSUInteger)length;
+ (instancetype)dataWithData:(NSData *)data;
- (instancetype)init;
- (instancetype)initWithBytes:(const void *)bytes length:(NSUInteger)length;
@property (readonly) NSUInteger length;
@property (readonly) const void *bytes;
- (void)getBytes:(void *)buffer length:(NSUInteger)length;
- (BOOL)isEqualToData:(NSData *)other;
- (NSData *)subdataWithRange:(NSRange)range;
- (id)copyWithZone:(NSZone *)zone;
- (id)mutableCopyWithZone:(NSZone *)zone;
/* Files (F3b). The reading options are accepted and ignored: files are read. */
+ (instancetype)dataWithContentsOfFile:(NSString *)path;
+ (instancetype)dataWithContentsOfFile:(NSString *)path options:(NSDataReadingOptions)opts error:(NSError **)error;
+ (instancetype)dataWithContentsOfURL:(NSURL *)url;
+ (instancetype)dataWithContentsOfURL:(NSURL *)url options:(NSDataReadingOptions)opts error:(NSError **)error;
- (instancetype)initWithContentsOfFile:(NSString *)path;
- (instancetype)initWithContentsOfURL:(NSURL *)url;
- (BOOL)writeToFile:(NSString *)path atomically:(BOOL)atomically;
- (BOOL)writeToFile:(NSString *)path options:(NSDataWritingOptions)opts error:(NSError **)error;
- (BOOL)writeToURL:(NSURL *)url atomically:(BOOL)atomically;
- (BOOL)writeToURL:(NSURL *)url options:(NSDataWritingOptions)opts error:(NSError **)error;
@end

@interface NSMutableData : NSData
+ (instancetype)dataWithLength:(NSUInteger)length;
+ (instancetype)dataWithCapacity:(NSUInteger)aNumItems;
@property (readonly) void *mutableBytes;
- (void)appendBytes:(const void *)bytes length:(NSUInteger)length;
- (void)appendData:(NSData *)other;
- (void)setLength:(NSUInteger)length;
- (void)increaseLengthBy:(NSUInteger)extraLength;
@end

#endif
