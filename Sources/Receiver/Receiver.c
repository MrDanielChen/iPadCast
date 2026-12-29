#include "Receiver.h"
#include "Interface.h"

#include <stdbool.h>
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "raop.h"
#include <limits.h>
#include <sys/stat.h>
#include <poll.h>
#include <time.h>
#include <dns_sd.h>
#include "netutils.h"

static DNSServiceRef directVideo;
static DNSServiceRef directAudio;
static unsigned short lastPort;

static struct {
    raop_t *server;
    dnssd_t *services;
    LCVideoCallback video;
    LCAudioCallback audio;
    LCEventCallback event;
    void *context;
    atomic_bool connected;
    atomic_bool stopping;
    bool unadvertised;  // Worker queue only
} receiver;

static unsigned char identity[6];
static char pairedClient[128];
static char keyPath[PATH_MAX];
static LCRegistration addRegistration;
static LCApproval isRegistered;
static atomic_bool firstVideo;
static bool diagnostic;

void lc_receiver_identity(const uint8_t *address, const char *keyfile,
                          LCRegistration add, LCApproval contains) {
    if (receiver.server) return;
    memcpy(identity, address, sizeof identity);
    strlcpy(keyPath, keyfile, sizeof keyPath);
    addRegistration = add;
    isRegistered = contains;
}

// Emit fixed stage labels only, never protocol text or device information.
static void trace(const char *stage) {
    if (diagnostic) fprintf(stderr, "iPadCast stage: %s\n", stage);
}
static void opened(void *ctx) { trace("control.open"); }
static void closed(void *ctx) { trace("control.close"); }


static void notify(int id, const char *message) {
    if (receiver.event && !atomic_load(&receiver.stopping))
        receiver.event(receiver.context, id, message);
}

// Bonjour may add a suffix when another receiver uses the same name.
// Service the registration on the worker queue that owns its lifetime.
void lc_service_name(const char *name, int error) {
    if (!error && name && *name) notify(LC_NAME, name);
    else receiver.unadvertised = true;
}

// The app restarts the receiver on an error, which closes the media streams.
// Those don't use Bonjour. Hold its failure until the iPad stops mirroring.
void lc_receiver_poll(void) {
    if (!receiver.services) return;
    if (!receiver.unadvertised) {
        int fd = dnssd_get_service_fd(receiver.services, DNSSD_SERVICE_AIRPLAY);
        if (fd < 0) return;
        struct pollfd check = { .fd = fd, .events = POLLIN };
        if (poll(&check, 1, 0) > 0 && (!(check.revents & POLLIN) ||
            dnssd_process_service(receiver.services, DNSSD_SERVICE_AIRPLAY) != 0))
            receiver.unadvertised = true;
    }
    if (receiver.unadvertised && !atomic_load(&receiver.connected))
        notify(LC_ERROR, "Bonjour registration failed. Check Local Network access.");
}

static void pin(void *ctx, char *value) {
    trace("pair.prompt");
    notify(LC_PIN, value);
}

// Four digits are safe only if guessing takes years. Allow a few typing
// mistakes, then double the wait up to an hour. Keep the count when the
// receiver restarts, as interfering with Wi-Fi can cause that remotely.
static const uint64_t second = 1000000000;
static unsigned int wrongCodes;
static uint64_t codeExpires, codeWait;

// The same clock as ProcessInfo.systemUptime in the app.
static uint64_t uptime(void) { return clock_gettime_nsec_np(CLOCK_UPTIME_RAW); }

static void reportWait(uint64_t now) {
    char left[8];
    snprintf(left, sizeof left, "%d", (int)((codeWait - now + second - 1) / second));
    trace("pair.wait");
    notify(LC_PIN_WAIT, left);
}

int lc_code_request(void) {
    uint64_t now = uptime();
    if (now < codeWait) {
        reportWait(now);
        return -1;
    }
    codeExpires = now + LC_PIN_SECONDS * second;
    return 0;
}

int lc_code_current(void) { return uptime() < codeExpires; }

void lc_code_checked(int correct) {
    codeExpires = 0;
    if (correct) {
        wrongCodes = 0;
        return;
    }
    if (++wrongCodes < 3) return;
    uint64_t now = uptime();
    codeWait = now + (wrongCodes < 12 ? 1 << wrongCodes : 3600) * second;
    reportWait(now);
}

static void remember(void *ctx, const char *device, const char *publicKey, const char *name) {
    trace("pair.registered");
    if (addRegistration && publicKey) { addRegistration(publicKey); return; }
    if (publicKey && strlen(publicKey) < sizeof pairedClient)
        strlcpy(pairedClient, publicKey, sizeof pairedClient);
}

static bool trusted(void *ctx, const char *publicKey) {
    if (publicKey && isRegistered) {
        bool known = isRegistered(publicKey);
        trace(known ? "pair.known" : "pair.unknown");
        return known;
    }
    return publicKey && *pairedClient && !strcmp(publicKey, pairedClient);
}

