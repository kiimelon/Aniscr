#include <cstdio>
#include <vector>
#include <spirv-tools/libspirv.hpp>
#include <spirv_cross_c.h>

int main()
{
    const char *shader = R"(
        OpCapability Shader
        OpMemoryModel Logical GLSL450
        OpEntryPoint Vertex %main "main" %position
        OpDecorate %position BuiltIn Position
        %void = OpTypeVoid
        %float = OpTypeFloat 32
        %vec4 = OpTypeVector %float 4
        %ptr = OpTypePointer Output %vec4
        %position = OpVariable %ptr Output
        %zero = OpConstant %float 0
        %one = OpConstant %float 1
        %value = OpConstantComposite %vec4 %zero %zero %zero %one
        %fn = OpTypeFunction %void
        %main = OpFunction %void None %fn
        %entry = OpLabel
        OpStore %position %value
        OpReturn
        OpFunctionEnd
    )";

    spvtools::SpirvTools tools(SPV_ENV_UNIVERSAL_1_3);
    std::vector<uint32_t> binary;

    if (!tools.Assemble(shader, &binary) ||
        !tools.Validate(binary)) {
        printf("SPIR-V generation: FAIL\n");
        return 1;
    }

    printf("SPIR-V generation: PASS\n");

    struct Backend {
        const char *name;
        spvc_backend type;
    };

    const Backend backends[] = {
        {"GLSL", SPVC_BACKEND_GLSL},
        {"HLSL", SPVC_BACKEND_HLSL},
        {"MSL",  SPVC_BACKEND_MSL},
        {"CPP",  SPVC_BACKEND_CPP},
        {"JSON Reflection", SPVC_BACKEND_JSON}
    };

    bool all_ok = true;

    for (const auto &backend : backends) {
        spvc_context context = nullptr;
        spvc_parsed_ir ir = nullptr;
        spvc_compiler compiler = nullptr;
        const char *source = nullptr;

        if (spvc_context_create(&context) != SPVC_SUCCESS)
            return 1;

        bool ok =
            spvc_context_parse_spirv(
                context, binary.data(),
                binary.size(), &ir) == SPVC_SUCCESS &&

            spvc_context_create_compiler(
                context, backend.type, ir,
                SPVC_CAPTURE_MODE_TAKE_OWNERSHIP,
                &compiler) == SPVC_SUCCESS &&

            spvc_compiler_compile(
                compiler, &source) == SPVC_SUCCESS &&
            source && *source;

        printf("%s: %s\n",
               backend.name, ok ? "PASS" : "FAIL");

        if (!ok) {
            const char *error =
                spvc_context_get_last_error_string(context);

            if (error)
                printf("Error: %s\n", error);
        }

        if (ok && backend.type == SPVC_BACKEND_MSL)
            printf("\n===== GENERATED MSL =====\n%s\n", source);

        all_ok = all_ok && ok;

        spvc_context_destroy(context);
    }

    printf("===== RESULT: %s =====\n",
           all_ok ? "PASS" : "FAIL");

    return all_ok ? 0 : 1;
}
