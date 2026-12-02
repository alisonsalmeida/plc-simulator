/**
 * @file remote_io_proto.h
 * @brief Remote I/O serial protocol v1: CRC-8, frame codec, stream parser, link watchdog, scaling.
 *
 * Portable C11, no ESP-IDF or FreeRTOS dependency, no dynamic allocation, no logging.
 * Wire format: see docs/remote-io-spec.md (repo root). All multi-byte fields are little-endian.
 */
#ifndef REMOTE_IO_PROTO_H
#define REMOTE_IO_PROTO_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#define RIO_SYNC_OUT 0xA5u /**< Sync byte of host -> ESP32 (output) frames. */
#define RIO_SYNC_IN 0x5Au  /**< Sync byte of ESP32 -> host (input) frames. */
#define RIO_OUT_FRAME_LEN 8u
#define RIO_IN_FRAME_LEN 9u

#define RIO_STATUS_WDT_TRIPPED 0x01u /**< Status bit0: comm watchdog tripped since last reply. */
#define RIO_STATUS_CRC_ERROR 0x02u   /**< Status bit1: CRC error seen since last reply. */

#define RIO_COMM_TIMEOUT_MS 500u /**< No valid request for this long trips the watchdog. */
#define RIO_ADC_MAX 4095u        /**< 12-bit ADC full scale. */
#define RIO_COUNTS_MAX 32767u    /**< Analog full scale in counts. */

/** Result codes of the protocol library. */
typedef enum {
    RIO_OK = 0,     /**< Success / frame complete. */
    RIO_NEED_MORE,  /**< Parser: byte accepted, frame not complete yet. */
    RIO_ERR_ARG,    /**< NULL pointer argument. */
    RIO_ERR_LENGTH, /**< Buffer length differs from the frame length. */
    RIO_ERR_SYNC,   /**< First byte is not the expected sync byte. */
    RIO_ERR_CRC,    /**< CRC mismatch. */
    RIO_ERR_FIELD   /**< Field value not representable on the wire. */
} rio_status;

/** Decoded host -> ESP32 frame. */
typedef struct {
    uint8_t seq;     /**< Sequence number, echoed in the reply. */
    uint8_t do_bits; /**< Digital outputs, bit n = point n. */
    int16_t ao[2];   /**< Analog output counts; negative means 0. */
} rio_out_frame;

/** Decoded ESP32 -> host frame. */
typedef struct {
    uint8_t seq;     /**< Echo of the request sequence number. */
    uint8_t di_bits; /**< Digital inputs, already active-high, bit n = point n. */
    uint16_t ai[2];  /**< Analog input counts, 0..32767. */
    uint8_t status;  /**< RIO_STATUS_* bits. */
} rio_in_frame;

/** Byte-stream parser state for host -> ESP32 frames (fixed storage, no allocation). */
typedef struct {
    uint8_t buf[RIO_OUT_FRAME_LEN]; /**< Candidate frame bytes, buf[0] is always RIO_SYNC_OUT. */
    uint8_t len;                    /**< Number of valid bytes in buf. */
    uint32_t crc_errors;            /**< Complete candidate frames rejected for CRC. */
} rio_parser;

/** Link supervision state: comm watchdog and reply status latches. */
typedef struct {
    uint32_t last_ms;  /**< Time of the last valid request. */
    bool safe;         /**< True while outputs are forced to their safe state. */
    bool trip_latched; /**< Watchdog tripped since the last status was taken. */
    bool crc_latched;  /**< CRC error seen since the last status was taken. */
} rio_link;

/**
 * @brief Name of a status code, for logs and test messages.
 *
 * @param[in] s  rio_status: status code.
 * @return const char*: static string, never NULL.
 */
const char *rio_status_name(rio_status s);

/**
 * @brief CRC-8/SMBUS (poly 0x07, init 0x00, no reflection, xorout 0x00).
 *
 * @param[in] data  const uint8_t*: bytes to checksum; may be NULL only when len is 0.
 * @param[in] len   size_t: number of bytes.
 * @return uint8_t: the CRC.
 */
uint8_t rio_crc8(const uint8_t *data, size_t len);

/**
 * @brief Decode and validate a host -> ESP32 frame (length, sync, CRC, in this order).
 *
 * @param[in]  buf  const uint8_t*: frame bytes.
 * @param[in]  len  size_t: number of bytes in buf; must be RIO_OUT_FRAME_LEN.
 * @param[out] out  rio_out_frame*: filled only on RIO_OK.
 * @return rio_status: RIO_OK, RIO_ERR_ARG, RIO_ERR_LENGTH, RIO_ERR_SYNC or RIO_ERR_CRC.
 */
rio_status rio_out_decode(const uint8_t *buf, size_t len, rio_out_frame *out);

