package main

import (
	"bytes"
	"context"
	"crypto/sha256"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"sort"
	"strings"
	"sync"

	qinternal "github.com/royalicing/qip/internal"
)

// wasmCheckPasses remembers check and module digest pairs that passed. A
// verdict depends only on the bytes of both, so it holds across reloads.
var wasmCheckPasses sync.Map

type wasmCheckPassKey struct {
	check  [32]byte
	module [32]byte
}

type wasmCheck struct {
	name     string
	filePath string
	digest   [32]byte
	pipeline *qinternal.Pipeline
}

type wasmCheckModule struct {
	filePath string
	body     []byte
}

type wasmCheckFailure struct {
	modulePath string
	check      *wasmCheck
	message    string
}

// discoverWasmCheckFiles lists the active checks in a flat checks directory,
// sorted by filename. A leading - disables a check, and files that do not end
// in .wasm are ignored. A subdirectory fails, so a site written for scoped
// checks is never served by a router that would skip them.
func discoverWasmCheckFiles(checksRoot string) ([]string, error) {
	if checksRoot == "" {
		return nil, nil
	}
	entries, err := os.ReadDir(checksRoot)
	if err != nil {
		if os.IsNotExist(err) {
			return nil, nil
		}
		return nil, err
	}
	sort.Slice(entries, func(i, j int) bool { return entries[i].Name() < entries[j].Name() })
	var files []string
	for _, entry := range entries {
		filePath := filepath.Join(checksRoot, entry.Name())
		info, err := os.Stat(filePath)
		if err != nil {
			return nil, err
		}
		if info.IsDir() {
			return nil, fmt.Errorf("Wasm checks directory %s must be flat, but has subdirectory %s", displayRouterPath(checksRoot), entry.Name())
		}
		if !info.Mode().IsRegular() || !strings.HasSuffix(entry.Name(), ".wasm") || strings.HasPrefix(entry.Name(), "-") {
			continue
		}
		files = append(files, filePath)
	}
	return files, nil
}

// wasmCheckCompiler compiles checks with instance reuse, so a check sets up
// its memory once per load rather than once per module it checks.
func wasmCheckCompiler(compiler PipelineCompiler) PipelineCompiler {
	if runtime, ok := compiler.(*QIPRuntime); ok {
		opts := runtime.options
		opts.reuseInstances = true
		return newQIPRuntime(opts)
	}
	return compiler
}

func loadWasmChecks(ctx context.Context, checksRoot string, compiler PipelineCompiler) ([]*wasmCheck, error) {
	files, err := discoverWasmCheckFiles(checksRoot)
	if err != nil {
		return nil, err
	}
	compiler = wasmCheckCompiler(compiler)
	checks := make([]*wasmCheck, 0, len(files))
	closeChecks := func() {
		for _, check := range checks {
			check.pipeline.Close(ctx)
		}
	}
	for _, filePath := range files {
		check, err := loadWasmCheck(ctx, filePath, compiler)
		if err != nil {
			closeChecks()
			return nil, fmt.Errorf("Wasm check %s does not load: %w", displayRouterPath(filePath), err)
		}
		checks = append(checks, check)
	}
	return checks, nil
}

func loadWasmCheck(ctx context.Context, filePath string, compiler PipelineCompiler) (*wasmCheck, error) {
	body, err := os.ReadFile(filePath)
	if err != nil {
		return nil, err
	}
	pipeline, err := compiler.CompilePipeline(ctx, []ResolvedComponent{{
		Name:          filePath,
		WASM:          body,
		UniformValues: make(map[string]string),
	}})
	if err != nil {
		return nil, err
	}
	if err := validateWasmCheckPipeline(ctx, pipeline); err != nil {
		pipeline.Close(ctx)
		return nil, err
	}
	return &wasmCheck{
		name:     filepath.Base(filePath),
		filePath: filePath,
		digest:   sha256.Sum256(body),
		pipeline: pipeline,
	}, nil
}

// validateWasmCheckPipeline requires a check to be a single Content component
// with no imports that takes application/wasm, if it declares an input type.
func validateWasmCheckPipeline(ctx context.Context, pipeline *qinternal.Pipeline) error {
	if len(pipeline.Stages) != 1 {
		return errors.New("must be one Content component")
	}
	runStage, ok := pipeline.Stages[0].(*qinternal.RunStage)
	if !ok {
		return errors.New("must be a Content component, not a Tile component")
	}
	driver, ok := runStage.Driver.(*wasmRunDriver)
	if !ok {
		return nil
	}
	for _, fn := range driver.compiled.ImportedFunctions() {
		moduleName, name, _ := fn.Import()
		return fmt.Errorf("imports %s.%s", moduleName, name)
	}
	for _, memory := range driver.compiled.ImportedMemories() {
		moduleName, name, _ := memory.Import()
		return fmt.Errorf("imports %s.%s", moduleName, name)
	}
	contract, err := inspectContentPipelineStep(ctx, driver, 1)
	if err != nil {
		return err
	}
	if contract.inputless {
		return errors.New("takes no input")
	}
	if contract.hasDeclaredInputContentType {
		if mediaType := normalizeIncomingContentType(contract.declaredInputContentType); mediaType != "application/wasm" {
			return fmt.Errorf("declares input %s, not application/wasm", mediaType)
		}
	}
	return nil
}

