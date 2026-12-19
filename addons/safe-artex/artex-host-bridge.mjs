import dns from 'node:dns/promises';
import fs from 'node:fs';
import http from 'node:http';
import net from 'node:net';
import path from 'node:path';
import { spawn } from 'node:child_process';

const BRIDGE_DIR = process.env.ARTEX_BRIDGE_DIR;
const UI_PORT = Number(process.env.ARTEX_UI_PORT || 8787);
const BASALT_PORT = Number(process.env.ARTEX_BASALT_PORT || 11441);
const EGRESS_MODE = (process.env.ARTEX_EGRESS_MODE || 'off').toLowerCase();
const WIN_NODE = process.env.WIN_NODE_WSL || '/mnt/c/Program Files/nodejs/node.exe';
const PIPE_SCRIPT = process.env.WIN_PIPE_SCRIPT;

if (!BRIDGE_DIR) {
  console.error('ARTEX_BRIDGE_DIR is required');
  process.exit(1);
}
if (!PIPE_SCRIPT) {
  console.error('WIN_PIPE_SCRIPT is required');
  process.exit(1);
}

const basaltSock = path.join(BRIDGE_DIR, 'basalt.sock');
const webuiSock = path.join(BRIDGE_DIR, 'webui.sock');
const egressSock = path.join(BRIDGE_DIR, 'egress.sock');

for (const s of [basaltSock, egressSock]) {
  try { fs.unlinkSync(s); } catch {}
}

// Strict IPv4/IPv6 SSRF filter (blocks loopback, RFC1918 LAN, CGNAT, link-local, metadata, multicast, ULA)
function isPrivateOrForbiddenIP(ip) {
  if (!ip) return true;
  if (ip.startsWith('::ffff:')) ip = ip.slice(7);
  if (net.isIPv4(ip)) {
    const p = ip.split('.').map(Number);
    if (p[0] === 0) return true;
    if (p[0] === 10) return true;
    if (p[0] === 127) return true;
    if (p[0] === 169 && p[1] === 254) return true;
    if (p[0] === 172 && p[1] >= 16 && p[1] <= 31) return true;
    if (p[0] === 192 && p[1] === 168) return true;
    if (p[0] === 100 && p[1] >= 64 && p[1] <= 127) return true;
    if (p[0] >= 224) return true;
    return false;
  }
  const low = ip.toLowerCase();
  if (low === '::' || low === '::1') return true;
  if (low.startsWith('fc') || low.startsWith('fd')) return true;
  if (low.startsWith('fe8') || low.startsWith('fe9') || low.startsWith('fea') || low.startsWith('feb')) return true;
  if (low.startsWith('ff')) return true;
  return false;
}

async function resolvePublicHost(hostname) {
  const h = (hostname || '').replace(/^\[|\]$/g, '').trim().toLowerCase();
  if (!h || h === 'localhost' || h.endsWith('.local') || h.endsWith('.internal')) {
    throw new Error('Forbidden local hostname');
  }
  if (net.isIP(h)) {
    if (isPrivateOrForbiddenIP(h)) throw new Error(`SSRF blocked IP: ${h}`);
    return h;
  }
  const addrs = await dns.lookup(h, { all: true });
  if (!addrs.length) throw new Error('DNS lookup returned no addresses');
  for (const a of addrs) {
    if (isPrivateOrForbiddenIP(a.address)) {
      throw new Error(`SSRF blocked resolved IP: ${a.address}`);
    }
  }
  const v4 = addrs.find((a) => a.family === 4);
  return (v4 || addrs[0]).address;
}

// 1) Sandbox -> Windows local LLM backend (default 127.0.0.1:11441)
const basaltServer = net.createServer((client) => {
  const child = spawn(WIN_NODE, [PIPE_SCRIPT, String(BASALT_PORT)], {
    stdio: ['pipe', 'pipe', 'ignore'],
  });
  client.pipe(child.stdin);
  child.stdout.pipe(client);
  const cleanup = () => {
    try { child.kill(); } catch {}
    try { client.destroy(); } catch {}
  };
  client.on('error', cleanup);
  client.on('close', () => { try { child.stdin.end(); } catch {} });
  child.on('exit', () => { try { client.end(); } catch {} });
});
basaltServer.listen(basaltSock, () => {
  try { fs.chmodSync(basaltSock, 0o600); } catch {}
});