/**
 * @brief Encode a host -> ESP32 frame (used by tests and host tools).
 *
 * @param[in]  f    const rio_out_frame*: frame to encode.
 * @param[out] buf  uint8_t*: destination, capacity of at least RIO_OUT_FRAME_LEN bytes.
 * @return rio_status: RIO_OK or RIO_ERR_ARG.
 */
rio_status rio_out_encode(const rio_out_frame *f, uint8_t *buf);

/**
 * @brief Encode an ESP32 -> host frame.
 *
 * @param[in]  f    const rio_in_frame*: frame to encode; ai values above 32767 are rejected.
 * @param[out] buf  uint8_t*: destination, capacity of at least RIO_IN_FRAME_LEN bytes.
 * @return rio_status: RIO_OK, RIO_ERR_ARG or RIO_ERR_FIELD.
 */
rio_status rio_in_encode(const rio_in_frame *f, uint8_t *buf);

/**
 * @brief Decode and validate an ESP32 -> host frame (length, sync, CRC, field range).
 *
 * @param[in]  buf  const uint8_t*: frame bytes.
 * @param[in]  len  size_t: number of bytes in buf; must be RIO_IN_FRAME_LEN.
 * @param[out] out  rio_in_frame*: filled only on RIO_OK.
 * @return rio_status: RIO_OK, RIO_ERR_ARG, RIO_ERR_LENGTH, RIO_ERR_SYNC, RIO_ERR_CRC or
 *         RIO_ERR_FIELD.
 */
rio_status rio_in_decode(const uint8_t *buf, size_t len, rio_in_frame *out);

/**
 * @brief Reset a parser to the empty state and clear its CRC error counter.
 *
 * @param[out] p  rio_parser*: parser to initialise.
 * @return void
 */
void rio_parser_init(rio_parser *p);

/**
 * @brief Feed one received byte to the parser.
 *
 * Bytes before a sync byte are discarded. After a CRC failure the first byte is dropped and the
 * parser resyncs on the next 0xA5 already buffered, so a frame hidden inside garbage is found.
 * Work per call is bounded by RIO_OUT_FRAME_LEN.
 *
 * @param[in,out] p     rio_parser*: parser state.
 * @param[in]     byte  uint8_t: next received byte.
 * @param[out]    out   rio_out_frame*: filled only when RIO_OK is returned.
 * @return rio_status: RIO_OK (frame complete and valid), RIO_NEED_MORE, RIO_ERR_CRC (a candidate
 *         frame was dropped) or RIO_ERR_ARG.
 */
rio_status rio_parser_feed(rio_parser *p, uint8_t byte, rio_out_frame *out);

/**
 * @brief Start link supervision at the given time (counts as "just heard from the host").
 *
 * @param[out] l       rio_link*: link state to initialise.
 * @param[in]  now_ms  uint32_t: monotonic milliseconds (wraps safely).
 * @return void
 */
void rio_link_init(rio_link *l, uint32_t now_ms);

/**
 * @brief Register a valid request: restarts the watchdog and leaves the safe state.
 *
 * @param[in,out] l       rio_link*: link state.
 * @param[in]     now_ms  uint32_t: monotonic milliseconds.
 * @return void
 */
void rio_link_on_valid(rio_link *l, uint32_t now_ms);

/**
 * @brief Register a CRC error: latches RIO_STATUS_CRC_ERROR until the next reply.
 *
 * @param[in,out] l  rio_link*: link state.
 * @return void
 */
void rio_link_on_crc_error(rio_link *l);

/**
 * @brief Evaluate the watchdog.
 *
 * @param[in,out] l       rio_link*: link state; latches RIO_STATUS_WDT_TRIPPED on the first trip.
 * @param[in]     now_ms  uint32_t: monotonic milliseconds.
 * @return bool: true when outputs must be in the safe state (no valid request for
 *         RIO_COMM_TIMEOUT_MS or more).
 */
bool rio_link_poll(rio_link *l, uint32_t now_ms);

/**
 * @brief Take the status byte for a reply and clear the latches.
 *
 * @param[in,out] l  rio_link*: link state.
 * @return uint8_t: RIO_STATUS_* bits seen since the previous call.
 */
uint8_t rio_link_take_status(rio_link *l);

/**
 * @brief Scale a 12-bit ADC reading to analog counts (0..4095 -> 0..32767, rounded).
 *
 * @param[in] raw  uint16_t: ADC reading; values above 4095 are clamped.
 * @return uint16_t: counts 0..32767.
 */
uint16_t rio_adc12_to_counts(uint16_t raw);

/**
 * @brief Scale analog output counts to an 8-bit DAC value (0..32767 -> 0..255, rounded).
 *
 * @param[in] counts  int16_t: output counts; negative values give 0, values above 32767 give 255.
 * @return uint8_t: DAC value 0..255.
 */
uint8_t rio_counts_to_dac8(int16_t counts);

#endif /* REMOTE_IO_PROTO_H */
