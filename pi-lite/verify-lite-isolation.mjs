// Runs INSIDE bwrap --unshare-net to verify full network + filesystem + SSRF + Basalt isolation
import fs from 'node:fs';

async function check(name, fn) {
  try {
    const msg = await fn();
    console.log(`PASS [${name}]: ${msg}`);
    return true;
  } catch (err) {
    console.error(`FAIL [${name}]: ${err.message}`);
    return false;
  }
}

const results = [];

// 1. Direct internet MUST be blocked (--unshare-net)
results.push(await check('direct_net_blocked', async () => {
  try {
    await fetch('https://example.com', { signal: AbortSignal.timeout(3000) });
    throw new Error('Unexpectedly reached https://example.com!');
  } catch (e) {
    if (e.message.includes('Unexpectedly')) throw e;
    return `blocked (${e.cause?.code || e.name})`;
  }
}));

// 2. Host Windows filesystem (/mnt/c/Users) MUST be invisible
results.push(await check('host_fs_hidden', async () => {
  if (fs.existsSync('/mnt/c/Users')) throw new Error('/mnt/c/Users is visible!');
  return '/mnt/c/Users invisible';
}));

// 3. Root /usr MUST be read-only
results.push(await check('root_readonly', async () => {
  try {
    fs.writeFileSync('/usr/should_fail_test', 'x');
    throw new Error('/usr is writable!');
  } catch (e) {
    if (e.code === 'EROFS' || e.code === 'EACCES') return `read-only (${e.code})`;
    throw e;
  }
}));

// 4. SSRF via /web/fetch MUST be blocked (403)
results.push(await check('ssrf_blocked', async () => {
  const r = await fetch('http://127.0.0.1:8080/web/fetch', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ url: 'http://127.0.0.1:11441/v1/models' }),
  });
  if (r.status !== 403) throw new Error(`Expected 403, got ${r.status}`);
  return '127.0.0.1:11441 blocked with HTTP 403';
}));

// 5. Controlled web_search MUST work
results.push(await check('web_search_works', async () => {
  const r = await fetch('http://127.0.0.1:8080/web/search', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ query: 'Qwen4', limit: 2 }),
  });
  const d = await r.json();
  if (!r.ok || !Array.isArray(d.results) || d.results.length === 0) throw new Error(`Bad response: ${r.status}`);
  return `returned ${d.results.length} results via ${d.provider || 'gateway'}`;
}));

// 6. Model chat/completions via Basalt 128K MTP MUST work
results.push(await check('basalt_128k_model', async () => {
  const r = await fetch('http://127.0.0.1:8080/v1/chat/completions', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({
      model: 'qwen4-mtp:128k',
      messages: [{ role: 'user', content: 'Reply with OK only.' }],
      max_tokens: 32,
      temperature: 0,
      reasoning_effort: 'none',
    }),
  });
  const d = await r.json();
  if (!r.ok) throw new Error(`HTTP ${r.status}: ${JSON.stringify(d)}`);
  const txt = (d.choices?.[0]?.message?.content || '').trim();
  return `reply="${txt.slice(0, 40)}"`;
}));

if (!results.every(Boolean)) process.exit(1);
console.log('ALL_LITE_SANDBOX_CHECKS_PASSED');
