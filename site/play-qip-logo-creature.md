# QIP logo creature

Hover over the QIP logo and its twelve bars spring apart into a character or a three-letter term from around QIP. Click the stage to pin a shape in place, or pick one below.

<style>
.creature-deck {
  max-width: 680px;
  margin-block: 1.25rem 1.75rem;
  border: 1px solid var(--line);
  border-radius: 10px;
  overflow: hidden;
  background: color-mix(in srgb, var(--bg) 92%, black);
}
.creature-stage {
  position: relative;
  display: grid;
  place-items: center;
  padding: 0.75rem 0.75rem 0.25rem;
  background:
    radial-gradient(ellipse 68% 58% at 50% 52%, color-mix(in srgb, var(--link) 8%, transparent), transparent 72%),
    radial-gradient(color-mix(in srgb, var(--line) 42%, transparent) 1px, transparent 1px);
  background-size: 100% 100%, 24px 24px;
  background-position: center, center;
  transition: border-color 160ms ease;
}
.creature-stage qip-play {
  display: block;
  width: min(100%, 640px);
}
.creature-controls {
  display: grid;
  gap: 0.75rem;
  padding: 0.9rem 1rem 1rem;
  border-top: 1px solid var(--line);
  background: var(--bg);
}
.creature-actions {
  display: flex;
  flex-wrap: wrap;
  gap: 0.45rem;
  align-items: center;
}
.creature-groups {
  display: grid;
  gap: 0.5rem;
}
.creature-group {
  display: flex;
  flex-wrap: wrap;
  align-items: center;
  gap: 0.35rem;
}
.creature-group-label {
  min-width: 6.2rem;
  font-size: 0.78rem;
  color: var(--muted);
  text-transform: uppercase;
  letter-spacing: 0.06em;
}
.creature-deck button {
  display: inline-flex;
  align-items: center;
  gap: 0.4rem;
  padding: 0.32rem 0.62rem;
  border: 1px solid var(--line);
  border-radius: 6px;
  background: color-mix(in srgb, var(--bg) 88%, var(--text));
  color: var(--text);
  font: inherit;
  font-size: 0.84rem;
  line-height: 1.25;
  cursor: pointer;
  transition: border-color 120ms ease, background-color 120ms ease, color 120ms ease;
}
.creature-deck button:hover {
  border-color: var(--link);
  color: var(--link-hover);
}
.creature-deck button[aria-pressed="true"] {
  border-color: var(--link);
  background: color-mix(in srgb, var(--link) 18%, var(--bg));
  color: var(--link);
}
.creature-deck button:focus-visible {
  outline: 2px solid var(--link);
  outline-offset: 2px;
}
.creature-deck kbd {
  font-family: inherit;
  font-size: 0.72rem;
  color: var(--muted);
  padding: 0.05rem 0.28rem;
  border: 1px solid var(--line);
  border-radius: 4px;
  background: var(--bg);
}
.creature-actions .creature-spacer {
  margin-inline-start: auto;
}
</style>

<div class="creature-deck" id="qip-logo-creature-deck">
  <div class="creature-stage">
    <qip-play id="qip-logo-creature-player" aria-label="QIP logo that rearranges into a character or a word" canvas-width="min(100%, 640px)" touch-action="pan-y">
      <source id="qip-logo-creature-source" src="/gui/qip-logo-creature.wasm" type="application/wasm" />
    </qip-play>
  </div>
  <div class="creature-controls" aria-label="Logo creature controls">
    <div class="creature-actions">
      <button type="button" data-key="ArrowLeft" title="Previous shape">Prev <kbd>←</kbd></button>
      <button type="button" data-key="n" title="Next shape">Next <kbd>N</kbd></button>
      <button type="button" data-key="c" title="Pick a new color palette">Colors <kbd>C</kbd></button>
      <button type="button" data-key="Escape" class="creature-spacer" title="Return to resting logo">Logo <kbd>Esc</kbd></button>
    </div>
    <div class="creature-groups">
      <div class="creature-group" role="group" aria-label="Characters">
        <span class="creature-group-label">Characters</span>
        <button type="button" data-shape data-key="1">Crab</button>
        <button type="button" data-shape data-key="2">Bird</button>
        <button type="button" data-shape data-key="3">Giraffe</button>
        <button type="button" data-shape data-key="4">Starfish</button>
        <button type="button" data-shape data-key="5">Snail</button>
        <button type="button" data-shape data-key="6">Flamingo</button>
      </div>
      <div class="creature-group" role="group" aria-label="Terms">
        <span class="creature-group-label">Terms</span>
        <button type="button" data-shape data-key="7">.SVG</button>
        <button type="button" data-shape data-key="8">.CSV</button>
        <button type="button" data-shape data-key="9">.PNG</button>
        <button type="button" data-shape data-key="0">.ZIG</button>
        <button type="button" data-shape data-key="-">TUI|</button>
        <button type="button" data-shape data-key="=">GUI</button>
      </div>
    </div>
  </div>
