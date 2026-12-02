/**
 * @file io_mapping.h
 * @brief Pin mapping of the remote I/O adapter. THIS IS THE ONLY FILE THE TEACHER EDITS.
 *
 * Each point is one line inside a table macro. Use -1 for "point not wired" (it reads 0 / is
 * ignored). Wrong pin choices stop the build with a clear message (see the checks at the end).
 *
 * Board: ESP32 DevKit V1 (WROOM-32). Serial protocol: UART0 over the USB bridge, so GPIO1 and
 * GPIO3 are reserved and rejected.
 *
 * -------------------------------------------------------------------------------------------
 * Digital input (DI): X(gpio, active_low)
 *   Button between the GPIO and GND, no external resistor. The firmware enables the internal
 *   pull-up (GPIO < 34 only; GPIO 34..39 have no pull-up, add an external 10k to 3V3).
 *       3V3 --[internal pull-up]-- GPIO4 --[button]-- GND        -> X(4, 1)   pressed = 1
 *   active_low = 1: pressed (GPIO low) reads as 1.  active_low = 0: GPIO high reads as 1.
 *
 * Digital output (DO): X(gpio, active_low)
 *   LED with resistor (~330 ohm) to GND:
 *       GPIO21 --[330R]--[LED>]-- GND                            -> X(21, 0)   on = GPIO high
 *   NOTE: relay modules are usually ACTIVE-LOW (input low = relay on). For those use
 *   active_low = 1, e.g. relay IN1 on GPIO27:                    -> X(27, 1)
 *   The inactive level (all DO off, also on comm loss) is high when active_low = 1.
 *   GPIO 34..39 are input-only and can never be a DO.
 *
 * Analog input (AI): X(gpio)    ADC1 only: GPIO 32..39 (ADC2 is unusable, shared with Wi-Fi).
 *   Potentiometer 10k, 0..3.3 V (12 dB attenuation, ADC reads 0..4095 -> 0..32767 counts):
 *       3V3 --[pot end]   [pot wiper]--> GPIO34   [pot end]-- GND   -> X(34)
 *
 * Analog output (AO): X(gpio)   Real 8-bit DAC: GPIO25 (DAC1) or GPIO26 (DAC2) only.
 *   0..32767 counts -> 0..3.3 V. The DAC output is weak: buffer it (op-amp) for loads.
 *       GPIO25 --> voltmeter / scope input                         -> X(25)
 * -------------------------------------------------------------------------------------------
 */
#ifndef IO_MAPPING_H
#define IO_MAPPING_H

#include <stdint.h>

#define IO_DI_COUNT 8
#define IO_DO_COUNT 8
#define IO_AI_COUNT 2
#define IO_AO_COUNT 2

/* clang-format off */

/** DI0..DI7 -> I:s/0..7 of REM-IB8. Columns: GPIO, active_low. Buttons to GND. */
#define IO_DI_POINTS(X) \
    X(4, 1)  X(5, 1)  X(13, 1) X(14, 1) \
    X(16, 1) X(17, 1) X(18, 1) X(19, 1)

/** DO0..DO7 -> O:s/0..7 of REM-OB8. Columns: GPIO, active_low. LEDs active-high. */
#define IO_DO_POINTS(X) \
    X(21, 0) X(22, 0) X(23, 0) X(27, 0) \
    X(32, 0) X(33, 0) X(2, 0)  X(15, 0)

/** AI0..AI1 -> I:s.0..1 of REM-NI2. Column: GPIO (ADC1). Potentiometers 0-3.3 V. */
#define IO_AI_POINTS(X) X(34) X(35)

/** AO0..AO1 -> O:s.0..1 of REM-NO2. Column: GPIO (25 or 26). DAC1, DAC2. */
#define IO_AO_POINTS(X) X(25) X(26)

/* clang-format on */

/* ===================== Compile-time checks (do not edit below this line) ================== */

