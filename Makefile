.PHONY: fuzz-zlib test-straight-line-oracles compliance components recipes components-wat-wasm components-wgsl-wasm components-c-wasm components-zig-wasm components-rust-wasm qipx-rust test-qipx-parity test test-go test-node test-deno test-comply test-wasm-core-1-spec test-wasm-core-2-spec test-svg-rasterizers test-wasm-bounded-output test-wasm-memory-resumable test-markdown-pathological test-warc-libs test-qip-component-to-c test-qip-component-to-zig test-qip-component-to-odin test-qip-component-to-swift test-qip-component-to-swift-complex test-qip-router-help site-static site-static-node render-yaml site-checks install score wasm-safety-report strict-profile-report benchmark-site-warc-recipes

default: qip compliance components recipes

include ./fixtures/sqlite3/sqlite.mk

WASM_STACK_SIZE ?= 65536
WASM_STACK_FLAG := -Wl,-z,stack-size=$(WASM_STACK_SIZE)
ZIG_WASM_FLAGS := -target wasm32-freestanding -O ReleaseSmall -fno-entry -rdynamic
ZIG_WASM_SIMD_FLAGS := -target wasm32-freestanding -O ReleaseFast -fstrip -fno-entry -rdynamic -mcpu=generic+simd128
GO_TOOL_PKGS := ./tools/bench-content-wazero-recipe
GO_TOOL_FILES := ./tools/zlib-go-compress.go
GO_FIX_PKGS := ./cmd/... ./internal/... $(GO_TOOL_PKGS)
GO_FMT_PKGS := . ./cmd/... ./internal/... $(GO_TOOL_PKGS)
GO_TEST_PKGS := . ./cmd/... ./internal/... $(GO_TOOL_PKGS)
QIP_BIN ?= ./qip
QIP_GO_DEPS := $(filter-out %_test.go,$(wildcard *.go)) $(wildcard cmd/*.go) $(wildcard internal/*.go) $(wildcard internal/*/*.go)

qip: go.mod go.sum $(QIP_GO_DEPS)
	go fix $(GO_FIX_PKGS)
	go fix $(GO_TOOL_FILES)
	go fmt $(GO_FMT_PKGS)
	go fmt $(GO_TOOL_FILES)
	go build -ldflags="-s -w" -trimpath

compliance/%.wasm: compliance/%.wat
	wat2wasm $< -o $@

compliance/unicode-17-lowercase.comply.wasm: compliance/unicode-17-lowercase.comply.zig compliance/unicode-17-lowercase-tables.zig compliance/unicode-17-lowercase-fixtures.zig
	$(ZIG_ENV) zig build-exe $< $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) -femit-bin=$@

compliance/unicode-17-uppercase.comply.wasm: compliance/unicode-17-uppercase.comply.zig compliance/unicode-17-uppercase-tables.zig compliance/unicode-17-uppercase-fixtures.zig
	$(ZIG_ENV) zig build-exe $< $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) -femit-bin=$@

compliance/unicode-17-normalize-nfc.comply.wasm: compliance/unicode-17-normalize-nfc.comply.zig
	$(ZIG_ENV) zig build-exe $< $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) -femit-bin=$@

compliance/currency-format-usd-en-us.comply.wasm: compliance/currency-format-usd-en-us.comply.zig
	$(ZIG_ENV) zig build-exe $< $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) -femit-bin=$@

compliance/currency-format-en-us.comply.wasm: compliance/currency-format-en-us.comply.zig compliance/currency-format-en-us-table.zig
	$(ZIG_ENV) zig build-exe $< $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) -femit-bin=$@

compliance/currency-format-en-in.comply.wasm: compliance/currency-format-en-in.comply.zig compliance/currency-format-en-in-table.zig
	$(ZIG_ENV) zig build-exe $< $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) -femit-bin=$@

compliance/currency-format-es-es.comply.wasm: compliance/currency-format-es-es.comply.zig compliance/currency-format-es-es-table.zig
	$(ZIG_ENV) zig build-exe $< $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) -femit-bin=$@

compliance/currency-format-de-de.comply.wasm: compliance/currency-format-de-de.comply.zig compliance/currency-format-de-de-table.zig
	$(ZIG_ENV) zig build-exe $< $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) -femit-bin=$@

compliance/currency-format-ar-eg.comply.wasm: compliance/currency-format-ar-eg.comply.zig compliance/currency-format-ar-eg-table.zig
	$(ZIG_ENV) zig build-exe $< $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) -femit-bin=$@

compliance/currency-format-fr-fr.comply.wasm: compliance/currency-format-fr-fr.comply.zig compliance/currency-format-fr-fr-table.zig
	$(ZIG_ENV) zig build-exe $< $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) -femit-bin=$@

compliance/currency-format-pt-br.comply.wasm: compliance/currency-format-pt-br.comply.zig compliance/currency-format-pt-br-table.zig
	$(ZIG_ENV) zig build-exe $< $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) -femit-bin=$@

compliance/currency-format-ja-jp.comply.wasm: compliance/currency-format-ja-jp.comply.zig compliance/currency-format-ja-jp-table.zig
	$(ZIG_ENV) zig build-exe $< $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) -femit-bin=$@

compliance/currency-format-zh-cn.comply.wasm: compliance/currency-format-zh-cn.comply.zig compliance/currency-format-zh-cn-table.zig
	$(ZIG_ENV) zig build-exe $< $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) -femit-bin=$@

text/i-regexp-to-wasm.wasm: text/lib/i-regexp-unicode-categories.zig

# Locale currency formatters share text/lib/currency-format.zig. binaryen -Os
# trims about 4% more than Zig's ReleaseSmall output alone.
CURRENCY_FORMAT_LOCALES := en-us en-in es-es de-de ar-eg fr-fr pt-br ja-jp zh-cn
CURRENCY_FORMAT_TARGETS := $(patsubst %,text/currency-format-%.wasm,$(CURRENCY_FORMAT_LOCALES))
$(CURRENCY_FORMAT_TARGETS): text/currency-format-%.wasm: text/currency-format-%.zig text/lib/currency-format.zig text/lib/currency-format-%-table.zig
	$(ZIG_ENV) zig build-exe $< $(ZIG_WASM_FLAGS) --stack 1024 --global-base=0 --max-memory=$(ZIG_WASM_MAX_MEMORY) -femit-bin=$@.raw.wasm
	$(EMSDK_WASM_OPT) -Os --strip-debug --strip-producers $@.raw.wasm -o $@
	rm -f $@.raw.wasm

text/currency-format-usd-en-us.wasm: text/currency-format-usd-en-us.zig
	$(ZIG_ENV) zig build-exe $< $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) -femit-bin=$@.raw.wasm
	$(EMSDK_WASM_OPT) -Os --strip-debug --strip-producers $@.raw.wasm -o $@
	rm -f $@.raw.wasm

image/svg+xml/svg-to-data-uri.wasm: ZIG_WASM_FLAGS += --stack 1024 --global-base=0
text/uri-list/data-uri-to-css-url.wasm: ZIG_WASM_FLAGS += -mcpu=generic+bulk_memory
text/uri-list/data-uri-to-css-url.wasm: ZIG_WASM_FLAGS += --stack 1024 --global-base=0

text/html/html-code-syntax-highlight-css.wasm: text/html/lib/syntax-highlight-css.zig
text/html/html-code-syntax-highlight-tsx.wasm: text/html/lib/syntax-highlight-javascript.zig
text/html/html-code-syntax-highlight-html.wasm: text/html/lib/syntax-highlight-css.zig text/html/lib/syntax-highlight-javascript.zig
text/javascript/js-syntax-highlight-html.wasm: text/javascript/js-syntax-highlight-html.zig text/html/lib/syntax-highlight-javascript.zig
	$(ZIG_ENV) zig build-exe $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) --dep javascript -Mroot=$< -Mjavascript=text/html/lib/syntax-highlight-javascript.zig -femit-bin=$@
text/html/html-to-accessibility-tree.wasm text/html/html-accessible-name-unique-validator.wasm: text/html/lib/html-accessibility.zig

compliance/iso-4217-alpha-to-numeric.comply.wasm: compliance/iso-4217-alpha-to-numeric.comply.zig compliance/iso-4217-alpha-numeric-table.zig
	$(ZIG_ENV) zig build-exe $< $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) -femit-bin=$@

compliance/svg-to-data-uri.comply.wasm: compliance/svg-to-data-uri.comply.zig
	$(ZIG_ENV) zig build-exe $< $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) -femit-bin=$@

compliance/data-uri-to-css-url.comply.wasm: compliance/data-uri-to-css-url.comply.zig
	$(ZIG_ENV) zig build-exe $< $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) -femit-bin=$@

compliance/rgb-to-hex.comply.wasm: compliance/rgb-to-hex.comply.zig
	$(ZIG_ENV) zig build-exe $< $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) -femit-bin=$@

compliance/mermaid-to-unicode-html.comply.wasm: compliance/mermaid-to-unicode-html.comply.zig compliance/mermaid-to-unicode-html.fixtures.txt
	$(ZIG_ENV) zig build-exe $< $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) -femit-bin=$@

compliance/warc-connect-search-params.comply.wasm: compliance/warc-connect-search-params.comply.zig
	$(ZIG_ENV) zig build-exe $< $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) -femit-bin=$@

compliance/youtube-id-extractor.comply.wasm: compliance/youtube-id-extractor.comply.zig
	$(ZIG_ENV) zig build-exe $< $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) -femit-bin=$@

compliance/cve-extract-as-cve-org-uris.comply.wasm compliance/cve-extract-as-nvd-nist-uris.comply.wasm: compliance/%.wasm: compliance/%.zig compliance/cve-extract-cases.zig
	$(ZIG_ENV) zig build-exe $< $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) -femit-bin=$@

compliance/xml-must-be-well-formed.comply.wasm: compliance/xml-must-be-well-formed.comply.zig
	$(ZIG_ENV) zig build-exe $< $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) -femit-bin=$@

compliance/shortcode-to-emoji.comply.wasm: compliance/shortcode-to-emoji.comply.zig
	$(ZIG_ENV) zig build-exe $< $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) -femit-bin=$@

compliance/html-escape.comply.wasm: compliance/html-escape.comply.zig
	$(ZIG_ENV) zig build-exe $< $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) -femit-bin=$@

