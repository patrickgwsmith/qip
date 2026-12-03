import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import test from "node:test";
import { decodeRenderResult } from "./lib/content-component-host.mjs";

const encoder = new TextEncoder();
const decoder = new TextDecoder();
const wasm = await readFile("text/html/x-post-from-html.wasm");
const fixture = await readFile(
  "test/fixtures/x-post-from-html/nasa-2119833829389041896.html",
);

async function load() {
  return (await WebAssembly.instantiate(wasm, {})).instance.exports;
}

function readString(exports, ptrName, sizeName) {
  return decoder.decode(
    new Uint8Array(exports.memory.buffer, exports[ptrName](), exports[sizeName]()),
  );
}

function render(exports, input) {
  const bytes = typeof input === "string" ? encoder.encode(input) : input;
  assert.ok(bytes.byteLength <= exports.input_utf8_cap());
  new Uint8Array(exports.memory.buffer, exports.input_ptr(), bytes.byteLength).set(bytes);
  const result = decodeRenderResult(exports.render(bytes.byteLength));
  if (result.failed) {
    const modes = exports.failure_modes_per_input_offset();
    return { offset: Math.floor(result.value / modes), mode: result.value % modes };
  }
  return JSON.parse(
    decoder.decode(new Uint8Array(exports.memory.buffer, result.outputPointer, result.value)),
  );
}

test("x-post-from-html declares HTML input and JSON output", async () => {
  const exports = await load();
  assert.equal(readString(exports, "input_content_type_ptr", "input_content_type_size"), "text/html");
  assert.equal(readString(exports, "output_content_type_ptr", "output_content_type_size"), "application/json");
  assert.equal(exports.failure_modes_per_input_offset(), 4);
});

test("x-post-from-html extracts the post from a saved x.com page", async () => {
  const exports = await load();
  assert.deepEqual(render(exports, fixture), {
    id: "2119833829389041896",
    url: "https://x.com/NASA/status/2119833829389041896",
    created_at_ms: 1794242744000,
    lang: "en",
    text: "The weekend ends. The mission keeps going.\n\nThis is what American ambition looks like. 🇺🇸🚀 https://t.co/C5d5Z0imPm",
    display_text_range: [0, 90],
    author: {
      id: "11348282",
      name: "NASA",
      screen_name: "NASA",
      avatar_url: "https://pbs.twimg.com/profile_images/1321163587679784960/0ZxKlEKB_normal.jpg",
      profile_image_shape: "Square",
      is_blue_verified: true,
      verified_type: "Government",
    },
    counts: { replies: 115, reposts: 410, quotes: 27, likes: 2926, bookmarks: 190, views: 1119698 },
    media: [
      {
        type: "video",
        url: "https://pbs.twimg.com/amplify_video_thumb/2119833138889158657/img/tBwXGqHF9Nt0cudp.jpg",
        width: 3840,
        height: 2160,
        indices: [91, 114],
      },
    ],
    urls: [],
    quote: null,
    poll: null,
    card: null,
  });
});

test("x-post-from-html rejects a page without post data and recovers", async () => {
  const exports = await load();
  const crawlerPage = '<html><head><meta property="og:title" content="NASA on X"></head></html>';
  assert.deepEqual(render(exports, crawlerPage), { offset: encoder.encode(crawlerPage).length, mode: 0 });

  const tombstone =
    '<script>x("{\\"data\\":{\\"tweet_result_by_rest_id\\":{\\"result\\":{\\"__typename\\":\\"TweetTombstone\\"}}}}")</script>';
  assert.deepEqual(render(exports, tombstone), { offset: tombstone.indexOf('"{'), mode: 2 });

  assert.equal(render(exports, fixture).id, "2119833829389041896");
});

test("x-post-from-html reads a quoted post, a poll and a link card", async () => {
  const exports = await load();
  const dir = "test/fixtures/x-post-from-html/";
  const quote = render(exports, await readFile(`${dir}elonmusk-2119812607117062451-quote.html`, "utf8"));
  assert.equal(quote.text, "Project Crystal Sun");
  assert.equal(quote.quote.author.screen_name, "SawyerMerritt");
  assert.equal(quote.quote.media.length, 1);
  assert.equal(quote.quote.counts, undefined);

  const poll = render(exports, await readFile(`${dir}mattpocockuk-1925021766793019888-poll.html`, "utf8"));
  assert.deepEqual(poll.poll, {
    choices: [
      { label: "Software quality", count: 1441 },
      { label: "Iteration speed", count: 1212 },
      { label: "🍿", count: 636 },
    ],
    final: true,
    ends_at: "2025-05-22T02:52:08Z",
    duration_minutes: 1440,
  });

  const card = render(exports, await readFile(`${dir}better_auth-2117734443452699061-card.html`, "utf8"));
  assert.equal(card.card.type, "summary_large_image");
  assert.equal(card.card.domain, "better-auth.com");
  assert.equal(card.card.image.width, 800);
  assert.deepEqual(card.urls[0].display_url, "better-auth.com/blog/security-…");
});
