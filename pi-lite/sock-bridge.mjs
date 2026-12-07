// Runs INSIDE bwrap --unshare-net: bridges 127.0.0.1:8080 -> /run/pi-gw.sock (mounted Unix socket)
import net from 'node:net';

const SOCK = process.env.PI_GW_SOCK || '/run/pi-gw.sock';
const PORT = Number(process.env.PI_BRIDGE_PORT || 8080);

const srv = net.createServer((client) => {
  const upstream = net.createConnection({ path: SOCK });
  client.pipe(upstream);
  upstream.pipe(client);
  client.on('error', () => upstream.destroy());
  upstream.on('error', () => client.destroy());
});

srv.listen(PORT, '127.0.0.1', () => {
  // Ready silently so Pi TUI stays clean
});
