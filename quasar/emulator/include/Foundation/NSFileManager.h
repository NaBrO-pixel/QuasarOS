/* Quasar SDK: NSFileManager and NSDirectoryEnumerator (docs/FOUNDATION.md
 * F3b). Written for Quasar from Apple's public documentation of
 * Foundation; not an Apple header. Declares only what Quasar implements.
 * Paths are used on the host as given; directory listings are sorted by
 * name. */
#ifndef QUASAR_NSFILEMANAGER_H
#define QUASAR_NSFILEMANAGER_H

#include <Foundation/NSObjCRuntime.h>
#include <Foundation/NSEnumerator.h>
#include <Foundation/NSPathUtilities.h>

@class NSString, NSArray, NSDictionary, NSData, NSURL, NSError;

typedef NSString *NSFileAttributeKey;
typedef NSString *NSFileAttributeType;
extern NSFileAttributeKey const NSFileType;
extern NSFileAttributeKey const NSFileSize;
extern NSFileAttributeKey const NSFileModificationDate;
extern NSFileAttributeKey const NSFileCreationDate;
extern NSFileAttributeKey const NSFilePosixPermissions;
extern NSFileAttributeKey const NSFileOwnerAccountID;
extern NSFileAttributeKey const NSFileGroupOwnerAccountID;
extern NSFileAttributeKey const NSFileOwnerAccountName;
extern NSFileAttributeKey const NSFileGroupOwnerAccountName;
extern NSFileAttributeKey const NSFileReferenceCount;
extern NSFileAttributeKey const NSFileSystemNumber;
extern NSFileAttributeKey const NSFileSystemFileNumber;
extern NSFileAttributeType const NSFileTypeDirectory;
extern NSFileAttributeType const NSFileTypeRegular;
extern NSFileAttributeType const NSFileTypeSymbolicLink;
extern NSFileAttributeType const NSFileTypeCharacterSpecial;
extern NSFileAttributeType const NSFileTypeBlockSpecial;
extern NSFileAttributeType const NSFileTypeSocket;
extern NSFileAttributeType const NSFileTypeUnknown;

typedef NSUInteger NSDirectoryEnumerationOptions;
enum {
    NSDirectoryEnumerationSkipsSubdirectoryDescendants = 1 << 0,
    NSDirectoryEnumerationSkipsPackageDescendants = 1 << 1,
    NSDirectoryEnumerationSkipsHiddenFiles = 1 << 2
};

/* NSCocoaErrorDomain codes used by the file methods. */
enum {
    NSFileNoSuchFileError = 4,
    NSFileReadUnknownError = 256,
    NSFileReadNoPermissionError = 257,
    NSFileReadInvalidFileNameError = 258,
    NSFileReadNoSuchFileError = 260,
    NSFileReadInapplicableStringEncodingError = 261,
    NSFileReadUnsupportedSchemeError = 262,
    NSFileWriteUnknownError = 512,
    NSFileWriteNoPermissionError = 513,
    NSFileWriteInvalidFileNameError = 514,
    NSFileWriteFileExistsError = 516,
    NSFileWriteInapplicableStringEncodingError = 517,
    NSFileWriteUnsupportedSchemeError = 518,
    NSFileWriteOutOfSpaceError = 640,
    NSFileWriteVolumeReadOnlyError = 642
};

@interface NSDirectoryEnumerator : NSEnumerator
- (id)nextObject;
- (NSArray *)allObjects;
- (void)skipDescendants;
- (void)skipDescendents;
@property (readonly) NSUInteger level;
@property (readonly, copy) NSDictionary *fileAttributes;
@end

@interface NSFileManager : NSObject
@property (class, readonly, strong) NSFileManager *defaultManager;
- (BOOL)fileExistsAtPath:(NSString *)path;
- (BOOL)fileExistsAtPath:(NSString *)path isDirectory:(BOOL *)isDirectory;
- (BOOL)isReadableFileAtPath:(NSString *)path;
- (BOOL)isWritableFileAtPath:(NSString *)path;
- (BOOL)isExecutableFileAtPath:(NSString *)path;
- (BOOL)isDeletableFileAtPath:(NSString *)path;
- (NSDictionary *)attributesOfItemAtPath:(NSString *)path error:(NSError **)error;
- (BOOL)setAttributes:(NSDictionary *)attributes ofItemAtPath:(NSString *)path error:(NSError **)error;
- (NSArray *)contentsOfDirectoryAtPath:(NSString *)path error:(NSError **)error;
- (NSArray *)contentsOfDirectoryAtURL:(NSURL *)url includingPropertiesForKeys:(NSArray *)keys
                              options:(NSDirectoryEnumerationOptions)mask error:(NSError **)error;
- (NSArray *)subpathsOfDirectoryAtPath:(NSString *)path error:(NSError **)error;
- (NSArray *)subpathsAtPath:(NSString *)path;
- (NSDirectoryEnumerator *)enumeratorAtPath:(NSString *)path;
- (BOOL)createDirectoryAtPath:(NSString *)path withIntermediateDirectories:(BOOL)createIntermediates
                   attributes:(NSDictionary *)attributes error:(NSError **)error;
- (BOOL)createDirectoryAtURL:(NSURL *)url withIntermediateDirectories:(BOOL)createIntermediates
                  attributes:(NSDictionary *)attributes error:(NSError **)error;
- (BOOL)createFileAtPath:(NSString *)path contents:(NSData *)data attributes:(NSDictionary *)attr;
- (NSData *)contentsAtPath:(NSString *)path;
- (BOOL)contentsEqualAtPath:(NSString *)path1 andPath:(NSString *)path2;
- (BOOL)copyItemAtPath:(NSString *)srcPath toPath:(NSString *)dstPath error:(NSError **)error;
- (BOOL)moveItemAtPath:(NSString *)srcPath toPath:(NSString *)dstPath error:(NSError **)error;
- (BOOL)removeItemAtPath:(NSString *)path error:(NSError **)error;
- (BOOL)linkItemAtPath:(NSString *)srcPath toPath:(NSString *)dstPath error:(NSError **)error;
- (BOOL)copyItemAtURL:(NSURL *)srcURL toURL:(NSURL *)dstURL error:(NSError **)error;
- (BOOL)moveItemAtURL:(NSURL *)srcURL toURL:(NSURL *)dstURL error:(NSError **)error;
- (BOOL)removeItemAtURL:(NSURL *)URL error:(NSError **)error;
- (BOOL)linkItemAtURL:(NSURL *)srcURL toURL:(NSURL *)dstURL error:(NSError **)error;
- (BOOL)createSymbolicLinkAtPath:(NSString *)path withDestinationPath:(NSString *)destPath error:(NSError **)error;
- (NSString *)destinationOfSymbolicLinkAtPath:(NSString *)path error:(NSError **)error;
@property (readonly, copy) NSString *currentDirectoryPath;
- (BOOL)changeCurrentDirectoryPath:(NSString *)path;
- (NSArray *)URLsForDirectory:(NSSearchPathDirectory)directory inDomains:(NSSearchPathDomainMask)domainMask;
@property (readonly, copy) NSURL *temporaryDirectory;
@property (readonly, copy) NSURL *homeDirectoryForCurrentUser;
- (NSString *)displayNameAtPath:(NSString *)path;
- (const char *)fileSystemRepresentationWithPath:(NSString *)path;
- (NSString *)stringWithFileSystemRepresentation:(const char *)str length:(NSUInteger)len;
@end

#endif
