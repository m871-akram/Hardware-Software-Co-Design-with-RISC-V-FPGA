/* Host stub of cep_platform.h: peripherals are plain host variables. */
#ifndef __CEP_PLATFORM_H__
#define __CEP_PLATFORM_H__
#include <stdint.h>
extern volatile uint32_t host_vram[1 << 20];
extern volatile uint32_t host_leds, host_pins, host_fb_mode;
extern volatile uint64_t host_mtime, host_mtimecmp;
#define REG_LEDS_ADDR               (&host_leds)
#define REG_PIN_ADDR                (&host_pins)
#define FRAME_BUFFER_CTRL_MODE_REG  (&host_fb_mode)
#define VRAM_OFFSET                 (host_vram)
#define CLINT_TIMER_CMP             (&host_mtimecmp)
#define CLINT_TIMER_CMP_HI          ((volatile uint32_t *)&host_mtimecmp + 1)
#define CLINT_TIMER_CMP_LO          ((volatile uint32_t *)&host_mtimecmp)
#define CLINT_TIMER                 (&host_mtime)
#define CLINT_TIMER_HI              ((volatile uint32_t *)&host_mtime + 1)
#define CLINT_TIMER_LOW             ((volatile uint32_t *)&host_mtime)
#define DISPLAY_WIDTH  320
#define DISPLAY_HEIGHT 240
#define HDMI_MODE_720p_60Hz  4
#define HDMI_MODE_1080p_60Hz 19
#define TIMER_FREQ  50000
void timer_set(uint32_t period, uint32_t start_value);
void timer_wait(void);
void timer_set_and_wait(uint32_t period, uint32_t time);
void led_set(uint32_t value);
uint32_t push_button_get();
#endif
