/* Quasar SDK: NSFileHandle (docs/FOUNDATION.md F3b). Written for Quasar
 * from Apple's public documentation of Foundation; not an Apple header.
 * Declares only what Quasar implements: blocking reads and writes over a
 * file descriptor. The run-loop methods (readInBackgroundAndNotify ...)
 * are not provided. */
#ifndef QUASAR_NSFILEHANDLE_H
#define QUASAR_NSFILEHANDLE_H

#include <Foundation/NSObjCRuntime.h>
#include <Foundation/NSException.h>

@class NSString, NSData, NSURL, NSError, NSArray;

extern NSExceptionName const NSFileHandleOperationException;
/* Their values are their own names (Apple does not document them). */
extern NSString * const NSFileHandleReadCompletionNotification;
extern NSString * const NSFileHandleNotificationDataItem;

@interface NSFileHandle : NSObject
+ (instancetype)fileHandleForReadingAtPath:(NSString *)path;
+ (instancetype)fileHandleForWritingAtPath:(NSString *)path;
+ (instancetype)fileHandleForUpdatingAtPath:(NSString *)path;
+ (instancetype)fileHandleForReadingFromURL:(NSURL *)url error:(NSError **)error;
+ (instancetype)fileHandleForWritingToURL:(NSURL *)url error:(NSError **)error;
+ (instancetype)fileHandleForUpdatingURL:(NSURL *)url error:(NSError **)error;
@property (class, readonly, strong) NSFileHandle *fileHandleWithStandardInput;
@property (class, readonly, strong) NSFileHandle *fileHandleWithStandardOutput;
@property (class, readonly, strong) NSFileHandle *fileHandleWithStandardError;
@property (class, readonly, strong) NSFileHandle *fileHandleWithNullDevice;
- (instancetype)initWithFileDescriptor:(int)fd;
- (instancetype)initWithFileDescriptor:(int)fd closeOnDealloc:(BOOL)closeopt;
@property (readonly) int fileDescriptor;

/* These raise NSFileHandleOperationException when the operation fails. */
@property (readonly, copy) NSData *availableData;
- (NSData *)readDataToEndOfFile;
- (NSData *)readDataOfLength:(NSUInteger)length;
- (void)writeData:(NSData *)data;
@property (readonly) unsigned long long offsetInFile;
- (unsigned long long)seekToEndOfFile;
- (void)seekToFileOffset:(unsigned long long)offset;
- (void)truncateFileAtOffset:(unsigned long long)offset;
- (void)synchronizeFile;
- (void)closeFile;

/* These return NO or nil and set *error when the operation fails. */
- (NSData *)readDataToEndOfFileAndReturnError:(NSError **)error;
- (NSData *)readDataUpToLength:(NSUInteger)length error:(NSError **)error;
- (BOOL)writeData:(NSData *)data error:(NSError **)error;
- (BOOL)getOffset:(unsigned long long *)offsetInFile error:(NSError **)error;
- (BOOL)seekToEndReturningOffset:(unsigned long long *)offsetInFile error:(NSError **)error;
- (BOOL)seekToOffset:(unsigned long long)offset error:(NSError **)error;
- (BOOL)truncateAtOffset:(unsigned long long)offset error:(NSError **)error;
- (BOOL)synchronizeAndReturnError:(NSError **)error;
- (BOOL)closeAndReturnError:(NSError **)error;
/* Background reading (REAL_APPLICATIONS.md R4c): the current thread's
 * run loop watches the descriptor (the default mode, or the modes given);
 * when it is readable, one read of at most 64 KiB is posted as
 * NSFileHandleReadCompletionNotification, the data under
 * NSFileHandleNotificationDataItem (empty at end of file; on a read error,
 * empty, with the errno under @"NSFileHandleError"). One notification per
 * call; a call while a read is pending changes nothing; nil or no modes
 * raise NSInvalidArgumentException (Quasar's choice). */
- (void)readInBackgroundAndNotify;
- (void)readInBackgroundAndNotifyForModes:(NSArray *)modes;
@end

#endif
