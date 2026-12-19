import fs from 'node:fs';
import net from 'node:net';

const BASALT_SOCK = '/run/artex-bridge/basalt.sock';
const WEBUI_SOCK = '/run/artex-bridge/webui.sock';
const EGRESS_SOCK = '/run/artex-bridge/egress.sock';
const BASALT_PORT = Number(process.env.ARTEX_BASALT_PORT || 11441);
const UI_PORT = Number(process.env.ARTEX_UI_PORT || 8787);
const EGRESS_PORT = Number(process.env.ARTEX_EGRESS_PORT || 8899);
const EGRESS_MODE = (process.env.ARTEX_EGRESS_MODE || 'off').toLowerCase();

try { fs.unlinkSync(WEBUI_SOCK); } catch {}

function pipeSocket(client, connectTarget) {
  const upstream = net.createConnection(connectTarget);
  client.pipe(upstream);
  upstream.pipe(client);
  const cleanup = () => {
    try { upstream.destroy(); } catch {}
    try { client.destroy(); } catch {}
  };
  client.on('error', cleanup);
  upstream.on('error', cleanup);
}

// 1) Inside-sandbox 127.0.0.1:11441 -> Host basalt.sock -> Windows LLM backend
const basaltProxy = net.createServer((c) => pipeSocket(c, BASALT_SOCK));
basaltProxy.listen(BASALT_PORT, '127.0.0.1');

// 2) Host webui.sock -> Inside-sandbox 127.0.0.1:8787 (ARTEX HTTP server)
const uiProxy = net.createServer((c) => pipeSocket(c, { host: '127.0.0.1', port: UI_PORT }));
uiProxy.listen(WEBUI_SOCK, () => {
  try { fs.chmodSync(WEBUI_SOCK, 0o600); } catch {}
});

// 3) Optional: Inside-sandbox 127.0.0.1:8899 -> Host egress.sock (SSRF-guarded public proxy)
let egressProxy = null;
if (EGRESS_MODE === 'ssrf-proxy' && fs.existsSync(EGRESS_SOCK)) {
  egressProxy = net.createServer((c) => pipeSocket(c, EGRESS_SOCK));
  egressProxy.listen(EGRESS_PORT, '127.0.0.1');
}

const shutdown = () => {
  try { basaltProxy.close(); } catch {}
  try { uiProxy.close(); } catch {}
  if (egressProxy) {
    try { egressProxy.close(); } catch {}
  }
  try { fs.unlinkSync(WEBUI_SOCK); } catch {}
  process.exit(0);
};
process.on('SIGINT', shutdown);
process.on('SIGTERM', shutdown);
