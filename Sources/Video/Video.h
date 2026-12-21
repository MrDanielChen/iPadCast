#pragma once
#include <stdbool.h>
#include <stdint.h>
#include <stddef.h>
#include <CoreVideo/CoreVideo.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct {
    uint64_t decoded, dropped, errors, published;
    int32_t width, height;
    bool hasClients, hardware;
    int32_t lastError;
} LCVideoStats;

// Called on a worker queue. Retain the image beyond the callback. Never call
// back into this API from the callback, or synchronously wait on the main queue.
typedef void (*LCVideoPreview)(void * _Nullable context, CVPixelBufferRef _Nonnull image);

// Create/destroy on main. Stop producers before destroying. A reset drains any
// work in flight, clears the current texture to transparent black, resets
// counters, and keeps the Syphon server identity alive.
void * _Nullable LCVideoCreate(const char * _Nonnull name, LCVideoPreview _Nullable preview, void * _Nullable context);
void LCVideoDestroy(void * _Nullable video);
void LCVideoReset(void * _Nullable video);

// Submit one Annex B access unit (including optional parameter sets) at a time.
// The bytes need only remain valid until this call returns.
void LCVideoPush(void * _Nullable video, const uint8_t * _Nonnull bytes, size_t length, bool hevc);
void LCVideoTest(void * _Nullable video, int32_t width, int32_t height, uint64_t frameIndex);
LCVideoStats LCVideoGetStats(void * _Nullable video);

#ifdef __cplusplus
}
#endif
