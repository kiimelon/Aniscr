#include <stdio.h>
#include <stdint.h>

#include <libavutil/avutil.h>
#include <libavutil/cpu.h>
#include <libavcodec/avcodec.h>
#include <libavformat/avformat.h>
#include <libavfilter/avfilter.h>
#include <libswscale/swscale.h>
#include <libswresample/swresample.h>

static int verify(const char *name, unsigned version)
{
    printf("%-16s %u.%u.%u\n",
           name,
           version >> 16,
           (version >> 8) & 0xff,
           version & 0xff);

    return version != 0;
}

int main(void)
{
    int ok = 1;

    printf("===== FFmpeg Static Library Test =====\n");
    printf("FFmpeg: %s\n\n", av_version_info());

    ok &= verify("libavutil", avutil_version());
    ok &= verify("libavcodec", avcodec_version());
    ok &= verify("libavformat", avformat_version());
    ok &= verify("libavfilter", avfilter_version());
    ok &= verify("libswscale", swscale_version());
    ok &= verify("libswresample", swresample_version());

    printf("\n===== Runtime CPU Detection =====\n");
    printf("CPU flags: 0x%x\n", av_get_cpu_flags());
    printf("CPU count: %d\n", av_cpu_count());

    printf("\n===== API Tests =====\n");

    const AVCodec *codec =
        avcodec_find_decoder(AV_CODEC_ID_H264);
    printf("H264 decoder: %s\n", codec ? "PASS" : "FAIL");
    ok &= codec != NULL;

    const AVInputFormat *format =
        av_find_input_format("mov");
    printf("MOV demuxer: %s\n", format ? "PASS" : "FAIL");
    ok &= format != NULL;

    AVFilterGraph *graph = avfilter_graph_alloc();
    printf("Filter graph: %s\n", graph ? "PASS" : "FAIL");
    ok &= graph != NULL;
    avfilter_graph_free(&graph);

    struct SwsContext *sws = sws_alloc_context();
    printf("Scale context: %s\n", sws ? "PASS" : "FAIL");
    ok &= sws != NULL;
    sws_freeContext(sws);

    SwrContext *swr = swr_alloc();
    printf("Resample context: %s\n", swr ? "PASS" : "FAIL");
    ok &= swr != NULL;
    swr_free(&swr);

    printf("\n===== RESULT: %s =====\n",
           ok ? "PASS" : "FAIL");

    return ok ? 0 : 1;
}
