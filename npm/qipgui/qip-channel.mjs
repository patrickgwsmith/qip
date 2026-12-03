// The client side of the qipgui shared channel protocol (docs/qipgui-sync-protocol.md):
// the SSE reader and writer, field lines, entry checks, a log reader that reconnects from
// the last applied sequence number, and a sender that posts one batch at a time. It knows
// nothing about terminals or GUI components, so other hosts can use it too.

import { createHash, randomBytes } from "node:crypto";

export const MAX_BATCH_INPUTS = 64;
const MAX_PENDING_INPUTS = 1024;
const MAX_MODULE_BYTES = 16 * 1024 * 1024;
const POST_TIMEOUT_MS = 5000;
const I64_MAX = (1n << 63n) - 1n;

// An error that reconnecting cannot fix: the client must stop and tell the user.
export class ChannelError extends Error {}

// Reads one application/x-www-form-urlencoded field line. The first value of a name wins.
export function parseFieldLine(line) {
  if (line === "" || line.startsWith("?") || /[\r\n]/.test(line)) {
    throw new ChannelError("a field line is empty, starts with ?, or has a line break");
  }
  const fields = new Map();
  for (const [name, value] of new URLSearchParams(line)) {
    if (!fields.has(name)) fields.set(name, value);
  }
  return fields;
}

// Parses an HTTP Allow header (RFC 9110, section 10.2.1): returns true if POST is listed,
// false if the header is present without POST, and null if the header is absent.
export function allowPermitsPost(header) {
  if (header === null || header === undefined) return null;
  return header.split(",").some((token) => token.replace(/^[ \t]+|[ \t]+$/g, "") === "POST");
}

export function formatFieldLine(fields) {
  return new URLSearchParams(Object.entries(fields).map(([name, value]) => [name, String(value)])).toString();
}

// Splits a text/event-stream into events. Each event keeps its data lines as a list, so a
// batch is never joined into one string. An event without a blank line after it stays in
// the buffer and is dropped when the stream ends.
export class SSEParser {
  constructor() {
    this.buffer = "";
    this.event = null;
  }

  // True when the stream stopped inside an event or a line.
  get partial() {
    return this.buffer !== "" || this.event !== null;
  }

  push(text) {
    this.buffer += text;
    const events = [];
    for (;;) {
      const match = /\r\n|\n|\r(?!$)/.exec(this.buffer);
      if (!match) break;
      const line = this.buffer.slice(0, match.index);
      this.buffer = this.buffer.slice(match.index + match[0].length);
      if (line === "") {
        if (this.event) events.push(this.event);
        this.event = null;
        continue;
      }
      if (line.startsWith(":")) continue;
      const colon = line.indexOf(":");
      const name = colon < 0 ? line : line.slice(0, colon);
      let value = colon < 0 ? "" : line.slice(colon + 1);
      if (value.startsWith(" ")) value = value.slice(1);
      if (name === "data") (this.event ??= { id: null, event: null, data: [] }).data.push(value);
      else if (name === "event") (this.event ??= { id: null, event: null, data: [] }).event = value;
      else if (name === "id") (this.event ??= { id: null, event: null, data: [] }).id = value;
    }
    return events;
  }
}

// Writes one SSE event. id is left out of a POST body.
export function formatEvent({ id = null, event, data }) {
  return (id === null ? "" : `id: ${id}\n`) + `event: ${event}\n` + data.map((line) => `data: ${line}\n`).join("") + "\n";
}

function required(fields, name) {
  const value = fields.get(name);
  if (value === undefined) throw new ChannelError(`the ${name} field is missing`);
  return value;
}

function i32(fields, name) {
  const text = required(fields, name);
  const value = /^(?:0|-?[1-9][0-9]{0,9})$/.test(text) ? Number(text) : NaN;
  if (!(value >= -2147483648 && value <= 2147483647)) throw new ChannelError(`${name} is not an i32 decimal integer`);
  return value;
}

function timeMS(fields) {
  const text = required(fields, "time_ms");
  if (!/^[1-9][0-9]{0,18}$/.test(text)) throw new ChannelError("time_ms is not a decimal integer");
  const value = BigInt(text);
  if (value > I64_MAX) throw new ChannelError("time_ms is outside 1 to the i64 maximum");
  return value;
}

