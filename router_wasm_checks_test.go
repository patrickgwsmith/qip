package main

import (
	"context"
	"os"
	"path/filepath"
	"strings"
	"testing"

	qinternal "github.com/royalicing/qip/internal"
)

// wasmChecksFixtureSite builds a site with one Markdown recipe and the same
// module served as a component, so each failing check fails twice.
func wasmChecksFixtureSite(t *testing.T) string {
	t.Helper()
	root := t.TempDir()
	markdown := filepath.Join("recipes", "text", "markdown", "10-markdown-basic.wasm")
	writeTestFile(t, filepath.Join(root, "index.md"), []byte("# Home\n"))
	copyTestFile(t, markdown, filepath.Join(root, qinternal.ReservedRecipesDir, "text", "markdown", "10-markdown-basic.wasm"))
	copyTestFile(t, markdown, filepath.Join(root, qinternal.ReservedComponentsDir, "demo", "markdown.wasm"))
	return root
}

func addTestWasmCheck(t *testing.T, root string, name string, fileName string) {
	t.Helper()
	copyTestFile(t, filepath.Join("application", "wasm", name+".wasm"), filepath.Join(root, qinternal.ReservedWasmChecksDir, fileName))
}

func writeTestFile(t *testing.T, path string, body []byte) {
	t.Helper()
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
		t.Fatalf("mkdir: %v", err)
	}
	if err := os.WriteFile(path, body, 0o644); err != nil {
		t.Fatalf("write %s: %v", path, err)
	}
}

func copyTestFile(t *testing.T, from string, to string) {
	t.Helper()
	body, err := os.ReadFile(from)
	if err != nil {
		t.Fatalf("read %s: %v", from, err)
	}
	writeTestFile(t, to, body)
}

func loadWasmChecksFixture(t *testing.T, root string, wasmChecksRoot string) (*RouterServerState, error) {
	t.Helper()
	config, err := resolveRouteProjectConfig(root, "", "", wasmChecksRoot)
	if err != nil {
		return nil, err
	}
	state, err := loadRouterServerState(context.Background(), RouterFileLayout{
		ContentRoot:    root,
		RecipesRoot:    config.RecipesRoot,
		ComponentsRoot: config.ComponentsRoot,
		ElementsRoot:   config.ElementsRoot,
		WasmChecksRoot: config.WasmChecksRoot,
	}, newQIPRuntime(options{contentTypeChecking: ContentTypeCheckingStrong}), qinternal.DefaultRouteOptions())
	if state != nil {
		t.Cleanup(func() { state.close(context.Background()) })
	}
	return state, err
}

func TestWasmChecksPassingSiteLoads(t *testing.T) {
	root := wasmChecksFixtureSite(t)
	addTestWasmCheck(t, root, "wasm-memory-resumable", "wasm-memory-resumable.wasm")
	// A leading - disables a check that would fail.
	addTestWasmCheck(t, root, "wasm-bounded-loops", "-wasm-bounded-loops.wasm")
	writeTestFile(t, filepath.Join(root, qinternal.ReservedWasmChecksDir, "README.txt"), []byte("not a check\n"))

	state, err := loadWasmChecksFixture(t, root, "")
	if err != nil {
		t.Fatalf("load: %v", err)
	}
	if _, ok := state.componentAssets["/demo/markdown.wasm"]; !ok {
		t.Fatalf("component not loaded")
	}
	for _, entry := range buildRouteListEntries(state) {
		if strings.Contains(entry.Path, qinternal.ReservedWasmChecksDir) {
			t.Fatalf("checks directory is routed: %s", entry.Path)
		}
	}
}

