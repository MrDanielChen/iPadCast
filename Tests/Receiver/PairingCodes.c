// Pair as an iPad does, over loopback, against the actual server. Only DNS-SD
// and the clock are simulated. Include the source to control the latter.
#include <stdatomic.h>
#include <stdint.h>
#include <time.h>
static _Atomic uint64_t uptimeNow = 1000000000000;
#define clock_gettime_nsec_np(id) atomic_load(&uptimeNow)
#include "../../Sources/Receiver/Receiver.c"
#include "crypto.h"
#include <arpa/inet.h>
#include <assert.h>
#include <net/if.h>
#include <openssl/bn.h>
#include <openssl/sha.h>
#include <plist/plist.h>
#include <unistd.h>

DNSServiceErrorType DNSServiceRegister(DNSServiceRef *ref, DNSServiceFlags flags, uint32_t index,
        const char *name, const char *type, const char *domain, const char *host, uint16_t p,
        uint16_t size, const void *txt, DNSServiceRegisterReply reply, void *context) {
    *ref = (DNSServiceRef)malloc(1);
    return kDNSServiceErr_NoError;
}
void DNSServiceRefDeallocate(DNSServiceRef ref) { free(ref); }

static char code[8];
static atomic_int shown, waits, seconds;

static void event(void *ctx, int event, const char *message) {
    if (event == LC_PIN) { snprintf(code, sizeof code, "%s", message); shown++; }
    if (event == LC_PIN_WAIT) { seconds = atoi(message); waits++; }
}
static void stream(void *ctx, const uint8_t *data, int length, int flag) {}

static void start(void) {
    assert(!lc_receiver_start("iPadCast Test", 1920, 1080, 30, 0, stream, event, NULL, if_nametoindex("lo0"), 1));
}

static void pass(double time) { uptimeNow += (uint64_t)(time * 1e9); }

static int post(int fd, const char *path, plist_t body, plist_t *reply) {
    char *data = NULL, response[4096] = {0}, message[4096];
    uint32_t size = 0;
    if (body) plist_to_bin(body, &data, &size);
    int n = snprintf(message, sizeof message, "POST %s RTSP/1.0\r\nCSeq: 1\r\n%sContent-Length: %u\r\n\r\n", path,
                     body ? "Content-Type: application/x-apple-binary-plist\r\n" : "", size);
    assert(n + size <= sizeof message);
    if (size) memcpy(message + n, data, size);
    assert(write(fd, message, n + size) == (ssize_t)(n + size));
    plist_free(body);
    free(data);
    size_t used = 0, length = 0;
    char *end = NULL;
    do {
        ssize_t count = read(fd, response + used, sizeof response - used - 1);
        assert(count > 0);
        used += count;
        if (!end && (end = strstr(response, "\r\n\r\n"))) {
            char *field = strcasestr(response, "content-length:");
            if (field && field < end) length = atoi(field + 15);
            end += 4;
        }
    } while (!end || end + length > response + used);
    if (reply) { *reply = NULL; plist_from_bin(end, (uint32_t)length, reply); }
    int status = 0;
    assert(sscanf(response, "RTSP/1.0 %d", &status) == 1);
    return status;
}

// The server takes one iPad at a time. Wait for it to release the last one.
static int dial(void) {
    for (int i = 0; i < 500; i++, usleep(10000)) {
        int fd = socket(AF_INET, SOCK_STREAM, 0);
        struct sockaddr_in address = {.sin_family = AF_INET, .sin_port = htons(lastPort),
                                      .sin_addr.s_addr = htonl(INADDR_LOOPBACK)};
        assert(fd >= 0 && !connect(fd, (struct sockaddr *)&address, sizeof address));
        if (post(fd, "/feedback", NULL, NULL) == 200) return fd;
        close(fd);
    }
    assert(!"the server kept the previous connection");
    return -1;
}

static const char user[] = "02:00:00:00:00:01";
static const char group[] =  // RFC 5054, 2048 bits
    "AC6BDB41324A9A9BF166DE5E1389582FAF72B6651987EE07FC3192943DB56050A37329CBB4"
    "A099ED8193E0757767A13DD52312AB4B03310DCD7F48A9DA04FD50E8083969EDB767B0CF60"
    "95179A163AB3661A05FBD5FAAAE82918A9962F0B93B855F97993EC975EEAA80D740ADBF4FF"
    "747359D041D5C33EA71D281E446B14773BCA97B43A23FB801676BD207A436C6481F1D2B907"
    "8717461A5B9D32E688F87748544523B524B0D57D5EA77A2775D2ECFA032CFBDBF52FB37861"
    "60279004E57AE6AF874E7303CE53299CCC041C7BC308D82A5698F3A8D0C38271AE35F8E9DB"
    "FBB694B5C803D89F7AE435DE236D525F54759B65E372FCD68EF20FA7111F9E4AFF73";

