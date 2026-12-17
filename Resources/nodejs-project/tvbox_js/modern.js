'use strict';
const fs = require('fs');
const vm = require('vm');
const crypto = require('crypto');
const {types} = require('util');
const {setTimeout: sleep} = require('timers/promises');

const userAgent = 'Mozilla/5.0 (Linux; Android) AppleWebKit/537.36 Chrome/120.0.0.0 Mobile Safari/537.36';
const toBuffer = value => {
  if (ArrayBuffer.isView(value)) return Buffer.from(value.buffer, value.byteOffset, value.byteLength);
  if (types.isArrayBuffer(value)) return Buffer.from(value);
  throw new TypeError('Expected binary data');
};
const jsonCopy = value => JSON.parse(JSON.stringify(value, (_, item) => {
  if (item && typeof item.then === 'function') throw new TypeError('Await values before serializing JSON');
  return item;
}));

function optionsObject(value) {
  if (value == null) return {};
  if (typeof value !== 'object' || Array.isArray(value)) throw new TypeError('Expected an options object');
  return value;
}

async function map(items, mapper, limit = 4) {
  if (!Array.isArray(items) || typeof mapper !== 'function' || !Number.isSafeInteger(limit) || limit < 1)
    throw new TypeError('Expected an array, mapper and positive concurrency limit');
  const result = new Array(items.length);
  let cursor = 0;
  let stopped = false;
  async function work() {
    while (!stopped && cursor < items.length) {
      const i = cursor++;
      try {result[i] = await mapper(items[i], i);}
      catch (error) {stopped = true; throw error;}
    }
  }
  const outcomes = await Promise.allSettled(Array.from({length:Math.min(items.length, limit, 32)}, work));
  const failure = outcomes.find(item => item.status === 'rejected');
  if (failure) throw failure.reason;
  return result;
}

function responseHeaders(headers) {
  const result = Object.fromEntries(headers);
  const cookies = headers.getSetCookie();
  if (cookies.length > 1) result['set-cookie'] = cookies;
  return result;
}

function cookieJar() {
  const hosts = new Map();
  return {
    get(url) {
      const target = new URL(url);
      const cookies = hosts.get(target.hostname);
      if (!cookies) return '';
      return [...cookies.values()].filter(cookie => cookie.expires > Date.now() &&
        (!cookie.secure || ['https:', 'wss:'].includes(target.protocol)) &&
        (target.pathname === cookie.path || target.pathname.startsWith(cookie.path.endsWith('/') ? cookie.path : cookie.path + '/')))
        .sort((a, b) => b.path.length - a.path.length).map(cookie => cookie.pair).join('; ');
    },
    set(url, header) {
      const target = new URL(url);
      const [pair, ...parts] = String(header).split(';').map(part => part.trim());
      const equals = pair.indexOf('=');
      if (equals <= 0) return;
      const attrs = new Map(parts.map(part => {
        const index = part.indexOf('=');
        return index < 0 ? [part.toLowerCase(), ''] : [part.slice(0, index).toLowerCase(), part.slice(index + 1)];
      }));
      const cookiePath = attrs.get('path')?.startsWith('/') ? attrs.get('path') : target.pathname.slice(0, target.pathname.lastIndexOf('/')) || '/';
      const age = attrs.get('max-age');
      const expires = age !== undefined && /^-?\d+$/.test(age) ? Date.now() + Number(age) * 1000 :
        Date.parse(attrs.get('expires')) || Infinity;
      if (!hosts.has(target.hostname)) hosts.set(target.hostname, new Map());
      const cookies = hosts.get(target.hostname);
      const id = JSON.stringify([pair.slice(0, equals), cookiePath]);
      if (expires <= Date.now()) cookies.delete(id);
      else cookies.set(id, {pair, path:cookiePath, expires, secure:attrs.has('secure')});
    },
  };
}

