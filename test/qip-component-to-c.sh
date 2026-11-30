#!/bin/sh
set -eu

qip_bin=${QIP_BIN:-./qip}
cc_bin=${CC:-cc}
translator=application/wasm/qip-component-to-c.wasm
tmp_dir=$(mktemp -d "${TMPDIR:-/tmp}/qip-component-to-c.XXXXXX")
trap 'rm -rf "$tmp_dir"' EXIT HUP INT TERM

translate_and_compile() {
    module=$1
    stem=$2
    header="$tmp_dir/$stem.h"
    executable="$tmp_dir/$stem"

    "$qip_bin" run -i "$module" -o "$header" "$translator"
    "$cc_bin" -std=c11 -O2 -Wall -Wextra -Werror \
        "-DQIP_WASM_GENERATED_HEADER=\"$header\"" \
        test/qip-component-to-c-runner.c -lm -o "$executable"
}

compare_output() {
    module=$1
    stem=$2
    input=$3

    "$qip_bin" run -i "$input" -o "$tmp_dir/$stem.qip" "$module"
    "$tmp_dir/$stem" < "$input" > "$tmp_dir/$stem.native"
    cmp "$tmp_dir/$stem.qip" "$tmp_dir/$stem.native"
}

printf '%s' '<a&"' > "$tmp_dir/html.txt"
printf '%s' '{"name":"QIP","values":[1,true,null]}' > "$tmp_dir/data.json"
printf '# Heading\n\nHello *world*.\n' > "$tmp_dir/commonmark.md"

translate_and_compile text/hello.wasm hello
translate_and_compile text/html/html-escape.wasm html-escape
translate_and_compile application/json/json-prettify.wasm json-prettify
translate_and_compile image/png/png-to-bmp-b8g8r8a8-srgb.wasm png-to-bmp
translate_and_compile image/bmp/bmp-to-png.wasm bmp-to-png
translate_and_compile image/svg+xml/svg-rasterize-to-bmp-b8g8r8a8-srgb.wasm svg-rasterize
translate_and_compile application/x-tar/tar-to-zip.wasm tar-to-zip
translate_and_compile application/wasm/wasm-counts.wasm wasm-counts
translate_and_compile text/markdown/commonmark.0.31.2.wasm commonmark

compare_output text/hello.wasm hello "$tmp_dir/html.txt"
compare_output text/html/html-escape.wasm html-escape "$tmp_dir/html.txt"
compare_output application/json/json-prettify.wasm json-prettify "$tmp_dir/data.json"
compare_output image/png/png-to-bmp-b8g8r8a8-srgb.wasm png-to-bmp site-static/_og/index.png
compare_output image/svg+xml/svg-rasterize-to-bmp-b8g8r8a8-srgb.wasm svg-rasterize qip-logo.svg

"$qip_bin" run -i site-static/_og/index.png -o "$tmp_dir/image.bmp" \
    image/png/png-to-bmp-b8g8r8a8-srgb.wasm
compare_output image/bmp/bmp-to-png.wasm bmp-to-png "$tmp_dir/image.bmp"

tar -cf "$tmp_dir/input.tar" docs/formats.md
compare_output application/x-tar/tar-to-zip.wasm tar-to-zip "$tmp_dir/input.tar"
compare_output application/wasm/wasm-counts.wasm wasm-counts text/hello.wasm
compare_output text/markdown/commonmark.0.31.2.wasm commonmark "$tmp_dir/commonmark.md"

a_prefix=$(sed -n 's/^typedef struct \(qip_wasm_[0-9a-f]*\)_instance.*/\1/p' "$tmp_dir/hello.h")
b_prefix=$(sed -n 's/^typedef struct \(qip_wasm_[0-9a-f]*\)_instance.*/\1/p' "$tmp_dir/html-escape.h")
"$cc_bin" -std=c11 -O2 -Wall -Wextra -Werror \
    "-DQIP_WASM_GENERATED_HEADER_A=\"$tmp_dir/hello.h\"" \
    "-DQIP_WASM_GENERATED_HEADER_B=\"$tmp_dir/html-escape.h\"" \
    "-DQIP_A_INSTANCE=${a_prefix}_instance" \
    "-DQIP_A_INIT=${a_prefix}_init" \
    "-DQIP_A_RENDER=${a_prefix}_render" \
    "-DQIP_A_MEMORY_SIZE=${a_prefix}_MEMORY_SIZE" \
    "-DQIP_A_INPUT_OFFSET=${a_prefix}_INPUT_OFFSET" \
    "-DQIP_A_INPUT_CAPACITY=${a_prefix}_INPUT_CAPACITY" \
    "-DQIP_A_STALE_INSTANCE=${a_prefix}_STALE_INSTANCE" \
    "-DQIP_B_INSTANCE=${b_prefix}_instance" \
    "-DQIP_B_INIT=${b_prefix}_init" \
    "-DQIP_B_RENDER=${b_prefix}_render" \
    "-DQIP_B_MEMORY_SIZE=${b_prefix}_MEMORY_SIZE" \
    "-DQIP_B_INPUT_OFFSET=${b_prefix}_INPUT_OFFSET" \
    "-DQIP_B_INPUT_CAPACITY=${b_prefix}_INPUT_CAPACITY" \
    test/qip-component-to-c-bundle.c -lm -o "$tmp_dir/bundle"
"$tmp_dir/bundle"

"$qip_bin" run -i test/fixtures/qip-component-to-c-traps.wasm \
    -o "$tmp_dir/traps.h" "$translator"
for dirty_tracking in 0 1; do
    "$cc_bin" -std=c11 -O2 -Wall -Wextra -Werror \
        "-DQIP_WASM_DIRTY_TRACKING=$dirty_tracking" \
        "-DQIP_WASM_GENERATED_HEADER=\"$tmp_dir/traps.h\"" \
        test/qip-component-to-c-traps.c -lm -o "$tmp_dir/traps-$dirty_tracking"
    "$tmp_dir/traps-$dirty_tracking"
done

# Float nearest/min/max and uniform setter wrappers, compared with qip run.
"$qip_bin" run -i test/fixtures/qip-component-to-c-floats.wasm \
    -o "$tmp_dir/floats.h" "$translator"
"$cc_bin" -std=c11 -O2 -Wall -Wextra -Werror \
    "-DQIP_WASM_GENERATED_HEADER=\"$tmp_dir/floats.h\"" \
    test/qip-component-to-c-floats.c -lm -o "$tmp_dir/floats"
# 0.5 1.5 2.5 -0.5 -2.5 0 -0 3.7 -3.2 nan inf -inf 1e30 0.49999997 4.5 -1.25
printf '\000\000\000\077\000\000\300\077\000\000\040\100\000\000\000\277\000\000\040\300\000\000\000\000\000\000\000\200\315\314\154\100\315\314\114\300\000\000\300\177\000\000\200\177\000\000\200\377\312\362\111\161\377\377\377\076\000\000\220\100\000\000\240\277' \
    > "$tmp_dir/floats.bin"
for uniforms in "1 0 0" "2.5 -3 4" "0.5 7 0"; do
    set -- $uniforms
    "$qip_bin" run -i "$tmp_dir/floats.bin" -o "$tmp_dir/floats.qip" \
        test/fixtures/qip-component-to-c-floats.wasm \
        -u "scale=$1" -u "bias=$2" -u "shift=$3"
    "$tmp_dir/floats" "$1" "$2" "$3" < "$tmp_dir/floats.bin" > "$tmp_dir/floats.native"
    cmp "$tmp_dir/floats.qip" "$tmp_dir/floats.native"
done

echo "qip-component-to-c native parity tests passed"
