# Running QIP in Kotlin

Kotlin can run a QIP component with [Chicory](https://chicory.dev/), a WebAssembly runtime written in pure Java. Chicory needs no native libraries, so the same code runs on the JVM and in an Android app. The app loads the `.wasm` file, writes UTF-8 input into its memory, calls `render`, and copies the UTF-8 output back into a `String`.

QIP uses *component* to mean a small unit that follows a QIP contract. A QIP component is currently a [WebAssembly Core module](https://webassembly.github.io/spec/core/), not a [WebAssembly Component Model](https://component-model.bytecodealliance.org/) component. Use Chicory's `Parser` and `Instance` APIs. QIP components also have no WASI imports, so this example does not configure WASI or expose host capabilities.

## Create the project

This example uses Kotlin 2.2, Java 17 or later, Gradle, and Chicory 1.7.5. Create `build.gradle.kts`; the Chicory `runtime` dependency provides the interpreter and WebAssembly parser:

```kotlin
plugins {
    kotlin("jvm") version "2.2.21"
    application
}

repositories {
    mavenCentral()
}

dependencies {
    implementation("com.dylibso.chicory:runtime:1.7.5")
}

kotlin {
    jvmToolchain(17)
}

application {
    mainClass.set("MainKt")
}
```

Download the component into the project root, or build it from this repository
with `make text/markdown/gfm-commonmark.0.31.2.wasm`:

```bash
curl -fLO https://qip.dev/text/markdown/gfm-commonmark.0.31.2.wasm
```

```text
markdown-example/
├── build.gradle.kts
├── gfm-commonmark.0.31.2.wasm
└── src/main/kotlin/Main.kt
```

## Render Markdown

This example assumes a trusted GFM component that follows the QIP Content contract. Use an artifact you built, tested, or admitted through a controlled process. The wrapper checks caller-controlled input capacity; it does not validate arbitrary Wasm.

Errors are split by who caused them. `markdownToHtml` throws a `RenderException` only for problems with the input or a trap: input larger than the component's capacity, input the component rejects, or a render that traps. A missing export means the wrong `.wasm` was bundled. That is a developer error, so the example throws `IllegalStateException` through Kotlin's `checkNotNull` and `error`, the same way Kotlin reports any other broken invariant. Callers can catch `RenderException` without also hiding a bad build.

Create `src/main/kotlin/Main.kt`:

```kotlin
import com.dylibso.chicory.runtime.ExportFunction
import com.dylibso.chicory.runtime.Instance
import com.dylibso.chicory.runtime.Memory
import com.dylibso.chicory.runtime.TrapException
import com.dylibso.chicory.wasm.InvalidException
import com.dylibso.chicory.wasm.Parser
import com.dylibso.chicory.wasm.WasmModule
import java.io.File

/** Errors caused by the input. A wrong or broken component throws IllegalStateException. */
sealed class RenderException(message: String, cause: Throwable? = null) :
    Exception(message, cause) {
    class InputTooLarge(val size: Int, val capacity: Long) :
        RenderException("Markdown input exceeds component capacity: $size > $capacity")

    class Rejected : RenderException("rejected input")

    class Trapped(cause: TrapException) : RenderException("component trapped", cause)
}

class MarkdownRenderer(module: WasmModule) {
    private val instance = Instance.builder(module).build()

    // A missing export means the wrong .wasm was bundled: a developer error,
    // not bad input, so these throw IllegalStateException.
    private val memory: Memory = checkNotNull(instance.memory()) { "component exports memory" }
    private val inputPtr = export("input_ptr")
    private val inputUtf8Cap = export("input_utf8_cap")
    private val render = export("render")

    private fun export(name: String): ExportFunction =
        try {
            instance.export(name)
        } catch (e: InvalidException) {
            error("component does not export $name")
        }

    fun markdownToHtml(markdown: String): String {
        val source = markdown.encodeToByteArray()
        try {
            val capacity = inputUtf8Cap.apply()[0]
            if (source.size > capacity) {
                throw RenderException.InputTooLarge(source.size, capacity)
            }
            memory.write(inputPtr.apply()[0].toInt(), source)

            val packed = render.apply(source.size.toLong())[0]
            if (packed < 0) throw RenderException.Rejected()
            val ptr = (packed ushr 32 and 0x7FFF_FFFF).toInt()
            val size = (packed and 0xFFFF_FFFF).toInt()
            return memory.readBytes(ptr, size).decodeToString()
        } catch (e: TrapException) {
            throw RenderException.Trapped(e)
        }
    }
}

fun main() {
    val module = Parser.parse(File("gfm-commonmark.0.31.2.wasm"))
    val renderer = MarkdownRenderer(module)

    val markdown = """
        # Project status

        | Feature | Status |
        | --- | --- |
        | Kotlin host | Ready |

        - [x] Load the component from disk
        - [x] Render **GFM**
    """.trimIndent()

    print(renderer.markdownToHtml(markdown))
}
```

Run it from the project root, so the relative `.wasm` path resolves:

```bash
gradle run
```

The output is HTML:

```html
<h1>Project status</h1>
<table>
<thead>
<tr>
<th>Feature</th>
<th>Status</th>
</tr>
</thead>
<tbody>
<tr>
<td>Kotlin host</td>
<td>Ready</td>
</tr>
</tbody>
</table>
<ul>
<li><input checked="" disabled="" type="checkbox"> Load the component from disk</li>
<li><input checked="" disabled="" type="checkbox"> Render <strong>GFM</strong></li>
</ul>
```

## How the boundary maps to Kotlin

The loader is runtime-specific; the QIP calls are not:

1. `Parser.parse` reads the WebAssembly Core module.
2. `Instance.builder(module).build()` instantiates it with no imports.
3. `instance.export` looks each export up once, when the renderer is created,
   so a missing export fails at startup rather than on the first render.
4. `encodeToByteArray` encodes the Markdown as UTF-8, and the wrapper checks its
   length against `input_utf8_cap()`.
5. `memory.write` copies those bytes to `input_ptr()`.
6. `render(input_size)` returns the rejection bit, output pointer, and size in
   one packed `i64` value. Chicory returns it as a signed `Long`, so a negative
   value means the top bit is set and the input was rejected; `ushr` and `and`
   pull out the pointer and size.
7. `memory.readBytes` copies the accepted range, and `decodeToString` decodes
   it as UTF-8.

Chicory passes and returns every Wasm value as a `Long`, which is why the
arguments use `toLong()` and the results use `toInt()`.

This wrapper trusts the known-valid GFM component and checks only the
caller-controlled input size. A host accepting arbitrary Wasm has a different
validation boundary; see [Known And Untrusted
Components](/docs/content-component#known-and-untrusted-components).

## Traps and reuse

If `render` traps, Chicory throws a `TrapException` and the example wraps it in
`RenderException.Trapped`. Treat that render as failed and do not read the
output buffer; it may contain stale or partial bytes. Drop that
`MarkdownRenderer` and create a new one from the same `WasmModule` before
another render.

The example parses the module once and keeps one renderer. For repeated
renders, call `markdownToHtml` again. Each renderer owns mutable memory, so
never run two renders on one renderer at the same time. Give each worker its
own `MarkdownRenderer` built from the shared `WasmModule`, or serialize access
to a shared one with `synchronized` or a coroutine `Mutex`.

Chicory's default interpreter keeps setup small. It also offers runtime and
build-time compilation when profiling shows that interpretation is the
bottleneck; those modes add build or startup work and are separate from the QIP
contract.

## On Android

Add the same `com.dylibso.chicory:runtime` dependency to the app module, put
the `.wasm` file in `src/main/assets/`, and parse it from the asset stream
instead of a `File`:

```kotlin
val module = context.assets.open("gfm-commonmark.0.31.2.wasm").use { Parser.parse(it) }
val renderer = MarkdownRenderer(module)
```

Rendering is CPU work, so call `markdownToHtml` off the main thread, for example
inside `withContext(Dispatchers.Default) { … }`. Parse the module once and keep
it for the life of the process.

## Other components

The same calls run any Content component. Its exports tell you what changes:

| Export | What the host does |
| --- | --- |
| `input_bytes_cap` instead of `input_utf8_cap` | Copies raw bytes in. The input does not need to be UTF-8. |
| `output_bytes_cap` instead of `output_utf8_cap` | Keeps the output as bytes instead of decoding a string. |
| `uniform_set_<key>` | Calls the setter after writing input and before `render`. |
| No `input_ptr` | The component is a generator: skip the input steps and call `render(0)`. |
| `failure_modes_per_input_offset` | On rejection, divide the low 32 bits by its value: the quotient is the input offset and the remainder is the failure mode. See [optional failure detail](/docs/content-component#optional-failure-detail). |

This variant passes bytes in and returns bytes. With
[`bytes/bytes-to-sha256.wasm`](https://qip.dev/bytes/bytes-to-sha256.wasm) it
returns the 32-byte SHA-256 digest of the input. It reuses `RenderException`
from the example above:

```kotlin
fun renderBytes(input: ByteArray, instance: Instance): ByteArray {
    val memory = checkNotNull(instance.memory()) { "component exports memory" }
    val capacity = instance.export("input_bytes_cap").apply()[0]
    if (input.size > capacity) throw RenderException.InputTooLarge(input.size, capacity)
    memory.write(instance.export("input_ptr").apply()[0].toInt(), input)

    val packed = instance.export("render").apply(input.size.toLong())[0]
    if (packed < 0) throw RenderException.Rejected()
    val ptr = (packed ushr 32 and 0x7FFF_FFFF).toInt()
    val size = (packed and 0xFFFF_FFFF).toInt()
    return memory.readBytes(ptr, size)
}
```

[`text/currency-format-en-us.wasm`](https://qip.dev/text/currency-format-en-us.wasm)
takes a decimal amount as UTF-8 and a `currency` uniform holding an ISO 4217
numeric code. Call the setter between writing the input and calling `render`:

```kotlin
memory.write(inputPtr, input)                       // "1234567.895"
instance.export("uniform_set_currency").apply(840)  // US dollars
val packed = instance.export("render").apply(input.size.toLong())[0]
// the output is "$1,234,567.90"
```

A component resets its uniforms to their defaults after each render, so set
every uniform you need before every call. Some setters carry a suffix after
`__`, such as `uniform_set_quality__0x64`; see [Uniforms](/docs/uniforms).

## Run untrusted Wasm through the QIP host

Core Wasm validation does not establish the QIP contract. Use the `qip` CLI
for a module whose exports and behavior you do not trust. The host checks the
component contract and returned output range and capacity. It rejects memory
growth by default.

Install the Go QIP CLI and put `$(go env GOPATH)/bin` on `PATH`:

```bash
go install github.com/royalicing/qip@latest
```

This separate example runs `./component.wasm`, passes stdin and stdout through,
and throws if the host call fails. It allows 64 MiB of Wasm linear memory and
kills the subprocess after five seconds, since `qip` has no execution timeout of
its own:

```kotlin
import java.io.IOException
import java.util.concurrent.TimeUnit

fun main() {
    val process = ProcessBuilder(
        "qip", "run", "--max-memory", "67108864",
        "--capacities-must-fit", "./component.wasm",
    ).inheritIO().start()

    if (!process.waitFor(5, TimeUnit.SECONDS)) {
        process.destroyForcibly()
        throw IOException("QIP host timed out")
    }
    if (process.exitValue() != 0) {
        throw IOException("QIP host failed: ${process.exitValue()}")
    }
}
```

The host uses the module's declared content types; this example does not
assume the output is HTML. Contract checks do not prove that the module
performs the intended transform. The memory limit covers Wasm linear memory,
not the whole host process. See [Hard limits](/docs/hard-limits) for the checks
and their limits. Hosting untrusted Wasm in process requires these validation
and resource controls before using the direct call flow.

## When to use something else

Keep ordinary Kotlin code in charge of database access, HTTP calls, authentication, logging, coroutines, and application workflow. QIP fits the deterministic Markdown-to-HTML step. If the transform needs Kotlin objects, callbacks, or framework services throughout its execution, a normal Kotlin or Java library will usually be simpler. QIP pays off when the same `.wasm` must give identical bytes on Android, on the server, and in other hosts.

The [Java guide](/docs/running-in-java) shows the same Chicory calls with Maven.
