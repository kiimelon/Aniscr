#include "hwy/highway.h"
#include <cstdio>
#include <vector>

int main()
{
    namespace hn=hwy::HWY_NAMESPACE;

    const hn::ScalableTag<float> d;
    const size_t n=hn::Lanes(d);

    std::vector<float> a(n,2.0f);
    std::vector<float> b(n,3.0f);
    std::vector<float> out(n,0.0f);

    auto x=hn::LoadU(d,a.data());
    auto y=hn::LoadU(d,b.data());

    hn::StoreU(hn::Add(x,y),d,out.data());

    for(float v:out)
        if(v!=5.0f) return 1;

    if(!hwy::SupportedTargets()) return 2;

    std::printf("SIMD lanes: %zu\n",n);
    std::puts("Highway vector addition: PASS");

    return 0;
}
