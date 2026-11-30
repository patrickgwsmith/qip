/* Runs the translated qip-component-to-c-floats fixture with uniforms set.
 *
 * Usage: floats <scale> <bias> <shift> < input > output
 *
 * Also checks the uniform setter wrappers: the applied value they report,
 * argument checks, and the stale-instance check after workspace turnover. */
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define QIP_WASM_GENERIC_API
#define QIP_WASM_IMPLEMENTATION
#include QIP_WASM_GENERATED_HEADER

#if QIP_WASM_UNIFORM_COUNT != 3
#error "expected three uniform setters"
#endif

int main(int argc, char **argv) {
    static uint8_t input[256];
    qip_wasm_instance instance;
    qip_render_workspace workspace;
    uint8_t *memory;
    uint32_t output_offset = 0;
    uint32_t output_size = 0;
    size_t input_size;
    float scale, applied_scale = -1.0f;
    int64_t bias, applied_bias = -1;
    uint32_t shift;

    if (argc != 4) return 2;
    scale = strtof(argv[1], NULL);
    bias = strtoll(argv[2], NULL, 10);
    shift = (uint32_t)strtoul(argv[3], NULL, 10);
    memory = calloc(1, qip_render_workspace_allocation_size((size_t)QIP_WASM_MEMORY_SIZE));
    if (!memory) return 3;
    workspace = (qip_render_workspace){memory, (size_t)QIP_WASM_MEMORY_SIZE};
    input_size = fread(input, 1, sizeof(input), stdin);
    if (ferror(stdin) || !feof(stdin)) return 4;

    memcpy(workspace.memory + QIP_WASM_INPUT_OFFSET, input, input_size);
    if (qip_wasm_init(&instance, &workspace, (uint32_t)input_size) != QIP_WASM_OK) return 5;
    if (qip_wasm_uniform_set_scale(NULL, scale, NULL) != QIP_WASM_INVALID_ARGUMENT) return 6;

    /* The setter clamps to [0, 8] and the wrapper reports the clamped value. */
    if (qip_wasm_uniform_set_scale(&instance, 100.0f, &applied_scale) != QIP_WASM_OK ||
        applied_scale != 8.0f) return 7;
    if (qip_wasm_uniform_set_scale(&instance, scale, &applied_scale) != QIP_WASM_OK) return 8;
    if (qip_wasm_uniform_set_bias(&instance, (uint64_t)bias, (uint64_t *)&applied_bias) != QIP_WASM_OK ||
        applied_bias != bias) return 9;
    /* A NULL applied pointer is allowed. */
    if (qip_wasm_uniform_set_bias(&instance, (uint64_t)bias, NULL) != QIP_WASM_OK) return 10;
    /* A setter that returns nothing has no applied argument. */
    if (qip_wasm_uniform_set_shift(&instance, shift) != QIP_WASM_OK) return 14;

    if (qip_wasm_render(&instance, (uint32_t)input_size, &output_offset, &output_size) != QIP_WASM_OK)
        return 11;
    if (fwrite(workspace.memory + output_offset, 1, output_size, stdout) != output_size) return 12;

    qip_render_workspace_clear(&workspace);
    if (qip_wasm_uniform_set_scale(&instance, scale, NULL) != QIP_WASM_STALE_INSTANCE) return 13;
    free(memory);
    return 0;
}