const BASE64 = /^(?:[A-Za-z0-9+/]{4})*(?:[A-Za-z0-9+/]{2}==|[A-Za-z0-9+/]{3}=)?$/;

function base64(text, name) {
  if (!BASE64.test(text)) throw new ChannelError(`${name} is not base64 with padding`);
  return Buffer.from(text, "base64");
}

const LOOPBACK_HOSTS = new Set(["localhost", "127.0.0.1", "[::1]"]);

// Channel and module URLs use HTTPS. Plain HTTP is only accepted for a loopback host, and
// only when the caller permits it, so a local test server works without certificates.
export function checkedURL(text, { loopback = false, name = "url" } = {}) {
  let url;
  try {
    url = new URL(text);
  } catch {
    throw new ChannelError(`${name} is not an absolute URL`);
  }
  if (url.username || url.password) throw new ChannelError(`${name} must not hold a user name or password`);
  if (url.protocol === "https:") return url;
  if (url.protocol === "http:" && loopback && LOOPBACK_HOSTS.has(url.hostname)) return url;
  throw new ChannelError(`${name} must use HTTPS`);
}

export function isLoopbackHTTP(url) {
  return url.protocol === "http:" && LOOPBACK_HOSTS.has(url.hostname);
}

export function validUpdateID(text) {
  return /^[A-Za-z0-9_-]{1,64}$/.test(text);
}

function moduleFields(fields, options) {
  const integrity = required(fields, "integrity");
  if (!integrity.startsWith("sha256-") || base64(integrity.slice(7), "integrity").length !== 32) {
    throw new ChannelError("integrity is not sha256- and a base64 SHA-256 digest");
  }
  return { url: checkedURL(required(fields, "url"), options).href, integrity };
}

// Reads one input line of an update: a key or a pointer event.
export function parseInputLine(line) {
  const fields = parseFieldLine(line);
  const type = required(fields, "type");
  if (type === "key") return { type, keysym: i32(fields, "keysym"), flags: i32(fields, "flags") };
  if (type === "pointer") return { type, mask: i32(fields, "mask"), x: i32(fields, "x"), y: i32(fields, "y") };
  throw new ChannelError(`unknown input type ${type}`);
}

export function formatInputLine(input) {
  return input.type === "key"
    ? formatFieldLine({ type: "key", keysym: input.keysym, flags: input.flags })
    : formatFieldLine({ type: "pointer", mask: input.mask, x: input.x, y: input.y });
}

// The body of a POST: one update event with no id and no time_ms.
export function formatUpdateBody(updateID, inputs) {
  return formatEvent({ event: "update", data: [formatFieldLine({ update_id: updateID }), ...inputs.map(formatInputLine)] });
}

// Checks one SSE event from the log and converts its fields to their types.
export function parseEntry(event, options = {}) {
  if (event.id === null || !/^(?:0|[1-9][0-9]{0,15})$/.test(event.id) || !Number.isSafeInteger(Number(event.id))) {
    throw new ChannelError("a log entry has no valid sequence number");
  }
  const seq = Number(event.id);
  if (!event.data.length) throw new ChannelError(`entry ${seq} has no data lines`);
  const type = event.event;
  try {
    const first = parseFieldLine(event.data[0]);
    if (type === "update") {
      const updateID = required(first, "update_id");
      if (!validUpdateID(updateID)) throw new ChannelError("update_id is not valid");
      if (event.data.length < 2) throw new ChannelError("an update has no inputs");
      return { seq, type, time: timeMS(first), updateID, inputs: event.data.slice(1).map(parseInputLine) };
    }
    if (type === "module") {
      if (event.data.length !== 1) throw new ChannelError("a module entry must have one data line");
      const input = base64(first.get("input") ?? "", "input");
      return { seq, type, time: timeMS(first), ...moduleFields(first, options), input: new Uint8Array(input) };
    }
    if (type === "prefetch") {
      if (event.data.length !== 1) throw new ChannelError("a prefetch entry must have one data line");
      return { seq, type, ...moduleFields(first, options) };
    }
    if (type === "closed") {
      if (event.data.length !== 1) throw new ChannelError("a closed entry must have one data line");
      return { seq, type, reason: required(first, "reason") };
    }
  } catch (error) {
    if (error instanceof ChannelError) throw new ChannelError(`entry ${seq} is not valid: ${error.message}`);
    throw error;
  }
  throw new ChannelError(`entry ${seq} has the unknown type ${type ?? "(none)"}; this client cannot continue`);
}

