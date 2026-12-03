//! Times one components/rgba Tile filter under Wasmtime (Cranelift), timing
//! only the tile_rgba32float_64x64 calls, as tools/benchmark-rgba-wgsl-ports.mjs
//! does under V8. That script runs this; see it for the arguments.
//!
//!   bench-rgba-tiles-wasmtime <image.f32> <size> <runs> <filter.wasm> <position|pointer> [name=value ...]
//!
//! Prints a JSON object: {"ms": fastest run, "halo": halo in pixels}.

use std::time::{Duration, Instant};
use wasmtime::{Engine, Func, Instance, Module, Store, Val, ValType};

fn encode(t: &ValType, v: f64) -> Val {
    match t {
        ValType::F32 => Val::F32((v as f32).to_bits()),
        ValType::F64 => Val::F64(v.to_bits()),
        ValType::I64 => Val::I64(v as i64),
        _ => Val::I32(v as i32),
    }
}

fn call(store: &mut Store<()>, f: Func, args: &[f64]) -> Result<Vec<Val>, String> {
    let ty = f.ty(&*store);
    let params: Vec<ValType> = ty.params().collect();
    if params.len() != args.len() {
        return Err(format!("takes {} params, given {}", params.len(), args.len()));
    }
    let vals: Vec<Val> = params.iter().zip(args).map(|(t, &a)| encode(t, a)).collect();
    let mut results = vec![Val::I32(0); ty.results().len()];
    f.call(&mut *store, &vals, &mut results).map_err(|e| e.to_string())?;
    Ok(results)
}

fn main() {
    if let Err(e) = run() {
        eprintln!("{e}");
        std::process::exit(1);
    }
}

fn run() -> Result<(), String> {
    let args: Vec<String> = std::env::args().skip(1).collect();
    if args.len() < 5 {
        return Err("usage: bench-rgba-tiles-wasmtime <image.f32> <size> <runs> <filter.wasm> <position|pointer> [name=value ...]".into());
    }
    let image = std::fs::read(&args[0]).map_err(|e| e.to_string())?;
    let size: i64 = args[1].parse().map_err(|_| "bad size")?;
    let runs: usize = args[2].parse().map_err(|_| "bad runs")?;
    let pointer = args[4] == "pointer";

    let engine = Engine::default();
    let module = Module::from_file(&engine, &args[3]).map_err(|e| e.to_string())?;
    let mut store = Store::new(&engine, ());
    let instance = Instance::new(&mut store, &module, &[]).map_err(|e| e.to_string())?;
    let func = |store: &mut Store<()>, name: &str| instance.get_func(&mut *store, name);

    for kv in &args[5..] {
        let (name, value) = kv.split_once('=').ok_or("expected name=value")?;
        let v: f64 = value.parse().map_err(|_| format!("bad value {value}"))?;
        let f = func(&mut store, &format!("uniform_set_{name}")).ok_or(format!("no uniform_set_{name}"))?;
        call(&mut store, f, &[v])?;
    }
    if let Some(f) = func(&mut store, "uniform_set_width_and_height") {
        call(&mut store, f, &[size as f64, size as f64])?;
    }
    let halo = match func(&mut store, "calculate_halo_px") {
        Some(f) => call(&mut store, f, &[])?[0].unwrap_i32().max(0) as i64,
        None => 0,
    };
    let input_ptr_fn = func(&mut store, "input_ptr").ok_or("no input_ptr")?;
    let input_ptr = call(&mut store, input_ptr_fn, &[])?[0].unwrap_i32() as u32 as usize;
    let tile = func(&mut store, "tile_rgba32float_64x64").ok_or("no tile function")?;
    let tile_params: Vec<ValType> = tile.ty(&store).params().collect();
    let memory = instance.get_memory(&mut store, "memory").ok_or("no memory")?;
    let span = 64 + 2 * halo;
    if input_ptr + (span * span * 16) as usize > memory.data_size(&store) {
        return Err("tile does not fit in memory".into());
    }
    let clamp = |v: i64| v.clamp(0, size - 1);
    let mut vals = vec![Val::I32(0); tile_params.len()];

    let mut best = f64::INFINITY;
    for i in 0..runs + 2 {
        let mut elapsed = Duration::ZERO;
        for y in (0..size).step_by(64) {
            for x in (0..size).step_by(64) {
                let buf = &mut memory.data_mut(&mut store)[input_ptr..];
                for row in 0..span {
                    let sy = clamp(y + row - halo) * size;
                    for col in 0..span {
                        let s = ((sy + clamp(x + col - halo)) * 16) as usize;
                        let d = ((row * span + col) * 16) as usize;
                        buf[d..d + 16].copy_from_slice(&image[s..s + 16]);
                    }
                }
                if pointer {
                    vals[0] = encode(&tile_params[0], input_ptr as f64);
                } else {
                    vals[0] = encode(&tile_params[0], (x - halo) as f64);
                    vals[1] = encode(&tile_params[1], (y - halo) as f64);
                }
                let start = Instant::now();
                tile.call(&mut store, &vals, &mut []).map_err(|e| e.to_string())?;
                elapsed += start.elapsed();
            }
        }
        if i >= 2 {
            best = best.min(elapsed.as_secs_f64() * 1e3);
        }
    }
    println!("{{\"ms\":{best},\"halo\":{halo}}}");
    Ok(())
}
