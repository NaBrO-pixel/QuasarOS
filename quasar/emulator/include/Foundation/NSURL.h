/* Quasar SDK: NSURL, NSURLComponents and NSURLQueryItem
 * (docs/FOUNDATION.md F3a). Written for Quasar from Apple's public
 * documentation of Foundation and RFC 3986; not an Apple header. NSURL is
 * toll-free bridged with CFURL. A string that is not an RFC 3986 reference
 * gives nil (for every SDK; macOS 14's encodes it instead). */
#ifndef QUASAR_NSURL_H
#define QUASAR_NSURL_H

#include <Foundation/NSObjCRuntime.h>
#include <Foundation/NSString.h>
#include <Foundation/NSCharacterSet.h>

@class NSArray;
@class NSNumber;
@class NSError;

/* Resource keys for -getResourceValue:forKey:error: (the strings are
 * Quasar's choice: each constant's name). */
typedef NSString *NSURLResourceKey;
extern NSURLResourceKey const NSURLIsRegularFileKey;
extern NSURLResourceKey const NSURLIsDirectoryKey;
extern NSURLResourceKey const NSURLFileSizeKey;
extern NSURLResourceKey const NSURLFileAllocatedSizeKey;
extern NSURLResourceKey const NSURLTotalFileAllocatedSizeKey;

@interface NSURL : NSObject
+ (instancetype)URLWithString:(NSString *)URLString;
+ (instancetype)URLWithString:(NSString *)URLString relativeToURL:(NSURL *)baseURL;
+ (NSURL *)fileURLWithPath:(NSString *)path;
+ (NSURL *)fileURLWithPath:(NSString *)path isDirectory:(BOOL)isDir;
+ (NSURL *)fileURLWithPath:(NSString *)path relativeToURL:(NSURL *)baseURL;
+ (NSURL *)fileURLWithPathComponents:(NSArray *)components;
/* baseURL is not used. */
+ (NSURL *)fileURLWithFileSystemRepresentation:(const char *)path isDirectory:(BOOL)isDir relativeToURL:(NSURL *)baseURL;
- (instancetype)initWithString:(NSString *)URLString;
- (instancetype)initWithString:(NSString *)URLString relativeToURL:(NSURL *)baseURL;
- (instancetype)initFileURLWithPath:(NSString *)path;
- (instancetype)initFileURLWithPath:(NSString *)path isDirectory:(BOOL)isDir;
@property (readonly, copy) NSString *absoluteString;
@property (readonly, copy) NSURL *absoluteURL;
@property (readonly, copy) NSString *relativeString;
@property (readonly, copy) NSURL *baseURL;
@property (readonly, copy) NSString *scheme;
@property (readonly, copy) NSString *host;
@property (readonly, copy) NSNumber *port;
@property (readonly, copy) NSString *user;
@property (readonly, copy) NSString *password;
@property (readonly, copy) NSString *path;
@property (readonly, copy) NSString *relativePath;
@property (readonly, copy) NSString *query;
@property (readonly, copy) NSString *fragment;
@property (readonly, copy) NSString *resourceSpecifier;
@property (readonly, getter=isFileURL) BOOL fileURL;
@property (readonly) BOOL hasDirectoryPath;
@property (readonly, copy) NSArray *pathComponents;
@property (readonly, copy) NSString *lastPathComponent;
@property (readonly, copy) NSString *pathExtension;
- (NSURL *)URLByAppendingPathComponent:(NSString *)pathComponent;
- (NSURL *)URLByAppendingPathComponent:(NSString *)pathComponent isDirectory:(BOOL)isDirectory;
@property (readonly, copy) NSURL *URLByDeletingLastPathComponent;
- (NSURL *)URLByAppendingPathExtension:(NSString *)pathExtension;
@property (readonly, copy) NSURL *URLByDeletingPathExtension;
/* Both remove "." and ".." segments; neither resolves symbolic links. */
@property (readonly, copy) NSURL *standardizedURL;
@property (readonly, copy) NSURL *URLByStandardizingPath;
@property (readonly) const char *fileSystemRepresentation;
- (BOOL)getFileSystemRepresentation:(char *)buffer maxLength:(NSUInteger)maxBufferLength;
- (id)copyWithZone:(NSZone *)zone;
/* File URLs only (the item itself; a symbolic link is not followed). YES
 * with nil for a key Quasar does not know, and for the sizes of an item
 * that is not a regular file; NO with error 260 for a missing item and
 * 262 for a URL that is not a file URL. */
- (BOOL)getResourceValue:(id *)value forKey:(NSURLResourceKey)key error:(NSError **)error;
@end

@interface NSURLQueryItem : NSObject
+ (instancetype)queryItemWithName:(NSString *)name value:(NSString *)value;
- (instancetype)initWithName:(NSString *)name value:(NSString *)value;
@property (readonly) NSString *name;
@property (readonly) NSString *value;
- (id)copyWithZone:(NSZone *)zone;
@end

@interface NSURLComponents : NSObject
+ (instancetype)componentsWithURL:(NSURL *)url resolvingAgainstBaseURL:(BOOL)resolve;
+ (instancetype)componentsWithString:(NSString *)URLString;
- (instancetype)init;
- (instancetype)initWithURL:(NSURL *)url resolvingAgainstBaseURL:(BOOL)resolve;
- (instancetype)initWithString:(NSString *)URLString;
@property (readonly, copy) NSURL *URL;
- (NSURL *)URLRelativeToURL:(NSURL *)baseURL;
@property (readonly, copy) NSString *string;
@property (copy) NSString *scheme;
@property (copy) NSString *user;
@property (copy) NSString *password;
@property (copy) NSString *host;
@property (copy) NSNumber *port;
@property (copy) NSString *path;
@property (copy) NSString *query;
@property (copy) NSString *fragment;
@property (copy) NSString *percentEncodedUser;
@property (copy) NSString *percentEncodedPassword;
@property (copy) NSString *percentEncodedHost;
@property (copy) NSString *percentEncodedPath;
@property (copy) NSString *percentEncodedQuery;
@property (copy) NSString *percentEncodedFragment;
@property (copy) NSArray *queryItems;
- (id)copyWithZone:(NSZone *)zone;
@end

@interface NSString (NSURLUtilities)
- (NSString *)stringByAddingPercentEncodingWithAllowedCharacters:(NSCharacterSet *)allowedCharacters;
@property (readonly, copy) NSString *stringByRemovingPercentEncoding;
@end

@interface NSCharacterSet (NSURLUtilities)
@property (class, readonly, copy) NSCharacterSet *URLUserAllowedCharacterSet;
@property (class, readonly, copy) NSCharacterSet *URLPasswordAllowedCharacterSet;
@property (class, readonly, copy) NSCharacterSet *URLHostAllowedCharacterSet;
@property (class, readonly, copy) NSCharacterSet *URLPathAllowedCharacterSet;
@property (class, readonly, copy) NSCharacterSet *URLQueryAllowedCharacterSet;
@property (class, readonly, copy) NSCharacterSet *URLFragmentAllowedCharacterSet;
@end

#endif
