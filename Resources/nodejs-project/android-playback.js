// Android DanmakuController accepts a URI, not request headers. Translate only our
// episode scope query into the macOS host's existing local playback header.
'use strict';
;(() => {
  const server = require('http').Server.prototype;
  const emit = server.emit;
  server.emit = function(event, ...args) {
    if (event === 'request') {
      const request = args[0];
      try {
        const remote = request.socket.remoteAddress;
        const local = ['127.0.0.1', '::1', '::ffff:127.0.0.1'].includes(remote);
        const url = new URL(request.url, 'http://localhost');
        const id = url.searchParams.get('__ntPlayback');
        if (local && /^[0-9a-f-]{36}$/i.test(id || '')) {
          url.searchParams.delete('__ntPlayback');
          request.url = url.pathname + url.search;
          request.headers['x-catpaw-playback-id'] = id;
        }
      } catch (_) {}
    }
    return emit.call(this, event, ...args);
  };
})();
