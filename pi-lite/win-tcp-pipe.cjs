const net = require('net');
const port = Number(process.argv[2] || 11441);
const s = net.connect(port, '127.0.0.1');
process.stdin.pipe(s);
s.pipe(process.stdout);
s.on('end', () => process.exit(0));
s.on('error', (err) => {
  process.stderr.write(`[win-tcp-pipe] connect 127.0.0.1:${port} failed: ${err.message}\n`);
  process.exit(1);
});
process.stdin.on('end', () => s.end());
