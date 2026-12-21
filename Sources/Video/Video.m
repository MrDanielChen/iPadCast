#import "Video.h"
#import "SyphonAPI.h"
#import <VideoToolbox/VideoToolbox.h>
#import <CoreText/CoreText.h>
#import <os/lock.h>

// UxPlay delivers one complete Annex B access unit per callback, with optional
// VPS/SPS/PPS before the first slice. Support 3- and 4-byte start codes.
static size_t startCode(const uint8_t *src, size_t n, size_t offset, size_t *payload) {
    while (offset + 3 <= n) {
        const uint8_t *one = memchr(src + offset + 2, 1, n - offset - 2);
        if (!one) break;
        size_t i = one - src;
        if (!src[i-1] && !src[i-2]) {
            *payload = i + 1;
            return i - (i >= offset + 3 && !src[i-3] ? 3 : 2);
        }
        offset = i + 1;
    }
    *payload = n;
    return n;
}

static NSDictionary *pixelAttributes(void) {
    return @{
        (id)kCVPixelBufferPixelFormatTypeKey: @(kCVPixelFormatType_32BGRA),
        (id)kCVPixelBufferMetalCompatibilityKey: @YES,
        (id)kCVPixelBufferIOSurfacePropertiesKey: @{}
    };
}

@interface LCVideo : NSObject {
@public
    dispatch_queue_t _queue;
    dispatch_semaphore_t _slots;
    LCVideoStats _stats;
    os_unfair_lock _snapshotLock;
    LCVideoStats _snapshot;
    LCVideoPreview _preview;
    void *_context;
    id<MTLCommandQueue> _commands;
    SyphonMetalServer *_server;
    CVMetalTextureCacheRef _textures;
    BOOL _hevc;
    NSData *_sets[3];
    CMVideoFormatDescriptionRef _format;
    VTDecompressionSessionRef _decoder;
    CVPixelBufferPoolRef _testPool;
    NSData *_chart;
    int32_t _chartWidth, _chartHeight;
}
@end

@implementation LCVideo

- (instancetype)initWithName:(NSString *)name {
    self = [super init];
    if (!self) return nil;
    _queue = dispatch_queue_create("iPadCast.video", dispatch_queue_attr_make_with_qos_class(
        DISPATCH_QUEUE_SERIAL, QOS_CLASS_USER_INITIATED, 0));
    _slots = dispatch_semaphore_create(4);
    _snapshotLock = OS_UNFAIR_LOCK_INIT;
    id<MTLDevice> device = MTLCreateSystemDefaultDevice();
    _commands = [device newCommandQueue];
    if (!_commands || CVMetalTextureCacheCreate(NULL, NULL, device, NULL, &_textures)) return nil;
    _server = [[SyphonMetalServer alloc] initWithName:name device:device options:nil];
    return _server ? self : nil;
}

- (void)closeDecoder {
    if (_decoder) {
        VTDecompressionSessionInvalidate(_decoder);
        CFRelease(_decoder);
        _decoder = NULL;
    }
    if (_format) {
        CFRelease(_format);
        _format = NULL;
    }
    _stats.hardware = false;
}

// Remove the last image even with no clients attached. Otherwise a client
// joining after a disconnect can recover the previous presentation. Keep the
// same dimensions and server UUID. This control frame never reaches preview or
// increments the source counters.
- (void)blank {
    id<MTLTexture> output = [_server newFrameImage];
    if (!output) return;
    MTLTextureDescriptor *desc = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:output.pixelFormat
        width:output.width height:output.height mipmapped:NO];
    desc.usage = MTLTextureUsageRenderTarget | MTLTextureUsageShaderRead;
    id<MTLTexture> blank = [_commands.device newTextureWithDescriptor:desc];

    MTLRenderPassDescriptor *pass = [MTLRenderPassDescriptor renderPassDescriptor];
    // Under memory pressure, clear the shared output directly as a fallback.
    pass.colorAttachments[0].texture = blank ?: output;
    pass.colorAttachments[0].loadAction = MTLLoadActionClear;
    pass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0);
    pass.colorAttachments[0].storeAction = MTLStoreActionStore;
    id<MTLCommandBuffer> buffer = [_commands commandBuffer];
    [[buffer renderCommandEncoderWithDescriptor:pass] endEncoding];
    if (blank) {
        [_server publishFrameTexture:blank onCommandBuffer:buffer
                         imageRegion:NSMakeRect(0, 0, output.width, output.height) flipped:NO];
    }
    [buffer commit];
    [buffer waitUntilCompleted];
}

