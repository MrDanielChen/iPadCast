#import <AppKit/AppKit.h>
#import <Metal/Metal.h>
#import <stdatomic.h>
#import <sys/resource.h>
#import "Video.h"

@interface SyphonServerDirectory : NSObject
+ (instancetype)sharedDirectory;
- (NSArray *)serversMatchingName:(NSString *)name appName:(NSString *)appName;
@end

@interface SyphonMetalClient : NSObject
- (instancetype)initWithServerDescription:(NSDictionary *)description device:(id<MTLDevice>)device
                                  options:(NSDictionary *)options newFrameHandler:(void (^)(id))handler;
- (id<MTLTexture>)newFrameImage;
- (void)stop;
@end

static void pump(double seconds) {
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:seconds]];
}

static const int w = 1920, h = 1080;
static NSString *chartPath = @"chart.bgra";

static int client(NSString *name) {
    SyphonServerDirectory *directory = [SyphonServerDirectory sharedDirectory];
    NSDictionary *desc;
    for (int i = 0; !desc && i < 100; i++) {
        pump(0.05);
        desc = [directory serversMatchingName:name appName:nil].firstObject;
    }
    if (!desc) { fprintf(stderr, "Failed Syphon discovery\n"); return 2; }
    SyphonMetalClient *client = [[SyphonMetalClient alloc] initWithServerDescription:desc
        device:MTLCreateSystemDefaultDevice() options:nil newFrameHandler:nil];
    id<MTLTexture> texture;
    for (int i = 0; !texture && i < 80; i++) {
        pump(0.05);
        texture = client.newFrameImage;
    }
    if (!texture || texture.width != w || texture.height != h) {
        fprintf(stderr, "Invalid Syphon texture %lu x %lu\n", texture.width, texture.height);
        return 3;
    }
    NSData *preview = [NSData dataWithContentsOfFile:chartPath];
    assert(preview.length == w * h * 4);
    NSMutableData *raw = [NSMutableData dataWithLength:w * h * 4];
    [texture getBytes:raw.mutableBytes bytesPerRow:w*4 fromRegion:MTLRegionMake2D(0, 0, w, h) mipmapLevel:0];
    const uint8_t *src = preview.bytes;
    const uint8_t *dst = raw.bytes;
    // OBS reads from the bottom edge of the IOSurface to the top.
    for (int y = 0; y < h; y++) {
        if (memcmp(src + y*w*4, dst + (h-1-y)*w*4, w*4)) {
            fprintf(stderr, "Client/preview mismatch on row %d\n", y);
            return 4;
        }
    }
    assert([NSData.data writeToFile:name atomically:YES]);
    // Keep the same client across a disconnect. The chart must disappear
    // without a new server, resolution change or user action in OBS.
    NSData *blank = [NSMutableData dataWithLength:w*h*4];
    for (int i = 0; i < 100 && ![raw isEqualToData:blank]; i++) {
        pump(0.02);
        texture = client.newFrameImage;
        assert(texture.width == w && texture.height == h);
        [texture getBytes:raw.mutableBytes bytesPerRow:w*4 fromRegion:MTLRegionMake2D(0, 0, w, h) mipmapLevel:0];
    }
    assert([raw isEqualToData:blank]);
    [client stop];
    printf("Syphon client: %d x %d BGRA matches preview in OBS row order; reset cleared every channel\n", w, h);
    return 0;
}

static atomic_ulong previews = 0;
static void preview(void *context, CVPixelBufferRef frame) {
    (void)context;
    assert(CVPixelBufferGetPixelFormatType(frame) == kCVPixelFormatType_32BGRA);
    if (atomic_fetch_add(&previews, 1)) return;
    assert(!CVPixelBufferLockBaseAddress(frame, kCVPixelBufferLock_ReadOnly));
    assert(CVPixelBufferGetWidth(frame) == w && CVPixelBufferGetHeight(frame) == h);
    const uint8_t *bytes = CVPixelBufferGetBaseAddress(frame);
    size_t stride = CVPixelBufferGetBytesPerRow(frame);
    NSMutableData *data = [NSMutableData data];
    for (int y = 0; y < h; y++) [data appendBytes:bytes + stride*y length:w*4];
    assert([data writeToFile:chartPath atomically:YES]);
    CVPixelBufferUnlockBaseAddress(frame, kCVPixelBufferLock_ReadOnly);
}

