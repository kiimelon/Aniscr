#include <cstdio>
#include <vector>
#include <spirv-tools/libspirv.hpp>
#include <spirv-tools/optimizer.hpp>
#include <spirv-tools/linker.hpp>

int main()
{
    const char* shader = R"(
        OpCapability Shader
        OpMemoryModel Logical GLSL450
        OpEntryPoint GLCompute %main "main"
        OpExecutionMode %main LocalSize 1 1 1
        %void = OpTypeVoid
        %fn = OpTypeFunction %void
        %main = OpFunction %void None %fn
        %entry = OpLabel
        OpReturn
        OpFunctionEnd
    )";

    spvtools::SpirvTools tools(SPV_ENV_UNIVERSAL_1_3);

    std::vector<uint32_t> binary;
    std::vector<uint32_t> optimized;
    std::vector<uint32_t> linked;

    bool assembled = tools.Assemble(shader, &binary);
    bool validated = assembled && tools.Validate(binary);

    printf("Assembly: %s\n", assembled ? "PASS" : "FAIL");
    printf("Validation: %s\n", validated ? "PASS" : "FAIL");

    if (!validated)
        return 1;

    spvtools::Optimizer optimizer(SPV_ENV_UNIVERSAL_1_3);

    optimizer.RegisterPass(
        spvtools::CreateCompactIdsPass());

    bool opt_ok = optimizer.Run(
        binary.data(), binary.size(), &optimized);

    opt_ok = opt_ok && tools.Validate(optimized);

    printf("Optimizer: %s\n", opt_ok ? "PASS" : "FAIL");

    spvtools::Context context(SPV_ENV_UNIVERSAL_1_3);

    std::vector<std::vector<uint32_t>> modules = {binary};

    bool link_ok =
        spvtools::Link(context, modules, &linked)
            == SPV_SUCCESS;

    link_ok = link_ok && tools.Validate(linked);

    printf("Linker: %s\n", link_ok ? "PASS" : "FAIL");

    bool ok = validated && opt_ok && link_ok;

    printf("===== RESULT: %s =====\n",
           ok ? "PASS" : "FAIL");

    return ok ? 0 : 1;
}