</div>

<script>
  document.getElementById("qip-logo-creature-source").setAttribute(
    "data-uniform-seed", String(crypto.getRandomValues(new Uint32Array(1))[0])
  );
  (() => {
    const deck = document.getElementById("qip-logo-creature-deck");
    const player = document.getElementById("qip-logo-creature-player");
    const shapeButtons = [...deck.querySelectorAll("button[data-shape]")];
    const clearActive = () => {
      for (const btn of shapeButtons) btn.setAttribute("aria-pressed", "false");
    };
    const sendKey = (key) => {
      const surface = player.querySelector("img, canvas, div") || player;
      surface.dispatchEvent(new KeyboardEvent("keydown", { key, bubbles: true, cancelable: true }));
      surface.dispatchEvent(new KeyboardEvent("keyup", { key, bubbles: true, cancelable: true }));
    };
    deck.addEventListener("click", (event) => {
      const button = event.target.closest("button[data-key]");
      if (!button) return;
      const key = button.dataset.key;
      if (button.hasAttribute("data-shape")) {
        clearActive();
        button.setAttribute("aria-pressed", "true");
      } else if (key === "Escape" || key === "n" || key === "ArrowLeft") {
        clearActive();
      }
      sendKey(key);
    });
  })();
</script>

Press `Space` or `Enter` to pin or release the current shape, `N` or `←`/`→` to step through shapes, `C` for a new palette, `1`–`6` for characters, `7`–`=` for terms, and `Esc` to return to the logo.

## How the bars work

Every shape uses only the twelve bars of the QIP logo at their real sizes. The bars can move and rotate, but they never stretch; the only added shapes are the eyes and a soft ground shadow. Each bar follows its own spring with a staggered start and occasional extra spin on the way.

Once in place, each character breathes, blinks, and looks towards the pointer. The crab snaps its pincers, the starfish waves, the bird flaps its wing, and the giraffe swishes its tail. Characters smile with `^ ^` eyes when they land, when you click them, and every so often on their own.

## Typography and effects

The terms use a 3 × 5 bar font. Each letter is defined as strokes of a given length, and the build assigns each stroke a free logo bar of that length; spare bars tuck under a matching stroke of the same color. The six-cell bar is too long for any letter, so it becomes the mark:

- **File formats (`.SVG`, `.CSV`, `.PNG`, `.ZIG`)**: the six-cell bar shrinks to a single-cell leading period, the one place a bar changes size. `SVG` uses an angular `S` with the spare five-cell bar as a diagonal spine; `CSV` has enough short bars for a square `S`.
- **Terminal (`TUI|`)**: the six-cell bar becomes a blinking cursor after the word. Letters and cursor share one monochrome CRT phosphor with bloom and scanlines—P1 or P31 green, P3 amber, P4 white, or gas-plasma orange.
- **Neon sign (`GUI`)**: the six-cell bar and spare three-cell bar lie end to end as a full-width underline. Every letter and the underline glow in their own color and switch hues one after another every 4 seconds, flickering as each tube relights.

Palettes are picked in OKLCH around a random hue with analogous, split-complementary, or triadic partners, lowering chroma until every color fits in sRGB. The resting logo stays the site's orange.

## Component details

The component returns SVG frames from [`qip-logo-creature.wasm`](/gui/qip-logo-creature.wasm). It asks `<qip-play>` for frames only while something moves; when the logo is at rest, it renders nothing until the next pointer or key event. To replay the same sequence of palettes in another host, call `uniform_set_seed(u32)` before the first `render(0)`.
