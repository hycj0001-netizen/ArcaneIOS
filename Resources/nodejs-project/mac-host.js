// App-owned playback lifecycle adapter; engine packages remain unchanged.
'use strict';
;(() => {
  const symbol = Symbol.for('catpaw.playbackLifetime');
  if (globalThis[symbol]) return;
  const { AsyncLocalStorage } = require('async_hooks');
  const scope = new AsyncLocalStorage();
  const sessions = new Map();
  const agents = new Set();
  const knownAgents = new WeakSet();
  const get = Map.prototype.get, set = Map.prototype.set, remove = Map.prototype.delete;
  const header = 'x-catpaw-playback-id';
  const validID = id => typeof id === 'string' && /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(id);
  const local = host => ['127.0.0.1', 'localhost', '::1', '[::1]', '::ffff:127.0.0.1'].includes(String(host).toLowerCase());
  let drainIdle = false;

  function session(id) {
    let value = get.call(sessions, id);
    if (value) return value;
    // Retired scope objects are also carried by AsyncLocalStorage: late work
    // still sees closed=true after its tombstone is removed from this index.
    for (const [key, retired] of sessions) {
      if (retired.closed && (Date.now() - retired.touched > 120000 || sessions.size >= 128)) remove.call(sessions, key);
    }
    value = { id, closed: false, touched: Date.now(), entries: [] };
    set.call(sessions, id, value);
    drainIdle = false;
    return value;
  }
  function commentEntry(value) {
    // The measured engine cache stores exactly {comments: Array, timestamp}.
    // Do not enumerate or clear unrelated Maps, response caches, or episodes.
    if (value === null || typeof value !== 'object') return false;
    try {
      const comments = Object.getOwnPropertyDescriptor(value, 'comments');
      const timestamp = Object.getOwnPropertyDescriptor(value, 'timestamp');
      return !!comments && !!timestamp && Array.isArray(comments.value) && Number.isFinite(timestamp.value);
    } catch (_) { return false; }
  }
  function remember(owner, cache, key, value) {
    if (typeof key !== 'string' && typeof key !== 'number') return;
    const previous = owner.entries.find(entry => entry.cache.deref() === cache && entry.key === key);
    if (previous) previous.value = new WeakRef(value);
    else owner.entries.push({ cache: new WeakRef(cache), key, value: new WeakRef(value) });
  }
  Map.prototype.get = function(key) {
    const value = get.call(this, key), owner = scope.getStore();
    if (owner && !owner.closed && commentEntry(value)) remember(owner, this, key, value);
    return value;
  };
  Map.prototype.set = function(key, value) {
    const owner = scope.getStore();
    if (owner && commentEntry(value)) {
      // A cancelled HTTP operation must not repopulate the retired episode.
      if (owner.closed) return this;
      remember(owner, this, key, value);
    }
    return set.call(this, key, value);
  };

  function releaseIdle(agent) {
    let count = 0;
    for (const sockets of Object.values(agent.freeSockets || {})) {
      for (const socket of [...sockets]) {
        // Never destroy sockets still assigned to an active request.
        if (!socket.destroyed && !Object.values(agent.sockets || {}).some(active => active.includes(socket))) {
          socket.destroy(); count++;
        }
      }
    }
    return count;
  }
  function observeAgent(agent) {
    if (!agent || agent.protocol !== 'https:' || typeof agent.on !== 'function' || knownAgents.has(agent)) return;
    knownAgents.add(agent);
    const weak = new WeakRef(agent);
    agents.add(weak);
    // Node's existing free listener runs first and places the socket in its
    // free pool. Drain requests that finish after playback has already closed.
    agent.on('free', () => {
      const current = weak.deref();
      if (drainIdle && current) releaseIdle(current);
    });
  }
  function release(id) {
    const owner = session(id);
    owner.closed = true; owner.touched = Date.now();
    let comments = 0, sockets = 0;
    for (const entry of owner.entries) {
      const cache = entry.cache.deref(), value = entry.value.deref();
      if (!cache || !value || get.call(cache, entry.key) !== value) continue;
      const shared = [...sessions.values()].some(other => other !== owner && !other.closed &&
        other.entries.some(item => item.cache.deref() === cache && item.key === entry.key && item.value.deref() === value));
      if (!shared && remove.call(cache, entry.key)) comments++;
    }
    owner.entries = [];
    drainIdle = ![...sessions.values()].some(value => !value.closed);
    if (drainIdle) for (const weak of agents) {
      const agent = weak.deref();
      if (agent) sockets += releaseIdle(agent); else agents.delete(weak);
    }
    return { commentEntriesReleased: comments, idleTLSSocketsReleased: sockets };
  }
  globalThis[symbol] = { release };

  const server = require('http').Server.prototype, emit = server.emit;
  server.emit = function(event, ...args) {
    if (event !== 'request') return emit.call(this, event, ...args);
    const [req, res] = args;
    let url;
    try { url = new URL(req.url, 'http://localhost'); } catch (_) { return emit.call(this, event, ...args); }
    const id = req.headers[header];
    const trusted = local(req.socket.remoteAddress) && validID(id);
    if (url.pathname === '/__catpaw/playback/open' || url.pathname === '/__catpaw/playback/release') {
      if (!trusted || req.method !== 'POST' || req.headers.origin) { res.writeHead(403); res.end(); return true; }
      const result = url.pathname.endsWith('/release') ? release(id) : (session(id), {});
      res.writeHead(200, { 'Content-Type': 'application/json', 'Cache-Control': 'no-store' });
      res.end(JSON.stringify(result)); return true;
    }
    if (!trusted) return emit.call(this, event, ...args);
    delete req.headers[header];
    req.rawHeaders = req.rawHeaders.flatMap((name, index, all) => index % 2 === 0 && name.toLowerCase() !== header ? [name, all[index + 1]] : []);
    return scope.run(session(id), () => emit.call(this, event, ...args));
  };
  for (const name of ['http', 'https']) {
    const client = require(name), request = client.request;
    client.request = function(...args) {
      const result = request.apply(this, args);
      observeAgent(result.agent);
      const owner = scope.getStore();
      // Carry the scope across nested local Node HTTP calls, never upstream.
      if (owner) {
        try {
          if (local(new URL('http://' + result.getHeader('host')).hostname)) result.setHeader(header, owner.id);
        } catch (_) {}
      }
      return result;
    };
    client.get = function(...args) { const result = client.request(...args); result.end(); return result; };
  }
})();