// Reads a time event: the server's channel clock, sent outside the log. It has no id.
export function parseTimeEvent(event) {
  if (event.id !== null || event.data.length !== 1) throw new ChannelError("a time event must have no id and one data line");
  return timeMS(parseFieldLine(event.data[0]));
}

// Runs the log of a channel together with the wakes that its component asks for, in
// channel time order, so that every client reaches the same state.
//
//   reset(moduleEntry)        make a new instance of the module and give it its input
//   update(time, inputs)      run one update; returns { wake, accepted }, where wake is
//                             the bigint that finish_update returned
//
//   unconfirmed(ordinal)      true while the local input with this ordinal is still
//                             waiting to appear in the log (see ChannelClient.send)
//
// A wake that is earlier than the next log entry is part of the shared history, because
// all clients run it at the same time with the same state. A client runs wakes ahead of
// the log (advanceTo) so that animations play between entries. If an entry then arrives
// with a time_ms that is not after the last update that ran, the timeline makes a new
// instance and replays from the module entry. Replays do not render.
//
// An editor's own input can also run ahead of the log (predict), so it shows without
// waiting for the server. A prediction is never part of the shared history: each entry
// that arrives while one is held makes the timeline replay the log, and then run again
// the predicted inputs that are still unconfirmed, after the entries. Inputs that reached
// the log, or that the server will never log, drop out of the predictions.
export class ChannelTimeline {
  constructor({ reset, update, unconfirmed = () => false }) {
    this.reset = reset;
    this.update = update;
    this.unconfirmed = unconfirmed;
    this.module = null;
    this.entries = [];
    this.predictions = [];
    this.lastEntryTime = 0n;
    this.ran = 0n;
    this.wake = null;
    this.offset = null;
    this.replays = 0;
  }

  // Estimates the channel clock from a time that the server sent at local time localMS.
  // The estimate is behind the server by the shortest delay seen, so wakes rarely run
  // past an entry that is still on its way.
  observe(time, localMS) {
    const offset = time - BigInt(Math.floor(localMS));
    if (this.offset === null || offset > this.offset) this.offset = offset;
  }

  now(localMS) {
    return this.offset === null ? null : BigInt(Math.floor(localMS)) + this.offset;
  }

  run(time, inputs) {
    const { wake, accepted } = this.update(time, inputs);
    if (typeof wake !== "bigint" || wake < time) throw new ChannelError("the component returned a wake time that is not valid");
    this.ran = time;
    this.wake = wake > time ? wake : null;
    return accepted;
  }

  // Runs the wakes that are earlier than time. Returns how many ran.
  wakesBefore(time) {
    let count = 0;
    while (this.wake !== null && this.wake < time) {
      this.run(this.wake, []);
      count += 1;
    }
    return count;
  }

  startModule(entry) {
    if (entry.time <= this.lastEntryTime) throw new ChannelError("module time_ms must be greater than the previous entry");
    this.lastEntryTime = entry.time;
    this.module = entry;
    this.entries = [];
    // Input predicted for the module before this one would not apply to the new one.
    this.predictions = [];
    this.reset(entry);
    this.run(entry.time, []);
  }

  // Applies an update entry. Returns true when the frame can have changed.
  applyUpdate(entry) {
    if (this.module === null) throw new ChannelError("an update arrived before a module");
    if (entry.time <= this.lastEntryTime) throw new ChannelError("update time_ms must be greater than the previous entry");
    this.lastEntryTime = entry.time;
    this.entries.push(entry);
    // The state holds predicted input, so the entry must go before it.
    if (entry.time <= this.ran || this.predictions.length) {
      this.replay();
      return true;
    }
    const woke = this.wakesBefore(entry.time) > 0;
    return this.run(entry.time, entry.inputs) || woke;
  }

