#include <string.h>
#include <unity.h>

#include "remote_io_proto.h"
#include "vectors.h"

/**
 * @brief Unity per-test setup (nothing to prepare).
 *
 * @return void
 */
void setUp(void) {
}

/**
 * @brief Unity per-test teardown (nothing to release).
 *
 * @return void
 */
void tearDown(void) {
}

/**
 * @brief Build a valid output frame in buf from fixed field values.
 *
 * @param[out] buf  uint8_t*: destination of RIO_OUT_FRAME_LEN bytes.
 * @return void
 */
static void make_out(uint8_t *buf) {
    rio_out_frame f = {.seq = 9, .do_bits = 0x3C, .ao = {1234, -5}};
    TEST_ASSERT_EQUAL(RIO_OK, rio_out_encode(&f, buf));
}

/**
 * @brief Recompute the CRC of an output frame after a field was corrupted on purpose.
 *
 * @param[in,out] buf  uint8_t*: output frame, CRC byte rewritten.
 * @return void
 */
static void reseal_out(uint8_t *buf) {
    buf[7] = rio_crc8(&buf[1], 6);
}

/**
 * @brief Feed a whole buffer to a parser and count the complete frames.
 *
 * @param[in,out] p      rio_parser*: parser.
 * @param[in]     data   const uint8_t*: bytes to feed.
 * @param[in]     len    size_t: number of bytes.
 * @param[out]    last   rio_out_frame*: last complete frame, if any.
 * @return int: number of complete frames returned.
 */
static int feed_all(rio_parser *p, const uint8_t *data, size_t len, rio_out_frame *last) {
    int frames = 0;
    for (size_t i = 0; i < len; i++) {
        if (rio_parser_feed(p, data[i], last) == RIO_OK) {
            frames++;
        }
    }
    return frames;
}

/**
 * @brief CRC-8/SMBUS matches the standard check value and trivial inputs.
 *
 * @return void
 */
void test_crc_known_values(void) {
    const uint8_t check[] = "123456789";
    TEST_ASSERT_EQUAL_HEX8(0xF4, rio_crc8(check, 9));
    TEST_ASSERT_EQUAL_HEX8(0x00, rio_crc8(NULL, 0));
    const uint8_t one[] = {0x01};
    TEST_ASSERT_EQUAL_HEX8(0x07, rio_crc8(one, 1));
    const uint8_t zeros[6] = {0};
    TEST_ASSERT_EQUAL_HEX8(0x00, rio_crc8(zeros, 6));
}

/**
 * @brief Status names are non-empty for every code and unknown values.
 *
 * @return void
 */
void test_status_names(void) {
    TEST_ASSERT_EQUAL_STRING("RIO_OK", rio_status_name(RIO_OK));
    TEST_ASSERT_EQUAL_STRING("RIO_ERR_CRC", rio_status_name(RIO_ERR_CRC));
    TEST_ASSERT_EQUAL_STRING("RIO_UNKNOWN", rio_status_name((rio_status)99));
}

/**
 * @brief Every shared output vector encodes to the same bytes and decodes to the same fields.
 *
 * @return void
 */
void test_shared_out_vectors(void) {
    for (size_t i = 0; i < OUT_VECTOR_COUNT; i++) {
        const out_vector *v = &OUT_VECTORS[i];
        rio_out_frame f;
        TEST_ASSERT_EQUAL_MESSAGE(RIO_OK, rio_out_decode(v->bytes, 8, &f), v->name);
        TEST_ASSERT_EQUAL_UINT8_MESSAGE(v->seq, f.seq, v->name);
        TEST_ASSERT_EQUAL_UINT8_MESSAGE(v->do_bits, f.do_bits, v->name);
        TEST_ASSERT_EQUAL_INT16_MESSAGE(v->ao0, f.ao[0], v->name);
        TEST_ASSERT_EQUAL_INT16_MESSAGE(v->ao1, f.ao[1], v->name);
        uint8_t enc[8];
        TEST_ASSERT_EQUAL(RIO_OK, rio_out_encode(&f, enc));
        TEST_ASSERT_EQUAL_UINT8_ARRAY_MESSAGE(v->bytes, enc, 8, v->name);
    }
}

/**
 * @brief Every shared input vector encodes to the same bytes and decodes to the same fields.
 *
 * @return void
 */
