import crypto from 'node:crypto';
const { BASE, ROUNDS, MAX_FAILURES } = process.env;
const failed = {};
let sent = 0;
async function expect(status, method, path, body) {
  // a khata that does not exist: reading it shows an empty one and creates nothing
  const headers = { 'content-type': 'application/json', 'x-book': 'k_' + crypto.randomBytes(8).toString('hex') };
  let got;
  try {
    const res = await fetch(BASE + path, { method, headers, body, signal: AbortSignal.timeout(5000) });
    await res.arrayBuffer();
    got = res.status;
  } catch (e) { got = e.cause?.code || e.name; }
  sent++;
  if (got !== status) { const k = `${method} ${path}: ${got}`; failed[k] = (failed[k] || 0) + 1; }
}
// The pod is ready, but the cluster needs a moment to open the way to it. That is not the new
// version's fault, so wait for the first answer (any answer) before counting.
for (let i = 0; i < 60; i++) {
  try { await fetch(BASE + '/api/health', { signal: AbortSignal.timeout(2000) }); break; } catch { await new Promise((r) => setTimeout(r, 500)); }
}
for (let i = 0; i < Number(ROUNDS); i++) {
  await expect(200, 'GET', '/');
  await expect(200, 'GET', '/api/health?deep=1');
  await expect(200, 'GET', '/api/state');
  await expect(400, 'POST', '/api/workers', '{}'); // refused save: no name
  await new Promise((r) => setTimeout(r, 100));
}
const count = Object.values(failed).reduce((a, b) => a + b, 0);
console.log(JSON.stringify({ sent, failed }));
process.exit(count > Number(MAX_FAILURES) ? 1 : 0);