function cacheApi(persistent) {
  const entries = new Map();
  const pending = new Map();
  const peekEntry = key => entries.get(key) ?? persistent?.get('ttl', key);
  async function fill(key, options, loader) {
    if (pending.has(key)) return pending.get(key);
    const task = Promise.resolve().then(loader).then(value => {
      const entry = {value:jsonCopy(value), expires:Date.now() + options.ttl};
      if (options.ttl && pending.get(key) === task) {
        if (options.persist) persistent.set('ttl', key, entry);
        entries.set(key, entry);
      }
      return entry.value;
    }).finally(() => {if (pending.get(key) === task) pending.delete(key);});
    pending.set(key, task);
    return task;
  }
  function validate(key, input, loader) {
    const options = optionsObject(input);
    if (typeof key !== 'string' || !key || typeof loader !== 'function' ||
        !Number.isSafeInteger(options.ttl) || options.ttl < 0 ||
        ['persist','stale'].some(flag => flag in options && typeof options[flag] !== 'boolean') ||
        options.persist && !persistent) throw new TypeError('Invalid cache options');
    return options;
  }
  const cached = async (key, input, loader) => {
    const options = validate(key, input, loader);
    if (!options.ttl) return jsonCopy(await loader());
    const entry = peekEntry(key);
    if (entry?.expires > Date.now()) return jsonCopy(entry.value);
    if (entry && options.stale !== false) {
      void fill(key, options, loader).catch(() => {});
      return jsonCopy(entry.value);
    }
    return jsonCopy(await fill(key, options, loader));
  };
  return {cached,
    cachedText:async (...args) => JSON.stringify(await cached(...args)),
    peek:key => jsonCopy(peekEntry(key)?.value ?? null),
    refresh:(key, input, loader) => {void fill(key, validate(key, input, loader), loader).catch(() => {});},
    clearCache(key) {
      if (key == null) {entries.clear(); pending.clear(); persistent?.clear('ttl');}
      else {entries.delete(key); pending.delete(key); persistent?.delete('ttl', key);}
    },
  };
}

