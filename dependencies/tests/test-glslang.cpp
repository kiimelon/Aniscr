#include <cstdio>
#include <vector>
#include <string>

#include <glslang/Include/glslang_c_interface.h>
#include <glslang/Public/resource_limits_c.h>
#include <spirv-tools/libspirv.hpp>
#include <spirv_cross/spirv_msl.hpp>

int main()
{
    printf("===== GLSLANG API TEST =====\n");

    if (!glslang_initialize_process())
        return 1;

    const char *code = R"(
        #version 450
        void main()
        {
            gl_Position = vec4(0.0, 0.0, 0.0, 1.0);
        }
    )";

    glslang_input_t input{};

    input.language = GLSLANG_SOURCE_GLSL;
    input.stage = GLSLANG_STAGE_VERTEX;
    input.client = GLSLANG_CLIENT_VULKAN;
    input.client_version = GLSLANG_TARGET_VULKAN_1_2;
    input.target_language = GLSLANG_TARGET_SPV;
    input.target_language_version = GLSLANG_TARGET_SPV_1_5;
    input.code = code;
    input.default_version = 450;
    input.default_profile = GLSLANG_NO_PROFILE;
    input.messages = GLSLANG_MSG_DEFAULT_BIT;
    input.resource = glslang_default_resource();

    glslang_shader_t *shader =
        glslang_shader_create(&input);

    if (!shader)
        return 1;

    if (!glslang_shader_preprocess(shader, &input)) {
        printf("%s\n", glslang_shader_get_info_log(shader));
        return 1;
    }

    printf("GLSL preprocessing: PASS\n");

    input.code = glslang_shader_get_preprocessed_code(shader);

    if (!glslang_shader_parse(shader, &input)) {
        printf("%s\n", glslang_shader_get_info_log(shader));
        return 1;
    }

    printf("GLSL parsing: PASS\n");

    glslang_program_t *program = glslang_program_create();

    glslang_program_add_shader(program, shader);

    if (!glslang_program_link(
            program,
            GLSLANG_MSG_SPV_RULES_BIT |
            GLSLANG_MSG_VULKAN_RULES_BIT)) {
        printf("%s\n", glslang_program_get_info_log(program));
        return 1;
    }

    printf("GLSL program linking: PASS\n");

    glslang_program_SPIRV_generate(
        program, GLSLANG_STAGE_VERTEX);

    size_t count = glslang_program_SPIRV_get_size(program);

    if (!count)
        return 1;

    std::vector<uint32_t> binary(count);

    glslang_program_SPIRV_get(program, binary.data());

    printf("SPIR-V generation: PASS (%zu words)\n", count);

    spvtools::SpirvTools tools(SPV_ENV_VULKAN_1_2);

    if (!tools.Validate(binary)) {
        printf("SPIR-V validation: FAIL\n");
        return 1;
    }

    printf("SPIR-V validation: PASS\n");

    spirv_cross::CompilerMSL compiler(binary);

    std::string msl = compiler.compile();

    bool ok = !msl.empty();

    printf("MSL conversion: %s\n", ok ? "PASS" : "FAIL");

    printf("\n===== GENERATED MSL =====\n%s\n", msl.c_str());

    glslang_program_delete(program);
    glslang_shader_delete(shader);
    glslang_finalize_process();

    printf("===== RESULT: %s =====\n", ok ? "PASS" : "FAIL");

    return ok ? 0 : 1;
}
