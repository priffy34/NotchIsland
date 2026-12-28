#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN
// The wire encoder retains metadata and a 32-byte artwork digest rather than
// the full bitmap. A missing artwork packet does not discard the last digest.
@interface BridgePacket : NSObject
- (nullable NSData *)encode:(NSDictionary *)packet;
@end
NS_ASSUME_NONNULL_END
