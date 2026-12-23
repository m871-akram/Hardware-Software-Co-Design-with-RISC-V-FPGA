/* Runs invaders.c's game loop on the host (ENV_SIM layout, 320x240), with
 * the peripherals replaced by the plain variables below (cep_platform.h in
 * this folder). mtime is stuck at UINT64_MAX, so every timer wait returns at
 * once. Built by run.sh; see BUGBUSTER.md, Bug 25.
 * Hooks (-finstrument-functions, on invaders.c only):
 *   exit of initialize(): print the starting layout (first call only)
 *   entry of initialize(): classify the restart by the screen colour left
 *     behind: 0xFF blue = game over, 0xFF0000 red = win (count live aliens)
 *   entry of led_set(): one call per loop iteration; stop after 200,000
 * argv[1] = "fire" holds the fire button (bit 2 of the push register).
 * Exit status: 0 = no WIN screen with aliens still alive, 1 = at least one,
 *              2 = the game never reached led_set (harness out of date). */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#include "invaders.h"
#include "cep_platform.h"
volatile uint32_t host_vram[1 << 20];
volatile uint32_t host_leds, host_pins, host_fb_mode;
volatile uint64_t host_mtime = UINT64_MAX, host_mtimecmp;
extern object_t object[];
int game_main(void);
static int inits, overs, wins, bad_wins;
static unsigned long iters, calls;
#define NI __attribute__((no_instrument_function))
NI static int alive_aliens(void) { int n = 0; for (int i = 2; i < 7; i++) n += object[i].alive != 0; return n; }
NI void __cyg_profile_func_enter(void *fn, void *site) {
    (void)site;
    if (++calls > 1000000000UL && iters == 0) {
        printf("harness: 10^9 calls and led_set never called: update scripts/invaders_host/harness.c\n");
        exit(2);
    }
    if (fn == (void *)led_set && ++iters >= 200000) {
        printf("stop after %lu loop iterations: %d game overs, %d wins, %d wins with aliens still alive\n",
               iters, overs, wins, bad_wins);
        exit(bad_wins ? 1 : 0);
    }
    if (fn == (void *)initialize) {
        uint32_t c = host_vram[0];
        if (inits++ == 0) return;
        if (c == 0xFF) {
            if (overs++ < 3) printf("iter %lu: game over, restart (aliens alive %d)\n", iters, alive_aliens());
        } else if (c == 0xFF0000) {
            int a = alive_aliens(); wins++;
            if (a) bad_wins++;
            if (wins <= 3 || (a && bad_wins <= 3))
                printf("iter %lu: WIN screen with %d alien(s) still alive%s\n", iters, a, a ? "  <-- BUG" : "");
        }
    }
}
NI void __cyg_profile_func_exit(void *fn, void *site) {
    (void)site;
    if (fn == (void *)initialize && inits == 1) {
        printf("start layout:");
        for (int i = 2; i < 7; i++) printf("  alien%d x=%d y=%d", i, object[i].x, object[i].y);
        printf("\n");
    }
}
int main(int argc, char **argv) {
    if (argc > 1 && strcmp(argv[1], "fire") == 0) host_pins = 0x4u << 16;
    return game_main();
}
