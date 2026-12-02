package main

import (
	"bytes"
	"context"
	"errors"
	"io"
	"maps"
	"mime"
	"mime/multipart"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"testing"

	qinternal "github.com/royalicing/qip/internal"
)

func writeSourceMultipartTestFile(t *testing.T, root string, rel string, body string) {
	t.Helper()
	full := filepath.Join(root, filepath.FromSlash(rel))
	if err := os.MkdirAll(filepath.Dir(full), 0o755); err != nil {
		t.Fatalf("mkdir %s: %v", rel, err)
	}
	if err := os.WriteFile(full, []byte(body), 0o644); err != nil {
		t.Fatalf("write %s: %v", rel, err)
	}
}

// readSourceMultipartParts parses a body with Go's own multipart reader, so
// the test does not just mirror the writer. It returns the part names in
// order and their bodies.
func readSourceMultipartParts(t *testing.T, contentType string, body []byte) ([]string, map[string]string) {
	t.Helper()
	mediaType, params, err := mime.ParseMediaType(contentType)
	if err != nil || mediaType != "multipart/form-data" {
		t.Fatalf("content type %q: media type %q err=%v", contentType, mediaType, err)
	}
	reader := multipart.NewReader(bytes.NewReader(body), params["boundary"])
	var names []string
	parts := make(map[string]string)
	for {
		part, err := reader.NextRawPart()
		if errors.Is(err, io.EOF) {
			return names, parts
		}
		if err != nil {
			t.Fatalf("read multipart: %v", err)
		}
		if len(part.Header) != 1 {
			t.Fatalf("part %q has headers %v, want only Content-Disposition", part.FormName(), part.Header)
		}
		data, err := io.ReadAll(part)
		if err != nil {
			t.Fatalf("read part %q: %v", part.FormName(), err)
		}
		names = append(names, part.FormName())
		parts[part.FormName()] = string(data)
	}
}

func TestIncludeMultipartSourceAddsComponentAndRecipeBodies(t *testing.T) {
	contentRoot := t.TempDir()
	writeSourceMultipartTestFile(t, contentRoot, "index.html", "<h1>Home</h1>")

	componentsRoot := t.TempDir()
	writeSourceMultipartTestFile(t, componentsRoot, "text/trim.zig", "// trim\r\n")
	writeSourceMultipartTestFile(t, componentsRoot, "text/styles.css", "p{}")
	writeSourceMultipartTestFile(t, componentsRoot, "text/empty.txt", "")
	writeSourceMultipartTestFile(t, componentsRoot, "text/.DS_Store", "hidden")
	writeSourceMultipartTestFile(t, componentsRoot, "text/a\"b.txt", "quote")
	trimWasm, err := os.ReadFile(filepath.Join("text", "hello.wasm"))
	if err != nil {
		t.Fatalf("read Wasm fixture: %v", err)
	}
	writeSourceMultipartTestFile(t, componentsRoot, "text/trim.wasm", string(trimWasm))

	recipesRoot := t.TempDir()
	writeSourceMultipartTestFile(t, recipesRoot, "text/markdown/10-render.zig", "// render")
	writeSourceMultipartTestFile(t, recipesRoot, "text/markdown/.hidden.zig", "hidden")
	writeSourceMultipartTestFile(t, recipesRoot, "text/markdown/10-render.wasm", string(trimWasm))

	layout := RouterFileLayout{
		ContentRoot:            contentRoot,
		RecipesRoot:            recipesRoot,
		ComponentsRoot:         componentsRoot,
		IncludeMultipartSource: true,
	}
	files, err := loadRouterFileState(context.Background(), layout, qinternal.DefaultRouteOptions())
	if err != nil {
		t.Fatalf("loadRouterFileState: %v", err)
	}
	if want := []string{"/_components.multipart", "/_recipes.multipart"}; !slices.Equal(files.sourceMultipartRequestPaths, want) {
		t.Fatalf("source multipart paths=%v, want %v", files.sourceMultipartRequestPaths, want)
	}

	components, ok := files.staticAsset("/_components.multipart")
	if !ok || !strings.HasPrefix(components.contentType, "multipart/form-data; boundary=qip-") {
		t.Fatalf("components content type=%q ok=%v", components.contentType, ok)
	}
	// Compiled .wasm is already served at its own route, so only sources are packed.
	names, parts := readSourceMultipartParts(t, components.contentType, components.body)
	if want := []string{"text/a%22b.txt", "text/empty.txt", "text/styles.css", "text/trim.zig"}; !slices.Equal(names, want) {
		t.Fatalf("components part names=%v, want %v", names, want)
	}
	if want := map[string]string{
		"text/a%22b.txt":  "quote",
		"text/empty.txt":  "",
		"text/styles.css": "p{}",
		"text/trim.zig":   "// trim\r\n",
	}; !maps.Equal(parts, want) {
		t.Fatalf("components parts=%v, want %v", parts, want)
	}

	recipes, ok := files.staticAsset("/_recipes.multipart")
	if !ok {
		t.Fatal("missing /_recipes.multipart")
	}
	names, parts = readSourceMultipartParts(t, recipes.contentType, recipes.body)
	if want := []string{"text/markdown/10-render.wasm", "text/markdown/10-render.zig"}; !slices.Equal(names, want) {
		t.Fatalf("recipes part names=%v, want %v", names, want)
	}
	if parts["text/markdown/10-render.wasm"] != string(trimWasm) {
		t.Fatal("recipe .wasm bytes changed in the multipart body")
	}

	again, err := loadRouterFileState(context.Background(), layout, qinternal.DefaultRouteOptions())
	if err != nil {
		t.Fatalf("reload: %v", err)
	}
	if asset := again.sourceMultipartAssets["/_components.multipart"]; !bytes.Equal(asset.body, components.body) || asset.contentType != components.contentType {
		t.Fatal("components multipart bytes differ between loads")
	}

	state := &RouterServerState{RouterFileState: files}
	if paths := listRouterArchivePaths(state); !slices.Contains(paths, "/_components.multipart") || !slices.Contains(paths, "/_recipes.multipart") {
		t.Fatalf("archive paths %v are missing the source multipart bodies", paths)
	}
	response, ok, err := resolveKindredStaticRoute(context.Background(), state, "/_recipes.multipart")
	if err != nil || !ok || !bytes.Equal(response.Body, recipes.body) {
		t.Fatalf("Kindred static route for /_recipes.multipart: ok=%v err=%v", ok, err)
	}
}

