/* Quasar SDK: NSPasteboard (docs/FRAMEWORKS.md §7d, docs/APPKIT.md A5).
 * Written for Quasar from Apple's public documentation; not an Apple
 * header. Only what Quasar implements is declared. */
#ifndef QUASAR_APPKIT_NSPASTEBOARD_H
#define QUASAR_APPKIT_NSPASTEBOARD_H

#import <Foundation/Foundation.h>

typedef NSString *NSPasteboardType;
typedef NSString *NSPasteboardName;
typedef NSString *NSPasteboardReadingOptionKey;

extern NSPasteboardType const NSPasteboardTypeString;
extern NSPasteboardType const NSPasteboardTypePNG;
extern NSPasteboardType const NSPasteboardTypeTIFF;
extern NSPasteboardType const NSPasteboardTypeFileURL;
extern NSPasteboardType const NSPasteboardTypeURL;
extern NSPasteboardType const NSPasteboardTypeRTF;
extern NSPasteboardType const NSPasteboardTypeHTML;
/* The older names (REAL_APPLICATIONS.md RD-10): NSStringPboardType is
 * NSPasteboardTypeString, NSURLPboardType is "public.url"; filenames
 * (NSFilenamesPboardType, whose value is its own name) are not translated
 * from file URLs yet (planned). */
extern NSPasteboardType const NSStringPboardType;
extern NSPasteboardType const NSURLPboardType;
extern NSPasteboardType const NSFilenamesPboardType;
extern NSPasteboardName const NSPasteboardNameGeneral;
extern NSPasteboardName const NSPasteboardNameFind;
extern NSPasteboardName const NSPasteboardNameDrag;

@interface NSPasteboard : NSObject
@property (class, readonly, strong) NSPasteboard *generalPasteboard;
+ (NSPasteboard *)pasteboardWithName:(NSPasteboardName)name;
+ (NSPasteboard *)pasteboardWithUniqueName;
@property (readonly, copy) NSPasteboardName name;
@property (readonly) NSInteger changeCount;
@property (readonly, copy) NSArray *types;
- (NSInteger)clearContents;
- (NSInteger)declareTypes:(NSArray *)newTypes owner:(id)newOwner;
- (NSInteger)addTypes:(NSArray *)newTypes owner:(id)newOwner;
- (BOOL)setData:(NSData *)data forType:(NSPasteboardType)dataType;
- (BOOL)setString:(NSString *)string forType:(NSPasteboardType)dataType;
- (NSData *)dataForType:(NSPasteboardType)dataType;
- (NSString *)stringForType:(NSPasteboardType)dataType;
- (NSPasteboardType)availableTypeFromArray:(NSArray *)types;
- (BOOL)writeObjects:(NSArray *)objects;
- (NSArray *)readObjectsForClasses:(NSArray *)classArray options:(NSDictionary *)options;
- (BOOL)canReadObjectForClasses:(NSArray *)classArray options:(NSDictionary *)options;
@end

#endif