// CatPaw host instrumentation. Does not modify the engine or its dependencies.
'use strict';
;(() => {
  const key = Symbol.for('catpaw.proxyNetwork');
  if (globalThis[key]) return;
  const { AsyncLocalStorage } = require('async_hooks');
  const context = new AsyncLocalStorage();
  const meters = new Map();
  const validID = value => /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(value || '');
  const loopback = host => ['localhost', '127.0.0.1', '::1', '[::1]', '::ffff:127.0.0.1'].includes(String(host).toLowerCase());
  const now = () => Number(process.hrtime.bigint()) / 1e9;
  function meter(id) {
    const time = now();
    for (const [name, value] of meters) if (time - value.touched > 120) meters.delete(name);
    if (!meters.has(id)) {
      if (meters.size >= 32) meters.delete(meters.keys().next().value);
      meters.set(id, { bytes: 0, touched: time, observed: false });
    }
    const value = meters.get(id);
    value.touched = time;
    return value;
  }
  function count(value, chunk) {
    if (!value || chunk == null) return;
    const length = typeof chunk === 'string' ? Buffer.byteLength(chunk) : chunk.byteLength;
    if (!Number.isSafeInteger(length) || length < 0) return;
    value.bytes += length;
    value.observed = true;
    value.touched = now();
  }
  globalThis[key] = {
    rewriteManifest(body, req) {
      const id = req.__catpawProxyMeterID;
      if (!validID(id)) return body;
      // Both media lines and URI="..." attributes (variants, audio, keys, maps).
      return Buffer.from(body.toString('utf8').replace(/(?:https?:\/\/[^\s"'<>]*)?\/m3u8-proxy\?[^\s"'<>]*/g, text => {
        try {
          const url = new URL(text, 'http://localhost');
          if (!loopback(url.hostname)) return text;
          const hashIndex = text.indexOf('#');
          const base = hashIndex < 0 ? text : text.slice(0, hashIndex);
          const hash = hashIndex < 0 ? '' : text.slice(hashIndex);
          const queryIndex = base.indexOf('?');
          const query = base.slice(queryIndex + 1).split('&').filter(part => part.split('=')[0] !== 'cp_meter');
          query.push('cp_meter=' + id);
          return base.slice(0, queryIndex + 1) + query.join('&') + hash;
        } catch (_) { return text; }
      }));
    }
  };
  const server = require('http').Server.prototype;
  const originalEmit = server.emit;
  server.emit = function(event, ...args) {
    if (event !== 'request') return originalEmit.call(this, event, ...args);
    const [req, res] = args;
    let local;
    try { local = new URL(req.url, 'http://localhost'); } catch (_) { return originalEmit.call(this, event, ...args); }
    if (local.pathname === '/__catpaw/proxy-network') {
      const id = local.searchParams.get('id');
      if (!loopback(req.socket.remoteAddress) || !validID(id)) {
        res.writeHead(403); res.end(); return true;
      }
      const value = meters.get(id);
      if (value) value.touched = now();
      res.writeHead(value ? 200 : 404, { 'Content-Type': 'application/json', 'Cache-Control': 'no-store' });
      res.end(JSON.stringify(value ? { totalBytes: value.bytes, observed: value.observed } : {}));
      return true;
    }
    const id = local.searchParams.get('cp_meter');
    if (local.pathname !== '/m3u8-proxy' || !validID(id)) return originalEmit.call(this, event, ...args);
    // Instrumentation parameters never reach the proxy's validation/signature logic.
    const queryIndex = req.url.indexOf('?');
    const query = req.url.slice(queryIndex + 1).split('&').filter(part => part.split('=')[0] !== 'cp_meter');
    req.url = req.url.slice(0, queryIndex) + (query.length ? '?' + query.join('&') : '');
    req.__catpawProxyMeterID = id;
    return context.run(meter(id), () => originalEmit.call(this, event, ...args));
  };
  for (const name of ['http', 'https']) {
    const client = require(name);
    const originalRequest = client.request;
    client.request = function(...args) {
      const value = context.getStore();
      const request = originalRequest.apply(this, args);
      if (value && !loopback(request.host)) {
        request.prependListener('response', response => {
          value.observed = true;
          const emit = response.emit;
          // Observe delivery without attaching a data listener or changing backpressure.
          response.emit = function(event, ...parts) {
            if (event === 'data') count(value, parts[0]);
            return emit.call(this, event, ...parts);
          };
        });
      }
      return request;
    };
    client.get = function(...args) { const request = client.request(...args); request.end(); return request; };
  }
  // Built-in fetch and undici expose body chunks without replacing their streams.
  const channels = require('diagnostics_channel');
  const requests = new WeakMap();
  channels.channel('undici:request:create').subscribe(({ request }) => {
    const value = context.getStore();
    try { if (value && !loopback(new URL(request.origin).hostname)) requests.set(request, value); } catch (_) {}
  });
  channels.channel('undici:request:bodyChunkReceived').subscribe(({ request, chunk }) => count(requests.get(request), chunk));
})();

// App-owned AES-128 HLS VOD adapter. No transcoding, filtering or engine patches.
'use strict';
;(() => {
  const marker = Symbol.for('catpaw.hevcVOD');
  if (globalThis[marker]) return;
  const http = require('http'), https = require('https'), crypto = require('crypto');
  const sessions = new Map(), cache = new Map();
  const PREFIX = '/__catpaw/hevc-vod/', SEGMENT_LIMIT = 32 * 1024 * 1024;
  const CACHE_LIMIT = 64 * 1024 * 1024;
  let cacheBytes = 0, activeTransfers = 0;
  const transferWaiters = [];
  const local = host => ['127.0.0.1', 'localhost', '::1', '[::1]', '::ffff:127.0.0.1'].includes(String(host).toLowerCase());
  const json = (res, code, value) => {
    if (!res.destroyed && !res.headersSent) {
      res.writeHead(code, { 'Content-Type': 'application/json', 'Cache-Control': 'no-store' });
      res.end(JSON.stringify(value));
    }
  };
  function address(value, base) {
    const url = new URL(value, base);
    if (!['http:', 'https:'].includes(url.protocol) || url.username || url.password) throw Error('Invalid media URL');
    return url.href;
  }
  function cacheGet(key) {
    const value = cache.get(key);
    if (value) { cache.delete(key); cache.set(key, value); }
    return value;
  }
  function cachePut(owner, index, bytes) {
    if (owner.closed) return;
    const key = owner.token + ':' + index;
    if (cache.has(key)) { cacheBytes -= cache.get(key).length; cache.delete(key); }
    while (cacheBytes + bytes.length > CACHE_LIMIT && cache.size) {
      const oldest = cache.keys().next().value;
      cacheBytes -= cache.get(oldest).length; cache.delete(oldest);
    }
    cache.set(key, bytes); cacheBytes += bytes.length;
  }
  function dispose(owner) {
    if (owner.closed) return;
    owner.closed = true; owner.abort.abort(); sessions.delete(owner.token);
    for (const [key, bytes] of cache) if (key.startsWith(owner.token + ':')) { cache.delete(key); cacheBytes -= bytes.length; }
    owner.keys.clear(); owner.failures.clear();
    for (const ticket of owner.recoveryTickets.values()) ticket.abort?.abort();
    owner.recoveryTickets.clear();
    // Wake queued work; each waiter checks closed before opening a request.
    for (const task of owner.pending.values()) task.abort.abort();
    pumpTransfers();
  }
  function pumpTransfers() {
    transferWaiters.sort((a, b) => (a.task?.priority || 0) - (b.task?.priority || 0));
    for (let i = transferWaiters.length - 1; i >= 0; i--) {
      const job = transferWaiters[i];
      if (job.owner.closed || job.task?.abort.signal.aborted) {
        transferWaiters.splice(i, 1); job.cleanup(); job.reject(failure('segment', '', 'CANCELLED'));
      }
    }
    while (activeTransfers < 2 && transferWaiters.length) {
      const job = transferWaiters.shift(); job.cleanup(); activeTransfers++;
      Promise.resolve().then(job.work).then(job.resolve, job.reject).finally(() => { activeTransfers--; pumpTransfers(); });
    }
  }
  function slot(owner, work, task) {
    return new Promise((resolve, reject) => {
      const signal = task?.abort.signal || owner.abort.signal;
      const wake = () => pumpTransfers();
      signal.addEventListener('abort', wake, { once: true });
      transferWaiters.push({ owner, work, task, resolve, reject,
        cleanup: () => signal.removeEventListener('abort', wake) });
      pumpTransfers();
    });
  }
  function transient(error) {
    const d = error?.diagnostic || error;
    return [502, 503, 504].includes(d?.httpStatus) || ['IDLE_TIMEOUT', 'NETWORK_FAILED', 'RESPONSE_FAILED'].includes(d?.code);
  }
  // Diagnostics contain a hostname and fixed reason codes, never URLs, headers or tokens.
  function failure(stage, url, code, extra = {}) {
    let host = '';
    try { host = new URL(url).hostname; } catch (_) {}
    const error = Error(code);
    error.diagnostic = { stage, host, code, ...extra };
    return error;
  }
  function report(error) {
    const diagnostic = error.diagnostic || { stage: 'adapter', host: '', code: 'INVALID_REQUEST' };
    return { error: 'HEVC VOD adapter: ' + diagnostic.stage + ' ' + diagnostic.code,
      diagnostic };
  }
  function waitRetry(owner, milliseconds) {
    return new Promise((resolve, reject) => {
      const cancel = () => { clearTimeout(timer); owner.abort.signal.removeEventListener('abort', cancel); reject(failure('adapter', '', 'CANCELLED')); };
      const timer = setTimeout(() => { owner.abort.signal.removeEventListener('abort', cancel); resolve(); }, milliseconds);
      owner.abort.signal.addEventListener('abort', cancel, { once: true });
      if (owner.closed || owner.abort.signal.aborted) cancel();
    });
  }
  async function fetchBytes(owner, url, limit, resourceStage, hooks) {
    for (let attempt = 1; attempt <= 3; attempt++) {
      try { hooks?.reset(); return await fetchOnce(owner, url, limit, resourceStage, attempt, 0, true, hooks); }
      catch (error) {
        if (owner.closed || owner.abort.signal.aborted) throw failure(resourceStage, url, 'CANCELLED', { attempt });
        const diagnostic = error.diagnostic;
        const retry = attempt < 3 && transient(diagnostic) && (!hooks || hooks.canRetry());
        console.warn('[CatPaw HEVC VOD] ' + JSON.stringify({ ...report(error).diagnostic, retry }));
        if (!retry) throw error;
        await waitRetry(owner, attempt * 250);
      }
    }
  }
  function fetchOnce(owner, url, limit, resourceStage, attempt, redirects = 0, credentials = true, hooks) {
    return new Promise((resolve, reject) => {
      const stage = redirects ? 'redirect' : resourceStage;
      const fail = (code, extra = {}) => failure(stage, url, code, { resourceStage, attempt, redirects, ...extra });
      if (owner.closed) { reject(fail('CANCELLED')); return; }
      if (redirects > 5) { reject(fail('REDIRECT_LIMIT')); return; }
      const headers = { ...owner.headers, 'accept-encoding': 'identity' };
      if (!credentials || new URL(url).origin !== new URL(owner.root).origin) {
        delete headers.authorization; delete headers.cookie;
      }
      const req = (url.startsWith('https:') ? https : http).get(url, { headers, signal: owner.abort.signal }, incoming => {
        if ([301, 302, 303, 307, 308].includes(incoming.statusCode)) {
          incoming.resume();
          let next;
          try {
            if (!incoming.headers.location) throw Error();
            next = address(incoming.headers.location, url);
          } catch (_) { reject(failure('redirect', url, 'INVALID_REDIRECT', { resourceStage, attempt, redirects, httpStatus: incoming.statusCode })); return; }
          fetchOnce(owner, next, limit, resourceStage, attempt, redirects + 1,
            credentials && new URL(url).origin === new URL(next).origin, hooks).then(resolve, reject);
          return;
        }
        if (incoming.statusCode !== 200) { incoming.resume(); reject(fail('HTTP_STATUS', { httpStatus: incoming.statusCode })); return; }
        if (incoming.headers['content-encoding'] && incoming.headers['content-encoding'] !== 'identity') {
          incoming.destroy(); reject(fail('CONTENT_ENCODING')); return;
        }
        const chunks = []; let size = 0;
        incoming.on('data', chunk => {
          size += chunk.length; owner.bytes += chunk.length;
          if (size > limit) incoming.destroy(fail('SIZE_LIMIT'));
          else {
            try { if (hooks) hooks.chunk(chunk); else chunks.push(chunk); }
            catch (error) { incoming.destroy(error); }
          }
        });
        incoming.on('error', error => reject(error.diagnostic ? error : fail('RESPONSE_FAILED')));
        incoming.on('end', () => {
          try { resolve({ bytes: hooks ? hooks.finish() : Buffer.concat(chunks, size), url }); } catch (error) { reject(error); }
        });
      });
      req.setTimeout(15000, () => req.destroy(fail('IDLE_TIMEOUT')));
      req.on('error', error => reject(error.diagnostic ? error : fail(owner.abort.signal.aborted ? 'CANCELLED' : 'NETWORK_FAILED')));
    });
  }
  function attributes(text) {
    const result = {};
    const re = /(?:^|,)([A-Z0-9-]+)=("[^"]*"|[^,]*)/g;
    for (const match of text.matchAll(re)) result[match[1]] = match[2].replace(/^"|"$/g, '');
    return result;
  }
  function parse(text, base) {
    if (!text.trimStart().startsWith('#EXTM3U') || !text.includes('#EXT-X-ENDLIST') ||
        /#EXT-X-(?:MAP|BYTERANGE|PART|SKIP|GAP|DISCONTINUITY|DEFINE|SESSION-KEY)(?::|\s|$)/m.test(text)) return null;
    const lines = text.replace(/\r\n?/g, '\n').split('\n'), segments = [];
    let sequence = 0n, crypt = null, duration = null;
    for (let lineIndex = 0; lineIndex < lines.length; lineIndex++) {
      const line = lines[lineIndex].trim();
      if (line.startsWith('#EXT-X-MEDIA-SEQUENCE:')) {
        const number = line.slice(22).trim();
        if (!/^\d+$/.test(number)) return null;
        sequence = BigInt(number); if (sequence > 18446744073709551615n) return null;
      } else if (line.startsWith('#EXT-X-KEY:')) {
        const a = attributes(line.slice(11));
        if (a.METHOD === 'NONE') crypt = null;
        else {
          if (a.METHOD !== 'AES-128' || !a.URI || (a.KEYFORMAT && a.KEYFORMAT !== 'identity')) return null;
          let iv = null;
          if (a.IV) {
            if (!/^0x[0-9a-f]{1,32}$/i.test(a.IV)) return null;
            iv = Buffer.from(a.IV.slice(2).padStart(32, '0'), 'hex');
          }
          crypt = { key: address(a.URI, base), iv };
        }
      } else if (line.startsWith('#EXTINF:')) {
        if (duration !== null) return null;
        duration = Number(line.slice(8).split(',')[0]);
        if (!Number.isFinite(duration) || duration <= 0) return null;
      } else if (line && !line.startsWith('#')) {
        if (duration === null || segments.length >= 20000) return null;
        const segmentSequence = sequence + BigInt(segments.length);
        if (segmentSequence > 18446744073709551615n) return null;
        segments.push({ url: address(line, base), crypt, sequence: segmentSequence, lineIndex, duration });
        duration = null;
      }
    }
    if (!segments.length || duration !== null || !segments[0].crypt) return null;
    return { lines, segments };
  }
  // Reassemble PMT sections, including those split across multiple TS packets.
  function hevcTS(bytes) {
    const sections = new Map();
    for (let offset = 0; offset + 188 <= Math.min(bytes.length, 256 * 1024); offset += 188) {
      const p = bytes.subarray(offset, offset + 188);
      if (p[0] !== 0x47) return false;
      if (p[1] & 0x80 || p[3] & 0xc0) continue;
      const control = (p[3] >> 4) & 3;
      if (control !== 1 && control !== 3) continue;
      let start = 4 + (control === 3 ? 1 + p[4] : 0);
      if (start >= 188) continue;
      const pid = ((p[1] & 31) << 8) | p[2];
      if (p[1] & 0x40) {
        start += 1 + p[start];
        if (start + 3 > 188 || p[start] !== 2) { sections.delete(pid); continue; }
        sections.set(pid, Buffer.from(p.subarray(start)));
      } else if (sections.has(pid)) sections.set(pid, Buffer.concat([sections.get(pid), p.subarray(start)]));
      const section = sections.get(pid);
      if (!section || section.length < 12) continue;
      const end = 3 + (((section[1] & 15) << 8) | section[2]) - 4;
      if (end > 1020 || end < 12) { sections.delete(pid); continue; }
      if (section.length < end + 4) continue;
      let cursor = 12 + (((section[10] & 15) << 8) | section[11]);
      while (cursor + 5 <= end) {
        const type = section[cursor], length = ((section[cursor + 3] & 15) << 8) | section[cursor + 4];
        const next = cursor + 5 + length;
        if (next > end) break;
        if (type === 0x24) return true;
        if (type === 6) {
          for (let d = cursor + 5; d + 2 <= next;) {
            const stop = d + 2 + section[d + 1];
            if (stop > next) break;
            if (section[d] === 5 && section[d + 1] >= 4 && section.toString('ascii', d + 2, d + 6) === 'HEVC') return true;
            d = stop;
          }
        }
        cursor = next;
      }
      sections.delete(pid);
    }
    return false;
  }
  function abortable(promise, signal) {
    if (!signal) return promise;
    return new Promise((resolve, reject) => {
      const cancel = () => { signal.removeEventListener('abort', cancel); reject(failure('segment', '', 'CANCELLED')); };
      signal.addEventListener('abort', cancel, { once: true });
      if (signal.aborted) { cancel(); return; }
      promise.then(value => { signal.removeEventListener('abort', cancel); resolve(value); },
        error => { signal.removeEventListener('abort', cancel); reject(error); });
    });
  }
  function segmentTask(owner, index, speculative = false) {
    if (owner.pending.has(index)) {
      const task = owner.pending.get(index);
      if (!task.abort.signal.aborted) {
        if (!speculative) task.priority = 0;
        owner.shared++; return task;
      }
      // A retarget can need a segment whose old request is still unwinding.
      // Start a replacement; the retired task must not remove it on completion.
    }
    if (owner.pending.size >= 32) throw failure('segment', '', 'QUEUE_LIMIT');
    const task = { abort: new AbortController(), priority: speculative ? 1 : 0, consumers: 0,
      chunks: [], listeners: new Set(), delivered: false, error: null, done: false };
    const abort = () => task.abort.abort();
    owner.abort.signal.addEventListener('abort', abort, { once: true });
    const network = { root: owner.root, headers: owner.headers, abort: task.abort,
      get closed() { return owner.closed || task.abort.signal.aborted; },
      get bytes() { return owner.bytes; }, set bytes(value) { owner.bytes = value; } };
    owner.pending.set(index, task);
    task.promise = slot(owner, async () => {
      const entry = owner.media.segments[index];
      let key = null;
      if (entry.crypt) {
        let keyTask = owner.keys.get(entry.crypt.key);
        if (!keyTask) {
          // Key download has the session lifetime: one abandoned consumer cannot
          // cancel a key shared by the next segment.
          keyTask = fetchBytes(owner, entry.crypt.key, 16, 'key').then(result => {
            if (result.bytes.length !== 16) throw failure('key', entry.crypt.key, 'KEY_LENGTH');
            return result.bytes;
          });
          owner.keys.set(entry.crypt.key, keyTask);
          keyTask.catch(() => owner.keys.delete(entry.crypt.key));
        }
        key = await abortable(keyTask, task.abort.signal);
      }
      let decipher, tail, plaintextBytes;
      const emit = bytes => {
        if (!bytes.length) return;
        tail = Buffer.concat([tail, bytes]);
        const length = Math.floor(tail.length / 188) * 188;
        if (!length) return;
        const packets = tail.subarray(0, length);
        for (let i = 0; i < packets.length; i += 188) {
          if (packets[i] !== 0x47) throw failure('decrypt', entry.url, 'NOT_MPEG_TS', { segmentIndex: index });
        }
        plaintextBytes += packets.length;
        task.chunks.push(packets); tail = Buffer.from(tail.subarray(length));
        for (const listener of task.listeners) listener();
      };
      const hooks = {
        canRetry: () => !task.delivered,
        reset() {
          task.chunks = []; tail = Buffer.alloc(0); plaintextBytes = 0;
          decipher = key ? crypto.createDecipheriv('aes-128-cbc', key,
            entry.crypt.iv || Buffer.from(entry.sequence.toString(16).padStart(32, '0'), 'hex')) : null;
        },
        chunk(bytes) {
          try { emit(decipher ? decipher.update(bytes) : bytes); }
          catch (error) { throw error.diagnostic ? error : failure('decrypt', entry.url, 'AES_DECRYPT_FAILED', { segmentIndex: index }); }
        },
        finish() {
          try { if (decipher) emit(decipher.final()); }
          catch (error) { throw error.diagnostic ? error : failure('decrypt', entry.url, 'AES_DECRYPT_FAILED', { segmentIndex: index }); }
          if (tail.length || !plaintextBytes) throw failure('decrypt', entry.url, 'NOT_MPEG_TS', { segmentIndex: index });
          return Buffer.concat(task.chunks, plaintextBytes);
        }
      };
      const result = await fetchBytes(network, entry.url, SEGMENT_LIMIT, 'segment', hooks);
      if (task.abort.signal.aborted) throw failure('segment', entry.url, 'CANCELLED');
      cachePut(owner, index, result.bytes); owner.fetched++;
      if (owner.lastError?.diagnostic?.segmentIndex === index) owner.lastError = null;
      return result.bytes;
    }, task).catch(error => {
      task.error = error;
      if (error.diagnostic) error.diagnostic.segmentIndex = index;
      if (!owner.closed && !task.abort.signal.aborted) {
        owner.lastError = report(error);
        // Transient failures are recoverable by a new request; permanent media
        // errors retain their terminal verdict until the source is reopened.
        if (!transient(error)) owner.failures.set(index, error);
      }
      throw error;
    }).finally(() => {
      task.done = true; for (const listener of task.listeners) listener();
      task.listeners.clear();
      if (owner.pending.get(index) === task) owner.pending.delete(index);
      owner.abort.signal.removeEventListener('abort', abort);
    });
    task.promise.catch(() => {}); // A speculative task may have no HTTP waiter.
    return task;
  }
  async function segment(owner, index, signal) {
    const cached = cacheGet(owner.token + ':' + index);
    if (cached) { owner.hits++; return cached; }
    if (owner.failures.has(index)) throw owner.failures.get(index);
    const task = segmentTask(owner, index); task.consumers++;
    try { return await abortable(task.promise, signal); }
    finally {
      task.consumers--;
      if (signal?.aborted && task.consumers === 0 && !task.done) task.abort.abort();
    }
  }
  function focus(owner, index) {
    const seek = owner.focus !== null && Math.abs(index - owner.focus) > 2;
    owner.focus = index;
    if (seek) for (const [other, task] of owner.pending) {
      if (task.consumers === 0 && (other < index - 1 || other > index + 1)) task.abort.abort();
    }
    pumpTransfers();
  }
  function prefetch(owner, index) {
    // A late response from the old playhead must not restart stale prefetch.
    if (owner.focus !== index) return;
    if (index + 1 < owner.media.segments.length && !owner.closed &&
        !cache.has(owner.token + ':' + (index + 1)) && !owner.failures.has(index + 1)) {
      segmentTask(owner, index + 1, true);
    }
  }
  async function streamSegment(req, res, owner, index) {
    if (owner.failures.has(index)) throw owner.failures.get(index);
    const task = segmentTask(owner, index); task.consumers++;
    let released = false, wake = null;
    const notify = () => { const next = wake; wake = null; next?.(); };
    const close = () => {
      task.listeners.delete(notify);
      if (!released) { released = true; task.consumers--; }
      if (!task.done && task.consumers === 0 && task.priority === 0) task.abort.abort();
      notify();
    };
    const drain = () => new Promise(resolve => {
      const done = () => { res.off('drain', done); res.off('close', done); resolve(); };
      res.once('drain', done); res.once('close', done);
      if (res.destroyed || !res.writableNeedDrain) done();
    });
    res.once('close', close); task.listeners.add(notify);
    try {
      let cursor = 0;
      while (!res.destroyed) {
        if (task.error) throw task.error;
        while (cursor < task.chunks.length && !res.destroyed) {
          const bytes = task.chunks[cursor++];
          // Each consumer has an independent cursor into the shared bounded
          // segment, rather than an unbounded per-socket replay queue.
          for (let offset = 0; offset < bytes.length && !res.destroyed; offset += 32 * 1024) {
            if (task.error) throw task.error;
            if (!res.headersSent) res.writeHead(200, { 'Content-Type': 'video/mp2t', 'Cache-Control': 'no-store' });
            task.delivered = true;
            if (!res.write(bytes.subarray(offset, offset + 32 * 1024))) await drain();
          }
        }
        if (task.done) { if (task.error) throw task.error; break; }
        await new Promise(resolve => {
          wake = resolve;
          if (res.destroyed || task.done || cursor < task.chunks.length) notify();
        });
      }
      if (!res.destroyed) res.end();
    } catch (error) {
      if (res.headersSent) res.destroy();
      throw error;
    } finally {
      res.off('close', close); close();
    }
  }
  async function configure(input, req, res) {
    const root = address(input.url);
    const owner = { token: crypto.randomBytes(24).toString('hex'), root, headers: {},
      abort: new AbortController(), media: null, keys: new Map(), pending: new Map(), failures: new Map(),
      closed: false, touched: Date.now(), bytes: 0, hits: 0, shared: 0, fetched: 0, focus: null, recoveries: 0, recoveryTickets: new Map() };
    for (const [name, value] of Object.entries(input.headers || {})) {
      if (typeof value !== 'string' || /[\r\n]/.test(name + value)) throw Error('Invalid source header');
      if (!['host', 'connection', 'content-length', 'transfer-encoding', 'range', 'accept-encoding'].includes(name.toLowerCase())) owner.headers[name.toLowerCase()] = value;
    }
    // A cancelled configure must not leave an unowned session/cache behind.
    const closed = () => { if (!res.writableEnded) dispose(owner); };
    res.on('close', closed);
    let accepted = false;
    try {
      const fetched = await fetchBytes(owner, root, 2 * 1024 * 1024, 'playlist');
      const text = fetched.bytes.toString('utf8');
      if (!text.trimStart().startsWith('#EXTM3U')) throw failure('playlist', fetched.url, 'INVALID_PLAYLIST');
      owner.media = parse(text, fetched.url);
      if (!owner.media || !hevcTS(await segment(owner, 0))) { json(res, 200, { supported: false }); return; }
      if (owner.closed || res.destroyed) return;
      while (sessions.size >= 4) dispose(sessions.values().next().value);
      sessions.set(owner.token, owner); accepted = true;
      json(res, 200, { supported: true, token: owner.token,
        url: `http://127.0.0.1:${req.socket.localPort}${PREFIX}media/${owner.token}/root.m3u8`,
        duration: owner.media.segments.reduce((sum, item) => sum + item.duration, 0) });
    } finally { res.off('close', closed); if (!accepted) dispose(owner); }
  }
  function rangeOf(header, length) {
    if (!header) return [0, length - 1];
    const match = /^bytes=(\d*)-(\d*)$/.exec(header);
    if (!match || (!match[1] && !match[2])) return null;
    let start, end;
    if (!match[1]) { start = Math.max(0, length - Number(match[2])); end = length - 1; }
    else { start = Number(match[1]); end = match[2] ? Math.min(length - 1, Number(match[2])) : length - 1; }
    return Number.isSafeInteger(start) && Number.isSafeInteger(end) && start >= 0 && start < length && end >= start ? [start, end] : null;
  }
  const proto = http.Server.prototype, emit = proto.emit;
  proto.emit = function(event, ...args) {
    if (event !== 'request') return emit.call(this, event, ...args);
    const [req, res] = args;
    let path;
    try { path = new URL(req.url, 'http://localhost').pathname; } catch (_) { return emit.call(this, event, ...args); }
    if (!path.startsWith(PREFIX)) return emit.call(this, event, ...args);
    if (!local(req.socket.remoteAddress) || req.headers.origin || req.headers['sec-fetch-site'] === 'cross-site') {
      json(res, 403, { error: 'Local media clients only' }); return true;
    }
    for (const owner of sessions.values()) if (Date.now() - owner.touched > 2 * 60 * 60 * 1000) dispose(owner);
    (async () => {
      if (path === PREFIX + 'configure' && req.method === 'POST') {
        let length = 0; const chunks = [];
        for await (const chunk of req) { length += chunk.length; if (length > 262144) throw Error('Configuration too large'); chunks.push(chunk); }
        await configure(JSON.parse(Buffer.concat(chunks).toString('utf8')), req, res); return;
      }
      const parts = path.slice(PREFIX.length).split('/'), owner = sessions.get(parts[1]);
      if (!owner) { json(res, 404, {}); return; }
      owner.touched = Date.now();
      if (parts[0] === 'session' && parts[2] === 'recover' && req.method === 'POST') {
        let input = ''; for await (const chunk of req) { input += chunk; if (input.length > 1024) throw failure('adapter', '', 'INVALID_REQUEST'); }
        const request = JSON.parse(input), position = request.position;
        const attemptID = request.attemptID || crypto.randomUUID();
        if (typeof attemptID !== 'string' || !/^[a-f0-9-]{36}$/i.test(attemptID)) throw failure('adapter', '', 'INVALID_REQUEST');
        const total = owner.media.segments.reduce((sum, entry) => sum + entry.duration, 0);
        let ticket = owner.recoveryTickets.get(attemptID);
        if (!Number.isFinite(position) || position < 0 || position >= total || (!ticket && owner.recoveryTickets.size >= 2) ||
            (owner.lastError && !transient(owner.lastError.diagnostic))) {
          json(res, 409, { error: 'Recovery unavailable' }); return;
        }
        if (!ticket) {
          ticket = { committed: false, requests: 0, abort: null };
          owner.recoveryTickets.set(attemptID, ticket);
        }
        ticket.abort?.abort();
        const abort = new AbortController(); ticket.abort = abort; ticket.requests++;
        owner.recoveries = owner.recoveryTickets.size;
        const closed = () => { if (!res.writableEnded) abort.abort(); };
        res.once('close', closed);
        try {
          let elapsed = 0, target = 0;
          while (target + 1 < owner.media.segments.length && elapsed + owner.media.segments[target].duration <= position) {
            elapsed += owner.media.segments[target++].duration;
          }
          focus(owner, target); owner.lastError = null;
          for (let i = Math.max(0, target - 1); i <= Math.min(target + 1, owner.media.segments.length - 1); i++) {
            if (res.destroyed || abort.signal.aborted) return;
            await segment(owner, i, abort.signal);
          }
          if (res.destroyed || abort.signal.aborted) return;
          ticket.committed = true;
          json(res, 200, { ready: true, position, attemptID });
        } finally {
          res.off('close', closed); ticket.requests--;
          // Retargeting an in-flight attempt shares its reservation. Cancellation
          // cannot refund a completed attempt or delete a newer request's ticket.
          if (!ticket.committed && ticket.requests === 0) owner.recoveryTickets.delete(attemptID);
          owner.recoveries = owner.recoveryTickets.size;
        }
        return;
      }
      if (parts[0] === 'session') {
        if (req.method === 'DELETE') { dispose(owner); json(res, 200, {}); }
        else if (req.method === 'GET') json(res, 200, { totalBytes: owner.bytes, observed: owner.bytes > 0, cacheHits: owner.hits, sharedRequests: owner.shared, fetchedSegments: owner.fetched, cacheBytes, recoveries: owner.recoveries, failure: owner.lastError || null });
        else json(res, 405, {});
        return;
      }
      if (parts[0] !== 'media' || !['GET', 'HEAD'].includes(req.method)) { json(res, 405, {}); return; }
      if (parts[2] === 'root.m3u8') {
        const urls = new Map(owner.media.segments.map((entry, index) => [entry.lineIndex, `${index}.ts`]));
        // Use original line indexes when replacing; stripping KEY tags must not shift them.
        const rewritten = Buffer.from(owner.media.lines.map((line, index) => urls.get(index) ?? line)
          .filter(line => !line.trim().startsWith('#EXT-X-KEY:')).join('\n'));
        res.writeHead(200, { 'Content-Type': 'application/vnd.apple.mpegurl', 'Content-Length': rewritten.length, 'Cache-Control': 'no-store' });
        res.end(req.method === 'HEAD' ? undefined : rewritten); return;
      }
      const match = /^(\d+)\.ts$/.exec(parts[2] || '');
      const index = match ? Number(match[1]) : -1;
      if (index < 0 || index >= owner.media.segments.length) { json(res, 404, {}); return; }
      focus(owner, index);
      const cached = cacheGet(owner.token + ':' + index);
      if (!cached && req.method === 'GET' && !req.headers.range) {
        await streamSegment(req, res, owner, index);
        prefetch(owner, index);
        return;
      }
      const abort = new AbortController();
      const closed = () => { if (!res.writableEnded) abort.abort(); };
      res.once('close', closed);
      let bytes;
      try { bytes = cached || await segment(owner, index, abort.signal); }
      finally { res.off('close', closed); }
      if (cached) owner.hits++;
      if (res.destroyed) return;
      const range = rangeOf(req.headers.range, bytes.length);
      if (!range) { res.writeHead(416, { 'Content-Range': 'bytes */' + bytes.length }); res.end(); return; }
      const [start, end] = range;
      res.writeHead(req.headers.range ? 206 : 200, { 'Content-Type': 'video/mp2t', 'Content-Length': end - start + 1,
        'Accept-Ranges': 'bytes', 'Cache-Control': 'no-store',
        ...(req.headers.range ? { 'Content-Range': `bytes ${start}-${end}/${bytes.length}` } : {}) });
      res.end(req.method === 'HEAD' ? undefined : bytes.subarray(start, end + 1));
      if (req.method === 'GET' && !req.headers.range) prefetch(owner, index);
    })().catch(error => {
      const value = report(error);
      console.warn('[CatPaw HEVC VOD] ' + JSON.stringify(value.diagnostic));
      if (res.headersSent) res.destroy(); else json(res, 502, value);
    });
    return true;
  };
  globalThis[marker] = { parse, hevcTS, rangeOf };
})();

/* HLS filtering adapter, based on WebHTV HlsManifestCleaner/HlsAdblockPipeline
 * (GPL-3.0; see hls-adblock-NOTICE.txt) and the Apache-2.0 HlsAdsParser
 * from its bundled Media3 sources. No player kernel source is modified.
 */
'use strict';
;(() => {
  const symbol = Symbol.for('catpaw.hlsAdblock');
  if (globalThis[symbol]) return;
  const http = require('http'), https = require('https'), crypto = require('crypto');
  const sessions = new Map();
  const MAX = 2 * 1024 * 1024;
  function canonical(value, base) {
    let url = new URL(value, base);
    for (let depth = 0; depth < 3 && local(url.hostname) && url.pathname === '/m3u8-proxy'; depth++) {
      const nested = url.searchParams.get('url'); if (!nested) break; url = new URL(nested, url);
    }
    return url;
  }
  const local = value => ['127.0.0.1', 'localhost', '::1', '[::1]', '::ffff:127.0.0.1'].includes(String(value).toLowerCase());
  const patterns = values => (values || []).map(value => {
    if (typeof value !== 'string' || !value.trim() || value.length > 512 || /\.\*[.*]|\.\+\.\+|\([^)]*[+*][^)]*\)[+*]/.test(value)) throw Error('无效或复杂度过高的 HLS 正则');
    const flags = value.match(/^\(\?([ims]+)\)/);
    return new RegExp(flags ? value.slice(flags[0].length) : value, flags ? flags[1] : '');
  });
  const strings = value => Array.isArray(value) && value.length <= 32 && value.every(v => typeof v === 'string' && v.trim()) ? value : [];
  function compile(input = {}) {
    const rules = [];
    for (const row of input.hlsRules || []) {
      if (row.enabled === false || (row.enabled === undefined && row.enabledByDefault === false)) continue;
      if (!row.id || (!strings(row.playlistHostSuffixes).length && !strings(row.playlistHostRegex).length)) throw Error('HLS 规则缺少 id 或播放域名范围');
      const rule = {
        id: String(row.id), suffixes: strings(row.playlistHostSuffixes).map(v => v.toLowerCase()), scope: patterns(strings(row.playlistHostRegex)),
        hosts: strings(row.hostSuffixes).map(v => v.toLowerCase()), urls: patterns(strings(row.segmentUrlRegex)),
        min: row.minDuration, max: row.maxDuration, discontinuity: row.requireDiscontinuity === true,
        cross: row.requireCrossDomain === true, signals: row.minimumSignals
      };
      const duration = rule.min !== undefined || rule.max !== undefined;
      if (duration && (!Number.isFinite(rule.min) || !Number.isFinite(rule.max) || rule.min < 0 || rule.max < rule.min)) throw Error('HLS 时长范围无效');
      const available = +!!rule.hosts.length + +!!rule.urls.length + +duration + +rule.discontinuity + +rule.cross;
      if (!Number.isInteger(rule.signals) || rule.signals < 1 || rule.signals > available) throw Error('HLS minimumSignals 无效');
      rules.push(rule);
    }
    // Same legacy conversion as HlsRuleConfig: hosts scope + exclude URL expressions.
    for (const [index, row] of (input.rules || []).entries()) {
      if (!strings(row.exclude).length || !strings(row.hosts).length) continue;
      try { rules.push({ id: 'legacy:' + (row.name || index), suffixes: [], scope: patterns(strings(row.hosts)), hosts: [], urls: patterns(strings(row.exclude)), signals: 1 }); } catch (_) {}
    }
    return rules.slice(0, 256);
  }
  function parse(text) {
    const nodes = [], pending = [];
    let discontinuity = false, key = '', map = '', segmentIndex = 0;
    const flush = () => { for (const line of pending.splice(0)) nodes.push({ line }); };
    for (const line of text.replace(/\r\n?/g, '\n').split('\n')) {
      const trim = line.trim();
      if (!trim && !pending.length) continue;
      if (trim === '#EXT-X-DISCONTINUITY') discontinuity = true;
      if (trim.startsWith('#EXT-X-KEY:')) key = trim;
      if (trim.startsWith('#EXT-X-MAP:')) map = trim;
      if (trim.startsWith('#EXTINF:')) { flush(); pending.push(line); continue; }
      if (trim && !trim.startsWith('#')) {
        const inf = pending.find(v => v.trim().startsWith('#EXTINF:'));
        if (inf) {
          const duration = Number(inf.trim().slice(8).split(',')[0]);
          if (!Number.isFinite(duration) || duration < 0) throw Error('Invalid EXTINF');
          nodes.push({ lines: pending.splice(0), uri: line, duration, discontinuity, key, map, index: segmentIndex++ }); discontinuity = false;
        } else { flush(); nodes.push({ line }); }
      } else pending.push(line);
    }
    flush(); return nodes;
  }
  const hostMatches = (host, values) => values.some(value => host === value || host.endsWith('.' + value));
  function match(base, segment, rules) {
    const url = canonical(segment.uri.trim(), base), baseHost = canonical(base).hostname.toLowerCase(), host = url.hostname.toLowerCase();
    for (const rule of rules) {
      if (!hostMatches(baseHost, rule.suffixes) && !rule.scope.some(re => re.test(baseHost))) continue;
      const signals = +hostMatches(host, rule.hosts) + +rule.urls.some(re => re.test(url.href))
        + +(rule.min !== undefined && segment.duration >= rule.min && segment.duration <= rule.max)
        + +!!(rule.discontinuity && segment.discontinuity) + +!!(rule.cross && host !== baseHost);
      if (signals >= rule.signals) return rule.id;
    }
    return null;
  }
  const groups = (segments, key) => {
    const result = new Map();
    segments.forEach((value, index) => { const name = key(value); if (!result.has(name)) result.set(name, []); result.get(name).push(index); }); return result;
  };
  const minority = grouped => {
    const sizes = [...grouped.values()].map(v => v.length), total = sizes.reduce((a, b) => a + b, 0), max = Math.max(...sizes);
    return max * 2 > total ? new Set([...grouped.values()].filter(v => v.length < max).flat()) : new Set();
  };
  function legacy(segments) {
    if (segments.length < 2) return new Set();
    const urls = segments.map(v => v.uri.trim());
    const structural = groups(urls, value => {
      const scheme = value.indexOf('://');
      if (scheme >= 0) { const slash = value.indexOf('/', scheme + 3); return slash < 0 ? value : value.slice(0, slash); }
      const slash = value.lastIndexOf('/'); return slash < 0 ? 'NO_PATH' : value.slice(0, slash);
    });
    let found = new Set();
    if (structural.size > 1 && structural.size <= 10) found = minority(structural);
    else {
      let best = -1, score = 0;
      // Bound prefix work on malicious long URIs; ordinary filenames follow the reference thresholds.
      const max = Math.min(2048, Math.min(...urls.map(v => v.length)) - 4);
      for (let length = 5; length < max; length++) {
        const grouped = groups(urls, v => v.slice(0, length));
        if (grouped.size <= 1 || grouped.size > 10) continue;
        const ratio = Math.max(...[...grouped.values()].map(v => v.length)) / urls.length;
        if (ratio >= 0.85 && ratio > score) { score = ratio; best = length; }
      }
      if (best > 0) found = minority(groups(urls, v => v.slice(0, best)));
    }
    if (found.size) return found;
    const blocks = []; let block = [];
    segments.forEach((segment, index) => { if (segment.discontinuity && block.length) { blocks.push(block); block = []; } block.push(index); });
    if (block.length) blocks.push(block);
    // The final block is deliberately excluded, exactly as in HlsAdsParser.
    const analysis = blocks.slice(0, -1);
    if (!analysis.length) return new Set();
    const frequencies = new Map();
    for (const part of analysis) frequencies.set(part.length, (frequencies.get(part.length) || 0) + 1);
    const mode = [...frequencies].sort((a, b) => b[1] - a[1] || b[0] - a[0])[0][0];
    let selected = analysis.filter(v => v.length < mode * 0.75);
    if (!selected.length && mode * 2 < Math.max(...analysis.map(v => v.length))) selected = analysis.filter(v => v.length <= mode);
    const minutes = segments.reduce((sum, v) => sum + v.duration, 0) / 60;
    const threshold = minutes <= 30 ? 3 : minutes <= 60 ? 4 : minutes <= 90 ? 5 : 6;
    return selected.length && selected.length <= threshold ? new Set(selected.flat()) : new Set();
  }
  function clean(base, text, config) {
    const unchanged = { text, removed: [], fallback: false };
    if (!config.enabled || !text.trimStart().startsWith('#EXTM3U')) return unchanged;
    // Same fail-open limits; key rotation / encrypted implicit IVs are also protected.
    if (text.length > MAX || text.split('\n').length > 20000 || /#EXT-X-(BYTERANGE|SKIP|PART|PRELOAD-HINT)(:|\n)/.test(text)) return { ...unchanged, fallback: true };
    try {
      const nodes = parse(text), segments = nodes.filter(v => v.uri !== undefined);
      if (!segments.length || /#EXT-X-STREAM-INF:/.test(text)) return unchanged;
      let chosen = new Map();
      for (const segment of segments) { const rule = match(base, segment, config.compiled); if (rule) chosen.set(segment.index, rule); }
      if (chosen.size) {
        const duration = segments.filter(v => chosen.has(v.index)).reduce((sum, v) => sum + v.duration, 0);
        if (chosen.size === segments.length || chosen.size / segments.length > 0.35 || duration > 90) return { ...unchanged, fallback: true };
      } else if (config.legacy && text.includes('#EXT-X-ENDLIST')) {
        chosen = new Map([...legacy(segments.map(segment => ({ ...segment, uri: local(new URL(segment.uri.trim(), base).hostname) && new URL(segment.uri.trim(), base).pathname === '/m3u8-proxy' ? canonical(segment.uri.trim(), base).href : segment.uri })))].map(index => [index, 'hls.legacy-fallback']));
      }
      if (!chosen.size || chosen.size >= segments.length) return unchanged;
      // Removing an AES-128 segment changes the implicit IV of following segments.
      // Until IV rewriting is supported, preserve the original encrypted manifest.
      if (segments.some(v => /METHOD=(?!NONE(?:,|$))/.test(v.key) && !/(?:^|,)IV=/.test(v.key))) return { ...unchanged, fallback: true };
      let sequence = 0, discontinuities = 0;
      if (!text.includes('#EXT-X-ENDLIST')) {
        let kept = false;
        for (const segment of segments) {
          if (!chosen.has(segment.index)) kept = true;
          else { if (kept) return { ...unchanged, fallback: true }; sequence++; if (segment.discontinuity) discontinuities++; }
        }
        if ((sequence && !text.includes('#EXT-X-MEDIA-SEQUENCE:')) || (discontinuities && !text.includes('#EXT-X-DISCONTINUITY-SEQUENCE:'))) return { ...unchanged, fallback: true };
      }
      const result = [], removed = []; let start = 0;
      const prefix = v => /^#EXT-X-(DISCONTINUITY$|PROGRAM-DATE-TIME:)/.test(v.trim());
      for (let i = 0; i < nodes.length; i++) {
        const node = nodes[i];
        if (node.uri !== undefined) {
          if (chosen.has(node.index)) removed.push({ rule: chosen.get(node.index), start, duration: node.duration, host: new URL(node.uri.trim(), base).hostname });
          else result.push(...node.lines, node.uri);
          start += node.duration; continue;
        }
        if (prefix(node.line)) {
          let next = i + 1;
          while (next < nodes.length && nodes[next].uri === undefined && (prefix(nodes[next].line) || /^#EXT-X-(KEY|MAP):/.test(nodes[next].line.trim()))) next++;
          if (nodes[next]?.uri !== undefined && chosen.has(nodes[next].index)) continue;
        }
        let line = node.line;
        for (const [tag, increment] of [['#EXT-X-MEDIA-SEQUENCE:', sequence], ['#EXT-X-DISCONTINUITY-SEQUENCE:', discontinuities]]) {
          if (increment && line.trim().startsWith(tag)) {
            const number = BigInt(line.trim().slice(tag.length).trim()) + BigInt(increment);
            if (number < 0n || number > 18446744073709551615n) return { ...unchanged, fallback: true };
            line = tag + number;
          }
        }
        result.push(line);
      }
      return { text: result.join('\n').replace(/\n*$/, text.endsWith('\n') ? '\n' : ''), removed, fallback: false };
    } catch (_) { return { ...unchanged, fallback: true }; }
  }
  function config(input) {
    if ((input.hlsRules || []).length > 256 || (input.rules || []).length > 256) throw Error('HLS 规则数量过多');
    return { enabled: input.enabled !== false, legacy: input.legacy !== false, compiled: compile(input) };
  }
  function summary(owner) {
    return { enabled: owner.config.enabled, rules: owner.config.compiled.length, removedSegments: owner.removed.size,
      removedSeconds: [...owner.removed.values()].reduce((sum, v) => sum + v.duration, 0),
      totalBytes: owner.bytes, observed: owner.observed, byRule: Object.fromEntries([...owner.removed.values()].reduce((map, v) => map.set(v.rule, (map.get(v.rule) || 0) + 1), new Map())), fallbackCount: owner.fallbackCount };
  }
  function rewrite(text, base, owner, port, depth) {
    const link = (value, manifest = false) => {
      const url = new URL(value, base);
      if (!['http:', 'https:'].includes(url.protocol)) return value;
      const existing = owner.reverseLinks.get(url.href);
      if (existing) {
        if (manifest) owner.links.get(existing).manifest = true;
        return `http://127.0.0.1:${port}/__catpaw/hls/media/${owner.token}/${existing}`;
      }
      const ext = manifest ? '.m3u8' : (url.pathname.match(/\.(m3u8|ts|m4s|mp4|aac|vtt|key)$/i)?.[0] || '');
      const handle = crypto.randomBytes(16).toString('hex') + ext;
      if (owner.links.size >= 25000) throw Error('HLS link limit');
      owner.links.set(handle, { url: url.href, depth: depth + 1, manifest }); owner.reverseLinks.set(url.href, handle);
      return `http://127.0.0.1:${port}/__catpaw/hls/media/${owner.token}/${handle}`;
    };
    let variant = false;
    return text.split('\n').map(line => {
      if (!line.trim()) return line;
      if (!line.trim().startsWith('#')) { const url = link(line.trim(), variant); variant = false; return url; }
      if (line.trim().startsWith('#EXT-X-STREAM-INF:')) variant = true;
      const playlistAttribute = /^#EXT-X-(MEDIA|I-FRAME-STREAM-INF|RENDITION-REPORT):/.test(line.trim());
      return line.replace(/URI="([^"\r\n]+)"/g, (_, uri) => `URI="${link(uri, playlistAttribute)}"`);
    }).join('\n');
  }
  function upstream(url, headers, signal, redirects = 0, initial = url) {
    return new Promise((resolve, reject) => {
      if (redirects > 5 || !['http:', 'https:'].includes(new URL(url).protocol)) { reject(Error('HLS redirect limit')); return; }
      const request = (url.startsWith('https:') ? https : http).request(url, { headers, signal }, response => {
        if ([301, 302, 303, 307, 308].includes(response.statusCode) && response.headers.location) {
          response.resume(); const next = new URL(response.headers.location, url).href;
          const forwarded = { ...headers };
          if (new URL(next).origin !== new URL(initial).origin) for (const key of Object.keys(forwarded)) if (['authorization', 'cookie'].includes(key.toLowerCase())) delete forwarded[key];
          upstream(next, forwarded, signal, redirects + 1, initial).then(resolve, reject);
        } else resolve({ response, url });
      });
      request.setTimeout(30000, () => request.destroy(Error('HLS upstream timeout')));
      request.on('error', reject); request.end();
    });
  }
  async function media(req, res, owner, entry) {
    const abort = new AbortController(); owner.requests.add(abort);
    const closed = () => { if (!res.writableEnded) abort.abort(); };
    res.on('close', closed);
    try {
      if (entry.depth > 8) throw Error('HLS nesting limit');
      const headers = { ...owner.headers, 'accept-encoding': 'identity' };
      if (!headers['user-agent'] && req.headers['user-agent']) headers['user-agent'] = req.headers['user-agent'];
      if (new URL(entry.url).origin !== new URL(owner.root).origin) for (const key of Object.keys(headers)) if (['authorization', 'cookie'].includes(key.toLowerCase())) delete headers[key];
      const playlistHint = entry.manifest || /\.m3u8(?:[?#]|$)/i.test(entry.url);
      if (req.headers.range && !playlistHint) headers.range = req.headers.range;
      const upstreamResult = await upstream(entry.url, headers, abort.signal);
      const incoming = upstreamResult.response; owner.observed = true;
      const manifest = playlistHint || /mpegurl/i.test(incoming.headers['content-type'] || '');
      if (manifest && incoming.statusCode >= 200 && incoming.statusCode < 300) {
        const chunks = []; let size = 0;
        const encoding = String(incoming.headers['content-encoding'] || '').toLowerCase();
        const zlib = require('zlib');
        const decode = encoding === 'gzip' ? zlib.createGunzip() : encoding === 'br' ? zlib.createBrotliDecompress() : encoding === 'deflate' ? zlib.createInflate() : null;
        if (encoding && encoding !== 'identity' && !decode) throw Error('Unsupported HLS content encoding');
        const stream = decode ? incoming.pipe(decode) : incoming;
        if (decode) { incoming.on('data', chunk => { owner.bytes += chunk.length; }); incoming.on('error', error => decode.destroy(error)); }
        for await (const chunk of stream) { size += chunk.length; if (!decode) owner.bytes += chunk.length; if (size > MAX) { stream.destroy(); incoming.destroy(); throw Error('HLS manifest too large'); } chunks.push(chunk); }
        const original = Buffer.concat(chunks).toString('utf8');
        if (!original.trimStart().startsWith('#EXTM3U')) throw Error('Invalid HLS manifest');
        const filtered = clean(upstreamResult.url, original, owner.config);
        if (filtered.fallback) owner.fallbackCount++;
        for (const removed of filtered.removed) {
          const key = upstreamResult.url + '|' + removed.start + '|' + removed.duration;
          if (owner.removed.size < 10000) owner.removed.set(key, removed);
        }
        const body = Buffer.from(rewrite(filtered.text, upstreamResult.url, owner, req.socket.localPort, entry.depth));
        res.writeHead(200, { 'Content-Type': 'application/vnd.apple.mpegurl', 'Content-Length': body.length, 'Cache-Control': 'no-store' });
        res.end(req.method === 'HEAD' ? undefined : body);
      } else {
        const output = {};
        for (const key of ['content-type', 'content-length', 'content-range', 'accept-ranges', 'last-modified', 'content-encoding']) if (incoming.headers[key] !== undefined) output[key] = incoming.headers[key];
        res.writeHead(incoming.statusCode || 502, output);
        if (req.method === 'HEAD') { incoming.destroy(); res.end(); } else {
          incoming.on('error', () => res.destroy()); incoming.on('data', chunk => { owner.bytes += chunk.length; }); incoming.pipe(res);
          await new Promise(resolve => { res.once('finish', resolve); res.once('close', resolve); });
        }
      }
    } catch (_) { if (!res.headersSent) { res.writeHead(502); res.end('HLS proxy request failed'); } else res.destroy(); }
    finally { owner.requests.delete(abort); res.off('close', closed); }
  }
  async function bodyJSON(req) {
    let size = 0; const parts = [];
    for await (const chunk of req) { size += chunk.length; if (size > 262144) throw Error('HLS configuration too large'); parts.push(chunk); }
    return JSON.parse(Buffer.concat(parts).toString('utf8'));
  }
  function dispose(owner) { for (const request of owner.requests) request.abort(); owner.links.clear(); sessions.delete(owner.token); }
  const proto = http.Server.prototype, emit = proto.emit;
  proto.emit = function(event, ...args) {
    if (event !== 'request') return emit.call(this, event, ...args);
    const [req, res] = args; let path;
    try { path = new URL(req.url, 'http://localhost').pathname; } catch (_) { return emit.call(this, event, ...args); }
    if (!path.startsWith('/__catpaw/hls/')) return emit.call(this, event, ...args);
    if (!local(req.socket.remoteAddress) || (!path.startsWith('/__catpaw/hls/media/') && (req.headers.origin || req.headers['sec-fetch-site'] === 'cross-site'))) { res.writeHead(403); res.end(); return true; }
    for (const owner of sessions.values()) if (Date.now() - owner.touched > 2 * 60 * 60 * 1000) dispose(owner);
    const json = (status, value) => { if (!res.headersSent) { res.writeHead(status, { 'Content-Type': 'application/json', 'Cache-Control': 'no-store' }); res.end(JSON.stringify(value)); } };
    (async () => {
      if (path === '/__catpaw/hls/configure' && req.method === 'POST') {
        const input = await bodyJSON(req), root = new URL(input.url);
        if (!['http:', 'https:'].includes(root.protocol) || root.username || root.password) throw Error('HLS 地址无效');
        const token = crypto.randomBytes(24).toString('hex');
        const owner = { token, root: root.href, touched: Date.now(), headers: {}, config: config(input), links: new Map(), reverseLinks: new Map(), removed: new Map(), requests: new Set(), fallbackCount: 0, bytes: 0, observed: false };
        for (const [name, value] of Object.entries(input.headers || {})) if (!['host', 'connection', 'content-length', 'transfer-encoding', 'range', 'accept-encoding'].includes(name.toLowerCase()) && typeof value === 'string' && !/[\r\n]/.test(name + value)) owner.headers[name.toLowerCase()] = value;
        if (sessions.size >= 32) dispose(sessions.values().next().value);
        owner.links.set('root.m3u8', { url: root.href, depth: 0, manifest: true }); sessions.set(token, owner);
        json(200, { token, url: `http://127.0.0.1:${req.socket.localPort}/__catpaw/hls/media/${token}/root.m3u8`, ...summary(owner) }); return;
      }
      const parts = path.split('/'), owner = sessions.get(parts[4]);
      if (!owner) { json(404, {}); return; } owner.touched = Date.now();
      if (parts[3] === 'media' && ['GET', 'HEAD'].includes(req.method)) {
        const entry = owner.links.get(parts[5]); if (!entry) { json(404, {}); return; }
        await media(req, res, owner, entry);
      } else if (parts[3] === 'session') {
        if (req.method === 'DELETE') { dispose(owner); json(200, {}); }
        else if (req.method === 'GET') json(200, summary(owner));
        else { json(405, {}); }
      } else json(404, {});
    })().catch(error => json(400, { error: error.message }));
    return true;
  };
  globalThis[symbol] = { clean, compile, config, legacy };
  // macOS can use the bundled Node binary even when no engine package is active.
  if (process.argv.includes('--catpaw-hls-standalone')) {
    require('./hevc-vod.cjs');
    const index = process.argv.indexOf('--port-file'), file = process.argv[index + 1];
    if (index < 0 || !file) throw Error('Missing private port file');
    const server = http.createServer((req, res) => { res.writeHead(404); res.end(); });
    server.listen(0, '127.0.0.1', () => {
      require('fs').writeFileSync(file, String(server.address().port), { mode: 0o600 });
    });
  }
})();

'use strict';
;(() => {
  const proto = require('http').ServerResponse.prototype;
  if (proto.__catpawHLSHeaders) return;
  proto.__catpawHLSHeaders = true;
  const server = require('http').Server.prototype;
  const emit = server.emit;
  server.emit = function(event, ...args) {
    if (event === 'request') {
      const req = args[0];
      try {
        const local = new URL(req.url, 'http://localhost');
        const target = new URL(local.searchParams.get('url'));
        if (local.pathname === '/m3u8-proxy' && /\.m3u8$/i.test(target.pathname)) {
          // The proxy rewrites complete manifests but forwards tiny range probes
          // unchanged. Never expose two representations of the same manifest.
          delete req.headers.range;
          delete req.headers['if-range'];
          req.rawHeaders = req.rawHeaders.flatMap((value, index, all) => index % 2 === 0 && !['range', 'if-range'].includes(value.toLowerCase()) ? [value, all[index + 1]] : []);
        }
      } catch (_) {}
    }
    return emit.call(this, event, ...args);
  };
  const original = proto.writeHead;
  proto.writeHead = function(status, ...args) {
    if ((this.req?.url || '').split('?')[0] !== '/m3u8-proxy') return original.call(this, status, ...args);
    const index = typeof args[0] === 'string' ? 1 : 0;
    const supplied = args[index];
    const pairs = Array.isArray(supplied) ? Array.from({length: supplied.length / 2}, (_, i) => [supplied[i * 2], supplied[i * 2 + 1]]) : Object.entries(supplied || {});
    const read = name => pairs.find(([key]) => key.toLowerCase() === name)?.[1] ?? this.getHeader(name);
    const manifest = /mpegurl/i.test(String(read('content-type') || ''));
    if (manifest && status >= 200 && status < 300) {
      // Rewritten manifests no longer have the upstream representation's length
      // or byte offsets. Measure the complete rewritten body before sending its headers.
      const stale = new Set(['content-length', 'content-range', 'accept-ranges', 'etag', 'content-md5', 'transfer-encoding']);
      for (const name of stale) this.removeHeader(name);
      const filtered = pairs.filter(([key]) => !stale.has(key.toLowerCase()));
      args[index] = Array.isArray(supplied) ? filtered.flat() : Object.fromEntries(filtered);
      if (status === 206) status = 200;
      // AVPlayer's range loader also requires a concrete full-body length.
      // Buffer only manifests (never segments) to measure the rewritten body.
      const end = this.end;
      const chunks = [];
      let size = 0;
      const collect = (chunk, encoding) => {
        if (chunk == null) return;
        const bytes = Buffer.isBuffer(chunk) ? chunk : Buffer.from(chunk, typeof encoding === 'string' ? encoding : undefined);
        size += bytes.length;
        if (size > 16 * 1024 * 1024) throw new Error('Rewritten HLS manifest exceeds limit');
        chunks.push(bytes);
      };
      this.write = (chunk, encoding, callback) => {
        collect(chunk, encoding);
        const done = typeof encoding === 'function' ? encoding : callback;
        if (done) queueMicrotask(done);
        return true;
      };
      this.end = (chunk, encoding, callback) => {
        const done = typeof chunk === 'function' ? chunk : typeof encoding === 'function' ? encoding : callback;
        if (typeof chunk !== 'function') collect(chunk, encoding);
        const rawBody = Buffer.concat(chunks, size);
        const body = globalThis[Symbol.for('catpaw.proxyNetwork')]?.rewriteManifest(rawBody, this.req) ?? rawBody;
        this.setHeader('Content-Length', body.length);
        original.call(this, status, ...args);
        return end.call(this, body, done);
      };
      return this;
    } else if (status === 200 && /^bytes \d+-\d+\/\d+$/.test(String(read('content-range') || ''))) {
      // An actual partial segment response must carry the partial status too.
      status = 206;
    }
    return original.call(this, status, ...args);
  };
})();
/*
 * CatPaw 播放器 —— Node 引擎宿主脚本
 *
 * 该脚本复刻 CatPawOpen/nodejs/src/dev.js 的宿主契约，负责：
 *   1. 注入引擎所需的 3 个全局变量：catServerFactory / catDartServerPort / DB_NAME
 *   2. 加载引擎包（index.js + index.config.js，CJS 产物）
 *   3. 调用 engine.start(config) 启动 Fastify 服务
 *   4. 通过 stdout 输出 "Run on <port>" 供 Flutter 侧发现端口
 *   5. 提供一个本地 /msg 服务，承接引擎的 messageToDart IPC（toast / getPlayInfo 等）
 *
 * 用法：node host.js <packageDir>
 */

'use strict';

const http = require('http');
const net = require('net');
const path = require('path');
const fs = require('fs');

// ---------------------------------------------------------------------------
// 通用端口探针：接管 net.Server.prototype.listen，任何被引擎绑定的端口
// （无论是 catServerFactory、Fastify、http.createServer、express 还是硬编码
//  2333/3333/9988）都会以统一的 "Run on <port>" 行上报，Flutter 侧据此发现。
// 这样宿主不依赖引擎作者用哪个端口，也不依赖其是否走 catServerFactory。
// ---------------------------------------------------------------------------
const _originalListen = net.Server.prototype.listen;
net.Server.prototype.listen = function (...args) {
    this.on('listening', () => {
        if (this.__catpawSilent) return;
        try {
            const addr = this.address();
            if (addr && typeof addr === 'object' && addr.port) {
                reportPort(addr.port);
            }
        } catch (_) { /* ignore */ }
    });
    return _originalListen.apply(this, args);
};

// 统一端口上报：桌面走 stdout（Flutter 解析 "Run on <port>"）；
// iOS 内嵌 node（nodejs-mobile）会把 stdout 吞进内部 channel 拿不到，
// 因此当注入了 CATPAW_DART_MSG_PORT 时，额外将端口 POST 给 Dart /msg server，
// Dart 端解析 {"action":"catpawPort"} 即可发现端口，不再依赖 stdout。
let _dartMsgPort = Number(process.env.CATPAW_DART_MSG_PORT || 0);
// 桌面端（macOS/Windows）也会注入 CATPAW_DART_MSG_PORT 用于端口上报，
// 但它同时注入 CATPAW_APP_PID；而 iOS 内嵌 node（nodejs-mobile）不注入
// CATPAW_APP_PID。因此以「无 CATPAW_APP_PID」作为内嵌判定的必要条件，
// 避免桌面端被误判为内嵌而跳过父进程守卫/stdin 退出协议，残留孤儿进程。
const _isEmbeddedNode = _dartMsgPort > 0 && !process.env.CATPAW_APP_PID;
const _controlDir = String(process.env.CATPAW_CONTROL_DIR || '');
let _lastEnginePort = 0;

// nodejs-mobile 与 Flutter 运行在同一个 iOS 进程里。此时 process.exit()
// 不是“只退出 Node”，而是会执行进程级析构并终止整个 App；Node/ICU 的清理
// 还会与 Flutter/Skia 正在进行的文本排版并发，导致 fUnicode 失效后崩溃。
// 订阅脚本若请求退出，只记录退出码，由宿主保持事件循环与 App 存活。
if (_isEmbeddedNode) {
    process.exit = function (code) {
        const exitCode = Number.isInteger(code) ? code : 0;
        process.exitCode = exitCode;
        console.error('[host] iOS 内嵌模式已拦截 process.exit(' + exitCode + ')');
    };
}

function reportPort(port) {
    _lastEnginePort = Number(port) || 0;
    console.log('Run on ' + port);
    postToDart({ action: 'catpawPort', port: port });
}

function postToDart(payload) {
    if (_dartMsgPort > 0) {
        try {
            const req = http.request({
                host: '127.0.0.1', port: _dartMsgPort,
                path: '/msg', method: 'POST',
                headers: { 'Content-Type': 'application/json' },
            });
            req.on('error', () => { /* 端口上报失败不影响引擎运行 */ });
            req.end(JSON.stringify(payload));
        } catch (_) { /* ignore */ }
    }
}

let pkgDir = process.argv[2];
if (!pkgDir) {
    console.error('[host] 缺少参数：node host.js <packageDir>');
    process.exit(1);
}

function preparePackageDirectory(nextPkgDir) {
    const entryFile = path.join(nextPkgDir, 'index.js');
    if (!fs.existsSync(entryFile)) {
        throw new Error('引擎入口不存在: ' + entryFile);
    }
    // 上一次进程级崩溃可能留下 0 字节或写到一半的 JSON 数据库。
    const databaseFile = path.join(nextPkgDir, 'ABC.db.json');
    if (fs.existsSync(databaseFile)) {
        try {
            const databaseText = fs.readFileSync(databaseFile, 'utf8');
            if (!databaseText.trim()) throw new Error('empty database');
            JSON.parse(databaseText);
        } catch (err) {
            const backupFile = databaseFile + '.corrupt-' + Date.now();
            try { fs.renameSync(databaseFile, backupFile); } catch (_) { /* ignore */ }
            try { fs.writeFileSync(databaseFile, '{}', 'utf8'); } catch (_) { /* ignore */ }
            console.error('[host] 已备份并重建损坏的数据库: ' + (err && err.message || err));
        }
    }
    // 切包时同步更新 Node 的模块搜索路径。
    process.env.NODE_PATH = nextPkgDir;
    try { require('module').Module._initPaths(); } catch (_) { /* ignore */ }
    return entryFile;
}

// 端口策略：默认尊重引擎作者在 index.js 里自定义的端口（9988 / 2333 / 3333 …），
// 不再强制改写。仅当外部显式传入 CATPAW_ENGINE_PORT 时才覆盖。
// 无论最终是哪个端口，都会被上面的 listen 探针以 "Run on <port>" 上报给 Flutter。
const _enginePort = process.env.CATPAW_ENGINE_PORT;
if (_enginePort !== undefined && String(_enginePort).trim() !== '') {
    process.env.DEV_HTTP_PORT = String(_enginePort).trim();
}

// ---------------------------------------------------------------------------
// messageToDart IPC：引擎会把宿主当作“猫壳子”，通过 POST /msg 回调宿主
// ---------------------------------------------------------------------------
let msgPort = 0;
let msgServer = null;
const handleHostMessage = (req, res) => {
    let body = '';
    req.on('data', (chunk) => { body += chunk; });
    req.on('end', () => {
        let data = null;
        try { data = JSON.parse(body || '{}'); } catch (_) { /* ignore */ }
        if (data) {
            // 以结构化行输出，Flutter 侧可解析用于弹 toast 等交互
            console.log('[MSG] ' + JSON.stringify(data));
            // 宿主 help /msg 收到请求（可能是引擎 → Dart 中转），标记执行到此
            const a = data.action || '';
            if (a === 'queryProfile') {
                console.log('[host] DEBUG msg 收到 queryProfile, catDartServerPort=' + (function () { try { return globalThis.catDartServerPort(); } catch (e) { return 'ERR:' + e.message; } })());
            }
            if (a === 'catpawReload') {
                reloadEngine(String(data.pkgDir || '')).then(() => {
                    res.writeHead(200, { 'Content-Type': 'application/json' });
                    res.end(JSON.stringify({ ok: true }));
                }).catch((err) => {
                    console.error('[host] iOS 热切包失败: ' + (err && err.stack || err));
                    res.writeHead(500, { 'Content-Type': 'application/json' });
                    res.end(JSON.stringify({ ok: false, error: String(err && err.message || err) }));
                });
                return;
            }
            if (a === 'catpawStop') {
                stopCurrentEngine().then(() => {
                    res.writeHead(200, { 'Content-Type': 'application/json' });
                    res.end(JSON.stringify({ ok: true }));
                }).catch((err) => {
                    res.writeHead(500, { 'Content-Type': 'application/json' });
                    res.end(JSON.stringify({ ok: false, error: String(err && err.message || err) }));
                });
                return;
            }
            if (a === 'catpawSuspend') {
                suspendCurrentEngineServer().then(() => {
                    res.writeHead(200, { 'Content-Type': 'application/json' });
                    res.end(JSON.stringify({ ok: true }));
                }).catch((err) => {
                    res.writeHead(500, { 'Content-Type': 'application/json' });
                    res.end(JSON.stringify({ ok: false, error: String(err && err.message || err) }));
                });
                return;
            }
        }
        // getPlayInfo 无宿主数据时返回空对象，引擎会走“标题为空”的降级分支
        res.writeHead(200, { 'Content-Type': 'application/json' });
        res.end('{}');
    });
};

// iOS 的热切包/恢复已全部使用文件邮箱，不再另外绑定一个随机
// Node HTTP 控制端口。桌面端没有 CATPAW_CONTROL_DIR，保留原有占位/控制服务。
if (!_controlDir) {
    msgServer = http.createServer(handleHostMessage);
    msgServer.on('error', (err) => {
        console.error('[host] msg server error: ' + (err && err.message));
    });
    msgServer.__catpawSilent = true;
    msgServer.listen(0, '127.0.0.1', () => {
        msgPort = msgServer.address().port;
        console.log('[host] msg server on ' + msgPort);
        postToDart({ action: 'catpawControlPort', port: msgPort });
    });
} else {
    console.log('[host] iOS 控制通道使用文件邮箱，不启动随机 HTTP 端口');
}

// ---------------------------------------------------------------------------
// 注入引擎全局变量
// ---------------------------------------------------------------------------
globalThis.catDartServerPort = () => {
    // 播放器 Dart 侧若起了 /msg 服务，优先用它的端口（真实播放信息在 Dart 里）。
    // 通过环境变量 CATPAW_DART_MSG_PORT 注入；否则回退到本脚本的占位 msgServer。
    return _dartMsgPort > 0 ? _dartMsgPort : msgPort;
};
globalThis.DB_NAME = process.env.DB || 'default';

globalThis.catServerFactory = (handle) => {
    let port = 0;
    const server = http.createServer((req, res) => handle(req, res));
    server.on('listening', () => {
        port = server.address().port;
        reportPort(port);
    });
    server.on('close', () => {
        console.log('Close on ' + port);
    });
    return server;
};

// ---------------------------------------------------------------------------
// 加载并启动引擎
// ---------------------------------------------------------------------------
const bt = require('./bt/server.js').start({report:postToDart});
bt.ready.catch(error => console.error('[bt] ' + error.message));
const tvboxJs = require('./tvbox_js/host.js').start({report:postToDart});
tvboxJs.ready.catch(error => console.error('[js-host] ' + error.message));

let engine = null;
let currentPkgDir = null;
let currentConfig = {};
let reloadQueue = Promise.resolve();

function clearPackageRequireCache(dir) {
    if (!dir) return;
    const prefix = path.resolve(dir) + path.sep;
    for (const key of Object.keys(require.cache)) {
        if (key === path.join(path.resolve(dir), 'index.js') || key.startsWith(prefix)) {
            delete require.cache[key];
        }
    }
}

async function stopCurrentEngine() {
    await bt.stop();
    const current = engine;
    engine = null;
    if (current && typeof current.stop === 'function') {
        await Promise.resolve(current.stop());
    }
    // Fastify/server.close 可能在 stop Promise 返回后才完成端口释放。
    await new Promise((resolve) => setTimeout(resolve, 200));
}

async function suspendCurrentEngineServer() {
    const current = engine;
    if (current && typeof current.stop === 'function') {
        await Promise.resolve(current.stop());
    }
    // 保留 engine/currentConfig/currentPkgDir，用于息屏后同对象恢复。
    await new Promise((resolve) => setTimeout(resolve, 120));
}

async function startEnginePackage(nextPkgDir) {
    const entryFile = preparePackageDirectory(nextPkgDir);
    let nextEngine;
    try {
        nextEngine = require(entryFile);
    } catch (err) {
        throw new Error('引擎加载失败: ' + (err && err.stack || err));
    }

    let config = {};
    try {
        const configModule = require(path.join(nextPkgDir, 'index.config.js'));
        config = (configModule && configModule.default) || configModule || {};
    } catch (err) {
        console.error('[host] 配置加载失败: ' + (err && err.message));
    }
    if (!nextEngine || typeof nextEngine.start !== 'function') {
        throw new Error('引擎未导出 start 方法');
    }

    pkgDir = nextPkgDir;
    currentPkgDir = nextPkgDir;
    currentConfig = config;
    engine = nextEngine;
    console.log('[host] 引擎启动中 pkg=' + pkgDir + ' node=' + process.version + ' platform=' + process.platform + ' 即将调用 engine.start');
    await Promise.resolve(engine.start(config));
    console.log('[host] engine.start resolved OK');
    console.log('[host] 启动流程结束（引擎可能已后台运行）');
}

function reloadEngine(nextPkgDir) {
    if (!nextPkgDir) return Promise.reject(new Error('热切包缺少 pkgDir'));
    // 上一次切包失败不应污染队列；下一次仍允许恢复。
    reloadQueue = reloadQueue.catch(() => { }).then(async () => {
        const oldPkgDir = currentPkgDir;
        await stopCurrentEngine();
        clearPackageRequireCache(oldPkgDir);
        clearPackageRequireCache(nextPkgDir);
        await startEnginePackage(nextPkgDir);
    });
    return reloadQueue;
}

function resumeCurrentEngine(nextPkgDir) {
    tvboxJs.resume().catch(error => console.error('[js-host] resume: ' + error.message));
    // 息屏恢复不得清 require.cache 或重新 require 整个包。大型订阅
    // 会在模块顶层创建缓存、图片代理、定时器与数据库单例，重复
    // require 会导致新旧两套状态并存。对同一包仅重启它导出的
    // Server，保留原模块对象及内存状态。
    if (!engine || !currentPkgDir || path.resolve(nextPkgDir) !== path.resolve(currentPkgDir)) {
        return reloadEngine(nextPkgDir);
    }
    reloadQueue = reloadQueue.catch(() => { }).then(async () => {
        const current = engine;
        try {
            if (current && typeof current.stop === 'function') {
                await Promise.resolve(current.stop());
            }
        } catch (err) {
            // 锁屏后 listener 可能已被系统关闭，stop 报“未监听”不应阻断恢复。
            console.error('[host] iOS 恢复时停止旧 Server 失败，继续重启: ' + (err && err.message || err));
        }
        await new Promise((resolve) => setTimeout(resolve, 120));
        _lastEnginePort = 0;
        engine = current;
        await Promise.resolve(current.start(currentConfig));
        console.log('[host] iOS 当前引擎 Server 已轻量恢复');
    });
    return reloadQueue;
}

// ---------------------------------------------------------------------------
// iOS 无 Socket 控制邮箱
// ---------------------------------------------------------------------------
// iOS 锁屏后会暂停整个进程，旧的 loopback HTTP listener 在部分
// 真机/系统版本上恢复后会永久 ECONNREFUSED。因此不能再用 HTTP
// 给 Node 发“恢复 HTTP”命令。Flutter 原子写 command.json，Node 事件循环
// 恢复后读取并重建业务 Server，然后用独立响应文件回报新端口。
// 该通道只在 nodejs-mobile 内嵌模式启用，桌面端仍使用原有进程管理。
let _mailboxBusy = false;
let _lastMailboxCommandId = '';

function writeMailboxResponse(id, payload) {
    if (!_controlDir || !id) return;
    const finalPath = path.join(_controlDir, 'response-' + id + '.json');
    const tempPath = finalPath + '.tmp';
    const body = JSON.stringify(Object.assign({ id: id }, payload));
    fs.writeFileSync(tempPath, body, 'utf8');
    fs.renameSync(tempPath, finalPath);
}

async function handleMailboxCommand(command) {
    const action = String(command.action || '');
    const nextDartPort = Number(command.dartMsgPort || 0);
    if (nextDartPort > 0) {
        _dartMsgPort = nextDartPort;
        process.env.CATPAW_DART_MSG_PORT = String(nextDartPort);
    }
    if (action === 'catpawReload') {
        const nextPkgDir = String(command.pkgDir || currentPkgDir || '');
        _lastEnginePort = 0;
        await reloadEngine(nextPkgDir);
        return { ok: true, port: _lastEnginePort };
    }
    if (action === 'catpawResume') {
        const nextPkgDir = String(command.pkgDir || currentPkgDir || '');
        _lastEnginePort = 0;
        await resumeCurrentEngine(nextPkgDir);
        return { ok: true, port: _lastEnginePort };
    }
    if (action === 'catpawStop') {
        await stopCurrentEngine();
        return { ok: true, port: 0 };
    }
    if (action === 'catpawPing') {
        return { ok: true, port: _lastEnginePort };
    }
    throw new Error('未知 iOS 控制命令: ' + action);
}

function pollMailbox() {
    if (!_isEmbeddedNode || !_controlDir || _mailboxBusy) return;
    const commandPath = path.join(_controlDir, 'command.json');
    let command;
    try {
        command = JSON.parse(fs.readFileSync(commandPath, 'utf8'));
    } catch (_) {
        return;
    }
    const id = String(command && command.id || '');
    if (!id || id === _lastMailboxCommandId) return;
    _lastMailboxCommandId = id;
    _mailboxBusy = true;
    Promise.resolve(handleMailboxCommand(command)).then((result) => {
        writeMailboxResponse(id, result);
    }).catch((err) => {
        console.error('[host] iOS 文件控制命令失败: ' + (err && err.stack || err));
        try {
            writeMailboxResponse(id, {
                ok: false,
                error: String(err && err.message || err),
                port: _lastEnginePort,
            });
        } catch (_) { /* ignore */ }
    }).finally(() => {
        _mailboxBusy = false;
    });
}

if (_isEmbeddedNode && _controlDir) {
    try { fs.mkdirSync(_controlDir, { recursive: true }); } catch (_) { /* ignore */ }
    // App 被系统完全终止后，沙沙盒里会留下最后一条已执行命令。
    // 新 Node 进程启动时把它作为基线忽略，避免初始 engine.start 与旧
    // catpawReload 并发。同时清理上次进程未来得及删除的响应文件。
    try {
        const stale = JSON.parse(fs.readFileSync(path.join(_controlDir, 'command.json'), 'utf8'));
        _lastMailboxCommandId = String(stale && stale.id || '');
    } catch (_) { /* no previous command */ }
    try {
        for (const name of fs.readdirSync(_controlDir)) {
            if (name.startsWith('response-') && name.endsWith('.json')) {
                try { fs.unlinkSync(path.join(_controlDir, name)); } catch (_) { /* ignore */ }
            }
        }
    } catch (_) { /* ignore */ }
    // 不 unref：即使当前业务 Server 已关闭，邮箱仍要保持 Node 单例存活。
    setInterval(pollMailbox, 100);
}

startEnginePackage(pkgDir).catch((err) => {
    console.error('[host] 引擎启动失败: ' + (err && err.stack || err));
    process.exit(1);
});

// ---------------------------------------------------------------------------
// 退出协议：stdin 收到 {"cmd":"stop"} 或进程信号时优雅关闭
// ---------------------------------------------------------------------------
let stopping = false;
function shutdown(code) {
    if (stopping) return;
    stopping = true;
    try { engine && typeof engine.stop === 'function' && engine.stop(); } catch (_) { /* ignore */ }
    bt.close().catch(() => {});
    try { msgServer && msgServer.close(); } catch (_) { /* ignore */ }
    setTimeout(() => process.exit(code), 200);
}

// 只有桌面端的独立 Node 子进程才有可用的 stdin/信号退出协议。
// nodejs-mobile 的 stdin 启动后就是 EOF；监听 end 会误判父进程已退出，继而
// 调用 process.exit() 杀死整个 iOS App。
if (!_isEmbeddedNode) {
    process.on('SIGTERM', () => shutdown(0));
    process.on('SIGINT', () => shutdown(0));

    process.stdin.setEncoding('utf8');
    process.stdin.on('data', (chunk) => {
        const text = String(chunk || '').trim();
        if (!text) return;
        for (const line of text.split('\n')) {
            const t = line.trim();
            if (!t.startsWith('{')) continue;
            try {
                const obj = JSON.parse(t);
                if (obj && obj.cmd === 'stop') shutdown(0);
            } catch (_) { /* ignore */ }
        }
    });
    // 父进程退出/崩溃导致 stdin 管道断开时，引擎跟随退出，避免残留孤儿进程。
    process.stdin.on('end', () => shutdown(0));

    // 更可靠的兜底：父进程死亡守卫。技巧是用“PPID 变更检测”而非
    // “kill(记住的 pid)”。App 反复重启时 pid 会被系统快速复用，用
    // kill(pid,0) 探活可能误判“父进程还活着”而漏掉孤儿；而 macOS 上
    // 父进程一死，本进程会被 OS 转交给 launchd（ppid 变为 1）。因此只需
    // 每 1 秒比对 live 的 process.ppid 与启动时捕获的父 pid，不等即自杀。
    const guardParentPid = Number(process.env.CATPAW_APP_PID || 0) || process.ppid;
    console.log('[host] 父进程守卫已启用 父pid=' + guardParentPid);
    setInterval(() => {
        if (process.ppid !== guardParentPid) shutdown(0); // 父进程已退出/被转交 → 释放端口
    }, 1000);
}

process.on('uncaughtException', (err) => {
    console.error('[host] uncaughtException: ' + (err && err.stack || err));
});
process.on('unhandledRejection', (reason) => {
    console.error('[host] unhandledRejection: ' + (reason && reason.message || reason));
});