// run returns "" when check passes body, or a message saying why it failed.
func (check *wasmCheck) run(ctx context.Context, body []byte, digest [32]byte) string {
	key := wasmCheckPassKey{check: check.digest, module: digest}
	if _, ok := wasmCheckPasses.Load(key); ok {
		return ""
	}
	output, err := check.pipeline.Process(ctx, qinternal.NewRawBytesContentWithType(body, "application/wasm"), 0)
	if err != nil {
		// The pipeline names the stage by its full path; name it once.
		detail := strings.TrimPrefix(err.Error(), "step 1 "+check.filePath+" ")
		if strings.HasPrefix(detail, "rejected input") || strings.HasPrefix(detail, "trapped") {
			return check.name + " " + detail
		}
		return fmt.Sprintf("%s failed: %s", check.name, detail)
	}
	outputBytes, err := qinternal.AsRawBytes(output)
	if err != nil {
		return fmt.Sprintf("%s returned unreadable output: %v", check.name, err)
	}
	if !bytes.Equal(outputBytes, body) {
		return fmt.Sprintf("%s returned different bytes; a Wasm check must return its input unchanged", check.name)
	}
	wasmCheckPasses.Store(key, struct{}{})
	return ""
}

// checkWasmModules runs every check over every module and returns one error
// listing every failure. Modules with identical bytes are checked once.
func checkWasmModules(ctx context.Context, checksRoot string, checks []*wasmCheck, modules []wasmCheckModule) error {
	type group struct {
		body  []byte
		paths []string
	}
	groups := make(map[[32]byte]*group)
	var digests [][32]byte
	for _, module := range modules {
		digest := sha256.Sum256(module.body)
		if existing, ok := groups[digest]; ok {
			existing.paths = append(existing.paths, module.filePath)
			continue
		}
		groups[digest] = &group{body: module.body, paths: []string{module.filePath}}
		digests = append(digests, digest)
	}

	var failures []wasmCheckFailure
	for _, check := range checks {
		for _, digest := range digests {
			g := groups[digest]
			message := check.run(ctx, g.body, digest)
			if message == "" {
				continue
			}
			for _, modulePath := range g.paths {
				failures = append(failures, wasmCheckFailure{modulePath: modulePath, check: check, message: message})
			}
		}
	}
	if len(failures) == 0 {
		return nil
	}
	sort.Slice(failures, func(i, j int) bool {
		if failures[i].modulePath != failures[j].modulePath {
			return failures[i].modulePath < failures[j].modulePath
		}
		return failures[i].check.name < failures[j].check.name
	})
	var out strings.Builder
	if len(failures) == 1 {
		out.WriteString("1 Wasm check failure")
	} else {
		fmt.Fprintf(&out, "%d Wasm check failures", len(failures))
	}
	fmt.Fprintf(&out, " in %s:", displayRouterPath(checksRoot))
	for _, failure := range failures {
		fmt.Fprintf(&out, "\n  %s: %s\n    qip run -i %s -- %s",
			displayRouterPath(failure.modulePath),
			failure.message,
			displayRouterPath(failure.modulePath),
			displayRouterPath(failure.check.filePath))
	}
	return errors.New(out.String())
}

// checkRouterFileState runs the Wasm checks over every active recipe and
// component module in files. It reads no new bytes: recipes are later
// compiled, and components served, from the same bytes that were checked.
func checkRouterFileState(ctx context.Context, checksRoot string, files *RouterFileState, compiler PipelineCompiler) error {
	checks, err := loadWasmChecks(ctx, checksRoot, compiler)
	if err != nil {
		return err
	}
	if len(checks) == 0 {
		return nil
	}
	defer func() {
		for _, check := range checks {
			check.pipeline.Close(ctx)
		}
	}()

	var modules []wasmCheckModule
	for _, candidates := range files.recipeFiles {
		for _, candidate := range candidates {
			modules = append(modules, wasmCheckModule{filePath: candidate.path, body: candidate.body})
		}
	}
	for _, requestPath := range files.componentRequestPaths {
		asset := files.componentAssets[requestPath]
		modules = append(modules, wasmCheckModule{filePath: asset.filePath, body: asset.body})
	}
	return checkWasmModules(ctx, checksRoot, checks, modules)
}

func displayRouterPath(filePath string) string {
	cwd, err := os.Getwd()
	if err != nil {
		return filePath
	}
	abs, err := filepath.Abs(filePath)
	if err != nil {
		return filePath
	}
	rel, err := filepath.Rel(cwd, abs)
	if err != nil || rel == ".." || strings.HasPrefix(rel, ".."+string(filepath.Separator)) {
		return filePath
	}
	return rel
}