static void streaming(void *ctx, bool active) {
    trace(active ? "video.setup" : "video.stopped");
    if (!active) atomic_store(&firstVideo, false);
    if (atomic_exchange(&receiver.connected, active) != active)
        notify(active ? LC_CONNECTED : LC_DISCONNECTED,
               active ? "iPad connected" : "Mirroring stopped. Waiting for iPad.");
}

static void reset(void *ctx, int reason) {
    streaming(ctx, false);
}

static void resetVideo(void *ctx, reset_type_t type) {
    streaming(ctx, false);
}

static void pauseVideo(void *ctx) {
    notify(LC_INFO, "iPad paused mirroring.");
}

static void resumeVideo(void *ctx) {
    notify(LC_INFO, "Receiving video");
}

static void ignore(void *ctx) {}

void lc_receiver_set_audio(LCAudioCallback cb) {
    if (!receiver.server) receiver.audio = cb;
}

static void audioFrame(void *ctx, raop_ntp_t *clock, audio_decode_struct *audio) {
    if (!atomic_load(&receiver.stopping) && receiver.audio && audio && audio->data &&
        (audio->data_len > 0 || (audio->ct == 8 && audio->data_len == 0)))
        receiver.audio(receiver.context, audio->data, audio->data_len, audio->ct, audio->rtp_time);
}

static void audioFlush(void *ctx) {
    if (!atomic_load(&receiver.stopping) && receiver.audio)
        receiver.audio(receiver.context, NULL, 0, 0, 0);
}

static double initialVolume(void *ctx) { return 0; }
// Upstream PIN mode, matching uxplay.cpp's -pin callback.
static const char *pinMode(void *ctx, int *length) {
    *length = -2;
    return NULL;
}

static int codec(void *ctx, video_codec_t type, unsigned short sourceWidth,
                 unsigned short sourceHeight, unsigned short x, unsigned short y,
                 unsigned short width, unsigned short height) {
    return (type == VIDEO_CODEC_H264 || type == VIDEO_CODEC_H265) ? 0 : -1;
}

static void videoFrame(void *ctx, raop_ntp_t *clock, video_decode_struct *frame) {
    if (atomic_load(&receiver.stopping) || !frame || !frame->data || frame->data_len < 4) return;
    // One Annex B access unit. The payload belongs to UxPlay and is released
    // immediately after this call. No conversion, resize or renderer here.
    if (!atomic_exchange(&firstVideo, true)) trace("video.frame");
    receiver.video(receiver.context, frame->data, frame->data_len, frame->is_h265);
}

static void logError(void *ctx, int level, const char *message) {
    if (diagnostic) {
        if (strstr(message, "client requested pair-setup-pin")) trace("pair.request");
        else if (strstr(message, "Client Authentication Failure") || strstr(message, "client authentication failed")) trace("pair.failed");
        else if (strstr(message, "rejecting new connection")) trace("control.busy");
        else if (strstr(message, "Client identified as User-Agent")) trace("media.setup");
        else if (strstr(message, "timing socket")) trace("timing.socket");
        else if (strstr(message, "failed to extract valid client ip")) trace("address.invalid");
        else if (strstr(message, "pair-verify")) trace("pair.verify");
        else if (strstr(message, "unknown type")) trace("media.unknown");
        else if (level <= LOGGER_ERR) trace("receiver.error");
        else if (level == LOGGER_WARNING) trace("receiver.warning");
    }
    // Never log raw protocol messages, device details or pairing data.
    if (level <= LOGGER_ERR && (strstr(message, "initializing socket") ||
                               strstr(message, "initializing timing socket")))
        notify(LC_ERROR, "Unable to open a media port. Reconnect your iPad.");
}

void lc_receiver_stop(void) {
    atomic_store(&receiver.stopping, true);
    if (directVideo) DNSServiceRefDeallocate(directVideo);
    if (directAudio) DNSServiceRefDeallocate(directAudio);
    directVideo = directAudio = NULL;
    if (receiver.server) raop_destroy(receiver.server);
    receiver.server = NULL;
    if (receiver.services) {
        dnssd_unregister_airplay(receiver.services);
        dnssd_unregister_raop(receiver.services);
        dnssd_destroy(receiver.services);
        receiver.services = NULL;
    }
    lc_link_select(0, 0);
    receiver.video = NULL;
    receiver.audio = NULL;
    receiver.event = NULL;
    receiver.context = NULL;
    atomic_store(&receiver.connected, false);
}

static int failure(const char *message) {
    notify(LC_ERROR, message);
    lc_receiver_stop();
    return -1;
}

