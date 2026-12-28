// Bonjour can fail while an iPad is mirroring. The app restarts the receiver
// when it hears of a failure, so the report must wait for the session to end.
// Include the source to reach the session callback that UxPlay would call.
#include "../../Sources/Receiver/Receiver.c"
#include <assert.h>
#include <net/if.h>
#include <unistd.h>

// Stub the DNS-SD service. No announcements leave this process.
enum { HEALTHY, SERVICE_GONE, REJECTED };
static int registrations, outcome, processed, wake[2];
static int ready, connected, disconnected, errors, names;
static DNSServiceRegisterReply answer;

DNSServiceErrorType DNSServiceRegister(DNSServiceRef *ref, DNSServiceFlags flags, uint32_t index,
        const char *name, const char *type, const char *domain, const char *host, uint16_t p,
        uint16_t size, const void *txt, DNSServiceRegisterReply reply, void *context) {
    *ref = (DNSServiceRef)malloc(1);
    if (reply) answer = reply;
    registrations++;
    return kDNSServiceErr_NoError;
}

void DNSServiceRefDeallocate(DNSServiceRef ref) {
    free(ref);
    registrations--;
}

int DNSServiceRefSockFD(DNSServiceRef ref) { return wake[0]; }

DNSServiceErrorType DNSServiceProcessResult(DNSServiceRef ref) {
    char byte;
    assert(read(wake[0], &byte, 1) == 1);
    processed++;
    if (outcome == SERVICE_GONE) return kDNSServiceErr_Unknown;
    answer(ref, 0, outcome == REJECTED ? kDNSServiceErr_Refused : kDNSServiceErr_NoError,
           "iPadCast Test (2)", "_airplay._tcp", "local.", NULL);
    return kDNSServiceErr_NoError;
}

static void event(void *ctx, int event, const char *message) {
    if (event == LC_READY) ready++;
    if (event == LC_CONNECTED) connected++;
    if (event == LC_DISCONNECTED) { assert(!errors); disconnected++; }
    if (event == LC_ERROR) errors++;
    if (event == LC_NAME) names++;
}

static void stream(void *ctx, const uint8_t *data, int length, int flag) {}

static void start(void) {
    ready = connected = disconnected = errors = names = processed = 0;
    assert(!lc_receiver_start("iPadCast Test", 1920, 1080, 30, 0, stream, event, NULL, if_nametoindex("lo0"), 1));
    assert(ready == 1 && registrations == 2);
    lc_receiver_poll();
    assert(!processed && !errors);
}

static void report(int result) {
    outcome = result;
    assert(write(wake[1], "", 1) == 1);
    lc_receiver_poll();
    assert(processed == 1);
}

int main(void) {
    assert(!pipe(wake));
    for (int failure = SERVICE_GONE; failure <= REJECTED; failure++) {
        // Nobody is mirroring, so report it and let the app register again.
        start();
        report(failure);
        assert(errors == 1);
        lc_receiver_stop();

        start();
        streaming(NULL, true);
        report(failure);
        for (int second = 0; second < 30; second++) lc_receiver_poll();
        assert(connected == 1 && !disconnected && !errors);
        assert(processed == 1 && receiver.server && registrations == 2);
        streaming(NULL, false);
        assert(disconnected == 1 && !errors);
        lc_receiver_poll();
        assert(errors == 1);
        lc_receiver_stop();
        assert(!registrations);
    }
    // A restart clears the held failure. A renamed service is not an error.
    start();
    streaming(NULL, true);
    report(HEALTHY);
    streaming(NULL, false);
    lc_receiver_poll();
    assert(names == 1 && !errors);
    lc_receiver_stop();
    puts("Bonjour failures waited for the mirror session to end.");
}
