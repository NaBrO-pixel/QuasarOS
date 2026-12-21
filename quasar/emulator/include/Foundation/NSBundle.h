/* Quasar SDK: NSBundle (docs/FOUNDATION.md F3c). Written for Quasar from
 * Apple's public documentation of Foundation; not an Apple header.
 * Declares only what Quasar implements (localized strings: F4e). One directory gives one NSBundle;
 * loading code is not supported (-load is YES only for the main bundle). */
#ifndef QUASAR_NSBUNDLE_H
#define QUASAR_NSBUNDLE_H

#include <Foundation/NSObjCRuntime.h>

@class NSString, NSArray, NSDictionary, NSURL;

@interface NSBundle : NSObject
@property (class, readonly, strong) NSBundle *mainBundle;
@property (class, readonly, copy) NSArray *allBundles;
+ (instancetype)bundleWithPath:(NSString *)path;
+ (instancetype)bundleWithURL:(NSURL *)url;
+ (NSBundle *)bundleWithIdentifier:(NSString *)identifier;
- (instancetype)initWithPath:(NSString *)path;
- (instancetype)initWithURL:(NSURL *)url;
@property (readonly, copy) NSString *bundlePath;
@property (readonly, copy) NSURL *bundleURL;
@property (readonly, copy) NSString *resourcePath;
@property (readonly, copy) NSURL *resourceURL;
@property (readonly, copy) NSString *executablePath;
@property (readonly, copy) NSURL *executableURL;
@property (readonly, copy) NSString *bundleIdentifier;
@property (readonly, copy) NSDictionary *infoDictionary;
@property (readonly, copy) NSDictionary *localizedInfoDictionary;
- (id)objectForInfoDictionaryKey:(NSString *)key;
@property (readonly, copy) NSString *developmentLocalization;
@property (readonly, copy) NSArray *localizations;
@property (readonly, copy) NSArray *preferredLocalizations;
+ (NSArray *)preferredLocalizationsFromArray:(NSArray *)localizationsArray;
+ (NSArray *)preferredLocalizationsFromArray:(NSArray *)localizationsArray forPreferences:(NSArray *)preferencesArray;
/* F4e: the string for key in <tableName>.strings ("Localizable" for nil);
 * a missing key gives value when it is not empty, else the key. */
- (NSString *)localizedStringForKey:(NSString *)key value:(NSString *)value table:(NSString *)tableName;
- (BOOL)load;
@property (readonly, getter=isLoaded) BOOL loaded;
- (NSString *)pathForResource:(NSString *)name ofType:(NSString *)ext;
- (NSString *)pathForResource:(NSString *)name ofType:(NSString *)ext inDirectory:(NSString *)subpath;
- (NSURL *)URLForResource:(NSString *)name withExtension:(NSString *)ext;
- (NSURL *)URLForResource:(NSString *)name withExtension:(NSString *)ext subdirectory:(NSString *)subpath;
- (NSArray *)URLsForResourcesWithExtension:(NSString *)ext subdirectory:(NSString *)subpath;
- (NSArray *)pathsForResourcesOfType:(NSString *)ext inDirectory:(NSString *)subpath;
@end

#define NSLocalizedString(key, comment) \
    [[NSBundle mainBundle] localizedStringForKey:(key) value:@"" table:nil]
#define NSLocalizedStringFromTable(key, tbl, comment) \
    [[NSBundle mainBundle] localizedStringForKey:(key) value:@"" table:(tbl)]
#define NSLocalizedStringFromTableInBundle(key, tbl, bundle, comment) \
    [(bundle) localizedStringForKey:(key) value:@"" table:(tbl)]
#define NSLocalizedStringWithDefaultValue(key, tbl, bundle, val, comment) \
    [(bundle) localizedStringForKey:(key) value:(val) table:(tbl)]

#endif
