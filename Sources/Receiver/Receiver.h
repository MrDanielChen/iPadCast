#pragma once
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

// Pointers supplied to callbacks are borrowed only until the callback returns.
// Callbacks can occur concurrently on worker threads. Copy before dispatching.
typedef void (*LCVideoCallback)(void *ctx, const uint8_t *data, int length, int hevc);
// NULL flushes the decoder. A non-NULL zero-length AAC-ELD packet is explicit silence.
typedef void (*LCAudioCallback)(void *ctx, const uint8_t *data, int length, int ct, uint32_t rtp_time);
typedef void (*LCEventCallback)(void *ctx, int event, const char *message);
enum { LC_READY = 1, LC_CONNECTED, LC_DISCONNECTED, LC_PIN, LC_ERROR, LC_PAUSED, LC_NAME, LC_PIN_WAIT, LC_RESUMED };
// A code expires as the app hides it. LC_PIN_WAIT carries the seconds until
// the receiver shows another code after too many wrong ones.
enum { LC_PIN_SECONDS = 90 };

// Optional persistent identity. Set before starting, while stopped.
typedef void (*LCRegistration)(const char *identifier);
typedef int (*LCApproval)(const char *identifier);
void lc_receiver_identity(const uint8_t *address, const char *keyfile,
                          LCRegistration add, LCApproval contains);

// Raw audio access units, ct 8 = AAC-ELD, 2 = ALAC, 4 = AAC-LC.
// RTP time is in 44.1 kHz samples. A null packet indicates a sender flush.
// Set before start. Stop clears the callback.
void lc_receiver_set_audio(LCAudioCallback cb);

// Single receiver. Call all functions from one serial queue, never inside a
// callback. The caller must select the USB (wifi=0) or Wi-Fi (wifi=1) interface first.
// Returns 0 on success. A zero interface index never means "all interfaces".
int lc_receiver_start(const char *name, int width, int height, int fps, int hevc,
                      LCVideoCallback video, LCEventCallback event, void *ctx,
                      unsigned int interface_index, int wifi);
void lc_receiver_poll(void);
void lc_receiver_stop(void);

#ifdef __cplusplus
}
#endif