// The exact bytes pin the format in docs/router-spec.md, which the Node
// router also has to produce.
func TestBuildSourceMultipartBytes(t *testing.T) {
	body, contentType, err := qinternal.BuildSourceMultipart([]qinternal.RecipeSourceAsset{
		{RequestPath: "/p/a.txt", Body: []byte("hi")},
		{RequestPath: "/p/b\nc", Body: nil},
	}, "/p/")
	if err != nil {
		t.Fatal(err)
	}
	// SHA-256 of "a.txt\n2\nhi" + "b%0Ac\n0\n".
	const b = "qip-46e74a7a2534367ac74813989ea0f690358e05558c42b1cae3cfd1c403753ac8"
	if contentType != "multipart/form-data; boundary="+b {
		t.Fatalf("content type=%q", contentType)
	}
	want := "--" + b + "\r\nContent-Disposition: form-data; name=\"a.txt\"\r\n\r\nhi\r\n" +
		"--" + b + "\r\nContent-Disposition: form-data; name=\"b%0Ac\"\r\n\r\n\r\n" +
		"--" + b + "--\r\n"
	if string(body) != want {
		t.Fatalf("body=%q, want %q", body, want)
	}

	// SHA-256 of nothing.
	const emptyBoundary = "qip-e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
	empty, emptyType, err := qinternal.BuildSourceMultipart(nil, "/p/")
	if err != nil {
		t.Fatal(err)
	}
	if emptyType != "multipart/form-data; boundary="+emptyBoundary || string(empty) != "--"+emptyBoundary+"--\r\n" {
		t.Fatalf("empty: type=%q body=%q", emptyType, empty)
	}
}

func TestIncludeMultipartSourceIsOptIn(t *testing.T) {
	contentRoot := t.TempDir()
	writeSourceMultipartTestFile(t, contentRoot, "index.html", "<h1>Home</h1>")
	recipesRoot := t.TempDir()
	writeSourceMultipartTestFile(t, recipesRoot, "text/markdown/10-render.zig", "// render")

	files, err := loadRouterFileState(context.Background(), RouterFileLayout{ContentRoot: contentRoot, RecipesRoot: recipesRoot}, qinternal.DefaultRouteOptions())
	if err != nil {
		t.Fatalf("loadRouterFileState: %v", err)
	}
	if _, ok := files.staticAsset("/_recipes.multipart"); ok || len(files.sourceMultipartRequestPaths) != 0 {
		t.Fatal("source multipart bodies must not be routed without --include-multipart-source")
	}

	// Only configured roots get a body.
	files, err = loadRouterFileState(context.Background(), RouterFileLayout{ContentRoot: contentRoot, RecipesRoot: recipesRoot, IncludeMultipartSource: true}, qinternal.DefaultRouteOptions())
	if err != nil {
		t.Fatalf("loadRouterFileState: %v", err)
	}
	if !slices.Equal(files.sourceMultipartRequestPaths, []string{"/_recipes.multipart"}) {
		t.Fatalf("source multipart paths=%v, want only /_recipes.multipart", files.sourceMultipartRequestPaths)
	}

	_, err = loadRouterFileState(context.Background(), RouterFileLayout{ContentRoot: contentRoot, IncludeMultipartSource: true}, qinternal.DefaultRouteOptions())
	if err == nil || !strings.Contains(err.Error(), "--include-multipart-source requires") {
		t.Fatalf("err=%v, want a missing-roots error", err)
	}
}
