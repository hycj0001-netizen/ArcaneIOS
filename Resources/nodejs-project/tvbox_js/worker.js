'use strict';
const {parentPort, workerData, Worker, MessageChannel} = require('worker_threads');
const vm = require('vm');
const fs = require('fs');
const path = require('path');
const crypto = require('crypto');
const {fileURLToPath} = require('url');
const {request} = require('./network');
const {createRuntime, jsonCopy, toBuffer} = require('./modern');
const io = new Worker(path.join(__dirname, 'io_worker.js'));
const hash = value => crypto.createHash('sha256').update(String(value)).digest('hex');
const root = workerData.cacheDir;
fs.mkdirSync(root, {recursive:true});
const storagePath = path.join(root, 'storage-' + hash(workerData.identity) + '.json');
let storage = {}; try {storage = JSON.parse(fs.readFileSync(storagePath, 'utf8'));} catch (_) {}
function saveStorage() {const temp = storagePath + '.tmp'; fs.writeFileSync(temp, JSON.stringify(storage)); fs.renameSync(temp, storagePath);}
function syncRequest(url, options = {}) {
  const shared = new SharedArrayBuffer(4 * 1024 * 1024 + 8);
  const state = new Int32Array(shared, 0, 2);
  io.postMessage({url, options:JSON.parse(JSON.stringify(options)), shared});
  if (Atomics.wait(state, 0, 0, (Number(options.timeout) || 10000) + 1000) === 'timed-out') throw new Error('Synchronous request timed out');
  const response = JSON.parse(Buffer.from(new Uint8Array(shared, 8, Atomics.load(state, 1))).toString());
  if (response.error) throw new Error(response.error);
  return response.result;
}
function req(url, options = {}) {
  if (options.async === true) {
    const pending = request(url, options);
    if (typeof options.complete === 'function') pending.then(options.complete);
    return pending;
  }
  return syncRequest(url, options);
}
function crypt(mode, encrypt, input, inBase64, key, iv, outBase64, kind) {
  let keyBytes = Buffer.from(key);
  const blockMode = String(mode).toLowerCase().includes('ecb') ? 'ecb' : 'cbc';
  if (kind === 'des') {const padded = Buffer.alloc(16); keyBytes.copy(padded, 0, 0, 16); keyBytes = Buffer.concat([padded, padded.subarray(0, 8)]);}
  const algorithm = kind === 'aes' ? `aes-${keyBytes.length * 8}-${blockMode}` : `des-ede3-${blockMode}`;
  const isEcb = algorithm.endsWith('-ecb');
  const cipher = encrypt ? crypto.createCipheriv(algorithm, keyBytes, isEcb ? null : Buffer.from(iv)) : crypto.createDecipheriv(algorithm, keyBytes, isEcb ? null : Buffer.from(iv));
  const output = Buffer.concat([cipher.update(Buffer.from(input, inBase64 ? 'base64' : 'utf8')), cipher.final()]);
  return output.toString(outBase64 ? 'base64' : 'utf8');
}
const sandbox = {
  console, Buffer, URL, URLSearchParams, TextEncoder, TextDecoder,
  __JS_SPIDER__:undefined,
  setTimeout, clearTimeout, setInterval, clearInterval,
  req, http:(url, options = {}) => options.async === false ? req(url, options) : request(url, options),
  _http:(url, options = {}) => options.complete ? request(url, options).then(options.complete) : req(url, options),
  joinUrl:(base, relative) => new URL(relative, base).href,
  getProxyUrl:() => workerData.proxyUrl,
  getProxy:() => workerData.proxyUrl,
  md5X:value => crypto.createHash('md5').update(String(value)).digest('hex'),
  base64Encode:value => Buffer.from(String(value)).toString('base64'),
  base64Decode:value => Buffer.from(String(value), 'base64').toString(),
  atob:value => Buffer.from(String(value), 'base64').toString('binary'),
  btoa:value => Buffer.from(String(value), 'binary').toString('base64'),
  aesX:(...args) => crypt(...args, 'aes'), desX:(...args) => crypt(...args, 'des'),
  rsaX:(mode, pub, encrypt, input, inBase64, key, outBase64) => {
    const fn = encrypt ? (pub ? crypto.publicEncrypt : crypto.privateEncrypt) : (pub ? crypto.publicDecrypt : crypto.privateDecrypt);
    return fn({key, padding:String(mode).toUpperCase().includes('OAEP') ? crypto.constants.RSA_PKCS1_OAEP_PADDING : crypto.constants.RSA_PKCS1_PADDING}, Buffer.from(input, inBase64 ? 'base64':'utf8')).toString(outBase64 ? 'base64':'utf8');
  },
  local:{get:(group,key) => storage[group]?.[key] ?? '', set:(group,key,value) => {(storage[group] ||= {})[key] = value; saveStorage();}, delete:(group,key) => {delete storage[group]?.[key]; saveStorage();}},
  _cache:{},
  getCache:key => sandbox._cache[key], setCache:(key,value) => {sandbox._cache[key]=value;}, delCache:key => {delete sandbox._cache[key];},
};
sandbox.globalThis = sandbox; sandbox.global = sandbox; sandbox.window = sandbox; sandbox.self = sandbox;
const context = vm.createContext(sandbox);
const modules = new Map(); const texts = new Map();
let htmlQuery;
function resolve(specifier, base) {
  if (specifier === 'catvod') return specifier;
  if (specifier.startsWith('assets://') || specifier.startsWith('lib/')) return specifier;
  return new URL(specifier, base).href;
}
async function source(url) {
  if (url.startsWith('assets://') || url.startsWith('lib/')) {
    const name = url.startsWith('lib/') ? url.slice(4) : url.replace(/^assets:\/\/js\/(?:lib|vendor)\//, '');
    if (path.basename(name) !== name || !name.endsWith('.js')) throw new Error('Unsupported built-in module: ' + url);
    return fs.readFileSync(path.join(__dirname, 'lib', name), 'utf8');
  }
  if (url.startsWith('file:')) {
    if (!workerData.localSourcesDir) throw new Error('Local module access is unavailable');
    const root = fs.realpathSync(workerData.localSourcesDir);
    const filename = fs.realpathSync(fileURLToPath(url));
    if (!filename.startsWith(root + path.sep) || !filename.toLowerCase().endsWith('.js')) throw new Error('Local module is outside the imported scripts directory');
    if (fs.statSync(filename).size > 8 * 1024 * 1024) throw new Error('Local module exceeds 8 MB');
    return fs.readFileSync(filename, 'utf8');
  }
  if (!/^https?:\/\//.test(url)) throw new Error('Unsupported module URL: ' + url);
  const filename = path.join(root, hash(url) + '.js');
  if (fs.existsSync(filename)) return fs.readFileSync(filename, 'utf8');
  const result = await request(url, {timeout:35000});
  if (result.code < 200 || result.code >= 300) throw new Error('Module HTTP ' + result.code + ': ' + url);
  fs.writeFileSync(filename + '.tmp', result.content); fs.renameSync(filename + '.tmp', filename);
  return result.content;
}
async function moduleFor(url) {
  if (modules.has(url)) return modules.get(url);
  const pending = (async () => {
    if (url === 'catvod') return modernModule();
    const text = await source(url); texts.set(url, text);
    return new vm.SourceTextModule(text, {context, identifier:url,
      initializeImportMeta:meta => {meta.url=url;},
      importModuleDynamically:async (specifier, ref) => {
        const dependency = await moduleFor(resolve(specifier, ref.identifier));
        if (dependency.status === 'unlinked') await dependency.link(linker);
        if (dependency.status === 'linked') await dependency.evaluate({timeout:5000});
        return dependency;
      },
    });
  })();
  modules.set(url, pending);
  return pending;
}
async function linker(specifier, reference) {return moduleFor(resolve(specifier, reference.identifier));}
let spider;
let initPromise;
let modern = false;
let runtime;
const modernMethods = {
  home:'homeContent', homeVod:'homeVideoContent', category:'categoryContent',
  detail:'detailContent', search:'searchContent', play:'playerContent', live:'liveContent',
  sniffer:'manualVideoCheck', isVideo:'isVideoFormat',
};

function modernModule() {
  runtime ??= createRuntime({
    config:workerData, sandbox, htmlQuery, storagePath:path.join(root, 'catvod-storage.json'),
    createBuffer:vm.runInContext('(bytes) => new Uint8Array(bytes).buffer', context),
  });
  // Class and methods are created inside the crawler realm, including instanceof checks.
  context.__catpawSdk = runtime.sdk;
  const names = Object.keys(runtime.sdk);
  return new vm.SourceTextModule(`
    const sdk = globalThis.__catpawSdk;
    delete globalThis.__catpawSdk;
    export const {${names.join(',')}} = sdk;
    export class Spider {
      constructor() {
        Object.assign(this, {siteKey:sdk.siteKey, net, local, js, dialog, wasm});
        const bound = new Set(['constructor']);
        for (let proto = Object.getPrototypeOf(this); proto && proto !== Object.prototype; proto = Object.getPrototypeOf(proto)) {
          for (const [name, descriptor] of Object.entries(Object.getOwnPropertyDescriptors(proto))) {
            if (bound.has(name)) continue;
            bound.add(name);
            if (typeof descriptor.value === 'function') Object.defineProperty(this, name, {
              value:descriptor.value.bind(this), writable:true, configurable:true,
            });
          }
        }
      }
      init() {}
      homeContent() {return {class:[]};}
      homeVideoContent() {return {list:[]};}
      categoryContent() {return {list:[]};}
      detailContent() {return {list:[]};}
      searchContent() {return {list:[]};}
      playerContent() {return {};}
      liveContent() {return '';}
      manualVideoCheck() {return false;}
      isVideoFormat() {return false;}
      action() {return {};}
      proxy() {return [404, 'text/plain', ''];}
      danmaku() {throw new Error('Spider does not support live danmaku');}
      destroy() {}
      proxyUrl(params, local) {return proxyUrl(params, local);}
      danmakuUrl(id) {return danmakuUrl(id);}
      link(name, target) {return link(name, target);}
      page(...args) {return page(...args);}
      log(message) {console.log(message);}
    }
  `, {context, identifier:'catvod'});
}

async function initialize() {
  if (typeof vm.SourceTextModule !== 'function') throw new Error('JS runtime requires --experimental-vm-modules');
  const htmlModule = await moduleFor('assets://js/lib/cheerio.min.js');
  await htmlModule.link(linker); await htmlModule.evaluate({timeout:5000});
  const cheerio = htmlModule.namespace.default;
  htmlQuery = (html, plan) => {
    if (typeof html !== 'string' || html.length > 2 * 1024 * 1024 ||
        !plan?.queries || Array.isArray(plan.queries) || JSON.stringify(plan).length > 16384)
      throw new TypeError('Invalid HTML query');
    const queries = Object.entries(plan.queries);
    if (!queries.length || queries.length > 16) throw new RangeError('Expected 1..16 queries');
    const $ = cheerio.load(html);
    const result = Object.fromEntries(queries.map(([name, query]) => {
      const fields = Object.entries(query.fields ?? {});
      const limit = query.maxRows ?? 1024;
      if (!Number.isInteger(limit) || limit < 1 || limit > 1024 || !fields.length || fields.length > 32)
        throw new RangeError('Invalid HTML query options');
      const matched = $(query.selector).toArray();
      if (matched.length > limit) throw new RangeError('HTML query exceeds maxRows: ' + name);
      const rows = matched.map(row => Object.fromEntries(fields.map(([key, field]) => {
        const nodes = field.selector == null ? [row] : $(row).find(field.selector).toArray();
        const value = node => field.attribute == null ? $(node).text() : $(node).attr(field.attribute) ?? null;
        return [key, field.all ? nodes.map(value) : nodes.length ? value(nodes[0]) : null];
      })));
      return [name, rows];
    }));
    if (JSON.stringify(result).length > 1024 * 1024) throw new RangeError('HTML query output too large');
    return result;
  };
  const select = (html, expression) => {
    const $ = cheerio.load(String(html || ''));
    let nodes = $.root();
    for (const selector of expression.split('&&').filter(Boolean)) nodes = nodes.find(selector);
    return {$, nodes};
  };
  sandbox.pdfa = (html, expression) => {const {$, nodes} = select(html, expression); return nodes.toArray().map(node => $.html(node));};
  sandbox.pdfh = (html, expression) => {
    const parts = expression.split('&&'); const attribute = parts.pop();
    const {nodes} = select(html, parts.join('&&'));
    if (attribute === 'Text') return nodes.text();
    if (attribute === 'Html') return nodes.html() || '';
    return nodes.first().attr(attribute) || '';
  };
  sandbox.pd = (html, expression, base) => {const value = sandbox.pdfh(html, expression); if (!value || /^(data:|javascript:|magnet:)/.test(value)) return value; try {return new URL(value, base).href;} catch (_) {return value;}};
  const main = await moduleFor(workerData.api);
  await main.link(linker);
  await main.evaluate({timeout:5000});
  const namespace = main.namespace;
  const sdk = runtime && await moduleFor('catvod');
  if (sdk && typeof namespace.default === 'function' && namespace.default.prototype instanceof sdk.namespace.Spider) {
    modern = true;
    sandbox.__catpawClass = namespace.default;
    try {spider = vm.runInContext('new __catpawClass()', context, {timeout:5000});}
    finally {delete sandbox.__catpawClass;}
    const ext = workerData.extend ?? '';
    await spider.init(typeof ext === 'string' ? ext : JSON.stringify(ext));
    return;
  }
  const isCat = typeof namespace.__jsEvalReturn === 'function';
  spider = isCat ? namespace.__jsEvalReturn() : namespace.default;
  if (typeof spider === 'function') spider = spider();
  spider ||= sandbox.__JS_SPIDER__;
  if (!spider) throw new Error('JS must export default or __jsEvalReturn');
  let ext = workerData.extend || '';
  try {if (typeof ext === 'string' && ext.trim().startsWith('{')) ext = JSON.parse(ext);} catch (_) {}
  if (isCat) {sandbox.req = sandbox.http; ext = {stype:3, skey:workerData.siteKey, ext};}
  if (typeof spider.init === 'function') await spider.init(ext);
}
let queue = Promise.resolve();
const subscriptions = new Map();

function stopDanmaku(id) {
  const entry = subscriptions.get(id);
  if (!entry) return;
  subscriptions.delete(id);
  clearTimeout(entry.flush);
  entry.controller.abort();
  if (entry.stop) return Promise.resolve().then(entry.stop).catch(() => {});
}

// A source implements danmaku(id, emit, {connect, signal}) and returns a cleanup function.
function danmakuArguments(job, entry) {
  const signal = entry.controller.signal;
  function emit(event) {
    if (signal.aborted || !event || typeof event !== 'object') return;
    const {text, color, type, size, state} = event;
    let item;
    if (typeof text === 'string' && text.trim()) {
      item = {text:text.slice(0, 4096)};
      if (Number.isInteger(color) && color >= 0 && color <= 0xffffff) item.color = color;
      if (['scroll', 'top', 'bottom'].includes(type)) item.type = type;
      if (Number.isFinite(size) && size > 0 && size <= 96) item.size = size;
    } else if (['ready', 'retrying', 'error'].includes(state)) {
      item = {state};
    } else {
      return;
    }
    if (entry.events.length === 128) entry.events.shift();
    entry.events.push(item);
    entry.flush ??= setTimeout(() => {
      entry.flush = null;
      if (!signal.aborted) parentPort.postMessage({danmaku:job.subscription, events:entry.events.splice(0)});
    }, 50);
  }
  function connect(url, {headers, protocols} = {}) {
    if (signal.aborted) throw new Error('Danmaku subscription stopped');
    const target = new URL(url);
    if (target.protocol !== 'wss:' || target.username || target.password) throw new Error('Expected a WSS URL');
    if (entry.sockets.size >= 4) throw new Error('Danmaku socket limit reached');
    const socket = new WebSocket(target, {headers, protocols:protocols ?? []});
    socket.binaryType = 'arraybuffer';
    entry.sockets.add(socket);
    const close = () => socket.close();
    const timeout = setTimeout(close, 15000);
    signal.addEventListener('abort', close, {once:true});
    socket.addEventListener('open', () => clearTimeout(timeout), {once:true});
    socket.addEventListener('close', () => {
      clearTimeout(timeout);
      signal.removeEventListener('abort', close);
      entry.sockets.delete(socket);
    }, {once:true});
    return socket;
  }
  return [job.args[0], emit, {connect, signal}];
}

function modernArguments(method, args) {
  if (method === 'detail') return [Array.isArray(args[1]) ? args[1] : Array.isArray(args[0]) ? args[0] : args[0] == null ? [] : [args[0]]];
  if (method === 'proxy') {
    const params = {...args[0]};
    for (const [key, value] of Object.entries(args[1] || {})) params[key] = Array.isArray(value) ? value.join(', ') : String(value);
    // Preserve the selected route identity instead of trusting forwarded headers.
    for (const name of ['source','siteKey','do']) {
      if (Object.hasOwn(args[0], name)) params[name] = args[0][name];
      else delete params[name];
    }
    return [params];
  }
  if (method === 'search') return [args[0], args[1], args[2] ?? '1'];
  if (method === 'play') return [args[0], args[1], args[3] ?? args[2] ?? []];
  return args;
}

function sendModernProxy(id, result) {
  if (!Array.isArray(result) || result.length < 3) throw new TypeError('Invalid proxy response');
  const [status, mime, body, rawHeaders] = result;
  if (!Number.isInteger(status) || status < 200 || status > 599 || typeof mime !== 'string' ||
      !mime || /[\r\n]/.test(mime)) throw new TypeError('Invalid proxy status or MIME');
  const headers = Object.fromEntries(Object.entries(rawHeaders ?? {}).filter(([key]) =>
    !['content-length','transfer-encoding','connection'].includes(key.toLowerCase())).map(([key, value]) => {
      if (typeof value !== 'string' && !(Array.isArray(value) && value.every(item => typeof item === 'string')))
        throw new TypeError('Invalid proxy header value');
      return [key, Array.isArray(value) ? value.join(', ') : value];
    }));
  const reader = body && typeof body === 'object' ? runtime.streams.get(body) : null;
  if (reader) {
    runtime.streams.delete(body);
    const {port1, port2} = new MessageChannel();
    port1.on('close', reader.close);
    port1.on('message', async () => {
      try {
        const chunk = await reader.read(65536);
        port1.postMessage({chunk});
        if (chunk === null) port1.close();
      } catch {
        port1.postMessage({error:'JS proxy stream failed'});
        port1.close();
      }
    });
    parentPort.postMessage({id, data:{status, mime, headers, port:port2}}, [port2]);
    return;
  }
  let bytes;
  if (body == null || typeof body === 'string') bytes = Buffer.from(body ?? '', 'utf8');
  else if (Array.isArray(body)) {
    if (!body.every(byte => Number.isInteger(byte) && byte >= 0 && byte <= 255)) throw new TypeError('Invalid proxy bytes');
    bytes = Buffer.from(body);
  } else bytes = toBuffer(body);
  parentPort.postMessage({id, data:{status, mime, headers, bytes}});
}

parentPort.on('message', job => {
  if (job.shutdown) {
    runtime?.close();
    Promise.allSettled([...subscriptions.keys()].map(stopDanmaku))
      .then(() => spider?.destroy?.()).catch(() => {})
      .finally(() => parentPort.postMessage({shutdown:true}));
    return;
  }
  if (job.stopDanmaku) {
    stopDanmaku(job.stopDanmaku);
    return;
  }
  const entry = job.subscription ? {controller:new AbortController(), sockets:new Set(), events:[]} : null;
  if (entry) subscriptions.set(job.subscription, entry);
  queue = queue.catch(() => {}).then(async () => {
    try {
      await (initPromise ||= initialize());
      if (job.method === 'init') {parentPort.postMessage({id:job.id, data:''}); return;}
      const fn = spider[modern ? modernMethods[job.method] ?? job.method : job.method];
      if (typeof fn !== 'function') throw new Error('JS method not supported: ' + job.method);
      if (entry?.controller.signal.aborted) throw new Error('Danmaku subscription stopped');
      const rawArgs = job.args || [];
      const args = entry ? danmakuArguments(job, entry).slice(0, modern ? 2 : 3) :
        modern ? modernArguments(job.method, rawArgs) : ['detail','proxy'].includes(job.method) ? rawArgs.slice(0, 1) :
          job.method === 'play' ? rawArgs.slice(0, 3) : rawArgs;
      sandbox.__catpawCall = () => fn.apply(spider, args);
      let data;
      try {
        data = await vm.runInContext('__catpawCall()', context, {timeout:30000});
      } finally {
        delete sandbox.__catpawCall;
      }
      if (entry) {
        if (typeof data !== 'function') throw new Error('danmaku must return a cleanup function');
        if (entry.controller.signal.aborted) {
          Promise.resolve().then(data).catch(() => {});
        } else {
          entry.stop = data;
        }
        parentPort.postMessage({id:job.id, data:true});
        return;
      }
      if (modern && job.method === 'proxy') {sendModernProxy(job.id, data); return;}
      if (modern && !['manualVideoCheck','isVideoFormat','sniffer','isVideo'].includes(job.method) &&
          !(job.method === 'live' && typeof data === 'string')) {
        if (!data || typeof data !== 'object') throw new TypeError('Spider data must be an object or array');
        data = jsonCopy(data);
      }
      let decoded = data;
      if (typeof data === 'string' && data.trim().startsWith('{')) {try {decoded = JSON.parse(data);} catch (_) {}}
      if (decoded?.msg && !decoded.list && !decoded.class && !decoded.url) throw new Error(String(decoded.msg));
      parentPort.postMessage({id:job.id, data});
    } catch (error) {
      if (entry) stopDanmaku(job.subscription);
      parentPort.postMessage({id:job.id, error:entry ? 'Danmaku subscription could not start' : error.stack || error.message});
    }
  });
});