- (void)reset {
    if (_stats.published) [self blank];
    [self closeDecoder];
    for (int i = 0; i < 3; i++) _sets[i] = nil;
    if (_testPool) {
        CVPixelBufferPoolRelease(_testPool);
        _testPool = NULL;
    }
    _chart = nil;
    if (_textures) CVMetalTextureCacheFlush(_textures, 0);
    _stats = (LCVideoStats){0};
}

- (void)dealloc {
    [self reset];
    if (_textures) CFRelease(_textures);
}

- (void)snapshot {
    os_unfair_lock_lock(&_snapshotLock);
    _snapshot = _stats;
    os_unfair_lock_unlock(&_snapshotLock);
}

- (void)fail:(OSStatus)code {
    _stats.lastError = code;
    _stats.errors++;
    _stats.dropped++;
}

- (void)publish:(CVPixelBufferRef)image {
    _stats.decoded++;
    _stats.width = (int32_t)CVPixelBufferGetWidth(image);
    _stats.height = (int32_t)CVPixelBufferGetHeight(image);
    if (_preview) _preview(_context, image);

    // Keep the decoder's IOSurface alive through GPU completion. The texture
    // is the full, unscaled VideoToolbox image, independent of the app window.
    CVMetalTextureRef wrapped = NULL;
    CVReturn result = CVMetalTextureCacheCreateTextureFromImage(NULL, _textures, image, NULL,
        MTLPixelFormatBGRA8Unorm, _stats.width, _stats.height, 0, &wrapped);
    if (result) { [self fail:result]; return; }
    id<MTLTexture> texture = CVMetalTextureGetTexture(wrapped);
    id<MTLCommandBuffer> buffer = [_commands commandBuffer];
    if (buffer && texture) {
        // OBS's Syphon client addresses row height-1 as the top row. Convert
        // top-down CVPixelBuffer rows to Syphon's bottom-up convention once.
        [_server publishFrameTexture:texture onCommandBuffer:buffer
                         imageRegion:NSMakeRect(0, 0, _stats.width, _stats.height) flipped:YES];
        [buffer commit];
        [buffer waitUntilCompleted];
        if (buffer.status == MTLCommandBufferStatusCompleted) _stats.published++;
        else [self fail:(OSStatus)(buffer.error.code ?: kCVReturnError)];
    } else {
        [self fail:kCVReturnError];
    }
    CFRelease(wrapped);
}

