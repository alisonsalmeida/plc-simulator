#include "board_io.h"

#include "driver/dac_oneshot.h"
#include "driver/gpio.h"
#include "esp_adc/adc_oneshot.h"
#include "esp_log.h"
#include "io_mapping.h"
#include "remote_io_proto.h"

static const char *TAG = "board_io";

#define IO_X_GPIO2(g, al) (g),
#define IO_X_AL2(g, al) (al),
#define IO_X_GPIO1(g) (g),

static const int8_t k_di_gpio[IO_DI_COUNT] = {IO_DI_POINTS(IO_X_GPIO2)};
static const uint8_t k_di_low[IO_DI_COUNT] = {IO_DI_POINTS(IO_X_AL2)};
static const int8_t k_do_gpio[IO_DO_COUNT] = {IO_DO_POINTS(IO_X_GPIO2)};
static const uint8_t k_do_low[IO_DO_COUNT] = {IO_DO_POINTS(IO_X_AL2)};
static const int8_t k_ai_gpio[IO_AI_COUNT] = {IO_AI_POINTS(IO_X_GPIO1)};
static const int8_t k_ao_gpio[IO_AO_COUNT] = {IO_AO_POINTS(IO_X_GPIO1)};

static adc_oneshot_unit_handle_t s_adc;
static adc_channel_t s_ai_chan[IO_AI_COUNT];
static dac_oneshot_handle_t s_dac[IO_AO_COUNT];

/** First GPIO without internal pull resistors (input-only pins). */
#define NO_PULL_FROM 34

/**
 * @brief Configure the digital inputs with the pull resistor matching the active level.
 *
 * @return esp_err_t: ESP_OK or the first GPIO driver error.
 */
static esp_err_t init_di(void) {
    for (int i = 0; i < IO_DI_COUNT; i++) {
        if (k_di_gpio[i] < 0) {
            continue;
        }
        gpio_num_t pin = (gpio_num_t)k_di_gpio[i];
        gpio_pull_mode_t pull = GPIO_FLOATING;
        if (k_di_gpio[i] < NO_PULL_FROM) {
            pull = k_di_low[i] ? GPIO_PULLUP_ONLY : GPIO_PULLDOWN_ONLY;
        }
        gpio_config_t cfg = {
            .pin_bit_mask = 1ULL << pin,
            .mode = GPIO_MODE_INPUT,
            .pull_up_en = (pull == GPIO_PULLUP_ONLY) ? GPIO_PULLUP_ENABLE : GPIO_PULLUP_DISABLE,
            .pull_down_en =
                (pull == GPIO_PULLDOWN_ONLY) ? GPIO_PULLDOWN_ENABLE : GPIO_PULLDOWN_DISABLE,
            .intr_type = GPIO_INTR_DISABLE,
        };
        esp_err_t err = gpio_config(&cfg);
        if (err != ESP_OK) {
            return err;
        }
    }
    return ESP_OK;
}

/**
 * @brief Configure the digital outputs, driving the inactive level before enabling them.
 *
 * @return esp_err_t: ESP_OK or the first GPIO driver error.
 */
static esp_err_t init_do(void) {
    for (int i = 0; i < IO_DO_COUNT; i++) {
        if (k_do_gpio[i] < 0) {
            continue;
        }
        gpio_num_t pin = (gpio_num_t)k_do_gpio[i];
        esp_err_t err = gpio_reset_pin(pin);
        if (err == ESP_OK) {
            err = gpio_set_level(pin, k_do_low[i] ? 1 : 0);
        }
        if (err == ESP_OK) {
            err = gpio_set_direction(pin, GPIO_MODE_OUTPUT);
        }
        if (err != ESP_OK) {
            return err;
        }
    }
    return ESP_OK;
}

/**
 * @brief Create the ADC1 oneshot unit and configure each mapped channel (12-bit, 12 dB).
 *
 * @return esp_err_t: ESP_OK or the first ADC driver error.
 */
