import fs from 'node:fs';
import assert from 'node:assert/strict';
import net from 'node:net';

assert.equal(process.getuid(), 1000);
for (const p of ['/mnt/c/Users', '/host', '/var/run/docker.sock', '/run/desktop', '/workspace/../Users']) {
  assert.equal(fs.existsSync(p), false, p);
}
assert.throws(() => fs.writeFileSync('/etc/pi-isolation-test', 'no'));

const file = '/workspace/.pi-docker/isolation-write-test.txt';
fs.mkdirSync('/workspace/.pi-docker', { recursive: true });
fs.writeFileSync(file, 'workspace write verified\n');
assert.equal(fs.readFileSync(file, 'utf8'), 'workspace write verified\n');
fs.rmSync(file, { force: true });

const denied = await fetch('http://gateway:8080/api/tags');
assert.equal(denied.status, 403);

const wrongModel = await fetch('http://gateway:8080/v1/chat/completions', {
  method: 'POST',
  body: JSON.stringify({ model: 'another-model' }),
});
assert.equal(wrongModel.status, 403);

const models = await (await fetch('http://gateway:8080/v1/models')).json();
assert.equal(models.data.length, 1);
assert.equal(models.data[0].id, 'qwen4-mtp:192k');

// Verify SSRF protection on /web/fetch
for (const blockedUrl of [
  'http://127.0.0.1:8080/health',
  'http://localhost:8080/health',
  'http://host.docker.internal:11441/health',
  'http://169.254.169.254/latest/meta-data/',
  'file:///etc/passwd',
]) {
  const ssrf = await fetch('http://gateway:8080/web/fetch', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ url: blockedUrl }),
  });
  assert.equal(ssrf.status, 403, `Expected 403 for ${blockedUrl}, got ${ssrf.status}`);
}

// Verify controlled web search and web fetch work through gateway
const searchRes = await fetch('http://gateway:8080/web/search', {
  method: 'POST',
  headers: { 'Content-Type': 'application/json' },
  body: JSON.stringify({ query: 'OpenAI', limit: 3 }),
});
assert.equal(searchRes.status, 200, 'web/search failed');
const searchData = await searchRes.json();
assert.ok(Array.isArray(searchData.results) && searchData.results.length > 0, 'web/search returned empty results');

const fetchRes = await fetch('http://gateway:8080/web/fetch', {
  method: 'POST',
  headers: { 'Content-Type': 'application/json' },
  body: JSON.stringify({ url: 'https://example.com', maxChars: 2000 }),
});
assert.equal(fetchRes.status, 200, 'web/fetch failed');
const fetchData = await fetchRes.json();
assert.ok(fetchData.content.includes('Example Domain'), 'web/fetch missing expected content');

async function cannotConnect(host, port) {
  await new Promise((resolve, reject) => {
    const sock = net.createConnection({ host, port });
    sock.setTimeout(2500);
    sock.on('connect', () => {
      sock.destroy();
      reject(new Error(`Unexpected network access ${host}:${port}`));
    });
    sock.on('error', () => resolve());
    sock.on('timeout', () => {
      sock.destroy();
      resolve();
    });
  });
}

await cannotConnect('1.1.1.1', 443);
await cannotConnect('host.docker.internal', 11441);

console.log(
  'PASS: non-root, workspace read/write, host paths absent, root filesystem unwritable, 192K-only gateway, direct network blocked, SSRF blocked, web_search & web_fetch verified',
);
