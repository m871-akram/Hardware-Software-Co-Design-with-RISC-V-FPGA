/* Plays invaders.c's game loop on the host. mtime is stuck at UINT64_MAX, so every
 * timer wait returns at once. run.sh compiles invaders.c (only) with
 * -finstrument-functions, which calls the two hooks below:
 *   initialize(), exit:  print the starting layout, first call only
 *   initialize(), entry: the screen colour tells why the game restarts, 0xFF
 *                        (blue) = game over, 0xFF0000 (red) = win
 *   led_set(), entry:    one call per loop iteration; stop after 200,000 */
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "cep_platform.h"
#include "invaders.h"

volatile uint32_t host_vram[1 << 20];
volatile uint32_t host_leds, host_pins, host_fb_mode;
volatile uint64_t host_mtime = UINT64_MAX, host_mtimecmp;

extern object_t object[];
int game_main(void);

static int inits, overs, wins, bad_wins;
static unsigned long iters, calls;

static int alive_aliens(void)
{
   int n = 0;
   for (int i = 2; i < 7; i++)
      n += object[i].alive != 0;
   return n;
}

void __cyg_profile_func_enter(void *fn, void *site)
{
   (void)site;
   if (++calls > 1000000000UL && iters == 0) {
      printf(
          "harness: 10^9 calls and led_set never called: update scripts/invaders_host/harness.c\n");
      exit(2);
   }
   if (fn == (void *)led_set && ++iters >= 200000) {
      printf("stop after %lu loop iterations: %d game overs, %d wins, %d wins with aliens still "
             "alive\n",
             iters, overs, wins, bad_wins);
      exit(bad_wins ? 1 : 0);
   }
   if (fn == (void *)initialize) {
      uint32_t colour = host_vram[0];
      if (inits++ == 0)
         return;
      if (colour == 0xFF) {
         if (overs++ < 3)
            printf("iter %lu: game over, restart (aliens alive %d)\n", iters, alive_aliens());
      } else if (colour == 0xFF0000) {
         int alive = alive_aliens();
         wins++;
         if (alive)
            bad_wins++;
         if (wins <= 3 || (alive && bad_wins <= 3))
            printf("iter %lu: WIN screen with %d alien(s) still alive%s\n", iters, alive,
                   alive ? "  <-- BUG" : "");
      }
   }
}

void __cyg_profile_func_exit(void *fn, void *site)
{
   (void)site;
   if (fn == (void *)initialize && inits == 1) {
      printf("start layout:");
      for (int i = 2; i < 7; i++)
         printf("  alien%d x=%d y=%d", i, object[i].x, object[i].y);
      printf("\n");
   }
}

int main(int argc, char **argv)
{
   if (argc > 1 && strcmp(argv[1], "fire") == 0)
      host_pins = 0x4u << 16; /* fire button held: bit 2 of push_button_get() */
   return game_main();
}
