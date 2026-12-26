#include <assert.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include "raop_buffer.h"

// Use UxPlay's empty audio marker to exercise the real queue without media.
static int packet(raop_buffer_t *buffer, uint16_t seq, uint32_t time) {
    unsigned char data[16] = {0x80, 0x60, seq >> 8, seq, time >> 24, time >> 16, time >> 8, time,
                              0, 0, 0, 0, 0, 0x68, 0x34, 0};
    return raop_buffer_enqueue(buffer, data, sizeof data, 1);
}

static int take(raop_buffer_t *buffer, int noResend) {
    unsigned int size;
    uint32_t time;
    uint16_t seq;
    void *data = raop_buffer_dequeue(buffer, &size, &time, &seq, noResend);
    if (!data) return -1;
    assert(size == 4);
    free(data);
    return seq;
}

static void loss(raop_buffer_t *buffer, int frames) {
    raop_buffer_flush(buffer, -1);
    // Cross both the 16-bit sequence and 32-bit RTP timestamp wrap.
    const uint16_t base = 65532;
    const uint32_t time = UINT32_MAX - 3000;
    assert(packet(buffer, base, time));
    assert(take(buffer, 0) == base);
    int i = 2;
    for (; i < 300; ++i) {
        assert(packet(buffer, base + i, time + i * frames) == 1);
        int seq = take(buffer, 0);
        if (seq == -1) continue;
        assert(seq == base + 2);
        break;
    }
    const double delay = (i - 1) * frames / 44.1;
    printf("%d frames per packet, released backlog after %.1f ms\n", frames, delay);
    assert(delay >= 150 && delay <= 200);
    assert(packet(buffer, base + 1, time + frames) == 0);  // Late retry
    for (int j = 3; j <= i; ++j) assert(take(buffer, 0) == (uint16_t)(base + j));
    assert(take(buffer, 0) == -1);
}

int main(void) {
    unsigned char unused[16] = {0};
    raop_buffer_t *buffer = raop_buffer_init(NULL, unused, unused);
    assert(buffer);
    loss(buffer, 480);
    loss(buffer, 352);
    loss(buffer, 1024);

    raop_buffer_flush(buffer, -1);
    assert(packet(buffer, 1, 0));
    assert(take(buffer, 0) == 1);
    assert(packet(buffer, 3, 960));
    assert(packet(buffer, 3, 960) == 0);
    assert(take(buffer, 0) == -1);
    assert(packet(buffer, 2, 480));  // Resend inside the window
    assert(take(buffer, 0) == 2);
    assert(take(buffer, 0) == 3);
    assert(packet(buffer, 7, 2880));
    assert(take(buffer, 1) == 7);   // No resend channel
    assert(take(buffer, 1) == -1);
    // Even when the RTP clock is stuck, a gap cannot hold the whole ring.
    for (int i = 10; i <= 30; ++i) {
        assert(packet(buffer, i, 2880));
        assert(take(buffer, 0) == -1);
    }
    assert(packet(buffer, 31, 2880));
    for (int i = 10; i <= 31; ++i) assert(take(buffer, 0) == i);
    assert(take(buffer, 0) == -1);
    raop_buffer_destroy(buffer);
    puts("RTP loss, resend, wrap and duplicate checks passed.");
}
