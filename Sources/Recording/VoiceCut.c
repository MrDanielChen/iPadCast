// Pinned RNNoise 0.1.1. Keep the trained recurrent state and gain
// estimates in this take, never overlap-add or pitch samples across a cut.
#include "denoise.c"

void ipadcast_voice_cut(DenoiseState *state) {
    memset(state->analysis_mem, 0, sizeof state->analysis_mem);
    memset(state->synthesis_mem, 0, sizeof state->synthesis_mem);
    memset(state->pitch_buf, 0, sizeof state->pitch_buf);
    memset(state->pitch_enh_buf, 0, sizeof state->pitch_enh_buf);
    memset(state->mem_hp_x, 0, sizeof state->mem_hp_x);
    state->last_period = 0;
    state->last_gain = 0;
}
