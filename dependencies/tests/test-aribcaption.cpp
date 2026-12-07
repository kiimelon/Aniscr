#include <aribcaption/aribcaption.hpp>
#include <cstdio>

int main()
{
    aribcaption::Context context;

    aribcaption::Decoder decoder(context);

    if(!decoder.Initialize(
        aribcaption::EncodingScheme::kARIB_STD_B24_JIS,
        aribcaption::CaptionType::kCaption,
        aribcaption::Profile::kProfileA,
        aribcaption::LanguageId::kFirst
    )) return 1;

    aribcaption::Renderer renderer(context);

    if(!renderer.Initialize(
        aribcaption::CaptionType::kCaption
    )) return 2;

    renderer.SetFrameSize(1920,1080);

    std::puts("ARIB decoder initialization: PASS");
    std::puts("ARIB renderer initialization: PASS");
    std::puts("ARIB caption API lifecycle: PASS");

    return 0;
}