static void stream(void *v, NSString *file, int width, int height, int frames) {
    LCVideoReset(v);
    assert(LCVideoGetStats(v).decoded == 0);
    NSData *blob = [NSData dataWithContentsOfFile:file];
    NSString *sizes = [NSString stringWithContentsOfFile:[file stringByAppendingString:@".sizes"]
                                             encoding:NSUTF8StringEncoding error:nil];
    assert(blob.length && sizes.length);
    size_t offset = 0;
    unsigned long count = atomic_load(&previews);
    double start = NSProcessInfo.processInfo.systemUptime;
    for (NSString *line in [sizes componentsSeparatedByString:@"\n"]) {
        NSInteger size = line.integerValue;
        if (!size) continue;
        assert(size > 0 && offset + size <= blob.length);
        LCVideoPush(v, (const uint8_t *)blob.bytes + offset, size, [file hasSuffix:@"hevc"]);
        offset += size;
    }
    assert(offset == blob.length);
    LCVideoStats s = {0};
    for (int i = 0; i < 500; i++) {
        s = LCVideoGetStats(v);
        if (s.published + s.dropped >= (uint64_t)frames) break;
        pump(0.002);
    }
    double elapsed = NSProcessInfo.processInfo.systemUptime - start;
    printf("%s: %d x %d hardware=%d decoded=%llu published=%llu dropped=%llu errors=%llu last=%d %.1f ms total %.1f fps (unpaced)\n",
           file.UTF8String, s.width, s.height, s.hardware, s.decoded, s.published, s.dropped,
           s.errors, s.lastError, 1000 * elapsed, s.published / elapsed);
    fflush(stdout);
    assert(s.width == width && s.height == height && s.published == (uint64_t)frames);
    assert(!s.errors && !s.dropped && s.decoded == s.published && atomic_load(&previews) == count + s.decoded);
}

// Feed a mirrored-display workload at production cadence. Measures this
// process, without the cost of AirPlay transport, UI or the OBS encoder.
static void benchmark(void *v) {
    LCVideoReset(v);
    NSData *blob = [NSData dataWithContentsOfFile:@"chart-2560x1440.hevc"];
    NSString *sizes = [NSString stringWithContentsOfFile:@"chart-2560x1440.hevc.sizes"
                                             encoding:NSUTF8StringEncoding error:nil];
    assert(blob.length && sizes.length);
    NSMutableArray *samples = [NSMutableArray array];
    NSUInteger offset = 0;
    for (NSString *line in [sizes componentsSeparatedByString:@"\n"]) {
        NSInteger size = line.integerValue;
        if (!size) continue;
        [samples addObject:[blob subdataWithRange:NSMakeRange(offset, size)]];
        offset += size;
    }
    assert(offset == blob.length && samples.count == 60);
    const int count = 180;
    double delays[count];
    NSProcessInfo *process = NSProcessInfo.processInfo;
    double start = process.systemUptime;
    clock_t cpu = clock();
    for (int i = 0; i < count; i++) {
        @autoreleasepool {
            NSData *sample = samples[i % 60];
            double deadline = start + i/30.;
            if (deadline > process.systemUptime) pump(deadline - process.systemUptime);
            double t = process.systemUptime;
            LCVideoPush(v, sample.bytes, sample.length, true);
            // Allow <1 ms granularity for frame publication timestamps.
            while (LCVideoGetStats(v).published < (uint64_t)i+1 && process.systemUptime < t + 0.5)
                pump(0.0005);
            delays[i] = process.systemUptime - t;
        }
    }
    double elapsed = process.systemUptime - start;
    double cpuSeconds = (double)(clock() - cpu) / CLOCKS_PER_SEC;
    struct rusage usage;
    getrusage(RUSAGE_SELF, &usage);
    LCVideoStats s = LCVideoGetStats(v);
    qsort_b(delays, count, sizeof(double), ^int(const void *a, const void *b) {
        double d = *(double *)a - *(double *)b;
        return (d > 0) - (d < 0);
    });
    printf("HEVC 1440p30: %llu/%d published, %.1f%% of one CPU core, %.1f MiB process high-water RSS,"
           " input-to-publication p50=%.1f ms p95=%.1f ms (includes polling)\n",
           s.published, count, cpuSeconds * 100 / elapsed, usage.ru_maxrss / 1048576.,
           delays[count/2] * 1000, delays[count*95/100] * 1000);
    assert(!s.errors && !s.dropped && s.published == count && s.hardware);
}

