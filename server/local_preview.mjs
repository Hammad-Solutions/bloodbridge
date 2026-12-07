import { createServer } from 'node:http';
import { readFile } from 'node:fs/promises';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const root = fileURLToPath(new URL('../', import.meta.url));
const build = path.join(root, 'build');
const web = path.resolve(build, process.env.BLOODBRIDGE_WEB_BUILD ?? 'web');
if (!web.startsWith(build + path.sep)) throw new Error('Preview build must be inside build/.');

const port = Number(process.env.BLOODLINE_PREVIEW_PORT ?? 7341);
const mime = {
  '.html': 'text/html; charset=utf-8',
  '.js': 'text/javascript; charset=utf-8',
  '.json': 'application/json',
  '.mjs': 'text/javascript; charset=utf-8',
  '.otf': 'font/otf',
  '.png': 'image/png',
  '.ttf': 'font/ttf',
  '.wasm': 'application/wasm',
};

createServer(async (request, response) => {
  const secureHeaders = {
    'Cache-Control': 'no-cache',
    'X-Content-Type-Options': 'nosniff',
    'Referrer-Policy': 'strict-origin-when-cross-origin',
    'Permissions-Policy': 'geolocation=(self), camera=(), microphone=()',
    'Content-Security-Policy': "frame-ancestors 'none'; base-uri 'self'; object-src 'none'",
  };
  const send = (status, data) => {
    response.writeHead(status, secureHeaders);
    response.end(data);
  };
  if (!['127.0.0.1:' + port, 'localhost:' + port].includes(request.headers.host)) {
    return send(403, 'Use the local preview address.');
  }
  if (request.method !== 'GET' && request.method !== 'HEAD') {
    return send(405, 'Method not allowed.');
  }
  try {
    const { pathname } = new URL(request.url, 'http://' + request.headers.host);
    const file = path.resolve(web, '.' + (pathname === '/' ? '/index.html' : decodeURIComponent(pathname)));
    if (!file.startsWith(web + path.sep)) return send(404, 'File not found.');
    const bytes = await readFile(file);
    response.writeHead(200, { ...secureHeaders, 'Content-Type': mime[path.extname(file)] ?? 'application/octet-stream' });
    response.end(request.method === 'HEAD' ? undefined : bytes);
  } catch (error) {
    if (error.code === 'ENOENT' || error.code === 'EISDIR') return send(404, 'File not found.');
    if (error instanceof URIError) return send(400, 'Invalid URL.');
    send(500, 'The preview could not serve this file.');
  }
}).listen(port, '127.0.0.1', () => console.log('BloodBridge preview at http://127.0.0.1:' + port + '/'));
