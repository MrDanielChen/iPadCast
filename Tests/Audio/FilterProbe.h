// Small public libobs 33.0.3 ABI subset for the standalone filter test.
// The OBS macOS app bundles libobs.framework without development headers.
#include <stdbool.h>
#include <stdint.h>
#include <string.h>

typedef struct { uint32_t rate; int speakers; } AudioInfo;
typedef struct {
    const uint8_t *data[8];
    uint32_t frames;
    int speakers, format;
    uint32_t rate;
    uint64_t timestamp;
} SourceAudio;
typedef struct { uint8_t *data[8]; uint32_t frames; uint64_t timestamp; } AudioData;
typedef void (*AudioCapture)(void *, void *, const AudioData *, bool);
extern bool obs_startup(const char *, const char *, void *);
extern bool obs_reset_audio(const AudioInfo *);
extern int obs_open_module(void **, const char *, const char *);
extern bool obs_init_module(void *);
extern void *obs_get_source_defaults(const char *);
extern const char *obs_data_get_string(void *, const char *);
extern void *obs_data_create_from_json(const char *);
extern void obs_data_release(void *);
extern void *obs_source_create_private(const char *, const char *, void *);
extern void obs_source_release(void *);
extern void obs_source_filter_add(void *, void *);
extern void obs_source_add_audio_capture_callback(void *, AudioCapture, void *);
extern void obs_source_remove_audio_capture_callback(void *, AudioCapture, void *);
extern void obs_source_output_audio(void *, const SourceAudio *);
extern void obs_shutdown(void);
extern uint64_t os_gettime_ns(void);

static inline bool startFilters(const char *plugin, const char *resources) {
    AudioInfo info = {48000, 2}; // stereo
    void *module = NULL;
    return obs_startup("en-US", "./config", NULL) && obs_reset_audio(&info) &&
           obs_open_module(&module, plugin, resources) == 0 && obs_init_module(module);
}

typedef struct { float *samples; uint32_t frames; uint32_t capacity; } Captured;
static void collectAudio(void *ctx, void *source, const AudioData *block, bool muted) {
    Captured *out = ctx;
    if (muted || !block->data[0] || block->frames > out->capacity - out->frames) return;
    memcpy(out->samples + out->frames, block->data[0], block->frames * sizeof(float));
    out->frames += block->frames;
}

// Push stereo, planar float audio directly into a private source in 10 ms blocks.
static inline bool processAudio(void *source, const float *in, float *out, uint32_t frames) {
    Captured captured = {out, 0, frames};
    obs_source_add_audio_capture_callback(source, collectAudio, &captured);
    uint64_t timestamp = os_gettime_ns();
    for (uint32_t i = 0; i + 480 <= frames; i += 480) {
        const uint8_t *p = (const uint8_t *)(in + i);
        SourceAudio block = {{p, p}, 480, 2, 8, 48000, timestamp};
        obs_source_output_audio(source, &block);
        timestamp += 10000000;
    }
    obs_source_remove_audio_capture_callback(source, collectAudio, &captured);
    return captured.frames == frames;
}
