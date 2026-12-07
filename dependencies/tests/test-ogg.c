#include <stdio.h>
#include <string.h>
#include <ogg/ogg.h>

int main(void)
{
    printf("===== libogg API Test =====\n");

    unsigned char payload[] = {
        0x41, 0x6e, 0x69, 0x73, 0x63, 0x72
    };

    ogg_stream_state encoder;
    ogg_stream_state decoder;
    ogg_sync_state sync;

    if (ogg_stream_init(&encoder, 12345) != 0)
        return 1;

    if (ogg_stream_init(&decoder, 12345) != 0)
        return 1;

    if (ogg_sync_init(&sync) != 0)
        return 1;

    printf("Stream initialization: PASS\n");

    ogg_packet input = {0};

    input.packet = payload;
    input.bytes = sizeof(payload);
    input.b_o_s = 1;
    input.e_o_s = 1;
    input.granulepos = 0;
    input.packetno = 0;

    if (ogg_stream_packetin(&encoder, &input) != 0)
        return 1;

    printf("Packet submission: PASS\n");

    ogg_page page;

    if (ogg_stream_flush(&encoder, &page) != 1)
        return 1;

    printf("Ogg page generation: PASS\n");

    if (!ogg_page_bos(&page) ||
        !ogg_page_eos(&page) ||
        ogg_page_serialno(&page) != 12345)
        return 1;

    printf("Page metadata: PASS\n");

    long length = page.header_len + page.body_len;

    char *buffer = ogg_sync_buffer(&sync, length);

    if (!buffer)
        return 1;

    memcpy(buffer, page.header,
           (size_t)page.header_len);

    memcpy(buffer + page.header_len,
           page.body,
           (size_t)page.body_len);

    if (ogg_sync_wrote(&sync, length) != 0)
        return 1;

    ogg_page recovered;

    if (ogg_sync_pageout(&sync, &recovered) != 1)
        return 1;

    printf("Ogg page parsing: PASS\n");

    if (ogg_stream_pagein(&decoder, &recovered) != 0)
        return 1;

    ogg_packet output;

    if (ogg_stream_packetout(&decoder, &output) != 1)
        return 1;

    if (output.bytes != (long)sizeof(payload) ||
        memcmp(output.packet, payload,
               sizeof(payload)) != 0)
        return 1;

    printf("Packet round-trip: PASS\n");
    printf("Recovered bytes: %ld\n", output.bytes);

    ogg_stream_clear(&encoder);
    ogg_stream_clear(&decoder);
    ogg_sync_clear(&sync);

    printf("Resource cleanup: PASS\n");
    printf("===== RESULT: PASS =====\n");

    return 0;
}