- (OSStatus)openDecoder {
    size_t count = _hevc ? 3 : 2;
    const uint8_t *pointers[3];
    size_t sizes[3];
    for (size_t i = 0; i < count; i++) {
        if (!_sets[i]) return kVTVideoDecoderBadDataErr;
        pointers[i] = _sets[i].bytes;
        sizes[i] = _sets[i].length;
    }
    OSStatus result = _hevc
        ? CMVideoFormatDescriptionCreateFromHEVCParameterSets(NULL, count, pointers, sizes, 4, NULL, &_format)
        : CMVideoFormatDescriptionCreateFromH264ParameterSets(NULL, count, pointers, sizes, 4, &_format);
    if (result) return result;
    CMVideoDimensions size = CMVideoFormatDescriptionGetDimensions(_format);
    if (size.width <= 0 || size.height <= 0 || size.width > 4096 || size.height > 4096 ||
        (int64_t)size.width * size.height > 4096 * 2304) {
        [self closeDecoder];
        return kVTVideoDecoderUnsupportedDataFormatErr;
    }

    // VideoToolbox performs the stream's YCbCr -> BGRA conversion. No LUT,
    // artificial sharpening, contrast, or saturation changes are applied.
    NSDictionary *spec = @{ (id)kVTVideoDecoderSpecification_EnableHardwareAcceleratedVideoDecoder: @YES };
    result = VTDecompressionSessionCreate(NULL, _format, (__bridge CFDictionaryRef)spec,
        (__bridge CFDictionaryRef)pixelAttributes(), NULL, &_decoder);
    if (result) {
        [self closeDecoder];
        return result;
    }
    VTSessionSetProperty(_decoder, kVTDecompressionPropertyKey_RealTime, kCFBooleanTrue);
    CFTypeRef hardware = NULL;
    VTSessionCopyProperty(_decoder, kVTDecompressionPropertyKey_UsingHardwareAcceleratedVideoDecoder,
                          NULL, &hardware);
    _stats.hardware = hardware && CFEqual(hardware, kCFBooleanTrue);
    if (hardware) CFRelease(hardware);
    return noErr;
}

- (void)decode:(NSMutableData *)input {
    NSMutableData * __attribute__((objc_precise_lifetime)) sample = input;
    OSStatus result = _decoder ? noErr : [self openDecoder];
    if (result) { [self fail:result]; return; }

    size_t size = sample.length;
    CMBlockBufferRef block = NULL;
    CMSampleBufferRef frame = NULL;
    // The block borrows sample's bytes. With both decode flags clear the
    // VideoToolbox output callback completes before the call returns.
    result = CMBlockBufferCreateWithMemoryBlock(NULL, sample.mutableBytes, size, kCFAllocatorNull,
        NULL, 0, size, 0, &block);
    if (!result) result = CMSampleBufferCreateReady(NULL, block, _format, 1, 0, NULL, 1, &size, &frame);
    if (!result) {
        __block CVPixelBufferRef output = NULL;
        __block OSStatus decodeStatus = noErr;
        result = VTDecompressionSessionDecodeFrameWithOutputHandler(_decoder, frame, 0, NULL,
            ^(OSStatus status, VTDecodeInfoFlags flags, CVImageBufferRef image, CMTime pts, CMTime duration) {
                (void)pts;
                (void)duration;
                decodeStatus = status;
                if (!status && image && !(flags & kVTDecodeInfo_FrameDropped))
                    output = CVPixelBufferRetain(image);
            });
        if (!result) result = decodeStatus;
        if (!result && output) [self publish:output];
        if (!result && !output) _stats.dropped++;
        if (output) CVPixelBufferRelease(output);
    }
    if (frame) CFRelease(frame);
    if (block) CFRelease(block);
    if (result) {
        [self fail:result];
        if (result == kVTInvalidSessionErr || result == kVTVideoDecoderMalfunctionErr) [self closeDecoder];
    }
}

- (void)push:(NSData *)data hevc:(BOOL)hevc {
    if (hevc != _hevc) {
        [self closeDecoder];
        for (int i = 0; i < 3; i++) _sets[i] = nil;
        _hevc = hevc;
    }
    const uint8_t *bytes = data.bytes;
    size_t n = data.length, pos;
    if (startCode(bytes, n, 0, &pos) != 0 || pos >= n) {
        [self fail:kVTVideoDecoderBadDataErr];
        return;
    }
    NSMutableData *sample = [NSMutableData dataWithCapacity:n];
    BOOL hasSlice = NO;
    unsigned units = 0;
    while (pos < n) {
        size_t next;
        size_t end = startCode(bytes, n, pos, &next);
        size_t length = end - pos;
        const uint8_t *nal = bytes + pos;
        if (length < (hevc ? 2u : 1u) || (nal[0] & 0x80) || ++units > 4096) {
            [self fail:kVTVideoDecoderBadDataErr];
            return;
        }
        int type = hevc ? (nal[0] >> 1) & 63 : nal[0] & 31;
        int parameter = type - (hevc ? 32 : 7);
        if (parameter >= 0 && parameter < (hevc ? 3 : 2)) {
            if (length > 65535) { [self fail:kVTVideoDecoderBadDataErr]; return; }
            NSData *set = [NSData dataWithBytes:nal length:length];
            if (![_sets[parameter] isEqualToData:set]) {
                [self closeDecoder];
                _sets[parameter] = set;
            }
        } else {
            if (hevc ? type < 32 : (type > 0 && type <= 5)) hasSlice = YES;
            uint32_t bigEndianLength = CFSwapInt32HostToBig((uint32_t)length);
            [sample appendBytes:&bigEndianLength length:4];
            [sample appendBytes:nal length:length];
        }
        pos = next;
    }
    if (hasSlice) [self decode:sample];
}

