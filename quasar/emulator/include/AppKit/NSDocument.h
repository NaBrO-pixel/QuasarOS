/* Quasar SDK: NSDocument (docs/FRAMEWORKS.md §7i). Window nibs are not
 * loaded (A9): override makeWindowControllers. Autosaving, versions,
 * printing and file wrappers are not provided.
 * Written for Quasar from Apple's public documentation; not an Apple
 * header. */
#ifndef QUASAR_NSDOCUMENT_H
#define QUASAR_NSDOCUMENT_H

#include <Foundation/Foundation.h>
#include <AppKit/NSWindowController.h>
#include <AppKit/NSSavePanel.h>

typedef NS_ENUM(NSUInteger, NSDocumentChangeType) {
    NSChangeDone = 0,
    NSChangeUndone = 1,
    NSChangeCleared = 2,
    NSChangeRedone = 5,
    NSChangeDiscardable = 256,
};
typedef NS_ENUM(NSUInteger, NSSaveOperationType) {
    NSSaveOperation = 0,
    NSSaveAsOperation = 1,
    NSSaveToOperation = 2,
};

@interface NSDocument : NSObject
- (instancetype)init;
- (nullable instancetype)initWithType:(NSString *)typeName error:(NSError **)outError;
- (nullable instancetype)initWithContentsOfURL:(NSURL *)url ofType:(NSString *)typeName error:(NSError **)outError;
@property (nullable, copy) NSURL *fileURL;
@property (nullable, copy) NSString *fileType;
@property (copy) NSString *displayName;
@property (readonly, getter=isDocumentEdited) BOOL documentEdited;
- (void)updateChangeCount:(NSDocumentChangeType)change;
@property (nullable, strong) NSUndoManager *undoManager;
@property BOOL hasUndoManager;
@property (readonly, copy) NSArray *windowControllers;
- (void)addWindowController:(NSWindowController *)windowController;
- (void)removeWindowController:(NSWindowController *)windowController;
- (void)makeWindowControllers;
@property (nullable, readonly, copy) NSString *windowNibName;
- (void)showWindows;
@property (nullable, readonly) NSWindow *windowForSheet;
/* Override one pair: the data methods' defaults raise. */
- (BOOL)readFromData:(NSData *)data ofType:(NSString *)typeName error:(NSError **)outError;
- (nullable NSData *)dataOfType:(NSString *)typeName error:(NSError **)outError;
- (BOOL)readFromURL:(NSURL *)url ofType:(NSString *)typeName error:(NSError **)outError;
- (BOOL)writeToURL:(NSURL *)url ofType:(NSString *)typeName error:(NSError **)outError;
- (BOOL)saveToURL:(NSURL *)url ofType:(NSString *)typeName forSaveOperation:(NSSaveOperationType)saveOperation error:(NSError **)outError;
- (void)saveToURL:(NSURL *)url
               ofType:(NSString *)typeName
     forSaveOperation:(NSSaveOperationType)saveOperation
    completionHandler:(void (^)(NSError *_Nullable errorOrNil))completionHandler;
- (BOOL)revertToContentsOfURL:(NSURL *)url ofType:(NSString *)typeName error:(NSError **)outError;
- (BOOL)prepareSavePanel:(NSSavePanel *)savePanel;
- (void)saveDocument:(nullable id)sender;
- (void)saveDocumentAs:(nullable id)sender;
- (void)saveDocumentTo:(nullable id)sender;
- (void)revertDocumentToSaved:(nullable id)sender;
/* The answer is sent as - (void)document:(NSDocument *)doc
 * shouldClose:(BOOL)shouldClose contextInfo:(void *)contextInfo. */
- (void)canCloseDocumentWithDelegate:(id)delegate shouldCloseSelector:(nullable SEL)shouldCloseSelector contextInfo:(nullable void *)contextInfo;
- (void)close;
@end

#endif
