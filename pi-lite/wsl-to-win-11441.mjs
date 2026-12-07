import net from 'node:net';
import { spawn } from 'node:child_process';

const PORT = Number(process.env.WIN_PORT || 11441);
const WIN_NODE = process.env.WIN_NODE_WSL || '/mnt/c/Program Files/nodejs/node.exe';
const PIPE_SCRIPT = process.env.WIN_PIPE_SCRIPT || 'win-tcp-pipe.cjs';

const srv = net.createServer((client) => {
  const child = spawn(WIN_NODE, [PIPE_SCRIPT, String(PORT)], { stdio: ['pipe', 'pipe', 'ignore'] });
  client.pipe(child.stdin);
  child.stdout.pipe(client);
  const cleanup = () => { try { child.kill(); } catch {} try { client.destroy(); } catch {} };
  child.on('error', cleanup);
  client.on('error', cleanup);
  client.on('close', () => { try { child.stdin.end(); } catch {} });
  child.on('exit', () => { try { client.end(); } catch {} });
});

srv.listen(PORT, '127.0.0.1');
