'use strict';
const http = require('http');
const fs = require('fs');
const path = require('path');
const crypto = require('crypto');
const {fileURLToPath} = require('url');
const {Worker, MessagePort} = require('worker_threads');
function start({report = () => {}, cacheDir = process.env.CATPAW_JS_CACHE_DIR || path.join(__dirname, '..', 'js_cache')} = {}) {
  const token = crypto.randomBytes(24).toString('hex');
  const sessions = new Map(); const pending = []; let sequence = 0; let port = 0; let stopped = false; let localFilesPaused = false;
  const danmaku = new Map();
  fs.mkdirSync(cacheDir, {recursive:true});
  function stopDanmaku(id) {
    const entry = danmaku.get(id);
    if (!entry) return;
    danmaku.delete(id);
    clearTimeout(entry.lease);
    entry.wake?.();
    entry.session?.worker.postMessage({stopDanmaku:id});
  }
  function renewDanmaku(id, entry) {
    clearTimeout(entry.lease);
    entry.lease = setTimeout(() => stopDanmaku(id), 20000);
  }
  function dispose(session, error) {
    if (sessions.get(session.key) !== session) return;
    sessions.delete(session.key);
    for (const [id, entry] of danmaku) {
      if (entry.session === session) stopDanmaku(id);
    }
    if (session.job) {
      clearTimeout(session.timer);
      session.job.reject(error);
      session.job = null;
      return session.worker.terminate();
    }
    // An idle worker can finish the source's destroy hook, with forced cleanup as a fallback.
    return new Promise(resolve => {
      const timeout = setTimeout(finish, 5000);
      function exited() {clearTimeout(timeout); resolve();}
      function finish() {
        clearTimeout(timeout);
        session.worker.terminate().then(resolve, resolve);
      }
      session.worker.once('exit', exited);
      session.worker.on('message', message => {if (message.shutdown) finish();});
      session.worker.postMessage({shutdown:true});
    });
  }
  function pump() {
    if (stopped) return;
    for (let index = 0; index < pending.length;) {
      const job = pending[index]; let session = sessions.get(job.key);
      if (session?.job) {index++; continue;}
      if (session && (session.config.api !== job.api || session.config.identity !== job.identity ||
          session.config.localVersion !== job.localVersion)) {
        void dispose(session, new Error('JS source configuration updated')).then(pump);
        return;
      }
      if (!session) {
        if (sessions.size >= 15) {
          const idle = [...sessions.values()].find(item => !item.job && !item.pinned &&
            ![...danmaku.values()].some(entry => entry.session === item));
          if (!idle) return;
          dispose(idle, new Error('JS source released'));
        }
        const worker = new Worker(path.join(__dirname, 'worker.js'), {
          workerData:{api:job.api, localSourcesDir:job.localSourcesDir, extend:job.extend, identity:job.identity, siteKey:job.siteKey,
            cacheDir:path.join(cacheDir, crypto.createHash('sha256').update(job.key).digest('hex')),
            proxyUrl:`http://127.0.0.1:${port}/proxy?source=${encodeURIComponent(job.key)}`},
          execArgv:['--experimental-vm-modules'],
        });
        session = {key:job.key, worker, job:null, config:job}; sessions.set(job.key, session);
        worker.on('message', response => {
          if (response.danmaku) {
            const entry = danmaku.get(response.danmaku);
            if (entry?.session === session) {
              entry.events = entry.events.concat(response.events).slice(-128);
              entry.wake?.();
            }
            return;
          }
          const active = session.job;
          if (!active || active.id !== response.id) {
            if (response.data?.port instanceof MessagePort) response.data.port.close();
            return;
          }
          clearTimeout(session.timer); session.job = null;
          if (!response.error && active.method === 'play') {
            for (const other of sessions.values()) other.pinned = false;
            session.pinned = true;
          }
          if (response.error) {
            if (active.method === 'init') dispose(session, new Error(response.error));
            active.reject(new Error(response.error));
          } else active.resolve(response.data);
          pump();
        });
        worker.on('error', error => {dispose(session, error); pump();});
        worker.on('exit', code => {if (sessions.get(session.key) === session) {dispose(session, new Error('JS worker exited: ' + code)); pump();}});
      }
      pending.splice(index, 1); session.job = job;
      session.config = {...job, subscription:undefined};
      if (job.subscription) {
        const entry = danmaku.get(job.subscription);
        if (!entry) {
          session.job = null;
          job.reject(new Error('Danmaku subscription stopped'));
          continue;
        }
        entry.session = session;
      }
      const initializing = job.method === 'init';
      session.timer = setTimeout(() => {
        dispose(session, new Error(initializing ? 'JS 脚本下载或初始化超时，请重试' : 'JS 站源响应超时，请重试'));
        pump();
      }, initializing ? 45000 : 30000);
      session.worker.postMessage({id:job.id, method:job.method, args:job.args, subscription:job.subscription});
    }
  }
  function call(config) {
    if (stopped) return Promise.reject(new Error('JS host stopped'));
    if (localFilesPaused) return Promise.reject(new Error('Local resources are being backed up or restored'));
    if (!config.key) return Promise.reject(new Error('Invalid JS source'));
    if (String(config.api).startsWith('file:')) {
      try {
        const directory = process.env.CATPAW_LOCAL_SOURCES_DIR;
        if (!directory) throw new Error('Local JS directory is unavailable');
        const root = fs.realpathSync(directory);
        const file = fs.realpathSync(fileURLToPath(config.api));
        if (!file.startsWith(root + path.sep) || !file.toLowerCase().endsWith('.js')) throw new Error('Invalid local JS source');
        config = {...config, localSourcesDir:root};
        const version = fs.statSync(file).mtimeMs;
        const previous = sessions.get(config.key);
        if (previous && (previous.config.api !== config.api || previous.config.localVersion !== version)) {
          return dispose(previous, new Error('Local JS source updated')).then(() => call(config));
        }
        config.localVersion = version;
      } catch (error) { return Promise.reject(error); }
    } else if (!/^https?:\/\//.test(config.api || '')) return Promise.reject(new Error('Invalid JS source'));
    const previous = sessions.get(config.key);
    if (previous && (previous.config.api !== config.api || previous.config.identity !== config.identity))
      return dispose(previous, new Error('JS source configuration updated')).then(() => call(config));
    return new Promise((resolve, reject) => {pending.push({...config, id:++sequence, resolve, reject}); pump();});
  }
  async function handleDanmaku(path, config, res) {
    const id = config.subscription;
    if (typeof id !== 'string' || !/^[0-9a-f-]{36}$/i.test(id)) throw new Error('Invalid subscription ID');
    if (path === '/danmaku/stop') {
      stopDanmaku(id);
      return {ok:true};
    }
    if (path === '/danmaku/start') {
      if (res.destroyed) return {ok:false};
      if (danmaku.has(id) || danmaku.size >= 8) throw new Error('Danmaku subscription limit reached');
      const room = config.args?.[0];
      if (typeof room !== 'string' || !room.trim() || room.length > 1024) throw new Error('Invalid danmaku room');
      const entry = {events:[], session:null};
      danmaku.set(id, entry);
      renewDanmaku(id, entry);
      res.once('close', () => { if (!res.writableEnded) stopDanmaku(id); });
      try {
        await call({...config, method:'danmaku', subscription:id, args:[room]});
        if (danmaku.get(id) !== entry) throw new Error('Danmaku subscription stopped');
        return {ok:true};
      } catch (error) {
        stopDanmaku(id);
        throw error;
      }
    }
    const entry = danmaku.get(id);
    if (!entry) return {ended:true, events:[]};
    if (entry.wake) throw new Error('Danmaku poll already active');
    renewDanmaku(id, entry);
    if (!entry.events.length) {
      await new Promise(resolve => {
        const wake = () => {
          clearTimeout(timer);
          res.removeListener('close', wake);
          entry.wake = null;
          resolve();
        };
        const timer = setTimeout(wake, 6000);
        entry.wake = wake;
        res.once('close', wake);
      });
    }
    return {ended:danmaku.get(id) !== entry, events:entry.events.splice(0)};
  }
  function replyStream(port, response) {
    return new Promise((resolve, reject) => {
      let done = false;
      function finish(error) {
        if (done) return;
        done = true;
        clearTimeout(timeout);
        response.off('drain', pull);
        port.close();
        if (error) reject(error); else resolve();
      }
      function pull() {
        timeout.refresh();
        port.postMessage('read');
      }
      const timeout = setTimeout(() => finish(new Error('JS proxy stream timed out')), 30000);
      response.once('close', () => finish());
      port.on('close', () => finish(new Error('JS proxy stream closed early')));
      port.on('message', ({chunk, error}) => {
        if (done) return;
        if (error) {finish(new Error(error)); return;}
        if (chunk === null) {response.end(); finish(); return;}
        if (response.write(chunk)) pull();
        else response.once('drain', pull);
      });
      pull();
    });
  }
  async function handler(req, res) {
    try {
      const url = new URL(req.url, 'http://127.0.0.1');
      if (url.pathname === '/proxy') {
        const key = url.searchParams.get('source'); const session = sessions.get(key);
        if (!session) throw new Error('JS proxy source was released; reopen the source');
        const config = session.config;
        let result = await call({...config, method:'proxy', args:[Object.fromEntries(url.searchParams), req.headers]});
        if (result && !Array.isArray(result) && (result.bytes instanceof Uint8Array || result.port instanceof MessagePort)) {
          try {
            res.writeHead(result.status, {'Content-Type':result.mime, ...result.headers});
            if (req.method === 'HEAD') res.end();
            else if (result.port) await replyStream(result.port, res);
            else res.end(result.bytes);
          } finally {
            result.port?.close();
          }
          return;
        }
        if (typeof result === 'string') result = JSON.parse(result);
        if (!Array.isArray(result)) throw new Error('Invalid JS proxy response');
        const [status, mime, body, headers, encoded] = result;
        const data = encoded === 1 ? Buffer.from(String(body), 'base64') : Array.isArray(body) ? Buffer.from(body) : Buffer.from(String(body ?? ''));
        res.writeHead(Number(status) || 200, {'Content-Type':mime || 'application/octet-stream', ...(typeof headers === 'string' ? JSON.parse(headers) : headers || {})}); res.end(data); return;
      }
      if (req.headers['x-catpaw-token'] !== token) {res.writeHead(403); res.end(); return;}
      if (url.pathname === '/resume-local' && req.method === 'POST') {
        localFilesPaused = false;
        res.end('{"ok":true}'); return;
      }
      if (url.pathname === '/reset-local' && req.method === 'POST') {
        localFilesPaused = true;
        const error = new Error('Local resources are being backed up or restored');
        for (const job of pending.splice(0)) job.reject(error);
        await Promise.all([...sessions.values()].map(session => dispose(session, error)));
        res.end('{"ok":true}'); return;
      }
      if (url.pathname === '/health') {res.end('{"ok":true}'); return;}
      const isDanmaku = ['/danmaku/start', '/danmaku/poll', '/danmaku/stop'].includes(url.pathname);
      if ((!isDanmaku && url.pathname !== '/rpc') || req.method !== 'POST') {res.writeHead(404); res.end(); return;}
      const chunks = []; let size = 0;
      for await (const chunk of req) {size += chunk.length; if (size > 1024 * 1024) throw new Error('RPC body too large'); chunks.push(chunk);}
      const config = JSON.parse(Buffer.concat(chunks).toString());
      if (isDanmaku) {
        const result = await handleDanmaku(url.pathname, config, res);
        if (!res.destroyed) {
          res.writeHead(200, {'Content-Type':'application/json'});
          res.end(JSON.stringify(result));
        }
        return;
      }
      delete config.subscription;
      const data = await call(config);
      res.writeHead(200, {'Content-Type':'application/json'}); res.end(JSON.stringify({data}));
    } catch (error) {
      if (res.headersSent) res.destroy();
      else {
        res.writeHead(500, {'Content-Type':'application/json'});
        res.end(JSON.stringify({error:error.message}));
      }
    }
  }
  let server;
  async function resume() {
    const previousPort = port;
    if (server) {
      const old = server; old.closeAllConnections?.();
      await new Promise(resolve => old.close(resolve));
    }
    server = http.createServer(handler); server.__catpawSilent = true;
    await new Promise((resolve, reject) => {server.once('error', reject); server.listen(previousPort, '127.0.0.1', resolve);});
    port = server.address().port;
    // A new proxy origin requires fresh workers rather than stale URLs.
    if (previousPort && previousPort !== port) {
      for (const session of [...sessions.values()]) dispose(session, new Error('JS host resumed'));
    }
    report({action:'catpawJsPort', port, token}); pump(); return port;
  }
  function close() {stopped = true; server?.close(); server?.closeAllConnections?.(); for (const id of danmaku.keys()) stopDanmaku(id); for (const job of pending.splice(0)) job.reject(new Error('JS host stopped')); for (const session of [...sessions.values()]) dispose(session, new Error('JS host stopped'));}
  const ready = resume();
  return {ready, resume, close, call, get port() {return port;}, token};
}
module.exports = {start};
