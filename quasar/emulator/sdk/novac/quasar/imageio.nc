// quasar.imageio: NovaC bindings for Quasar's ImageIO subset
// (docs/FRAMEWORKS.md §6a): image sources and destinations for PNG and
// JPEG. CF arguments (CFDataRef, CFURLRef, CFStringRef, CFDictionaryRef,
// CFArrayRef) are c_void* here, as in quasar.coregraphics.
@mode(controlled) module quasar.imageio;
import quasar.coregraphics;

public struct CGImageSource;
public struct CGImageDestination;
public typedef CGImageSource* CGImageSourceRef;
public typedef CGImageDestination* CGImageDestinationRef;
public typedef i32 CGImageSourceStatus;
public constexpr CGImageSourceStatus kCGImageStatusUnexpectedEOF = -5;
public constexpr CGImageSourceStatus kCGImageStatusInvalidData = -4;
public constexpr CGImageSourceStatus kCGImageStatusUnknownType = -3;
public constexpr CGImageSourceStatus kCGImageStatusReadingHeader = -2;
public constexpr CGImageSourceStatus kCGImageStatusIncomplete = -1;
public constexpr CGImageSourceStatus kCGImageStatusComplete = 0;

extern "C" {
    public static c_void* kCGImageDestinationLossyCompressionQuality;
    public static c_void* kCGImagePropertyPixelWidth;
    public static c_void* kCGImagePropertyPixelHeight;
    public static c_void* kCGImagePropertyHasAlpha;

    public coregraphics.CFTypeID CGImageSourceGetTypeID();
    public c_void* CGImageSourceCopyTypeIdentifiers();
    public CGImageSourceRef CGImageSourceCreateWithData(c_void* data, c_void* options);
    public CGImageSourceRef CGImageSourceCreateWithURL(c_void* url, c_void* options);
    public CGImageSourceRef CGImageSourceCreateWithDataProvider(coregraphics.CGDataProviderRef provider, c_void* options);
    public c_void* CGImageSourceGetType(CGImageSourceRef source);
    public usize CGImageSourceGetCount(CGImageSourceRef source);
    public CGImageSourceStatus CGImageSourceGetStatus(CGImageSourceRef source);
    public CGImageSourceStatus CGImageSourceGetStatusAtIndex(CGImageSourceRef source, usize index);
    public coregraphics.CGImageRef CGImageSourceCreateImageAtIndex(CGImageSourceRef source, usize index, c_void* options);
    public c_void* CGImageSourceCopyPropertiesAtIndex(CGImageSourceRef source, usize index, c_void* options);

    public coregraphics.CFTypeID CGImageDestinationGetTypeID();
    public c_void* CGImageDestinationCopyTypeIdentifiers();
    public CGImageDestinationRef CGImageDestinationCreateWithURL(c_void* url, c_void* type, usize count, c_void* options);
    public CGImageDestinationRef CGImageDestinationCreateWithData(c_void* data, c_void* type, usize count, c_void* options);
    public void CGImageDestinationAddImage(CGImageDestinationRef dest, coregraphics.CGImageRef image, c_void* properties);
    public coregraphics.Boolean CGImageDestinationFinalize(CGImageDestinationRef dest);
}
