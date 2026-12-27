/* Quasar SDK: NSDocumentController (docs/FRAMEWORKS.md §7i): the types
 * come from the main bundle's CFBundleDocumentTypes (CFBundleTypeName,
 * CFBundleTypeExtensions, CFBundleTypeRole, NSDocumentClass). The first
 * instance made is the shared one. The recent documents list and
 * reviewing unsaved documents are not provided.
 * Written for Quasar from Apple's public documentation; not an Apple
 * header. */
#ifndef QUASAR_NSDOCUMENTCONTROLLER_H
#define QUASAR_NSDOCUMENTCONTROLLER_H

#include <AppKit/NSDocument.h>

@interface NSDocumentController : NSObject
@property (class, readonly, strong) __kindof NSDocumentController *sharedDocumentController;
@property (readonly, copy) NSArray *documents;
- (void)addDocument:(NSDocument *)document;
- (void)removeDocument:(NSDocument *)document;
@property (nullable, readonly, strong) __kindof NSDocument *currentDocument;
- (nullable __kindof NSDocument *)documentForWindow:(NSWindow *)window;
- (nullable __kindof NSDocument *)documentForURL:(NSURL *)url;
@property (readonly) BOOL hasEditedDocuments;
@property (readonly, copy) NSArray *documentClassNames;
@property (nullable, readonly, copy) NSString *defaultType;
- (nullable Class)documentClassForType:(NSString *)typeName;
- (nullable NSString *)displayNameForType:(NSString *)typeName;
- (NSArray *)fileExtensionsFromType:(NSString *)typeName;
- (nullable NSString *)typeForContentsOfURL:(NSURL *)url error:(NSError **)outError;
- (nullable __kindof NSDocument *)makeUntitledDocumentOfType:(NSString *)typeName error:(NSError **)outError;
- (nullable __kindof NSDocument *)makeDocumentWithContentsOfURL:(NSURL *)url ofType:(NSString *)typeName error:(NSError **)outError;
- (nullable __kindof NSDocument *)openUntitledDocumentAndDisplay:(BOOL)displayDocument error:(NSError **)outError;
- (void)openDocumentWithContentsOfURL:(NSURL *)url
                              display:(BOOL)displayDocument
                    completionHandler:(void (^)(NSDocument *_Nullable document, BOOL documentWasAlreadyOpen, NSError *_Nullable error))completionHandler;
- (nullable NSArray *)URLsFromRunningOpenPanel;
- (void)newDocument:(nullable id)sender;
- (void)openDocument:(nullable id)sender;
@end

#endif