  // Runs local input ahead of the log at time, an estimate of the channel clock. Each
  // input is { ordinal, input }. Returns true when the frame can have changed.
  predict(time, inputs) {
    if (this.module === null || !inputs.length) return false;
    const prediction = { time, inputs };
    this.predictions.push(prediction);
    return this.runPrediction(prediction);
  }

  runPrediction({ time, inputs }) {
    // An entry that arrived after the prediction was made can be later than its time.
    const at = time > this.ran ? time : this.ran + 1n;
    const woke = this.wakesBefore(at) > 0;
    return this.run(at, inputs.map(({ input }) => input)) || woke;
  }

  // Replays if a prediction holds input that is no longer unconfirmed, such as input
  // that the server refused. Returns true when it replayed.
  settle() {
    if (!this.predictions.some(({ inputs }) => inputs.some(({ ordinal }) => !this.unconfirmed(ordinal)))) return false;
    this.replay();
    return true;
  }

  replay() {
    this.replays += 1;
    this.reset(this.module);
    this.run(this.module.time, []);
    for (const entry of this.entries) {
      this.wakesBefore(entry.time);
      this.run(entry.time, entry.inputs);
    }
    this.predictions = this.predictions
      .map(({ time, inputs }) => ({ time, inputs: inputs.filter(({ ordinal }) => this.unconfirmed(ordinal)) }))
      .filter(({ inputs }) => inputs.length);
    for (const prediction of this.predictions) this.runPrediction(prediction);
  }

  // Runs the wakes up to and including time. Returns true if one ran.
  advanceTo(time) {
    return this.wakesBefore(time + 1n) > 0;
  }
}

// Downloads a module and stops unless its bytes have the SHA-256 digest in integrity.
export async function fetchModule({ url, integrity }, { fetch = globalThis.fetch, signal } = {}) {
  const timeout = AbortSignal.timeout(30_000);
  const response = await fetch(url, { redirect: "error", signal: signal ? AbortSignal.any([signal, timeout]) : timeout });
  if (!response.ok) throw new ChannelError(`${url} returned HTTP ${response.status}`);
  const chunks = [];
  let length = 0;
  for await (const chunk of response.body ?? []) {
    length += chunk.byteLength;
    if (length > MAX_MODULE_BYTES) throw new ChannelError(`${url} exceeds 16 MiB`);
    chunks.push(chunk);
  }
  const bytes = Buffer.concat(chunks, length);
  if (`sha256-${createHash("sha256").update(bytes).digest("base64")}` !== integrity) {
    throw new ChannelError(`${url} does not have the digest that the channel gives`);
  }
  return bytes;
}

const aborted = (signal) => new Promise((resolve) => {
  if (signal.aborted) return resolve();
  signal.addEventListener("abort", () => resolve(), { once: true });
});

const sleep = (ms, signal) => new Promise((resolve) => {
  if (signal.aborted) return resolve();
  const timer = setTimeout(done, ms);
  function done() {
    clearTimeout(timer);
    signal.removeEventListener("abort", done);
    resolve();
  }
  signal.addEventListener("abort", done);
});