/* clang-format off */
#define IO_BIT(g) (((g) >= 0 && (g) <= 39) ? (1ULL << (g)) : 0ULL)
#define IO_N2(g, al) +1
#define IO_N1(g) +1
#define IO_SUM2(g, al) +IO_BIT(g)
#define IO_SUM1(g) +IO_BIT(g)
#define IO_OR2(g, al) | IO_BIT(g)
#define IO_OR1(g) | IO_BIT(g)
#define IO_RANGE2(g, al) +(((g) < -1 || (g) > 39) ? 1 : 0)
#define IO_RANGE1(g) +(((g) < -1 || (g) > 39) ? 1 : 0)
#define IO_BADAO1(g) +(((g) != -1 && (g) != 25 && (g) != 26) ? 1 : 0)
#define IO_BADAI1(g) +(((g) != -1 && ((g) < 32 || (g) > 39)) ? 1 : 0)
#define IO_INPUTONLY2(g, al) +(((g) >= 34 && (g) <= 39) ? 1 : 0)

/** GPIOs never allowed: 1,3 (UART0 protocol), 6..11 (flash), 20,24,28..31 (do not exist). */
#define IO_FORBIDDEN_MASK                                                                          \
    ((1ULL << 1) | (1ULL << 3) | (1ULL << 6) | (1ULL << 7) | (1ULL << 8) | (1ULL << 9) |         \
     (1ULL << 10) | (1ULL << 11) | (1ULL << 20) | (1ULL << 24) | (1ULL << 28) | (1ULL << 29) |   \
     (1ULL << 30) | (1ULL << 31))

#define IO_ALL_SUM (0ULL IO_DI_POINTS(IO_SUM2) IO_DO_POINTS(IO_SUM2) IO_AI_POINTS(IO_SUM1) IO_AO_POINTS(IO_SUM1))
#define IO_ALL_OR (0ULL IO_DI_POINTS(IO_OR2) IO_DO_POINTS(IO_OR2) IO_AI_POINTS(IO_OR1) IO_AO_POINTS(IO_OR1))

_Static_assert((0 IO_DI_POINTS(IO_N2)) == IO_DI_COUNT, "io_mapping: IO_DI_POINTS must list 8 points");
_Static_assert((0 IO_DO_POINTS(IO_N2)) == IO_DO_COUNT, "io_mapping: IO_DO_POINTS must list 8 points");
_Static_assert((0 IO_AI_POINTS(IO_N1)) == IO_AI_COUNT, "io_mapping: IO_AI_POINTS must list 2 points");
_Static_assert((0 IO_AO_POINTS(IO_N1)) == IO_AO_COUNT, "io_mapping: IO_AO_POINTS must list 2 points");

_Static_assert((0 IO_DI_POINTS(IO_RANGE2) IO_DO_POINTS(IO_RANGE2) IO_AI_POINTS(IO_RANGE1)
                        IO_AO_POINTS(IO_RANGE1)) == 0,
               "io_mapping: GPIO number must be -1 (unused) or 0..39");
_Static_assert((IO_ALL_OR & IO_FORBIDDEN_MASK) == 0,
               "io_mapping: GPIO 1/3 (UART0 protocol), 6..11 (flash) and non-existent pins are forbidden");
_Static_assert((0 IO_AO_POINTS(IO_BADAO1)) == 0, "io_mapping: AO must be GPIO 25 or 26 (DAC) or -1");
_Static_assert((0 IO_AI_POINTS(IO_BADAI1)) == 0, "io_mapping: AI must be an ADC1 GPIO (32..39) or -1");
_Static_assert((0 IO_DO_POINTS(IO_INPUTONLY2)) == 0,
               "io_mapping: GPIO 34..39 are input-only and cannot be used as DO");
_Static_assert(IO_ALL_SUM == IO_ALL_OR, "io_mapping: a GPIO is used by more than one point");

/* clang-format on */

#endif /* IO_MAPPING_H */
