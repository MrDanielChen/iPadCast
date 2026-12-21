// Thin declarations for the public Syphon 5 APIs. The runtime embedded in OBS
// does not include the SDK headers. See THIRD-PARTY-video.md for attribution.
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>

@interface SyphonMetalServer : NSObject
- (instancetype)initWithName:(NSString *)name device:(id<MTLDevice>)device options:(NSDictionary *)options;
@property (readonly) BOOL hasClients;
- (void)publishFrameTexture:(id<MTLTexture>)texture onCommandBuffer:(id<MTLCommandBuffer>)buffer
               imageRegion:(NSRect)region flipped:(BOOL)flipped;
- (id<MTLTexture>)newFrameImage;
- (void)stop;
@end