typedef struct { BIGNUM *salt, *key; } Challenge;

static BIGNUM *data(plist_t reply, const char *name) {
    char *bytes = NULL;
    uint64_t size = 0;
    plist_get_data_val(plist_dict_get_item(reply, name), &bytes, &size);
    assert(bytes && size);
    BIGNUM *value = BN_bin2bn((unsigned char *)bytes, (int)size, NULL);
    free(bytes);
    return value;
}

static int request(int fd) { return post(fd, "/pair-pin-start", NULL, NULL); }

static int challenge(int fd, Challenge *result) {
    plist_t body = plist_new_dict(), reply;
    plist_dict_set_item(body, "method", plist_new_string("pin"));
    plist_dict_set_item(body, "user", plist_new_string(user));
    int status = post(fd, "/pair-setup-pin", body, &reply);
    if (status == 200) *result = (Challenge){data(reply, "salt"), data(reply, "pk")};
    plist_free(reply);
    return status;
}

static BIGNUM *padded(const BIGNUM *a, const BIGNUM *b) {
    unsigned char buffer[512], digest[20];
    assert(BN_bn2binpad(a, buffer, 256) == 256 && BN_bn2binpad(b, buffer + 256, 256) == 256);
    SHA1(buffer, sizeof buffer, digest);
    return BN_bin2bn(digest, sizeof digest, NULL);
}

// SRP-6a with Apple's 40-byte session key.
static int prove(int fd, const char *entered, Challenge c, unsigned char session[40]) {
    BN_CTX *ctx = BN_CTX_new();
    BIGNUM *N = NULL, *g = BN_new(), *a = BN_new(), *A = BN_new(), *S = BN_new(), *t = BN_new(), *e = BN_new();
    BN_hex2bn(&N, group);
    BN_set_word(g, 2);
    BN_rand(a, 256, -1, 0);
    BN_mod_exp(A, g, a, N, ctx);
    BIGNUM *k = padded(N, g), *u = padded(A, c.key);
    unsigned char buffer[1024], digest[20], other[20];
    char login[64];
    int n = snprintf(login, sizeof login, "%s:%s", user, entered);
    int size = BN_bn2bin(c.salt, buffer);
    SHA1((unsigned char *)login, n, buffer + size);
    SHA1(buffer, size + 20, digest);
    BIGNUM *x = BN_bin2bn(digest, 20, NULL);
    // S = (B - k * g^x) ^ (a + u * x)
    BN_mod_exp(t, g, x, N, ctx);
    BN_mod_mul(t, k, t, N, ctx);
    BN_mod_sub(t, c.key, t, N, ctx);
    BN_mul(e, u, x, ctx);
    BN_add(e, e, a);
    BN_mod_exp(S, t, e, N, ctx);
    size = BN_bn2bin(S, buffer);
    memcpy(buffer + size, "\0\0\0", 4);
    SHA1(buffer, size + 4, session);
    buffer[size + 3] = 1;
    SHA1(buffer, size + 4, session + 20);
    // M = H(H(N) ^ H(g) | H(user) | salt | A | B | session key)
    SHA1(buffer, BN_bn2bin(N, buffer), digest);
    SHA1(buffer, BN_bn2bin(g, buffer), other);
    for (int i = 0; i < 20; i++) buffer[i] = digest[i] ^ other[i];
    SHA1((const unsigned char *)user, strlen(user), buffer + 20);
    size = 40;
    size += BN_bn2bin(c.salt, buffer + size);
    size += BN_bn2bin(A, buffer + size);
    size += BN_bn2bin(c.key, buffer + size);
    memcpy(buffer + size, session, 40);
    SHA1(buffer, size + 40, digest);
    size = BN_bn2bin(A, buffer);
    plist_t body = plist_new_dict();
    plist_dict_set_item(body, "pk", plist_new_data((char *)buffer, size));
    plist_dict_set_item(body, "proof", plist_new_data((char *)digest, 20));
    BIGNUM *used[] = {N, g, a, A, S, t, e, k, u, x, c.salt, c.key};
    for (size_t i = 0; i < sizeof used / sizeof *used; i++) BN_free(used[i]);
    BN_CTX_free(ctx);
    return post(fd, "/pair-setup-pin", body, NULL);
}

