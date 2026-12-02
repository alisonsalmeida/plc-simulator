#include <stdint.h>

#include "board_io.h"
#include "driver/uart.h"
#include "esp_log.h"
#include "esp_rom_serial_output.h"
#include "esp_system.h"
#include "esp_task_wdt.h"
#include "esp_timer.h"
#include "freertos/FreeRTOS.h"
#include "freertos/task.h"
#include "io_mapping.h"
#include "remote_io_proto.h"

static const char *TAG = "remote_io";

#define PROTO_UART UART_NUM_0
#define PROTO_BAUD 115200
#define UART_RX_BUF 256
#define UART_TX_BUF 256
#define UART_READ_TIMEOUT_MS 10 /* bounds the loop period, so the watchdogs are fed often */
#define IO_TASK_STACK 4096      /* ADC/DAC/uart calls; confirm with high-water mark on bench */
#define IO_TASK_PRIO 5          /* above idle/app_main, no other time-critical task exists */
#define IO_TASK_CORE 1          /* application core; core 0 keeps the system tasks */

/**
 * @brief Name of an ESP-IDF reset reason, for the boot banner.
 *
 * @param[in] r  esp_reset_reason_t: reason returned by esp_reset_reason().
 * @return const char*: static string, never NULL.
 */
static const char *reset_reason_name(esp_reset_reason_t r) {
    switch (r) {
    case ESP_RST_POWERON:
        return "power-on";
    case ESP_RST_SW:
        return "software";
    case ESP_RST_PANIC:
        return "panic";
    case ESP_RST_INT_WDT:
        return "interrupt watchdog";
    case ESP_RST_TASK_WDT:
        return "task watchdog";
    case ESP_RST_WDT:
        return "other watchdog";
    case ESP_RST_BROWNOUT:
        return "brownout";
    case ESP_RST_EXT:
        return "external pin";
    default:
        return "other";
    }
}

/**
 * @brief Current monotonic time in milliseconds (wraps at 2^32, handled by rio_link).
 *
 * @return uint32_t: milliseconds since boot, modulo 2^32.
 */
static uint32_t now_ms(void) {
    return (uint32_t)(esp_timer_get_time() / 1000);
}

/**
 * @brief Force every output to its safe state (DO inactive, AO 0 V).
 *
 * @return void
 */
static void outputs_safe(void) {
    static const int16_t zero[IO_AO_COUNT] = {0};
    board_io_write_do(0);
    board_io_write_ao(zero);
}

/**
 * @brief Apply a validated request and send the reply with the same seq.
 *
 * @param[in]     req   const rio_out_frame*: validated request.
 * @param[in,out] link  rio_link*: status latches are taken (and cleared) for this reply.
 * @return void
 */
static void handle_request(const rio_out_frame *req, rio_link *link) {
    rio_in_frame rep;
    uint8_t buf[RIO_IN_FRAME_LEN];

    board_io_write_do(req->do_bits);
    board_io_write_ao(req->ao);
    rep.seq = req->seq;
    rep.di_bits = board_io_read_di();
    board_io_read_ai(rep.ai);
    rep.status = rio_link_take_status(link);
    if (rio_in_encode(&rep, buf) == RIO_OK) {
        uart_write_bytes(PROTO_UART, buf, sizeof buf);
    }
}

/**
 * @brief I/O task: receive requests, apply outputs, reply, supervise the comm watchdog.
 *
 * Runs forever. Subscribed to the task watchdog and feeds it every loop (<= ~10 ms).
 * Only this task touches the UART, the parser, the link state and board_io.
 *
 * @param[in] arg  void*: unused.
 * @return void
 */
static void io_task(void *arg) {
    (void)arg;
    rio_parser parser;
    rio_link link;
    rio_out_frame req;
    uint8_t rx[32];

    rio_parser_init(&parser);
    rio_link_init(&link, now_ms());
    ESP_ERROR_CHECK(esp_task_wdt_add(NULL));

    for (;;) {
        esp_task_wdt_reset();
        int n = uart_read_bytes(PROTO_UART, rx, sizeof rx, pdMS_TO_TICKS(UART_READ_TIMEOUT_MS));
        for (int i = 0; i < n; i++) {
            rio_status st = rio_parser_feed(&parser, rx[i], &req);
            if (st == RIO_ERR_CRC) {
                rio_link_on_crc_error(&link);
            } else if (st == RIO_OK) {
                rio_link_on_valid(&link, now_ms());
                handle_request(&req, &link);
            }
        }
        if (rio_link_poll(&link, now_ms())) {
            outputs_safe();
        }
    }
}

/**
 * @brief Firmware entry: log the boot banner, silence logs, set up I/O and UART, start the task.
 *
 * Logging is switched off before the protocol UART is opened: UART0 is shared with the console
 * and any log line would corrupt the binary frames.
 *
 * @return void
 */
void app_main(void) {
    ESP_LOGI(TAG, "remote I/O adapter, protocol v1, reset reason: %s",
             reset_reason_name(esp_reset_reason()));
    ESP_LOGI(TAG, "logging off from now on: UART0 carries the binary protocol");
    fflush(stdout);
    esp_rom_output_tx_wait_idle(0);
    esp_log_level_set("*", ESP_LOG_NONE);

    if (board_io_init() != ESP_OK) {
        /* Logs are off; a failed init is a wiring/config bug, restart makes it visible. */
        esp_restart();
    }

    uart_config_t cfg = {
        .baud_rate = PROTO_BAUD,
        .data_bits = UART_DATA_8_BITS,
        .parity = UART_PARITY_DISABLE,
        .stop_bits = UART_STOP_BITS_1,
        .flow_ctrl = UART_HW_FLOWCTRL_DISABLE,
        .source_clk = UART_SCLK_DEFAULT,
    };
    ESP_ERROR_CHECK(uart_driver_install(PROTO_UART, UART_RX_BUF, UART_TX_BUF, 0, NULL, 0));
    ESP_ERROR_CHECK(uart_param_config(PROTO_UART, &cfg));
    ESP_ERROR_CHECK(uart_set_pin(PROTO_UART, UART_PIN_NO_CHANGE, UART_PIN_NO_CHANGE,
                                 UART_PIN_NO_CHANGE, UART_PIN_NO_CHANGE));

    BaseType_t ok = xTaskCreatePinnedToCore(io_task, "io", IO_TASK_STACK, NULL, IO_TASK_PRIO, NULL,
                                            IO_TASK_CORE);
    if (ok != pdPASS) {
        esp_restart();
    }
}