// Top-down image with an asymmetric chart: coloured upper bars, grey lower
// ramp, 1/2/3 px line pairs, a four-sided white border and a moving timing mark.
static NSData *calibrationChart(int w, int h) {
    NSMutableData *data = [NSMutableData dataWithLength:(size_t)w * h * 4];
    const uint32_t bars[] = {0xfff4f4f4, 0xffe6e600, 0xff00e6e6, 0xff00e600,
                             0xffe600e6, 0xffe60000, 0xff0000e6, 0xff101010};
    int inset = MAX(1, h / 400);
    for (int y = 0; y < h; y++) {
        uint32_t *row = (uint32_t *)data.mutableBytes + (size_t)y * w;
        for (int x = 0; x < w; x++) {
            uint32_t rgb = 0xff101722;
            if (y < 5*h/9) {
                rgb = bars[8*x/w];
            } else if (y >= 7*h/9 && y < 8*h/9) {
                rgb = 0xff000000 + ((16*x/w) * 17) * 0x010101;
            } else if (y >= 8*h/9 && x < 3*w/4) {
                int lineWidth = (4*x/w) + 1;
                rgb = (x/lineWidth) % 2 ? 0xffffffff : 0xff000000;
            }
            if (x < inset || x >= w-inset || y < inset || y >= h-inset) rgb = 0xffffffff;
            row[x] = rgb;
        }
    }
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(data.mutableBytes, w, h, 8, (size_t)w * 4, space,
        kCGBitmapByteOrder32Little | kCGImageAlphaPremultipliedFirst);
    CGColorSpaceRelease(space);
    if (ctx) {
        NSString *label = [NSString stringWithFormat:@"iPadCast     /     %d × %d", w, h];
        CTFontRef font = CTFontCreateWithName(CFSTR("HelveticaNeue-Medium"), h / 15.0, NULL);
        NSAttributedString *text = [[NSAttributedString alloc] initWithString:label attributes:@{
            (id)kCTFontAttributeName: (__bridge id)font,
            (id)kCTForegroundColorAttributeName:(id)CGColorGetConstantColor(kCGColorWhite)
        }];
        CTLineRef line = CTLineCreateWithAttributedString((__bridge CFAttributedStringRef)text);
        CGFloat width = CTLineGetTypographicBounds(line, NULL, NULL, NULL);
        CGContextSetTextPosition(ctx, (w - width)/2, h * 0.31);
        CTLineDraw(line, ctx);
        CFRelease(line);
        CFRelease(font);
        CGContextRelease(ctx);
    }
    return data;
}