// 2) Windows/WSL browser (127.0.0.1:8787) -> Sandbox ARTEX Web UI
const uiServer = net.createServer((client) => {
  const upstream = net.createConnection(webuiSock);
  client.pipe(upstream);
  upstream.pipe(client);
  const cleanup = () => {
    try { upstream.destroy(); } catch {}
    try { client.destroy(); } catch {}
  };
  client.on('error', cleanup);
  upstream.on('error', cleanup);
});
uiServer.listen(UI_PORT, '127.0.0.1');

// 3) Optional SSRF-guarded HTTP/HTTPS egress proxy (enabled only when ARTEX_EGRESS_MODE=ssrf-proxy)
let egressServer = null;
if (EGRESS_MODE === 'ssrf-proxy') {
  egressServer = http.createServer(async (req, res) => {
    try {
      const targetUrl = new URL(req.url);
      if (targetUrl.protocol !== 'http:' && targetUrl.protocol !== 'https:') {
        res.writeHead(403, { 'Content-Type': 'text/plain' });
        return res.end('Forbidden protocol');
      }
      const port = Number(targetUrl.port || (targetUrl.protocol === 'https:' ? 443 : 80));
      if (port < 1 || port > 65535) {
        res.writeHead(400);
        return res.end('Invalid port');
      }
      const ip = await resolvePublicHost(targetUrl.hostname);
      const headers = { ...req.headers };
      delete headers['proxy-connection'];
      delete headers['proxy-authorization'];
      headers.host = targetUrl.host;

      const upReq = http.request(
        {
          host: ip,
          port,
          method: req.method,
          path: targetUrl.pathname + targetUrl.search,
          headers,
        },
        (upRes) => {
          res.writeHead(upRes.statusCode || 502, upRes.headers);
          upRes.pipe(res);
        }
      );
      upReq.on('error', (err) => {
        if (!res.headersSent) res.writeHead(502, { 'Content-Type': 'text/plain' });
        res.end('Upstream error: ' + err.message);
      });
      req.pipe(upReq);
    } catch (err) {
      res.writeHead(403, { 'Content-Type': 'text/plain' });
      res.end('Blocked by egress SSRF guard: ' + err.message);
    }
  });

  egressServer.on('connect', async (req, clientSocket, head) => {
    try {
      const m = /^(\[[^\]]+\]|[^:]+):(\d+)$/.exec(req.url || '');
      if (!m) {
        clientSocket.write('HTTP/1.1 400 Bad Request\r\n\r\n');
        return clientSocket.destroy();
      }
      const host = m[1];
      const port = Number(m[2]);
      if (port < 1 || port > 65535) {
        clientSocket.write('HTTP/1.1 400 Bad Request\r\n\r\n');
        return clientSocket.destroy();
      }
      const ip = await resolvePublicHost(host);
      const upstream = net.connect({ host: ip, port }, () => {
        clientSocket.write('HTTP/1.1 200 Connection Established\r\n\r\n');
        if (head && head.length) upstream.write(head);
        upstream.pipe(clientSocket);
        clientSocket.pipe(upstream);
      });
      const cleanup = () => {
        try { upstream.destroy(); } catch {}
        try { clientSocket.destroy(); } catch {}
      };
      upstream.on('error', () => {
        try { clientSocket.write('HTTP/1.1 502 Bad Gateway\r\n\r\n'); } catch {}
        cleanup();
      });
      clientSocket.on('error', cleanup);
    } catch (err) {
      try {
        clientSocket.write(
          `HTTP/1.1 403 Forbidden\r\nContent-Type: text/plain\r\n\r\nBlocked by egress SSRF guard: ${err.message}\n`
        );
      } catch {}
      clientSocket.destroy();
    }
  });

  egressServer.listen(egressSock, () => {
    try { fs.chmodSync(egressSock, 0o600); } catch {}
  });
}

const shutdown = () => {
  try { basaltServer.close(); } catch {}
  try { uiServer.close(); } catch {}
  if (egressServer) {
    try { egressServer.close(); } catch {}
  }
  for (const s of [basaltSock, egressSock]) {
    try { fs.unlinkSync(s); } catch {}
  }
  process.exit(0);
};
process.on('SIGINT', shutdown);
process.on('SIGTERM', shutdown);