// Reads the log of one channel and sends input to it.
//
//   apply(entry)     async; called for each entry in sequence order, one at a time
//   onStatus(status) called when the connection, the role or the message changes
//   onTime(time)     called with the bigint time_ms of each time event
//   onLost()         called when input that send() queued will never reach the log
//   view             never send input, whatever the capability permits
//
// The role starts as "unknown" unless view is true. The server's Allow header (on HEAD,
// GET, or POST) sets the role to "editor" or "viewer". If a server omits Allow, the
// client learns its role from the first POST (202 or 403).
export class ChannelClient {
  constructor({
    url, apply, onStatus = () => {}, onTime = () => {}, onLost = () => {}, view = false, fetch = globalThis.fetch, retryMS = 250,
  }) {
    const channelURL = checkedURL(url, { loopback: true, name: "the channel URL" });
    if (channelURL.search || channelURL.hash) throw new ChannelError("the channel URL must not have a query or a fragment");
    this.host = channelURL.host;
    // Module URLs on a loopback HTTP server are only followed for a channel that is on one.
    this.loopback = isLoopbackHTTP(channelURL);
    this.eventsURL = `${channelURL.href.replace(/\/+$/, "")}/events`;
    this.apply = apply;
    this.onStatus = onStatus;
    this.onTime = onTime;
    this.onLost = onLost;
    this.fetch = fetch;
    this.retryMS = retryMS;
    this.status = { connection: "connecting", role: view ? "view-only" : "unknown", seq: null, message: "" };
    this.applied = null;
    this.lastTime = 0n;
    this.pending = [];
    // The ordinal of pending[0]. Each queued input has an ordinal one more than the last.
    this.pendingStart = 0;
    this.inflight = null;
    // Batches that were sent and are not yet in the log, oldest first.
    this.unlogged = [];
    this.lostInput = false;
    this.pumping = false;
    this.stopper = new AbortController();
  }

  setStatus(changes) {
    Object.assign(this.status, changes);
    this.onStatus({ ...this.status, host: this.host });
  }

  roleChanges(allowHeader) {
    const permits = allowPermitsPost(allowHeader);
    if (permits === null || this.status.role === "view-only") return { permits, changes: {} };
    if (!permits) this.dropPending();
    return { permits, changes: { role: permits ? "editor" : "viewer" } };
  }

  // Probes the events URL with HEAD to learn whether the capability permits POST
  // (true, false, or null if the server sent no Allow header) before opening a stream.
  async probe({ signal } = {}) {
    const timeout = AbortSignal.timeout(POST_TIMEOUT_MS);
    const response = await this.fetch(this.eventsURL, {
      method: "HEAD", redirect: "error", signal: signal ? AbortSignal.any([signal, timeout]) : timeout,
    });
    await response.body?.cancel();
    if (response.status === 404) throw new ChannelError("the channel does not exist or the server deleted it");
    if (response.status >= 400 && response.status < 500) {
      throw new ChannelError(`the server refused the channel request with HTTP ${response.status}`);
    }
    if (!response.ok) throw new Error(`HTTP ${response.status}`);
    const { permits, changes } = this.roleChanges(response.headers.get("allow"));
    if (changes.role && changes.role !== this.status.role) this.setStatus(changes);
    return permits;
  }

  get canSend() {
    const { role, connection } = this.status;
    return (role === "unknown" || role === "editor") && connection !== "closed" && !this.stopper.signal.aborted;
  }

  stop() {
    this.stopper.abort();
  }

  // Resolves after the closed entry or stop(). Rejects when the client cannot continue.
  async run() {
    const { signal } = this.stopper;
    let failures = 0;
    while (!signal.aborted) {
      const before = this.applied;
      let problem = "";
      try {
        if (await this.readStream()) return;
      } catch (error) {
        if (signal.aborted) return;
        if (error instanceof ChannelError) {
          this.stop();
          throw error;
        }
        problem = error?.cause?.code ?? error?.message ?? String(error);
      }
      if (signal.aborted) return;
      failures = this.applied === before ? failures + 1 : 0;
      this.setStatus({ connection: "reconnecting", message: problem });
      await sleep(Math.min(this.retryMS * 2 ** Math.min(failures, 5), 5000), signal);
    }
  }