static esp_err_t init_ai(void) {
    adc_oneshot_unit_init_cfg_t unit_cfg = {.unit_id = ADC_UNIT_1};
    esp_err_t err = adc_oneshot_new_unit(&unit_cfg, &s_adc);
    if (err != ESP_OK) {
        return err;
    }
    adc_oneshot_chan_cfg_t chan_cfg = {.atten = ADC_ATTEN_DB_12, .bitwidth = ADC_BITWIDTH_12};
    for (int i = 0; i < IO_AI_COUNT; i++) {
        if (k_ai_gpio[i] < 0) {
            continue;
        }
        adc_unit_t unit;
        err = adc_oneshot_io_to_channel(k_ai_gpio[i], &unit, &s_ai_chan[i]);
        if (err == ESP_OK) {
            err = adc_oneshot_config_channel(s_adc, s_ai_chan[i], &chan_cfg);
        }
        if (err != ESP_OK) {
            return err;
        }
    }
    return ESP_OK;
}

/**
 * @brief Create a DAC oneshot channel per mapped analog output, starting at 0 V.
 *
 * @return esp_err_t: ESP_OK or the first DAC driver error.
 */
static esp_err_t init_ao(void) {
    for (int i = 0; i < IO_AO_COUNT; i++) {
        if (k_ao_gpio[i] < 0) {
            continue;
        }
        dac_oneshot_config_t cfg = {.chan_id = (k_ao_gpio[i] == 25) ? DAC_CHAN_0 : DAC_CHAN_1};
        esp_err_t err = dac_oneshot_new_channel(&cfg, &s_dac[i]);
        if (err == ESP_OK) {
            err = dac_oneshot_output_voltage(s_dac[i], 0);
        }
        if (err != ESP_OK) {
            return err;
        }
    }
    return ESP_OK;
}

esp_err_t board_io_init(void) {
    esp_err_t err = init_do();
    if (err == ESP_OK) {
        err = init_di();
    }
    if (err == ESP_OK) {
        err = init_ai();
    }
    if (err == ESP_OK) {
        err = init_ao();
    }
    if (err != ESP_OK) {
        ESP_LOGE(TAG, "init failed: %s", esp_err_to_name(err));
    }
    return err;
}

uint8_t board_io_read_di(void) {
    uint8_t bits = 0;
    for (int i = 0; i < IO_DI_COUNT; i++) {
        if (k_di_gpio[i] < 0) {
            continue;
        }
        int level = gpio_get_level((gpio_num_t)k_di_gpio[i]) ? 1 : 0;
        if ((level ^ (k_di_low[i] ? 1 : 0)) != 0) {
            bits |= (uint8_t)(1u << i);
        }
    }
    return bits;
}

void board_io_read_ai(uint16_t *counts) {
    for (int i = 0; i < IO_AI_COUNT; i++) {
        int raw = 0;
        counts[i] = 0;
        if (k_ai_gpio[i] >= 0 && adc_oneshot_read(s_adc, s_ai_chan[i], &raw) == ESP_OK &&
            raw >= 0) {
            counts[i] = rio_adc12_to_counts((uint16_t)raw);
        }
    }
}

void board_io_write_do(uint8_t bits) {
    for (int i = 0; i < IO_DO_COUNT; i++) {
        if (k_do_gpio[i] < 0) {
            continue;
        }
        int active = (bits >> i) & 1;
        gpio_set_level((gpio_num_t)k_do_gpio[i], active ^ (k_do_low[i] ? 1 : 0));
    }
}

void board_io_write_ao(const int16_t *counts) {
    for (int i = 0; i < IO_AO_COUNT; i++) {
        if (k_ao_gpio[i] >= 0) {
            dac_oneshot_output_voltage(s_dac[i], rio_counts_to_dac8(counts[i]));
        }
    }
}