// Deliver a device key, encrypted with the session key from the proof.
static int finish(int fd, const unsigned char session[40]) {
    unsigned char key[SHA512_DIGEST_LENGTH], iv[SHA512_DIGEST_LENGTH], input[64], device[32], sealed[32], tag[16];
    memcpy(input, "Pair-Setup-AES-Key", 18);
    memcpy(input + 18, session, 40);
    SHA512(input, 58, key);
    memcpy(input, "Pair-Setup-AES-IV", 17);
    memcpy(input + 17, session, 40);
    SHA512(input, 57, iv);
    iv[15]++;
    memset(device, 7, sizeof device);
    assert(gcm_encrypt(device, sizeof device, sealed, key, iv, tag) == sizeof sealed);
    plist_t body = plist_new_dict();
    plist_dict_set_item(body, "epk", plist_new_data((char *)sealed, sizeof sealed));
    plist_dict_set_item(body, "authTag", plist_new_data((char *)tag, sizeof tag));
    return post(fd, "/pair-setup-pin", body, NULL);
}

static void pair(void) {
    Challenge c;
    unsigned char session[40];
    int fd = dial();
    assert(request(fd) == 200 && challenge(fd, &c) == 200);
    assert(prove(fd, code, c, session) == 200 && finish(fd, session) == 200);
    close(fd);
}

static void wrong(int fd) {
    Challenge c;
    unsigned char session[40];
    char other[8];
    assert(request(fd) == 200 && challenge(fd, &c) == 200);
    snprintf(other, sizeof other, "%04d", (atoi(code) + 1) % 10000);
    assert(prove(fd, other, c, session) == 470);
}

// No step of the exchange may stand in for the code.
static void checkOrder(void) {
    static const unsigned char blank[40];
    Challenge c;
    int fd = dial();
    assert(finish(fd, blank) == 470);
    assert(request(fd) == 200 && challenge(fd, &c) == 200);
    assert(finish(fd, blank) == 470);
    BN_free(c.salt);
    BN_free(c.key);
    // A zero public value has no valid proof.
    char empty[256] = {0};
    plist_t body = plist_new_dict();
    plist_dict_set_item(body, "pk", plist_new_data(empty, sizeof empty));
    plist_dict_set_item(body, "proof", plist_new_data(empty, 20));
    assert(post(fd, "/pair-setup-pin", body, NULL) == 470);
    close(fd);
    pair();
}

static void checkExpiry(void) {
    Challenge c;
    unsigned char session[40];
    int fd = dial();
    assert(request(fd) == 200);
    pass(LC_PIN_SECONDS);
    assert(challenge(fd, &c) == 403);
    close(fd);
    // Expiry also applies when the iPad has already asked to use the code.
    fd = dial();
    assert(request(fd) == 200 && challenge(fd, &c) == 200);
    pass(LC_PIN_SECONDS);
    assert(prove(fd, code, c, session) == 470);
    assert(request(fd) == 200);
    pass(LC_PIN_SECONDS - 0.1);
    assert(challenge(fd, &c) == 200 && prove(fd, code, c, session) == 200 && finish(fd, session) == 200);
    close(fd);
    assert(!waits);
}

static void refused(int wait) {
    int before = shown, reported = waits;
    int fd = dial();
    assert(request(fd) == 403);
    assert(shown == before && waits == reported + 1 && seconds == wait);
    close(fd);
}

static void checkWaits(void) {
    int fd = dial();
    wrong(fd);
    wrong(fd);
    assert(!waits);
    wrong(fd);
    close(fd);
    assert(waits == 1 && seconds == 8);
    const int expected[] = {8, 16, 32, 64, 128, 256, 512, 1024, 2048, 3600, 3600};
    for (size_t i = 0; i < sizeof expected / sizeof *expected; i++) {
        refused(expected[i]);
        pass(expected[i] - 0.5);
        refused(1);
        if (!i) {
            // Changing networks restarts the receiver. The wait must survive it.
            lc_receiver_stop();
            start();
            refused(1);
        }
        pass(0.5);
        fd = dial();
        wrong(fd);
        close(fd);
    }
    pass(3600);
    // A correct code starts over.
    pair();
    waits = 0;
    fd = dial();
    wrong(fd);
    wrong(fd);
    assert(!waits);
    // A code requested ahead of a wrong answer can't be used for another try.
    Challenge first, second;
    unsigned char session[40];
    assert(request(fd) == 200 && challenge(fd, &first) == 200 && request(fd) == 200);
    assert(prove(fd, "none", first, session) == 470 && waits == 1);
    assert(challenge(fd, &second) == 403);
    close(fd);
}

int main(void) {
    start();
    pair();
    checkOrder();
    checkExpiry();
    checkWaits();
    lc_receiver_stop();
    puts("Pairing requires the displayed code. Expiry and waits after wrong codes passed.");
}