  // Reads one stream to its end. Returns true after the closed entry.
  async readStream() {
    const cursor = this.applied;
    const reader = new AbortController();
    const signal = AbortSignal.any([reader.signal, this.stopper.signal]);
    const response = await this.fetch(this.eventsURL + (cursor === null ? "" : `?after=${cursor}`), {
      headers: { accept: "text/event-stream" }, redirect: "error", signal,
    });
    try {
      if (response.status === 404) throw new ChannelError("the channel does not exist or the server deleted it");
      if (response.status >= 400 && response.status < 500 && response.status !== 429) {
        throw new ChannelError(`the server refused the log request with HTTP ${response.status}`);
      }
      if (!response.ok) throw new Error(`HTTP ${response.status}`);
      if ((response.headers.get("content-type") ?? "").split(";")[0].trim().toLowerCase() !== "text/event-stream") {
        throw new ChannelError("the server did not answer with text/event-stream");
      }
      const { changes } = this.roleChanges(response.headers.get("allow"));
      this.setStatus({ ...changes, connection: "connected", message: "" });
      if (this.pending.length) this.pump();
      const parser = new SSEParser();
      const decoder = new TextDecoder();
      let first = true;
      for await (const chunk of response.body) {
        for (const event of parser.push(decoder.decode(chunk, { stream: true }))) {
          if (event.event === "time") {
            const time = parseTimeEvent(event);
            if (time < this.lastTime) throw new ChannelError("a time event is earlier than a log entry");
            try {
              this.onTime(time);
            } catch (error) {
              throw error instanceof ChannelError ? error : new ChannelError(error?.message ?? String(error), { cause: error });
            }
            continue;
          }
          const entry = parseEntry(event, { loopback: this.loopback });
          if (this.applied !== null && entry.seq <= this.applied) continue;
          const wasFirst = first;
          first = false;
          if (this.applied === null) {
            if (entry.type !== "module") throw new ChannelError("the log does not start with a module entry");
          } else if (entry.seq !== this.applied + 1 && entry.type !== "module") {
            // A module entry discards all state before it, so a gap before one is harmless:
            // the server removed entries that the cursor asked for. Any other gap at the
            // start of a stream means the server cannot supply the entries.
            if (wasFirst) throw new ChannelError(`the server does not have the log entries after ${this.applied}`);
            return false;
          }
          if (entry.time !== undefined && entry.time <= this.lastTime) {
            throw new ChannelError(`entry ${entry.seq} has a time_ms that does not increase`);
          }
          // A batch counts as logged before apply runs, so apply sees its inputs as confirmed.
          if (entry.type === "update") this.logged(entry.updateID);
          try {
            await this.apply(entry);
          } catch (error) {
            throw error instanceof ChannelError ? error : new ChannelError(error?.message ?? String(error), { cause: error });
          }
          if (this.stopper.signal.aborted) return false;
          this.applied = entry.seq;
          if (entry.time !== undefined) this.lastTime = entry.time;
          if (entry.type === "closed") {
            // The server logs every batch it accepted before the closed entry.
            const lost = this.pending.length > 0 || this.unlogged.length > 0 || this.lostInput;
            this.pendingStart += this.pending.length;
            this.pending = [];
            this.unlogged = [];
            if (lost) this.onLost();
            this.setStatus({
              connection: "closed", seq: entry.seq,
              message: lost ? `${entry.reason}; unconfirmed input was lost` : entry.reason,
            });
            this.stop();
            return true;
          }
          this.setStatus({ seq: entry.seq });
        }
      }
      return false;
    } finally {
      reader.abort();
    }
  }

  // True while the input with this ordinal is queued or sent but not yet in the log.
  unconfirmed(ordinal) {
    if (ordinal >= this.pendingStart && ordinal < this.pendingStart + this.pending.length) return true;
    return this.unlogged.some(({ from, to }) => ordinal >= from && ordinal < to);
  }

  dropPending() {
    if (!this.pending.length) return;
    this.pendingStart += this.pending.length;
    this.pending = [];
    this.onLost();
  }

  // A batch that the server will never log, such as one that it refused.
  forget(batch) {
    const index = this.unlogged.indexOf(batch);
    if (index < 0) return;
    this.unlogged.splice(index, 1);
    this.onLost();
  }

  // An update entry arrived. If it is one of this client's batches, the batch is in the
  // log. Its POST is left alone: it ends with a response, a network failure or its
  // timeout, and nothing waits for it or sends it again.
  logged(updateID) {
    const index = this.unlogged.findIndex(({ id }) => id === updateID);
    if (index < 0) return;
    const [batch] = this.unlogged.splice(index, 1);
    batch.confirmed = true;
    batch.logged.abort();
    const changes = {};
    if (this.status.role === "unknown") changes.role = "editor";
    if (this.status.connection === "connected" && this.status.message) changes.message = "";
    if (Object.keys(changes).length) this.setStatus(changes);
  }

