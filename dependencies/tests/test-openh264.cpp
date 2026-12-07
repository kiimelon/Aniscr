#include <cstdint>
#include <cstdio>
#include <cstring>
#include <vector>
#include <wels/codec_api.h>

static int run_test(
    ISVCEncoder *encoder,
    ISVCDecoder *decoder)
{
    constexpr int WIDTH = 64;
    constexpr int HEIGHT = 64;

    SEncParamBase config = {};

    config.iUsageType = CAMERA_VIDEO_REAL_TIME;
    config.iPicWidth = WIDTH;
    config.iPicHeight = HEIGHT;
    config.iTargetBitrate = 100000;
    config.iRCMode = RC_BITRATE_MODE;
    config.fMaxFrameRate = 30.0f;

    if (encoder->Initialize(&config) != 0) {
        std::fprintf(stderr,
                     "Encoder initialization: FAIL\n");
        return 1;
    }

    std::printf("Encoder initialization: PASS\n");

    SDecodingParam dec_config = {};

    dec_config.sVideoProperty.eVideoBsType =
        VIDEO_BITSTREAM_AVC;

    if (decoder->Initialize(&dec_config) != 0) {
        std::fprintf(stderr,
                     "Decoder initialization: FAIL\n");
        return 1;
    }

    std::printf("Decoder initialization: PASS\n");

    int format = videoFormatI420;

    if (encoder->SetOption(
            ENCODER_OPTION_DATAFORMAT,
            &format) != 0)
        return 1;

    uint8_t y[WIDTH * HEIGHT];
    uint8_t u[WIDTH * HEIGHT / 4];
    uint8_t v[WIDTH * HEIGHT / 4];

    std::memset(y, 96, sizeof(y));
    std::memset(u, 128, sizeof(u));
    std::memset(v, 128, sizeof(v));

    SSourcePicture picture = {};

    picture.iColorFormat = videoFormatI420;
    picture.iPicWidth = WIDTH;
    picture.iPicHeight = HEIGHT;

    picture.iStride[0] = WIDTH;
    picture.iStride[1] = WIDTH / 2;
    picture.iStride[2] = WIDTH / 2;

    picture.pData[0] = y;
    picture.pData[1] = u;
    picture.pData[2] = v;
    picture.uiTimeStamp = 0;

    SFrameBSInfo bitstream = {};

    if (encoder->EncodeFrame(
            &picture, &bitstream) != 0) {
        std::fprintf(stderr,
                     "H.264 encoding: FAIL\n");
        return 1;
    }

    std::vector<unsigned char> encoded;

    for (int i = 0;
         i < bitstream.iLayerNum; i++) {

        const SLayerBSInfo &layer =
            bitstream.sLayerInfo[i];

        int bytes = 0;

        for (int n = 0; n < layer.iNalCount; n++)
            bytes += layer.pNalLengthInByte[n];

        if (bytes > 0) {
            encoded.insert(
                encoded.end(),
                layer.pBsBuf,
                layer.pBsBuf + bytes
            );
        }
    }

    if (encoded.empty())
        return 1;

    std::printf("Encoded bytes: %zu\n",
                encoded.size());

    std::printf("H.264 encoding: PASS\n");

    unsigned char *planes[3] = {};
    SBufferInfo info = {};

    DECODING_STATE status =
        decoder->DecodeFrameNoDelay(
            encoded.data(),
            static_cast<int>(encoded.size()),
            planes,
            &info
        );

    if (status != dsErrorFree) {
        std::fprintf(stderr,
                     "H.264 decoding: FAIL (%d)\n",
                     static_cast<int>(status));
        return 1;
    }

    if (info.iBufferStatus != 1 ||
        !planes[0] || !planes[1] || !planes[2]) {
        std::fprintf(stderr,
                     "Decoded frame unavailable\n");
        return 1;
    }

    int width = info.UsrData.sSystemBuffer.iWidth;
    int height = info.UsrData.sSystemBuffer.iHeight;

    if (width != WIDTH || height != HEIGHT)
        return 1;

    std::printf("Decoded dimensions: %dx%d PASS\n",
                width, height);

    std::printf("H.264 decoding: PASS\n");

    return 0;
}

int main()
{
    std::printf("===== OpenH264 API Test =====\n");

    OpenH264Version version =
        WelsGetCodecVersion();

    std::printf("Version: %u.%u.%u\n",
                version.uMajor,
                version.uMinor,
                version.uRevision);

    ISVCEncoder *encoder = nullptr;
    ISVCDecoder *decoder = nullptr;

    if (WelsCreateSVCEncoder(&encoder) != 0 ||
        !encoder)
        return 1;

    if (WelsCreateDecoder(&decoder) != 0 ||
        !decoder) {

        WelsDestroySVCEncoder(encoder);
        return 1;
    }

    int result = run_test(encoder, decoder);

    encoder->Uninitialize();
    decoder->Uninitialize();

    WelsDestroySVCEncoder(encoder);
    WelsDestroyDecoder(decoder);

    if (result != 0)
        return result;

    std::printf("Codec destruction: PASS\n");
    std::printf("===== RESULT: PASS =====\n");

    return 0;
}
