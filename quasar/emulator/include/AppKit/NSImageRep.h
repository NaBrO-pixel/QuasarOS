/* Quasar SDK: NSImageRep and NSBitmapImageRep (docs/FRAMEWORKS.md §7b):
 * 8-bit RGBA bitmaps (premultiplied, alpha last), PNG and JPEG output.
 * Written for Quasar from Apple's public documentation; not an Apple
 * header. Declares only what Quasar implements. */
#ifndef QUASAR_NSIMAGEREP_H
#define QUASAR_NSIMAGEREP_H

#include <Foundation/Foundation.h>
#include <CoreGraphics/CoreGraphics.h>
@class NSColor;

@interface NSImageRep : NSObject
@end

typedef enum {
    NSBitmapImageFileTypeTIFF = 0,
    NSBitmapImageFileTypeBMP = 1,
    NSBitmapImageFileTypeGIF = 2,
    NSBitmapImageFileTypeJPEG = 3,
    NSBitmapImageFileTypePNG = 4,
    NSBitmapImageFileTypeJPEG2000 = 5
} NSBitmapImageFileType;
typedef NSString *NSBitmapImageRepPropertyKey;
extern NSBitmapImageRepPropertyKey const NSImageCompressionFactor;
typedef NSUInteger NSBitmapFormat;

@interface NSBitmapImageRep : NSImageRep
/* Decoding from a nib (APPKIT.md A9c2b, NIBS.md §10); encoding is
 * not implemented. */
- (instancetype)initWithCoder:(NSCoder *)coder;
- (instancetype)initWithCGImage:(CGImageRef)cgImage;
- (instancetype)initWithData:(NSData *)data;
+ (instancetype)imageRepWithData:(NSData *)data;
/* planes NULL (or its first plane NULL), 8 bits per sample, 3 or 4
 * samples, not planar, rows of width*4 bytes (or 0): anything else is nil. */
- (instancetype)initWithBitmapDataPlanes:(unsigned char **)planes pixelsWide:(NSInteger)width pixelsHigh:(NSInteger)height
                           bitsPerSample:(NSInteger)bps samplesPerPixel:(NSInteger)spp hasAlpha:(BOOL)alpha isPlanar:(BOOL)isPlanar
                          colorSpaceName:(NSString *)colorSpaceName bytesPerRow:(NSInteger)rBytes bitsPerPixel:(NSInteger)pBits;
@property(readonly) NSInteger pixelsWide;
@property(readonly) NSInteger pixelsHigh;
@property NSSize size;
@property(readonly) NSInteger bitsPerPixel;
@property(readonly) NSInteger bitsPerSample;
@property(readonly) NSInteger samplesPerPixel;
@property(readonly) BOOL hasAlpha;
@property(readonly, getter=isPlanar) BOOL planar;
@property(readonly) NSInteger bytesPerRow;
@property(readonly) NSBitmapFormat bitmapFormat;
@property(readonly) unsigned char *bitmapData;
@property(readonly) CGImageRef CGImage;
/* y = 0 is the top row; nil outside the image. */
- (NSColor *)colorAtX:(NSInteger)x y:(NSInteger)y;
- (void)setColor:(NSColor *)color atX:(NSInteger)x y:(NSInteger)y;
- (void)getPixel:(NSUInteger *)p atX:(NSInteger)x y:(NSInteger)y;
- (void)setPixel:(NSUInteger *)p atX:(NSInteger)x y:(NSInteger)y;
/* PNG and JPEG (NSImageCompressionFactor) only; nil for the others. */
- (NSData *)representationUsingType:(NSBitmapImageFileType)storageType properties:(NSDictionary *)properties;
/* nil: TIFF is not written. */
@property(readonly) NSData *TIFFRepresentation;
- (BOOL)draw;
- (BOOL)drawInRect:(NSRect)rect;
@end

#endif
