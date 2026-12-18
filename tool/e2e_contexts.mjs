// E2E: one page, several contexts (Work + Family). Verifies isolation and per-person naming.
// Usage: KNOX_API_KEY=... PLAYWRIGHT_DIR=<playwright dir> node tool/e2e_contexts.mjs [url]
import { createRequire } from 'node:module';
const require = createRequire(process.env.PLAYWRIGHT_DIR + '/');
const { chromium } = require('playwright');
const url = process.argv[2] ?? 'http://localhost:8080';
const KEY = process.env.KNOX_API_KEY;
const tag = Math.random().toString(36).slice(2, 6);
const WORK = `E2E Work ${tag}`, HOME = `E2E Home ${tag}`;
const FIELD = '[data-semantics-role="text-field"]:not([disabled])';

const browser = await chromium.launch({ headless: true });
const page = await browser.newPage({ viewport: { width: 420, height: 860 } });
page.on('response', (r) => /\/(api|v1)\//.test(r.url()) && !r.ok() && console.log('[api-error]', r.request().method(), r.url().replace(url, ''), r.status()));
await page.goto(url, { waitUntil: 'networkidle' });
await page.waitForTimeout(2500);
await page.evaluate(() => document.querySelector('flt-semantics-placeholder')?.click());
await page.waitForTimeout(800);

async function type(text) {
  const box = page.locator(FIELD).first();
  await box.click();
  await page.waitForTimeout(300);
  await page.keyboard.type(text, { delay: 12 });
}
async function say(text) { await type(text); await page.keyboard.press('Enter'); }
const btn = (n) => {
  const t = n.source ?? n.toString();
  const base = page.locator('flt-semantics[role="button"], flt-semantics[role="checkbox"]');
  return base.filter({ hasText: new RegExp(t) }).or(page.locator(`flt-semantics:is([role="button"],[role="checkbox"])[aria-label*="${t.replace(/[\\^$.*+?()|]/g, '')}"]`));
};

await type('Maya');
await btn('OK').click();
await page.waitForTimeout(800);

async function createContext(kind, name) {
  await btn('New').first().click();
  await page.waitForTimeout(500);
  await btn(kind).first().click();
  await type(name);
  await btn('Create').click();
  await page.waitForTimeout(3000);
}
async function teach(text) {
  await btn(/Teach mode: off/).click();
  await say(text);
  await page.waitForTimeout(4000);
  await btn(/Teach mode: on/).click();
}
async function ask(q) {
  await say(q);
  await page.waitForTimeout(16000);
  return page.evaluate(() => [...document.querySelectorAll('flt-semantics')].map((e) => e.getAttribute('aria-label') || e.textContent).join(' | '));
}
const lastAnswer = (all, q) => (all.split(q).pop() ?? '').slice(0, 400);

await createContext('Work', WORK);
await teach(`The Atlas budget is 42000 dollars ${tag}.`);
await createContext('Family', HOME);
await teach(`The family safe code is 7788 ${tag}.`);
console.log('waiting for indexing...');
await page.waitForTimeout(25000);

const results = [];
const check = (name, ok) => { results.push(ok); console.log(ok ? 'PASS' : 'FAIL', '-', name); };

let t = await ask('What is the family safe code?');
check('Family context knows the safe code', /7788/.test(lastAnswer(t, 'What is the family safe code?')));
t = await ask('What is the Atlas budget?');
check('Family context does NOT know the Atlas budget', !/42000|42,000/.test(lastAnswer(t, 'What is the Atlas budget?')));

await btn(new RegExp(WORK)).first().click();
await page.waitForTimeout(1500);
t = await ask('What is the Atlas budget?');
check('Work context knows the Atlas budget', /42,?000/.test(lastAnswer(t, 'What is the Atlas budget?')));
t = await ask('What is the family safe code?');
check('Work context does NOT know the safe code', !/7788/.test(lastAnswer(t, 'What is the family safe code?')));
await page.screenshot({ path: '/tmp/bern_ctx.png' });
await browser.close();

if (KEY) {
  const h = { Authorization: `Bearer ${KEY}` };
  const list = (await (await fetch('https://api.knox.chat/api/knox-ms/spaces', { headers: h })).json()).data.spaces;
  for (const s of list.filter((s) => s.name.endsWith(tag))) {
    await fetch(`https://api.knox.chat/api/knox-ms/spaces/${s.id}`, { method: 'DELETE', headers: h });
    console.log('cleaned up test space', s.name);
  }
}
console.log(results.every(Boolean) ? 'RESULT: PASS' : 'RESULT: FAIL');
process.exit(results.every(Boolean) ? 0 : 1);
