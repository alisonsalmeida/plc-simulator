#include "remote_io_proto.h"

#include <string.h>

/**
 * @brief Read a little-endian u16.
 *
 * @param[in] p  const uint8_t*: first of the 2 bytes.
 * @return uint16_t: the decoded value.
 */
static uint16_t rd16(const uint8_t *p) {
    return (uint16_t)((uint16_t)p[0] | ((uint16_t)p[1] << 8));
}

/**
 * @brief Write a little-endian u16.
 *
 * @param[out] p  uint8_t*: destination of 2 bytes.
 * @param[in]  v  uint16_t: value to store.
 * @return void
 */
static void wr16(uint8_t *p, uint16_t v) {
    p[0] = (uint8_t)(v & 0xFFu);
    p[1] = (uint8_t)(v >> 8);
}

const char *rio_status_name(rio_status s) {
    switch (s) {
    case RIO_OK:
        return "RIO_OK";
    case RIO_NEED_MORE:
        return "RIO_NEED_MORE";
    case RIO_ERR_ARG:
        return "RIO_ERR_ARG";
    case RIO_ERR_LENGTH:
        return "RIO_ERR_LENGTH";
    case RIO_ERR_SYNC:
        return "RIO_ERR_SYNC";
    case RIO_ERR_CRC:
        return "RIO_ERR_CRC";
    case RIO_ERR_FIELD:
        return "RIO_ERR_FIELD";
    default:
        return "RIO_UNKNOWN";
    }
}

uint8_t rio_crc8(const uint8_t *data, size_t len) {
    uint8_t crc = 0u;
    for (size_t i = 0; i < len; i++) {
        crc ^= data[i];
        for (int bit = 0; bit < 8; bit++) {
            crc = (uint8_t)((crc & 0x80u) ? ((crc << 1) ^ 0x07u) : ((unsigned)crc << 1));
        }
    }
    return crc;
}

rio_status rio_out_decode(const uint8_t *buf, size_t len, rio_out_frame *out) {
    if (buf == NULL || out == NULL) {
        return RIO_ERR_ARG;
    }
    if (len != RIO_OUT_FRAME_LEN) {
        return RIO_ERR_LENGTH;
    }
    if (buf[0] != RIO_SYNC_OUT) {
        return RIO_ERR_SYNC;
    }
    if (rio_crc8(&buf[1], 6) != buf[7]) {
        return RIO_ERR_CRC;
    }
    out->seq = buf[1];
    out->do_bits = buf[2];
    out->ao[0] = (int16_t)rd16(&buf[3]);
    out->ao[1] = (int16_t)rd16(&buf[5]);
    return RIO_OK;
}

rio_status rio_out_encode(const rio_out_frame *f, uint8_t *buf) {
    if (f == NULL || buf == NULL) {
        return RIO_ERR_ARG;
    }
    buf[0] = RIO_SYNC_OUT;
    buf[1] = f->seq;
    buf[2] = f->do_bits;
    wr16(&buf[3], (uint16_t)f->ao[0]);
    wr16(&buf[5], (uint16_t)f->ao[1]);
    buf[7] = rio_crc8(&buf[1], 6);
    return RIO_OK;
}

rio_status rio_in_encode(const rio_in_frame *f, uint8_t *buf) {
    if (f == NULL || buf == NULL) {
        return RIO_ERR_ARG;
    }
    if (f->ai[0] > RIO_COUNTS_MAX || f->ai[1] > RIO_COUNTS_MAX) {
        return RIO_ERR_FIELD;
    }
    buf[0] = RIO_SYNC_IN;
    buf[1] = f->seq;
    buf[2] = f->di_bits;
    wr16(&buf[3], f->ai[0]);
    wr16(&buf[5], f->ai[1]);
    buf[7] = f->status;
    buf[8] = rio_crc8(&buf[1], 7);
    return RIO_OK;
}