void test_shared_in_vectors(void) {
    for (size_t i = 0; i < IN_VECTOR_COUNT; i++) {
        const in_vector *v = &IN_VECTORS[i];
        rio_in_frame f;
        TEST_ASSERT_EQUAL_MESSAGE(RIO_OK, rio_in_decode(v->bytes, 9, &f), v->name);
        TEST_ASSERT_EQUAL_UINT8_MESSAGE(v->seq, f.seq, v->name);
        TEST_ASSERT_EQUAL_UINT8_MESSAGE(v->di_bits, f.di_bits, v->name);
        TEST_ASSERT_EQUAL_UINT16_MESSAGE(v->ai0, f.ai[0], v->name);
        TEST_ASSERT_EQUAL_UINT16_MESSAGE(v->ai1, f.ai[1], v->name);
        TEST_ASSERT_EQUAL_UINT8_MESSAGE(v->status, f.status, v->name);
        uint8_t enc[9];
        TEST_ASSERT_EQUAL(RIO_OK, rio_in_encode(&f, enc));
        TEST_ASSERT_EQUAL_UINT8_ARRAY_MESSAGE(v->bytes, enc, 9, v->name);
    }
}

/**
 * @brief A hand-checked output frame decodes to the documented field layout.
 *
 * @return void
 */
void test_out_decode_valid_layout(void) {
    uint8_t buf[8];
    make_out(buf);
    TEST_ASSERT_EQUAL_HEX8(0xA5, buf[0]);
    TEST_ASSERT_EQUAL_HEX8(0xD2, buf[3]); /* 1234 = 0x04D2 little-endian */
    TEST_ASSERT_EQUAL_HEX8(0x04, buf[4]);
    rio_out_frame f;
    TEST_ASSERT_EQUAL(RIO_OK, rio_out_decode(buf, 8, &f));
    TEST_ASSERT_EQUAL_UINT8(9, f.seq);
    TEST_ASSERT_EQUAL_HEX8(0x3C, f.do_bits);
    TEST_ASSERT_EQUAL_INT16(1234, f.ao[0]);
    TEST_ASSERT_EQUAL_INT16(-5, f.ao[1]);
}

/**
 * @brief Output decode rejects NULL, wrong length, bad sync and bad CRC, in that order.
 *
 * @return void
 */
void test_out_decode_errors(void) {
    uint8_t buf[8];
    rio_out_frame f;
    make_out(buf);
    TEST_ASSERT_EQUAL(RIO_ERR_ARG, rio_out_decode(NULL, 8, &f));
    TEST_ASSERT_EQUAL(RIO_ERR_ARG, rio_out_decode(buf, 8, NULL));
    TEST_ASSERT_EQUAL(RIO_ERR_LENGTH, rio_out_decode(buf, 7, &f));
    TEST_ASSERT_EQUAL(RIO_ERR_LENGTH, rio_out_decode(buf, 9, &f));
    TEST_ASSERT_EQUAL(RIO_ERR_LENGTH, rio_out_decode(buf, 0, &f));

    buf[0] = 0x5A; /* wrong sync, CRC still consistent */
    TEST_ASSERT_EQUAL(RIO_ERR_SYNC, rio_out_decode(buf, 8, &f));

    make_out(buf);
    buf[7] ^= 0x01;
    TEST_ASSERT_EQUAL(RIO_ERR_CRC, rio_out_decode(buf, 8, &f));
}

/**
 * @brief Corrupting any single payload byte without resealing is caught by the CRC; resealing
 *        makes the (now different) frame valid, so each check is reached on its own.
 *
 * @return void
 */
void test_out_decode_corrupted_field_resealed(void) {
    for (int i = 1; i <= 6; i++) {
        uint8_t buf[8];
        rio_out_frame f;
        make_out(buf);
        buf[i] ^= 0x10;
        TEST_ASSERT_EQUAL(RIO_ERR_CRC, rio_out_decode(buf, 8, &f));
        reseal_out(buf);
        TEST_ASSERT_EQUAL(RIO_OK, rio_out_decode(buf, 8, &f));
    }
    uint8_t buf[8];
    rio_out_frame f;
    make_out(buf);
    buf[0] = 0x00;
    reseal_out(buf);
    TEST_ASSERT_EQUAL(RIO_ERR_SYNC, rio_out_decode(buf, 8, &f));
}