int lc_receiver_start(const char *name, int width, int height, int fps, int hevc,
                      LCVideoCallback video, LCEventCallback event, void *ctx,
                      unsigned int interface_index, int wifi) {
    if (receiver.server) return -1;
    diagnostic = getenv("IPADCAST_TRACE") != NULL;
    atomic_store(&firstVideo, false);
    receiver.video = video;
    receiver.event = event;
    receiver.context = ctx;
    atomic_store(&receiver.stopping, false);
    receiver.unadvertised = false;
    if (!name || !*name || strlen(name) > 50 || !video || !event ||
        width < 1 || width > 3840 || height < 1 || height > 2160 || fps < 1 || fps > 60)
        return failure("Check the receiver name, resolution, and frame rate.");
    if (lc_link_select(interface_index, wifi))
        return failure(wifi ? "Wi-Fi has no usable IPv4 address." : "The iPad USB interface has no usable IPv6 address.");

    netutils_set_peer_to_peer(lc_wireless_direct != 0);
    ntp_global_init();
    if (!identity[0]) {
        arc4random_buf(identity, sizeof identity);
        identity[0] = (identity[0] & 0xfc) | 2;
    }
    char deviceID[18];
    snprintf(deviceID, sizeof deviceID, "%02X:%02X:%02X:%02X:%02X:%02X",
             identity[0], identity[1], identity[2], identity[3], identity[4], identity[5]);
    int error = 0;
    receiver.services = dnssd_init(name, (int)strlen(name), (const char *)identity,
                                    sizeof identity, 1, &error);
    if (!receiver.services || error) return failure("Unable to initialize Bonjour.");
    dnssd_set_airplay_features(receiver.services, 27, 1);
    dnssd_set_airplay_features(receiver.services, 42, hevc != 0);

    raop_callbacks_t callbacks = {
        .conn_init = opened, .conn_destroy = closed,
        .video_process = videoFrame, .audio_process = audioFrame, .audio_flush = audioFlush,
        .audio_set_client_volume = initialVolume, .video_set_codec_and_size = codec,
        .video_pause = pauseVideo, .video_resume = resumeVideo, .conn_feedback = ignore,
        .conn_reset = reset, .video_reset = resetVideo, .mirror_video_running = streaming,
        .display_pin = pin, .passwd = pinMode, .register_client = remember, .check_register = trusted
    };
    raop_t *server = raop_init(&callbacks);
    if (!server) return failure("Unable to initialize the AirPlay receiver.");
    raop_set_log_callback(server, logError, NULL);
    raop_set_log_level(server, diagnostic ? LOGGER_INFO : LOGGER_ERR);
    receiver.server = server;
    // Keep the active client during a presentation. Route changes perform a
    // full stop/start and still allow the iPad to reconnect.
    if (raop_init2(server, 0, deviceID, keyPath))
        return failure("Unable to start AirPlay pairing.");
    if (*keyPath && chmod(keyPath, 0600) != 0)
        return failure("Could not save this Mac’s pairing identity.");
    raop_set_dnssd(server, receiver.services);
    raop_set_plist(server, "pin", 0);
    raop_set_plist(server, "width", width);
    raop_set_plist(server, "height", height);
    raop_set_plist(server, "maxFPS", fps);
    raop_set_plist(server, "overscanned", 0);

    unsigned short port = lastPort;
    if (raop_start_httpd(server, &port) != 1 || !port) {
        port = 0;
        if (!lastPort || raop_start_httpd(server, &port) != 1 || !port)
            return failure("Unable to listen on this network interface.");
    }
    lastPort = port;
    raop_set_port(server, port);
    if (dnssd_register_raop(receiver.services, port) ||
        dnssd_register_airplay(receiver.services, port))
        return failure("Bonjour registration failed. Check Local Network access.");

    // Scope both advertisements explicitly. Do not advertise the receiver
    // on wired LAN, VPN or other adapters when Wi-Fi is selected.
    if (lc_wireless_direct) {
        int length = 0;
        const char *txt = dnssd_get_airplay_txt(receiver.services, &length);
        int result = DNSServiceRegister(&directVideo, 0, lc_wireless_direct, name, "_airplay._tcp",
                                        NULL, NULL, htons(port), length, txt, NULL, NULL);
        if (result) directVideo = NULL;
        char audioName[64];
        snprintf(audioName, sizeof audioName, "%02X%02X%02X%02X%02X%02X@%s",
            identity[0], identity[1], identity[2], identity[3], identity[4], identity[5], name);
        txt = dnssd_get_raop_txt(receiver.services, &length);
        result = DNSServiceRegister(&directAudio, 0, lc_wireless_direct, audioName, "_raop._tcp",
                                    NULL, NULL, htons(port), length, txt, NULL, NULL);
        if (result) directAudio = NULL;
        trace(directVideo && directAudio ? "wifi.direct.ready" : "wifi.direct.unavailable");
    }
    trace(wifi ? "ready.wifi" : "ready.usb");
    notify(LC_READY, name);
    return 0;
}
