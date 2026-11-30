package main

import (
	"errors"
	"fmt"
)

// describeWasmOffset names the function whose code body holds offset, for rejections from
// components that take application/wasm, such as wasm-bounded-loops. Function indices count
// imported functions, as wasm-objdump and wasm-tools do, and a name section adds the name. It
// returns "" when the offset is outside every function body or the module doesn't parse; the
// result is only a hint in an error message.
func describeWasmOffset(module []byte, offset int) string {
	index, name, ok := wasmFunctionAt(module, offset)
	if !ok {
		return ""
	}
	if name != "" {
		return fmt.Sprintf(" in function %d %s", index, name)
	}
	return fmt.Sprintf(" in function %d", index)
}

var errWasmOffsetParse = errors.New("malformed wasm")

type wasmOffsetReader struct {
	data []byte
	off  int
}

func (r *wasmOffsetReader) byte() (byte, error) {
	if r.off >= len(r.data) {
		return 0, errWasmOffsetParse
	}
	b := r.data[r.off]
	r.off++
	return b, nil
}

func (r *wasmOffsetReader) uleb() (uint64, error) {
	var value uint64
	for shift := uint(0); shift < 64; shift += 7 {
		b, err := r.byte()
		if err != nil {
			return 0, err
		}
		value |= uint64(b&0x7f) << shift
		if b&0x80 == 0 {
			return value, nil
		}
	}
	return 0, errWasmOffsetParse
}

func (r *wasmOffsetReader) skip(n uint64) error {
	if n > uint64(len(r.data)-r.off) {
		return errWasmOffsetParse
	}
	r.off += int(n)
	return nil
}

func (r *wasmOffsetReader) bytes() ([]byte, error) {
	n, err := r.uleb()
	if err != nil {
		return nil, err
	}
	start := r.off
	if err := r.skip(n); err != nil {
		return nil, err
	}
	return r.data[start:r.off], nil
}

// valType skips a value or reference type, including the typed-reference forms whose heap type
// is an LEB128.
func (r *wasmOffsetReader) valType() error {
	b, err := r.byte()
	if err != nil {
		return err
	}
	if b == 0x63 || b == 0x64 {
		_, err = r.uleb()
	}
	return err
}

func (r *wasmOffsetReader) limits() error {
	flags, err := r.byte()
	if err != nil {
		return err
	}
	if _, err := r.uleb(); err != nil {
		return err
	}
	if flags&1 != 0 {
		_, err = r.uleb()
	}
	return err
}

// importedFunctionCount counts the function imports in an import section payload.
func importedFunctionCount(payload []byte) (int, error) {
	r := &wasmOffsetReader{data: payload}
	count, err := r.uleb()
	if err != nil {
		return 0, err
	}
	functions := 0
	for range count {
		if _, err := r.bytes(); err != nil {
			return 0, err
		}
		if _, err := r.bytes(); err != nil {
			return 0, err
		}
		kind, err := r.byte()
		if err != nil {
			return 0, err
		}
		switch kind {
		case 0x00: // func
			functions++
			_, err = r.uleb()
		case 0x01: // table
			if err = r.valType(); err == nil {
				err = r.limits()
			}
		case 0x02: // memory
			err = r.limits()
		case 0x03: // global
			if err = r.valType(); err == nil {
				_, err = r.byte()
			}
		case 0x04: // tag
			if _, err = r.byte(); err == nil {
				_, err = r.uleb()
			}
		default:
			return 0, errWasmOffsetParse
		}
		if err != nil {
			return 0, err
		}
	}
	return functions, nil
}

// wasmFunctionNames reads the function-name subsection of a "name" custom section payload.
func wasmFunctionNames(payload []byte) map[int]string {
	r := &wasmOffsetReader{data: payload}
	for r.off < len(r.data) {
		id, err := r.byte()
		if err != nil {
			return nil
		}
		sub, err := r.bytes()
		if err != nil {
			return nil
		}
		if id != 1 {
			continue
		}
		sr := &wasmOffsetReader{data: sub}
		count, err := sr.uleb()
		if err != nil {
			return nil
		}
		names := map[int]string{}
		for range count {
			index, err := sr.uleb()
			if err != nil {
				return names
			}
			name, err := sr.bytes()
			if err != nil {
				return names
			}
			names[int(index)] = string(name)
		}
		return names
	}
	return nil
}

func wasmFunctionAt(module []byte, offset int) (index int, name string, ok bool) {
	if len(module) < 8 || string(module[:4]) != "\x00asm" {
		return 0, "", false
	}
	r := &wasmOffsetReader{data: module, off: 8}
	imported := 0
	found := -1
	var names map[int]string
	for r.off < len(module) {
		id, err := r.byte()
		if err != nil {
			return 0, "", false
		}
		payload, err := r.bytes()
		if err != nil {
			return 0, "", false
		}
		payloadStart := r.off - len(payload)
		switch id {
		case 0:
			cr := &wasmOffsetReader{data: payload}
			if sectionName, err := cr.bytes(); err == nil && string(sectionName) == "name" {
				names = wasmFunctionNames(payload[cr.off:])
			}
		case 2:
			if imported, err = importedFunctionCount(payload); err != nil {
				return 0, "", false
			}
		case 10:
			cr := &wasmOffsetReader{data: payload}
			count, err := cr.uleb()
			if err != nil {
				return 0, "", false
			}
			for i := range int(count) {
				body, err := cr.bytes()
				if err != nil {
					return 0, "", false
				}
				start := payloadStart + cr.off - len(body)
				if offset >= start && offset < start+len(body) {
					found = i
					break
				}
			}
		}
	}
	if found < 0 {
		return 0, "", false
	}
	index = imported + found
	if n := names[index]; n != "" {
		name = "$" + n
	}
	return index, name, true
}