/**
 * @brief Input decode error paths, including an analog value above 32767 with a valid CRC.
 *
 * @return void
 */
void test_in_decode_errors(void) {
    rio_in_frame f = {.seq = 1, .di_bits = 2, .ai = {3, 4}, .status = 0};
    uint8_t buf[9];
    rio_in_frame out;
    TEST_ASSERT_EQUAL(RIO_OK, rio_in_encode(&f, buf));
    TEST_ASSERT_EQUAL(RIO_ERR_ARG, rio_in_decode(NULL, 9, &out));
    TEST_ASSERT_EQUAL(RIO_ERR_LENGTH, rio_in_decode(buf, 8, &out));
    buf[0] = 0xA5;
    TEST_ASSERT_EQUAL(RIO_ERR_SYNC, rio_in_decode(buf, 9, &out));
    TEST_ASSERT_EQUAL(RIO_OK, rio_in_encode(&f, buf));
    buf[8] ^= 0xFF;
    TEST_ASSERT_EQUAL(RIO_ERR_CRC, rio_in_decode(buf, 9, &out));
    TEST_ASSERT_EQUAL(RIO_OK, rio_in_encode(&f, buf));
    buf[4] = 0x80; /* AI0 = 0x8003 > 32767 */
    buf[8] = rio_crc8(&buf[1], 7);
    TEST_ASSERT_EQUAL(RIO_ERR_FIELD, rio_in_decode(buf, 9, &out));
    f.ai[1] = 32768u;
    TEST_ASSERT_EQUAL(RIO_ERR_FIELD, rio_in_encode(&f, buf));
    TEST_ASSERT_EQUAL(RIO_ERR_ARG, rio_in_encode(NULL, buf));
    TEST_ASSERT_EQUAL(RIO_ERR_ARG, rio_out_encode(NULL, buf));
}

/**
 * @brief The parser returns the frame when delivered one byte at a time.
 *
 * @return void
 */
void test_parser_byte_by_byte(void) {
    uint8_t buf[8];
    rio_parser p;
    rio_out_frame f;
    make_out(buf);
    rio_parser_init(&p);
    for (size_t i = 0; i < 7; i++) {
        TEST_ASSERT_EQUAL(RIO_NEED_MORE, rio_parser_feed(&p, buf[i], &f));
    }
    TEST_ASSERT_EQUAL(RIO_OK, rio_parser_feed(&p, buf[7], &f));
    TEST_ASSERT_EQUAL_UINT8(9, f.seq);
    TEST_ASSERT_EQUAL_UINT32(0, p.crc_errors);
}

/**
 * @brief Every shared output vector is parsed from a stream with garbage in front.
 *
 * @return void
 */
void test_parser_shared_vectors_after_garbage(void) {
    const uint8_t garbage[] = {0x00, 0x11, 0xFF, 0x5A, 0x42};
    for (size_t i = 0; i < OUT_VECTOR_COUNT; i++) {
        rio_parser p;
        rio_out_frame f;
        rio_parser_init(&p);
        TEST_ASSERT_EQUAL_MESSAGE(0, feed_all(&p, garbage, sizeof garbage, &f),
                                  OUT_VECTORS[i].name);
        TEST_ASSERT_EQUAL_MESSAGE(1, feed_all(&p, OUT_VECTORS[i].bytes, 8, &f),
                                  OUT_VECTORS[i].name);
        TEST_ASSERT_EQUAL_UINT8(OUT_VECTORS[i].seq, f.seq);
        TEST_ASSERT_EQUAL_UINT32(0, p.crc_errors);
    }
}

/**
 * @brief A truncated frame (stray sync + partial bytes) before a good frame costs one CRC error
 *        and the good frame is still found by resync.
 *
 * @return void
 */
void test_parser_resync_inside_garbage(void) {
    uint8_t buf[8];
    make_out(buf);
    uint8_t stream[8 + 3 + 8];
    memcpy(stream, (const uint8_t[]){0xA5, 0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07}, 8);
    memcpy(stream + 8, "\xA5\x00\xA5", 3); /* more false syncs */
    memcpy(stream + 11, buf, 8);
    rio_parser p;
    rio_out_frame f = {0};
    rio_parser_init(&p);
    int n = feed_all(&p, stream, sizeof stream, &f);
    TEST_ASSERT_EQUAL(1, n);
    TEST_ASSERT_EQUAL_UINT8(9, f.seq);
    TEST_ASSERT_TRUE(p.crc_errors >= 1);
}

