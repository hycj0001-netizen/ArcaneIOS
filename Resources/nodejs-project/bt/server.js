'use strict';
// BitTorrent transport for all native platforms; media decoding stays in Flutter.
const http = require('http');
const fs = require('fs');
const path = require('path');
const os = require('os');
const crypto = require('crypto');
const VIDEO = /\.(mp4|mkv|webm|avi|mov|m4v|ts|m2ts|mpg|mpeg|flv|wmv|rmvb)$/i;
const TYPES = {mp4:'video/mp4', m4v:'video/mp4', webm:'video/webm', mkv:'video/x-matroska', mov:'video/quicktime', ts:'video/mp2t'};

// Fallback discovery for bare info-hash magnets (ngosang/trackerslist).
const FALLBACK_TRACKERS = [
    'udp://tracker.opentrackr.org:1337/announce',
    'udp://open.stealth.si:80/announce',
    'udp://open.demonii.com:1337/announce',
    'https://tracker.nekomi.cn:443/announce',
    'https://tr.nyacat.pw:443/announce',
    'https://tracker.pmman.tech:443/announce',
];

function start({report = () => {}, clientOptions = {}, metadataTimeout = 90000, resolveProviders, resolveMetadata, thunder} = {}) {
    let verifyMetadata;
    if (resolveProviders === undefined || resolveMetadata === undefined) {
        let modulePath;
        try { modulePath = require.resolve('./thunder.cjs'); }
        catch (error) { if (error.code !== 'MODULE_NOT_FOUND') throw error; }
        // Load outside the missing-file catch: internal dependency failures
        // and module initialization errors must never be silently ignored.
        if (modulePath) {
            const legacy = require('./thunder.cjs');
            verifyMetadata = legacy.verifyTorrentMetadata;
            if (resolveProviders === undefined) resolveProviders = legacy.resolveProviders;
            if (resolveMetadata === undefined) resolveMetadata = legacy.resolveMetadata;
        }
    }
    const providerConfig = thunder === undefined && process.env.CATPAW_THUNDER_CONFIG
        ? JSON.parse(process.env.CATPAW_THUNDER_CONFIG) : thunder;
    const token = crypto.randomBytes(24).toString('hex');
    const sessions = new Map();
    const cancelled = new Set();
    const cleanup = new Set();
    function closeProvider(provider) {
        const task = Promise.resolve().then(() => provider.close?.()).catch(() => {});
        cleanup.add(task); task.finally(() => cleanup.delete(task));
        return task;
    }
    function attachProviders(s) {
        if (typeof resolveProviders !== 'function') return;
        const torrent = s.torrent;
        s.providerTask = Promise.resolve().then(() => resolveProviders({infoHash:torrent.infoHash,
            torrentFile:torrent.torrentFile ? Buffer.from(torrent.torrentFile) : undefined,
            files:torrent.files.map((file,index)=>({index,path:file.path,length:file.length,offset:file.offset}))},
            {signal:s.providerControl.signal,config:providerConfig})).then(async providers => {
            if (!Array.isArray(providers)) throw new Error('invalid provider result');
            for (const provider of providers) {
                if (s.providerControl.signal.aborted) {await closeProvider(provider); continue;}
                s.providers.add(provider);
                torrent.addWebSeed(provider.url);
            }
        }).catch(() => {s.providerError = true;});
    }
    let baseUrl;
    function json(res, code, data) {
        if (res.destroyed || res.writableEnded) return;
        res.writeHead(code, {'Content-Type':'application/json; charset=utf-8', 'Cache-Control':'no-store'});
        res.end(JSON.stringify(data));
    }
    async function remove(id) {
        cancelled.add(id);
        if (cancelled.size > 1000) cancelled.delete(cancelled.values().next().value);
        const s = sessions.get(id);
        if (!s) return;
        sessions.delete(id);
        s.providerControl.abort(new Error('session closed'));
        s.metadataControl.abort(new Error('session closed'));
        const closing = [...s.providers].map(closeProvider);
        s.cancel(new Error('已取消磁力解析'));
        for (const stream of s.streams) stream.destroy();
        await new Promise(resolve => s.client.destroy(resolve));
        await fs.promises.rm(s.folder, {recursive:true, force:true});
        await Promise.all(closing);
    }
    function status(s) {
        const t = s.torrent;
        return {name:t.name || '', ready:s.ready, elapsedSeconds:Math.floor((Date.now()-s.started)/1000),
            dhtNodes:s.client.dht ? s.client.dht.toJSON().nodes.length : 0,
            candidates:Object.keys(t._peers || {}).length, peers:t.numPeers || 0, downloadSpeed:t.downloadSpeed || 0,
            downloaded:t.downloaded || 0, progress:t.progress || 0, error:s.error || null,
            thunder:[...s.providers].map(provider=>provider.diagnostics).filter(Boolean),
            files: s.ready ? t.files.map((f,index) => ({index,name:f.name,length:f.length}))
                .filter(f => VIDEO.test(f.name)) : []};
    }
    async function create(id, magnet) {
        if (cancelled.has(id)) throw new Error('磁力任务已取消');
        if (sessions.has(id) || sessions.size >= 2) throw new Error('已有磁力任务，请先关闭当前任务');
        const WebTorrent = require('./vendor.cjs').default;
        const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'catpaw-bt-'));
        let client;
        try {
            client = new WebTorrent({utp:false, lsd:false, natUpnp:false, natPmp:false,
                tracker:{wrtc:false}, maxConns:40, ...clientOptions});
        } catch (e) {
            await fs.promises.rm(folder, {recursive:true, force:true});
            throw e;
        }
        // host.js observes listening servers to discover the subscription engine.
        // A BT peer listener must never be mistaken for that engine's HTTP port.
        if (client._connPool && client._connPool.tcpServer) client._connPool.tcpServer.__catpawSilent = true;
        const s = {client, folder, started:Date.now(), streams:new Set(), ready:false, cancel:()=>{},
            providerControl:new AbortController(),metadataControl:new AbortController(),providers:new Set()};
        sessions.set(id,s);
        await new Promise((resolve,reject) => {
            const timer = setTimeout(() => done(new Error('获取种子信息超时：未能从节点获取视频列表，请检查网络或稍后重试')), metadataTimeout);
            const done = (error) => {clearTimeout(timer); s.metadataControl.abort(error || new Error('metadata ready')); error ? reject(error) : resolve();};
            s.cancel = done;
            client.on('error', error => {s.error = error.message; done(error);});
            const hasTrackers = new URL(magnet).searchParams.has('tr');
            s.torrent = client.add(magnet, {path:folder, deselect:true, destroyStoreOnDestroy:true,
                ...(hasTrackers ? {} : {announce:FALLBACK_TRACKERS})}, torrent => {
                s.ready = true;
                if (!torrent.files.some(f => VIDEO.test(f.name))) return done(new Error('种子中没有支持的视频文件'));
                attachProviders(s);
                done();
            });
            s.torrent.on('error', error => {s.error = error.message; done(error);});
            if (typeof resolveMetadata === 'function') {
                const fetchMetadata = () => {
                    s.metadataTask = Promise.resolve().then(() => resolveMetadata(s.torrent.infoHash,
                        {signal:s.metadataControl.signal,config:providerConfig})).then(async bytes => {
                        if (!bytes || s.metadataControl.signal.aborted || sessions.get(id)!==s || s.torrent.destroyed || s.torrent.metadata) return;
                        // _onMetadata does NOT enforce the original infohash.
                        // Independently verify even injected resolver outputs.
                        if (!Buffer.isBuffer(bytes)) throw new Error('metadata resolver must return torrent bytes');
                        if (typeof verifyMetadata !== 'function') {
                            verifyMetadata = require('./thunder.cjs').verifyTorrentMetadata;
                        }
                        if (typeof verifyMetadata !== 'function') throw new Error('metadata verifier unavailable');
                        verifyMetadata(bytes,s.torrent.infoHash);
                        await s.torrent._onMetadata(bytes);
                    }).catch(() => {s.metadataProviderError = true;});
                };
                if (s.torrent.infoHash) fetchMetadata();
                else s.torrent.once('infoHash',fetchMetadata);
            }
        });
        return s;
    }
    async function prepare(s, file) {
        // Start after the first verified piece; tail/index data is prefetched
        // in the background so a slow tail peer cannot block the first frame.
        const ranges = [[0, Math.min(file.length, 256 * 1024) - 1]];

        const streams = [];
        let timer;
        try {
            await Promise.race([
                Promise.all(ranges.map(([start,end]) => new Promise((resolve,reject) => {
                    const stream = file.createReadStream({start,end});
                    streams.push(stream); s.streams.add(stream);
                    stream.on('error',reject);
                    stream.on('end',resolve);
                    stream.on('close',() => reject(new Error('磁力缓冲已取消')));
                    stream.resume();
                }))),
                new Promise((_,reject) => {timer=setTimeout(() => reject(new Error('磁力预缓冲超时：节点传输过慢或所需分片不可用，请稍后重试')),90000);}),
            ]);
            if (!s.tailFiles) s.tailFiles=new Set();
            if (file.length>2*1024*1024 && !s.tailFiles.has(file)) {
                s.tailFiles.add(file);
                // Detached only from the prepare response; still owned by the
                // session and destroyed on exit. Stream errors are consumed.
                const tail=file.createReadStream({priority:0,start:Math.max(0,file.length-512*1024),end:file.length-1});
                s.streams.add(tail);
                tail.on('error',()=>{});
                tail.on('close',()=>s.streams.delete(tail));
                tail.resume();
            }
            return {ready:true, ...status(s)};
        } finally {
            clearTimeout(timer);
            for (const stream of streams) {stream.destroy(); s.streams.delete(stream);}
        }
    }
    async function body(req) {
        let text = '';
        for await (const chunk of req) {
            text += chunk;
            if (text.length > 32768) throw new Error('磁力链接过长');
        }
        return JSON.parse(text || '{}');
    }
    const server = http.createServer(async (req,res) => {
        let id;
        try {
            const url = new URL(req.url, 'http://127.0.0.1');
            const parts = url.pathname.split('/').filter(Boolean);
            if (parts[0] !== token) return json(res,403,{error:'无效访问凭证'});
            if (parts[1] !== 'sessions' || !/^[a-zA-Z0-9-]{8,80}$/.test(parts[2] || '')) return json(res,404,{error:'未知请求'});
            id = parts[2];
            if (req.method === 'POST' && parts.length === 3) {
                const data = await body(req);
                const magnet = String(data.magnet || '').trim();
                if (!/^magnet:\?/i.test(magnet) || !/[?&]xt=urn:btih:([a-f0-9]{40}|[a-z2-7]{32})(?:&|$)/i.test(magnet)) {
                    return json(res,400,{error:'请输入包含有效 BT 哈希的 magnet 链接'});
                }
                res.on('close', () => {if (!res.writableEnded) remove(id).catch(()=>{});});
                const s = await create(id, 'magnet:?' + magnet.slice(8));
                return json(res,200,status(s));
            }
            if (req.method === 'DELETE' && parts.length === 3) {
                await remove(id);
                return json(res,200,{ok:true});
            }
            const s = sessions.get(id);
            if (!s) return json(res,404,{error:'磁力任务已结束'});
            if (req.method === 'GET' && parts.length === 3) return json(res,200,status(s));
            // Private range providers enter as BEP19 web seeds. WebTorrent
            // verifies complete pieces against torrent hashes before playback.
            if (req.method === 'POST' && parts.length === 4 && parts[3] === 'webseeds') {
                if (!s.ready) return json(res,409,{error:'请先等待种子元数据就绪'});
                const data = await body(req);
                let source;
                try { source = new URL(String(data.url || '')); }
                catch { return json(res,400,{error:'无效的文件数据源地址'}); }
                if (!['http:','https:'].includes(source.protocol) || source.username || source.password || source.hash) {
                    return json(res,400,{error:'文件数据源必须使用 HTTP 或 HTTPS'});
                }
                // Preserve the path string: multi-file BEP19 appends file.path.
                const seed = source.href;
                if (!s.webseeds) s.webseeds = new Set();
                if (!s.webseeds.has(seed)) {s.torrent.addWebSeed(seed); s.webseeds.add(seed);}
                return json(res,200,{ok:true});
            }
            const buffering = req.method === 'POST' && parts[5] === 'prepare' && parts.length === 6;
            if ((!buffering && !['GET','HEAD'].includes(req.method)) || parts[3] !== 'files' || !/^\d+$/.test(parts[4] || '') || !s.ready) return json(res,404,{error:'未知视频'});
            const file = s.torrent.files[Number(parts[4])];
            if (!file || !VIDEO.test(file.name)) return json(res,404,{error:'未知视频'});
            if (buffering) return json(res,200,await prepare(s,file));
            const length = file.length;
            let from = 0, to = length - 1;
            const range = req.headers.range;
            if (range) {
                const match = /^bytes=(\d*)-(\d*)$/.exec(range);
                if (!match || (!match[1] && !match[2])) {res.writeHead(416,{'Content-Range':`bytes */${length}`}); return res.end();}
                if (!match[1]) from = Math.max(0,length - Number(match[2]));
                else {from = Number(match[1]); if (match[2]) to = Math.min(to,Number(match[2]));}
                if (!Number.isSafeInteger(from) || !Number.isSafeInteger(to) || from > to || from >= length) {
                    res.writeHead(416,{'Content-Range':`bytes */${length}`}); return res.end();
                }
            }
            const headers = {'Accept-Ranges':'bytes', 'Content-Length':to-from+1,
                'Content-Type':TYPES[path.extname(file.name).slice(1).toLowerCase()] || 'application/octet-stream'};
            if (range) headers['Content-Range'] = `bytes ${from}-${to}/${length}`;
            res.writeHead(range ? 206 : 200,headers);
            res.flushHeaders();
            if (req.method === 'HEAD') return res.end();
            // WebTorrent prioritizes pieces required by each read stream, including seeks.
            const stream = file.createReadStream({start:from,end:to});
            s.streams.add(stream);
            res.on('close', () => {stream.destroy(); s.streams.delete(stream);});
            stream.on('error', () => res.destroy());
            stream.pipe(res);
        } catch (error) {
            // Do not delay the error response behind network/store teardown.
            if (!res.headersSent) json(res,500,{error:error.message}); else res.destroy();
            if (req.method === 'POST' && id && req.url.split('?')[0].split('/').filter(Boolean).length === 3) remove(id).catch(()=>{});
        }
    });
    server.__catpawSilent = true;
    const ready = new Promise((resolve,reject) => {
        server.once('error',reject);
        server.listen(0,'127.0.0.1', () => {
            baseUrl = `http://127.0.0.1:${server.address().port}/${token}`;
            report({action:'catpawBtPort',baseUrl});
            resolve(baseUrl);
        });
    });
    return {ready, sessions, stop:async () => {await Promise.all([...sessions.keys()].map(remove));},
        close:async () => {await Promise.all([...sessions.keys()].map(remove)); await Promise.all([...cleanup]); await new Promise(resolve=>server.close(resolve));}};
}
module.exports = {start, FALLBACK_TRACKERS};
