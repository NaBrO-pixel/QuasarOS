/* Quasar SDK: NSImage (docs/FRAMEWORKS.md §7b): one bitmap
 * representation, from PNG or JPEG data, files, CGImages or drawing.
 * Written for Quasar from Apple's public documentation; not an Apple
 * header. Declares only what Quasar implements. */
#ifndef QUASAR_NSIMAGE_H
#define QUASAR_NSIMAGE_H

#include <Foundation/Foundation.h>
#include <CoreGraphics/CoreGraphics.h>
#include <AppKit/NSGraphics.h>
#include <AppKit/NSImageRep.h>
@class NSGraphicsContext;

typedef NSString *NSImageName;

@interface NSImage : NSObject
/* Decoding from a nib (APPKIT.md A9c2b, NIBS.md §10); encoding is
 * not implemented. */
- (instancetype)initWithCoder:(NSCoder *)coder;
/* Looks in the main bundle's resources (name, or with .png, .jpg, .jpeg). */
+ (NSImage *)imageNamed:(NSImageName)name;
+ (instancetype)imageWithSize:(NSSize)size flipped:(BOOL)drawingHandlerShouldBeCalledWithFlippedContext drawingHandler:(BOOL (^)(NSRect dstRect))drawingHandler;
- (instancetype)initWithSize:(NSSize)size;
- (instancetype)initWithData:(NSData *)data;
- (instancetype)initWithContentsOfFile:(NSString *)fileName;
- (instancetype)initWithContentsOfURL:(NSURL *)url;
- (instancetype)initWithCGImage:(CGImageRef)cgImage size:(NSSize)size;
@property NSSize size;
@property(readonly, getter=isValid) BOOL valid;
@property(getter=isTemplate) BOOL template;
@property(readonly, copy) NSArray *representations;
- (void)addRepresentation:(NSImageRep *)imageRep;
- (void)removeRepresentation:(NSImageRep *)imageRep;
/* nil: TIFF is not written. */
@property(readonly) NSData *TIFFRepresentation;
- (void)lockFocus;
- (void)lockFocusFlipped:(BOOL)flipped;
- (void)unlockFocus;
- (CGImageRef)CGImageForProposedRect:(NSRect *)proposedDestRect context:(NSGraphicsContext *)referenceContext hints:(NSDictionary *)hints;
- (void)drawInRect:(NSRect)rect;
- (void)drawInRect:(NSRect)dstSpacePortionRect fromRect:(NSRect)srcSpacePortionRect operation:(NSCompositingOperation)op fraction:(CGFloat)requestedAlpha;
- (void)drawInRect:(NSRect)dstSpacePortionRect fromRect:(NSRect)srcSpacePortionRect operation:(NSCompositingOperation)op fraction:(CGFloat)requestedAlpha
    respectFlipped:(BOOL)respectContextIsFlipped hints:(NSDictionary *)hints;
- (void)drawAtPoint:(NSPoint)point fromRect:(NSRect)fromRect operation:(NSCompositingOperation)op fraction:(CGFloat)delta;
- (NSImageName)name;
- (BOOL)setName:(NSImageName)name;
@end

#endif
