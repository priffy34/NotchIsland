#import "BridgePacket.h"
#import <CommonCrypto/CommonDigest.h>
#import <ImageIO/ImageIO.h>

static const NSUInteger largeArtwork = 2 * 1024 * 1024;
static const NSUInteger maximumArtwork = 64 * 1024 * 1024;

static NSData *artworkDigest(NSData *data) {
    if (!data.length || data.length > maximumArtwork) return nil;
    unsigned char bytes[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(data.bytes, (CC_LONG)data.length, bytes);
    return [NSData dataWithBytes:bytes length:sizeof(bytes)];
}

static NSData *wireArtwork(NSData *data) {
    if (data.length <= largeArtwork) return data;
    // The SwiftUI client displays a 320px thumbnail. Losslessly encode that
    // dimension for large incoming bitmaps rather than transferring megabytes.
    CGImageSourceRef source = CGImageSourceCreateWithData((__bridge CFDataRef)data, NULL);
    if (!source) return nil;
    NSDictionary *options = @{(__bridge NSString *)kCGImageSourceCreateThumbnailFromImageAlways:@YES,
                              (__bridge NSString *)kCGImageSourceThumbnailMaxPixelSize:@320,
                              (__bridge NSString *)kCGImageSourceShouldCacheImmediately:@YES};
    CGImageRef image = CGImageSourceCreateThumbnailAtIndex(source, 0, (__bridge CFDictionaryRef)options);
    CFRelease(source);
    if (!image) return nil;
    NSMutableData *output = [NSMutableData data];
    CGImageDestinationRef dest = CGImageDestinationCreateWithData((__bridge CFMutableDataRef)output, CFSTR("public.png"), 1, NULL);
    BOOL ok = NO;
    if (dest) {
        CGImageDestinationAddImage(dest, image, NULL);
        ok = CGImageDestinationFinalize(dest);
        CFRelease(dest);
    }
    CGImageRelease(image);
    return ok ? output : nil;
}

@implementation BridgePacket {
    NSDictionary *_previous;
    NSData *_lastDigest;
    BOOL _previousHadCover;
}
- (NSData *)encode:(NSDictionary *)packet {
    id raw = packet[@"artworkData"];
    NSData *cover = [raw isKindOfClass:NSData.class] ? raw : nil;
    NSData *digest = artworkDigest(cover);
    BOOL hasCover = digest != nil;
    BOOL same = hasCover && [_lastDigest isEqualToData:digest];
    NSMutableDictionary *metadata = [packet mutableCopy];
    [metadata removeObjectForKey:@"artworkData"];
    [metadata removeObjectForKey:@"sameArt"];
    if ([_previous isEqual:metadata] && _previousHadCover == hasCover && (!hasCover || same)) return nil;

    NSMutableDictionary *out = [metadata mutableCopy];
    NSData *encodedArt = nil;
    if (same) out[@"sameArt"] = @YES;
    else if (hasCover) {
        encodedArt = wireArtwork(cover);
        if (encodedArt.length) out[@"artworkData"] = [encodedArt base64EncodedStringWithOptions:0];
    }
    if (![NSJSONSerialization isValidJSONObject:out]) return nil;
    NSData *wire = [NSJSONSerialization dataWithJSONObject:out options:0 error:nil];
    if (wire) {
        _previous = [metadata copy];
        _previousHadCover = same || encodedArt.length > 0;
        if (encodedArt.length) _lastDigest = digest;
    }
    return wire;
}
@end
