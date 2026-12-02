/**
 * @file board_io.h
 * @brief Hardware access for the remote I/O points (GPIO, ADC1 oneshot, DAC oneshot).
 *
 * Pin assignment comes from io_mapping.h. Not thread-safe: only the I/O task may call it.
 */
#ifndef BOARD_IO_H
#define BOARD_IO_H

#include <stdint.h>

#include "esp_err.h"

/**
 * @brief Configure all mapped GPIOs, the ADC1 unit and the DAC channels.
 *
 * Outputs are driven to their inactive level before being enabled, DAC outputs start at 0.
 *
 * @return esp_err_t: ESP_OK, or the first driver error (logged).
 */
esp_err_t board_io_init(void);

/**
 * @brief Read the digital inputs, already converted to active-high.
 *
 * @return uint8_t: bit n = DI point n (unused points read 0).
 */
uint8_t board_io_read_di(void);

/**
 * @brief Read the analog inputs (ADC1, 12 dB attenuation) scaled to counts.
 *
 * @param[out] counts  uint16_t*: array of IO_AI_COUNT values, 0..32767 (unused points give 0).
 * @return void
 */
void board_io_read_ai(uint16_t *counts);

/**
 * @brief Drive the digital outputs honoring each point's active-low flag.
 *
 * @param[in] bits  uint8_t: bit n set = DO point n active.
 * @return void
 */
void board_io_write_do(uint8_t bits);

/**
 * @brief Drive the DAC outputs.
 *
 * @param[in] counts  const int16_t*: IO_AO_COUNT values; negative gives 0 V, 32767 gives 3.3 V.
 * @return void
 */
void board_io_write_ao(const int16_t *counts);

#endif /* BOARD_IO_H */