function createRuntime({config, sandbox, htmlQuery, storagePath, createBuffer}) {
  const streams = new WeakMap();
  const rootResources = new Set();
  function disk(operation, group, key, value) {
    let stored = {};
    try {stored = JSON.parse(fs.readFileSync(storagePath, 'utf8'));}
    catch (error) {if (error.code !== 'ENOENT') throw error;}
    const id = JSON.stringify([group, key]);
    if (operation === 'get') return Object.hasOwn(stored, id) ? stored[id] : undefined;
    if (operation === 'set') stored[id] = jsonCopy(value);
    if (operation === 'delete') delete stored[id];
    if (operation === 'clear') for (const item of Object.keys(stored)) {
      if (JSON.parse(item)[0] === group) delete stored[item];
    }
    const temp = storagePath + '.tmp';
    fs.writeFileSync(temp, JSON.stringify(stored), {mode:0o600});
    fs.renameSync(temp, storagePath);
  }
  const persistent = Object.fromEntries(['get','set','delete','clear'].map(name => [name, (...args) => disk(name, ...args)]));
  const checkMs = (value, name) => {
    if (!Number.isSafeInteger(value) || value < 0 || value > 2147483647) throw new RangeError('Invalid ' + name);
    return value;
  };

  function makeClient(parent) {
    const resources = parent || rootResources;
    const controller = new AbortController();
    const stop = () => controller.abort();
    resources.add(stop);
    const children = new Set();
    const cookies = cookieJar();
    const cache = cacheApi(parent ? null : persistent);
    function close() {
      stop();
      for (const dispose of children) dispose();
      resources.delete(stop);

    }
    async function fetchResponse(url, input) {
      const options = optionsObject(input);
      const target = new URL(url);
      if (!['http:', 'https:'].includes(target.protocol)) throw new TypeError('Expected HTTP or HTTPS');
      for (const [key, value] of Object.entries(options.params ?? {})) {
        for (const item of Array.isArray(value) ? value : [value]) if (item != null) target.searchParams.append(key, String(item));
      }
      let method = String(options.method ?? 'GET').toUpperCase();
      if ('body' in options && 'data' in options) throw new TypeError('body and data are mutually exclusive');
      let body;
      const headers = new Headers(options.headers);
      if ('body' in options) {
        if (Array.isArray(options.body)) {
          if (options.body.some(byte => !Number.isInteger(byte) || byte < 0 || byte > 255)) throw new TypeError('Invalid byte body');
          body = Uint8Array.from(options.body);
        } else if (typeof options.body === 'string') body = options.body;
        else throw new TypeError('Expected text or a byte array');
      } else if ('data' in options) {
        const postType = options.postType ?? 'json';
        if (postType === 'json') {
          body = JSON.stringify(options.data);
          if (!headers.has('content-type')) headers.set('content-type','application/json');
        } else if (['form','form-data'].includes(postType)) {
          body = postType === 'form' ? new URLSearchParams() : new FormData();
          for (const [key, value] of Object.entries(optionsObject(options.data))) if (value != null) body.append(key, String(value).trim());
        } else throw new TypeError('Invalid postType');
      }
      if (body != null && ['GET','HEAD'].includes(method)) throw new TypeError('GET and HEAD do not accept a body');
      const timeout = checkMs(options.timeout ?? 10000, 'timeout');
      const callTimeout = checkMs(options.callTimeout ?? 0, 'callTimeout');
      const signals = [controller.signal];
      for (const duration of [timeout, callTimeout]) if (duration) signals.push(AbortSignal.timeout(duration));
      const signal = AbortSignal.any(signals);
      const useCookies = Boolean(parent || options.cookie);
      let current = target;
      for (let redirects = 0; ; redirects++) {
        const requestHeaders = new Headers(headers);
        const cookie = useCookies ? cookies.get(current) : '';
        if (cookie && !requestHeaders.has('cookie')) requestHeaders.set('cookie', cookie);
        const response = await fetch(current, {method, body, headers:requestHeaders, redirect:'manual', signal});
        if (useCookies) for (const value of response.headers.getSetCookie()) cookies.set(current, value);
        const location = response.headers.get('location');
        if (options.redirect === 0 || !location || ![301,302,303,307,308].includes(response.status)) return response;
        await response.body?.cancel();
        if (redirects === 8) throw new Error('Too many redirects');
        const next = new URL(location, current);
        if (!['http:', 'https:'].includes(next.protocol)) throw new Error('Unsupported redirect protocol');
        if (next.origin !== current.origin) for (const key of ['authorization','proxy-authorization','cookie']) headers.delete(key);
        if (response.status === 303 && method !== 'HEAD' || [301,302].includes(response.status) && method === 'POST') {
          method = 'GET'; body = undefined;
          for (const key of ['content-type','content-length']) headers.delete(key);
        }
        current = next;
      }
    }
    async function req(url, input) {
      try {
        const options = optionsObject(input);
        const mode = options.buffer ?? 0;
        if (!Number.isInteger(mode) || mode < 0 || mode > 3) throw new RangeError('Invalid buffer mode');
        const response = await fetchResponse(url, options);
        const chunks = [];
        let length = 0;
        if (response.body) for await (const chunk of response.body) {
          length += chunk.byteLength;
          if (length > 16 * 1024 * 1024) throw new Error('Response exceeds 16 MiB');
          chunks.push(chunk);
        }
        const data = Buffer.concat(chunks, length);
        const charset = /charset\s*=\s*["']?([^;"'\s]+)/i.exec(response.headers.get('content-type') ?? '')?.[1] ?? 'utf-8';
        const content = mode === 3 ? createBuffer(data) : mode === 2 ? data.toString('base64') : mode === 1 ?
          Array.from(data, byte => byte > 127 ? byte - 256 : byte) : new TextDecoder(charset).decode(data);
        return {code:response.status, headers:responseHeaders(response.headers), content, url:response.url};
      } catch (error) {return {code:'', headers:{}, content:'', error:String(error.message ?? error)};}
    }
    async function json(url, input) {
      if (input?.buffer) throw new TypeError('JSON requires text mode');
      const result = await req(url, input);
      if (result.error) throw new Error(result.error);
      if (result.code < 200 || result.code >= 300) throw new Error('HTTP ' + result.code);
      return JSON.parse(result.content);
    }
    async function streamSource(source, input) {
      if (controller.signal.aborted) throw new Error('Network session is closed');
      if (typeof source === 'string') {
        const response = await fetchResponse(source, input);
        const headers = responseHeaders(response.headers);
        // fetch exposes decoded bytes, so these wire headers no longer describe the body.
        for (const key of ['content-encoding','content-length','transfer-encoding']) delete headers[key];
        return {code:response.status, headers, contentType:headers['content-type'] ?? 'application/octet-stream',
          reader:makeReader(response.body?.[Symbol.asyncIterator](), children)};
      }
      if (!source || typeof source[Symbol.asyncIterator] !== 'function' || Object.keys(optionsObject(input)).length)
        throw new TypeError('Expected an async byte iterable without options');
      return {code:200, headers:{}, contentType:'application/octet-stream', reader:makeReader(source[Symbol.asyncIterator](), children)};
    }
    async function openStream(url, input) {
      if (typeof url !== 'string') throw new TypeError('Expected a URL');
      const {reader, ...metadata} = await streamSource(url, input);
      return Object.freeze({...metadata, async read(size = 65536) {
        if (!Number.isInteger(size) || size < 1 || size > 1048576) throw new RangeError('Chunk size must be 1..1048576');
        const chunk = await reader.read(size);
        return chunk === null ? null : createBuffer(chunk);
      }, close:reader.close});
    }
    async function stream(source, input) {
      const {reader, ...metadata} = await streamSource(source, input);
      const handle = Object.freeze({close:reader.close});
      streams.set(handle, reader);
      return {...metadata, stream:handle};
    }
    function connect(url, options, listener) {
      if (controller.signal.aborted) throw new Error('Network session is closed');
      if (typeof listener !== 'function') throw new TypeError('Expected a WebSocket listener');
      options = optionsObject(options);
      const target = new URL(url);
      if (!['ws:','wss:'].includes(target.protocol)) throw new TypeError('Expected WS or WSS');
      const headers = new Headers(options.headers);
      const cookie = (parent || options.cookie) && cookies.get(target);
      if (cookie && !headers.has('cookie')) headers.set('cookie', cookie);
      let connection;
      let timer;
      let closed = false;
      let attempts = 0;
      const close = () => {
        closed = true;
        clearTimeout(timer);
        children.delete(close);
        connection?.close();
      };
      const api = Object.freeze({close, cancel:close, send(data) {
        if (connection?.readyState !== WebSocket.OPEN) return false;
        connection.send(typeof data === 'string' ? data : toBuffer(data));
        return true;
      }});
      const emit = event => Promise.resolve().then(() => listener(api, event)).catch(close);
      function start() {
        if (closed) return;
        connection = new WebSocket(target, {headers:Object.fromEntries(headers), protocols:options.protocols ?? []});
        connection.binaryType = 'arraybuffer';
        connection.addEventListener('open', () => emit({type:'open', code:101}));
        connection.addEventListener('message', event => {
          const binary = typeof event.data !== 'string';
          void emit({type:'message', binary, content:binary ? createBuffer(toBuffer(event.data)) : event.data});
        });
        connection.addEventListener('error', () => emit({type:'error', error:'WebSocket error'}));
        connection.addEventListener('close', event => {
          if (!closed && options.reconnect === true && attempts < 8) {
            attempts++;
            void emit({type:'retry', attempt:attempts});
            timer = setTimeout(start, Math.min(1000 * attempts, 10000));
          } else {
            close();
            void emit({type:'close', code:event.code, reason:event.reason});
          }
        });
      }
      start();
      children.add(close);
      return api;
    }
    function ws(url, input) {
      const options = optionsObject(input);
      return new Promise(resolve => {
        const done = value => {clearTimeout(timer); socket.close(); resolve(value);};
        const socket = connect(url, {...options, reconnect:false}, (_socket, event) => {
          if (event.type === 'open' && options.body != null) socket.send(options.body);
          if (event.type === 'message') {
            const data = event.binary ? toBuffer(event.content) : Buffer.from(event.content);
            const content = options.buffer === 3 ? createBuffer(data) : options.buffer === 2 ? data.toString('base64') :
              options.buffer === 1 ? Array.from(data, byte => byte > 127 ? byte - 256 : byte) : data.toString('utf8');
            done({code:101, headers:{}, content});
          }
          if (event.type === 'error' || event.type === 'close') done({code:'', headers:{}, content:'', error:'WebSocket closed'});
        });
        const timer = setTimeout(() => done({code:'', headers:{}, content:'', error:'WebSocket timeout'}), options.timeout || 10000);
      });
    }
    return Object.freeze({...cache, req, json, connect, ws, stream, openStream, map,
      batch:(items, limit) => map(items, item => req(item.url, item.options), limit),
      close, session() {
        if (controller.signal.aborted) throw new Error('Network session is closed');
        return makeClient(children);
      },
      sleep:ms => sleep(checkMs(ms, 'sleep'), undefined, {signal:controller.signal}),
      getCookie:cookies.get, setCookie:cookies.set, getUserAgent:() => userAgent,
    });
  }

  const net = makeClient();
  const proxyUrl = (params, local = true) => {
    if (typeof local !== 'boolean') throw new TypeError('Expected a boolean local flag');
    if (!local) throw new Error('LAN JS proxy is unavailable');
    const url = new URL(config.proxyUrl);
    url.searchParams.set('do', 'js');
    url.searchParams.set('siteKey', config.siteKey);
    for (const [key, value] of Object.entries(optionsObject(params))) {
      if (['source','do','siteKey'].includes(key) || typeof value !== 'string') throw new TypeError('Invalid proxy parameter');
      url.searchParams.append(key, value);
    }
    return url.href;
  };
  const danmakuUrl = id => 'spider://' + config.siteKey + '/' + encodeURIComponent(String(id));
  const local = Object.freeze({
    get(key, fallback = null) {
      const value = disk('get','local', key);
      return value === undefined ? fallback : value;
    },
    set:(key, value) => {disk('set','local', key, value);},
    delete:key => {disk('delete','local', key);},
  });
  const js = Object.freeze({async eval(source, input) {
    const options = optionsObject(input);
    if (typeof source !== 'string') throw new TypeError('Expected JS source');
    const globals = Object.assign(Object.create(null), jsonCopy(options.globals ?? {}));
    if (Object.hasOwn(globals,'md5X')) throw new TypeError('Reserved eval global');
    const context = vm.createContext(globals, {codeGeneration:{strings:false, wasm:false}});
    globals.__hash = sandbox.md5X;
    vm.runInContext(`
      globalThis.md5X = ((hash) => text => {
        try {return hash(String(text));} catch {throw new Error('md5X failed');}
      })(globalThis.__hash);
      delete globalThis.__hash;
    `, context);
    return jsonCopy(vm.runInContext(source, context, {timeout:checkMs(options.timeout ?? 5000,'eval timeout')}));
  }});
  const link = (name, target) => '[a=cr:' + JSON.stringify(optionsObject(target)) + '/]' + name + '[/a]';
  const page = (items, pg, limit, total) => {
    pg = Math.max(1, Number(pg));
    if (!Number.isSafeInteger(pg) || !Number.isSafeInteger(limit) || limit < 1) throw new RangeError('Invalid pagination');
    if (total == null) {total = items.length; items = items.slice((pg - 1) * limit, pg * limit);}
    if (!Number.isSafeInteger(total) || total < 0) throw new RangeError('Invalid total');
    return {list:items, page:pg, pagecount:Math.max(1, Math.ceil(total / limit)), limit, total};
  };
  const sdk = {siteKey:config.siteKey, net, local, js, proxyUrl, danmakuUrl, page, link,
    wasm:undefined,
    dialog:async () => {throw new Error('JS Dialog requires an Android UI bridge');},
    openWeb:() => {throw new Error('JS openWeb requires an Android UI bridge');},
    s2t:() => {throw new Error('Traditional Chinese conversion is unavailable');},
    t2s:() => {throw new Error('Simplified Chinese conversion is unavailable');},
    htmlQuery,
    sha256X:text => crypto.createHash('sha256').update(String(text)).digest('hex'),
    randomX:size => {
      if (!Number.isInteger(size) || size < 1 || size > 1024) return '';
      return crypto.randomBytes(size).toString('base64url');
    },
  };
  for (const name of ['joinUrl','md5X','aesX','desX','rsaX']) sdk[name] = sandbox[name];
  return {sdk, streams, close:net.close};
}

function makeReader(iterator, resources) {
  let pending = Buffer.alloc(0);
  let reading = false;
  let closed = false;
  const close = () => {
    if (closed) return false;
    closed = true;
    pending = Buffer.alloc(0);
    resources.delete(close);
    void Promise.resolve().then(() => iterator?.return?.()).catch(() => {});
    return true;
  };
  resources.add(close);
  return {close, async read(size) {
    if (closed) return null;
    if (reading) throw new Error('Stream read already pending');
    reading = true;
    try {
      while (!pending.length) {
        const next = await iterator?.next();
        if (!next || next.done || closed) {close(); return null;}
        pending = toBuffer(next.value);
      }
      const chunk = pending.subarray(0, size);
      pending = pending.subarray(chunk.length);
      return chunk;
    } catch (error) {close(); throw error;}
    finally {reading = false;}
  }};
}

module.exports = {createRuntime, jsonCopy, toBuffer};
