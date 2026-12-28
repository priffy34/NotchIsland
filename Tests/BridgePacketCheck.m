#import <Foundation/Foundation.h>
#import "../BridgePacket.h"
#import <ImageIO/ImageIO.h>
#import <CoreGraphics/CoreGraphics.h>
static NSDictionary *decode(NSData *data) {
    return data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
}
int main(void) {
    @autoreleasepool {
        BridgePacket *encoder=[BridgePacket new];
        NSData *a=[@"synthetic-alpha" dataUsingEncoding:NSUTF8StringEncoding];
        NSData *b=[@"synthetic-beta" dataUsingEncoding:NSUTF8StringEncoding];
        NSDictionary *first=@{@"title":@"fixture",@"artworkData":a,@"elapsed":@1};
        NSCAssert([decode([encoder encode:first])[@"artworkData"] isEqual:[a base64EncodedStringWithOptions:0]],@"first artwork");
        NSCAssert([encoder encode:first]==nil,@"duplicate");
        NSDictionary *next=decode([encoder encode:@{@"title":@"fixture",@"artworkData":a,@"elapsed":@2}]);
        NSCAssert([next[@"sameArt"] boolValue] && !next[@"artworkData"],@"same art");
        NSDictionary *gap=decode([encoder encode:@{@"title":@"fixture",@"elapsed":@3}]);
        NSCAssert(gap && !gap[@"sameArt"] && !gap[@"artworkData"],@"empty packet");
        NSCAssert([decode([encoder encode:@{@"title":@"fixture",@"artworkData":a,@"elapsed":@4}])[@"sameArt"] boolValue],@"resume cached art");
        NSCAssert([decode([encoder encode:@{@"title":@"fixture",@"artworkData":b,@"elapsed":@4}])[@"artworkData"] isEqual:[b base64EncodedStringWithOptions:0]],@"new art");
        NSMutableData *large=[NSMutableData dataWithLength:3*1024*1024];
        NSDictionary *invalid=decode([encoder encode:@{@"title":@"fixture",@"artworkData":large,@"elapsed":@5}]);
        NSCAssert(invalid && !invalid[@"artworkData"] && !invalid[@"sameArt"],@"invalid oversized art must not be sent");
        NSMutableData *pixels=[NSMutableData dataWithLength:1024*1024*4];
        arc4random_buf(pixels.mutableBytes,pixels.length);
        CGColorSpaceRef color=CGColorSpaceCreateDeviceRGB();
        CGDataProviderRef provider=CGDataProviderCreateWithCFData((__bridge CFDataRef)pixels);
        CGImageRef image=CGImageCreate(1024,1024,8,32,4096,color,(CGBitmapInfo)kCGImageAlphaNoneSkipLast,provider,NULL,false,kCGRenderingIntentDefault);
        NSMutableData *png=[NSMutableData data];
        CGImageDestinationRef dest=CGImageDestinationCreateWithData((__bridge CFMutableDataRef)png,CFSTR("public.png"),1,NULL);
        CGImageDestinationAddImage(dest,image,NULL);
        NSCAssert(CGImageDestinationFinalize(dest) && png.length>2*1024*1024,@"large synthetic artwork fixture");
        CFRelease(dest);CGImageRelease(image);CGDataProviderRelease(provider);CGColorSpaceRelease(color);
        NSDictionary *resized=decode([encoder encode:@{@"title":@"fixture",@"artworkData":png,@"elapsed":@6}]);
        NSData *thumb=[[NSData alloc] initWithBase64EncodedString:resized[@"artworkData"] options:0];
        CGImageSourceRef src=CGImageSourceCreateWithData((__bridge CFDataRef)thumb,NULL);
        CGImageRef decoded=CGImageSourceCreateImageAtIndex(src,0,NULL);
        NSCAssert(decoded && CGImageGetWidth(decoded)==320 && CGImageGetHeight(decoded)==320,@"bounded real thumbnail");
        CGImageRelease(decoded);CFRelease(src);
        puts("PASS bridge packet deduplication, gaps, reappearance, changed art and invalid oversized data");
    }
}