/**
 * @brief A real frame that starts right after a false sync byte (A5 A5 ...) is not lost.
 *
 * @return void
 */
void test_parser_false_sync_directly_before_frame(void) {
    uint8_t buf[8];
    uint8_t stream[9];
    make_out(buf);
    stream[0] = 0xA5;
    memcpy(stream + 1, buf, 8);
    rio_parser p;
    rio_out_frame f = {0};
    rio_parser_init(&p);
    TEST_ASSERT_EQUAL(1, feed_all(&p, stream, sizeof stream, &f));
    TEST_ASSERT_EQUAL_UINT8(9, f.seq);
}

/**
 * @brief Two back-to-back frames are both returned, and a CRC error is reported on a bad one.
 *
 * @return void
 */
void test_parser_back_to_back_and_crc_report(void) {
    uint8_t two[16];
    make_out(two);
    make_out(two + 8);
    rio_parser p;
    rio_out_frame f;
    rio_parser_init(&p);
    TEST_ASSERT_EQUAL(2, feed_all(&p, two, sizeof two, &f));

    two[3] ^= 0x01; /* corrupt the first frame, leave CRC stale */
    rio_status last = RIO_OK;
    int saw_crc = 0;
    int frames = 0;
    for (size_t i = 0; i < 16; i++) {
        last = rio_parser_feed(&p, two[i], &f);
        saw_crc += (last == RIO_ERR_CRC);
        frames += (last == RIO_OK);
    }
    TEST_ASSERT_EQUAL(1, saw_crc);
    TEST_ASSERT_EQUAL(1, frames);
    TEST_ASSERT_EQUAL_UINT32(1, p.crc_errors);
    TEST_ASSERT_EQUAL(RIO_ERR_ARG, rio_parser_feed(NULL, 0, &f));
    TEST_ASSERT_EQUAL(RIO_ERR_ARG, rio_parser_feed(&p, 0, NULL));
}

/**
 * @brief Long garbage (all sync bytes, all values) never overflows the buffer and never yields a
 *        spurious frame; a real frame afterwards is still recognised.
 *
 * @return void
 */
void test_parser_bounded_on_long_garbage(void) {
    rio_parser p;
    rio_out_frame f = {0};
    rio_parser_init(&p);
    for (int i = 0; i < 100000; i++) {
        /* all-A5 stream: CRC of A5 A5 A5 A5 A5 A5 is not A5 */
        TEST_ASSERT_NOT_EQUAL(RIO_OK, rio_parser_feed(&p, 0xA5, &f));
        TEST_ASSERT_TRUE(p.len < RIO_OUT_FRAME_LEN);
    }
    for (int i = 0; i < 100000; i++) {
        (void)rio_parser_feed(&p, (uint8_t)((i * 31) ^ (i >> 3)), &f);
        TEST_ASSERT_TRUE(p.len < RIO_OUT_FRAME_LEN);
    }
    uint8_t buf[8];
    make_out(buf);
    int n = feed_all(&p, buf, 8, &f);
    TEST_ASSERT_EQUAL(1, n);
}

/**
 * @brief Link: 500 ms without a valid request trips once; status latches until taken.
 *
 * @return void
 */
void test_link_watchdog_and_status(void) {
    rio_link l;
    rio_link_init(&l, 1000);
    TEST_ASSERT_FALSE(rio_link_poll(&l, 1499));
    TEST_ASSERT_TRUE(rio_link_poll(&l, 1500));
    TEST_ASSERT_TRUE(rio_link_poll(&l, 9000));
    rio_link_on_valid(&l, 9001);
    TEST_ASSERT_FALSE(rio_link_poll(&l, 9002));
    rio_link_on_crc_error(&l);
    TEST_ASSERT_EQUAL_HEX8(RIO_STATUS_WDT_TRIPPED | RIO_STATUS_CRC_ERROR, rio_link_take_status(&l));
    TEST_ASSERT_EQUAL_HEX8(0, rio_link_take_status(&l));
    /* keep-alive prevents a trip */
    for (uint32_t t = 9001; t < 20000; t += 20) {
        rio_link_on_valid(&l, t);
        TEST_ASSERT_FALSE(rio_link_poll(&l, t + 10));
    }
    TEST_ASSERT_EQUAL_HEX8(0, rio_link_take_status(&l));
}