static void colors(void *context, CVPixelBufferRef frame) {
    (void)context;
    assert(CVPixelBufferGetWidth(frame) == w && CVPixelBufferGetHeight(frame) == h);
    NSData *source = [NSData dataWithContentsOfFile:@"chart.bgra"];
    assert(source.length == w*h*4);
    assert(!CVPixelBufferLockBaseAddress(frame, kCVPixelBufferLock_ReadOnly));
    const uint8_t *bytes = CVPixelBufferGetBaseAddress(frame);
    size_t stride = CVPixelBufferGetBytesPerRow(frame);
    int maxError = 0;
    for (int i = 0; i < 24; i++) {
        int x = i < 8 ? (2*i+1)*w/16 : (2*i-15)*w/32;
        int y = i < 8 ? h / 4 : 5 * h / 6;
        const uint8_t *rgb = bytes + stride*y + 4*x;
        const uint8_t *ref = (const uint8_t *)source.bytes + (w*y+x)*4;
        for (int k = 0; k < 3; k++) maxError = MAX(maxError, abs(rgb[k]-ref[k]));
    }
    CVPixelBufferUnlockBaseAddress(frame, kCVPixelBufferLock_ReadOnly);
    printf("BT.709 limited H.264, 24 chart samples: max channel difference %d/255\n", maxError);
    assert(maxError <= 3);
}

int main(int argc, const char **argv) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyProhibited];
        BOOL testColor = argc == 2 && !strcmp(argv[1], "--colors");
        if (argc == 2 && !testColor) return client([NSString stringWithUTF8String:argv[1]]);
        NSString *name = [@"iPadCast-Test-" stringByAppendingString:NSUUID.UUID.UUIDString];
        void *v = LCVideoCreate(name.UTF8String, testColor ? colors : preview, NULL);
        assert(v);
        if (testColor) {
            NSData *data = [NSData dataWithContentsOfFile:@"colors.h264"];
            assert(data.length);
            LCVideoPush(v, data.bytes, data.length, false);
            for (int i = 0; i < 500 && !LCVideoGetStats(v).published; i++) pump(0.002);
            assert(LCVideoGetStats(v).published == 1);
            LCVideoDestroy(v);
            return 0;
        }
        const uint8_t bad[] = {1, 0, 1, 2, 3};
        LCVideoPush(v, bad, sizeof(bad), false);
        for (int i = 0; i < 100 && !LCVideoGetStats(v).errors; i++) pump(0.005);
        assert(LCVideoGetStats(v).errors == 1);
        LCVideoReset(v);
        NSTask *task = [NSTask new];
        task.executableURL = NSBundle.mainBundle.executableURL;
        task.arguments = @[name];
        NSError *error = nil;
        if (![task launchAndReturnError:&error]) { NSLog(@"%@", error); return 1; }
        BOOL connected = NO, cleared = NO;
        for (int i = 0; i < 400 && task.running; i++) {
            if (!cleared && [NSFileManager.defaultManager fileExistsAtPath:name]) {
                LCVideoReset(v);
                LCVideoStats s = LCVideoGetStats(v);
                assert(!s.decoded && !s.published && !s.errors && !s.width && !s.height);
                cleared = YES;
                [NSFileManager.defaultManager removeItemAtPath:name error:nil];
            }
            if (!cleared) LCVideoTest(v, w, h, 0);
            pump(1./30.);
            connected |= LCVideoGetStats(v).hasClients;
        }
        if (task.running) [task terminate];
        [task waitUntilExit];
        assert(task.terminationStatus == 0 && connected && cleared);
        stream(v, @"chart-1920x1080.h264", 1920, 1080, 60);
        stream(v, @"chart-2560x1440.hevc", 2560, 1440, 60);
        stream(v, @"chart-3840x2160.hevc", 3840, 2160, 6);
        if (getenv("BENCHMARK")) benchmark(v);
        LCVideoDestroy(v);
    }
    return 0;
}
