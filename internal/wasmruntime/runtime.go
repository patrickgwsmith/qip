package wasmruntime

import (
	"context"

	"github.com/tetratelabs/wazero"
)

// New returns a wazero runtime with no cancellation checkpoints: module
// execution always runs to completion, so a non-terminating module hangs the
// caller rather than timing out.
//
// qip deliberately has no execution timeout. The Node.js host cannot cancel a
// synchronous Wasm call either, so a timeout would only ever exist on one host.
// WithCloseOnContextDone also puts a check on every loop back-edge and function
// entry, which slowed tight loops (such as the WGSL pixel kernels) 6–8×, and it
// miscompiled some modules on the compiler backend (observed on darwin/arm64
// with wazero v1.11.0 and v1.12.0: a Zig-compiled store loop wrote wrong
// bytes). Use wasm-bounded-loops.wasm to prove termination instead.
func New(ctx context.Context) wazero.Runtime {
	return wazero.NewRuntime(ctx)
}