- (void)testWidth:(int32_t)w height:(int32_t)h index:(uint64_t)index {
    if (!_testPool || w != _chartWidth || h != _chartHeight) {
        if (_testPool) CVPixelBufferPoolRelease(_testPool);
        _testPool = NULL;
        NSMutableDictionary *attrs = pixelAttributes().mutableCopy;
        attrs[(id)kCVPixelBufferWidthKey] = @(w);
        attrs[(id)kCVPixelBufferHeightKey] = @(h);
        CVReturn err = CVPixelBufferPoolCreate(NULL, NULL, (__bridge CFDictionaryRef)attrs, &_testPool);
        if (err) { [self fail:err]; return; }
        _chart = calibrationChart(w, h);
        _chartWidth = w;
        _chartHeight = h;
    }
    CVPixelBufferRef image = NULL;
    CVReturn result = CVPixelBufferPoolCreatePixelBuffer(NULL, _testPool, &image);
    if (result) { [self fail:result]; return; }
    result = CVPixelBufferLockBaseAddress(image, 0);
    if (result) { [self fail:result]; CVPixelBufferRelease(image); return; }
    uint8_t *base = CVPixelBufferGetBaseAddress(image);
    const uint8_t *chart = _chart.bytes;
    size_t stride = CVPixelBufferGetBytesPerRow(image);
    int markWidth = MAX(2, w/125);
    int left = 3*w/4 + w/100;
    int mark = left + (int)(index % 60) * (w-w/100-markWidth-left) / 59;
    for (int y = 0; y < h; y++) {
        uint8_t *row = base + y * stride;
        memcpy(row, chart + (size_t)y * w * 4, w * 4);
        if (y >= 9*h/10 && y < 99*h/100) {
            for (int x = mark; x < mark + markWidth; x++) ((uint32_t *)row)[x] = 0xff4dffd8;
        }
    }
    CVPixelBufferUnlockBaseAddress(image, 0);
    [self publish:image];
    CVPixelBufferRelease(image);
}

@end

void *LCVideoCreate(const char *name, LCVideoPreview preview, void *context) {
    LCVideo *v = [[LCVideo alloc] initWithName:[NSString stringWithUTF8String:name]];
    if (!v) return NULL;
    v->_preview = preview;
    v->_context = context;
    return (__bridge_retained void *)v;
}

void LCVideoDestroy(void *video) {
    if (!video) return;
    LCVideo *v = (__bridge_transfer LCVideo *)video;
    dispatch_sync(v->_queue, ^{ [v reset]; });
    [v->_server stop];
}

void LCVideoReset(void *video) {
    if (!video) return;
    LCVideo *v = (__bridge LCVideo *)video;
    dispatch_sync(v->_queue, ^{
        [v reset];
        [v snapshot];
    });
}

LCVideoStats LCVideoGetStats(void *video) {
    if (!video) return (LCVideoStats){0};
    LCVideo *v = (__bridge LCVideo *)video;
    os_unfair_lock_lock(&v->_snapshotLock);
    LCVideoStats result = v->_snapshot;
    os_unfair_lock_unlock(&v->_snapshotLock);
    result.hasClients = v->_server.hasClients;
    return result;
}

void LCVideoPush(void *video, const uint8_t *bytes, size_t length, bool hevc) {
    if (!video) return;
    LCVideo *v = (__bridge LCVideo *)video;
    // Bound the number of queued access units. Apply backpressure to the
    // transport rather than throwing away reference frames when busy.
    dispatch_semaphore_wait(v->_slots, DISPATCH_TIME_FOREVER);
    NSData *data = length <= (32u << 20) ? [[NSData alloc] initWithBytes:bytes length:length] : nil;
    dispatch_async(v->_queue, ^{
        @autoreleasepool {
            [v push:data hevc:hevc];
            [v snapshot];
            dispatch_semaphore_signal(v->_slots);
        }
    });
}

void LCVideoTest(void *video, int32_t width, int32_t height, uint64_t frameIndex) {
    if (!video || width < 160 || height < 90 || width > 4096 || height > 2304) return;
    LCVideo *v = (__bridge LCVideo *)video;
    if (dispatch_semaphore_wait(v->_slots, DISPATCH_TIME_NOW)) return;
    dispatch_async(v->_queue, ^{
        @autoreleasepool {
            [v testWidth:width height:height index:frameIndex];
            [v snapshot];
            dispatch_semaphore_signal(v->_slots);
        }
    });
}
