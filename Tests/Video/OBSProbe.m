#import <AppKit/AppKit.h>
#import <stdatomic.h>
#import "Video.h"

// Public ABI subset checked against OBS 33.0.3 libobs/obs.h and video-io.h.
typedef struct {
    const char *graphics;
    uint32_t fps, denominator, baseWidth, baseHeight, outWidth, outHeight;
    int format;
    uint32_t adapter;
    bool gpu;
    int colorspace, range, scale;
} VideoInfo;
typedef struct { uint8_t *data[8]; uint32_t linesize[8]; uint64_t timestamp; } VideoFrame;
typedef void (*RawCallback)(void *, VideoFrame *);
extern bool obs_startup(const char *, const char *, void *);
extern const char *obs_get_version_string(void);
extern int obs_reset_video(VideoInfo *);
extern int obs_open_module(void **, const char *, const char *);
extern bool obs_init_module(void *);
extern void obs_post_load_modules(void);
extern void *obs_data_create(void);
extern void obs_data_set_string(void *, const char *, const char *);
extern void obs_data_release(void *);
extern void *obs_source_create_private(const char *, const char *, void *);
extern void obs_source_release(void *);
extern uint32_t obs_source_get_width(void *);
extern uint32_t obs_source_get_height(void *);
extern void obs_set_output_source(uint32_t, void *);
extern void obs_add_raw_video_callback(const void *, RawCallback, void *);
extern void obs_remove_raw_video_callback(RawCallback, void *);
extern void obs_shutdown(void);

@interface SyphonServerDirectory : NSObject
+ (instancetype)sharedDirectory;
- (NSArray *)serversMatchingName:(NSString *)name appName:(NSString *)appName;
@end
extern NSString * const SyphonServerDescriptionUUIDKey;
extern NSString * const SyphonServerDescriptionAppNameKey;
#define OBS "/Applications/OBS.app/Contents/"
#define W 1920
#define H 1080
static uint32_t expected[H][W], result[H][W];
static atomic_bool ready, received;
static atomic_uint callbacks;
static void copyFrame(void *unused, CVPixelBufferRef image) {
    if (atomic_load(&ready)) return;
    CVPixelBufferLockBaseAddress(image,kCVPixelBufferLock_ReadOnly);
    for (int i=0;i<H;i++) memcpy(expected[i],(uint8_t*)CVPixelBufferGetBaseAddress(image)+i*CVPixelBufferGetBytesPerRow(image),W*4);
    CVPixelBufferUnlockBaseAddress(image,kCVPixelBufferLock_ReadOnly);
    atomic_store(&ready,true);
}
static void takeFrame(void *unused, VideoFrame *frame) {
    if (atomic_fetch_add(&callbacks,1) < 35) return;
    if (atomic_load(&received) || !atomic_load(&ready)) return;
    if (!frame->data[0] || frame->linesize[0] < W*4) return;
    if (!frame->data[0][(W/10)*4+frame->linesize[0]*100] && !frame->data[0][(W/10)*4+frame->linesize[0]*100+1]) return;
    for(int i=0;i<H;i++) memcpy(result[i],frame->data[0]+i*frame->linesize[0],W*4);
    atomic_store(&received,true);
}
static void tick(void) {
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:1./30.]];
}
int main(void) {
  @autoreleasepool {
    [NSApplication sharedApplication];
    [NSApp setActivationPolicy:NSApplicationActivationPolicyProhibited];
    setbuf(stdout, NULL);
    NSString *name=[@"iPadCast-Synthetic-" stringByAppendingString:NSUUID.UUID.UUIDString];
    printf("libobs %s\n",obs_get_version_string());
    if(!obs_startup("en-US","./config",NULL)) return 1;
    VideoInfo v = {getenv("OPENGL") ? OBS "Frameworks/libobs-opengl.dylib" : OBS "Frameworks/libobs-metal.dylib",30,1,W,H,W,H,7,0,false,2,2,2};
    int r=obs_reset_video(&v);
    printf("obs_reset_video=%d\n",r);
    if(r!=0) return 2;
    void *module=NULL;
    r=obs_open_module(&module,OBS "PlugIns/mac-syphon.plugin/Contents/MacOS/mac-syphon",OBS "PlugIns/mac-syphon.plugin/Contents/Resources");
    printf("mac-syphon module open=%d\n",r);
    if(r!=0 || !obs_init_module(module)) return 3;
    obs_post_load_modules();
    SyphonServerDirectory *directory=SyphonServerDirectory.sharedDirectory;
    void *server=LCVideoCreate(name.UTF8String,copyFrame,NULL);
    if(!server) return 4;
    NSDictionary *desc=nil;
    for(int i=0;i<90 && !desc;i++) {
        LCVideoTest(server,W,H,0);
        tick();
        desc=[directory serversMatchingName:name appName:nil].firstObject;
    }
    NSString *uuid=desc[SyphonServerDescriptionUUIDKey], *app=desc[SyphonServerDescriptionAppNameKey];
    if(!uuid.length || !app.length) { printf("Test server not discovered\n"); return 5; }
    void *settings=obs_data_create();
    obs_data_set_string(settings,"name",name.UTF8String);
    obs_data_set_string(settings,"app_name",app.UTF8String);
    obs_data_set_string(settings,"uuid",uuid.UTF8String);
    void *source=obs_source_create_private("syphon-input","Synthetic input",settings);
    obs_data_release(settings);
    if(!source) return 6;
    obs_set_output_source(0,source);
    obs_add_raw_video_callback(NULL,takeFrame,NULL);
    for(int i=0;i<60 && !atomic_load(&received);i++) {
        LCVideoTest(server,W,H,0);
        tick();
    }
    obs_remove_raw_video_callback(takeFrame,NULL);
    printf("OBS source=%ux%u client=%d frames=%d received=%d\n",
           obs_source_get_width(source),obs_source_get_height(source),LCVideoGetStats(server).hasClients,
           atomic_load(&callbacks),atomic_load(&received));
    int bad=0, flipped=0, edges=0;
    for(int y=0;y<H;y++) for(int x=0;x<W;x++) {
        if(result[y][x]!=expected[y][x]) { bad++; if(!x || !y || x==W-1 || y==H-1) edges++; }
        if(result[y][x]!=expected[H-y-1][x]) flipped++;
    }
    printf("BGRA pixel mismatches=%d/%d  if flipped=%d  perimeter mismatches=%d/%d\n",bad,W*H,flipped,edges,2*(W+H)-4);
    printf("top-left %08x top-right %08x bottom-left %08x bottom-right %08x\n",
       result[0][0], result[0][W-1],result[H-1][0],result[H-1][W-1]);
    for(int x=100;x<W;x+=240) printf("%d: top %08x (reference %08x) bottom %08x (reference %08x)\n",
       x,result[100][x],expected[100][x],result[H-100][x],expected[H-100][x]);
    obs_set_output_source(0,NULL);
    obs_source_release(source);
    tick();
    LCVideoDestroy(server);
    obs_shutdown();
    return atomic_load(&received) && bad==0 ? 0 : 7;
  }
}