/**
 * @brief Link watchdog works across the 32-bit millisecond wrap.
 *
 * @return void
 */
void test_link_wraparound(void) {
    rio_link l;
    rio_link_init(&l, 0xFFFFFF00u);
    TEST_ASSERT_FALSE(rio_link_poll(&l, 0x00000050u));
    TEST_ASSERT_TRUE(rio_link_poll(&l, 0x00000100u + 0xF4u));
    rio_link_init(NULL, 0);
    rio_link_on_valid(NULL, 0);
    rio_link_on_crc_error(NULL);
    TEST_ASSERT_TRUE(rio_link_poll(NULL, 0));
    TEST_ASSERT_EQUAL_HEX8(0, rio_link_take_status(NULL));
}

/**
 * @brief ADC and DAC scaling edges, midpoints, clamping and monotonicity.
 *
 * @return void
 */
void test_scaling(void) {
    TEST_ASSERT_EQUAL_UINT16(0, rio_adc12_to_counts(0));
    TEST_ASSERT_EQUAL_UINT16(32767, rio_adc12_to_counts(4095));
    TEST_ASSERT_EQUAL_UINT16(32767, rio_adc12_to_counts(5000));
    TEST_ASSERT_EQUAL_UINT16(32767, rio_adc12_to_counts(0xFFFF));
    TEST_ASSERT_EQUAL_UINT16(8, rio_adc12_to_counts(1));
    TEST_ASSERT_UINT16_WITHIN(5, 16384, rio_adc12_to_counts(2048));
    uint16_t prev = 0;
    for (uint16_t r = 0; r <= 4095; r++) {
        uint16_t c = rio_adc12_to_counts(r);
        TEST_ASSERT_TRUE(c >= prev);
        TEST_ASSERT_TRUE(c <= 32767);
        prev = c;
    }

    TEST_ASSERT_EQUAL_UINT8(0, rio_counts_to_dac8(0));
    TEST_ASSERT_EQUAL_UINT8(0, rio_counts_to_dac8(-1));
    TEST_ASSERT_EQUAL_UINT8(0, rio_counts_to_dac8(INT16_MIN));
    TEST_ASSERT_EQUAL_UINT8(255, rio_counts_to_dac8(32767));
    TEST_ASSERT_EQUAL_UINT8(128, rio_counts_to_dac8(16384));
    TEST_ASSERT_EQUAL_UINT8(1, rio_counts_to_dac8(129));
    uint8_t pd = 0;
    for (int32_t c = 0; c <= 32767; c++) {
        uint8_t d = rio_counts_to_dac8((int16_t)c);
        TEST_ASSERT_TRUE(d >= pd);
        pd = d;
    }
}

/**
 * @brief Unity entry point for the host test run.
 *
 * @return int: number of failed tests (0 on success).
 */
int main(void) {
    UNITY_BEGIN();
    RUN_TEST(test_crc_known_values);
    RUN_TEST(test_status_names);
    RUN_TEST(test_shared_out_vectors);
    RUN_TEST(test_shared_in_vectors);
    RUN_TEST(test_out_decode_valid_layout);
    RUN_TEST(test_out_decode_errors);
    RUN_TEST(test_out_decode_corrupted_field_resealed);
    RUN_TEST(test_in_decode_errors);
    RUN_TEST(test_parser_byte_by_byte);
    RUN_TEST(test_parser_shared_vectors_after_garbage);
    RUN_TEST(test_parser_resync_inside_garbage);
    RUN_TEST(test_parser_false_sync_directly_before_frame);
    RUN_TEST(test_parser_back_to_back_and_crc_report);
    RUN_TEST(test_parser_bounded_on_long_garbage);
    RUN_TEST(test_link_watchdog_and_status);
    RUN_TEST(test_link_wraparound);
    RUN_TEST(test_scaling);
    return UNITY_END();
}
