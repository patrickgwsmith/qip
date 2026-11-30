#!/bin/sh
set -eu

# Translate the qip-component-to-zig fixtures with the Odin backend, compile
# each generated package with a native runner, and check the results.

qip_bin=${QIP_BIN:-./qip}
odin_bin=${ODIN_BIN:-odin}
translator=application/wasm/qip-component-to-odin.wasm
tmp_dir=$(mktemp -d "${TMPDIR:-/tmp}/qip-component-to-odin.XXXXXX")
trap 'rm -rf "$tmp_dir"' EXIT HUP INT TERM

# translate <wasm> <package directory name>
translate() {
    mkdir -p "$tmp_dir/$2"
    "$qip_bin" run -i "$1" -o "$tmp_dir/$2/component.odin" "$translator"
}

# run_case <name> <runner> <generated root> [extra odin flags...]
run_case() {
    name=$1
    runner=$2
    root=$3
    shift 3
    "$odin_bin" build "$runner" -file -o:speed \
        -collection:generated="$root" \
        -out:"$tmp_dir/$name.bin" "$@"
    "$tmp_dir/$name.bin"
}

translate text/hello.wasm hello/component
run_case hello test/qip-component-to-odin-runner.odin "$tmp_dir/hello"

translate text/hello.wasm bundle/first
translate text/trim.wasm bundle/second
run_case bundle test/qip-component-to-odin-bundle.odin "$tmp_dir/bundle"

translate test/fixtures/qip-component-to-zig-traps.wasm traps/component
run_case traps test/qip-component-to-odin-traps.odin "$tmp_dir/traps"

translate test/fixtures/qip-component-to-zig-float-traps.wasm float-traps/component
run_case float-traps test/qip-component-to-odin-traps.odin "$tmp_dir/float-traps" \
    -define:EXPECTED_TRAP=invalid_conversion

translate test/fixtures/qip-component-to-zig-direct.wasm direct/component
run_case direct test/qip-component-to-odin-direct.odin "$tmp_dir/direct"

translate test/fixtures/qip-component-to-zig-floats.wasm floats/component
run_case floats test/qip-component-to-odin-floats.odin "$tmp_dir/floats"

translate test/fixtures/qip-component-to-zig-indirect.wasm indirect/component
run_case indirect test/qip-component-to-odin-indirect.odin "$tmp_dir/indirect"

# Differential check on a large real component: the native CommonMark build
# must produce the same bytes as `qip run` for every repository doc.
translate text/markdown/commonmark.0.31.2.wasm commonmark/component
"$odin_bin" build test/qip-component-to-odin-differential.odin -file -o:speed \
    -collection:generated="$tmp_dir/commonmark" -out:"$tmp_dir/commonmark.bin"
for doc in docs/*.md; do
    "$qip_bin" run -i "$doc" -o "$tmp_dir/expected.html" text/markdown/commonmark.0.31.2.wasm
    "$tmp_dir/commonmark.bin" < "$doc" > "$tmp_dir/actual.html"
    if ! cmp -s "$tmp_dir/expected.html" "$tmp_dir/actual.html"; then
        echo "CommonMark output differs for $doc" >&2
        exit 1
    fi
done

echo "qip-component-to-odin native parity tests passed"
