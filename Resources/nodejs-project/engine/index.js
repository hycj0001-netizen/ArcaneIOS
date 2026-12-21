'use strict';
// Only publishes host readiness. Actual TVBox JS runs in the copied, authenticated worker host.
const http = require('http');
let server;
exports.start = async () => {
  server = http.createServer((request, response) => {
    response.writeHead(request.url === '/check' ? 200 : 404, {'Content-Type': 'application/json'});
    response.end(request.url === '/check' ? '{"run":true}' : '{}');
  });
  await new Promise((resolve, reject) => {
    server.once('error', reject);
    server.listen(0, '127.0.0.1', resolve);
  });
};
exports.stop = () => new Promise(resolve => {
  if (!server) return resolve();
  server.closeAllConnections?.();
  server.close(resolve);
});
