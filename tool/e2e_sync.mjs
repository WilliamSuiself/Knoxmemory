// E2E: a second device writes through the API; the open web page must pick it up without a reload.
// Usage: KNOX_API_KEY=... PLAYWRIGHT_DIR=<playwright dir> node tool/e2e_sync.mjs [url]
import { createRequire } from 'node:module';
const require = createRequire(process.env.PLAYWRIGHT_DIR + '/');
const { chromium } = require('playwright');
const url = process.argv[2] ?? 'http://localhost:8080';
const KEY = process.env.KNOX_API_KEY;
const H = { Authorization: `Bearer ${KEY}`, 'Content-Type': 'application/json' };
const api = (m, p, b) => fetch('https://api.knox.chat' + p, { method: m, headers: H, body: b && JSON.stringify(b) }).then((r) => r.json());
const tag = Math.random().toString(36).slice(2, 6);

const browser = await chromium.launch();
const page = await browser.newPage({ viewport: { width: 420, height: 860 } });
await page.goto(url, { waitUntil: 'networkidle' });
await page.waitForTimeout(2500);
await page.evaluate(() => document.querySelector('flt-semantics-placeholder')?.click());
await page.waitForTimeout(800);
const FIELD = '[data-semantics-role="text-field"]:not([disabled])';
await page.locator(FIELD).first().click();
await page.keyboard.type('Maya');
await page.locator('flt-semantics[role="button"]').filter({ hasText: 'OK' }).click();
await page.waitForTimeout(1000);
await page.locator('flt-semantics[role="tab"][aria-label*="Memory"]').click();
await page.waitForTimeout(3000);
const text = () => page.evaluate(() => [...document.querySelectorAll('flt-semantics')].map((e) => e.getAttribute('aria-label') || e.textContent).join(' | '));
const results = [];
const check = (n, ok) => { results.push(ok); console.log(ok ? 'PASS' : 'FAIL', '-', n); };

// 1) private memory written by "the phone"
await api('POST', '/api/knox-ms/memory/remember', { content: `Phone note ${tag}: the garden gate code is 1234.` });
// 2) a new context created by "the phone"
const sp = (await api('POST', '/api/knox-ms/spaces', { name: `Sync ${tag}`, kind: 'project', project_id: `work-sync-${tag}` })).data;
console.log('device B wrote a memory and created a context; waiting for auto-sync (no reload)...');
await page.waitForTimeout(24000);
check('new private memory appears in the Memory tab', (await text()).includes(`Phone note ${tag}`));

await page.locator('flt-semantics[role="tab"][aria-label*="Family"]').click();
await page.waitForTimeout(3000);
check('new context appears in the Family tab', (await text()).includes(`Sync ${tag}`));
await page.screenshot({ path: '/tmp/bern_sync.png' });
await browser.close();

for (const s of (await api('GET', '/api/knox-ms/spaces')).data.spaces.filter((s) => s.name.endsWith(tag))) await api('DELETE', `/api/knox-ms/spaces/${s.id}`);
const mem = (await api('GET', '/api/knox-ms/memory?level=long_term&limit=100')).data.items.find((m) => m.content.includes(`Phone note ${tag}`));
if (mem) await fetch(`https://api.knox.chat/api/knox-ms/memory/${mem.id}`, { method: 'DELETE', headers: H });
console.log('cleaned up test data');
console.log(results.every(Boolean) ? 'RESULT: PASS' : 'RESULT: FAIL');
process.exit(results.every(Boolean) ? 0 : 1);
