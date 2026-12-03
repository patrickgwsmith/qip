// Times one components/rgba Tile filter under wazero, timing only the
// tile_rgba32float_64x64 calls, as tools/benchmark-rgba-wgsl-ports.mjs does
// under V8. That script runs this; see it for the arguments.
//
//	go run ./tools/bench-rgba-tiles-wazero <image.f32> <size> <runs> <filter.wasm> <position|pointer> [name=value ...]
//
// Prints a JSON object: {"ms": fastest run, "halo": halo in pixels}.
package main

import (
	"context"
	"encoding/binary"
	"fmt"
	"math"
	"os"
	"strconv"
	"strings"
	"time"

	"github.com/tetratelabs/wazero"
	"github.com/tetratelabs/wazero/api"
)

func main() {
	if err := run(os.Args[1:]); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}

// encode converts a number to the Wasm parameter type t.
func encode(t api.ValueType, v float64) uint64 {
	switch t {
	case api.ValueTypeF32:
		return api.EncodeF32(float32(v))
	case api.ValueTypeF64:
		return api.EncodeF64(v)
	case api.ValueTypeI64:
		return uint64(int64(v))
	default:
		return api.EncodeI32(int32(v))
	}
}

func call(ctx context.Context, f api.Function, args ...float64) ([]uint64, error) {
	types := f.Definition().ParamTypes()
	if len(types) != len(args) {
		return nil, fmt.Errorf("%s takes %d params, given %d", f.Definition().Name(), len(types), len(args))
	}
	raw := make([]uint64, len(args))
	for i, a := range args {
		raw[i] = encode(types[i], a)
	}
	return f.Call(ctx, raw...)
}

func run(args []string) error {
	if len(args) < 5 {
		return fmt.Errorf("usage: bench-rgba-tiles-wazero <image.f32> <size> <runs> <filter.wasm> <position|pointer> [name=value ...]")
	}
	image, err := os.ReadFile(args[0])
	if err != nil {
		return err
	}
	size, _ := strconv.Atoi(args[1])
	runs, _ := strconv.Atoi(args[2])
	wasm, err := os.ReadFile(args[3])
	if err != nil {
		return err
	}
	pointer := args[4] == "pointer"
	pixels := make([]float32, len(image)/4)
	for i := range pixels {
		pixels[i] = math.Float32frombits(binary.LittleEndian.Uint32(image[i*4:]))
	}

	ctx := context.Background()
	// QIP_BENCH_CLOSE_ON_CONTEXT_DONE=1 matches the runtime config qip uses
	// (internal/wasmruntime), which adds interruption checks to loops.
	config := wazero.NewRuntimeConfig()
	if os.Getenv("QIP_BENCH_CLOSE_ON_CONTEXT_DONE") == "1" {
		config = config.WithCloseOnContextDone(true)
	}
	r := wazero.NewRuntimeWithConfig(ctx, config)
	defer r.Close(ctx)
	mod, err := r.Instantiate(ctx, wasm)
	if err != nil {
		return err
	}
	for _, kv := range args[5:] {
		name, value, _ := strings.Cut(kv, "=")
		v, err := strconv.ParseFloat(value, 64)
		if err != nil {
			return err
		}
		f := mod.ExportedFunction("uniform_set_" + name)
		if f == nil {
			return fmt.Errorf("no uniform_set_%s", name)
		}
		if _, err := call(ctx, f, v); err != nil {
			return err
		}
	}
	if f := mod.ExportedFunction("uniform_set_width_and_height"); f != nil {
		if _, err := call(ctx, f, float64(size), float64(size)); err != nil {
			return err
		}
	}
	halo := 0
	if f := mod.ExportedFunction("calculate_halo_px"); f != nil {
		res, err := f.Call(ctx)
		if err != nil {
			return err
		}
		halo = max(0, int(int32(res[0])))
	}
	res, err := mod.ExportedFunction("input_ptr").Call(ctx)
	if err != nil {
		return err
	}
	inputPtr := uint32(res[0])
	tile := mod.ExportedFunction("tile_rgba32float_64x64")
	tileTypes := tile.Definition().ParamTypes()
	span := 64 + 2*halo
	mem := mod.Memory()
	buf, ok := mem.Read(inputPtr, uint32(span*span*16))
	if !ok {
		return fmt.Errorf("tile does not fit in memory")
	}
	clamp := func(v int) int { return min(max(v, 0), size-1) }
	raw := make([]uint64, len(tileTypes))

	best := math.Inf(1)
	for i := 0; i < runs+2; i++ {
		var elapsed time.Duration
		for y := 0; y < size; y += 64 {
			for x := 0; x < size; x += 64 {
				for row := 0; row < span; row++ {
					sy := clamp(y+row-halo) * size
					for col := 0; col < span; col++ {
						s := (sy + clamp(x+col-halo)) * 4
						d := (row*span + col) * 16
						for lane := 0; lane < 4; lane++ {
							binary.LittleEndian.PutUint32(buf[d+lane*4:], math.Float32bits(pixels[s+lane]))
						}
					}
				}
				if pointer {
					raw[0] = encode(tileTypes[0], float64(inputPtr))
				} else {
					raw[0] = encode(tileTypes[0], float64(x-halo))
					raw[1] = encode(tileTypes[1], float64(y-halo))
				}
				start := time.Now()
				if _, err := tile.Call(ctx, raw...); err != nil {
					return err
				}
				elapsed += time.Since(start)
			}
		}
		if i >= 2 {
			best = min(best, float64(elapsed.Nanoseconds())/1e6)
		}
	}
	fmt.Printf("{\"ms\":%f,\"halo\":%d}\n", best, halo)
	return nil
}