rio_status rio_in_decode(const uint8_t *buf, size_t len, rio_in_frame *out) {
    if (buf == NULL || out == NULL) {
        return RIO_ERR_ARG;
    }
    if (len != RIO_IN_FRAME_LEN) {
        return RIO_ERR_LENGTH;
    }
    if (buf[0] != RIO_SYNC_IN) {
        return RIO_ERR_SYNC;
    }
    if (rio_crc8(&buf[1], 7) != buf[8]) {
        return RIO_ERR_CRC;
    }
    uint16_t ai0 = rd16(&buf[3]);
    uint16_t ai1 = rd16(&buf[5]);
    if (ai0 > RIO_COUNTS_MAX || ai1 > RIO_COUNTS_MAX) {
        return RIO_ERR_FIELD;
    }
    out->seq = buf[1];
    out->di_bits = buf[2];
    out->ai[0] = ai0;
    out->ai[1] = ai1;
    out->status = buf[7];
    return RIO_OK;
}

void rio_parser_init(rio_parser *p) {
    if (p == NULL) {
        return;
    }
    memset(p, 0, sizeof(*p));
}

/**
 * @brief Drop the first buffered byte and keep everything from the next sync byte on.
 *
 * @param[in,out] p  rio_parser*: parser with a rejected candidate frame in buf.
 * @return void
 */
static void parser_resync(rio_parser *p) {
    uint8_t start = 1;
    while (start < p->len && p->buf[start] != RIO_SYNC_OUT) {
        start++;
    }
    uint8_t keep = (uint8_t)(p->len - start);
    memmove(p->buf, &p->buf[start], keep);
    p->len = keep;
}

rio_status rio_parser_feed(rio_parser *p, uint8_t byte, rio_out_frame *out) {
    if (p == NULL || out == NULL) {
        return RIO_ERR_ARG;
    }
    if (p->len == 0 && byte != RIO_SYNC_OUT) {
        return RIO_NEED_MORE;
    }
    p->buf[p->len++] = byte;
    if (p->len < RIO_OUT_FRAME_LEN) {
        return RIO_NEED_MORE;
    }
    if (rio_out_decode(p->buf, p->len, out) == RIO_OK) {
        p->len = 0;
        return RIO_OK;
    }
    p->crc_errors++;
    parser_resync(p);
    return RIO_ERR_CRC;
}

void rio_link_init(rio_link *l, uint32_t now_ms) {
    if (l == NULL) {
        return;
    }
    l->last_ms = now_ms;
    l->safe = false;
    l->trip_latched = false;
    l->crc_latched = false;
}

void rio_link_on_valid(rio_link *l, uint32_t now_ms) {
    if (l == NULL) {
        return;
    }
    l->last_ms = now_ms;
    l->safe = false;
}

void rio_link_on_crc_error(rio_link *l) {
    if (l != NULL) {
        l->crc_latched = true;
    }
}

bool rio_link_poll(rio_link *l, uint32_t now_ms) {
    if (l == NULL) {
        return true;
    }
    if (!l->safe && (uint32_t)(now_ms - l->last_ms) >= RIO_COMM_TIMEOUT_MS) {
        l->safe = true;
        l->trip_latched = true;
    }
    return l->safe;
}

uint8_t rio_link_take_status(rio_link *l) {
    if (l == NULL) {
        return 0u;
    }
    uint8_t st = 0u;
    if (l->trip_latched) {
        st |= RIO_STATUS_WDT_TRIPPED;
    }
    if (l->crc_latched) {
        st |= RIO_STATUS_CRC_ERROR;
    }
    l->trip_latched = false;
    l->crc_latched = false;
    return st;
}

uint16_t rio_adc12_to_counts(uint16_t raw) {
    uint32_t r = raw > RIO_ADC_MAX ? RIO_ADC_MAX : raw;
    return (uint16_t)((r * RIO_COUNTS_MAX + RIO_ADC_MAX / 2u) / RIO_ADC_MAX);
}

uint8_t rio_counts_to_dac8(int16_t counts) {
    if (counts <= 0) {
        return 0u;
    }
    uint32_t c = (uint32_t)counts;
    if (c > RIO_COUNTS_MAX) {
        c = RIO_COUNTS_MAX;
    }
    return (uint8_t)((c * 255u + RIO_COUNTS_MAX / 2u) / RIO_COUNTS_MAX);
}