func TestWasmChecksListEveryFailure(t *testing.T) {
	root := wasmChecksFixtureSite(t)
	for _, name := range []string{"wasm-bounded-loops", "wasm-strict-profile", "wasm-memory-resumable"} {
		addTestWasmCheck(t, root, name, name+".wasm")
	}
	_, err := loadWasmChecksFixture(t, root, "")
	if err == nil {
		t.Fatal("expected the load to fail")
	}
	message := err.Error()
	if !strings.HasPrefix(message, "4 Wasm check failures in ") {
		t.Fatalf("message=%s", message)
	}
	for _, module := range []string{"_components/demo/markdown.wasm", "_recipes/text/markdown/10-markdown-basic.wasm"} {
		for _, check := range []string{"wasm-bounded-loops.wasm", "wasm-strict-profile.wasm"} {
			if !strings.Contains(message, module+": "+check+" rejected input") {
				t.Fatalf("missing %s %s in\n%s", module, check, message)
			}
			if !strings.Contains(message, module+" -- ") || !strings.Contains(message, "_wasm_checks/"+check) {
				t.Fatalf("missing repro for %s %s in\n%s", module, check, message)
			}
		}
	}
	if strings.Contains(message, "wasm-memory-resumable.wasm rejected") {
		t.Fatalf("memory-resumable should pass:\n%s", message)
	}
}

func TestWasmChecksMustReturnInputUnchanged(t *testing.T) {
	root := wasmChecksFixtureSite(t)
	addTestWasmCheck(t, root, "wasm-counts", "wasm-counts.wasm")
	_, err := loadWasmChecksFixture(t, root, "")
	if err == nil || !strings.Contains(err.Error(), "wasm-counts.wasm returned different bytes; a Wasm check must return its input unchanged") {
		t.Fatalf("err=%v", err)
	}
}

func TestWasmChecksThatDoNotLoadOrAreNestedFail(t *testing.T) {
	root := wasmChecksFixtureSite(t)
	copyTestFile(t, filepath.Join("recipes", "text", "markdown", "10-markdown-basic.wasm"), filepath.Join(root, qinternal.ReservedWasmChecksDir, "markdown.wasm"))
	_, err := loadWasmChecksFixture(t, root, "")
	if err == nil || !strings.Contains(err.Error(), "markdown.wasm does not load: declares input text/markdown, not application/wasm") {
		t.Fatalf("err=%v", err)
	}

	nested := wasmChecksFixtureSite(t)
	if err := os.MkdirAll(filepath.Join(nested, qinternal.ReservedWasmChecksDir, "recipes"), 0o755); err != nil {
		t.Fatalf("mkdir: %v", err)
	}
	_, err = loadWasmChecksFixture(t, nested, "")
	if err == nil || !strings.Contains(err.Error(), "must be flat, but has subdirectory recipes") {
		t.Fatalf("err=%v", err)
	}
}

func TestWasmChecksOverrideDirectory(t *testing.T) {
	root := wasmChecksFixtureSite(t)
	checks := t.TempDir()
	copyTestFile(t, filepath.Join("application", "wasm", "wasm-bounded-loops.wasm"), filepath.Join(checks, "wasm-bounded-loops.wasm"))
	_, err := loadWasmChecksFixture(t, root, checks)
	if err == nil || !strings.HasPrefix(err.Error(), "2 Wasm check failures") {
		t.Fatalf("err=%v", err)
	}
	if _, err := loadWasmChecksFixture(t, root, ""); err != nil {
		t.Fatalf("site without checks: %v", err)
	}
}

func TestWasmChecksFailedComponentFailsLoad(t *testing.T) {
	root := wasmChecksFixtureSite(t)
	addTestWasmCheck(t, root, "wasm-memory-resumable", "wasm-memory-resumable.wasm")
	// contrast keeps its uniforms in mutable globals, so it is not memory-resumable.
	copyTestFile(t, filepath.Join("components", "rgba", "contrast.wasm"), filepath.Join(root, qinternal.ReservedComponentsDir, "contrast.wasm"))
	_, err := loadWasmChecksFixture(t, root, "")
	if err == nil || !strings.HasPrefix(err.Error(), "1 Wasm check failure in ") || !strings.Contains(err.Error(), "_components/contrast.wasm: wasm-memory-resumable.wasm rejected input") {
		t.Fatalf("err=%v", err)
	}
}