  // Queues inputs for the next batch. An input changes shared state only when it arrives
  // in the log. Returns the ordinal of each input (null for one that was dropped), which
  // stays unconfirmed until the input is in the log or lost, or null if this client
  // cannot send. A pointer move that replaces the last queued one takes its ordinal.
  send(inputs) {
    if (!this.canSend) return null;
    const ordinals = [];
    for (const input of inputs) {
      const last = this.pending.at(-1);
      // Only the latest position of a pointer that keeps the same buttons matters.
      if (input.type === "pointer" && last?.type === "pointer" && last.mask === input.mask) {
        this.pending[this.pending.length - 1] = input;
        ordinals.push(this.pendingStart + this.pending.length - 1);
      } else if (this.pending.length < MAX_PENDING_INPUTS) {
        ordinals.push(this.pendingStart + this.pending.length);
        this.pending.push(input);
      } else {
        ordinals.push(null);
        this.setStatus({ message: "input dropped: the server is not confirming it" });
      }
    }
    this.pump();
    return ordinals;
  }

  async pump() {
    if (this.pumping || this.status.connection === "connecting") return;
    this.pumping = true;
    try {
      while (this.pending.length && this.canSend) {
        const from = this.pendingStart;
        const inputs = this.pending.splice(0, MAX_BATCH_INPUTS);
        this.pendingStart += inputs.length;
        const batch = {
          id: randomBytes(12).toString("base64url"), from, to: from + inputs.length, confirmed: false, logged: new AbortController(),
        };
        this.inflight = batch;
        this.unlogged.push(batch);
        if (!await this.post(batch, formatUpdateBody(batch.id, inputs))) this.forget(batch);
        this.inflight = null;
      }
    } finally {
      this.pumping = false;
    }
  }

  // Sends one batch until the server answers or the batch arrives in the log. Returns
  // false if the server will not log it.
  async post(batch, body) {
    const stop = this.stopper.signal;
    for (let attempt = 0; !batch.confirmed && !stop.aborted; attempt += 1) {
      // Only stop() and the timeout end a request early. Seeing the batch in the log does
      // not, because ending a POST early says nothing about whether the server stored it.
      const request = this.fetch(this.eventsURL, {
        method: "POST", headers: { "content-type": "text/event-stream" }, body, redirect: "error",
        signal: AbortSignal.any([stop, AbortSignal.timeout(POST_TIMEOUT_MS)]),
      }).then(async (response) => {
        await response.body?.cancel();
        return { status: response.status, allow: response.headers.get("allow") };
      }).catch(() => ({ status: 0, allow: null })); // A timeout or a network failure: the batch stays pending.
      const { status, allow } = await Promise.race([request, aborted(batch.logged.signal).then(() => ({ status: 0, allow: null }))]);
      if (batch.confirmed || stop.aborted) return true;
      if (status === 202) {
        const { permits, changes } = this.roleChanges(allow);
        if (permits === null && this.status.role === "unknown") changes.role = "editor";
        if (this.status.connection === "connected" && this.status.message) changes.message = "";
        if (Object.keys(changes).length) this.setStatus(changes);
        return true;
      }
      if (status === 403) {
        this.dropPending();
        this.setStatus({ role: "viewer", message: "" });
        return false;
      }
      if (status === 410) {
        // The log reader shows the closed entry. Input that is not in the log is lost.
        this.dropPending();
        this.lostInput = true;
        this.setStatus({ role: "viewer", message: "the channel is closed; input that was not confirmed is lost" });
        return false;
      }
      if (status === 404) {
        this.dropPending();
        this.setStatus({ role: "viewer", message: "the channel no longer accepts input" });
        return false;
      }
      if (status >= 400 && status < 500 && status !== 429) {
        this.setStatus({ message: `the server rejected an input batch (HTTP ${status})` });
        return false;
      }
      this.setStatus({ message: status ? `sending again (HTTP ${status})` : "sending again" });
      await sleep(Math.min(this.retryMS * 2 ** Math.min(attempt, 5), 5000), AbortSignal.any([batch.logged.signal, stop]));
    }
    return true;
  }
}
