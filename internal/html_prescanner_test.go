package qinternal

import (
	"reflect"
	"testing"
)

func TestPrescanHTMLSourcePaths(t *testing.T) {
	body := []byte(`
		<img src="/images/hero.png?width=2#preview">
		<script SRC='../app.js'></script>
		<custom-element src=/components/tool.wasm></custom-element>
		<img src="/images/hero.png">
		<img src="https://cdn.example/image.png">
		<img src="data:image/png;base64,AA==">
		<!-- <img src="/ignored-comment.png"> -->
		<script>const example = '</scripture><img src="/ignored-script.png">';</script>
		<iframe src="/frame"><img src="/ignored-fallback.png"></iframe>
	`)
	want := []string{"/images/hero.png", "/app.js", "/components/tool.wasm", "/frame"}
	if got := prescanHTMLSourcePaths(body, "/docs/page"); !reflect.DeepEqual(got, want) {
		t.Fatalf("prescanHTMLSourcePaths()=%v, want %v", got, want)
	}
}

func TestPrescanHTMLLinkHrefPaths(t *testing.T) {
	body := []byte(`
		<link rel="stylesheet" href="/site.css">
		<link href="../theme.css?v=2" rel="preload stylesheet">
		<link rel=manifest href=/app.webmanifest>
		<link rel="modulepreload" href="/elements/qip-view.js">
		<link rel="prefetch" href="/_recipes.multipart">
		<link rel="canonical" href="/docs/other">
		<link rel="icon" href="/favicon.ico">
		<link rel="stylesheet">
		<link href="/no-rel.css">
		<a rel="prefetch" href="/page-link">
		<!-- <link rel="stylesheet" href="/ignored.css"> -->
		<link rel="stylesheet" href="https://cdn.example/x.css">
	`)
	want := []string{"/site.css", "/theme.css", "/app.webmanifest", "/elements/qip-view.js", "/_recipes.multipart"}
	if got := prescanHTMLSourcePaths(body, "/docs/page"); !reflect.DeepEqual(got, want) {
		t.Fatalf("prescanHTMLSourcePaths()=%v, want %v", got, want)
	}
}
