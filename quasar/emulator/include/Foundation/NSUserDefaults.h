/* Quasar SDK: NSUserDefaults (docs/FOUNDATION.md F4c). Written for Quasar
 * from Apple's public documentation of Foundation; not an Apple header.
 * Declares only what Quasar implements: the URL methods are planned. */
#ifndef QUASAR_NSUSERDEFAULTS_H
#define QUASAR_NSUSERDEFAULTS_H

#include <Foundation/NSObjCRuntime.h>

@class NSString, NSArray, NSDictionary, NSData;

extern NSString *const NSGlobalDomain;
extern NSString *const NSArgumentDomain;
extern NSString *const NSRegistrationDomain;
/* Posted (object: the defaults object) after a value or a persistent or
 * volatile domain is set or removed through it. */
extern NSString *const NSUserDefaultsDidChangeNotification;

@interface NSUserDefaults : NSObject
+ (NSUserDefaults *)standardUserDefaults;
+ (void)resetStandardUserDefaults;
- (instancetype)init;
- (instancetype)initWithSuiteName:(NSString *)suitename;

- (id)objectForKey:(NSString *)defaultName;
- (void)setObject:(id)value forKey:(NSString *)defaultName;
- (void)removeObjectForKey:(NSString *)defaultName;
- (NSString *)stringForKey:(NSString *)defaultName;
- (NSArray *)arrayForKey:(NSString *)defaultName;
- (NSDictionary *)dictionaryForKey:(NSString *)defaultName;
- (NSData *)dataForKey:(NSString *)defaultName;
- (NSArray *)stringArrayForKey:(NSString *)defaultName;
- (NSInteger)integerForKey:(NSString *)defaultName;
- (float)floatForKey:(NSString *)defaultName;
- (double)doubleForKey:(NSString *)defaultName;
- (BOOL)boolForKey:(NSString *)defaultName;
- (void)setInteger:(NSInteger)value forKey:(NSString *)defaultName;
- (void)setFloat:(float)value forKey:(NSString *)defaultName;
- (void)setDouble:(double)value forKey:(NSString *)defaultName;
- (void)setBool:(BOOL)value forKey:(NSString *)defaultName;

- (void)registerDefaults:(NSDictionary *)registrationDictionary;
- (void)addSuiteNamed:(NSString *)suiteName;
- (void)removeSuiteNamed:(NSString *)suiteName;
- (NSDictionary *)dictionaryRepresentation;

@property (readonly, copy) NSArray *volatileDomainNames;
- (NSDictionary *)volatileDomainForName:(NSString *)domainName;
- (void)setVolatileDomain:(NSDictionary *)domain forName:(NSString *)domainName;
- (void)removeVolatileDomainForName:(NSString *)domainName;
- (NSDictionary *)persistentDomainForName:(NSString *)domainName;
- (void)setPersistentDomain:(NSDictionary *)domain forName:(NSString *)domainName;
- (void)removePersistentDomainForName:(NSString *)domainName;

- (BOOL)synchronize;
- (BOOL)objectIsForcedForKey:(NSString *)key;
- (BOOL)objectIsForcedForKey:(NSString *)key inDomain:(NSString *)domain;
@end

#endif
