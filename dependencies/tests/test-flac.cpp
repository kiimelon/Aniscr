#include <FLAC++/encoder.h>
#include <FLAC++/decoder.h>
#include <cstdio>

class TestDecoder final : public FLAC::Decoder::File
{
protected:

    FLAC__StreamDecoderWriteStatus write_callback(
        const FLAC__Frame *frame,
        const FLAC__int32 *const buffer[]
    ) override
    {
        if (!frame || !buffer)
            return FLAC__STREAM_DECODER_WRITE_STATUS_ABORT;

        return FLAC__STREAM_DECODER_WRITE_STATUS_CONTINUE;
    }

    void error_callback(
        FLAC__StreamDecoderErrorStatus status
    ) override
    {
        std::fprintf(
            stderr,
            "FLAC++ decoder error: %d\n",
            static_cast<int>(status)
        );

        failed = true;
    }

public:

    bool failed = false;
};

int main()
{
    FLAC::Encoder::File encoder;
    TestDecoder decoder;

    if (!encoder.is_valid())
        return 1;

    std::puts("FLAC++ encoder creation: PASS");

    if (!decoder.is_valid())
        return 2;

    std::puts("FLAC++ decoder creation: PASS");

    if (!encoder.set_channels(2))
        return 3;

    if (!encoder.set_sample_rate(48000))
        return 4;

    if (!encoder.set_bits_per_sample(16))
        return 5;

    if (!encoder.set_compression_level(5))
        return 6;

    if (decoder.failed)
        return 7;

    std::puts("FLAC++ encoder configuration: PASS");
    std::puts("FLAC++ API: PASS");

    return 0;
}