QIP_ROUTER_PARTIAL_BLOCKS_FIXTURES := $(patsubst %.wat,%.wasm,$(wildcard compliance/qip-router-partial-blocks-fixtures/*.wat))

compliance/qip-router-partial-blocks.comply.wasm: compliance/qip-router-partial-blocks.comply.zig $(QIP_ROUTER_PARTIAL_BLOCKS_FIXTURES)
	$(ZIG_ENV) zig build-exe $< $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) -femit-bin=$@

compliance/json-schema-2020-12.comply.wasm: compliance/json-schema-2020-12.comply.zig compliance/json-schema-2020-12.fixtures.txt compliance/lib/json-schema-2020-12-comply.zig
	$(ZIG_ENV) zig build-exe $< $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) -femit-bin=$@

compliance/json-schema-2020-12-interoperable-regex.comply.wasm: compliance/json-schema-2020-12-interoperable-regex.comply.zig compliance/json-schema-2020-12-interoperable-regex.fixtures.txt compliance/lib/json-schema-2020-12-comply.zig
	$(ZIG_ENV) zig build-exe $< $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) -femit-bin=$@

compliance/tldraw-draw-font-metrics-chrome.comply.wasm: compliance/tldraw-draw-font-metrics-chrome.comply.zig
	$(ZIG_ENV) zig build-exe $< $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) -femit-bin=$@

compliance/tldraw-draw-font-metrics-current-output.comply.wasm: compliance/tldraw-draw-font-metrics-current-output.comply.zig
	$(ZIG_ENV) zig build-exe $< $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) -femit-bin=$@

compliance/tldraw-draw-font-metrics-harfbuzz.comply.wasm: compliance/tldraw-draw-font-metrics-harfbuzz.comply.zig
	$(ZIG_ENV) zig build-exe $< $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) -femit-bin=$@

compliance/tldraw-draw-bold-font-metrics-harfbuzz.comply.wasm: compliance/tldraw-draw-bold-font-metrics-harfbuzz.comply.zig
	$(ZIG_ENV) zig build-exe $< $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) -femit-bin=$@

compliance/tldraw-mono-font-metrics-chrome.comply.wasm: compliance/tldraw-mono-font-metrics-chrome.comply.zig
	$(ZIG_ENV) zig build-exe $< $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) -femit-bin=$@

compliance/autolink-https.comply.wasm: compliance/autolink-https.comply.zig
	$(ZIG_ENV) zig build-exe $< $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) -femit-bin=$@

compliance/html-link-extractor.comply.wasm: compliance/html-link-extractor.comply.zig
	$(ZIG_ENV) zig build-exe $< $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) -femit-bin=$@

compliance/jpeg-to-bmp-b8g8r8a8-srgb.comply.wasm: compliance/jpeg-to-bmp-b8g8r8a8-srgb.comply.zig $(wildcard compliance/jpeg-to-bmp-b8g8r8a8-srgb-fixtures/*)
	$(ZIG_ENV) zig build-exe $< $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) -femit-bin=$@

compliance/bmp-b8g8r8a8-icc-to-srgb.comply.wasm: compliance/bmp-b8g8r8a8-icc-to-srgb.comply.zig $(wildcard compliance/bmp-b8g8r8a8-icc-to-srgb-fixtures/*)
	$(ZIG_ENV) zig build-exe $< $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) -femit-bin=$@

SYNTAX_HIGHLIGHT_COMPLY_TARGETS := compliance/syntax-highlight-javascript.comply.wasm compliance/syntax-highlight-javascript-semantic.comply.wasm compliance/syntax-highlight-html.comply.wasm compliance/syntax-highlight-css.comply.wasm compliance/syntax-highlight-python.comply.wasm compliance/syntax-highlight-java.comply.wasm compliance/syntax-highlight-csharp.comply.wasm compliance/syntax-highlight-swift.comply.wasm compliance/syntax-highlight-ruby.comply.wasm compliance/syntax-highlight-go.comply.wasm compliance/syntax-highlight-rust.comply.wasm compliance/syntax-highlight-wgsl.comply.wasm compliance/syntax-highlight-c.comply.wasm compliance/syntax-highlight-bash.comply.wasm compliance/syntax-highlight-wasm.comply.wasm compliance/syntax-highlight-zig.comply.wasm compliance/syntax-highlight-odin.comply.wasm compliance/syntax-highlight-sql.comply.wasm

compliance/syntax-highlight-%.comply.wasm: compliance/syntax-highlight-%.comply.zig compliance/syntax-highlight-%.fixtures.txt compliance/lib/syntax-highlight-comply.zig
	$(ZIG_ENV) zig build-exe $< $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) -femit-bin=$@

COMMONMARK_COMPLY_TARGETS := compliance/commonmark-spec-0.31.2.wasm compliance/commonmark-0.31.2-gfm.wasm compliance/html5-entities.comply.wasm compliance/unicode-17-casefold-labels.comply.wasm compliance/commonmark-differential-corpus.comply.wasm

compliance/commonmark-spec-0.31.2.wasm: compliance/commonmark-spec-0.31.2.zig compliance/commonmark-spec-0.31.2.txt
compliance/commonmark-0.31.2-gfm.wasm: compliance/commonmark-0.31.2-gfm.zig compliance/gfm-commonmark-spec-0.31.2.txt compliance/gfm-extensions-0.29.txt compliance/gfm-spec-0.29.txt
compliance/html5-entities.comply.wasm: compliance/html5-entities.comply.zig compliance/html5-entities-table.zig
compliance/unicode-17-casefold-labels.comply.wasm: compliance/unicode-17-casefold-labels.comply.zig compliance/unicode-17-casefold-tables.zig
compliance/commonmark-differential-corpus.comply.wasm: compliance/commonmark-differential-corpus.comply.zig compliance/commonmark-differential-corpus.txt

$(COMMONMARK_COMPLY_TARGETS):
	$(ZIG_ENV) zig build-exe $< $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) -femit-bin=$@

compliance: $(patsubst compliance/%.wat,compliance/%.wasm,$(wildcard compliance/*.wat))
compliance: compliance/unicode-17-lowercase.comply.wasm
compliance: compliance/unicode-17-uppercase.comply.wasm
compliance: compliance/unicode-17-normalize-nfc.comply.wasm
compliance: compliance/currency-format-usd-en-us.comply.wasm
compliance: compliance/currency-format-en-us.comply.wasm
compliance: compliance/currency-format-en-in.comply.wasm
compliance: compliance/currency-format-es-es.comply.wasm
compliance: compliance/currency-format-de-de.comply.wasm
compliance: compliance/currency-format-ar-eg.comply.wasm
compliance: compliance/currency-format-fr-fr.comply.wasm
compliance: compliance/currency-format-pt-br.comply.wasm
compliance: compliance/currency-format-ja-jp.comply.wasm
compliance: compliance/currency-format-zh-cn.comply.wasm
compliance: compliance/iso-4217-alpha-to-numeric.comply.wasm
compliance: compliance/svg-to-data-uri.comply.wasm
compliance: compliance/data-uri-to-css-url.comply.wasm
compliance: compliance/rgb-to-hex.comply.wasm
compliance: compliance/mermaid-to-unicode-html.comply.wasm
compliance: compliance/warc-connect-search-params.comply.wasm
compliance: compliance/youtube-id-extractor.comply.wasm
compliance: compliance/cve-extract-as-cve-org-uris.comply.wasm
compliance: compliance/cve-extract-as-nvd-nist-uris.comply.wasm
compliance: compliance/xml-must-be-well-formed.comply.wasm
compliance: compliance/shortcode-to-emoji.comply.wasm
compliance: compliance/html-escape.comply.wasm
compliance: compliance/qip-router-partial-blocks.comply.wasm
compliance: compliance/json-schema-2020-12.comply.wasm
compliance: compliance/json-schema-2020-12-interoperable-regex.comply.wasm
compliance: compliance/autolink-https.comply.wasm
compliance: compliance/html-link-extractor.comply.wasm
compliance: compliance/jpeg-to-bmp-b8g8r8a8-srgb.comply.wasm
compliance: compliance/bmp-b8g8r8a8-icc-to-srgb.comply.wasm
compliance: compliance/base64-decode.comply.wasm
compliance: $(SYNTAX_HIGHLIGHT_COMPLY_TARGETS)
compliance: $(COMMONMARK_COMPLY_TARGETS)

ZIG_CACHE_DIR ?= /tmp/zig-cache
ZIG_GLOBAL_CACHE_DIR ?= /tmp/zig-global-cache
ZIG_ENV := ZIG_CACHE_DIR=$(ZIG_CACHE_DIR) ZIG_GLOBAL_CACHE_DIR=$(ZIG_GLOBAL_CACHE_DIR)
ZIG_WASM_MAX_MEMORY ?= 67108864
ODIN_WASM_MAX_MEMORY ?= 2097152
RUST_WASM_TARGET_DIR ?= /tmp/qip-rust-wasm-target
RUST_WASM_CARGO_FLAGS ?=

HOST_OS ?= $(shell uname -s)
ifeq ($(HOST_OS),Darwin)
ZIG_TEST_SYSROOT ?= $(firstword $(wildcard /Library/Developer/CommandLineTools/SDKs/MacOSX15.4.sdk /Library/Developer/CommandLineTools/SDKs/MacOSX15.sdk /Library/Developer/CommandLineTools/SDKs/MacOSX.sdk /Applications/Xcode.app/Contents/Developer/Platforms/MacOSX.platform/Developer/SDKs/MacOSX15.4.sdk /Applications/Xcode.app/Contents/Developer/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk))
# Zig 0.15 cannot link against the native macOS 27 libSystem, so pin an older deployment target.
ZIG_TEST_MACOS_VERSION ?= 13.0
ifneq ($(ZIG_TEST_SYSROOT),)
ZIG_TEST_FLAGS ?= -target native-macos.$(ZIG_TEST_MACOS_VERSION) --sysroot $(ZIG_TEST_SYSROOT)
else
ZIG_TEST_FLAGS ?= -target native-macos.$(ZIG_TEST_MACOS_VERSION)
endif
endif
ZIG_TEST_FLAGS ?=

CONTENT_COMPONENT_DIRS := application audio bytes font image multipart text
COMPONENT_DIRS := components gui tui $(CONTENT_COMPONENT_DIRS)

COMPONENT_WAT_FILES := $(shell find $(COMPONENT_DIRS) -type f -name '*.wat')
COMPONENT_C_FILES := $(shell find $(COMPONENT_DIRS) -type f -name '*.c')
COMPONENT_ZIG_FILES := $(shell find $(COMPONENT_DIRS) \( -path 'gui/assets' -o -type d -name 'lib' \) -prune -o -type f -name '*.zig' -print)

COMPONENT_WAT_TARGETS := $(patsubst %.wat,%.wasm,$(COMPONENT_WAT_FILES))
COMPONENT_C_TARGETS := $(patsubst %.c,%.wasm,$(COMPONENT_C_FILES))
COMPONENT_ZIG_TARGETS := $(patsubst %.zig,%.wasm,$(COMPONENT_ZIG_FILES))
# Pixel kernels: WGSL point kernels built with the WGSL compiler component.
COMPONENT_WGSL_FILES := $(shell find components -type f -name '*.wgsl')
COMPONENT_WGSL_TARGETS := $(patsubst %.wgsl,%.wasm,$(COMPONENT_WGSL_FILES))

$(COMPONENT_WGSL_TARGETS): %.wasm: %.wgsl text/wgsl/wgsl-to-wasm.wasm | qip
	$(QIP_BIN) run -i $< -o $@ text/wgsl/wgsl-to-wasm.wasm

define COMPONENT_WAT_RULE
$(1)/%.wasm: $(1)/%.wat
	wat2wasm $$< -o $$@
endef
$(foreach dir,$(COMPONENT_DIRS),$(eval $(call COMPONENT_WAT_RULE,$(dir))))

SQLITE3_ZIG_COMPONENTS := sqlite-first-table-dump sqlite-schema sqlite-table-dump sqlite-table-csv sqlite-row-lookup sqlite-table-count
$(foreach m,$(SQLITE3_ZIG_COMPONENTS),application/vnd.sqlite3/$(m).wasm): application/vnd.sqlite3/lib/sqlite.zig

application/vnd.sqlite3/sqlite-table-names.wasm: application/vnd.sqlite3/sqlite-table-names.c
	$(ZIG_ENV) zig cc $< -target wasm32-freestanding -nostdlib -Wl,--no-entry $(WASM_STACK_FLAG) -Wl,--max-memory=$(ZIG_WASM_MAX_MEMORY) -Wl,--export=render -Wl,--export-memory -Wl,--export=input_ptr -Wl,--export=input_bytes_cap -Wl,--export=output_utf8_cap -Oz -o $@

text/text-to-bmp.wasm: text/text-to-bmp.c
	$(ZIG_ENV) zig cc $< -target wasm32-freestanding -nostdlib -Wl,--no-entry $(WASM_STACK_FLAG) -Wl,--max-memory=$(ZIG_WASM_MAX_MEMORY) -Wl,--export=render -Wl,--export=uniform_set_leading -Wl,--export=uniform_set_cols -Wl,--export-memory -Wl,--export=input_ptr -Wl,--export=input_utf8_cap -Wl,--export=output_bytes_cap -Oz -o $@

text/text-to-ktx2-r8g8b8a8-srgb.wasm: text/text-to-bmp.c text/lib/raster-output.h text/lib/string.h image/lib/ktx2-rgba8-srgb.h
	$(ZIG_ENV) zig cc $< -I text/lib -DQIP_TEXT_OUTPUT_KTX2 -target wasm32-freestanding -nostdlib -Wl,--no-entry $(WASM_STACK_FLAG) -Wl,--max-memory=$(ZIG_WASM_MAX_MEMORY) -Wl,--export=render -Wl,--export=uniform_set_leading -Wl,--export=uniform_set_cols -Wl,--export-memory -Wl,--export=input_ptr -Wl,--export=input_utf8_cap -Wl,--export=output_bytes_cap -Oz -o $@

text/text-to-og-image-font8x8.wasm: text/text-to-og-image-font8x8.c
	$(ZIG_ENV) zig cc $< -target wasm32-freestanding -nostdlib -Wl,--no-entry $(WASM_STACK_FLAG) -Wl,--max-memory=$(ZIG_WASM_MAX_MEMORY) -Wl,--export=render -Wl,--export=uniform_set_text_color_rgba -Wl,--export=uniform_set_background_color_rgba -Wl,--export-memory -Wl,--export=input_ptr -Wl,--export=input_utf8_cap -Wl,--export=output_bytes_cap -Oz -o $@

text/text-to-og-image-font8x8-ktx2-r8g8b8a8-srgb.wasm: text/text-to-og-image-font8x8.c text/lib/raster-output.h text/lib/string.h image/lib/ktx2-rgba8-srgb.h
	$(ZIG_ENV) zig cc $< -I text/lib -DQIP_TEXT_OUTPUT_KTX2 -target wasm32-freestanding -nostdlib -Wl,--no-entry $(WASM_STACK_FLAG) -Wl,--max-memory=$(ZIG_WASM_MAX_MEMORY) -Wl,--export=render -Wl,--export=uniform_set_text_color_rgba -Wl,--export=uniform_set_background_color_rgba -Wl,--export-memory -Wl,--export=input_ptr -Wl,--export=input_utf8_cap -Wl,--export=output_bytes_cap -Oz -o $@

image/bmp/bmp-double.wasm: image/bmp/bmp-double.c
	$(ZIG_ENV) zig cc $< -target wasm32-freestanding -nostdlib -Wl,--no-entry $(WASM_STACK_FLAG) -Wl,--max-memory=$(ZIG_WASM_MAX_MEMORY) -Wl,--export=render -Wl,--export-memory -Wl,--export=input_ptr -Wl,--export=input_bytes_cap -Wl,--export=output_bytes_cap -Oz -o $@

image/bmp/bmp-double-simd.wasm: image/bmp/bmp-double-simd.zig
	$(ZIG_ENV) zig build-exe $< $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) -mcpu=generic+simd128 -femit-bin=$@

image/bmp/bmp-b8g8r8a8-srgb-to-ktx2-rgba32float.wasm: image/bmp/bmp-b8g8r8a8-srgb-to-ktx2-rgba32float.zig image/lib/ktx2-rgba32float.zig
	$(ZIG_ENV) zig build-exe $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) --dep ktx2_rgba32float -Mroot=$< -Mktx2_rgba32float=image/lib/ktx2-rgba32float.zig -femit-bin=$@

image/bmp/bmp-b8g8r8a8-srgb-to-ktx2-b8g8r8a8-srgb.wasm: image/bmp/bmp-b8g8r8a8-srgb-to-ktx2-b8g8r8a8-srgb.zig image/lib/ktx2-bgra8-srgb.zig
	$(ZIG_ENV) zig build-exe $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) --dep ktx2_bgra8_srgb -Mroot=$< -Mktx2_bgra8_srgb=image/lib/ktx2-bgra8-srgb.zig -femit-bin=$@

image/bmp/bmp-b8g8r8a8-srgb-to-ktx2-r8g8b8a8-srgb.wasm: image/bmp/bmp-b8g8r8a8-srgb-to-ktx2-r8g8b8a8-srgb.zig image/lib/ktx2-rgba8-srgb.zig
	$(ZIG_ENV) zig build-exe $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) --dep ktx2_rgba8_srgb -Mroot=$< -Mktx2_rgba8_srgb=image/lib/ktx2-rgba8-srgb.zig -femit-bin=$@

image/ktx2/ktx2-rgba32float-to-bmp-b8g8r8a8-srgb.wasm image/ktx2/ktx2-rgba32float-look-warm-fade.wasm: image/ktx2/%.wasm: image/ktx2/%.zig image/lib/ktx2-rgba32float.zig
	$(ZIG_ENV) zig build-exe $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) --dep ktx2_rgba32float -Mroot=$< -Mktx2_rgba32float=image/lib/ktx2-rgba32float.zig -femit-bin=$@

image/ktx2/ktx2-rgba32float-color-blind-protan.wasm image/ktx2/ktx2-rgba32float-color-blind-deutan.wasm image/ktx2/ktx2-rgba32float-color-blind-tritan.wasm: image/ktx2/%.wasm: image/ktx2/%.zig image/ktx2/lib/color-blind-rgba32float.zig image/lib/ktx2-rgba32float.zig
	$(ZIG_ENV) zig build-exe $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) --dep ktx2_rgba32float -Mroot=$< -Mktx2_rgba32float=image/lib/ktx2-rgba32float.zig -femit-bin=$@

image/ktx2/ktx2-rgba32float-display-p3-linear-to-ktx2-rgba32float-display-p3.wasm: image/ktx2/ktx2-rgba32float-display-p3-linear-to-ktx2-rgba32float-display-p3.zig image/lib/ktx2-rgba32float-display-p3-linear.zig image/lib/ktx2-rgba32float-display-p3.zig
	$(ZIG_ENV) zig build-exe $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) --dep ktx2_rgba32float_display_p3_linear --dep ktx2_rgba32float_display_p3 -Mroot=$< -Mktx2_rgba32float_display_p3_linear=image/lib/ktx2-rgba32float-display-p3-linear.zig --dep ktx2_rgba32float_display_p3_linear -Mktx2_rgba32float_display_p3=image/lib/ktx2-rgba32float-display-p3.zig -femit-bin=$@

image/ktx2/solid-color-to-ktx2-rgba32float-display-p3-linear.wasm: ZIG_WASM_MAX_MEMORY = 134217728
image/ktx2/solid-color-to-ktx2-rgba32float-display-p3-linear.wasm: image/ktx2/solid-color-to-ktx2-rgba32float-display-p3-linear.zig image/lib/ktx2-rgba32float-display-p3-linear.zig
	$(ZIG_ENV) zig build-exe $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) --dep ktx2_rgba32float_display_p3_linear -Mroot=$< -Mktx2_rgba32float_display_p3_linear=image/lib/ktx2-rgba32float-display-p3-linear.zig -femit-bin=$@

image/ktx2/solid-color-oklch-to-ktx2-rgba32float-display-p3-linear.wasm: ZIG_WASM_MAX_MEMORY = 134217728
image/ktx2/solid-color-oklch-to-ktx2-rgba32float-display-p3-linear.wasm: image/ktx2/solid-color-oklch-to-ktx2-rgba32float-display-p3-linear.zig image/lib/ktx2-rgba32float-display-p3-linear.zig
	$(ZIG_ENV) zig build-exe $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) --dep ktx2_rgba32float_display_p3_linear -Mroot=$< -Mktx2_rgba32float_display_p3_linear=image/lib/ktx2-rgba32float-display-p3-linear.zig -femit-bin=$@

image/svg+xml/svg-to-pdf-inter-font.wasm: ZIG_WASM_MAX_MEMORY = 12582912
image/svg+xml/svg-to-pdf-inter-font.wasm: image/svg+xml/svg-to-pdf-inter-font.zig image/svg+xml/sRGB2014.icc font/ttf/lib/ttf.zig fixtures/inter-4.1/inter-display-regular.zig fixtures/inter-4.1/inter-display-bold.zig fixtures/inter-4.1/inter-display-italic.zig fixtures/inter-4.1/inter-display-bold-italic.zig fixtures/inter-4.1/ttf/InterDisplay-Regular.ttf fixtures/inter-4.1/ttf/InterDisplay-Bold.ttf fixtures/inter-4.1/ttf/InterDisplay-Italic.ttf fixtures/inter-4.1/ttf/InterDisplay-BoldItalic.ttf
	$(ZIG_ENV) zig build-exe $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) --dep ttf --dep inter_regular --dep inter_bold --dep inter_italic --dep inter_bold_italic -Mroot=$< -Mttf=font/ttf/lib/ttf.zig -Minter_regular=fixtures/inter-4.1/inter-display-regular.zig -Minter_bold=fixtures/inter-4.1/inter-display-bold.zig -Minter_italic=fixtures/inter-4.1/inter-display-italic.zig -Minter_bold_italic=fixtures/inter-4.1/inter-display-bold-italic.zig -femit-bin=$@

image/svg+xml/svg-to-pdf-with-fonts.wasm: ZIG_WASM_MAX_MEMORY = 41943040
image/svg+xml/svg-to-pdf-with-fonts.wasm: image/svg+xml/svg-to-pdf-with-fonts.zig image/svg+xml/sRGB2014.icc font/ttf/lib/ttf.zig
	$(ZIG_ENV) zig build-exe $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) --dep ttf -Mroot=$< -Mttf=font/ttf/lib/ttf.zig -femit-bin=$@

text/csv/time-series-csv-to-svg-polylines.wasm: text/csv/time-series-csv-to-svg-polylines.zig
	$(ZIG_ENV) zig build-exe $< $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) -femit-bin=$@

image/svg+xml/svg-polylines-exponential-moving-average.wasm: image/svg+xml/svg-polylines-exponential-moving-average.zig image/svg+xml/lib/polyline-smoothing.zig
	$(ZIG_ENV) zig build-exe $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) --dep polyline_smoothing -Mroot=$< -Mpolyline_smoothing=image/svg+xml/lib/polyline-smoothing.zig -femit-bin=$@

image/svg+xml/svg-polylines-rolling-mean.wasm: image/svg+xml/svg-polylines-rolling-mean.zig image/svg+xml/lib/polyline-smoothing.zig
	$(ZIG_ENV) zig build-exe $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) --dep polyline_smoothing -Mroot=$< -Mpolyline_smoothing=image/svg+xml/lib/polyline-smoothing.zig -femit-bin=$@

image/svg+xml/svg-polylines-add-mean-lines.wasm: image/svg+xml/svg-polylines-add-mean-lines.zig image/svg+xml/lib/polyline-smoothing.zig
	$(ZIG_ENV) zig build-exe $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) --dep polyline_smoothing -Mroot=$< -Mpolyline_smoothing=image/svg+xml/lib/polyline-smoothing.zig -femit-bin=$@

text/csv/fiscal-quarter-csv-to-svg-bars.wasm image/svg+xml/svg-bars-add-y-axis.wasm image/svg+xml/svg-bars-add-quarter-x-axis.wasm image/svg+xml/svg-bars-add-rolling-mean.wasm: %.wasm: %.zig image/svg+xml/lib/svg-bars.zig
	$(ZIG_ENV) zig build-exe $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) --dep svg_bars -Mroot=$< -Msvg_bars=image/svg+xml/lib/svg-bars.zig -femit-bin=$@

image/ktx2/ktx2-r8g8b8a8-srgb-resize-down-lanczos3.wasm image/ktx2/ktx2-r8g8b8a8-srgb-resize-up-mitchell.wasm: image/ktx2/%.wasm: image/ktx2/%.zig image/ktx2/lib/resize-rgba8-srgb.zig image/lib/ktx2-rgba8-srgb.zig image/lib/ktx2-rgba32float.zig
	$(ZIG_ENV) zig build-exe $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) --dep ktx2_rgba8_srgb --dep ktx2_rgba32float -Mroot=$< -Mktx2_rgba8_srgb=image/lib/ktx2-rgba8-srgb.zig -Mktx2_rgba32float=image/lib/ktx2-rgba32float.zig -femit-bin=$@

image/ktx2/ktx2-r8g8b8a8-srgb-resize-down-lanczos3-simd.wasm image/ktx2/ktx2-r8g8b8a8-srgb-resize-up-mitchell-simd.wasm: image/ktx2/%.wasm: image/ktx2/%.zig image/ktx2/lib/resize-rgba8-srgb.zig image/lib/ktx2-rgba8-srgb.zig image/lib/ktx2-rgba32float.zig
	$(ZIG_ENV) zig build-exe $(ZIG_WASM_SIMD_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) --dep ktx2_rgba8_srgb --dep ktx2_rgba32float -Mroot=$< -Mktx2_rgba8_srgb=image/lib/ktx2-rgba8-srgb.zig -Mktx2_rgba32float=image/lib/ktx2-rgba32float.zig -femit-bin=$@

image/ktx2/ktx2-rgba32float-bt709-linear-resize-down-lanczos3.wasm image/ktx2/ktx2-rgba32float-bt709-linear-resize-up-mitchell.wasm: image/ktx2/%.wasm: image/ktx2/%.zig image/ktx2/lib/resize-rgba32float-linear.zig image/lib/ktx2-rgba32float.zig
	$(ZIG_ENV) zig build-exe $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) --dep ktx2_rgba32float_profile -Mroot=$< -Mktx2_rgba32float_profile=image/lib/ktx2-rgba32float.zig -femit-bin=$@

image/ktx2/ktx2-rgba32float-bt709-linear-resize-down-lanczos3-simd.wasm image/ktx2/ktx2-rgba32float-bt709-linear-resize-up-mitchell-simd.wasm: image/ktx2/%.wasm: image/ktx2/%.zig image/ktx2/lib/resize-rgba32float-linear.zig image/lib/ktx2-rgba32float.zig
	$(ZIG_ENV) zig build-exe $(ZIG_WASM_SIMD_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) --dep ktx2_rgba32float_profile -Mroot=$< -Mktx2_rgba32float_profile=image/lib/ktx2-rgba32float.zig -femit-bin=$@

image/ktx2/ktx2-rgba32float-display-p3-linear-resize-down-lanczos3.wasm image/ktx2/ktx2-rgba32float-display-p3-linear-resize-up-mitchell.wasm: image/ktx2/%.wasm: image/ktx2/%.zig image/ktx2/lib/resize-rgba32float-linear.zig image/lib/ktx2-rgba32float-display-p3-linear.zig
	$(ZIG_ENV) zig build-exe $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) --dep ktx2_rgba32float_profile -Mroot=$< -Mktx2_rgba32float_profile=image/lib/ktx2-rgba32float-display-p3-linear.zig -femit-bin=$@

image/ktx2/ktx2-rgba32float-display-p3-linear-resize-down-lanczos3-simd.wasm image/ktx2/ktx2-rgba32float-display-p3-linear-resize-up-mitchell-simd.wasm: image/ktx2/%.wasm: image/ktx2/%.zig image/ktx2/lib/resize-rgba32float-linear.zig image/lib/ktx2-rgba32float-display-p3-linear.zig
	$(ZIG_ENV) zig build-exe $(ZIG_WASM_SIMD_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) --dep ktx2_rgba32float_profile -Mroot=$< -Mktx2_rgba32float_profile=image/lib/ktx2-rgba32float-display-p3-linear.zig -femit-bin=$@

image/ktx2/ktx2-duotone-to-ktx2-rgba32float-display-p3-linear.wasm: image/ktx2/ktx2-duotone-to-ktx2-rgba32float-display-p3-linear.zig image/lib/ktx2-rgba8-srgb.zig image/lib/ktx2-rgba32float-display-p3-linear.zig
	$(ZIG_ENV) zig build-exe $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) -mcpu=generic+simd128 --dep ktx2_rgba8_srgb --dep ktx2_rgba32float_display_p3_linear -Mroot=$< -Mktx2_rgba8_srgb=image/lib/ktx2-rgba8-srgb.zig -Mktx2_rgba32float_display_p3_linear=image/lib/ktx2-rgba32float-display-p3-linear.zig -femit-bin=$@

image/ktx2/ktx2-b8g8r8a8-srgb-to-bmp-b8g8r8a8-srgb.wasm: image/ktx2/ktx2-b8g8r8a8-srgb-to-bmp-b8g8r8a8-srgb.zig image/lib/ktx2-bgra8-srgb.zig
	$(ZIG_ENV) zig build-exe $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) --dep ktx2_bgra8_srgb -Mroot=$< -Mktx2_bgra8_srgb=image/lib/ktx2-bgra8-srgb.zig -femit-bin=$@

image/ktx2/ktx2-r8g8b8a8-srgb-to-bmp-b8g8r8a8-srgb.wasm: image/ktx2/ktx2-r8g8b8a8-srgb-to-bmp-b8g8r8a8-srgb.zig image/lib/ktx2-rgba8-srgb.zig
	$(ZIG_ENV) zig build-exe $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) --dep ktx2_rgba8_srgb -Mroot=$< -Mktx2_rgba8_srgb=image/lib/ktx2-rgba8-srgb.zig -femit-bin=$@

image/ktx2/ktx2-r8g8b8a8-srgb-to-kitty.wasm: image/ktx2/ktx2-r8g8b8a8-srgb-to-kitty.zig image/lib/ktx2-rgba8-srgb.zig
	$(ZIG_ENV) zig build-exe $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) --dep ktx2_rgba8_srgb -Mroot=$< -Mktx2_rgba8_srgb=image/lib/ktx2-rgba8-srgb.zig -femit-bin=$@

image/ktx2/ktx2-r8g8b8a8-srgb-to-favicon.wasm: ZIG_WASM_MAX_MEMORY = 2097152
image/ktx2/ktx2-r8g8b8a8-srgb-to-favicon.wasm: image/ktx2/ktx2-r8g8b8a8-srgb-to-favicon.zig image/lib/ktx2-rgba8-srgb.zig
	$(ZIG_ENV) zig build-exe $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) --dep ktx2_rgba8_srgb -Mroot=$< -Mktx2_rgba8_srgb=image/lib/ktx2-rgba8-srgb.zig -femit-bin=$@

image/ktx2/ktx2-r8g8b8a8-srgb-color-palette.wasm: ZIG_WASM_MAX_MEMORY = 134217728
image/ktx2/ktx2-r8g8b8a8-srgb-color-palette.wasm: image/ktx2/ktx2-r8g8b8a8-srgb-color-palette.zig image/lib/ktx2-rgba8-srgb.zig
	$(ZIG_ENV) zig build-exe $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) --dep ktx2_rgba8_srgb -Mroot=$< -Mktx2_rgba8_srgb=image/lib/ktx2-rgba8-srgb.zig -femit-bin=$@

image/ktx2/ktx2-r8g8b8a8-srgb-vectorize-to-svg.wasm: ZIG_WASM_MAX_MEMORY = 100663296
image/ktx2/ktx2-r8g8b8a8-srgb-vectorize-to-svg.wasm: image/ktx2/ktx2-r8g8b8a8-srgb-vectorize-to-svg.zig image/lib/ktx2-rgba8-srgb.zig
	$(ZIG_ENV) zig build-exe $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) --dep ktx2_rgba8_srgb -Mroot=$< -Mktx2_rgba8_srgb=image/lib/ktx2-rgba8-srgb.zig -femit-bin=$@

image/ktx2/ktx2-r8g8b8a8-srgb-double.wasm: ZIG_WASM_MAX_MEMORY = 134217728
image/ktx2/ktx2-r8g8b8a8-srgb-double.wasm: image/ktx2/ktx2-r8g8b8a8-srgb-double.zig image/lib/ktx2-rgba8-srgb.zig
	$(ZIG_ENV) zig build-exe $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) --dep ktx2_rgba8_srgb -Mroot=$< -Mktx2_rgba8_srgb=image/lib/ktx2-rgba8-srgb.zig -femit-bin=$@

image/ktx2/ktx2-r8g8b8a8-srgb-rotate-and-flip.wasm: ZIG_WASM_MAX_MEMORY = 268435456
image/ktx2/ktx2-r8g8b8a8-srgb-rotate-and-flip.wasm: image/ktx2/ktx2-r8g8b8a8-srgb-rotate-and-flip.zig image/lib/ktx2-rgba8-srgb.zig
	$(ZIG_ENV) zig build-exe $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) --dep ktx2_rgba8_srgb -Mroot=$< -Mktx2_rgba8_srgb=image/lib/ktx2-rgba8-srgb.zig -femit-bin=$@

image/ktx2/ktx2-rgba32float-rotate-and-flip.wasm: ZIG_WASM_MAX_MEMORY = 1073741824
image/ktx2/ktx2-rgba32float-rotate-and-flip.wasm: image/ktx2/ktx2-rgba32float-rotate-and-flip.zig image/lib/ktx2-rgba32float.zig image/lib/ktx2-rgba32float-display-p3-linear.zig image/lib/ktx2-rgba32float-display-p3.zig
	$(ZIG_ENV) zig build-exe $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) --dep ktx2_rgba32float --dep ktx2_rgba32float_display_p3_linear --dep ktx2_rgba32float_display_p3 -Mroot=$< -Mktx2_rgba32float=image/lib/ktx2-rgba32float.zig -Mktx2_rgba32float_display_p3_linear=image/lib/ktx2-rgba32float-display-p3-linear.zig --dep ktx2_rgba32float_display_p3_linear -Mktx2_rgba32float_display_p3=image/lib/ktx2-rgba32float-display-p3.zig -femit-bin=$@

image/ktx2/ktx2-r8g8b8a8-srgb-to-ktx2-rgba32float.wasm image/ktx2/ktx2-rgba32float-to-ktx2-r8g8b8a8-srgb.wasm: image/ktx2/%.wasm: image/ktx2/%.zig image/lib/ktx2-rgba8-srgb.zig image/lib/ktx2-rgba32float.zig
	$(ZIG_ENV) zig build-exe $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) --dep ktx2_rgba8_srgb --dep ktx2_rgba32float -Mroot=$< -Mktx2_rgba8_srgb=image/lib/ktx2-rgba8-srgb.zig -Mktx2_rgba32float=image/lib/ktx2-rgba32float.zig -femit-bin=$@

image/ktx2/ktx2-r8g8b8a8-srgb-diff-pixel.wasm image/ktx2/ktx2-r8g8b8a8-srgb-diff-ssim.wasm image/ktx2/ktx2-r8g8b8a8-srgb-diff-image.wasm: ZIG_WASM_MAX_MEMORY = 75497472
image/ktx2/ktx2-r8g8b8a8-srgb-diff-pixel.wasm image/ktx2/ktx2-r8g8b8a8-srgb-diff-ssim.wasm image/ktx2/ktx2-r8g8b8a8-srgb-diff-image.wasm: image/ktx2/%.wasm: image/ktx2/%.zig image/ktx2/lib/ktx2-diff.zig image/lib/ktx2-rgba8-srgb.zig
	$(ZIG_ENV) zig build-exe $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) --dep ktx2_rgba8_srgb --dep ktx2_diff -Mroot=$< --dep ktx2_rgba8_srgb -Mktx2_diff=image/ktx2/lib/ktx2-diff.zig -Mktx2_rgba8_srgb=image/lib/ktx2-rgba8-srgb.zig -femit-bin=$@

application/json/diff-score-combine.wasm: ZIG_WASM_MAX_MEMORY = 2097152

image/png/png-to-bmp-b8g8r8a8-srgb-simd.wasm: image/png/png-to-bmp-b8g8r8a8-srgb-simd.zig image/png/png-to-bmp-b8g8r8a8-srgb.zig
	$(ZIG_ENV) zig build-exe $< -target wasm32-freestanding -O ReleaseFast -fstrip -fno-entry -rdynamic --max-memory=$(ZIG_WASM_MAX_MEMORY) -mcpu=generic+simd128 -femit-bin=$@

image/svg+xml/svg-rasterize-to-bmp-b8g8r8a8-srgb.wasm: image/svg+xml/svg-rasterize-to-bmp-b8g8r8a8-srgb.zig image/svg+xml/svg-rasterize-to-ktx2-r8g8b8a8-srgb.zig image/lib/ktx2-rgba8-srgb.zig text/lib/inter_display_latin_paths.zig text/lib/inter_display_bold_latin_paths.zig
	$(ZIG_ENV) zig build-exe $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) --dep ktx2_rgba8_srgb --dep inter_regular --dep inter_bold -Mroot=$< -Mktx2_rgba8_srgb=image/lib/ktx2-rgba8-srgb.zig -Minter_regular=text/lib/inter_display_latin_paths.zig -Minter_bold=text/lib/inter_display_bold_latin_paths.zig -femit-bin=$@

image/svg+xml/svg-rasterize-to-ktx2-r8g8b8a8-srgb.wasm: image/svg+xml/svg-rasterize-to-ktx2-r8g8b8a8-srgb.zig image/lib/ktx2-rgba8-srgb.zig text/lib/inter_display_latin_paths.zig text/lib/inter_display_bold_latin_paths.zig
	$(ZIG_ENV) zig build-exe $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) --dep ktx2_rgba8_srgb --dep inter_regular --dep inter_bold -Mroot=$< -Mktx2_rgba8_srgb=image/lib/ktx2-rgba8-srgb.zig -Minter_regular=text/lib/inter_display_latin_paths.zig -Minter_bold=text/lib/inter_display_bold_latin_paths.zig -femit-bin=$@

image/svg+xml/svg-rasterize-to-ktx2-rgba32float-bt709-linear-simd.wasm: image/svg+xml/svg-rasterize-to-ktx2-rgba32float-bt709-linear-simd.zig image/svg+xml/svg-rasterize-to-ktx2-r8g8b8a8-srgb.zig image/lib/ktx2-rgba8-srgb.zig image/lib/ktx2-rgba32float.zig text/lib/inter_display_latin_paths.zig text/lib/inter_display_bold_latin_paths.zig
	$(ZIG_ENV) zig build-exe $(ZIG_WASM_SIMD_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) --dep ktx2_rgba8_srgb --dep ktx2_rgba32float --dep inter_regular --dep inter_bold -Mroot=$< -Mktx2_rgba8_srgb=image/lib/ktx2-rgba8-srgb.zig -Mktx2_rgba32float=image/lib/ktx2-rgba32float.zig -Minter_regular=text/lib/inter_display_latin_paths.zig -Minter_bold=text/lib/inter_display_bold_latin_paths.zig -femit-bin=$@

image/svg+xml/svg-rasterize-to-ktx2-r8g8b8a8-srgb-simd.wasm: image/svg+xml/svg-rasterize-to-ktx2-r8g8b8a8-srgb-simd.zig image/svg+xml/svg-rasterize-to-ktx2-r8g8b8a8-srgb.zig image/lib/ktx2-rgba8-srgb.zig image/lib/ktx2-rgba32float.zig text/lib/inter_display_latin_paths.zig text/lib/inter_display_bold_latin_paths.zig
	$(ZIG_ENV) zig build-exe $(ZIG_WASM_SIMD_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) --dep ktx2_rgba8_srgb --dep ktx2_rgba32float --dep inter_regular --dep inter_bold -Mroot=$< -Mktx2_rgba8_srgb=image/lib/ktx2-rgba8-srgb.zig -Mktx2_rgba32float=image/lib/ktx2-rgba32float.zig -Minter_regular=text/lib/inter_display_latin_paths.zig -Minter_bold=text/lib/inter_display_bold_latin_paths.zig -femit-bin=$@

tui/calendar-gregorian.wasm: ZIG_WASM_MAX_MEMORY = 1114112

tui/country-finder.wasm tui/country-finder-old.wasm: ZIG_WASM_MAX_MEMORY = 2097152
tui/country-finder.wasm tui/country-finder-old.wasm: tui/lib/country-data.zig

tui/tld-finder.wasm tui/tld-finder-old.wasm: ZIG_WASM_MAX_MEMORY = 2097152
tui/tld-finder.wasm tui/tld-finder-old.wasm: tui/lib/tld-data.zig

tui/emoji-finder.wasm tui/emoji-finder-old.wasm: ZIG_WASM_MAX_MEMORY = 8388608
tui/emoji-finder.wasm tui/emoji-finder-old.wasm: tui/lib/emoji-data.zig

tui/browser-compat-finder.wasm tui/browser-compat-finder-old.wasm: ZIG_WASM_MAX_MEMORY = 8388608
tui/browser-compat-finder.wasm tui/browser-compat-finder-old.wasm: tui/lib/browser-compat-data.zig

tui/caniuse-finder.wasm tui/caniuse-finder-old.wasm: ZIG_WASM_MAX_MEMORY = 8388608
tui/caniuse-finder.wasm tui/caniuse-finder-old.wasm: tui/lib/caniuse-data.zig

tui/caniemail-finder.wasm: ZIG_WASM_MAX_MEMORY = 8388608
tui/caniemail-finder.wasm: tui/lib/caniemail-data.zig

tui/iana-media-type-finder.wasm tui/iana-media-type-finder-old.wasm: ZIG_WASM_MAX_MEMORY = 2097152
tui/iana-media-type-finder.wasm tui/iana-media-type-finder-old.wasm: tui/lib/iana-media-type-data.zig

tui/iana-service-port-finder.wasm tui/iana-service-port-finder-old.wasm: ZIG_WASM_MAX_MEMORY = 8388608
tui/iana-service-port-finder.wasm tui/iana-service-port-finder-old.wasm: tui/lib/iana-service-port-data.zig

tui/time-zone-converter.wasm: ZIG_WASM_MAX_MEMORY = 2097152
tui/time-zone-converter.wasm: tui/lib/time-zone-data.zig

tui/qipdb.wasm: ZIG_WASM_MAX_MEMORY = 268435456
tui/qipdb.wasm: tui/qipdb.zig application/wasm/lib/wasm-interpreter.zig application/wasm/lib/wasm-counts.zig application/wasm/lib/wasm-reader.zig
	$(ZIG_ENV) zig build-exe $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) --dep wasm_interpreter --dep wasm_counts -Mroot=$< -Mwasm_interpreter=application/wasm/lib/wasm-interpreter.zig -Mwasm_counts=application/wasm/lib/wasm-counts.zig -femit-bin=$@

tui/comply-cases.wasm: ZIG_WASM_MAX_MEMORY = 268435456
tui/comply-cases.wasm: tui/comply-cases.zig application/wasm/lib/wasm-interpreter.zig
	$(ZIG_ENV) zig build-exe $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) --dep wasm_interpreter -Mroot=$< -Mwasm_interpreter=application/wasm/lib/wasm-interpreter.zig -femit-bin=$@

tui/epub-reader.wasm: ZIG_WASM_MAX_MEMORY = 67108864
tui/epub-reader.wasm: tui/epub-reader.zig application/zip/lib/zip.zig bytes/lib/inflate.zig bytes/lib/deflate.zig
	$(ZIG_ENV) zig build-exe $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) --dep zip -Mroot=$< --dep inflate -Mzip=application/zip/lib/zip.zig -Minflate=bytes/lib/inflate.zig -femit-bin=$@

tui/plist-viewer.wasm: ZIG_WASM_MAX_MEMORY = 33554432
tui/info-plist-viewer.wasm: ZIG_WASM_MAX_MEMORY = 33554432
tui/info-plist-viewer.wasm: tui/plist-viewer.zig tui/lib/info-plist-schema.tsv

# The SQLite Explorer TUI reads databases with the shared vnd.sqlite3 reader.
tui/sqlite-explorer.wasm: tui/sqlite-explorer.zig application/vnd.sqlite3/lib/sqlite.zig
	$(ZIG_ENV) zig build-exe $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) --dep sqlite -Mroot=$< -Msqlite=application/vnd.sqlite3/lib/sqlite.zig -femit-bin=$@

gui/svg-path-editor.wasm: ZIG_WASM_MAX_MEMORY = 8388608
gui/svg-gradient-editor.wasm: ZIG_WASM_MAX_MEMORY = 2097152
gui/openai-anthropic-arr-svg.wasm gui/openai-anthropic-arr-keyed-svg.wasm: ZIG_WASM_MAX_MEMORY = 2097152
gui/data-grid-svg.wasm: ZIG_WASM_MAX_MEMORY = 2097152
gui/date-range-picker-svg.wasm: ZIG_WASM_MAX_MEMORY = 2097152
gui/qip-logo-creature.wasm: ZIG_WASM_MAX_MEMORY = 2097152
gui/klondike.wasm: ZIG_WASM_MAX_MEMORY = 2097152
gui/aces-up.wasm: ZIG_WASM_MAX_MEMORY = 2097152
gui/openai-anthropic-arr-svg.wasm gui/openai-anthropic-arr-keyed-svg.wasm: gui/assets/inter_display_chart_ascii.zig
gui/data-grid-svg.wasm: gui/assets/inter_display_chart_ascii.zig

application/wasm/qip-content-interpreter.wasm application/wasm/qip-interpret-memory-page-writes-csv.wasm application/wasm/qipok.wasm: ZIG_WASM_MAX_MEMORY = 268435456
application/wasm/qip-content-interpreter.wasm application/wasm/qip-interpret-memory-page-writes-csv.wasm application/wasm/qipok.wasm: application/wasm/%.wasm: application/wasm/%.zig application/wasm/lib/content-interpreter-request.zig application/wasm/lib/wasm-interpreter.zig
	$(ZIG_ENV) zig build-exe $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) --dep wasm_interpreter --dep content_interpreter_request -Mroot=$< --dep wasm_interpreter -Mcontent_interpreter_request=application/wasm/lib/content-interpreter-request.zig -Mwasm_interpreter=application/wasm/lib/wasm-interpreter.zig -femit-bin=$@

application/wasm/qip-content-interpreter-odin.wasm: ODIN_WASM_MAX_MEMORY = 217055232
application/wasm/qip-content-interpreter-odin.wasm: application/wasm/qip-content-interpreter-odin.odin
	odin build $< -file -target:freestanding_wasm32 -no-entry-point -no-bounds-check -o:speed -strict-target-features -target-features:simd128,bulk-memory -extra-linker-flags:"-z stack-size=65536 --strip-all --max-memory=$(ODIN_WASM_MAX_MEMORY)" -out:$@

application/wasm/qip-recipe-to-wasm.wasm: ODIN_WASM_MAX_MEMORY = 33554432
application/wasm/qip-recipe-to-wasm.wasm: application/wasm/qip-recipe-to-wasm.odin
	odin build $< -file -target:freestanding_wasm32 -no-entry-point -no-bounds-check -o:speed -strict-target-features -target-features:simd128,bulk-memory -extra-linker-flags:"-z stack-size=65536 --strip-all --max-memory=$(ODIN_WASM_MAX_MEMORY)" -out:$@

application/wasm/qip-events-to-wasm.wasm: ODIN_WASM_MAX_MEMORY = 177274880
application/wasm/qip-events-to-wasm.wasm: application/wasm/qip-events-to-wasm.odin
	odin build $< -file -target:freestanding_wasm32 -no-entry-point -no-bounds-check -o:speed -strict-target-features -target-features:simd128,bulk-memory -extra-linker-flags:"-z stack-size=65536 --strip-all --max-memory=$(ODIN_WASM_MAX_MEMORY)" -out:$@

# A 768 MiB interpreter machine for WARC recipes' large memories, plus a
# 128 MiB site input, three 64 MiB archive buffers and the 32 MiB target body.
# qip-router-get, qip-router-get-body and qip-router-head are thin roots over
# lib/qip-router.zig. qip-router-warc also holds the 256 MiB whole-site archive.
QIP_ROUTER_ZIG_MODULES = --dep qip_router -Mroot=$< --dep wasm_interpreter --dep content_interpreter_request -Mqip_router=application/wasm/lib/qip-router.zig --dep wasm_interpreter -Mcontent_interpreter_request=application/wasm/lib/content-interpreter-request.zig -Mwasm_interpreter=application/wasm/lib/wasm-interpreter.zig
application/wasm/qip-router-get.wasm application/wasm/qip-router-get-body.wasm application/wasm/qip-router-head.wasm application/wasm/qip-router-warc.wasm: ZIG_WASM_MAX_MEMORY = 2147483648
# A whole-site build is all interpreter dispatch, so qip-router-warc trades size
# for speed: ReleaseFast with SIMD builds this site in 77 s instead of 110 s.
application/wasm/qip-router-warc.wasm: ZIG_WASM_FLAGS = $(ZIG_WASM_SIMD_FLAGS)
application/wasm/qip-router-get.wasm application/wasm/qip-router-get-body.wasm application/wasm/qip-router-head.wasm application/wasm/qip-router-warc.wasm: application/wasm/%.wasm: application/wasm/%.zig application/wasm/lib/qip-router.zig application/wasm/lib/content-interpreter-request.zig application/wasm/lib/wasm-interpreter.zig
	$(ZIG_ENV) zig build-exe $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) $(QIP_ROUTER_ZIG_MODULES) -femit-bin=$@

# Interpreter memory, plus 32 tiles of per-byte counters and the KTX2 output.
application/wasm/qip-interpret-memory-thermal-ktx2.wasm: ZIG_WASM_MAX_MEMORY = 536870912
application/wasm/qip-interpret-memory-thermal-ktx2.wasm: application/wasm/qip-interpret-memory-thermal-ktx2.zig application/wasm/lib/content-interpreter-request.zig application/wasm/lib/wasm-interpreter.zig image/lib/ktx2-rgba8-srgb.zig
	$(ZIG_ENV) zig build-exe $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) --dep wasm_interpreter --dep content_interpreter_request --dep ktx2_rgba8_srgb -Mroot=$< --dep wasm_interpreter -Mcontent_interpreter_request=application/wasm/lib/content-interpreter-request.zig -Mwasm_interpreter=application/wasm/lib/wasm-interpreter.zig -Mktx2_rgba8_srgb=image/lib/ktx2-rgba8-srgb.zig -femit-bin=$@

test/fixtures/wasm-debugger-bulk-memory.wasm: test/fixtures/wasm-debugger-bulk-memory.wat
	wat2wasm $< -o $@

test/fixtures/wasm-debugger-call-indirect.wasm: test/fixtures/wasm-debugger-call-indirect.wat
	wat2wasm $< -o $@

test/fixtures/qip-content-interpreter-uniforms.wasm: test/fixtures/qip-content-interpreter-uniforms.wat
	wat2wasm $< -o $@

test/fixtures/qip-router-get-float-simd.wasm: test/fixtures/qip-router-get-float-simd.wat
	wat2wasm $< -o $@

test/fixtures/uniform-setter-suffix.wasm test/fixtures/uniform-setter-duplicate.wasm: test/fixtures/%.wasm: test/fixtures/%.wat
	wat2wasm $< -o $@

gui/cover-flow.wasm: gui/cover-flow.zig image/lib/ktx2-rgba8-srgb.zig text/lib/inter_display_latin_packed_paths.zig text/lib/inter_display_bold_latin_packed_paths.zig
	$(ZIG_ENV) zig build-exe $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) -mcpu=generic+simd128 --dep ktx2_rgba8_srgb --dep inter_regular --dep inter_bold -Mroot=$< -Mktx2_rgba8_srgb=image/lib/ktx2-rgba8-srgb.zig -Minter_regular=text/lib/inter_display_latin_packed_paths.zig -Minter_bold=text/lib/inter_display_bold_latin_packed_paths.zig -femit-bin=$@

gui/god-rays-optimized.wasm: gui/god-rays-optimized.zig image/lib/ktx2-rgba8-srgb.zig
	$(ZIG_ENV) zig build-exe $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) --dep ktx2_rgba8_srgb -Mroot=$< -Mktx2_rgba8_srgb=image/lib/ktx2-rgba8-srgb.zig -femit-bin=$@

gui/tic-tac-toe-sun-moon.wasm: gui/tic-tac-toe-sun-moon.zig image/lib/ktx2-rgba8-srgb.zig
	$(ZIG_ENV) zig build-exe $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) --dep ktx2_rgba8_srgb -Mroot=$< -Mktx2_rgba8_srgb=image/lib/ktx2-rgba8-srgb.zig -femit-bin=$@

gui/highway-chase.wasm: ZIG_WASM_MAX_MEMORY = 2097152
gui/rotunda.wasm: ZIG_WASM_MAX_MEMORY = 4194304
# Both renderers' level data, including the polygon BSP built on first use.
gui/colosseum.wasm: ZIG_WASM_MAX_MEMORY = 16777216
# The craft's and the bay's polygon BSPs.
gui/hovercraftsman.wasm: ZIG_WASM_MAX_MEMORY = 8388608
# The persistent RGB float framebuffer (6.5 MB) and the KTX2 output (2.2 MB).
gui/flurry.wasm: ZIG_WASM_MAX_MEMORY = 16777216
gui/colosseum.wasm gui/highway-chase.wasm gui/hovercraftsman.wasm gui/rotunda.wasm gui/side-scroller-platformer.wasm: gui/%.wasm: gui/%.zig image/lib/ktx2-rgba8-srgb.zig
	$(ZIG_ENV) zig build-exe $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) --dep ktx2_rgba8_srgb -Mroot=$< -Mktx2_rgba8_srgb=image/lib/ktx2-rgba8-srgb.zig -femit-bin=$@

gui/gameboy-camera.wasm gui/liars-dice.wasm gui/macos9-desktop.wasm gui/macosx-leopard-desktop.wasm gui/org_planner.wasm gui/peon-gold.wasm gui/vertical-shooter.wasm gui/windows95-desktop.wasm: gui/%.wasm: gui/%.zig image/lib/ktx2-rgba8-srgb.zig
	$(ZIG_ENV) zig build-exe $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) --dep ktx2_rgba8_srgb -Mroot=$< -Mktx2_rgba8_srgb=image/lib/ktx2-rgba8-srgb.zig -femit-bin=$@

# The SQLite Explorer reads databases with the shared vnd.sqlite3 reader and
# draws cells in JetBrains Mono and labels in Inter.
SQLITE_EXPLORER_MODULES = -Mktx2_rgba8_srgb=image/lib/ktx2-rgba8-srgb.zig -Msqlite=application/vnd.sqlite3/lib/sqlite.zig -Mjetbrains_mono=text/lib/jetbrains_mono_2_304_regular_latin_paths.zig -Minter_regular=text/lib/inter_display_latin_paths.zig
gui/sqlite-explorer.wasm: gui/sqlite-explorer.zig application/vnd.sqlite3/lib/sqlite.zig image/lib/ktx2-rgba8-srgb.zig text/lib/inter_display_latin_paths.zig text/lib/jetbrains_mono_2_304_regular_latin_paths.zig
	$(ZIG_ENV) zig build-exe $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) --dep ktx2_rgba8_srgb --dep sqlite --dep jetbrains_mono --dep inter_regular -Mroot=gui/sqlite-explorer.zig $(SQLITE_EXPLORER_MODULES) -femit-bin=$@

# TextEdit rasterizes JetBrains Mono for the document and Inter for the window,
# and draws Mac OS X 10.4 Tiger's window buttons from gui/assets.
TEXTEDIT_MODULES = -Mktx2_rgba8_srgb=image/lib/ktx2-rgba8-srgb.zig -Minter_regular=text/lib/inter_display_latin_paths.zig -Mjetbrains_mono=text/lib/jetbrains_mono_2_304_regular_latin_paths.zig
gui/textedit.wasm: gui/textedit.zig gui/assets/textedit-tiger-buttons.zig image/lib/ktx2-rgba8-srgb.zig text/lib/inter_display_latin_paths.zig text/lib/jetbrains_mono_2_304_regular_latin_paths.zig
	$(ZIG_ENV) zig build-exe $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) --dep ktx2_rgba8_srgb --dep inter_regular --dep jetbrains_mono -Mroot=gui/textedit.zig $(TEXTEDIT_MODULES) -femit-bin=$@

# The spreadsheet draws its 2x frame (4 MB) with Inter Display regular and
# bold outlines, and keeps twelve undo and twelve redo snapshots of the sheet.
SPREADSHEET_MODULES = -Mktx2_rgba8_srgb=image/lib/ktx2-rgba8-srgb.zig -Minter_regular=text/lib/inter_display_latin_paths.zig -Minter_bold=text/lib/inter_display_bold_latin_paths.zig
gui/spreadsheet.wasm: ZIG_WASM_MAX_MEMORY = 16777216
gui/spreadsheet.wasm: gui/spreadsheet.zig image/lib/ktx2-rgba8-srgb.zig text/lib/inter_display_latin_paths.zig text/lib/inter_display_bold_latin_paths.zig
	$(ZIG_ENV) zig build-exe $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) --dep ktx2_rgba8_srgb --dep inter_regular --dep inter_bold -Mroot=gui/spreadsheet.zig $(SPREADSHEET_MODULES) -femit-bin=$@

# The same spreadsheet written as SVG. It only needs the Inter metrics, so the
# glyph outlines and the KTX2 writer are left out of the build.
gui/spreadsheet-svg.wasm: ZIG_WASM_MAX_MEMORY = 8388608
gui/spreadsheet-svg.wasm: gui/spreadsheet-svg.zig gui/spreadsheet.zig text/lib/inter_display_latin_paths.zig text/lib/inter_display_bold_latin_paths.zig
	$(ZIG_ENV) zig build-exe $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) --dep inter_regular --dep inter_bold -Mroot=gui/spreadsheet-svg.zig -Minter_regular=text/lib/inter_display_latin_paths.zig -Minter_bold=text/lib/inter_display_bold_latin_paths.zig -femit-bin=$@

# These GUI components draw their text from Inter Display outlines.
GUI_INTER_MODULES = -Mktx2_rgba8_srgb=image/lib/ktx2-rgba8-srgb.zig -Minter_regular=text/lib/inter_display_latin_paths.zig
gui/mandelbrot.wasm: gui/mandelbrot.zig image/lib/ktx2-rgba8-srgb.zig text/lib/inter_display_latin_paths.zig
	$(ZIG_ENV) zig build-exe $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) --dep ktx2_rgba8_srgb --dep inter_regular -Mroot=gui/mandelbrot.zig $(GUI_INTER_MODULES) -femit-bin=$@

gui/ps2-menu.wasm gui/xbox-dashboard.wasm: gui/%.wasm: gui/%.zig image/lib/ktx2-rgba8-srgb.zig text/lib/inter_display_latin_paths.zig
	$(ZIG_ENV) zig build-exe $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) --dep ktx2_rgba8_srgb --dep inter_regular -Mroot=$< $(GUI_INTER_MODULES) -femit-bin=$@

gui/browser-security.wasm gui/calculator.wasm gui/chronograph.wasm gui/dock-magnification.wasm gui/flurry.wasm gui/formula-1-map.wasm gui/gif-player.wasm gui/god-rays.wasm gui/graph-calculator.wasm gui/ieee-754-floats.wasm gui/layout-systems.wasm gui/macintosh-1bit.wasm gui/moon-phases.wasm gui/openai-anthropic-arr.wasm gui/page-load-waterfall.wasm gui/paint.wasm gui/perlin-noise.wasm gui/photo-light-table.wasm gui/render-counts.wasm gui/shadow-rendering.wasm gui/shutterstock-earnings.wasm gui/snake.wasm gui/sudoku.wasm gui/tetris.wasm gui/tile-world-12x12.wasm gui/web-mechanics.wasm gui/webos-card-view.wasm: gui/%.wasm: gui/%.zig image/lib/ktx2-rgba8-srgb.zig
	$(ZIG_ENV) zig build-exe $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) --dep ktx2_rgba8_srgb $(if $(filter gui/chronograph.wasm,$@),--dep ktx2_rgba32float_display_p3_linear) -Mroot=$< -Mktx2_rgba8_srgb=image/lib/ktx2-rgba8-srgb.zig $(if $(filter gui/chronograph.wasm,$@),-Mktx2_rgba32float_display_p3_linear=image/lib/ktx2-rgba32float-display-p3-linear.zig) -femit-bin=$@

gui/chronograph.wasm: gui/assets/inter_display_bold_chronograph_digits.zig image/lib/ktx2-rgba32float-display-p3-linear.zig
# 720x720 tilted frames are shaded per pixel; ReleaseFast with SIMD keeps drags near 30 fps.
gui/chronograph.wasm: ZIG_WASM_FLAGS := $(ZIG_WASM_SIMD_FLAGS)
gui/openai-anthropic-arr.wasm: gui/assets/inter_display_chart_ascii.zig

application/wasm/wasm-strict-profile.wasm: ZIG_WASM_MAX_MEMORY = 20971520
application/wasm/wasm-strict-profile.wasm: application/wasm/wasm-strict-profile.zig application/wasm/lib/wasm-reader.zig
	$(ZIG_ENV) zig build-exe $< $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) -femit-bin=$@

application/wasm/wasm-straight-line-oracles.wasm: ZIG_WASM_MAX_MEMORY = 16777216
application/wasm/wasm-straight-line-oracles.wasm: application/wasm/wasm-straight-line-oracles.zig application/wasm/lib/wasm-reader.zig
	$(ZIG_ENV) zig build-exe $< $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) -femit-bin=$@

application/wasm/wasm-read-input-content-type.wasm: ZIG_WASM_MAX_MEMORY = 16777216
application/wasm/wasm-read-input-content-type.wasm: application/wasm/wasm-read-input-content-type.zig application/wasm/lib/wasm-reader.zig
	$(ZIG_ENV) zig build-exe $< $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) -femit-bin=$@

application/wasm/wasm-validate-core-1.0.wasm: ZIG_WASM_MAX_MEMORY = 25165824
# Keep bulk-memory lowering for copies, but do not emit sign-extension opcodes.
application/wasm/wasm-validate-core-1.0.wasm: application/wasm/wasm-validate-core-1.0.zig
	$(ZIG_ENV) zig build-exe $< $(ZIG_WASM_FLAGS) -mcpu=generic-sign_ext --max-memory=$(ZIG_WASM_MAX_MEMORY) -femit-bin=$@

CORE2_VALIDATOR_DIR := application/wasm/wasm-validate-core-2.0
CORE2_VALIDATOR_DEPS := $(shell find $(CORE2_VALIDATOR_DIR) third_party/rust/wasmparser-0.252.0 third_party/rust/bitflags-2.13.0 -type f)
application/wasm/wasm-validate-core-2.0.wasm: $(CORE2_VALIDATOR_DEPS)
	cd $(CORE2_VALIDATOR_DIR) && CARGO_TARGET_DIR=$(RUST_WASM_TARGET_DIR) cargo build --release --locked --offline --target wasm32-unknown-unknown $(RUST_WASM_CARGO_FLAGS)
	cp $(RUST_WASM_TARGET_DIR)/wasm32-unknown-unknown/release/qip-wasm-validate-core-2.wasm $@

JXL_DECODER_DIR := image/jxl/jxl-to-ktx2-r8g8b8a8-srgb
JXL_DECODER_CRATES := jxl-0.7.4 jxl_simd-0.7.4 jxl_transforms-0.7.4 jxl_macros-0.7.4 array-init-2.1.0 byteorder-1.5.0 num-derive-0.4.2 num-traits-0.2.19 thiserror-2.0.21 thiserror-impl-2.0.21 proc-macro2-1.0.107 quote-1.0.47 syn-2.0.119 syn-3.0.6 unicode-ident-1.0.26 autocfg-1.5.1
JXL_DECODER_DEPS := $(shell find $(JXL_DECODER_DIR) -path $(JXL_DECODER_DIR)/target -prune -o -type f -print) $(shell find $(addprefix third_party/rust/,$(JXL_DECODER_CRATES)) -type f)
# jxl-rs needs Rust 1.89 or later with the wasm32-unknown-unknown target.
image/jxl/jxl-to-ktx2-r8g8b8a8-srgb.wasm: $(JXL_DECODER_DEPS)
	cd $(JXL_DECODER_DIR) && CARGO_TARGET_DIR=$(RUST_WASM_TARGET_DIR) cargo build --release --locked --offline --target wasm32-unknown-unknown $(RUST_WASM_CARGO_FLAGS)
	cp $(RUST_WASM_TARGET_DIR)/wasm32-unknown-unknown/release/qip-jxl-to-ktx2-r8g8b8a8-srgb.wasm $@

application/wasm/wasm-bounded-loops.wasm: ZIG_WASM_MAX_MEMORY = 25165824
application/wasm/wasm-bounded-loops.wasm: application/wasm/wasm-bounded-loops.zig application/wasm/lib/loop-evidence.zig application/wasm/lib/wasm-reader.zig
	$(ZIG_ENV) zig build-exe $< $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) -femit-bin=$@

application/wasm/wasm-max-loop-iterations-csv.wasm: ZIG_WASM_MAX_MEMORY = 58720256
application/wasm/wasm-max-loop-iterations-csv.wasm: application/wasm/wasm-max-loop-iterations-csv.zig application/wasm/lib/loop-evidence.zig application/wasm/lib/wasm-reader.zig
	$(ZIG_ENV) zig build-exe $< $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) -femit-bin=$@

application/wasm/wasm-bounded-output.wasm: ZIG_WASM_MAX_MEMORY = 20971520
application/wasm/wasm-bounded-output.wasm: application/wasm/wasm-bounded-output.zig application/wasm/lib/wasm-reader.zig
	$(ZIG_ENV) zig build-exe $< $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) -femit-bin=$@

application/wasm/wasm-memory-resumable.wasm: ZIG_WASM_MAX_MEMORY = 12582912
application/wasm/wasm-memory-resumable.wasm: application/wasm/wasm-memory-resumable.zig application/wasm/lib/wasm-reader.zig
	$(ZIG_ENV) zig build-exe $< $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) -femit-bin=$@

application/wasm/wasm-counts.wasm: ZIG_WASM_MAX_MEMORY = 12582912
application/wasm/wasm-counts.wasm: application/wasm/wasm-counts.zig application/wasm/lib/wasm-counts.zig application/wasm/lib/wasm-reader.zig
	$(ZIG_ENV) zig build-exe $< $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) -femit-bin=$@

application/wasm/render-cyclomatic-complexity.wasm: ZIG_WASM_MAX_MEMORY = 12582912
application/wasm/render-cyclomatic-complexity.wasm: application/wasm/render-cyclomatic-complexity.zig application/wasm/lib/wasm-reader.zig
	$(ZIG_ENV) zig build-exe $< $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) -femit-bin=$@

application/wasm/wasm-nontrapping-divides.wasm: ZIG_WASM_MAX_MEMORY = 25165824
application/wasm/wasm-nontrapping-divides.wasm: application/wasm/wasm-nontrapping-divides.zig application/wasm/lib/wasm-reader.zig
	$(ZIG_ENV) zig build-exe $< $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) -femit-bin=$@

application/wasm/wasm-to-js.wasm: application/wasm/wasm-to-js.zig
	$(ZIG_ENV) zig build-exe $< $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) -femit-bin=$@

text/csv/content-recipe-to-browser-javascript.wasm: ZIG_WASM_MAX_MEMORY = 2097152
text/csv/content-recipe-to-python.wasm: ZIG_WASM_MAX_MEMORY = 2097152
text/csv/content-recipe-to-browser-javascript.wasm text/csv/content-recipe-to-python.wasm: text/csv/lib/content-recipe.zig

font/ttf/ttf-to-svg-paths-csv.wasm font/ttf/ttf-to-svg-path-defs.wasm: font/ttf/lib/ttf.zig font/ttf/lib/path-output.zig

text/tldraw-draw-font-metrics-csv.wasm: text/tldraw-draw-font-metrics-csv.zig text/lib/tldraw_draw_shantell_sans_informal_regular_metrics.zig

text/tldraw-draw-font-metrics-csv-compact.wasm: text/tldraw-draw-font-metrics-csv-compact.zig text/lib/tldraw_draw_shantell_sans_informal_regular_compact_metrics.zig

text/tldraw-draw-font-metrics-csv-packed.wasm: text/tldraw-draw-font-metrics-csv-packed.zig text/lib/tldraw_draw_shantell_sans_informal_regular_packed_metrics.zig

text/tldraw-draw-bold-font-metrics-csv.wasm: text/tldraw-draw-bold-font-metrics-csv.zig text/lib/tldraw_draw_shantell_sans_informal_bold_packed_metrics.zig

text/tldraw-mono-font-metrics-csv.wasm: text/tldraw-mono-font-metrics-csv.zig text/lib/tldraw_mono_ibm_plex_mono_medium_metrics.zig

text/text-to-og-image-svg-dejavu-sans-mono.wasm: text/dejavu_sans_mono_56_latin1_paths.zig text/dejavu_sans_mono_bold_56_latin1_paths.zig

text/text-to-path-svg-dejavu-sans-mono-bold.wasm: text/dejavu_sans_mono_bold_paths.zig

text/text-to-path-svg-dejavu-sans-mono.wasm: text/dejavu_sans_mono_paths.zig

text/text-to-og-image-svg-inter.wasm: text/lib/inter_display_latin_paths.zig text/lib/inter_display_bold_latin_paths.zig

text/text-to-svg-inter.wasm: text/text-to-og-image-svg-inter.zig text/lib/inter_display_latin_paths.zig text/lib/inter_display_bold_latin_paths.zig

text/text-to-svg-inter-packed.wasm: text/text-to-og-image-svg-inter.zig text/lib/inter_display_latin_packed_paths.zig text/lib/inter_display_bold_latin_packed_paths.zig

text/text-to-svg-jetbrains-mono-v2.304.wasm: text/text-to-og-image-svg-inter.zig text/lib/jetbrains_mono_2_304_regular_latin_paths.zig text/lib/jetbrains_mono_2_304_bold_latin_paths.zig

text/strip-ansi-sgr.wasm text/ansi-sgr-to-html.wasm text/ansi-sgr-to-svg.wasm: text/lib/ansi-sgr.zig

text/text-to-og-image-dejavu-sans-mono-ktx2-r8g8b8a8-srgb.wasm: text/text-to-og-image-dejavu-sans-mono-ktx2-r8g8b8a8-srgb.zig text/text-to-og-image-dejavu-sans-mono.zig text/dejavu_sans_mono_56_latin1_bitmap.zig image/lib/ktx2-rgba8-srgb.zig
	$(ZIG_ENV) zig build-exe $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) --dep ktx2_rgba8_srgb -Mroot=$< -Mktx2_rgba8_srgb=image/lib/ktx2-rgba8-srgb.zig -femit-bin=$@

application/wasm/qip-component-to-c.wasm: ZIG_WASM_MAX_MEMORY = 41943040
application/wasm/qip-component-to-c.wasm: application/wasm/qip-component-to-c.zig
	$(ZIG_ENV) zig build-exe $< $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) -femit-bin=$@

application/wasm/qip-component-to-zig.wasm: ZIG_WASM_MAX_MEMORY = 41943040
application/wasm/qip-component-to-zig.wasm: application/wasm/qip-component-to-zig.zig
	$(ZIG_ENV) zig build-exe $< $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) -femit-bin=$@

# Written in Odin. Bounds checks stay on because the translator parses
# untrusted modules: a bug traps instead of emitting wrong code.
application/wasm/qip-component-to-odin.wasm: ODIN_WASM_MAX_MEMORY = 41943040
application/wasm/qip-component-to-odin.wasm: application/wasm/qip-component-to-odin.odin
	odin build $< -file -target:freestanding_wasm32 -no-entry-point -o:size -extra-linker-flags:"-z stack-size=1048576 --max-memory=$(ODIN_WASM_MAX_MEMORY)" -out:$@

application/wasm/qip-component-to-swift.wasm: ZIG_WASM_MAX_MEMORY = 41943040
application/wasm/qip-component-to-swift.wasm: application/wasm/qip-component-to-swift.zig
	$(ZIG_ENV) zig build-exe $< $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) -femit-bin=$@

bytes/bytes-to-sha256.wasm: ZIG_WASM_MAX_MEMORY = 20971520
bytes/bytes-to-sri-sha256.wasm: ZIG_WASM_MAX_MEMORY = 20971520
bytes/bytes-to-sri-sha384.wasm: ZIG_WASM_MAX_MEMORY = 20971520
bytes/bytes-to-sri-sha512.wasm: ZIG_WASM_MAX_MEMORY = 20971520
# 64 MiB input buffer, XORed in place, plus data and stack.
bytes/xor.wasm: ZIG_WASM_MAX_MEMORY = 75497472

text/javascript/js-to-bmp.wasm: text/javascript/js-to-bmp.c
	$(ZIG_ENV) zig cc $< -target wasm32-freestanding -nostdlib -Wl,--no-entry $(WASM_STACK_FLAG) -Wl,--max-memory=$(ZIG_WASM_MAX_MEMORY) -Wl,--export=render -Wl,--export=input_ptr -Wl,--export=input_utf8_cap -Wl,--export=output_bytes_cap -Oz -o $@

text/javascript/js-to-ktx2-r8g8b8a8-srgb.wasm: text/javascript/js-to-bmp.c text/lib/raster-output.h text/lib/string.h image/lib/ktx2-rgba8-srgb.h
	$(ZIG_ENV) zig cc $< -I text/lib -DQIP_TEXT_OUTPUT_KTX2 -target wasm32-freestanding -nostdlib -Wl,--no-entry $(WASM_STACK_FLAG) -Wl,--max-memory=$(ZIG_WASM_MAX_MEMORY) -Wl,--export=render -Wl,--export=input_ptr -Wl,--export=input_utf8_cap -Wl,--export=output_bytes_cap -Oz -o $@

text/x-c/c-to-bmp.wasm: text/x-c/c-to-bmp.c
	$(ZIG_ENV) zig cc $< -target wasm32-freestanding -nostdlib -Wl,--no-entry $(WASM_STACK_FLAG) -Wl,--max-memory=$(ZIG_WASM_MAX_MEMORY) -Wl,--export=render -Wl,--export=input_ptr -Wl,--export=input_utf8_cap -Wl,--export=output_bytes_cap -Oz -o $@

text/x-c/c-to-ktx2-r8g8b8a8-srgb.wasm: text/x-c/c-to-bmp.c text/lib/raster-output.h text/lib/string.h image/lib/ktx2-rgba8-srgb.h
	$(ZIG_ENV) zig cc $< -I text/lib -DQIP_TEXT_OUTPUT_KTX2 -target wasm32-freestanding -nostdlib -Wl,--no-entry $(WASM_STACK_FLAG) -Wl,--max-memory=$(ZIG_WASM_MAX_MEMORY) -Wl,--export=render -Wl,--export=input_ptr -Wl,--export=input_utf8_cap -Wl,--export=output_bytes_cap -Oz -o $@

recipes/text/markdown/80-html-page-wrap.wasm: recipes/text/markdown/styles.css recipes/text/markdown/header.html recipes/text/markdown/footer.html

text/html/html-add-highlight-stylesheet-night-owl.wasm: text/html/highlight-night-owl.css

recipes/text/markdown/15-html-code-syntax-highlight-wgsl.wasm: text/html/html-code-syntax-highlight-wgsl.wasm
	cp $< $@

recipes/text/markdown/16-html-code-syntax-highlight-rust.wasm: text/html/html-code-syntax-highlight-rust.wasm
	cp $< $@

recipes/text/markdown/17-html-code-syntax-highlight-go.wasm: text/html/html-code-syntax-highlight-go.wasm
	cp $< $@

recipes/text/markdown/18-html-code-syntax-highlight-ruby.wasm: text/html/html-code-syntax-highlight-ruby.wasm
	cp $< $@

recipes/text/markdown/19-html-code-syntax-highlight-swift.wasm: text/html/html-code-syntax-highlight-swift.wasm
	cp $< $@

recipes/text/markdown/29-add-highlight-stylesheet-night-owl.wasm: text/html/html-add-highlight-stylesheet-night-owl.wasm
	cp $< $@

recipes/text/markdown/28-html-code-syntax-highlight-css.wasm: text/html/html-code-syntax-highlight-css.wasm
	cp $< $@

recipes/text/markdown/23-html-code-syntax-highlight-tsx.wasm: text/html/html-code-syntax-highlight-tsx.wasm
	cp $< $@

text/markdown/commonmark.0.31.2.wasm text/markdown/gfm-commonmark.0.31.2.wasm: text/markdown/lib/commonmark.zig text/markdown/lib/html5-entities-table.zig text/markdown/lib/unicode-17-casefold-tables.zig

text/markdown/markdown-basic.wasm: recipes/text/markdown/10-markdown-basic.wasm
	cp $< $@

text/html/html-page-wrap.wasm: recipes/text/markdown/80-html-page-wrap.wasm
	cp $< $@

application/warc/warc-apply-main-layout.wasm: recipes/application/warc/20-apply-main-layout.wasm
	cp $< $@

application/warc/warc-check-broken-links.wasm: ZIG_WASM_MAX_MEMORY = 167772160
application/warc/warc-check-csp.wasm: ZIG_WASM_MAX_MEMORY = 167772160
application/warc/warc-counts.wasm: ZIG_WASM_MAX_MEMORY = 142606336
application/warc/warc-extract-broken-links.wasm: ZIG_WASM_MAX_MEMORY = 335544320
text/html/x-post-from-html.wasm: ZIG_WASM_MAX_MEMORY = 5242880
application/json/x-post-to-svg.wasm: ZIG_WASM_MAX_MEMORY = 12582912
application/json/x-post-image-urls.wasm: ZIG_WASM_MAX_MEMORY = 8388608
multipart/related/x-post-to-svg-inter-paths.wasm: ZIG_WASM_MAX_MEMORY = 25165824
multipart/related/x-post-to-svg-chirp-paths.wasm: ZIG_WASM_MAX_MEMORY = 25165824
application/warc/warc-check-broken-module-imports.wasm: ZIG_WASM_MAX_MEMORY = 167772160
application/warc/warc-to-static-tar-no-trailing-slash.wasm: ZIG_WASM_MAX_MEMORY = 335544320
application/warc/warc-to-render-yaml.wasm: ZIG_WASM_MAX_MEMORY = 150994944
application/x-tar/tar-to-zip.wasm: ZIG_WASM_MAX_MEMORY = 402653184
application/x-tar/tar-to-zip.wasm: application/x-tar/tar-to-zip.zig bytes/lib/deflate.zig bytes/lib/inflate.zig
	$(ZIG_ENV) zig build-exe -target wasm32-freestanding -O ReleaseFast -fstrip -fno-entry -rdynamic --max-memory=$(ZIG_WASM_MAX_MEMORY) --dep deflate -Mroot=$< -Mdeflate=bytes/lib/deflate.zig -femit-bin=$@
application/x-tar/recipes-tar-to-csv.wasm: ZIG_WASM_MAX_MEMORY = 150994944
application/x-tar/tar-to-sha256sums.wasm: ZIG_WASM_MAX_MEMORY = 184549376
application/xml/xml-must-be-well-formed.wasm: ZIG_WASM_MAX_MEMORY = 12582912
# Nesting is walked with fixed stacks, not recursion, so the default Wasm
# stack is enough; the memory ceiling covers the input, arena and scratch.
application/json/json-schema-2020-12-must-be-valid.wasm: ZIG_WASM_MAX_MEMORY = 83886080
application/json/json-schema-2020-12-must-be-valid.wasm: application/json/lib/json-schema-2020-12.zig application/json/lib/json-schema-unicode-letter.zig $(wildcard application/json/lib/json-schema-2020-12/*.json)
# json-schema-to-wasm embeds the runtime that every module it generates is
# built from; the runtime's buffers (tape, unescaped strings, program) set
# the generated modules' memory.
JSON_SCHEMA_LIBS := application/json/lib/json-schema-2020-12.zig application/json/lib/json-schema-program.zig application/json/lib/json-schema-unicode-letter.zig $(wildcard application/json/lib/json-schema-2020-12/*.json)
application/json/lib/json-schema-runtime.wasm: ZIG_WASM_MAX_MEMORY = 100663296
application/json/lib/json-schema-runtime.wasm: ZIG_WASM_FLAGS += --stack 4194304
application/json/lib/json-schema-runtime.wasm: $(JSON_SCHEMA_LIBS)
application/json/json-schema-to-wasm.wasm: ZIG_WASM_MAX_MEMORY = 134217728
application/json/json-schema-to-wasm.wasm: ZIG_WASM_FLAGS += --stack 4194304
application/json/json-schema-to-wasm.wasm: application/json/lib/json-schema-runtime.wasm $(JSON_SCHEMA_LIBS)
application/x-tar/recipes-tar-to-node-tar.wasm: ZIG_WASM_MAX_MEMORY = 335544320
application/x-tar/recipes-tar-to-csv.wasm application/x-tar/recipes-tar-to-node-tar.wasm: application/x-tar/%.wasm: application/x-tar/%.zig application/x-tar/lib/recipe-book.zig application/wasm/lib/wasm-reader.zig
	$(ZIG_ENV) zig build-exe $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) --dep wasm_reader -Mroot=$< -Mwasm_reader=application/wasm/lib/wasm-reader.zig -femit-bin=$@
application/zip/zip-to-tar.wasm: ZIG_WASM_MAX_MEMORY = 335544320
application/zip/zip-to-tar.wasm: application/zip/zip-to-tar.zig application/zip/lib/zip.zig bytes/lib/inflate.zig bytes/lib/deflate.zig
	$(ZIG_ENV) zig build-exe -target wasm32-freestanding -O ReleaseFast -fstrip -fno-entry -rdynamic --max-memory=$(ZIG_WASM_MAX_MEMORY) --dep inflate -Mroot=$< -Minflate=bytes/lib/inflate.zig -femit-bin=$@
application/zip/zip-list-entries-csv.wasm application/zip/zip-list-files-csv.wasm application/zip/zip-extract-file.wasm: ZIG_WASM_MAX_MEMORY = 335544320
application/zip/zip-list-entries-csv.wasm application/zip/zip-list-files-csv.wasm application/zip/zip-extract-file.wasm: application/zip/%.wasm: application/zip/%.zig application/zip/lib/zip.zig application/zip/lib/list-csv.zig bytes/lib/inflate.zig bytes/lib/deflate.zig
	$(ZIG_ENV) zig build-exe -target wasm32-freestanding -O ReleaseFast -fstrip -fno-entry -rdynamic --max-memory=$(ZIG_WASM_MAX_MEMORY) --dep inflate -Mroot=$< -Minflate=bytes/lib/inflate.zig -femit-bin=$@
application/tzif/tzif-transitions-csv.wasm: ZIG_WASM_MAX_MEMORY = 9437184
# The decoder's output buffer holds the proven worst case for a 65535-byte
# message. Neither module has memory.grow, so the maximum is the initial size.
application/dns-message/dns-message-to-text.wasm: ZIG_WASM_MAX_MEMORY = 34734080
application/dns-message/dns-query-to-dns-message.wasm: ZIG_WASM_MAX_MEMORY = 1114112
application/dns-message/dns-message-to-text.wasm application/dns-message/dns-query-to-dns-message.wasm: application/dns-message/lib/dns.zig
# Fixed compute IR and packetization scratch require 36 Wasm pages.
text/wgsl/wgsl-to-wasm.wasm: ZIG_WASM_MAX_MEMORY = 2490368

# 1 MiB input, 2 MiB output and code buffers, an 8 MiB token table so the
# text is lexed once, name and type tables, and nesting and locals tables
# sized so that no 1 MiB input can fill them.
text/wat/wat-to-wasm.wasm: ZIG_WASM_MAX_MEMORY = 27262976
application/warc/warc-add-open-graph-image-meta.wasm: ZIG_WASM_MAX_MEMORY = 671088640
application/warc/warc-add-custom-element-scripts.wasm: ZIG_WASM_MAX_MEMORY = 671088640
application/warc/warc-text-uri-list-to-redirect.wasm: ZIG_WASM_MAX_MEMORY = 671088640
application/warc/warc-add-open-graph-image-inter-png.wasm: ZIG_WASM_MAX_MEMORY = 671088640
application/warc/warc-add-open-graph-image-inter-png.wasm: application/warc/warc-add-open-graph-image-inter-png.zig application/warc/lib/warc.zig bytes/lib/deflate.zig bytes/lib/inflate.zig text/lib/inter_display_latin_packed_paths.zig text/lib/inter_display_bold_latin_packed_paths.zig
	$(ZIG_ENV) zig build-exe $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) --dep deflate --dep inter_regular --dep inter_bold -Mroot=$< -Mdeflate=bytes/lib/deflate.zig -Minter_regular=text/lib/inter_display_latin_packed_paths.zig -Minter_bold=text/lib/inter_display_bold_latin_packed_paths.zig -femit-bin=$@
application/warc/warc-add-open-graph-image-meta.wasm application/warc/warc-add-custom-element-scripts.wasm application/warc/warc-extract-broken-links.wasm application/warc/warc-text-uri-list-to-redirect.wasm: application/warc/lib/warc.zig
recipes/application/warc/15-add-html-data-path.wasm: ZIG_WASM_MAX_MEMORY = 671088640
recipes/application/warc/20-apply-main-layout.wasm: ZIG_WASM_MAX_MEMORY = 671088640
recipes/application/warc/25-add-content-size.wasm: ZIG_WASM_MAX_MEMORY = 671088640
recipes/application/warc/30-add-sitemap-xml.wasm: ZIG_WASM_MAX_MEMORY = 671088640
recipes/application/warc/35-add-search-index.wasm: ZIG_WASM_MAX_MEMORY = 671088640
recipes/application/warc/40-add-wasm-anchor-type.wasm: ZIG_WASM_MAX_MEMORY = 671088640
recipes/application/warc/45-add-components-atom.wasm: ZIG_WASM_MAX_MEMORY = 671088640
recipes/application/warc/50-add-content-security-policy.wasm: ZIG_WASM_MAX_MEMORY = 671088640
recipes/application/warc/15-add-html-data-path.wasm recipes/application/warc/20-apply-main-layout.wasm recipes/application/warc/25-add-content-size.wasm recipes/application/warc/30-add-sitemap-xml.wasm recipes/application/warc/35-add-search-index.wasm recipes/application/warc/45-add-components-atom.wasm recipes/application/warc/50-add-content-security-policy.wasm: recipes/application/warc/lib/warc.zig
# Site WARC recipes scan whole archives. SIMD lets indexOfScalarPos test 16 bytes
# per loop iteration, so this makes `qip router warc` several times faster.
application/warc/warc-add-open-graph-image-meta.wasm application/warc/warc-add-open-graph-image-inter-png.wasm application/warc/warc-add-custom-element-scripts.wasm application/warc/warc-text-uri-list-to-redirect.wasm recipes/application/warc/15-add-html-data-path.wasm recipes/application/warc/20-apply-main-layout.wasm recipes/application/warc/25-add-content-size.wasm recipes/application/warc/30-add-sitemap-xml.wasm recipes/application/warc/35-add-search-index.wasm recipes/application/warc/40-add-wasm-anchor-type.wasm recipes/application/warc/45-add-components-atom.wasm recipes/application/warc/50-add-content-security-policy.wasm: ZIG_WASM_FLAGS += -mcpu=generic+simd128
image/gif/gifsicle-optimize.wasm: ZIG_WASM_MAX_MEMORY = 167772160
image/bmp/bmp-rgb-metrics.wasm: ZIG_WASM_MAX_MEMORY = 142606336
multipart/form-data/form-data-to-tar.wasm: ZIG_WASM_MAX_MEMORY = 142606336
multipart/form-data/site-multipart-add-view-source.wasm: ZIG_WASM_MAX_MEMORY = 226492416
image/bmp/bmp-to-png.wasm: ZIG_WASM_MAX_MEMORY = 369098752
image/ktx2/ktx2-r8g8b8a8-or-b8g8r8a8-srgb-to-png.wasm: ZIG_WASM_MAX_MEMORY = 369098752
# Full 25 MP level-9 VP8L encoding needs a 1.25 GiB reclaiming arena in
# addition to its input and worst-case output buffers.
image/bmp/bmp-b8g8r8a8-srgb-to-webp-lossless.wasm: ZIG_WASM_MAX_MEMORY = 1610612736
image/ktx2/ktx2-r8g8b8a8-or-b8g8r8a8-srgb-to-webp-lossless.wasm: ZIG_WASM_MAX_MEMORY = 1610612736
# The module has no memory.grow instruction, so its maximum matches its initial
# memory. Transparent images exercise libwebp's VP8L alpha compressor.
image/bmp/bmp-b8g8r8a8-srgb-to-webp-lossy.wasm: ZIG_WASM_MAX_MEMORY = 1275068416
image/ktx2/ktx2-r8g8b8a8-srgb-to-webp-lossy.wasm: ZIG_WASM_MAX_MEMORY = 1275068416
# The opaque build has no VP8L alpha path and needs only the measured lossy VP8
# arena plus input, output, row scratch, stack, and code.
image/bmp/bmp-b8g8r8a8-srgb-to-webp-lossy-opaque.wasm: ZIG_WASM_MAX_MEMORY = 469762048
image/ktx2/ktx2-r8g8b8a8-or-b8g8r8a8-srgb-to-webp-lossy-opaque.wasm: ZIG_WASM_MAX_MEMORY = 469762048
image/bmp/bmp-b8g8r8a8-srgb-to-avif-lossy.wasm: ZIG_WASM_MAX_MEMORY = 1073741824
image/ktx2/ktx2-r8g8b8a8-or-b8g8r8a8-srgb-to-avif-lossy.wasm: ZIG_WASM_MAX_MEMORY = 1073741824
image/avif/avif-to-ktx2-r8g8b8a8-srgb.wasm: ZIG_WASM_MAX_MEMORY = 1073741824
# MozJPEG's trellis pass stores image-wide coefficient arrays. The 336 MiB
# arena supports the measured 25 MP 4:4:4 peak within 512 MiB fixed memory.
image/bmp/bmp-b8g8r8a8-srgb-to-jpeg-lossy.wasm: ZIG_WASM_MAX_MEMORY = 536870912
image/ktx2/ktx2-r8g8b8a8-or-b8g8r8a8-srgb-to-jpeg-lossy.wasm: ZIG_WASM_MAX_MEMORY = 536870912
# 1008 MiB of WAV input, which the MP3 overwrites as it is encoded, plus an
# 8 MiB arena for LAME (measured peak under 2 MiB), stack, and data.
audio/wav/wav-to-mp3-lossy.wasm: ZIG_WASM_MAX_MEMORY = 1073741824
image/webp/webp-to-bmp-b8g8r8a8-srgb.wasm: ZIG_WASM_MAX_MEMORY = 469762048
image/webp/webp-to-ktx2-r8g8b8a8-srgb.wasm: ZIG_WASM_MAX_MEMORY = 469762048
image/jp2/jp2-to-bmp-b8g8r8a8-srgb.wasm: ZIG_WASM_MAX_MEMORY = 671088640
image/png/png-to-bmp-b8g8r8a8-srgb.wasm: ZIG_WASM_MAX_MEMORY = 201326592
image/png/png-to-bmp-b8g8r8a8-srgb-simd.wasm: ZIG_WASM_MAX_MEMORY = 201326592
image/png/png-to-ktx2-r8g8b8a8-srgb.wasm: ZIG_WASM_MAX_MEMORY = 201326592
image/jpeg/jpeg-to-bmp-b8g8r8a8-srgb.wasm: ZIG_WASM_MAX_MEMORY = 268435456
# Progressive JPEG retains image-wide DCT coefficients. The fixed 336 MiB
# MozJPEG arena, input, output, stack, and code fit in this 512 MiB module.
image/jpeg/jpeg-to-ktx2-r8g8b8a8-srgb.wasm: ZIG_WASM_MAX_MEMORY = 536870912
# Experimental self-contained Zig progressive decoder. It retains quantized
# coefficients and renders two MCU rows at a time, avoiding full sample planes.
image/jpeg/jpeg-to-ktx2-r8g8b8a8-srgb-zig-progressive.wasm: ZIG_WASM_MAX_MEMORY = 402653184
image/bmp/bmp-b8g8r8a8-srgb-to-ktx2-rgba32float.wasm: ZIG_WASM_MAX_MEMORY = 536870912
image/ktx2/ktx2-rgba32float-to-bmp-b8g8r8a8-srgb.wasm: ZIG_WASM_MAX_MEMORY = 536870912
image/ktx2/ktx2-rgba32float-look-warm-fade.wasm: ZIG_WASM_MAX_MEMORY = 1073741824
image/ktx2/ktx2-rgba32float-color-blind-protan.wasm: ZIG_WASM_MAX_MEMORY = 1073741824
image/ktx2/ktx2-rgba32float-color-blind-deutan.wasm: ZIG_WASM_MAX_MEMORY = 1073741824
image/ktx2/ktx2-rgba32float-color-blind-tritan.wasm: ZIG_WASM_MAX_MEMORY = 1073741824
image/ktx2/ktx2-rgba32float-display-p3-linear-to-ktx2-rgba32float-display-p3.wasm: ZIG_WASM_MAX_MEMORY = 536870912
image/ktx2/ktx2-r8g8b8a8-srgb-resize-down-lanczos3.wasm: ZIG_WASM_MAX_MEMORY = 335544320
image/ktx2/ktx2-r8g8b8a8-srgb-resize-up-mitchell.wasm: ZIG_WASM_MAX_MEMORY = 335544320
image/ktx2/ktx2-r8g8b8a8-srgb-resize-down-lanczos3-simd.wasm: ZIG_WASM_MAX_MEMORY = 335544320
image/ktx2/ktx2-r8g8b8a8-srgb-resize-up-mitchell-simd.wasm: ZIG_WASM_MAX_MEMORY = 335544320
image/ktx2/ktx2-rgba32float-bt709-linear-resize-down-lanczos3.wasm: ZIG_WASM_MAX_MEMORY = 1073741824
image/ktx2/ktx2-rgba32float-bt709-linear-resize-up-mitchell.wasm: ZIG_WASM_MAX_MEMORY = 1073741824
image/ktx2/ktx2-rgba32float-bt709-linear-resize-down-lanczos3-simd.wasm: ZIG_WASM_MAX_MEMORY = 1073741824
image/ktx2/ktx2-rgba32float-bt709-linear-resize-up-mitchell-simd.wasm: ZIG_WASM_MAX_MEMORY = 1073741824
image/ktx2/ktx2-rgba32float-display-p3-linear-resize-down-lanczos3.wasm: ZIG_WASM_MAX_MEMORY = 1073741824
image/ktx2/ktx2-rgba32float-display-p3-linear-resize-up-mitchell.wasm: ZIG_WASM_MAX_MEMORY = 1073741824
image/ktx2/ktx2-rgba32float-display-p3-linear-resize-down-lanczos3-simd.wasm: ZIG_WASM_MAX_MEMORY = 1073741824
image/ktx2/ktx2-rgba32float-display-p3-linear-resize-up-mitchell-simd.wasm: ZIG_WASM_MAX_MEMORY = 1073741824
image/bmp/bmp-b8g8r8a8-srgb-to-ktx2-b8g8r8a8-srgb.wasm: ZIG_WASM_MAX_MEMORY = 268435456
image/ktx2/ktx2-b8g8r8a8-srgb-to-bmp-b8g8r8a8-srgb.wasm: ZIG_WASM_MAX_MEMORY = 268435456
image/bmp/bmp-b8g8r8a8-srgb-to-ktx2-r8g8b8a8-srgb.wasm: ZIG_WASM_MAX_MEMORY = 268435456
image/ktx2/ktx2-r8g8b8a8-srgb-to-bmp-b8g8r8a8-srgb.wasm: ZIG_WASM_MAX_MEMORY = 268435456
image/ktx2/ktx2-r8g8b8a8-srgb-to-kitty.wasm: ZIG_WASM_MAX_MEMORY = 268435456
image/ktx2/ktx2-r8g8b8a8-srgb-to-ktx2-rgba32float.wasm: ZIG_WASM_MAX_MEMORY = 536870912
image/ktx2/ktx2-rgba32float-to-ktx2-r8g8b8a8-srgb.wasm: ZIG_WASM_MAX_MEMORY = 536870912
image/bmp/bmp-b8g8r8a8-icc-to-srgb.wasm: LCMS_WASM_MAX_MEMORY = 536870912
image/svg+xml/svg-rasterize-to-bmp-b8g8r8a8-srgb.wasm: ZIG_WASM_MAX_MEMORY = 134217728
image/svg+xml/svg-rasterize-to-ktx2-r8g8b8a8-srgb.wasm: ZIG_WASM_MAX_MEMORY = 134217728
image/svg+xml/svg-rasterize-to-ktx2-r8g8b8a8-srgb-simd.wasm: ZIG_WASM_MAX_MEMORY = 536870912
image/svg+xml/svg-rasterize-to-ktx2-rgba32float-bt709-linear-simd.wasm: ZIG_WASM_MAX_MEMORY = 536870912
application/pdf/pdf-extract-images.wasm: ZIG_WASM_MAX_MEMORY = 335544320
application/pdf/pdf-extract-text.wasm: ZIG_WASM_MAX_MEMORY = 335544320
application/pdf/pdf-extract-images.wasm application/pdf/pdf-extract-text.wasm: application/pdf/%.wasm: application/pdf/%.zig bytes/lib/inflate.zig
	$(ZIG_ENV) zig build-exe -target wasm32-freestanding -O ReleaseSmall -fno-entry -rdynamic --max-memory=$(ZIG_WASM_MAX_MEMORY) --dep inflate -Mroot=$< -Minflate=bytes/lib/inflate.zig -femit-bin=$@

LIBWEBP_ROOT := third_party/libwebp-1.6.0
LIBWEBP_DEC_NAMES := alpha_dec buffer_dec frame_dec idec_dec io_dec quant_dec tree_dec vp8_dec vp8l_dec webp_dec
LIBWEBP_DEC_DSP_NAMES := alpha_processing cpu dec dec_clip_tables filters lossless rescaler upsampling yuv
LIBWEBP_DEC_DSP_SIMD_NAMES := alpha_processing_sse2 alpha_processing_sse41 dec_sse2 dec_sse41 filters_sse2 lossless_sse2 lossless_sse41 rescaler_sse2 upsampling_sse2 upsampling_sse41 yuv_sse2 yuv_sse41
LIBWEBP_DEC_UTILS_NAMES := bit_reader_utils color_cache_utils filters_utils huffman_utils palette quant_levels_dec_utils rescaler_utils random_utils thread_utils utils
LIBWEBP_ENC_NAMES := alpha_enc analysis_enc backward_references_cost_enc backward_references_enc config_enc cost_enc filter_enc frame_enc histogram_enc iterator_enc near_lossless_enc picture_enc picture_csp_enc picture_psnr_enc picture_rescale_enc picture_tools_enc predictor_enc quant_enc syntax_enc token_enc tree_enc vp8l_enc webp_enc
LIBWEBP_DSP_NAMES := alpha_processing cpu dec dec_clip_tables filters lossless rescaler upsampling yuv cost enc lossless_enc ssim
LIBWEBP_DSP_SIMD_NAMES := alpha_processing_sse2 alpha_processing_sse41 cost_sse2 dec_sse2 dec_sse41 enc_sse2 enc_sse41 filters_sse2 lossless_sse2 lossless_sse41 lossless_enc_sse2 lossless_enc_sse41 rescaler_sse2 ssim_sse2 upsampling_sse2 upsampling_sse41 yuv_sse2 yuv_sse41
LIBWEBP_UTILS_NAMES := bit_reader_utils color_cache_utils filters_utils huffman_utils palette quant_levels_dec_utils rescaler_utils random_utils thread_utils utils bit_writer_utils huffman_encode_utils quant_levels_utils
LIBWEBP_SHARPYUV_NAMES := sharpyuv_cpu sharpyuv_csp sharpyuv_dsp sharpyuv_gamma sharpyuv
LIBWEBP_C_SOURCES := $(addprefix $(LIBWEBP_ROOT)/src/enc/,$(addsuffix .c,$(LIBWEBP_ENC_NAMES)))
LIBWEBP_C_SOURCES += $(addprefix $(LIBWEBP_ROOT)/src/dsp/,$(addsuffix .c,$(LIBWEBP_DSP_NAMES)))
LIBWEBP_C_SOURCES += $(addprefix $(LIBWEBP_ROOT)/src/utils/,$(addsuffix .c,$(LIBWEBP_UTILS_NAMES)))
LIBWEBP_C_SOURCES += $(addprefix $(LIBWEBP_ROOT)/sharpyuv/,$(addsuffix .c,$(LIBWEBP_SHARPYUV_NAMES)))
LIBWEBP_SIMD_C_SOURCES := $(LIBWEBP_C_SOURCES)
# Equivalent to libwebp's WEBP_ENABLE_SIMD=1 CMake build: Emscripten maps the
# upstream SSE2/SSE4.1 implementations to WebAssembly SIMD instructions.
LIBWEBP_SIMD_C_SOURCES += $(addprefix $(LIBWEBP_ROOT)/src/dsp/,$(addsuffix .c,$(LIBWEBP_DSP_SIMD_NAMES)))
LIBWEBP_SIMD_C_SOURCES += $(LIBWEBP_ROOT)/sharpyuv/sharpyuv_sse2.c
LIBWEBP_OPAQUE_C_SOURCES := $(filter-out $(LIBWEBP_ROOT)/src/enc/alpha_enc.c,$(LIBWEBP_SIMD_C_SOURCES))
LIBWEBP_OPAQUE_C_SOURCES += $(LIBWEBP_ROOT)/qip-opaque-alpha-stub.c
LIBWEBP_DEC_C_SOURCES := $(addprefix $(LIBWEBP_ROOT)/src/dec/,$(addsuffix .c,$(LIBWEBP_DEC_NAMES)))
LIBWEBP_DEC_C_SOURCES += $(addprefix $(LIBWEBP_ROOT)/src/dsp/,$(addsuffix .c,$(LIBWEBP_DEC_DSP_NAMES)))
LIBWEBP_DEC_C_SOURCES += $(addprefix $(LIBWEBP_ROOT)/src/dsp/,$(addsuffix .c,$(LIBWEBP_DEC_DSP_SIMD_NAMES)))
LIBWEBP_DEC_C_SOURCES += $(addprefix $(LIBWEBP_ROOT)/src/utils/,$(addsuffix .c,$(LIBWEBP_DEC_UTILS_NAMES)))

OPENJPEG_ROOT := third_party/openjpeg-2.5.4
OPENJPEG_LIB_ROOT := $(OPENJPEG_ROOT)/src/lib/openjp2
OPENJPEG_DEC_NAMES := thread bio cio dwt event ht_dec image invert j2k jp2 mct mqc openjpeg opj_clock pi t1 t2 tcd tgt function_list opj_malloc sparse_array
OPENJPEG_DEC_C_SOURCES := $(addprefix $(OPENJPEG_LIB_ROOT)/,$(addsuffix .c,$(OPENJPEG_DEC_NAMES)))

THORVG_ROOT := third_party/thorvg-1.1.1
THORVG_COMMON_NAMES := tvgCompressor tvgMath tvgStr
THORVG_RENDERER_NAMES := tvgAccessor tvgAnimation tvgCanvas tvgFill tvgInitializer tvgLoaderMgr tvgPaint tvgPicture tvgRender tvgSaver tvgScene tvgShape tvgTaskScheduler tvgText
THORVG_CPU_NAMES := tvgSwBlendOp tvgSwFill tvgSwImage tvgSwMemPool tvgSwPostEffect tvgSwRaster tvgSwRenderer tvgSwRle tvgSwShape tvgSwStroke tvgSwUtil
THORVG_SVG_NAMES := tvgSvgBuilder tvgSvgCssStyle tvgSvgLoader tvgSvgPath tvgSvgUtil tvgXmlParser
THORVG_PNG_NAMES := tvgLodePng tvgLodePngUtil tvgPngLoader
THORVG_JPG_NAMES := tvgJpgd tvgJpgLoader
THORVG_CPP_SOURCES := $(addprefix $(THORVG_ROOT)/src/common/,$(addsuffix .cpp,$(THORVG_COMMON_NAMES)))
THORVG_CPP_SOURCES += $(addprefix $(THORVG_ROOT)/src/renderer/,$(addsuffix .cpp,$(THORVG_RENDERER_NAMES)))
THORVG_CPP_SOURCES += $(addprefix $(THORVG_ROOT)/src/renderer/cpu_engine/,$(addsuffix .cpp,$(THORVG_CPU_NAMES)))
THORVG_CPP_SOURCES += $(addprefix $(THORVG_ROOT)/src/loaders/svg/,$(addsuffix .cpp,$(THORVG_SVG_NAMES)))
THORVG_CPP_SOURCES += $(addprefix $(THORVG_ROOT)/src/loaders/png/,$(addsuffix .cpp,$(THORVG_PNG_NAMES)))
THORVG_CPP_SOURCES += $(addprefix $(THORVG_ROOT)/src/loaders/jpg/,$(addsuffix .cpp,$(THORVG_JPG_NAMES)))
THORVG_CPP_SOURCES += $(THORVG_ROOT)/src/loaders/raw/tvgRawLoader.cpp

LIBJXL_ROOT := third_party/libjxl-0.12.0
FJXL_SOURCES := $(LIBJXL_ROOT)/lib/jxl/enc_fast_lossless.cc $(LIBJXL_ROOT)/lib/jxl/enc_fast_lossless.h $(wildcard $(LIBJXL_ROOT)/lib/jxl/base/*.h)
# 100 MB input, 128 MiB output and a 448 MiB arena.
FJXL_WASM_MEMORY := 738197504
LIBJXL_EMSDK_VERSION := 6.0.3
LIBJXL_EM_CACHE := $(CURDIR)/tmp/qip-emsdk-6-cache
LIBJXL_BUILD := tmp/qip-libjxl-0.12.0-wasm-cache
LIBJXL_STAMP := $(LIBJXL_BUILD)/qip-jxl.stamp
LIBJXL_SOURCE_FILES := $(shell find $(LIBJXL_ROOT)/lib $(LIBJXL_ROOT)/third_party/brotli $(LIBJXL_ROOT)/third_party/highway $(LIBJXL_ROOT)/third_party/skcms -type f)
LIBJXL_LOSSY_RAW_WASM := $(LIBJXL_BUILD)/ktx2-to-jxl-lossy.raw.wasm

LIBAVIF_ROOT := third_party/libavif-1.4.1
LIBAOM_ROOT := third_party/libaom-3.13.0
MOZJPEG_ROOT := third_party/mozjpeg-4.1.1
LAME_ROOT := third_party/lame-3.101
AVIF_COMPAT_ROOT := third_party/qip-avif-compat
LCMS_ROOT := third_party/lcms2-2.19.1
LCMS_C_SOURCES := $(addprefix $(LCMS_ROOT)/src/,cmsalpha.c cmscam02.c cmscgats.c cmscnvrt.c cmserr.c cmsgamma.c cmsgmt.c cmsintrp.c cmsio0.c cmsio1.c cmslut.c cmsplugin.c cmssm.c cmsmd5.c cmsmtrx.c cmspack.c cmspcs.c cmswtpnt.c cmsxform.c cmssamp.c cmsnamed.c cmsvirt.c cmstypes.c cmsps2.c cmsopt.c cmshalf.c)
LAME_C_SOURCES := $(addprefix $(LAME_ROOT)/libmp3lame/,VbrTag.c bitstream.c encoder.c fft.c gain_analysis.c id3tag.c lame.c newmdct.c presets.c psymodel.c quantize.c quantize_pvt.c reservoir.c set_get.c tables.c takehiro.c util.c vbrquantize.c version.c mpglib_interface.c)
AVIF_AOM_SOURCE_FILES := $(shell find $(LIBAOM_ROOT) -type f)
AVIF_LIBAVIF_SOURCE_FILES := $(shell find $(LIBAVIF_ROOT) -type f)

EMSDK_VERSION ?= 2.0.34
EMCC_CACHE ?= $(CURDIR)/tmp/qip-emcc-$(EMSDK_VERSION)-cache
EMSDK_ROOT ?= $(shell mise where emsdk@$(EMSDK_VERSION) 2>/dev/null)
EMSDK_UPSTREAM := $(EMSDK_ROOT)/upstream
EMSDK_SYSROOT := $(EMCC_CACHE)/sysroot
EMSDK_LTO_LIBDIR := $(EMSDK_SYSROOT)/lib/wasm32-emscripten/lto
EMSDK_LIBDIR := $(EMSDK_SYSROOT)/lib/wasm32-emscripten
EMSDK_LTO_STAMP := $(EMCC_CACHE)/qip-lto-system-libs.stamp
EMSDK_CLANG := $(EMSDK_UPSTREAM)/bin/clang
EMSDK_WASM_OPT := $(EMSDK_UPSTREAM)/bin/wasm-opt
EMSDK_EMBUILDER := env EM_CACHE=$(EMCC_CACHE) $(EMSDK_UPSTREAM)/emscripten/embuilder.py
EMSDK_EMCMAKE := env EM_CACHE=$(EMCC_CACHE) $(EMSDK_UPSTREAM)/emscripten/emcmake
LIBWEBP_CLANG_RAW_WASM := $(EMCC_CACHE)/bmp-b8g8r8a8-srgb-to-webp-lossy.raw.wasm
LIBWEBP_OPAQUE_CLANG_RAW_WASM := $(EMCC_CACHE)/bmp-b8g8r8a8-srgb-to-webp-lossy-opaque.raw.wasm
LIBWEBP_LOSSLESS_CLANG_RAW_WASM := $(EMCC_CACHE)/bmp-b8g8r8a8-srgb-to-webp-lossless.raw.wasm
LIBWEBP_DEC_CLANG_RAW_WASM := $(EMCC_CACHE)/webp-to-bmp-b8g8r8a8-srgb.raw.wasm
LIBWEBP_KTX_LOSSY_CLANG_RAW_WASM := $(EMCC_CACHE)/ktx2-r8g8b8a8-srgb-to-webp-lossy.raw.wasm
LIBWEBP_KTX_OPAQUE_CLANG_RAW_WASM := $(EMCC_CACHE)/ktx2-r8g8b8a8-or-b8g8r8a8-srgb-to-webp-lossy-opaque.raw.wasm
LIBWEBP_KTX_LOSSLESS_CLANG_RAW_WASM := $(EMCC_CACHE)/ktx2-r8g8b8a8-or-b8g8r8a8-srgb-to-webp-lossless.raw.wasm
LIBWEBP_KTX_DEC_CLANG_RAW_WASM := $(EMCC_CACHE)/webp-to-ktx2-r8g8b8a8-srgb.raw.wasm
OPENJPEG_DEC_CLANG_RAW_WASM := $(EMCC_CACHE)/jp2-to-bmp-b8g8r8a8-srgb.raw.wasm
THORVG_SVG_CLANG_RAW_WASM := $(EMCC_CACHE)/svg-rasterize-thorvg-to-ktx2-r8g8b8a8-srgb.raw.wasm
FJXL_KTX_CLANG_RAW_WASM := $(EMCC_CACHE)/ktx2-r8g8b8a8-or-b8g8r8a8-srgb-to-jxl-lossless.raw.wasm
SKIA_ROOT := third_party/skia-m124
SKIA_SOURCE_FILES := $(filter %.c %.cpp %.cc %.h %.hpp %.inc %.inl %.json,$(shell find $(SKIA_ROOT) -type f))
SKIA_BUILD_DIR := $(EMCC_CACHE)/skia-m124
SKIA_LIBRARY := $(SKIA_BUILD_DIR)/libskia-svg.a
SKIA_BUILD_JOBS ?= 4
SKIA_SVG_CLANG_RAW_WASM := $(EMCC_CACHE)/svg-rasterize-skia-with-fonts-to-ktx2-r8g8b8a8-srgb.raw.wasm

AVIF_AOM_BUILD := $(EMCC_CACHE)/libaom-3.13.0-qip-encode-decode
AVIF_LIBAVIF_BUILD := $(EMCC_CACHE)/libavif-1.4.1-qip-encode-decode
AVIF_AOM_STAMP := $(EMCC_CACHE)/qip-libaom-3.13.0-encode-decode.stamp
AVIF_LIBAVIF_STAMP := $(EMCC_CACHE)/qip-libavif-1.4.1-encode-decode.stamp
AVIF_CLANG_RAW_WASM := $(EMCC_CACHE)/bmp-b8g8r8a8-srgb-to-avif-lossy.raw.wasm
AVIF_KTX_CLANG_RAW_WASM := $(EMCC_CACHE)/ktx2-r8g8b8a8-or-b8g8r8a8-srgb-to-avif-lossy.raw.wasm
AVIF_DEC_KTX_CLANG_RAW_WASM := $(EMCC_CACHE)/avif-to-ktx2-r8g8b8a8-srgb.raw.wasm
MOZJPEG_BUILD := $(EMCC_CACHE)/mozjpeg-4.1.1-qip
MOZJPEG_STAMP := $(EMCC_CACHE)/qip-mozjpeg-4.1.1.stamp
MOZJPEG_CLANG_RAW_WASM := $(EMCC_CACHE)/bmp-b8g8r8a8-srgb-to-jpeg-lossy.raw.wasm
MOZJPEG_KTX_CLANG_RAW_WASM := $(EMCC_CACHE)/ktx2-r8g8b8a8-or-b8g8r8a8-srgb-to-jpeg-lossy.raw.wasm
MOZJPEG_DEC_KTX_CLANG_RAW_WASM := $(EMCC_CACHE)/jpeg-to-ktx2-r8g8b8a8-srgb.raw.wasm
LAME_CLANG_RAW_WASM := $(EMCC_CACHE)/wav-to-mp3-lossy.raw.wasm
LCMS_CLANG_RAW_WASM := $(EMCC_CACHE)/bmp-b8g8r8a8-icc-to-srgb.raw.wasm
LIBWEBP_CLANG_EXPORTS := render input_ptr input_bytes_cap output_bytes_cap input_content_type_ptr input_content_type_size output_content_type_ptr output_content_type_size uniform_set_quality uniform_set_method uniform_set_sharp_yuv uniform_set_low_memory arena_peak_bytes arena_allocation_count arena_largest_allocation arena_failed_allocation arena_free_count arena_free_null_count arena_free_matched_count arena_free_unmatched_count arena_freed_bytes arena_allocation_size arena_allocation_event arena_allocation_free_event
LIBWEBP_CLANG_EXPORT_FLAGS := $(foreach name,$(LIBWEBP_CLANG_EXPORTS),-Xlinker --export=$(name))
LIBWEBP_OPAQUE_CLANG_EXPORTS := $(LIBWEBP_CLANG_EXPORTS) uniform_set_background_color_rgb
LIBWEBP_OPAQUE_CLANG_EXPORT_FLAGS := $(foreach name,$(LIBWEBP_OPAQUE_CLANG_EXPORTS),-Xlinker --export=$(name))
LIBWEBP_LOSSLESS_CLANG_EXPORTS := render input_ptr input_bytes_cap output_bytes_cap input_content_type_ptr input_content_type_size output_content_type_ptr output_content_type_size uniform_set_level arena_peak_bytes arena_allocation_count arena_largest_allocation arena_failed_allocation arena_free_count arena_free_null_count arena_free_matched_count arena_free_unmatched_count arena_freed_bytes arena_search_steps arena_max_search_steps arena_allocation_size arena_allocation_offset arena_allocation_event arena_allocation_free_event
LIBWEBP_LOSSLESS_CLANG_EXPORT_FLAGS := $(foreach name,$(LIBWEBP_LOSSLESS_CLANG_EXPORTS),-Xlinker --export=$(name))
LIBWEBP_DEC_CLANG_EXPORTS := render input_ptr input_bytes_cap output_bytes_cap input_content_type_ptr input_content_type_size output_content_type_ptr output_content_type_size arena_peak_bytes arena_live_bytes arena_allocation_count arena_largest_allocation arena_failed_allocation arena_free_count arena_free_unmatched_count
LIBWEBP_DEC_CLANG_EXPORT_FLAGS := $(foreach name,$(LIBWEBP_DEC_CLANG_EXPORTS),-Xlinker --export=$(name))
OPENJPEG_DEC_CLANG_EXPORTS := render input_ptr input_bytes_cap output_bytes_cap input_content_type_ptr input_content_type_size output_content_type_ptr output_content_type_size arena_peak_bytes arena_live_bytes arena_allocation_count arena_largest_allocation arena_failed_allocation arena_free_count arena_free_unmatched_count
OPENJPEG_DEC_CLANG_EXPORT_FLAGS := $(foreach name,$(OPENJPEG_DEC_CLANG_EXPORTS),-Xlinker --export=$(name))
OPENJPEG_CLANG_FEATURE_FLAGS = $(LIBWEBP_CLANG_FEATURE_FLAGS)
THORVG_SVG_CLANG_EXPORTS := render input_ptr input_bytes_cap output_bytes_cap input_content_type_ptr input_content_type_size output_content_type_ptr output_content_type_size uniform_set_width uniform_set_height uniform_set_background_color_rgba arena_peak_bytes arena_live_bytes arena_allocation_count arena_largest_allocation arena_failed_allocation arena_free_count arena_free_unmatched_count __wasm_call_ctors
THORVG_SVG_CLANG_EXPORT_FLAGS := $(foreach name,$(THORVG_SVG_CLANG_EXPORTS),-Xlinker --export=$(name))
FJXL_KTX_CLANG_EXPORTS := render input_ptr input_bytes_cap output_bytes_cap input_content_type_ptr input_content_type_size output_content_type_ptr output_content_type_size uniform_set_effort encoded_channel_count arena_peak_bytes arena_live_bytes arena_allocation_count arena_largest_allocation arena_failed_allocation arena_free_count arena_free_unmatched_count __wasm_call_ctors
FJXL_KTX_CLANG_EXPORT_FLAGS := $(foreach name,$(FJXL_KTX_CLANG_EXPORTS),-Xlinker --export=$(name))
FJXL_CLANG_FLAGS := -std=c++17 -O3 -ffunction-sections -fdata-sections -mbulk-memory -fno-exceptions -fno-rtti -fno-threadsafe-statics -fno-stack-protector -fno-math-errno -fno-unwind-tables -fno-asynchronous-unwind-tables -fno-builtin-malloc -fno-builtin-calloc -fno-builtin-realloc -fno-builtin-free -U__STDCPP_THREADS__ -D_LIBCPP_ABI_VERSION=2 -DFJXL_STANDALONE=1 -DNDEBUG
THORVG_INCLUDE_FLAGS := -I$(THORVG_ROOT)/qip -I$(THORVG_ROOT)/inc -I$(THORVG_ROOT)/src/common -I$(THORVG_ROOT)/src/renderer -I$(THORVG_ROOT)/src/renderer/cpu_engine -I$(THORVG_ROOT)/src/loaders -I$(THORVG_ROOT)/src/loaders/svg -I$(THORVG_ROOT)/src/loaders/raw -I$(THORVG_ROOT)/src/loaders/png -I$(THORVG_ROOT)/src/loaders/jpg -Iimage/lib
THORVG_CLANG_FLAGS := -std=c++14 -O3 -ffunction-sections -fdata-sections -msimd128 -mbulk-memory -fno-exceptions -fno-rtti -fno-threadsafe-statics -fno-stack-protector -fno-math-errno -fno-unwind-tables -fno-asynchronous-unwind-tables -fno-builtin-malloc -fno-builtin-calloc -fno-builtin-realloc -fno-builtin-free -fno-builtin-memcpy -U__STDCPP_THREADS__ -D_LIBCPP_ABI_VERSION=2 -DTVG_STATIC -DNDEBUG
LIBWEBP_CLANG_FEATURE_FLAGS := -msimd128 -mbulk-memory -DEMSCRIPTEN=1 -D__SSE__=1 -D__SSE2__=1 -D__SSE3__=1 -D__SSSE3__=1 -D__SSE4_1__=1

AVIF_CMAKE_C_FLAGS := -I$(AVIF_COMPAT_ROOT) -O3 -DNDEBUG -flto -ffunction-sections -fdata-sections -msimd128 -mbulk-memory -fno-builtin-setjmp -fno-builtin-longjmp -sSUPPORT_LONGJMP=0
AVIF_CLANG_EXPORTS := render input_ptr input_bytes_cap output_bytes_cap input_content_type_ptr input_content_type_size output_content_type_ptr output_content_type_size uniform_set_quality uniform_set_quality_alpha uniform_set_speed uniform_set_subsample arena_peak_bytes arena_allocation_count arena_largest_allocation arena_failed_allocation arena_free_count arena_free_matched_count arena_free_unmatched_count
AVIF_CLANG_EXPORT_FLAGS := $(foreach name,$(AVIF_CLANG_EXPORTS),-Xlinker --export=$(name))
AVIF_DEC_CLANG_EXPORTS := render input_ptr input_bytes_cap output_bytes_cap input_content_type_ptr input_content_type_size output_content_type_ptr output_content_type_size arena_peak_bytes arena_allocation_count arena_largest_allocation arena_failed_allocation arena_free_count arena_free_matched_count arena_free_unmatched_count
AVIF_DEC_CLANG_EXPORT_FLAGS := $(foreach name,$(AVIF_DEC_CLANG_EXPORTS),-Xlinker --export=$(name))
MOZJPEG_CLANG_EXPORTS := render input_ptr input_bytes_cap output_bytes_cap input_content_type_ptr input_content_type_size output_content_type_ptr output_content_type_size uniform_set_quality uniform_set_subsample uniform_set_background_color_rgb arena_peak_bytes arena_live_bytes arena_allocation_count arena_largest_allocation arena_failed_allocation arena_free_count arena_free_unmatched_count
MOZJPEG_CLANG_EXPORT_FLAGS := $(foreach name,$(MOZJPEG_CLANG_EXPORTS),-Xlinker --export=$(name))
MOZJPEG_DEC_KTX_CLANG_EXPORTS := render input_ptr input_bytes_cap output_bytes_cap input_content_type_ptr input_content_type_size output_content_type_ptr output_content_type_size
MOZJPEG_DEC_KTX_CLANG_EXPORT_FLAGS := $(foreach name,$(MOZJPEG_DEC_KTX_CLANG_EXPORTS),-Xlinker --export=$(name))
MOZJPEG_CMAKE_C_FLAGS := -O3 -DNDEBUG -DQIP_FREESTANDING=1 -flto -ffunction-sections -fdata-sections -mbulk-memory -fno-builtin-malloc -fno-builtin-calloc -fno-builtin-realloc -fno-builtin-free
LAME_CLANG_EXPORTS := render input_ptr input_bytes_cap output_bytes_cap input_content_type_ptr input_content_type_size output_content_type_ptr output_content_type_size uniform_set_bitrate_kbps arena_peak_bytes arena_live_bytes arena_allocation_count arena_largest_allocation arena_failed_allocation arena_free_count arena_free_unmatched_count
LAME_CLANG_EXPORT_FLAGS := $(foreach name,$(LAME_CLANG_EXPORTS),-Xlinker --export=$(name))
LAME_CLANG_FLAGS := -O3 -flto -ffunction-sections -fdata-sections -mbulk-memory -fno-builtin-malloc -fno-builtin-calloc -fno-builtin-realloc -fno-builtin-free -fno-builtin-exit -DNDEBUG -DHAVE_CONFIG_H=1
LAME_CLANG_WRAP_NAMES := printf fprintf vfprintf fflush fread fwrite fseek ftell fclose fd_write fd_close fd_seek __wasi_fd_write __wasi_fd_close __wasi_fd_seek
LAME_CLANG_WRAP_FLAGS := $(foreach name,$(LAME_CLANG_WRAP_NAMES),-Xlinker --wrap=$(name))
AVIF_CLANG_WRAP_NAMES := fopen fclose fread fwrite fseek feof fputc fscanf fiprintf __small_fprintf
AVIF_CLANG_WRAP_FLAGS := $(foreach name,$(AVIF_CLANG_WRAP_NAMES),-Xlinker --wrap=$(name))
LCMS_CLANG_EXPORTS := render input_ptr input_bytes_cap output_bytes_cap input_content_type_ptr input_content_type_size output_content_type_ptr output_content_type_size arena_peak_bytes arena_allocation_count arena_largest_allocation arena_failed_allocation arena_free_count arena_free_matched_count arena_free_unmatched_count
LCMS_CLANG_EXPORT_FLAGS := $(foreach name,$(LCMS_CLANG_EXPORTS),-Xlinker --export=$(name))
LCMS_CLANG_FEATURE_FLAGS := -msimd128 -mbulk-memory -DCMS_NO_PTHREADS=1
LCMS_CLANG_WRAP_NAMES := fopen fclose fread fwrite fseek ftell feof ferror fflush remove
LCMS_CLANG_WRAP_FLAGS := $(foreach name,$(LCMS_CLANG_WRAP_NAMES),-Xlinker --wrap=$(name))

$(EMSDK_LTO_STAMP):
	mkdir -p $(EMCC_CACHE)
	$(EMSDK_EMBUILDER) build sysroot
	$(EMSDK_EMBUILDER) build libc++-noexcept libc++abi-noexcept
	$(EMSDK_EMBUILDER) --lto build libc libcompiler_rt libc_rt_wasm libstandalonewasm
	touch $@

$(LIBWEBP_CLANG_RAW_WASM): image/bmp/bmp-b8g8r8a8-srgb-to-webp-lossy.c $(LIBWEBP_SIMD_C_SOURCES) $(EMSDK_LTO_STAMP)
	$(EMSDK_CLANG) --target=wasm32-unknown-emscripten --sysroot=$(EMSDK_SYSROOT) -isystem $(EMSDK_SYSROOT)/include/compat -I$(LIBWEBP_ROOT) -O3 -flto -fno-builtin-malloc -fno-builtin-calloc -fno-builtin-free $(LIBWEBP_CLANG_FEATURE_FLAGS) -DNDEBUG -nostdlib $(filter %.c,$^) -L$(EMSDK_LTO_LIBDIR) -Wl,--no-entry -Wl,--initial-memory=$(ZIG_WASM_MAX_MEMORY) -Wl,--max-memory=$(ZIG_WASM_MAX_MEMORY) $(WASM_STACK_FLAG) $(LIBWEBP_CLANG_EXPORT_FLAGS) -lc -lcompiler_rt -lc_rt_wasm -lstandalonewasm -o $@

image/bmp/bmp-b8g8r8a8-srgb-to-webp-lossy.wasm: $(LIBWEBP_CLANG_RAW_WASM)
	$(EMSDK_WASM_OPT) -O3 --enable-simd --enable-bulk-memory --strip-debug --strip-producers $< -o $@

$(LIBWEBP_OPAQUE_CLANG_RAW_WASM): image/bmp/bmp-b8g8r8a8-srgb-to-webp-lossy-opaque.c $(LIBWEBP_OPAQUE_C_SOURCES) $(EMSDK_LTO_STAMP)
	$(EMSDK_CLANG) --target=wasm32-unknown-emscripten --sysroot=$(EMSDK_SYSROOT) -isystem $(EMSDK_SYSROOT)/include/compat -I$(LIBWEBP_ROOT) -O3 -flto -fno-builtin-malloc -fno-builtin-calloc -fno-builtin-free $(LIBWEBP_CLANG_FEATURE_FLAGS) -DWEBP_OPAQUE_ONLY=1 -DNDEBUG -nostdlib $(filter %.c,$^) -L$(EMSDK_LTO_LIBDIR) -Wl,--no-entry -Wl,--initial-memory=$(ZIG_WASM_MAX_MEMORY) -Wl,--max-memory=$(ZIG_WASM_MAX_MEMORY) $(WASM_STACK_FLAG) $(LIBWEBP_OPAQUE_CLANG_EXPORT_FLAGS) -lc -lcompiler_rt -lc_rt_wasm -lstandalonewasm -o $@

image/bmp/bmp-b8g8r8a8-srgb-to-webp-lossy-opaque.wasm: $(LIBWEBP_OPAQUE_CLANG_RAW_WASM)
	$(EMSDK_WASM_OPT) -O3 --enable-simd --enable-bulk-memory --strip-debug --strip-producers $< -o $@

$(LIBWEBP_LOSSLESS_CLANG_RAW_WASM): image/bmp/bmp-b8g8r8a8-srgb-to-webp-lossless.c $(LIBWEBP_SIMD_C_SOURCES) $(EMSDK_LTO_STAMP)
	$(EMSDK_CLANG) --target=wasm32-unknown-emscripten --sysroot=$(EMSDK_SYSROOT) -isystem $(EMSDK_SYSROOT)/include/compat -I$(LIBWEBP_ROOT) -O3 -flto -fno-builtin-malloc -fno-builtin-calloc -fno-builtin-free $(LIBWEBP_CLANG_FEATURE_FLAGS) -DNDEBUG -nostdlib $(filter %.c,$^) -L$(EMSDK_LTO_LIBDIR) -Wl,--no-entry -Wl,--initial-memory=$(ZIG_WASM_MAX_MEMORY) -Wl,--max-memory=$(ZIG_WASM_MAX_MEMORY) $(WASM_STACK_FLAG) $(LIBWEBP_LOSSLESS_CLANG_EXPORT_FLAGS) -lc -lcompiler_rt -lc_rt_wasm -lstandalonewasm -o $@

image/bmp/bmp-b8g8r8a8-srgb-to-webp-lossless.wasm: $(LIBWEBP_LOSSLESS_CLANG_RAW_WASM)
	$(EMSDK_WASM_OPT) -O3 --enable-simd --enable-bulk-memory --strip-debug --strip-producers $< -o $@

$(LIBWEBP_KTX_LOSSY_CLANG_RAW_WASM): image/ktx2/ktx2-r8g8b8a8-srgb-to-webp-lossy.c image/bmp/bmp-b8g8r8a8-srgb-to-webp-lossy.c image/lib/ktx2-rgba8-srgb.h $(LIBWEBP_SIMD_C_SOURCES) $(EMSDK_LTO_STAMP)
	$(EMSDK_CLANG) --target=wasm32-unknown-emscripten --sysroot=$(EMSDK_SYSROOT) -isystem $(EMSDK_SYSROOT)/include/compat -I$(LIBWEBP_ROOT) -O3 -flto -fno-builtin-malloc -fno-builtin-calloc -fno-builtin-free $(LIBWEBP_CLANG_FEATURE_FLAGS) -DNDEBUG -nostdlib $< $(LIBWEBP_SIMD_C_SOURCES) -L$(EMSDK_LTO_LIBDIR) -Wl,--no-entry -Wl,--initial-memory=$(ZIG_WASM_MAX_MEMORY) -Wl,--max-memory=$(ZIG_WASM_MAX_MEMORY) $(WASM_STACK_FLAG) $(LIBWEBP_CLANG_EXPORT_FLAGS) -lc -lcompiler_rt -lc_rt_wasm -lstandalonewasm -o $@

image/ktx2/ktx2-r8g8b8a8-srgb-to-webp-lossy.wasm: $(LIBWEBP_KTX_LOSSY_CLANG_RAW_WASM)
	$(EMSDK_WASM_OPT) -O3 --enable-simd --enable-bulk-memory --strip-debug --strip-producers $< -o $@

$(LIBWEBP_KTX_OPAQUE_CLANG_RAW_WASM): image/ktx2/ktx2-r8g8b8a8-or-b8g8r8a8-srgb-to-webp-lossy-opaque.c image/lib/ktx2-rgba8-srgb.h $(LIBWEBP_OPAQUE_C_SOURCES) $(EMSDK_LTO_STAMP)
	$(EMSDK_CLANG) --target=wasm32-unknown-emscripten --sysroot=$(EMSDK_SYSROOT) -isystem $(EMSDK_SYSROOT)/include/compat -I$(LIBWEBP_ROOT) -O3 -flto -fno-builtin-malloc -fno-builtin-calloc -fno-builtin-free $(LIBWEBP_CLANG_FEATURE_FLAGS) -DWEBP_OPAQUE_ONLY=1 -DNDEBUG -nostdlib $(filter %.c,$^) -L$(EMSDK_LTO_LIBDIR) -Wl,--no-entry -Wl,--initial-memory=$(ZIG_WASM_MAX_MEMORY) -Wl,--max-memory=$(ZIG_WASM_MAX_MEMORY) $(WASM_STACK_FLAG) $(LIBWEBP_OPAQUE_CLANG_EXPORT_FLAGS) -lc -lcompiler_rt -lc_rt_wasm -lstandalonewasm -o $@

image/ktx2/ktx2-r8g8b8a8-or-b8g8r8a8-srgb-to-webp-lossy-opaque.wasm: $(LIBWEBP_KTX_OPAQUE_CLANG_RAW_WASM)
	$(EMSDK_WASM_OPT) -O3 --enable-simd --enable-bulk-memory --strip-debug --strip-producers $< -o $@

$(LIBWEBP_KTX_LOSSLESS_CLANG_RAW_WASM): image/ktx2/ktx2-r8g8b8a8-or-b8g8r8a8-srgb-to-webp-lossless.c image/bmp/bmp-b8g8r8a8-srgb-to-webp-lossless.c image/lib/ktx2-rgba8-srgb.h $(LIBWEBP_SIMD_C_SOURCES) $(EMSDK_LTO_STAMP)
	$(EMSDK_CLANG) --target=wasm32-unknown-emscripten --sysroot=$(EMSDK_SYSROOT) -isystem $(EMSDK_SYSROOT)/include/compat -I$(LIBWEBP_ROOT) -O3 -flto -fno-builtin-malloc -fno-builtin-calloc -fno-builtin-free $(LIBWEBP_CLANG_FEATURE_FLAGS) -DNDEBUG -nostdlib $< $(LIBWEBP_SIMD_C_SOURCES) -L$(EMSDK_LTO_LIBDIR) -Wl,--no-entry -Wl,--initial-memory=$(ZIG_WASM_MAX_MEMORY) -Wl,--max-memory=$(ZIG_WASM_MAX_MEMORY) $(WASM_STACK_FLAG) $(LIBWEBP_LOSSLESS_CLANG_EXPORT_FLAGS) -lc -lcompiler_rt -lc_rt_wasm -lstandalonewasm -o $@

image/ktx2/ktx2-r8g8b8a8-or-b8g8r8a8-srgb-to-webp-lossless.wasm: $(LIBWEBP_KTX_LOSSLESS_CLANG_RAW_WASM)
	$(EMSDK_WASM_OPT) -O3 --enable-simd --enable-bulk-memory --strip-debug --strip-producers $< -o $@

$(LIBWEBP_DEC_CLANG_RAW_WASM): image/webp/webp-to-bmp-b8g8r8a8-srgb.c $(LIBWEBP_DEC_C_SOURCES) $(EMSDK_LTO_STAMP)
	$(EMSDK_CLANG) --target=wasm32-unknown-emscripten --sysroot=$(EMSDK_SYSROOT) -isystem $(EMSDK_SYSROOT)/include/compat -I$(LIBWEBP_ROOT) -O3 -flto -fno-builtin-malloc -fno-builtin-calloc -fno-builtin-free $(LIBWEBP_CLANG_FEATURE_FLAGS) -DNDEBUG -nostdlib $(filter %.c,$^) -L$(EMSDK_LTO_LIBDIR) -Wl,--no-entry -Wl,--initial-memory=$(ZIG_WASM_MAX_MEMORY) -Wl,--max-memory=$(ZIG_WASM_MAX_MEMORY) $(WASM_STACK_FLAG) $(LIBWEBP_DEC_CLANG_EXPORT_FLAGS) -lc -lcompiler_rt -lc_rt_wasm -lstandalonewasm -o $@

image/webp/webp-to-bmp-b8g8r8a8-srgb.wasm: $(LIBWEBP_DEC_CLANG_RAW_WASM)
	$(EMSDK_WASM_OPT) -O3 --enable-simd --enable-bulk-memory --strip-debug --strip-producers $< -o $@

$(LIBWEBP_KTX_DEC_CLANG_RAW_WASM): image/webp/webp-to-ktx2-r8g8b8a8-srgb.c image/lib/ktx2-rgba8-srgb.h $(LIBWEBP_DEC_C_SOURCES) $(EMSDK_LTO_STAMP)
	$(EMSDK_CLANG) --target=wasm32-unknown-emscripten --sysroot=$(EMSDK_SYSROOT) -isystem $(EMSDK_SYSROOT)/include/compat -I$(LIBWEBP_ROOT) -O3 -flto -fno-builtin-malloc -fno-builtin-calloc -fno-builtin-free $(LIBWEBP_CLANG_FEATURE_FLAGS) -DNDEBUG -nostdlib $< $(LIBWEBP_DEC_C_SOURCES) -L$(EMSDK_LTO_LIBDIR) -Wl,--no-entry -Wl,--initial-memory=$(ZIG_WASM_MAX_MEMORY) -Wl,--max-memory=$(ZIG_WASM_MAX_MEMORY) $(WASM_STACK_FLAG) $(LIBWEBP_DEC_CLANG_EXPORT_FLAGS) -lc -lcompiler_rt -lc_rt_wasm -lstandalonewasm -o $@

image/webp/webp-to-ktx2-r8g8b8a8-srgb.wasm: $(LIBWEBP_KTX_DEC_CLANG_RAW_WASM)
	$(EMSDK_WASM_OPT) -O3 --enable-simd --enable-bulk-memory --strip-debug --strip-producers $< -o $@

$(OPENJPEG_DEC_CLANG_RAW_WASM): image/jp2/jp2-to-bmp-b8g8r8a8-srgb.c $(OPENJPEG_DEC_C_SOURCES) $(EMSDK_LTO_STAMP)
	$(EMSDK_CLANG) --target=wasm32-unknown-emscripten --sysroot=$(EMSDK_SYSROOT) -isystem $(EMSDK_SYSROOT)/include/compat -I$(OPENJPEG_LIB_ROOT) -O3 -flto -fno-builtin-malloc -fno-builtin-calloc -fno-builtin-realloc -fno-builtin-free $(OPENJPEG_CLANG_FEATURE_FLAGS) -DOPJ_STATIC -DMUTEX_stub -DNDEBUG -nostdlib $(filter %.c,$^) -L$(EMSDK_LTO_LIBDIR) -Wl,--no-entry -Wl,--initial-memory=$(ZIG_WASM_MAX_MEMORY) -Wl,--max-memory=$(ZIG_WASM_MAX_MEMORY) $(WASM_STACK_FLAG) $(OPENJPEG_DEC_CLANG_EXPORT_FLAGS) -lc -lcompiler_rt -lc_rt_wasm -lstandalonewasm -o $@

image/jp2/jp2-to-bmp-b8g8r8a8-srgb.wasm: $(OPENJPEG_DEC_CLANG_RAW_WASM)
	$(EMSDK_WASM_OPT) -O3 --enable-simd --enable-bulk-memory --strip-debug --strip-producers $< -o $@

$(SKIA_LIBRARY): $(SKIA_SOURCE_FILES) tools/build-skia.py $(EMSDK_LTO_STAMP)
	mkdir -p $(SKIA_BUILD_DIR)
	python3 tools/build-skia.py --clang $(EMSDK_CLANG) --sysroot $(EMSDK_SYSROOT) --root $(SKIA_ROOT) --build-dir $(SKIA_BUILD_DIR) --library $@ --jobs $(SKIA_BUILD_JOBS)

SKIA_SVG_CLANG_EXPORTS := render input_ptr input_bytes_cap output_bytes_cap input_content_type_ptr input_content_type_size output_content_type_ptr output_content_type_size failure_modes_per_input_offset uniform_set_width uniform_set_height uniform_set_background_color_rgba arena_peak_bytes arena_live_bytes arena_failed_allocation arena_free_unmatched_count __wasm_call_ctors
SKIA_SVG_CLANG_EXPORT_FLAGS := $(foreach name,$(SKIA_SVG_CLANG_EXPORTS),-Xlinker --export=$(name))

# Fonts arrive as multipart/related parts after the SVG root; none are embedded.
# The 32 MiB input buffer needs 544 MiB of memory rather than 512 MiB.
$(SKIA_SVG_CLANG_RAW_WASM): image/svg+xml/svg-rasterize-skia-with-fonts-to-ktx2-r8g8b8a8-srgb.cpp image/lib/ktx2-rgba8-srgb.h $(SKIA_LIBRARY) $(EMSDK_LTO_STAMP)
	$(EMSDK_CLANG) --target=wasm32-unknown-emscripten --sysroot=$(EMSDK_SYSROOT) -isystem $(EMSDK_SYSROOT)/include/compat -I$(SKIA_ROOT) -I$(SKIA_ROOT)/qip -Iimage/lib -std=c++17 -O2 -flto -msimd128 -mbulk-memory -fno-exceptions -fno-rtti -fno-threadsafe-statics -fno-builtin-malloc -fno-builtin-calloc -fno-builtin-realloc -fno-builtin-free -U__STDCPP_THREADS__ -D_LIBCPP_ABI_VERSION=2 -DSK_BUILD_FOR_UNIX -DSK_TRIVIAL_ABI='[[clang::trivial_abi]]' -DNDEBUG -nostdlib -Wl,--gc-sections $< $(SKIA_LIBRARY) -L$(EMSDK_LTO_LIBDIR) -L$(EMSDK_LIBDIR) -Wl,--no-entry -Wl,--initial-memory=570425344 -Wl,--max-memory=570425344 $(WASM_STACK_FLAG) $(SKIA_SVG_CLANG_EXPORT_FLAGS) -lc -lcompiler_rt -lc++-noexcept -lc++abi-noexcept -lc_rt_wasm -o $@

image/svg+xml/svg-rasterize-skia-with-fonts-to-ktx2-r8g8b8a8-srgb.wasm: $(SKIA_SVG_CLANG_RAW_WASM)
	$(EMSDK_WASM_OPT) -O3 --enable-simd --enable-bulk-memory --strip-debug --strip-producers $< -o $@

.PHONY: test-svg-skia
test-svg-skia: image/svg+xml/svg-rasterize-skia-with-fonts-to-ktx2-r8g8b8a8-srgb.wasm
	node --test test/svg-rasterizer-skia.mjs

components: image/svg+xml/svg-rasterize-skia-with-fonts-to-ktx2-r8g8b8a8-srgb.wasm

SKIA_TEXT_PATH_RAW_WASM := $(EMCC_CACHE)/svg-text-to-path-skia-with-fonts.raw.wasm
SKIA_TEXT_PATH_EXPORTS := render input_ptr input_bytes_cap output_utf8_cap input_content_type_ptr input_content_type_size output_content_type_ptr output_content_type_size failure_modes_per_input_offset arena_peak_bytes arena_live_bytes arena_failed_allocation arena_free_unmatched_count __wasm_call_ctors
SKIA_TEXT_PATH_EXPORT_FLAGS := $(foreach name,$(SKIA_TEXT_PATH_EXPORTS),-Xlinker --export=$(name))

# Fonts arrive as multipart/related parts after the SVG root; none are embedded.
# 192 MiB holds the 32 MiB input buffer and a 128 MiB arena. FreeType unpacks
# WOFF and WOFF2 fonts into the arena; two large WOFF2 fonts peak near 90 MiB.
$(SKIA_TEXT_PATH_RAW_WASM): image/svg+xml/svg-text-to-path-skia-with-fonts.cpp $(SKIA_LIBRARY) $(EMSDK_LTO_STAMP)
	$(EMSDK_CLANG) --target=wasm32-unknown-emscripten --sysroot=$(EMSDK_SYSROOT) -isystem $(EMSDK_SYSROOT)/include/compat -I$(SKIA_ROOT) -I$(SKIA_ROOT)/qip -std=c++17 -O2 -flto -msimd128 -mbulk-memory -fno-exceptions -fno-rtti -fno-threadsafe-statics -fno-builtin-malloc -fno-builtin-calloc -fno-builtin-realloc -fno-builtin-free -U__STDCPP_THREADS__ -D_LIBCPP_ABI_VERSION=2 -DSK_BUILD_FOR_UNIX -DSK_TRIVIAL_ABI='[[clang::trivial_abi]]' -DNDEBUG -nostdlib -Wl,--gc-sections $< $(SKIA_LIBRARY) -L$(EMSDK_LTO_LIBDIR) -L$(EMSDK_LIBDIR) -Wl,--no-entry -Wl,--initial-memory=201326592 -Wl,--max-memory=201326592 $(WASM_STACK_FLAG) $(SKIA_TEXT_PATH_EXPORT_FLAGS) -lc -lcompiler_rt -lc++-noexcept -lc++abi-noexcept -lc_rt_wasm -o $@

image/svg+xml/svg-text-to-path-skia-with-fonts.wasm: $(SKIA_TEXT_PATH_RAW_WASM)
	$(EMSDK_WASM_OPT) -O3 --enable-simd --enable-bulk-memory --strip-debug --strip-producers $< -o $@

.PHONY: test-svg-text-to-path-skia
test-svg-text-to-path-skia: image/svg+xml/svg-text-to-path-skia-with-fonts.wasm image/svg+xml/svg-rasterize-skia-with-fonts-to-ktx2-r8g8b8a8-srgb.wasm
	node --test test/svg-text-to-path-skia-with-fonts.mjs

components: image/svg+xml/svg-text-to-path-skia-with-fonts.wasm

$(THORVG_SVG_CLANG_RAW_WASM): image/svg+xml/svg-rasterize-thorvg-to-ktx2-r8g8b8a8-srgb.cpp image/lib/ktx2-rgba8-srgb.h $(THORVG_CPP_SOURCES) $(THORVG_ROOT)/qip/config.h $(THORVG_ROOT)/src/common/tvgLock.h $(THORVG_ROOT)/src/renderer/tvgLoader.h $(THORVG_ROOT)/src/loaders/svg/tvgSvgCommon.h $(EMSDK_LTO_STAMP)
	$(EMSDK_CLANG) --target=wasm32-unknown-emscripten --sysroot=$(EMSDK_SYSROOT) $(THORVG_INCLUDE_FLAGS) $(THORVG_CLANG_FLAGS) -nostdlib -Wl,--gc-sections $< $(THORVG_CPP_SOURCES) -L$(EMSDK_LIBDIR) -Wl,--no-entry -Wl,--initial-memory=536870912 -Wl,--max-memory=536870912 $(WASM_STACK_FLAG) $(THORVG_SVG_CLANG_EXPORT_FLAGS) -lc -lcompiler_rt -lc++-noexcept -lc++abi-noexcept -lc_rt_wasm -o $@

image/svg+xml/svg-rasterize-thorvg-to-ktx2-r8g8b8a8-srgb.wasm: $(THORVG_SVG_CLANG_RAW_WASM)
	$(EMSDK_WASM_OPT) -O3 --enable-simd --enable-bulk-memory --strip-debug --strip-producers $< -o $@

# fjxl is libjxl's single-file lossless encoder. Its SIMD paths are AVX2,
# AVX-512 and NEON only, so the Wasm build uses its portable scalar path.
$(FJXL_KTX_CLANG_RAW_WASM): image/ktx2/ktx2-r8g8b8a8-or-b8g8r8a8-srgb-to-jxl-lossless.cpp image/lib/ktx2-rgba8-srgb.h $(FJXL_SOURCES) $(EMSDK_LTO_STAMP)
	$(EMSDK_CLANG) --target=wasm32-unknown-emscripten --sysroot=$(EMSDK_SYSROOT) -I$(LIBJXL_ROOT) -Iimage/lib $(FJXL_CLANG_FLAGS) -nostdlib -Wl,--gc-sections $< $(LIBJXL_ROOT)/lib/jxl/enc_fast_lossless.cc -L$(EMSDK_LIBDIR) -Wl,--no-entry -Wl,--initial-memory=$(FJXL_WASM_MEMORY) -Wl,--max-memory=$(FJXL_WASM_MEMORY) $(WASM_STACK_FLAG) $(FJXL_KTX_CLANG_EXPORT_FLAGS) -lc -lcompiler_rt -lc++-noexcept -lc++abi-noexcept -lc_rt_wasm -o $@

image/ktx2/ktx2-r8g8b8a8-or-b8g8r8a8-srgb-to-jxl-lossless.wasm: $(FJXL_KTX_CLANG_RAW_WASM)
	$(EMSDK_WASM_OPT) -O3 --enable-simd --enable-bulk-memory --strip-debug --strip-producers $< -o $@

components: image/ktx2/ktx2-r8g8b8a8-or-b8g8r8a8-srgb-to-jxl-lossless.wasm

$(LIBJXL_STAMP): $(LIBJXL_SOURCE_FILES) $(LIBJXL_ROOT)/CMakeLists.txt
	mkdir -p $(LIBJXL_BUILD) $(LIBJXL_EM_CACHE)
	env EM_CACHE=$(LIBJXL_EM_CACHE) mise exec emsdk@$(LIBJXL_EMSDK_VERSION) -- emcmake cmake -S $(LIBJXL_ROOT) -B $(LIBJXL_BUILD) -G 'Unix Makefiles' -DCMAKE_BUILD_TYPE=Release -DBUILD_SHARED_LIBS=OFF -DBUILD_TESTING=OFF -DCMAKE_HAVE_LIBC_PTHREAD=1 -DJPEGXL_ENABLE_TOOLS=OFF -DJPEGXL_ENABLE_DEVTOOLS=OFF -DJPEGXL_ENABLE_EXAMPLES=OFF -DJPEGXL_ENABLE_BENCHMARK=OFF -DJPEGXL_ENABLE_DOXYGEN=OFF -DJPEGXL_ENABLE_MANPAGES=OFF -DJPEGXL_ENABLE_JNI=OFF -DJPEGXL_ENABLE_SJPEG=OFF -DJPEGXL_ENABLE_OPENEXR=OFF -DJPEGXL_ENABLE_VIEWERS=OFF -DJPEGXL_ENABLE_PLUGINS=OFF -DJPEGXL_ENABLE_FUZZERS=OFF -DJPEGXL_ENABLE_TRANSCODE_JPEG=OFF -DJPEGXL_ENABLE_BOXES=OFF -DJPEGXL_ENABLE_WASM_THREADS=OFF -DJPEGXL_BUNDLE_LIBPNG=OFF -DJPEGXL_ENABLE_SKCMS=ON -DJPEGXL_ENABLE_HWY_WASM=ON -DJPEGXL_ENABLE_HWY_WASM_EMU256=OFF
	env EM_CACHE=$(LIBJXL_EM_CACHE) mise exec emsdk@$(LIBJXL_EMSDK_VERSION) -- cmake --build $(LIBJXL_BUILD) --target jxl -j 8
	touch $@

LIBJXL_LOSSY_EXPORTS := render input_ptr input_bytes_cap output_bytes_cap input_content_type_ptr input_content_type_size output_content_type_ptr output_content_type_size uniform_set_distance uniform_set_effort encoded_channel_count last_failure_stage last_encoder_error arena_peak_bytes arena_live_bytes arena_allocation_count arena_largest_allocation arena_failed_allocation arena_free_count arena_free_unmatched_count __wasm_call_ctors
LIBJXL_LOSSY_EXPORT_FLAGS := $(foreach name,$(LIBJXL_LOSSY_EXPORTS),-Wl,--export=$(name))
$(LIBJXL_LOSSY_RAW_WASM): image/ktx2/ktx2-r8g8b8a8-or-b8g8r8a8-srgb-to-jxl-lossy.cpp image/lib/ktx2-rgba8-srgb.h $(LIBJXL_STAMP)
	env EM_CACHE=$(LIBJXL_EM_CACHE) mise exec emsdk@$(LIBJXL_EMSDK_VERSION) -- em++ -std=c++17 -O3 -msimd128 -mbulk-memory -fno-exceptions -fno-rtti -fno-threadsafe-statics -fno-builtin-malloc -fno-builtin-calloc -fno-builtin-realloc -fno-builtin-free -DJXL_STATIC_DEFINE -DNDEBUG -I$(LIBJXL_ROOT)/lib/include -I$(LIBJXL_BUILD)/lib/include -Iimage/lib $< $(LIBJXL_BUILD)/lib/libjxl.a $(LIBJXL_BUILD)/lib/libjxl_cms.a $(LIBJXL_BUILD)/third_party/highway/libhwy.a $(LIBJXL_BUILD)/third_party/brotli/libbrotlienc.a $(LIBJXL_BUILD)/third_party/brotli/libbrotlicommon.a -Wl,--no-entry -Wl,--initial-memory=805306368 $(LIBJXL_LOSSY_EXPORT_FLAGS) -sSTANDALONE_WASM=1 -sALLOW_MEMORY_GROWTH=0 -sMALLOC=none -sERROR_ON_UNDEFINED_SYMBOLS=1 -o $@

image/ktx2/ktx2-r8g8b8a8-or-b8g8r8a8-srgb-to-jxl-lossy.wasm: $(LIBJXL_LOSSY_RAW_WASM)
	cp $< $@
	chmod 644 $@

components: image/ktx2/ktx2-r8g8b8a8-or-b8g8r8a8-srgb-to-jxl-lossy.wasm

$(AVIF_AOM_STAMP): $(AVIF_AOM_SOURCE_FILES) $(AVIF_COMPAT_ROOT)/setjmp.h
	rm -rf $(AVIF_AOM_BUILD)
	$(EMSDK_EMCMAKE) cmake -S $(LIBAOM_ROOT) -B $(AVIF_AOM_BUILD) -G 'Unix Makefiles' -DCMAKE_BUILD_TYPE=Release -DAOM_TARGET_CPU=generic -DENABLE_TESTS=OFF -DENABLE_DOCS=OFF -DENABLE_EXAMPLES=OFF -DENABLE_NASM=OFF -DCONFIG_AV1_DECODER=1 -DCONFIG_AV1_ENCODER=1 -DCONFIG_MULTITHREAD=0 -DCONFIG_RUNTIME_CPU_DETECT=0 -DCONFIG_WEBM_IO=0 -DCONFIG_ACCOUNTING=0 -DCONFIG_INSPECTION=0 -DBUILD_SHARED_LIBS=OFF -DCMAKE_C_FLAGS='$(AVIF_CMAKE_C_FLAGS)'
	env EM_CACHE=$(EMCC_CACHE) cmake --build $(AVIF_AOM_BUILD) --target aom
	touch $@

$(AVIF_LIBAVIF_STAMP): $(AVIF_LIBAVIF_SOURCE_FILES) $(AVIF_AOM_STAMP) $(AVIF_COMPAT_ROOT)/setjmp.h
	rm -rf $(AVIF_LIBAVIF_BUILD)
	$(EMSDK_EMCMAKE) cmake -S $(LIBAVIF_ROOT) -B $(AVIF_LIBAVIF_BUILD) -G 'Unix Makefiles' -DCMAKE_BUILD_TYPE=Release -DBUILD_SHARED_LIBS=OFF -DAVIF_CODEC_AOM=SYSTEM -DAVIF_CODEC_AOM_DECODE=ON -DAVIF_CODEC_AOM_ENCODE=ON -DAVIF_LIBYUV=OFF -DAVIF_LIBSHARPYUV=OFF -DAVIF_BUILD_APPS=OFF -DAVIF_BUILD_TESTS=OFF -DAVIF_JPEG=OFF -DAVIF_ZLIBPNG=OFF -DAOM_INCLUDE_DIR=$(LIBAOM_ROOT) -DAOM_LIBRARY=$(AVIF_AOM_BUILD)/libaom.a -DCMAKE_C_FLAGS='$(AVIF_CMAKE_C_FLAGS)'
	env EM_CACHE=$(EMCC_CACHE) cmake --build $(AVIF_LIBAVIF_BUILD) --target avif_static
	touch $@

$(AVIF_CLANG_RAW_WASM): image/bmp/bmp-b8g8r8a8-srgb-to-avif-lossy.c $(AVIF_LIBAVIF_STAMP) $(AVIF_AOM_STAMP) $(EMSDK_LTO_STAMP)
	$(EMSDK_CLANG) --target=wasm32-unknown-emscripten --sysroot=$(EMSDK_SYSROOT) -I$(AVIF_COMPAT_ROOT) -isystem $(EMSDK_SYSROOT)/include/compat -I$(LIBAVIF_ROOT)/include -I$(LIBAOM_ROOT) -I$(AVIF_AOM_BUILD) -O3 -flto -fno-builtin-malloc -fno-builtin-calloc -fno-builtin-realloc -fno-builtin-free -fno-builtin-setjmp -fno-builtin-longjmp -DNDEBUG -nostdlib -Wl,--gc-sections $(AVIF_CLANG_WRAP_FLAGS) $< $(AVIF_LIBAVIF_BUILD)/libavif_internal.a $(AVIF_AOM_BUILD)/libaom.a -L$(EMSDK_LTO_LIBDIR) -Wl,--no-entry -Wl,--initial-memory=$(ZIG_WASM_MAX_MEMORY) -Wl,--max-memory=$(ZIG_WASM_MAX_MEMORY) $(WASM_STACK_FLAG) $(AVIF_CLANG_EXPORT_FLAGS) -lc -lcompiler_rt -lc_rt_wasm -lstandalonewasm -o $@

image/bmp/bmp-b8g8r8a8-srgb-to-avif-lossy.wasm: $(AVIF_CLANG_RAW_WASM)
	$(EMSDK_WASM_OPT) -O3 --enable-simd --enable-bulk-memory --strip-debug --strip-producers $< -o $@

$(AVIF_KTX_CLANG_RAW_WASM): image/ktx2/ktx2-r8g8b8a8-or-b8g8r8a8-srgb-to-avif-lossy.c image/bmp/bmp-b8g8r8a8-srgb-to-avif-lossy.c image/lib/ktx2-rgba8-srgb.h $(AVIF_LIBAVIF_STAMP) $(AVIF_AOM_STAMP) $(EMSDK_LTO_STAMP)
	$(EMSDK_CLANG) --target=wasm32-unknown-emscripten --sysroot=$(EMSDK_SYSROOT) -I$(AVIF_COMPAT_ROOT) -isystem $(EMSDK_SYSROOT)/include/compat -I$(LIBAVIF_ROOT)/include -I$(LIBAOM_ROOT) -I$(AVIF_AOM_BUILD) -O3 -flto -fno-builtin-malloc -fno-builtin-calloc -fno-builtin-realloc -fno-builtin-free -fno-builtin-setjmp -fno-builtin-longjmp -DNDEBUG -nostdlib -Wl,--gc-sections $(AVIF_CLANG_WRAP_FLAGS) $< $(AVIF_LIBAVIF_BUILD)/libavif_internal.a $(AVIF_AOM_BUILD)/libaom.a -L$(EMSDK_LTO_LIBDIR) -Wl,--no-entry -Wl,--initial-memory=$(ZIG_WASM_MAX_MEMORY) -Wl,--max-memory=$(ZIG_WASM_MAX_MEMORY) $(WASM_STACK_FLAG) $(AVIF_CLANG_EXPORT_FLAGS) -lc -lcompiler_rt -lc_rt_wasm -lstandalonewasm -o $@

image/ktx2/ktx2-r8g8b8a8-or-b8g8r8a8-srgb-to-avif-lossy.wasm: $(AVIF_KTX_CLANG_RAW_WASM)
	$(EMSDK_WASM_OPT) -O3 --enable-simd --enable-bulk-memory --strip-debug --strip-producers $< -o $@

$(AVIF_DEC_KTX_CLANG_RAW_WASM): image/avif/avif-to-ktx2-r8g8b8a8-srgb.c image/bmp/bmp-b8g8r8a8-srgb-to-avif-lossy.c image/lib/ktx2-rgba8-srgb.h $(AVIF_LIBAVIF_STAMP) $(AVIF_AOM_STAMP) $(EMSDK_LTO_STAMP)
	$(EMSDK_CLANG) --target=wasm32-unknown-emscripten --sysroot=$(EMSDK_SYSROOT) -I$(AVIF_COMPAT_ROOT) -isystem $(EMSDK_SYSROOT)/include/compat -I$(LIBAVIF_ROOT)/include -I$(LIBAOM_ROOT) -I$(AVIF_AOM_BUILD) -O3 -flto -fno-builtin-malloc -fno-builtin-calloc -fno-builtin-realloc -fno-builtin-free -fno-builtin-setjmp -fno-builtin-longjmp -DNDEBUG -nostdlib -Wl,--gc-sections $(AVIF_CLANG_WRAP_FLAGS) $< $(AVIF_LIBAVIF_BUILD)/libavif_internal.a $(AVIF_AOM_BUILD)/libaom.a -L$(EMSDK_LTO_LIBDIR) -Wl,--no-entry -Wl,--initial-memory=$(ZIG_WASM_MAX_MEMORY) -Wl,--max-memory=$(ZIG_WASM_MAX_MEMORY) $(WASM_STACK_FLAG) $(AVIF_DEC_CLANG_EXPORT_FLAGS) -lc -lcompiler_rt -lc_rt_wasm -lstandalonewasm -o $@

image/avif/avif-to-ktx2-r8g8b8a8-srgb.wasm: $(AVIF_DEC_KTX_CLANG_RAW_WASM)
	$(EMSDK_WASM_OPT) -O3 --enable-simd --enable-bulk-memory --strip-debug --strip-producers $< -o $@

$(MOZJPEG_STAMP): $(shell find $(MOZJPEG_ROOT) -type f) $(EMSDK_LTO_STAMP)
	rm -rf $(MOZJPEG_BUILD)
	$(EMSDK_EMCMAKE) cmake -S $(MOZJPEG_ROOT) -B $(MOZJPEG_BUILD) -G 'Unix Makefiles' -DCMAKE_POLICY_VERSION_MINIMUM=3.5 -DCMAKE_BUILD_TYPE=Release -DENABLE_SHARED=OFF -DENABLE_STATIC=ON -DWITH_SIMD=OFF -DWITH_TURBOJPEG=OFF -DWITH_JAVA=OFF -DWITH_12BIT=OFF -DWITH_ARITH_ENC=OFF -DWITH_ARITH_DEC=OFF -DPNG_SUPPORTED=OFF -DCMAKE_C_FLAGS='$(MOZJPEG_CMAKE_C_FLAGS)'
	env EM_CACHE=$(EMCC_CACHE) cmake --build $(MOZJPEG_BUILD) --target jpeg-static
	touch $@

$(MOZJPEG_CLANG_RAW_WASM): image/bmp/bmp-b8g8r8a8-srgb-to-jpeg-lossy.c $(MOZJPEG_STAMP) $(EMSDK_LTO_STAMP)
	$(EMSDK_CLANG) --target=wasm32-unknown-emscripten --sysroot=$(EMSDK_SYSROOT) -I$(MOZJPEG_BUILD) -I$(MOZJPEG_ROOT) -isystem $(EMSDK_SYSROOT)/include/compat -O3 -flto -fno-builtin-malloc -fno-builtin-calloc -fno-builtin-realloc -fno-builtin-free -mbulk-memory -DNDEBUG -nostdlib -Wl,--gc-sections $< $(MOZJPEG_BUILD)/libjpeg.a -L$(EMSDK_LTO_LIBDIR) -Wl,--no-entry -Wl,--initial-memory=$(ZIG_WASM_MAX_MEMORY) -Wl,--max-memory=$(ZIG_WASM_MAX_MEMORY) $(WASM_STACK_FLAG) $(MOZJPEG_CLANG_EXPORT_FLAGS) -lc -lcompiler_rt -lc_rt_wasm -lstandalonewasm -o $@

image/bmp/bmp-b8g8r8a8-srgb-to-jpeg-lossy.wasm: $(MOZJPEG_CLANG_RAW_WASM)
	$(EMSDK_WASM_OPT) -O3 --enable-bulk-memory --strip-debug --strip-producers $< -o $@

$(MOZJPEG_KTX_CLANG_RAW_WASM): image/ktx2/ktx2-r8g8b8a8-or-b8g8r8a8-srgb-to-jpeg-lossy.c image/bmp/bmp-b8g8r8a8-srgb-to-jpeg-lossy.c image/lib/ktx2-rgba8-srgb.h $(MOZJPEG_STAMP) $(EMSDK_LTO_STAMP)
	$(EMSDK_CLANG) --target=wasm32-unknown-emscripten --sysroot=$(EMSDK_SYSROOT) -I$(MOZJPEG_BUILD) -I$(MOZJPEG_ROOT) -isystem $(EMSDK_SYSROOT)/include/compat -O3 -flto -fno-builtin-malloc -fno-builtin-calloc -fno-builtin-realloc -fno-builtin-free -mbulk-memory -DNDEBUG -nostdlib -Wl,--gc-sections $< $(MOZJPEG_BUILD)/libjpeg.a -L$(EMSDK_LTO_LIBDIR) -Wl,--no-entry -Wl,--initial-memory=$(ZIG_WASM_MAX_MEMORY) -Wl,--max-memory=$(ZIG_WASM_MAX_MEMORY) $(WASM_STACK_FLAG) $(MOZJPEG_CLANG_EXPORT_FLAGS) -lc -lcompiler_rt -lc_rt_wasm -lstandalonewasm -o $@

image/ktx2/ktx2-r8g8b8a8-or-b8g8r8a8-srgb-to-jpeg-lossy.wasm: $(MOZJPEG_KTX_CLANG_RAW_WASM)
	$(EMSDK_WASM_OPT) -O3 --enable-bulk-memory --strip-debug --strip-producers $< -o $@

$(MOZJPEG_DEC_KTX_CLANG_RAW_WASM): image/jpeg/jpeg-to-ktx2-r8g8b8a8-srgb.c image/lib/ktx2-rgba8-srgb.h $(MOZJPEG_STAMP) $(EMSDK_LTO_STAMP)
	$(EMSDK_CLANG) --target=wasm32-unknown-emscripten --sysroot=$(EMSDK_SYSROOT) -I$(MOZJPEG_BUILD) -I$(MOZJPEG_ROOT) -isystem $(EMSDK_SYSROOT)/include/compat -O3 -flto -fno-builtin-malloc -fno-builtin-calloc -fno-builtin-realloc -fno-builtin-free -mbulk-memory -DNDEBUG -nostdlib -Wl,--gc-sections $< $(MOZJPEG_BUILD)/libjpeg.a -L$(EMSDK_LTO_LIBDIR) -Wl,--no-entry -Wl,--initial-memory=$(ZIG_WASM_MAX_MEMORY) -Wl,--max-memory=$(ZIG_WASM_MAX_MEMORY) $(WASM_STACK_FLAG) $(MOZJPEG_DEC_KTX_CLANG_EXPORT_FLAGS) -lc -lcompiler_rt -lc_rt_wasm -lstandalonewasm -o $@

image/jpeg/jpeg-to-ktx2-r8g8b8a8-srgb.wasm: $(MOZJPEG_DEC_KTX_CLANG_RAW_WASM)
	$(EMSDK_WASM_OPT) -O3 --enable-bulk-memory --strip-debug --strip-producers $< -o $@

$(LAME_CLANG_RAW_WASM): audio/wav/wav-to-mp3-lossy.c $(LAME_C_SOURCES) $(LAME_ROOT)/qip/config.h $(EMSDK_LTO_STAMP)
	$(EMSDK_CLANG) --target=wasm32-unknown-emscripten --sysroot=$(EMSDK_SYSROOT) -I$(LAME_ROOT)/qip -I$(LAME_ROOT) -I$(LAME_ROOT)/include -I$(LAME_ROOT)/libmp3lame -isystem $(EMSDK_SYSROOT)/include/compat $(LAME_CLANG_FLAGS) -nostdlib -Wl,--gc-sections $(LAME_CLANG_WRAP_FLAGS) $(filter %.c,$^) -L$(EMSDK_LTO_LIBDIR) -Wl,--no-entry -Wl,--initial-memory=$(ZIG_WASM_MAX_MEMORY) -Wl,--max-memory=$(ZIG_WASM_MAX_MEMORY) $(WASM_STACK_FLAG) $(LAME_CLANG_EXPORT_FLAGS) -lc -lcompiler_rt -lc_rt_wasm -lstandalonewasm -o $@

audio/wav/wav-to-mp3-lossy.wasm: $(LAME_CLANG_RAW_WASM)
	$(EMSDK_WASM_OPT) -O3 --enable-bulk-memory --strip-debug --strip-producers $< -o $@

image/jpeg/jpeg-to-ktx2-r8g8b8a8-srgb-zig-progressive.wasm: image/jpeg/jpeg-to-ktx2-r8g8b8a8-srgb.zig image/lib/ktx2-rgba8-srgb.zig
	$(ZIG_ENV) zig build-exe $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) --dep ktx2_rgba8_srgb -Mroot=$< -Mktx2_rgba8_srgb=image/lib/ktx2-rgba8-srgb.zig -femit-bin=$@

$(LCMS_CLANG_RAW_WASM): image/bmp/bmp-b8g8r8a8-icc-to-srgb.c $(LCMS_C_SOURCES) $(EMSDK_LTO_STAMP)
	$(EMSDK_CLANG) --target=wasm32-unknown-emscripten --sysroot=$(EMSDK_SYSROOT) -I$(LCMS_ROOT)/include -I$(LCMS_ROOT)/src -isystem $(EMSDK_SYSROOT)/include/compat -O3 -flto -fno-builtin-malloc -fno-builtin-calloc -fno-builtin-realloc -fno-builtin-free $(LCMS_CLANG_FEATURE_FLAGS) -DNDEBUG -nostdlib -Wl,--gc-sections $(LCMS_CLANG_WRAP_FLAGS) $(filter %.c,$^) -L$(EMSDK_LTO_LIBDIR) -Wl,--no-entry -Wl,--initial-memory=$(LCMS_WASM_MAX_MEMORY) -Wl,--max-memory=$(LCMS_WASM_MAX_MEMORY) $(WASM_STACK_FLAG) $(LCMS_CLANG_EXPORT_FLAGS) -lc -lcompiler_rt -lc_rt_wasm -lstandalonewasm -o $@

image/bmp/bmp-b8g8r8a8-icc-to-srgb.wasm: $(LCMS_CLANG_RAW_WASM)
	$(EMSDK_WASM_OPT) -O3 --enable-simd --enable-bulk-memory --strip-debug --strip-producers $< -o $@

text/unicode-17-lowercase.wasm: text/lib/unicode-17-lowercase-tables.zig text/lib/utf8.zig
text/unicode-17-uppercase.wasm: text/lib/unicode-17-uppercase-tables.zig text/lib/utf8.zig
text/unicode-17-normalize-nfc.wasm: ZIG_WASM_FLAGS += -mcpu=generic+bulk_memory
text/unicode-17-normalize-nfc.wasm: text/lib/unicode-17-nfc-singletons.zig
text/iso-4217-alpha-to-numeric.wasm: text/lib/iso-4217-alpha-numeric-table.zig
text/bcp47-must-be-well-formed.wasm: text/lib/bcp47.zig
text/bcp47-must-be-valid.wasm: text/lib/bcp47.zig text/lib/bcp47-registry.zig

bytes/zlib-compress-dynamic-huffman-opt.wasm: bytes/lib/deflate.zig
image/bmp/bmp-to-png.wasm: image/bmp/lib/deflate.zig image/bmp/lib/inflate.zig
image/ktx2/ktx2-r8g8b8a8-or-b8g8r8a8-srgb-to-png.wasm: image/ktx2/ktx2-r8g8b8a8-or-b8g8r8a8-srgb-to-png.zig image/bmp/bmp-to-png.zig image/bmp/lib/deflate.zig image/bmp/lib/inflate.zig image/lib/ktx2-rgba8-srgb.zig image/lib/ktx2-bgra8-srgb.zig
	$(ZIG_ENV) zig build-exe $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) --dep png_encoder_impl -Mroot=$< --dep ktx2_rgba8_srgb --dep ktx2_bgra8_srgb -Mpng_encoder_impl=image/bmp/bmp-to-png.zig -Mktx2_rgba8_srgb=image/lib/ktx2-rgba8-srgb.zig -Mktx2_bgra8_srgb=image/lib/ktx2-bgra8-srgb.zig -femit-bin=$@
bytes/zlib-decompress.wasm: bytes/lib/inflate.zig bytes/lib/deflate.zig
bytes/gzip-compress.wasm bytes/bgzf-compress.wasm: bytes/lib/gzip.zig bytes/lib/inflate.zig bytes/lib/deflate.zig
bytes/gzip-decompress.wasm bytes/bgzf-decompress.wasm: bytes/lib/gzip.zig bytes/lib/inflate.zig bytes/lib/deflate.zig
image/png/png-to-bmp-b8g8r8a8-srgb.wasm image/png/png-to-bmp-b8g8r8a8-srgb-simd.wasm: image/png/lib/inflate.zig image/png/lib/deflate.zig
image/png/png-to-ktx2-r8g8b8a8-srgb.wasm: image/png/png-to-ktx2-r8g8b8a8-srgb.zig image/png/png-to-bmp-b8g8r8a8-srgb.zig image/png/lib/inflate.zig image/png/lib/deflate.zig image/lib/ktx2-rgba8-srgb.zig
	$(ZIG_ENV) zig build-exe $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) --dep ktx2_rgba8_srgb -Mroot=$< -Mktx2_rgba8_srgb=image/lib/ktx2-rgba8-srgb.zig -femit-bin=$@

text/html/html-to-svg-inter-paths.wasm: text/html/html-to-svg-inter-paths.zig text/lib/inter_display_latin_paths.zig text/lib/inter_display_bold_latin_paths.zig
	$(ZIG_ENV) zig build-exe $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) --dep inter_regular --dep inter_bold -Mroot=$< -Minter_regular=text/lib/inter_display_latin_paths.zig -Minter_bold=text/lib/inter_display_bold_latin_paths.zig -femit-bin=$@

# One source, three builds: see the header of application/json/x-post-to-svg.zig.
X_POST_TO_SVG_MODULES := --dep font_regular --dep font_bold --dep x_post_variant -Mroot=application/json/x-post-to-svg.zig -Mfont_regular=text/lib/inter_display_latin_paths.zig -Mfont_bold=text/lib/inter_display_bold_latin_paths.zig
X_POST_TO_SVG_DEPS := application/json/x-post-to-svg.zig text/lib/inter_display_latin_paths.zig text/lib/inter_display_bold_latin_paths.zig
application/json/x-post-to-svg.wasm: $(X_POST_TO_SVG_DEPS) application/json/lib/x-post-variant-text.zig
	$(ZIG_ENV) zig build-exe $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) $(X_POST_TO_SVG_MODULES) -Mx_post_variant=application/json/lib/x-post-variant-text.zig -femit-bin=$@
multipart/related/x-post-to-svg-inter-paths.wasm: $(X_POST_TO_SVG_DEPS) application/json/lib/x-post-variant-related.zig
	@mkdir -p $(dir $@)
	$(ZIG_ENV) zig build-exe $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) $(X_POST_TO_SVG_MODULES) -Mx_post_variant=application/json/lib/x-post-variant-related.zig -femit-bin=$@
application/json/x-post-image-urls.wasm: $(X_POST_TO_SVG_DEPS) application/json/lib/x-post-variant-image-urls.zig
	$(ZIG_ENV) zig build-exe $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) $(X_POST_TO_SVG_MODULES) -Mx_post_variant=application/json/lib/x-post-variant-image-urls.zig -femit-bin=$@

# The related build with X's Chirp font. Chirp is not freely licensed, so the
# font modules and the .wasm are gitignored, left out of components-zig-wasm,
# and only built on request from fonts you supply. Override the paths with
# make X_POST_CHIRP_REGULAR=... X_POST_CHIRP_BOLD=...
X_POST_CHIRP_REGULAR ?= text/lib/chirp_regular_latin_paths.zig
X_POST_CHIRP_BOLD ?= text/lib/chirp_bold_latin_paths.zig
X_POST_CHIRP_MODULES := --dep font_regular --dep font_bold --dep x_post_variant -Mroot=application/json/x-post-to-svg.zig -Mfont_regular=$(X_POST_CHIRP_REGULAR) -Mfont_bold=$(X_POST_CHIRP_BOLD)
multipart/related/x-post-to-svg-chirp-paths.wasm: application/json/x-post-to-svg.zig $(X_POST_CHIRP_REGULAR) $(X_POST_CHIRP_BOLD) application/json/lib/x-post-variant-related.zig
	@mkdir -p $(dir $@)
	$(ZIG_ENV) zig build-exe $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) $(X_POST_CHIRP_MODULES) -Mx_post_variant=application/json/lib/x-post-variant-related.zig -femit-bin=$@
$(X_POST_CHIRP_REGULAR) $(X_POST_CHIRP_BOLD):
	@echo "$@ is missing. Chirp is not freely licensed, so it is not in this repository." >&2
	@echo "Generate it from a Chirp TrueType file you have a licence to use, for example:" >&2
	@echo "  node tools/generate-inter-display-zig.mjs --skip-missing Chirp-Regular.ttf $(X_POST_CHIRP_REGULAR)" >&2
	@echo "  node tools/generate-inter-display-zig.mjs --skip-missing Chirp-Bold.ttf $(X_POST_CHIRP_BOLD)" >&2
	@echo "A WOFF2 file needs converting to TTF first, for example with woff2_decompress." >&2
	@exit 1

text/html/autolink-https.wasm: text/html/autolink-https.c
	$(ZIG_ENV) zig cc $< -target wasm32-freestanding -nostdlib -Wl,--no-entry $(WASM_STACK_FLAG) -Wl,--max-memory=$(ZIG_WASM_MAX_MEMORY) -Wl,--export=render -Wl,--export-memory -Wl,--export=input_ptr -Wl,--export=input_utf8_cap -Wl,--export=output_utf8_cap -mbulk-memory -Oz -o $@

text/html/html-link-extractor.wasm: text/html/html-link-extractor.c
	$(ZIG_ENV) zig cc $< -target wasm32-freestanding -nostdlib -Wl,--no-entry $(WASM_STACK_FLAG) -Wl,--max-memory=$(ZIG_WASM_MAX_MEMORY) -Wl,--export=render -Wl,--export-memory -Wl,--export=input_ptr -Wl,--export=input_utf8_cap -Wl,--export=output_utf8_cap -mbulk-memory -Oz -o $@

define COMPONENT_C_RULE
$(1)/%.wasm: $(1)/%.c
	$$(ZIG_ENV) zig cc $$< -target wasm32-freestanding -nostdlib -Wl,--no-entry $$(WASM_STACK_FLAG) -Wl,--max-memory=$$(ZIG_WASM_MAX_MEMORY) -Wl,--export=render -Wl,--export-memory -Wl,--export=input_ptr -Wl,--export=input_utf8_cap -Wl,--export=output_utf8_cap -Oz -o $$@
endef
$(foreach dir,$(COMPONENT_DIRS),$(eval $(call COMPONENT_C_RULE,$(dir))))

text/base64-decode-c.wasm: text/base64-decode-c.c
	$(ZIG_ENV) zig cc $< -target wasm32-freestanding -nostdlib -O3 -Wl,--no-entry $(WASM_STACK_FLAG) -Wl,--max-memory=$(ZIG_WASM_MAX_MEMORY) -Wl,--export=render -Wl,--export-memory -Wl,--export=input_ptr -Wl,--export=input_utf8_cap -Wl,--export=output_bytes_cap -Wl,--export=failure_modes_per_input_offset -o $@

text/base64-decode-c-simd.wasm: text/base64-decode-c.c
	$(ZIG_ENV) zig cc $< -target wasm32-freestanding -nostdlib -O3 -msimd128 -DQIP_SIMD -Wl,--no-entry $(WASM_STACK_FLAG) -Wl,--max-memory=$(ZIG_WASM_MAX_MEMORY) -Wl,--export=render -Wl,--export-memory -Wl,--export=input_ptr -Wl,--export=input_utf8_cap -Wl,--export=output_bytes_cap -Wl,--export=failure_modes_per_input_offset -o $@

define COMPONENT_ZIG_RULE
$(1)/%.wasm: $(1)/%.zig
	$$(ZIG_ENV) zig build-exe $$< $$(ZIG_WASM_FLAGS) --max-memory=$$(ZIG_WASM_MAX_MEMORY) -femit-bin=$$@
endef
$(foreach dir,$(COMPONENT_DIRS),$(eval $(call COMPONENT_ZIG_RULE,$(dir))))

text/base64-decode-zig.wasm: ZIG_WASM_FLAGS := -target wasm32-freestanding -O ReleaseFast -fno-entry -rdynamic --stack 65536
text/base64-decode-zig-simd.wasm: ZIG_WASM_FLAGS := -target wasm32-freestanding -O ReleaseFast -fno-entry -rdynamic --stack 65536 -mcpu=generic+simd128

text/base64-decode-odin.wasm: text/base64-decode-odin.odin
	odin build $< -file -target:freestanding_wasm32 -no-entry-point -no-bounds-check -o:speed -extra-linker-flags:"-z stack-size=65536 --max-memory=$(ODIN_WASM_MAX_MEMORY)" -out:$@

text/base64-decode-odin-simd.wasm: text/base64-decode-odin-simd.odin
	odin build $< -file -target:freestanding_wasm32 -no-entry-point -no-bounds-check -o:speed -strict-target-features -target-features:simd128 -extra-linker-flags:"-z stack-size=65536 --max-memory=$(ODIN_WASM_MAX_MEMORY)" -out:$@

text/hello-odin.wasm: text/hello-odin.odin
	odin build $< -file -target:freestanding_wasm32 -no-entry-point -no-bounds-check -extra-linker-flags:"--max-memory=$(ODIN_WASM_MAX_MEMORY)" -out:$@

application/x-ndjson/ndjson-count.wasm: ODIN_WASM_MAX_MEMORY = 9437184
application/x-ndjson/ndjson-count.wasm: application/x-ndjson/ndjson-count.odin
	odin build $< -file -target:freestanding_wasm32 -no-entry-point -no-bounds-check -o:speed -extra-linker-flags:"-z stack-size=65536 --strip-all --max-memory=$(ODIN_WASM_MAX_MEMORY)" -out:$@

application/x-ndjson/ndjson-must-be-valid.wasm: ODIN_WASM_MAX_MEMORY = 9437184
application/x-ndjson/ndjson-must-be-valid.wasm: application/x-ndjson/ndjson-must-be-valid.odin application/x-ndjson/lib/json_scan.odin
	odin build $< -file -target:freestanding_wasm32 -no-entry-point -no-bounds-check -o:speed -extra-linker-flags:"-z stack-size=65536 --strip-all --max-memory=$(ODIN_WASM_MAX_MEMORY)" -out:$@

application/x-ndjson/ndjson-to-json-array.wasm: ODIN_WASM_MAX_MEMORY = 9437184
application/x-ndjson/ndjson-to-json-array.wasm: application/x-ndjson/ndjson-to-json-array.odin application/x-ndjson/lib/json_scan.odin
	odin build $< -file -target:freestanding_wasm32 -no-entry-point -no-bounds-check -o:speed -extra-linker-flags:"-z stack-size=65536 --strip-all --max-memory=$(ODIN_WASM_MAX_MEMORY)" -out:$@

application/x-ndjson/json-array-to-ndjson.wasm: ODIN_WASM_MAX_MEMORY = 9437184
application/x-ndjson/json-array-to-ndjson.wasm: application/x-ndjson/json-array-to-ndjson.odin application/x-ndjson/lib/json_scan.odin
	odin build $< -file -target:freestanding_wasm32 -no-entry-point -no-bounds-check -o:speed -extra-linker-flags:"-z stack-size=65536 --strip-all --max-memory=$(ODIN_WASM_MAX_MEMORY)" -out:$@

text/wc-odin.wasm: ODIN_WASM_MAX_MEMORY = 6291456
text/wc-odin.wasm: text/wc-odin.odin
	odin build $< -file -target:freestanding_wasm32 -no-entry-point -no-bounds-check -extra-linker-flags:"--max-memory=$(ODIN_WASM_MAX_MEMORY)" -out:$@

text/shortcode-to-emoji-odin.wasm: text/shortcode-to-emoji-odin.odin
	odin build $< -file -target:freestanding_wasm32 -no-entry-point -no-bounds-check -extra-linker-flags:"--max-memory=$(ODIN_WASM_MAX_MEMORY)" -out:$@

text/utf8-must-be-valid-odin.wasm: ODIN_WASM_MAX_MEMORY = 3145728
text/utf8-must-be-valid-odin.wasm: text/utf8-must-be-valid-odin.odin
	odin build $< -file -target:freestanding_wasm32 -no-entry-point -no-bounds-check -extra-linker-flags:"--max-memory=$(ODIN_WASM_MAX_MEMORY)" -out:$@

image/ktx2/ktx2-rgba32float-bt709-linear-resize-up-mitchell-odin-simd.wasm: ODIN_WASM_MAX_MEMORY = 1073741824
image/ktx2/ktx2-rgba32float-bt709-linear-resize-up-mitchell-odin-simd.wasm: image/ktx2/ktx2-rgba32float-bt709-linear-resize-up-mitchell-odin-simd.odin
	odin build $< -file -target:freestanding_wasm32 -no-entry-point -no-bounds-check -o:speed -strict-target-features -target-features:simd128 -extra-linker-flags:"--max-memory=$(ODIN_WASM_MAX_MEMORY)" -out:$@

# Port of text/wat/wat-to-wasm.zig with the same buffers and tables, so the
# same memory ceiling. -o:speed is about a third faster here but half as
# large again, so this builds for size.
text/wat/wat-to-wasm-odin.wasm: ODIN_WASM_MAX_MEMORY = 27262976
text/wat/wat-to-wasm-odin.wasm: text/wat/wat-to-wasm-odin.odin
	odin build $< -file -target:freestanding_wasm32 -no-entry-point -no-bounds-check -o:size -extra-linker-flags:"-z stack-size=65536 --strip-all --max-memory=$(ODIN_WASM_MAX_MEMORY)" -out:$@

image/ktx2/solid-color-to-ktx2-rgba32float-display-p3-linear-odin.wasm: ODIN_WASM_MAX_MEMORY = 134217728
image/ktx2/solid-color-to-ktx2-rgba32float-display-p3-linear-odin.wasm: image/ktx2/solid-color-to-ktx2-rgba32float-display-p3-linear.odin
	odin build $< -file -target:freestanding_wasm32 -no-entry-point -no-bounds-check -o:speed -extra-linker-flags:"--max-memory=$(ODIN_WASM_MAX_MEMORY)" -out:$@

recipes/%.wasm: recipes/%.zig
	$(ZIG_ENV) zig build-exe $< $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) -femit-bin=$@

recipes/text/markdown/65-add-wasm-anchor-type.wasm: recipes/text/markdown/65-add-wasm-anchor-type.zig recipes/lib/html-wasm-anchor-type.zig
	$(ZIG_ENV) zig build-exe $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) --dep html_anchor -Mroot=$< -Mhtml_anchor=recipes/lib/html-wasm-anchor-type.zig -femit-bin=$@

recipes/application/warc/40-add-wasm-anchor-type.wasm: recipes/application/warc/40-add-wasm-anchor-type.zig recipes/application/warc/lib/warc.zig recipes/lib/html-wasm-anchor-type.zig
	$(ZIG_ENV) zig build-exe $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) --dep html_anchor -Mroot=$< -Mhtml_anchor=recipes/lib/html-wasm-anchor-type.zig -femit-bin=$@

recipes/text/html/65-add-wasm-anchor-type.wasm: recipes/text/markdown/65-add-wasm-anchor-type.wasm
	@mkdir -p $(dir $@)
	ln -sf ../markdown/65-add-wasm-anchor-type.wasm $@

recipes/application/warc/10-add-open-graph-image-inter-png.wasm: ZIG_WASM_MAX_MEMORY = 671088640
recipes/application/warc/10-add-open-graph-image-inter-png.wasm: ZIG_WASM_FLAGS += -mcpu=generic+simd128
recipes/application/warc/10-add-open-graph-image-inter-png.wasm: recipes/application/warc/10-add-open-graph-image-inter-png.zig application/warc/warc-add-open-graph-image-inter-png.zig application/warc/lib/warc.zig bytes/lib/deflate.zig bytes/lib/inflate.zig text/lib/inter_display_latin_packed_paths.zig text/lib/inter_display_bold_latin_packed_paths.zig
	@mkdir -p $(dir $@)
	rm -f $@
	$(ZIG_ENV) zig build-exe $(ZIG_WASM_FLAGS) --max-memory=$(ZIG_WASM_MAX_MEMORY) --dep og_image -Mroot=$< --dep deflate --dep inter_regular --dep inter_bold -Mog_image=application/warc/warc-add-open-graph-image-inter-png.zig -Mdeflate=bytes/lib/deflate.zig -Minter_regular=text/lib/inter_display_latin_packed_paths.zig -Minter_bold=text/lib/inter_display_bold_latin_packed_paths.zig -femit-bin=$@

recipes/application/warc/05-text-uri-list-to-redirect.wasm: application/warc/warc-text-uri-list-to-redirect.wasm
	@mkdir -p $(dir $@)
	ln -sf ../../../application/warc/warc-text-uri-list-to-redirect.wasm $@

recipes/application/warc/99-add-custom-element-scripts.wasm: application/warc/warc-add-custom-element-scripts.wasm
	ln -sf ../../../application/warc/warc-add-custom-element-scripts.wasm $@

components-wat-wasm: $(COMPONENT_WAT_TARGETS)
components-wgsl-wasm: $(COMPONENT_WGSL_TARGETS)
components-c-wasm: $(COMPONENT_C_TARGETS)
components-zig-wasm: $(COMPONENT_ZIG_TARGETS)
components-zig-wasm: text/markdown/markdown-basic.wasm
components-zig-wasm: multipart/related/x-post-to-svg-inter-paths.wasm application/json/x-post-image-urls.wasm
components-zig-wasm: text/html/html-page-wrap.wasm
components-zig-wasm: application/warc/warc-apply-main-layout.wasm
components-zig-wasm: recipes/text/markdown/10-markdown-basic.wasm
components-zig-wasm: recipes/text/markdown/80-html-page-wrap.wasm
components-rust-wasm: application/wasm/wasm-validate-core-2.0.wasm image/jxl/jxl-to-ktx2-r8g8b8a8-srgb.wasm

recipes: $(patsubst recipes/text/markdown/%.zig,recipes/text/markdown/%.wasm,$(wildcard recipes/text/markdown/*.zig))
recipes: $(patsubst recipes/application/warc/%.zig,recipes/application/warc/%.wasm,$(wildcard recipes/application/warc/*.zig))
recipes: recipes/application/warc/05-text-uri-list-to-redirect.wasm
recipes: recipes/application/warc/10-add-open-graph-image-inter-png.wasm
recipes: recipes/application/warc/99-add-custom-element-scripts.wasm
recipes: recipes/text/markdown/15-html-code-syntax-highlight-wgsl.wasm
recipes: recipes/text/markdown/16-html-code-syntax-highlight-rust.wasm
recipes: recipes/text/markdown/17-html-code-syntax-highlight-go.wasm
recipes: recipes/text/markdown/18-html-code-syntax-highlight-ruby.wasm
recipes: recipes/text/markdown/19-html-code-syntax-highlight-swift.wasm
recipes: recipes/text/markdown/23-html-code-syntax-highlight-tsx.wasm
recipes: recipes/text/markdown/24-html-code-syntax-highlight-html.wasm
recipes: recipes/text/markdown/28-html-code-syntax-highlight-css.wasm
recipes: recipes/text/markdown/29-add-highlight-stylesheet-night-owl.wasm
recipes: recipes/text/html/65-add-wasm-anchor-type.wasm

components: components-wat-wasm components-wgsl-wasm components-c-wasm components-zig-wasm components-rust-wasm

test: qip components test-go test-node test-qipx-parity test-zig test-snapshot test-comply test-markdown-pathological test-warc-libs test-qip-component-to-c test-qip-component-to-zig test-qip-component-to-swift test-qip-router-help test-base64-decode-variants

.PHONY: test-base64-decode-variants
test-base64-decode-variants: text/base64-decode.wasm text/base64-decode-simd.wasm text/base64-decode-c.wasm text/base64-decode-c-simd.wasm text/base64-decode-zig.wasm text/base64-decode-zig-simd.wasm text/base64-decode-odin.wasm text/base64-decode-odin-simd.wasm
	node test/base64-decode-variants.mjs

.PHONY: test-qip-play-browser
# Drives <qip-play> in Chromium through agent-browser and compares pixels, SVG
# markup and stats against test/browser/qip-play.golden.json. Re-record with
# QIP_PLAY_UPDATE_GOLDEN=1 after an intended change to what it renders.
test-qip-play-browser:
	node --test test/browser/qip-play.mjs

# Copy npm/shared sources into the npm packages that ship them.
.PHONY: npm-shared check-npm-shared
npm-shared:
	node npm/sync-shared.mjs

check-npm-shared:
	node npm/sync-shared.mjs --check

qipx-rust:
	cargo build --manifest-path rust/qipx/Cargo.toml --locked

.PHONY: test-tui-text-input
test-tui-text-input: tui/country-finder.wasm tui/tld-finder.wasm tui/iana-media-type-finder.wasm tui/iana-service-port-finder.wasm tui/browser-compat-finder.wasm tui/caniuse-finder.wasm tui/caniemail-finder.wasm tui/country-finder-old.wasm tui/tld-finder-old.wasm tui/iana-media-type-finder-old.wasm tui/iana-service-port-finder-old.wasm tui/browser-compat-finder-old.wasm tui/caniuse-finder-old.wasm tui/emoji-finder.wasm tui/emoji-finder-old.wasm tui/calendar-gregorian.wasm
	node --test test/finder-content-tui.mjs test/*finder-old-tui.mjs test/emoji-finder-tui.mjs test/qiptui.mjs test/qip-tui.mjs

test-qipx-parity: qip qipx-rust text/hello.wasm text/hello-c.wasm text/trim.wasm bytes/identity.wasm text/utf8-must-be-valid.wasm tui/emoji-finder-old.wasm test/fixtures/uniform-setter-suffix.wasm test/fixtures/uniform-setter-duplicate.wasm
	node --test test/qipx-parity.mjs
	node --test test/qipx-multipart-related.mjs

test-wasm-core-1-spec: application/wasm/wasm-validate-core-1.0.wasm
	@test -n "$(WASM_CORE_1_0_SPEC_DIR)" || (echo "set WASM_CORE_1_0_SPEC_DIR to the WebAssembly spec wg-1.0 checkout" && exit 1)
	node test/wasm-validate-core-1.0-spec.mjs $(WASM_CORE_1_0_SPEC_DIR)

test-wasm-core-2-spec: application/wasm/wasm-validate-core-2.0.wasm
	@test -n "$(WASM_CORE_2_0_SPEC_DIR)" || (echo "set WASM_CORE_2_0_SPEC_DIR to the WebAssembly spec wg-2.0 checkout" && exit 1)
	node test/wasm-validate-core-2.0-spec.mjs $(WASM_CORE_2_0_SPEC_DIR)

test-markdown-pathological: qip text/markdown/gfm-commonmark.0.31.2.wasm
	QIP_BIN=$(QIP_BIN) tools/test-markdown-pathological.sh

test-qip-component-to-c: qip application/wasm/qip-component-to-c.wasm
	wat2wasm test/fixtures/qip-component-to-c-traps.wat -o test/fixtures/qip-component-to-c-traps.wasm
	wat2wasm test/fixtures/qip-component-to-c-floats.wat -o test/fixtures/qip-component-to-c-floats.wasm
	QIP_BIN=$(QIP_BIN) sh test/qip-component-to-c.sh

test-qip-component-to-zig: qip application/wasm/qip-component-to-zig.wasm
	wat2wasm test/fixtures/qip-component-to-zig-traps.wat -o test/fixtures/qip-component-to-zig-traps.wasm
	wat2wasm test/fixtures/qip-component-to-zig-direct.wat -o test/fixtures/qip-component-to-zig-direct.wasm
	wat2wasm test/fixtures/qip-component-to-zig-floats.wat -o test/fixtures/qip-component-to-zig-floats.wasm
	wat2wasm test/fixtures/qip-component-to-zig-float-traps.wat -o test/fixtures/qip-component-to-zig-float-traps.wasm
	wat2wasm test/fixtures/qip-component-to-zig-indirect.wat -o test/fixtures/qip-component-to-zig-indirect.wasm
	QIP_BIN=$(QIP_BIN) ZIG_TEST_FLAGS="$(ZIG_TEST_FLAGS)" sh test/qip-component-to-zig.sh

# Needs the `odin` toolchain, so it is not part of `make test`.
test-qip-component-to-odin: qip application/wasm/qip-component-to-odin.wasm
	wat2wasm test/fixtures/qip-component-to-zig-traps.wat -o test/fixtures/qip-component-to-zig-traps.wasm
	wat2wasm test/fixtures/qip-component-to-zig-direct.wat -o test/fixtures/qip-component-to-zig-direct.wasm
	wat2wasm test/fixtures/qip-component-to-zig-floats.wat -o test/fixtures/qip-component-to-zig-floats.wasm
	wat2wasm test/fixtures/qip-component-to-zig-float-traps.wat -o test/fixtures/qip-component-to-zig-float-traps.wasm
	wat2wasm test/fixtures/qip-component-to-zig-indirect.wat -o test/fixtures/qip-component-to-zig-indirect.wasm
	QIP_BIN=$(QIP_BIN) sh test/qip-component-to-odin.sh

test-qip-component-to-swift: qip application/wasm/qip-component-to-swift.wasm
	wat2wasm test/fixtures/qip-component-to-zig-traps.wat -o test/fixtures/qip-component-to-zig-traps.wasm
	wat2wasm test/fixtures/qip-component-to-zig-direct.wat -o test/fixtures/qip-component-to-zig-direct.wasm
	wat2wasm test/fixtures/qip-component-to-zig-floats.wat -o test/fixtures/qip-component-to-zig-floats.wasm
	wat2wasm test/fixtures/qip-component-to-zig-float-traps.wat -o test/fixtures/qip-component-to-zig-float-traps.wasm
	wat2wasm test/fixtures/qip-component-to-zig-indirect.wat -o test/fixtures/qip-component-to-zig-indirect.wasm
	QIP_BIN=$(QIP_BIN) sh test/qip-component-to-swift.sh

# Large generated Swift functions make this test take several minutes. Keep it
# separate from the routine test target until the backend splits function bodies.
test-qip-component-to-swift-complex: qip application/wasm/qip-component-to-swift.wasm site-static/_og/index.png
	QIP_BIN=$(QIP_BIN) sh test/qip-component-to-swift-complex.sh

test-warc-libs:
	cmp application/warc/lib/warc.zig recipes/application/warc/lib/warc.zig

test-qip-router-help: qip
	QIP_BIN=$(QIP_BIN) sh test/qip-router-help.sh

NDJSON_ODIN_TARGETS := application/x-ndjson/ndjson-count.wasm application/x-ndjson/ndjson-must-be-valid.wasm application/x-ndjson/ndjson-to-json-array.wasm application/x-ndjson/json-array-to-ndjson.wasm

test-node: qip components $(NDJSON_ODIN_TARGETS) recipes/application/warc/25-add-content-size.wasm compliance/warc-connect-search-params.comply.wasm test/fixtures/wasm-debugger-bulk-memory.wasm test/fixtures/wasm-debugger-call-indirect.wasm test/fixtures/qip-content-interpreter-uniforms.wasm test/fixtures/qip-router-get-float-simd.wasm test/fixtures/uniform-setter-suffix.wasm test/fixtures/uniform-setter-duplicate.wasm compliance/qip-router-partial-blocks.comply.wasm
	node --check site/qip-runner.js
	node test/qip-runner-smoke.mjs
	node --test test/bytes-to-sha256.mjs
	node --test test/bytes-to-sri.mjs
	node --test test/json-schema-2020-12-must-be-valid.mjs
	node --test test/json-schema-to-wasm.mjs
	node --test test/gzip-bgzf.mjs
	node --test test/bytes-xor.mjs
	node --test test/ndjson.mjs
	node --test test/zstd.mjs
	node --test test/recipe-finder.mjs
	node --test test/qip-mcp.mjs
	node --test test/content-total-byte-components.mjs
	node --test test/content-component-host.mjs
	node --test test/name-group-value-to-svg-bars.mjs
	node --test examples/nextjs-qip/test/qip-content.test.mjs
	node --test test/html-to-svg-inter-paths.mjs
	node --test test/ansi-sgr.mjs
	node --test test/wasm-to-js.mjs
	node --test test/qipx-rejection.mjs
	node --test test/qipx-multipart-form.mjs
	node --test test/qipx-hosts.mjs
	node --test test/qipx-tui.mjs
	node --test test/qipx-uniforms.mjs
	node npm/sync-shared.mjs --check
	node --test test/qiptui.mjs
	node --test test/qipgui.mjs
	node --test test/qipgui-connect.mjs
	node --test test/qipdo.mjs
	node --test test/qipok.mjs
	node --test test/epub-reader-tui.mjs
	node --test test/plist-viewer-tui.mjs
	node --test test/sqlite-explorer-tui.mjs
	node --test test/calendar-gregorian-tui.mjs
	node --test test/finder-content-tui.mjs
	node --test test/country-finder-old-tui.mjs
	node --test test/tld-finder-old-tui.mjs
	node --test test/emoji-finder-tui.mjs test/emoji-finder-old-tui.mjs
	node --test test/browser-compat-finder-old-tui.mjs
	node --test test/caniuse-finder-old-tui.mjs
	node --test test/iana-media-type-finder-old-tui.mjs
	node --test test/iana-service-port-finder-old-tui.mjs
	node --test test/time-zone-converter-tui.mjs
	node --test test/svg-rasterizer-content.mjs
	node --test test/time-series-polylines.mjs
	node --test test/fiscal-quarter-bars.mjs
	node --test test/svg-to-pdf-inter-font.mjs
	node --test test/svg-to-pdf-with-fonts.mjs
	node --test test/ktx2-diff.mjs
	node --test test/svg-rasterizer-rgba32float-simd.mjs
	node --test test/svg-rasterizer-features.mjs
	node --test test/svg-rasterizer-thorvg.mjs
	node --test test/svg-rasterizer-skia.mjs
	node --test test/svg-text-to-path-skia-with-fonts.mjs
	node --test test/qip-play-debug-stats.mjs
	node --test test/qip-play-steps.mjs
	node --test test/qip-play-svg.mjs
	node --test test/qip-play-lifecycle.mjs
	node --test test/klondike.mjs
	node --test test/qip-tui.mjs
	node --test test/qip-tui-links.mjs
	node --test test/svg-path-editor.mjs
	node --test test/svg-gradient-editor.mjs
	node --test test/qip-logo-creature.mjs
	node --test test/openai-anthropic-arr-svg.mjs
	node --test test/openai-anthropic-arr-keyed-svg.mjs
	node --test test/data-grid-svg.mjs
	node --test test/date-range-picker-svg.mjs
	node --test test/svg-gradient-css.mjs
	node --test test/qipdb.mjs
	node --test test/comply-cases.mjs
	node --test test/qip-content-interpreter.mjs
	node --test test/qip-recipe-to-wasm.mjs
	node --test test/qip-events-to-wasm.mjs
	node --test test/qip-router-get.mjs
	node --test test/qip-router-warc.mjs
	node --test test/qipok-wasm.mjs
	node --test test/qip-interpret-memory-page-writes-csv.mjs
	node --test test/qip-interpret-memory-thermal-ktx2.mjs
	node --test test/ktx2-resize.mjs
	node --test test/ktx2-resize-float32.mjs
	node --test test/ktx2-resize-simd.mjs
	node --test test/image-resize-worker.mjs
	node --test test/interactive-host-decisions.mjs
	node --test test/gif-player.mjs
	node --test test/sqlite-explorer.mjs
	node --test test/god-rays-optimized-timed.mjs
	node --test test/chronograph-timed.mjs
	node --test test/macintosh-1bit-interactive.mjs
	node --test test/tic-tac-toe-interactive.mjs
	node --test test/calculator-snake-interactive.mjs
	node --test test/fixed-timestep-simulator.mjs
	node --test test/spreadsheet-platformer-update.mjs
	node --test test/spreadsheet-svg.mjs
	node --test test/highway-chase.mjs
	node --test test/rotunda.mjs
	node --test test/colosseum.mjs
	node --test test/hovercraftsman.mjs
	node --test test/final-interactive-components.mjs
	node --test test/cover-flow-shadow-interactive.mjs
	node --test test/render-counts-mandelbrot-perlin.mjs
	node --test test/moon-dock-interactive.mjs
	node --test test/layout-security-graph-interactive.mjs
	node --test test/tile-tetris-web-interactive.mjs
	node --test test/floats-financial-charts-interactive.mjs
	node --test test/map-waterfall-interactive.mjs
	node --test test/photo-xbox-interactive.mjs
	node --test test/paint-ps2-interactive.mjs
	node --test test/aces-god-rays-interactive.mjs
	node --test test/sudoku-webos-interactive.mjs
	node --test test/qip-edit-stats.mjs
	node --test test/qip-form-element.mjs
	node --test test/qip-search.mjs
	node --test test/sudoku-ui.mjs
	node --test test/html-id-validator.mjs
	node --test test/css-expression-to-value.mjs
	node --test test/html-adjacent.mjs
	node --test test/html-link-extractor.mjs
	node --test test/youtube-id-extractor.mjs
	node --test test/x-post-from-html.mjs
	node --test test/x-post-to-svg.mjs
	node --test test/shortcode-to-emoji.mjs
	node --test test/html-to-accessibility-tree.mjs
	node --test test/luhn.mjs
	node --test test/bcp47.mjs
	node --test test/unicode-17-lowercase.mjs
	node --test test/unicode-17-uppercase-comply.mjs
	node --test test/unicode-17-normalize-nfc.mjs
	node --test test/unicode-17-lowercase-comply.mjs
	node --test test/currency-format-usd-en-us-comply.mjs
	node --test test/currency-format-en-us-comply.mjs
	node --test test/currency-format-en-in-comply.mjs
	node --test test/currency-format-es-es-comply.mjs
	node --test test/currency-format-de-de-comply.mjs
	node --test test/currency-format-ar-eg-comply.mjs
	node --test test/currency-format-fr-fr-comply.mjs
	node --test test/currency-format-pt-br-comply.mjs
	node --test test/currency-format-ja-jp-comply.mjs
	node --test test/currency-format-zh-cn-comply.mjs
	node --test test/currency-format-output-cap.mjs
	node --test test/iso-4217-alpha-to-numeric-comply.mjs
	node --test test/svg-data-uri-comply.mjs
	node --test test/mermaid-to-unicode-html.mjs
	node --test test/warc-content-size.mjs
	node --test test/site-warc-recipe-report.mjs
	node --test test/warc-connect-search-params-comply.mjs
	node --test test/warc-text-uri-list-to-redirect.mjs
	node --test test/warc-check-broken-links.mjs
	node --test test/warc-check-csp.mjs
	node --test test/warc-to-render-yaml.mjs
	node --test test/qip-wasm-checks.mjs
	node --test test/trace-with.mjs
	node --test test/qip-wasm-policy.mjs
	node --test test/sqlite-modules.mjs
	node --test test/pdf-extract-images.mjs
	node --test test/pdf-extract-text.mjs
	node --test test/jpeg-to-pdf.mjs
	node --test test/ttf-svg-paths.mjs
	node --test test/text-to-og-image-font8x8.mjs
	node --test test/text-to-og-image-svg.mjs
	node --test test/text-to-og-image-svg-inter.mjs
	node --test test/warc-add-open-graph-image-inter-png.mjs
	node --test test/text-to-svg-inter.mjs
	node --test test/text-to-svg-jetbrains-mono-v2.304.mjs
	node --test test/jp2-bmp.mjs
	node --test test/recipe-book-tar.mjs
	node --test test/content-recipe-browser-javascript.mjs
	node --test test/content-recipe-python.mjs
	node --test test/qip-router-node.mjs
	node --test test/qip-router-partial-blocks-node.mjs
	node --test test/tar-to-zip.mjs
	node --test test/tar-to-sha256sums.mjs
	node --test test/zip-to-tar.mjs
	node --test test/zip-list-extract.mjs
	node --test test/tzif-transitions-csv.mjs
	node --test test/dns-message.mjs
	node --test test/wgsl-to-wasm.mjs
	node --test test/wat-to-wasm.mjs
	node --test test/i-regexp-to-wasm.mjs
	node --test test/validate-hostname.mjs
	node --test test/wgsl-pixel-kernels.mjs
	node --test test/rgba-wgsl-ports.mjs
	node --test test/wgsl-color-blind.mjs
	node --test test/wgsl-srgb-linear.mjs
	node --test test/bmp-png.mjs
	node --test test/bmp-b8g8r8a8-srgb-webp-lossy.mjs
	node --test test/bmp-b8g8r8a8-srgb-avif-lossy.mjs
	node --test test/bmp-b8g8r8a8-srgb-jpeg-lossy.mjs
	node --test test/wav-to-mp3-lossy.mjs
	node --test test/image-compress-jpeg.mjs
	node --test test/image-compress-ktx2.mjs
	node --test test/webp-convert.mjs
	node --test test/bmp-b8g8r8a8-srgb-webp-lossy-opaque.mjs
	node --test test/bmp-b8g8r8a8-srgb-webp-lossless.mjs
	node --test test/bmp-b8g8r8a8-icc-to-srgb.mjs
	node --test test/ktx2-rgba32float.mjs
	node --test test/ktx2-color-blind.mjs
	node --test test/ktx2-display-p3.mjs
	node --test test/ktx2-rgba8-srgb.mjs
	node --test test/ktx2-rgba8-webp.mjs
	node --test test/ktx2-rgba8-png-avif.mjs
	node --test test/ktx2-jxl.mjs
	node --test test/ktx2-bgra8-srgb.mjs
	node --test test/webp-bmp.mjs
	node --test test/bmp-rgb-metrics.mjs
	node --test test/form-data-to-tar.mjs
	node --test test/site-multipart-add-view-source.mjs
	node --test test/aws-sigv4-sign.mjs
	node --test test/wasm-trap-instance-continues.mjs

test-svg-rasterizers: image/svg+xml/svg-rasterize-skia-with-fonts-to-ktx2-r8g8b8a8-srgb.wasm image/svg+xml/svg-rasterize-to-bmp-b8g8r8a8-srgb.wasm image/svg+xml/svg-rasterize-to-ktx2-r8g8b8a8-srgb.wasm image/svg+xml/svg-rasterize-to-ktx2-r8g8b8a8-srgb-simd.wasm image/svg+xml/svg-rasterize-to-ktx2-rgba32float-bt709-linear-simd.wasm image/svg+xml/svg-rasterize-thorvg-to-ktx2-r8g8b8a8-srgb.wasm application/wasm/wasm-bounded-output.wasm
	$(ZIG_ENV) zig test $(ZIG_TEST_FLAGS) --dep ktx2_rgba8_srgb --dep inter_regular --dep inter_bold -Mroot=image/svg+xml/svg-rasterize-to-bmp-b8g8r8a8-srgb.zig -Mktx2_rgba8_srgb=image/lib/ktx2-rgba8-srgb.zig -Minter_regular=text/lib/inter_display_latin_paths.zig -Minter_bold=text/lib/inter_display_bold_latin_paths.zig
	$(ZIG_ENV) zig test $(ZIG_TEST_FLAGS) --dep ktx2_rgba8_srgb --dep inter_regular --dep inter_bold -Mroot=image/svg+xml/svg-rasterize-to-ktx2-r8g8b8a8-srgb.zig -Mktx2_rgba8_srgb=image/lib/ktx2-rgba8-srgb.zig -Minter_regular=text/lib/inter_display_latin_paths.zig -Minter_bold=text/lib/inter_display_bold_latin_paths.zig
	node --test test/svg-rasterizer-content.mjs
	node --test test/svg-rasterizer-rgba32float-simd.mjs
	node --test test/svg-rasterizer-features.mjs
	node --test test/svg-rasterizer-thorvg.mjs
	node --test test/svg-rasterizer-skia.mjs

test-wasm-bounded-output: application/wasm/wasm-bounded-output.wasm
	$(ZIG_ENV) zig test $(ZIG_TEST_FLAGS) --dep wasm_reader -Mroot=application/wasm/wasm-bounded-output.zig -Mwasm_reader=application/wasm/lib/wasm-reader.zig

test-wasm-memory-resumable: application/wasm/wasm-memory-resumable.wasm
	$(ZIG_ENV) zig test $(ZIG_TEST_FLAGS) application/wasm/wasm-memory-resumable.zig

.PHONY: test-svg-to-pdf-with-fonts
test-svg-to-pdf-with-fonts: qip image/svg+xml/svg-to-pdf-with-fonts.wasm application/pdf/pdf-extract-text.wasm
	$(ZIG_ENV) zig test $(ZIG_TEST_FLAGS) --dep ttf -Mroot=image/svg+xml/svg-to-pdf-with-fonts.zig -Mttf=font/ttf/lib/ttf.zig
	node --test test/svg-to-pdf-with-fonts.mjs

.PHONY: test-ktx2-diff
test-ktx2-diff: qip image/ktx2/ktx2-r8g8b8a8-srgb-diff-pixel.wasm image/ktx2/ktx2-r8g8b8a8-srgb-diff-ssim.wasm image/ktx2/ktx2-r8g8b8a8-srgb-diff-image.wasm application/json/diff-score-combine.wasm image/ktx2/ktx2-r8g8b8a8-or-b8g8r8a8-srgb-to-png.wasm image/svg+xml/svg-rasterize-thorvg-to-ktx2-r8g8b8a8-srgb.wasm image/svg+xml/svg-rasterize-to-ktx2-r8g8b8a8-srgb-simd.wasm
	$(ZIG_ENV) zig test $(ZIG_TEST_FLAGS) --dep ktx2_rgba8_srgb --dep ktx2_diff -Mroot=image/ktx2/ktx2-r8g8b8a8-srgb-diff-pixel.zig --dep ktx2_rgba8_srgb -Mktx2_diff=image/ktx2/lib/ktx2-diff.zig -Mktx2_rgba8_srgb=image/lib/ktx2-rgba8-srgb.zig
	$(ZIG_ENV) zig test $(ZIG_TEST_FLAGS) --dep ktx2_rgba8_srgb --dep ktx2_diff -Mroot=image/ktx2/ktx2-r8g8b8a8-srgb-diff-ssim.zig --dep ktx2_rgba8_srgb -Mktx2_diff=image/ktx2/lib/ktx2-diff.zig -Mktx2_rgba8_srgb=image/lib/ktx2-rgba8-srgb.zig
	$(ZIG_ENV) zig test $(ZIG_TEST_FLAGS) --dep ktx2_rgba8_srgb --dep ktx2_diff -Mroot=image/ktx2/ktx2-r8g8b8a8-srgb-diff-image.zig --dep ktx2_rgba8_srgb -Mktx2_diff=image/ktx2/lib/ktx2-diff.zig -Mktx2_rgba8_srgb=image/lib/ktx2-rgba8-srgb.zig
	$(ZIG_ENV) zig test $(ZIG_TEST_FLAGS) application/json/diff-score-combine.zig
	node --test test/ktx2-diff.mjs

fuzz-zlib: bytes/zlib-compress.wasm bytes/zlib-compress-fixed-huffman.wasm bytes/zlib-compress-dynamic-huffman.wasm bytes/zlib-compress-dynamic-huffman-opt.wasm bytes/zlib-decompress.wasm
	node tools/fuzz-zlib.mjs 20000

test-deno: qip components
	deno check site/qip-runner.js
	deno run --allow-read test/qip-runner-smoke.mjs
	deno test --allow-read --allow-write --allow-run --allow-sys --allow-env test/qip-play-debug-stats.mjs test/qip-edit-stats.mjs test/sudoku-ui.mjs test/html-id-validator.mjs test/html-adjacent.mjs test/html-to-accessibility-tree.mjs test/luhn.mjs test/trace-with.mjs test/wasm-trap-instance-continues.mjs

# Oracles that must declare every case as an unconditional call. The check is
# a component, so any host can run it; see docs/comply.md#straight-line-oracles.
STRAIGHT_LINE_ORACLES := \
	compliance/syntax-highlight-javascript.comply.wasm \
	compliance/syntax-highlight-javascript-semantic.comply.wasm \
	compliance/syntax-highlight-html.comply.wasm \
	compliance/syntax-highlight-css.comply.wasm \
	compliance/syntax-highlight-python.comply.wasm \
	compliance/syntax-highlight-java.comply.wasm \
	compliance/syntax-highlight-csharp.comply.wasm \
	compliance/syntax-highlight-swift.comply.wasm \
	compliance/syntax-highlight-ruby.comply.wasm \
	compliance/syntax-highlight-go.comply.wasm \
	compliance/syntax-highlight-rust.comply.wasm \
	compliance/syntax-highlight-wgsl.comply.wasm \
	compliance/syntax-highlight-c.comply.wasm \
	compliance/syntax-highlight-bash.comply.wasm \
	compliance/syntax-highlight-wasm.comply.wasm \
	compliance/syntax-highlight-zig.comply.wasm \
	compliance/syntax-highlight-odin.comply.wasm \
	compliance/syntax-highlight-sql.comply.wasm \
	compliance/mermaid-to-unicode-html.comply.wasm \
	compliance/commonmark-spec-0.31.2.wasm \
	compliance/commonmark-0.31.2-gfm.wasm \
	compliance/cve-extract-as-cve-org-uris.comply.wasm \
	compliance/cve-extract-as-nvd-nist-uris.comply.wasm \
	compliance/xml-must-be-well-formed.comply.wasm \
	compliance/base64-decode.comply.wasm \
	compliance/css-class-validator.comply.wasm \
	compliance/html-id-validator.comply.wasm \
	compliance/html-input-name-validator.comply.wasm \
	compliance/html-tag-validator.comply.wasm \
	compliance/crc32-hex.comply.wasm \
	compliance/youtube-id-extractor.comply.wasm \
	compliance/shortcode-to-emoji.comply.wasm \
	compliance/html-escape.comply.wasm \
	compliance/autolink-https.comply.wasm \
	compliance/html-link-extractor.comply.wasm \
	compliance/jpeg-to-bmp-b8g8r8a8-srgb.comply.wasm \
	compliance/bmp-b8g8r8a8-icc-to-srgb.comply.wasm

test-straight-line-oracles: compliance application/wasm/wasm-straight-line-oracles.wasm
	@for o in $(STRAIGHT_LINE_ORACLES); do \
		$(QIP_DO_NODE) -i "$$o" -- application/wasm/wasm-straight-line-oracles.wasm >/dev/null || { echo "$$o is not a straight-line oracle" >&2; exit 1; }; \
	done

test-comply: qip components compliance application/wasm/qip-router-get-body.wasm test-straight-line-oracles
	$(QIP_BIN) comply text/html/html-code-syntax-highlight-tsx.wasm --suite compliance/syntax-highlight-javascript.comply.wasm
	$(QIP_BIN) comply text/javascript/js-syntax-highlight-html.wasm --suite compliance/syntax-highlight-javascript-semantic.comply.wasm
	$(QIP_BIN) comply text/html/html-code-syntax-highlight-html.wasm --suite compliance/syntax-highlight-html.comply.wasm
	$(QIP_BIN) comply text/html/html-code-syntax-highlight-css.wasm --suite compliance/syntax-highlight-css.comply.wasm
	$(QIP_BIN) comply recipes/text/markdown/25-html-code-syntax-highlight-python.wasm --suite compliance/syntax-highlight-python.comply.wasm
	$(QIP_BIN) comply recipes/text/markdown/26-html-code-syntax-highlight-java.wasm --suite compliance/syntax-highlight-java.comply.wasm
	$(QIP_BIN) comply recipes/text/markdown/27-html-code-syntax-highlight-csharp.wasm --suite compliance/syntax-highlight-csharp.comply.wasm
	$(QIP_BIN) comply text/html/html-code-syntax-highlight-swift.wasm --suite compliance/syntax-highlight-swift.comply.wasm
	$(QIP_BIN) comply text/html/html-code-syntax-highlight-ruby.wasm --suite compliance/syntax-highlight-ruby.comply.wasm
	$(QIP_BIN) comply text/html/html-code-syntax-highlight-go.wasm --suite compliance/syntax-highlight-go.comply.wasm
	$(QIP_BIN) comply text/html/html-code-syntax-highlight-rust.wasm --suite compliance/syntax-highlight-rust.comply.wasm
	$(QIP_BIN) comply text/html/html-code-syntax-highlight-wgsl.wasm --suite compliance/syntax-highlight-wgsl.comply.wasm
	$(QIP_BIN) comply text/html/html-code-syntax-highlight-c.wasm --suite compliance/syntax-highlight-c.comply.wasm
	$(QIP_BIN) comply text/html/html-code-syntax-highlight-bash.wasm --suite compliance/syntax-highlight-bash.comply.wasm
	$(QIP_BIN) comply text/html/html-code-syntax-highlight-wasm.wasm --suite compliance/syntax-highlight-wasm.comply.wasm
	$(QIP_BIN) comply text/html/html-code-syntax-highlight-zig.wasm --suite compliance/syntax-highlight-zig.comply.wasm
	$(QIP_BIN) comply text/html/html-code-syntax-highlight-odin.wasm --suite compliance/syntax-highlight-odin.comply.wasm
	$(QIP_BIN) comply text/html/html-code-syntax-highlight-sql.wasm --suite compliance/syntax-highlight-sql.comply.wasm
	$(QIP_BIN) comply text/vnd.mermaid/mermaid-to-unicode-html.wasm --suite compliance/mermaid-to-unicode-html.comply.wasm
	$(QIP_BIN) comply text/markdown/commonmark.0.31.2.wasm --suite compliance/commonmark-spec-0.31.2.wasm
	$(QIP_BIN) comply text/markdown/gfm-commonmark.0.31.2.wasm --suite compliance/commonmark-0.31.2-gfm.wasm
	$(QIP_BIN) comply text/markdown/commonmark.0.31.2.wasm --suite compliance/html5-entities.comply.wasm --suite compliance/unicode-17-casefold-labels.comply.wasm --suite compliance/commonmark-differential-corpus.comply.wasm
	$(QIP_BIN) comply text/markdown/gfm-commonmark.0.31.2.wasm --suite compliance/html5-entities.comply.wasm --suite compliance/unicode-17-casefold-labels.comply.wasm --suite compliance/commonmark-differential-corpus.comply.wasm
	$(QIP_BIN) comply text/luhn.wasm --suite compliance/luhn.comply.wasm
	$(QIP_BIN) comply text/cve.wasm --suite compliance/cve.comply.wasm
	$(QIP_BIN) comply text/cve-extract-as-cve-org-uris.wasm --suite compliance/cve-extract-as-cve-org-uris.comply.wasm
	$(QIP_BIN) comply text/cve-extract-as-nvd-nist-uris.wasm --suite compliance/cve-extract-as-nvd-nist-uris.comply.wasm
	$(QIP_BIN) comply application/xml/xml-must-be-well-formed.wasm --suite compliance/xml-must-be-well-formed.comply.wasm
	$(QIP_BIN) comply text/rgb-to-hex.wasm --suite compliance/rgb-to-hex.comply.wasm
	$(QIP_BIN) comply text/base64-decode.wasm --suite compliance/base64-decode.comply.wasm
	$(QIP_BIN) comply text/css/css-class-validator.wasm --suite compliance/css-class-validator.comply.wasm
	$(QIP_BIN) comply text/html/html-id-validator.wasm --suite compliance/html-id-validator.comply.wasm
	$(QIP_BIN) comply text/html/html-input-name-validator.wasm --suite compliance/html-input-name-validator.comply.wasm
	$(QIP_BIN) comply text/html/html-tag-validator.wasm --suite compliance/html-tag-validator.comply.wasm
	$(QIP_BIN) comply text/e164.wasm --suite compliance/e164.comply.wasm
	$(QIP_BIN) comply bytes/base64-encode.wasm --suite compliance/base64-encode.comply.wasm
	$(QIP_BIN) comply bytes/crc32-hex.wasm --suite compliance/crc32-hex.comply.wasm
	$(QIP_BIN) comply text/trim.wasm --suite compliance/trim.comply.wasm
	$(QIP_BIN) comply text/markdown/extract-title-text.wasm --suite compliance/extract-title-text.comply.wasm
	$(QIP_BIN) comply text/youtube-id-extractor.wasm --suite compliance/youtube-id-extractor.comply.wasm
	$(QIP_BIN) comply text/shortcode-to-emoji.wasm --suite compliance/shortcode-to-emoji.comply.wasm
	$(QIP_BIN) comply text/html/html-escape.wasm --suite compliance/html-escape.comply.wasm
	node tools/gen-json-schema-2020-12-fixtures.mjs --check
	$(QIP_BIN) comply application/json/json-schema-2020-12-must-be-valid.wasm --suite compliance/json-schema-2020-12.comply.wasm
	$(QIP_BIN) comply application/json/json-schema-2020-12-must-be-valid.wasm --suite compliance/json-schema-2020-12-interoperable-regex.comply.wasm
	$(QIP_BIN) comply text/html/autolink-https.wasm --suite compliance/autolink-https.comply.wasm
	$(QIP_BIN) comply text/html/html-link-extractor.wasm --suite compliance/html-link-extractor.comply.wasm
	$(QIP_BIN) comply text/utf8-must-be-valid.wasm --suite compliance/reject-invalid-utf8.wasm --suite compliance/preserve-ascii.wasm --suite compliance/preserve-empty.wasm --suite compliance/preserve-whitespace.wasm
	$(QIP_BIN) comply text/utf8-must-be-ascii.wasm --suite compliance/reject-non-ascii.wasm --suite compliance/preserve-ascii.wasm --suite compliance/preserve-empty.wasm --suite compliance/preserve-whitespace.wasm
	$(QIP_BIN) comply text/unicode-17-lowercase.wasm --suite compliance/unicode-17-lowercase.comply.wasm
	$(QIP_BIN) comply text/unicode-17-uppercase.wasm --suite compliance/unicode-17-uppercase.comply.wasm
	$(QIP_BIN) comply text/unicode-17-normalize-nfc.wasm --suite compliance/unicode-17-normalize-nfc.comply.wasm
	$(QIP_BIN) comply text/currency-format-usd-en-us.wasm --suite compliance/currency-format-usd-en-us.comply.wasm
	$(QIP_BIN) comply text/currency-format-en-us.wasm --suite compliance/currency-format-en-us.comply.wasm
	$(QIP_BIN) comply text/currency-format-en-in.wasm --suite compliance/currency-format-en-in.comply.wasm
	$(QIP_BIN) comply text/currency-format-es-es.wasm --suite compliance/currency-format-es-es.comply.wasm
	$(QIP_BIN) comply text/currency-format-de-de.wasm --suite compliance/currency-format-de-de.comply.wasm
	$(QIP_BIN) comply text/currency-format-ar-eg.wasm --suite compliance/currency-format-ar-eg.comply.wasm
	$(QIP_BIN) comply text/currency-format-fr-fr.wasm --suite compliance/currency-format-fr-fr.comply.wasm
	$(QIP_BIN) comply text/currency-format-pt-br.wasm --suite compliance/currency-format-pt-br.comply.wasm
	$(QIP_BIN) comply text/currency-format-ja-jp.wasm --suite compliance/currency-format-ja-jp.comply.wasm
	$(QIP_BIN) comply text/currency-format-zh-cn.wasm --suite compliance/currency-format-zh-cn.comply.wasm
	$(QIP_BIN) comply text/iso-4217-alpha-to-numeric.wasm --suite compliance/iso-4217-alpha-to-numeric.comply.wasm
	$(QIP_BIN) comply image/svg+xml/svg-to-data-uri.wasm --suite compliance/svg-to-data-uri.comply.wasm
	$(QIP_BIN) comply image/jpeg/jpeg-to-bmp-b8g8r8a8-srgb.wasm --suite compliance/jpeg-to-bmp-b8g8r8a8-srgb.comply.wasm
	$(QIP_BIN) comply image/bmp/bmp-b8g8r8a8-icc-to-srgb.wasm --suite compliance/bmp-b8g8r8a8-icc-to-srgb.comply.wasm
	$(QIP_BIN) comply text/uri-list/data-uri-to-css-url.wasm --suite compliance/data-uri-to-css-url.comply.wasm
	$(QIP_BIN) comply application/wasm/qip-router-get-body.wasm --suite compliance/qip-router-partial-blocks.comply.wasm

test-snapshot: qip components
	@mkdir -p test
	@rm -f test/latest.txt
	@printf "%s\n" "module: base64-encode.wasm" >> test/latest.txt
	@printf %s "hello" | $(QIP_BIN) run bytes/base64-encode.wasm >> test/latest.txt
	@printf "%s\n" "module: base64-encode.wasm | base64-decode.wasm" >> test/latest.txt
	@printf %s "hello" | $(QIP_BIN) run bytes/base64-encode.wasm text/base64-decode.wasm >> test/latest.txt
	@printf "\n" >> test/latest.txt
	@printf "%s\n" "module: bmp-to-ico.wasm | base64-encode.wasm" >> test/latest.txt
	@printf %s "424D3A0000000000000036000000280000000100000001000000010018000000000004000000000000000000000000000000000000000000FF00" | xxd -r -p | $(QIP_BIN) run image/bmp/bmp-to-ico.wasm bytes/base64-encode.wasm >> test/latest.txt
	@printf "\n" >> test/latest.txt
	@printf "%s\n" "module: crc32-hex.wasm" >> test/latest.txt
	@printf %s "abc" | $(QIP_BIN) run bytes/crc32-hex.wasm >> test/latest.txt
	@printf "%s\n" "module: css-class-validator.wasm" >> test/latest.txt
	@printf %s "btn-primary" | $(QIP_BIN) run text/css/css-class-validator.wasm >> test/latest.txt
	@printf "%s\n" "module: e164.wasm" >> test/latest.txt
	@printf %s "+14155552671" | $(QIP_BIN) run text/e164.wasm >> test/latest.txt
	@printf "%s\n" "module: zlib-compress.wasm | base64-encode.wasm" >> test/latest.txt
	@printf %s "qip + wasm" | $(QIP_BIN) run bytes/zlib-compress.wasm bytes/base64-encode.wasm >> test/latest.txt
	@printf "%s\n" "module: zlib-compress.wasm | zlib-decompress.wasm" >> test/latest.txt
	@printf %s "qip + wasm" | $(QIP_BIN) run bytes/zlib-compress.wasm bytes/zlib-decompress.wasm >> test/latest.txt
	@printf "\n" >> test/latest.txt
	@printf "%s\n" "module: zlib-compress-fixed-huffman.wasm | base64-encode.wasm" >> test/latest.txt
	@printf %s "qip + wasm" | $(QIP_BIN) run bytes/zlib-compress-fixed-huffman.wasm bytes/base64-encode.wasm >> test/latest.txt
	@printf "%s\n" "module: zlib-compress-fixed-huffman.wasm | zlib-decompress.wasm" >> test/latest.txt
	@printf %s "qip + wasm" | $(QIP_BIN) run bytes/zlib-compress-fixed-huffman.wasm bytes/zlib-decompress.wasm >> test/latest.txt
	@printf "\n" >> test/latest.txt
	@printf "%s\n" "module: zlib-compress-dynamic-huffman.wasm | base64-encode.wasm" >> test/latest.txt
	@printf %s "qip + wasm" | $(QIP_BIN) run bytes/zlib-compress-dynamic-huffman.wasm bytes/base64-encode.wasm >> test/latest.txt
	@printf "%s\n" "module: zlib-compress-dynamic-huffman.wasm | zlib-decompress.wasm" >> test/latest.txt
	@printf %s "qip + wasm" | $(QIP_BIN) run bytes/zlib-compress-dynamic-huffman.wasm bytes/zlib-decompress.wasm >> test/latest.txt
	@printf "\n" >> test/latest.txt
	@printf "%s\n" "module: hello.wasm" >> test/latest.txt
	@printf %s "World" | $(QIP_BIN) run text/hello.wasm >> test/latest.txt
	@printf "%s\n" "module: hello-c.wasm" >> test/latest.txt
	@printf %s "World" | $(QIP_BIN) run text/hello-c.wasm >> test/latest.txt
	@printf "%s\n" "module: hello-zig.wasm" >> test/latest.txt
	@printf %s "World" | $(QIP_BIN) run text/hello-zig.wasm >> test/latest.txt
	@printf "%s\n" "module: hex-to-rgb.wasm" >> test/latest.txt
	@printf %s "#ff8800" | $(QIP_BIN) run text/hex-to-rgb.wasm >> test/latest.txt
	@printf "%s\n" "module: html-id-validator.wasm" >> test/latest.txt
	@printf %s "main-content" | $(QIP_BIN) run text/html/html-id-validator.wasm >> test/latest.txt
	@printf "%s\n" "module: html-input-name-validator.wasm" >> test/latest.txt
	@printf %s "email" | $(QIP_BIN) run text/html/html-input-name-validator.wasm >> test/latest.txt
	@printf "%s\n" "module: html-escape.wasm" >> test/latest.txt
	@printf "%s" "<textarea>Tom & \"QIP\"</textarea><input value='raw'>" | $(QIP_BIN) run text/html/html-escape.wasm >> test/latest.txt
	@printf "%s\n" "module: html-wcag-contrast-aa.wasm" >> test/latest.txt
	@printf "%s" "<style>.ok{color:#111;background:#fff}</style><p class=ok>Readable</p>" | $(QIP_BIN) run text/html/html-wcag-contrast-aa.wasm >> test/latest.txt
	@printf "%s\n" "module: html-tag-validator.wasm" >> test/latest.txt
	@printf %s "div" | $(QIP_BIN) run text/html/html-tag-validator.wasm >> test/latest.txt
	@printf "%s\n" "module: luhn.wasm" >> test/latest.txt
	@printf %s "49927398716" | $(QIP_BIN) run text/luhn.wasm >> test/latest.txt
	@printf "%s\n" "module: markdown-basic.wasm" >> test/latest.txt
	@printf "%b" "# Title\nHello **World**\n" | $(QIP_BIN) run text/markdown/markdown-basic.wasm >> test/latest.txt
	@printf "%s\n" "module: markdown-basic.wasm (table)" >> test/latest.txt
	@printf "%b" '| A | B |\n| --- | --- |\n| `x` | **y** |\n' | $(QIP_BIN) run text/markdown/markdown-basic.wasm >> test/latest.txt
	@printf "%s\n" "module: markdown-basic.wasm | html-page-wrap.wasm" >> test/latest.txt
	@printf "%b" "# Title\nHello **World**\n" | $(QIP_BIN) run text/markdown/markdown-basic.wasm text/html/html-page-wrap.wasm | perl -0pe 's#(<(style|header|footer)\b[^>]*>).*?(</\2>)#$$1$$3#gis' >> test/latest.txt
	@printf "%s\n" "module: rgb-to-hex.wasm" >> test/latest.txt
	@printf %s "255,0,170" | $(QIP_BIN) run text/rgb-to-hex.wasm >> test/latest.txt
	@printf "%s\n" "module: rgb-to-hex.wasm (rgb())" >> test/latest.txt
	@printf %s " rgb( 101, 79, 240 ) " | $(QIP_BIN) run text/rgb-to-hex.wasm >> test/latest.txt
	@printf "%s\n" "module: tld-validator.wasm" >> test/latest.txt
	@printf %s "com" | $(QIP_BIN) run text/tld-validator.wasm >> test/latest.txt
	@printf "%s\n" "module: youtube-id-extractor.wasm" >> test/latest.txt
	@printf %s "https://youtu.be/dQw4w9WgXcQ https://www.youtube.com/embed/9bZkp7q19f0 https://www.youtube.com/watch?v=3JZ_D3ELwOQ" | $(QIP_BIN) run text/youtube-id-extractor.wasm >> test/latest.txt
	@printf "%s\n" "module: trim.wasm" >> test/latest.txt
	@printf %s "  hi  " | $(QIP_BIN) run text/trim.wasm >> test/latest.txt
	@printf "%s\n" "module: utf8-must-be-valid.wasm" >> test/latest.txt
	@printf %s "hello" | $(QIP_BIN) run text/utf8-must-be-valid.wasm >> test/latest.txt
	@printf "%s\n" "module: wasm-to-js.wasm" >> test/latest.txt
	@cat text/hello.wasm | $(QIP_BIN) run -o test/latest-wasm-to-js.txt application/wasm/wasm-to-js.wasm
	@cat test/latest-wasm-to-js.txt >> test/latest.txt
	@rm -f test/latest-wasm-to-js.txt
	diff test/expected.txt test/latest.txt && echo "Snapshots pass."

ZIG_TEST_FILES := $(COMPONENT_ZIG_FILES) application/json/lib/json-schema-runtime.zig $(wildcard recipes/text/markdown/*.zig) $(wildcard recipes/application/warc/*.zig) recipes/lib/html-wasm-anchor-type.zig

test-zig: $(ZIG_TEST_FILES)
	@status=0; \
	for f in $^; do \
		echo "zig test $$f"; \
		if grep -q 'lib/finder-content.zig' "$$f"; then \
			echo "skipped: finder-content imports root, which is the test runner under zig test"; \
		elif [ "$$f" = "recipes/text/markdown/65-add-wasm-anchor-type.zig" ] || [ "$$f" = "recipes/application/warc/40-add-wasm-anchor-type.zig" ]; then \
			$(ZIG_ENV) zig test $(ZIG_TEST_FLAGS) --dep html_anchor -Mroot="$$f" -Mhtml_anchor=recipes/lib/html-wasm-anchor-type.zig || status=1; \
		elif [ "$$f" = "application/pdf/pdf-extract-images.zig" ] || [ "$$f" = "application/pdf/pdf-extract-text.zig" ]; then \
			$(ZIG_ENV) zig test $(ZIG_TEST_FLAGS) --dep inflate -Mroot="$$f" -Minflate=bytes/lib/inflate.zig || status=1; \
		elif [ "$$f" = "tui/qipdb.zig" ]; then \
			$(ZIG_ENV) zig test $(ZIG_TEST_FLAGS) --dep wasm_interpreter --dep wasm_counts -Mroot="$$f" -Mwasm_interpreter=application/wasm/lib/wasm-interpreter.zig -Mwasm_counts=application/wasm/lib/wasm-counts.zig || status=1; \
		elif [ "$$f" = "tui/comply-cases.zig" ]; then \
			$(ZIG_ENV) zig test $(ZIG_TEST_FLAGS) --dep wasm_interpreter -Mroot="$$f" -Mwasm_interpreter=application/wasm/lib/wasm-interpreter.zig || status=1; \
		elif [ "$$f" = "tui/epub-reader.zig" ]; then \
			$(ZIG_ENV) zig test $(ZIG_TEST_FLAGS) --dep zip -Mroot="$$f" --dep inflate -Mzip=application/zip/lib/zip.zig -Minflate=bytes/lib/inflate.zig || status=1; \
		elif [ "$$f" = "application/wasm/qip-content-interpreter.zig" ] || [ "$$f" = "application/wasm/qip-interpret-memory-page-writes-csv.zig" ] || [ "$$f" = "application/wasm/qipok.zig" ]; then \
			$(ZIG_ENV) zig test $(ZIG_TEST_FLAGS) --dep wasm_interpreter --dep content_interpreter_request -Mroot="$$f" --dep wasm_interpreter -Mcontent_interpreter_request=application/wasm/lib/content-interpreter-request.zig -Mwasm_interpreter=application/wasm/lib/wasm-interpreter.zig || status=1; \
			$(ZIG_ENV) zig test $(ZIG_TEST_FLAGS) --dep wasm_interpreter -Mroot=application/wasm/lib/content-interpreter-request.zig -Mwasm_interpreter=application/wasm/lib/wasm-interpreter.zig || status=1; \
		elif [ "$$f" = "application/wasm/qip-router-get.zig" ] || [ "$$f" = "application/wasm/qip-router-get-body.zig" ] || [ "$$f" = "application/wasm/qip-router-head.zig" ] || [ "$$f" = "application/wasm/qip-router-warc.zig" ]; then \
			$(ZIG_ENV) zig test $(ZIG_TEST_FLAGS) --dep qip_router -Mroot="$$f" --dep wasm_interpreter --dep content_interpreter_request -Mqip_router=application/wasm/lib/qip-router.zig --dep wasm_interpreter -Mcontent_interpreter_request=application/wasm/lib/content-interpreter-request.zig -Mwasm_interpreter=application/wasm/lib/wasm-interpreter.zig || status=1; \
			if [ "$$f" = "application/wasm/qip-router-get.zig" ]; then \
				$(ZIG_ENV) zig test $(ZIG_TEST_FLAGS) --dep wasm_interpreter --dep content_interpreter_request -Mroot=application/wasm/lib/qip-router.zig --dep wasm_interpreter -Mcontent_interpreter_request=application/wasm/lib/content-interpreter-request.zig -Mwasm_interpreter=application/wasm/lib/wasm-interpreter.zig || status=1; \
			fi; \
		elif [ "$$f" = "application/wasm/qip-interpret-memory-thermal-ktx2.zig" ]; then \
			$(ZIG_ENV) zig test $(ZIG_TEST_FLAGS) --dep wasm_interpreter --dep content_interpreter_request --dep ktx2_rgba8_srgb -Mroot="$$f" --dep wasm_interpreter -Mcontent_interpreter_request=application/wasm/lib/content-interpreter-request.zig -Mwasm_interpreter=application/wasm/lib/wasm-interpreter.zig -Mktx2_rgba8_srgb=image/lib/ktx2-rgba8-srgb.zig || status=1; \
		elif [ "$$f" = "text/html/html-to-svg-inter-paths.zig" ]; then \
			$(ZIG_ENV) zig test $(ZIG_TEST_FLAGS) --dep inter_regular --dep inter_bold -Mroot="$$f" -Minter_regular=text/lib/inter_display_latin_paths.zig -Minter_bold=text/lib/inter_display_bold_latin_paths.zig || status=1; \
		elif [ "$$f" = "application/json/x-post-to-svg.zig" ]; then \
			for v in text related image-urls; do \
				$(ZIG_ENV) zig test $(ZIG_TEST_FLAGS) $(X_POST_TO_SVG_MODULES) -Mx_post_variant=application/json/lib/x-post-variant-$$v.zig || status=1; \
			done; \
			if [ -f "$(X_POST_CHIRP_REGULAR)" ] && [ -f "$(X_POST_CHIRP_BOLD)" ]; then \
				$(ZIG_ENV) zig test $(ZIG_TEST_FLAGS) $(X_POST_CHIRP_MODULES) -Mx_post_variant=application/json/lib/x-post-variant-related.zig || status=1; \
			fi; \
		elif [ "$$f" = "text/javascript/js-syntax-highlight-html.zig" ]; then \
			$(ZIG_ENV) zig test $(ZIG_TEST_FLAGS) --dep javascript -Mroot="$$f" -Mjavascript=text/html/lib/syntax-highlight-javascript.zig || status=1; \
		elif [ "$$f" = "image/svg+xml/svg-to-pdf-inter-font.zig" ]; then \
			$(ZIG_ENV) zig test $(ZIG_TEST_FLAGS) --dep ttf --dep inter_regular --dep inter_bold --dep inter_italic --dep inter_bold_italic -Mroot="$$f" -Mttf=font/ttf/lib/ttf.zig -Minter_regular=fixtures/inter-4.1/inter-display-regular.zig -Minter_bold=fixtures/inter-4.1/inter-display-bold.zig -Minter_italic=fixtures/inter-4.1/inter-display-italic.zig -Minter_bold_italic=fixtures/inter-4.1/inter-display-bold-italic.zig || status=1; \
		elif [ "$$f" = "image/svg+xml/svg-to-pdf-with-fonts.zig" ]; then \
			$(ZIG_ENV) zig test $(ZIG_TEST_FLAGS) --dep ttf -Mroot="$$f" -Mttf=font/ttf/lib/ttf.zig || status=1; \
		elif [ "$$f" = "image/svg+xml/svg-polylines-exponential-moving-average.zig" ] || [ "$$f" = "image/svg+xml/svg-polylines-rolling-mean.zig" ] || [ "$$f" = "image/svg+xml/svg-polylines-add-mean-lines.zig" ]; then \
			$(ZIG_ENV) zig test $(ZIG_TEST_FLAGS) --dep polyline_smoothing -Mroot="$$f" -Mpolyline_smoothing=image/svg+xml/lib/polyline-smoothing.zig || status=1; \
		elif [ "$$f" = "text/csv/fiscal-quarter-csv-to-svg-bars.zig" ] || [ "$$f" = "image/svg+xml/svg-bars-add-y-axis.zig" ] || [ "$$f" = "image/svg+xml/svg-bars-add-quarter-x-axis.zig" ] || [ "$$f" = "image/svg+xml/svg-bars-add-rolling-mean.zig" ]; then \
			$(ZIG_ENV) zig test $(ZIG_TEST_FLAGS) --dep svg_bars -Mroot="$$f" -Msvg_bars=image/svg+xml/lib/svg-bars.zig || status=1; \
			if [ "$$f" = "text/csv/fiscal-quarter-csv-to-svg-bars.zig" ]; then $(ZIG_ENV) zig test $(ZIG_TEST_FLAGS) image/svg+xml/lib/svg-bars.zig || status=1; fi; \
		elif [ "$$f" = "application/x-tar/tar-to-zip.zig" ]; then \
			$(ZIG_ENV) zig test $(ZIG_TEST_FLAGS) --dep deflate -Mroot="$$f" -Mdeflate=bytes/lib/deflate.zig || status=1; \
		elif [ "$$f" = "application/warc/warc-add-open-graph-image-inter-png.zig" ]; then \
			$(ZIG_ENV) zig test $(ZIG_TEST_FLAGS) --dep deflate --dep inter_regular --dep inter_bold -Mroot="$$f" -Mdeflate=bytes/lib/deflate.zig -Minter_regular=text/lib/inter_display_latin_packed_paths.zig -Minter_bold=text/lib/inter_display_bold_latin_packed_paths.zig || status=1; \
		elif [ "$$f" = "recipes/application/warc/10-add-open-graph-image-inter-png.zig" ]; then \
			$(ZIG_ENV) zig test $(ZIG_TEST_FLAGS) --dep og_image -Mroot="$$f" --dep deflate --dep inter_regular --dep inter_bold -Mog_image=application/warc/warc-add-open-graph-image-inter-png.zig -Mdeflate=bytes/lib/deflate.zig -Minter_regular=text/lib/inter_display_latin_packed_paths.zig -Minter_bold=text/lib/inter_display_bold_latin_packed_paths.zig || status=1; \
		elif [ "$$f" = "application/x-tar/recipes-tar-to-csv.zig" ] || [ "$$f" = "application/x-tar/recipes-tar-to-node-tar.zig" ]; then \
			$(ZIG_ENV) zig test $(ZIG_TEST_FLAGS) --dep wasm_reader -Mroot="$$f" -Mwasm_reader=application/wasm/lib/wasm-reader.zig || status=1; \
		elif [ "$$f" = "application/zip/zip-to-tar.zig" ]; then \
			$(ZIG_ENV) zig test $(ZIG_TEST_FLAGS) --dep inflate -Mroot="$$f" -Minflate=bytes/lib/inflate.zig || status=1; \
		elif [ "$$f" = "application/zip/zip-list-entries-csv.zig" ] || [ "$$f" = "application/zip/zip-list-files-csv.zig" ] || [ "$$f" = "application/zip/zip-extract-file.zig" ]; then \
			$(ZIG_ENV) zig test $(ZIG_TEST_FLAGS) --dep inflate -Mroot="$$f" -Minflate=bytes/lib/inflate.zig || status=1; \
		elif [ "$$f" = "gui/colosseum.zig" ] || [ "$$f" = "gui/highway-chase.zig" ] || [ "$$f" = "gui/hovercraftsman.zig" ] || [ "$$f" = "gui/rotunda.zig" ] || [ "$$f" = "gui/liars-dice.zig" ] || [ "$$f" = "gui/macos9-desktop.zig" ] || [ "$$f" = "gui/macosx-leopard-desktop.zig" ] || [ "$$f" = "gui/org_planner.zig" ] || [ "$$f" = "gui/peon-gold.zig" ] || [ "$$f" = "gui/vertical-shooter.zig" ] || [ "$$f" = "gui/windows95-desktop.zig" ]; then \
			$(ZIG_ENV) zig test $(ZIG_TEST_FLAGS) --dep ktx2_rgba8_srgb -Mroot="$$f" -Mktx2_rgba8_srgb=image/lib/ktx2-rgba8-srgb.zig || status=1; \
		elif [ "$$f" = "image/bmp/bmp-b8g8r8a8-srgb-to-ktx2-rgba32float.zig" ] || [ "$$f" = "image/ktx2/ktx2-rgba32float-to-bmp-b8g8r8a8-srgb.zig" ] || [ "$$f" = "image/ktx2/ktx2-rgba32float-look-warm-fade.zig" ] || [ "$$f" = "image/ktx2/ktx2-rgba32float-color-blind-protan.zig" ] || [ "$$f" = "image/ktx2/ktx2-rgba32float-color-blind-deutan.zig" ] || [ "$$f" = "image/ktx2/ktx2-rgba32float-color-blind-tritan.zig" ]; then \
			$(ZIG_ENV) zig test $(ZIG_TEST_FLAGS) --dep ktx2_rgba32float -Mroot="$$f" -Mktx2_rgba32float=image/lib/ktx2-rgba32float.zig || status=1; \
		elif [ "$$f" = "gui/chronograph.zig" ]; then \
			$(ZIG_ENV) zig test $(ZIG_TEST_FLAGS) --dep ktx2_rgba8_srgb --dep ktx2_rgba32float_display_p3_linear -Mroot="$$f" -Mktx2_rgba8_srgb=image/lib/ktx2-rgba8-srgb.zig -Mktx2_rgba32float_display_p3_linear=image/lib/ktx2-rgba32float-display-p3-linear.zig || status=1; \
		elif [ "$$f" = "tui/sqlite-explorer.zig" ]; then \
			$(ZIG_ENV) zig test $(ZIG_TEST_FLAGS) --dep sqlite -Mroot="$$f" -Msqlite=application/vnd.sqlite3/lib/sqlite.zig || status=1; \
		elif [ "$$f" = "gui/sqlite-explorer.zig" ]; then \
			$(ZIG_ENV) zig test $(ZIG_TEST_FLAGS) --dep ktx2_rgba8_srgb --dep sqlite --dep jetbrains_mono --dep inter_regular -Mroot="$$f" $(SQLITE_EXPLORER_MODULES) || status=1; \
		elif [ "$$f" = "gui/mandelbrot.zig" ] || [ "$$f" = "gui/ps2-menu.zig" ] || [ "$$f" = "gui/xbox-dashboard.zig" ]; then \
			$(ZIG_ENV) zig test $(ZIG_TEST_FLAGS) --dep ktx2_rgba8_srgb --dep inter_regular -Mroot="$$f" $(GUI_INTER_MODULES) || status=1; \
		elif [ "$$f" = "gui/spreadsheet.zig" ]; then \
			$(ZIG_ENV) zig test $(ZIG_TEST_FLAGS) --dep ktx2_rgba8_srgb --dep inter_regular --dep inter_bold -Mroot="$$f" $(SPREADSHEET_MODULES) || status=1; \
		elif [ "$$f" = "gui/spreadsheet-svg.zig" ]; then \
			echo "  (covered by gui/spreadsheet.zig and test/spreadsheet-svg.mjs)"; \
		elif [ "$$f" = "gui/textedit.zig" ]; then \
			$(ZIG_ENV) zig test $(ZIG_TEST_FLAGS) --dep ktx2_rgba8_srgb --dep inter_regular --dep jetbrains_mono -Mroot="$$f" $(TEXTEDIT_MODULES) || status=1; \
		elif [ "$$f" = "gui/macintosh-1bit.zig" ]; then \
			$(ZIG_ENV) zig test $(ZIG_TEST_FLAGS) --dep ktx2_rgba8_srgb -Mroot="$$f" -Mktx2_rgba8_srgb=image/lib/ktx2-rgba8-srgb.zig || status=1; \
		elif [ "$$f" = "image/lib/ktx2-rgba32float-display-p3.zig" ]; then \
			$(ZIG_ENV) zig test $(ZIG_TEST_FLAGS) --dep ktx2_rgba32float_display_p3_linear -Mroot="$$f" -Mktx2_rgba32float_display_p3_linear=image/lib/ktx2-rgba32float-display-p3-linear.zig || status=1; \
		elif [ "$$f" = "image/ktx2/ktx2-rgba32float-display-p3-linear-to-ktx2-rgba32float-display-p3.zig" ]; then \
			$(ZIG_ENV) zig test $(ZIG_TEST_FLAGS) --dep ktx2_rgba32float_display_p3_linear --dep ktx2_rgba32float_display_p3 -Mroot="$$f" -Mktx2_rgba32float_display_p3_linear=image/lib/ktx2-rgba32float-display-p3-linear.zig --dep ktx2_rgba32float_display_p3_linear -Mktx2_rgba32float_display_p3=image/lib/ktx2-rgba32float-display-p3.zig || status=1; \
		elif [ "$$f" = "image/ktx2/ktx2-r8g8b8a8-srgb-resize-down-lanczos3.zig" ] || [ "$$f" = "image/ktx2/ktx2-r8g8b8a8-srgb-resize-up-mitchell.zig" ] || [ "$$f" = "image/ktx2/ktx2-r8g8b8a8-srgb-resize-down-lanczos3-simd.zig" ] || [ "$$f" = "image/ktx2/ktx2-r8g8b8a8-srgb-resize-up-mitchell-simd.zig" ]; then \
			$(ZIG_ENV) zig test $(ZIG_TEST_FLAGS) --dep ktx2_rgba8_srgb --dep ktx2_rgba32float -Mroot="$$f" -Mktx2_rgba8_srgb=image/lib/ktx2-rgba8-srgb.zig -Mktx2_rgba32float=image/lib/ktx2-rgba32float.zig || status=1; \
		elif [ "$$f" = "image/ktx2/ktx2-rgba32float-bt709-linear-resize-down-lanczos3.zig" ] || [ "$$f" = "image/ktx2/ktx2-rgba32float-bt709-linear-resize-up-mitchell.zig" ] || [ "$$f" = "image/ktx2/ktx2-rgba32float-bt709-linear-resize-down-lanczos3-simd.zig" ] || [ "$$f" = "image/ktx2/ktx2-rgba32float-bt709-linear-resize-up-mitchell-simd.zig" ]; then \
			$(ZIG_ENV) zig test $(ZIG_TEST_FLAGS) --dep ktx2_rgba32float_profile -Mroot="$$f" -Mktx2_rgba32float_profile=image/lib/ktx2-rgba32float.zig || status=1; \
		elif [ "$$f" = "image/ktx2/ktx2-rgba32float-display-p3-linear-resize-down-lanczos3.zig" ] || [ "$$f" = "image/ktx2/ktx2-rgba32float-display-p3-linear-resize-up-mitchell.zig" ] || [ "$$f" = "image/ktx2/ktx2-rgba32float-display-p3-linear-resize-down-lanczos3-simd.zig" ] || [ "$$f" = "image/ktx2/ktx2-rgba32float-display-p3-linear-resize-up-mitchell-simd.zig" ]; then \
			$(ZIG_ENV) zig test $(ZIG_TEST_FLAGS) --dep ktx2_rgba32float_profile -Mroot="$$f" -Mktx2_rgba32float_profile=image/lib/ktx2-rgba32float-display-p3-linear.zig || status=1; \
		elif [ "$$f" = "image/ktx2/ktx2-duotone-to-ktx2-rgba32float-display-p3-linear.zig" ] || [ "$$f" = "image/ktx2/solid-color-to-ktx2-rgba32float-display-p3-linear.zig" ] || [ "$$f" = "image/ktx2/solid-color-oklch-to-ktx2-rgba32float-display-p3-linear.zig" ]; then \
			$(ZIG_ENV) zig test $(ZIG_TEST_FLAGS) --dep ktx2_rgba8_srgb --dep ktx2_rgba32float_display_p3_linear -Mroot="$$f" -Mktx2_rgba8_srgb=image/lib/ktx2-rgba8-srgb.zig -Mktx2_rgba32float_display_p3_linear=image/lib/ktx2-rgba32float-display-p3-linear.zig || status=1; \
		elif [ "$$f" = "image/ktx2/ktx2-r8g8b8a8-srgb-to-favicon.zig" ] || [ "$$f" = "image/ktx2/ktx2-r8g8b8a8-srgb-color-palette.zig" ] || [ "$$f" = "image/ktx2/ktx2-r8g8b8a8-srgb-vectorize-to-svg.zig" ] || [ "$$f" = "image/ktx2/ktx2-r8g8b8a8-srgb-double.zig" ] || [ "$$f" = "image/ktx2/ktx2-r8g8b8a8-srgb-rotate-and-flip.zig" ]; then \
			$(ZIG_ENV) zig test $(ZIG_TEST_FLAGS) --dep ktx2_rgba8_srgb -Mroot="$$f" -Mktx2_rgba8_srgb=image/lib/ktx2-rgba8-srgb.zig || status=1; \
		elif [ "$$f" = "image/ktx2/ktx2-rgba32float-rotate-and-flip.zig" ]; then \
			$(ZIG_ENV) zig test $(ZIG_TEST_FLAGS) --dep ktx2_rgba32float --dep ktx2_rgba32float_display_p3_linear --dep ktx2_rgba32float_display_p3 -Mroot="$$f" -Mktx2_rgba32float=image/lib/ktx2-rgba32float.zig -Mktx2_rgba32float_display_p3_linear=image/lib/ktx2-rgba32float-display-p3-linear.zig --dep ktx2_rgba32float_display_p3_linear -Mktx2_rgba32float_display_p3=image/lib/ktx2-rgba32float-display-p3.zig || status=1; \
		elif [ "$$f" = "image/bmp/bmp-b8g8r8a8-srgb-to-ktx2-b8g8r8a8-srgb.zig" ] || [ "$$f" = "image/ktx2/ktx2-b8g8r8a8-srgb-to-bmp-b8g8r8a8-srgb.zig" ]; then \
			$(ZIG_ENV) zig test $(ZIG_TEST_FLAGS) --dep ktx2_bgra8_srgb -Mroot="$$f" -Mktx2_bgra8_srgb=image/lib/ktx2-bgra8-srgb.zig || status=1; \
		elif [ "$$f" = "image/bmp/bmp-b8g8r8a8-srgb-to-ktx2-r8g8b8a8-srgb.zig" ] || [ "$$f" = "image/ktx2/ktx2-r8g8b8a8-srgb-to-bmp-b8g8r8a8-srgb.zig" ] || [ "$$f" = "image/ktx2/ktx2-r8g8b8a8-srgb-to-kitty.zig" ] || [ "$$f" = "gui/gameboy-camera.zig" ] || [ "$$f" = "gui/gif-player.zig" ] || [ "$$f" = "gui/god-rays-optimized.zig" ] || [ "$$f" = "gui/god-rays.zig" ] || [ "$$f" = "gui/tic-tac-toe-sun-moon.zig" ] || [ "$$f" = "gui/browser-security.zig" ] || [ "$$f" = "gui/calculator.zig" ] || [ "$$f" = "gui/chronograph.zig" ] || [ "$$f" = "gui/dock-magnification.zig" ] || [ "$$f" = "gui/flurry.zig" ] || [ "$$f" = "gui/formula-1-map.zig" ] || [ "$$f" = "gui/graph-calculator.zig" ] || [ "$$f" = "gui/ieee-754-floats.zig" ] || [ "$$f" = "gui/layout-systems.zig" ] || [ "$$f" = "gui/moon-phases.zig" ] || [ "$$f" = "gui/openai-anthropic-arr.zig" ] || [ "$$f" = "gui/page-load-waterfall.zig" ] || [ "$$f" = "gui/paint.zig" ] || [ "$$f" = "gui/perlin-noise.zig" ] || [ "$$f" = "gui/photo-light-table.zig" ] || [ "$$f" = "gui/render-counts.zig" ] || [ "$$f" = "gui/shadow-rendering.zig" ] || [ "$$f" = "gui/shutterstock-earnings.zig" ] || [ "$$f" = "gui/side-scroller-platformer.zig" ] || [ "$$f" = "gui/snake.zig" ] || [ "$$f" = "gui/sudoku.zig" ] || [ "$$f" = "gui/tetris.zig" ] || [ "$$f" = "gui/tile-world-12x12.zig" ] || [ "$$f" = "gui/web-mechanics.zig" ] || [ "$$f" = "gui/webos-card-view.zig" ]; then \
			$(ZIG_ENV) zig test $(ZIG_TEST_FLAGS) --dep ktx2_rgba8_srgb -Mroot="$$f" -Mktx2_rgba8_srgb=image/lib/ktx2-rgba8-srgb.zig || status=1; \
		elif [ "$$f" = "gui/cover-flow.zig" ]; then \
			$(ZIG_ENV) zig test $(ZIG_TEST_FLAGS) --dep ktx2_rgba8_srgb --dep inter_regular --dep inter_bold -Mroot="$$f" -Mktx2_rgba8_srgb=image/lib/ktx2-rgba8-srgb.zig -Minter_regular=text/lib/inter_display_latin_packed_paths.zig -Minter_bold=text/lib/inter_display_bold_latin_packed_paths.zig || status=1; \
		elif [ "$$f" = "image/svg+xml/svg-rasterize-to-ktx2-r8g8b8a8-srgb-simd.zig" ] || [ "$$f" = "image/svg+xml/svg-rasterize-to-ktx2-rgba32float-bt709-linear-simd.zig" ]; then \
			$(ZIG_ENV) zig test $(ZIG_TEST_FLAGS) --dep ktx2_rgba8_srgb --dep ktx2_rgba32float --dep inter_regular --dep inter_bold -Mroot="$$f" -Mktx2_rgba8_srgb=image/lib/ktx2-rgba8-srgb.zig -Mktx2_rgba32float=image/lib/ktx2-rgba32float.zig -Minter_regular=text/lib/inter_display_latin_paths.zig -Minter_bold=text/lib/inter_display_bold_latin_paths.zig || status=1; \
		elif [ "$$f" = "image/svg+xml/svg-rasterize-to-ktx2-r8g8b8a8-srgb.zig" ]; then \
			$(ZIG_ENV) zig test $(ZIG_TEST_FLAGS) --dep ktx2_rgba8_srgb --dep inter_regular --dep inter_bold -Mroot="$$f" -Mktx2_rgba8_srgb=image/lib/ktx2-rgba8-srgb.zig -Minter_regular=text/lib/inter_display_latin_paths.zig -Minter_bold=text/lib/inter_display_bold_latin_paths.zig || status=1; \
		elif [ "$$f" = "image/svg+xml/svg-rasterize-to-bmp-b8g8r8a8-srgb.zig" ]; then \
			$(ZIG_ENV) zig test $(ZIG_TEST_FLAGS) --dep ktx2_rgba8_srgb --dep inter_regular --dep inter_bold -Mroot="$$f" -Mktx2_rgba8_srgb=image/lib/ktx2-rgba8-srgb.zig -Minter_regular=text/lib/inter_display_latin_paths.zig -Minter_bold=text/lib/inter_display_bold_latin_paths.zig || status=1; \
		elif [ "$$f" = "image/jpeg/jpeg-to-ktx2-r8g8b8a8-srgb.zig" ]; then \
			$(ZIG_ENV) zig test $(ZIG_TEST_FLAGS) --dep ktx2_rgba8_srgb -Mroot="$$f" -Mktx2_rgba8_srgb=image/lib/ktx2-rgba8-srgb.zig || status=1; \
		elif [ "$$f" = "image/ktx2/ktx2-r8g8b8a8-srgb-to-ktx2-rgba32float.zig" ] || [ "$$f" = "image/ktx2/ktx2-rgba32float-to-ktx2-r8g8b8a8-srgb.zig" ]; then \
			$(ZIG_ENV) zig test $(ZIG_TEST_FLAGS) --dep ktx2_rgba8_srgb --dep ktx2_rgba32float -Mroot="$$f" -Mktx2_rgba8_srgb=image/lib/ktx2-rgba8-srgb.zig -Mktx2_rgba32float=image/lib/ktx2-rgba32float.zig || status=1; \
		elif [ "$$f" = "image/ktx2/ktx2-r8g8b8a8-srgb-diff-pixel.zig" ] || [ "$$f" = "image/ktx2/ktx2-r8g8b8a8-srgb-diff-ssim.zig" ] || [ "$$f" = "image/ktx2/ktx2-r8g8b8a8-srgb-diff-image.zig" ]; then \
			$(ZIG_ENV) zig test $(ZIG_TEST_FLAGS) --dep ktx2_rgba8_srgb --dep ktx2_diff -Mroot="$$f" --dep ktx2_rgba8_srgb -Mktx2_diff=image/ktx2/lib/ktx2-diff.zig -Mktx2_rgba8_srgb=image/lib/ktx2-rgba8-srgb.zig || status=1; \
		elif [ "$$f" = "image/ktx2/ktx2-r8g8b8a8-or-b8g8r8a8-srgb-to-png.zig" ]; then \
			$(ZIG_ENV) zig test $(ZIG_TEST_FLAGS) --dep png_encoder_impl -Mroot="$$f" --dep ktx2_rgba8_srgb --dep ktx2_bgra8_srgb -Mpng_encoder_impl=image/bmp/bmp-to-png.zig -Mktx2_rgba8_srgb=image/lib/ktx2-rgba8-srgb.zig -Mktx2_bgra8_srgb=image/lib/ktx2-bgra8-srgb.zig || status=1; \
		else \
			$(ZIG_ENV) zig test "$$f" $(ZIG_TEST_FLAGS) || status=1; \
		fi; \
	done; \
	exit $$status

test-go:
	go test $(GO_TEST_PKGS)
	go test $(GO_TOOL_FILES)

site/favicon.ico: qip-logo.svg
	$(QIP_BIN) run -i qip-logo.svg -- image/svg+xml/svg-rasterize-to-bmp-b8g8r8a8-srgb.wasm image/bmp/bmp-double.wasm image/bmp/bmp-double.wasm image/bmp/bmp-to-ico.wasm > $@

install:
	go install github.com/royalicing/qip@latest

# Static counts for every component as long-form CSV (module,metric,value).
# The pass/fail checks `qip score` used to mix in are in wasm-safety-report.
score: application/wasm/wasm-counts.wasm
	@files="$$(find $(COMPONENT_DIRS) -type f -name '*.wasm' | LC_ALL=C sort)"; \
	if [ -z "$$files" ]; then \
		echo "No component .wasm files found" >&2; \
		exit 1; \
	fi; \
	echo "module,metric,value"; \
	for f in $$files; do \
		out="$$($(QIP_DO_NODE) -i "$$f" -- application/wasm/wasm-counts.wasm)" || { echo "wasm-counts failed on $$f" >&2; exit 1; }; \
		printf '%s\n' "$$out" | tail -n +2 | sed "s|^|$$f,|"; \
	done

strict-profile-report: components
	@for dir in $(COMPONENT_DIRS); do node tools/report-strict-profile.mjs "$$dir" || exit; done

benchmark-site-warc-recipes: qip
	node tools/benchmark-site-warc-recipes.mjs

wasm-safety-report: components
	@pass=0; \
	fail=0; \
	files="$$(find $(COMPONENT_DIRS) -type f -name '*.wasm' | LC_ALL=C sort)"; \
	if [ -z "$$files" ]; then \
		echo "No component .wasm files found"; \
		exit 1; \
	fi; \
	for f in $$files; do \
		if $(QIP_DO_NODE) -i "$$f" -- application/wasm/wasm-strict-profile.wasm application/wasm/wasm-bounded-loops.wasm >/dev/null 2>&1; then \
			printf "PASS %s\n" "$$f"; \
			pass=$$((pass + 1)); \
		else \
			printf "FAIL %s\n" "$$f"; \
			fail=$$((fail + 1)); \
		fi; \
	done; \
	total=$$((pass + fail)); \
	printf "\npass=%d fail=%d total=%d\n" "$$pass" "$$fail" "$$total"

# SITE_HTML_VALIDATORS := text/html/html-unique-id-validator.wasm text/html/html-id-reference-validator.wasm text/html/html-accessible-name-unique-validator.wasm

# render.yaml's headers and routes are derived from the site WARC, so Render
# serves the same CSP and redirects that the site recipes produce.
# It writes site-static.render.yaml; `-o` keeps qip from adding a final newline.
# The site build runs on the Go qip CLI by default. `make site-static-node`
# runs the same steps on the Node qip-router and qipdo instead, with no Go
# toolchain needed, and produces byte-for-byte the same WARC and tar.
# vercel.json is generated from render.yaml by `make render-yaml`, so Vercel
# serves the same CSP and redirects; its build command is site-static-node.
# site-static-node skips the render.yaml and vercel.json checks, which only
# keep the committed files in sync and aren't needed to deploy; run
# `make site-static` or `make render-yaml` to keep both files in sync.
SITE_STATIC_DEPS ?= qip
SITE_STATIC_CHECK_RENDER_YAML ?= 1
QIP_ROUTER ?= $(QIP_BIN) router
QIP_DO ?= $(QIP_BIN) run
QIP_ROUTER_NODE = node npm/qip-router/qip-router.mjs
QIP_DO_NODE = node npm/qipdo/qipdo.mjs

VERCEL_JSON_FROM_RENDER_YAML = node tools/render-yaml-to-vercel-json.mjs
RENDER_YAML_FROM_WARC = $(QIP_DO) -i site-static.warc application/warc/warc-to-render-yaml.wasm -o site-static.render-routes.yaml && cat deploy/render-service.yaml site-static.render-routes.yaml > site-static.render.yaml

site-static: $(SITE_STATIC_DEPS) # $(SITE_HTML_VALIDATORS)
	$(QIP_ROUTER) warc -C ./site --view-source > site-static.warc
	$(QIP_DO) -i site-static.warc application/warc/warc-check-broken-links.wasm application/warc/warc-check-broken-module-imports.wasm application/warc/warc-check-csp.wasm application/warc/warc-to-static-tar-no-trailing-slash.wasm > site-static.tar && mkdir -p site-static && tar -xvf site-static.tar -C site-static
	$(if $(SITE_STATIC_CHECK_RENDER_YAML),@$(RENDER_YAML_FROM_WARC) && cmp -s site-static.render.yaml render.yaml || { echo "render.yaml does not match the site's headers and redirects; run make render-yaml" >&2; exit 1; })
	$(if $(SITE_STATIC_CHECK_RENDER_YAML),@$(VERCEL_JSON_FROM_RENDER_YAML) render.yaml > site-static.vercel.json && cmp -s site-static.vercel.json vercel.json || { echo "vercel.json does not match render.yaml; run make render-yaml" >&2; exit 1; })
	@failed=0; \
	html_entries="$$(tar -tf site-static.tar | LC_ALL=C sort | awk '/\.html$$/')"; \
	for validator in $(SITE_HTML_VALIDATORS); do \
		validator_failed=0; \
		for entry in $$html_entries; do \
			page="site-static/$$entry"; \
			if ! $(QIP_DO) -i "$$page" -- "$$validator" >/dev/null 2>&1; then \
				printf "FAIL %s %s\n" "$${validator##*/}" "$$page"; \
				validator_failed=$$((validator_failed + 1)); \
			fi; \
		done; \
		printf "%s: %d failure(s)\n" "$${validator##*/}" "$$validator_failed"; \
		failed=$$((failed + validator_failed)); \
	done; \
	test "$$failed" -eq 0

render-yaml: $(SITE_STATIC_DEPS)
	$(QIP_ROUTER) warc -C ./site --view-source > site-static.warc
	$(RENDER_YAML_FROM_WARC) && mv site-static.render.yaml render.yaml
	$(VERCEL_JSON_FROM_RENDER_YAML) render.yaml > site-static.vercel.json && mv site-static.vercel.json vercel.json

site-static-node:
	$(MAKE) site-static SITE_STATIC_DEPS= SITE_STATIC_CHECK_RENDER_YAML= QIP_ROUTER="$(QIP_ROUTER_NODE)" QIP_DO="$(QIP_DO_NODE)"

site-checks: site-static
	$(QIP_BIN) router get -C site / | $(QIP_BIN) run text/html/html-wcag-contrast-aa.wasm

dev:
	$(QIP_ROUTER_NODE) dev -C ./site -p 4114 --view-source

defluff:
	find . -name '.DS_Store' -type f -delete

tui/country-finder.wasm tui/tld-finder.wasm tui/iana-media-type-finder.wasm tui/iana-service-port-finder.wasm tui/browser-compat-finder.wasm tui/caniuse-finder.wasm tui/caniemail-finder.wasm: tui/lib/finder-content.zig
