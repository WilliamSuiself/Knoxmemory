// End-to-end browser test of the Bern web app (needs `python3 tool/serve_web.py` running).
// Usage: NODE_PATH=<dir with playwright> node tool/e2e_web.mjs [url]
import { createRequire } from 'node:module';
const require = createRequire(process.env.PLAYWRIGHT_DIR ? process.env.PLAYWRIGHT_DIR + '/' : import.meta.url);
const { chromium } = require('playwright');

const url = process.argv[2] ?? 'http://localhost:8080';
const fact = `My name is Maya and my favorite fruit is dragonfruit ${Date.now() % 1000}.`;
const out = (n) => `/tmp/bern_${n}.png`;

const browser = await chromium.launch({ headless: true });
const page = await browser.newPage({ viewport: { width: 420, height: 860 } });
page.on('console', (m) => ['error'].includes(m.type()) && console.log('[console]', m.text()));
page.on('requestfailed', (r) => console.log('[reqfail]', r.url(), r.failure()?.errorText));
page.on('response', (r) => /\/(api|v1)\//.test(r.url()) && console.log('[api]', r.request().method(), r.url().replace(url, ''), r.status()));

await page.goto(url, { waitUntil: 'networkidle' });
await page.waitForTimeout(2500);
await page.evaluate(() => document.querySelector('flt-semantics-placeholder')?.click());
await page.waitForTimeout(1000);
await page.screenshot({ path: out('0_name') });
const nameBox = page.locator('[data-semantics-role="text-field"]:not([disabled])').first();
if (await nameBox.count()) {
  await nameBox.click();
  await page.keyboard.type('Maya', { delay: 15 });
  await page.getByRole('button', { name: 'OK' }).click().catch(() => page.keyboard.press('Enter'));
  await page.waitForTimeout(1000);
}
await page.screenshot({ path: out('1_home') });

async function say(text) {
  const box = page.locator('[data-semantics-role="text-field"]:not([disabled])').first();
  await box.click();
  await page.waitForTimeout(500);
  await page.keyboard.type(text, { delay: 15 });
  await page.waitForTimeout(300);
  await page.keyboard.press('Enter');
}

// teach mode: toggle then send a fact
await page.getByRole('button', { name: /Teach mode/i }).click();
await say(fact);
await page.waitForTimeout(4000);
await page.screenshot({ path: out('2_taught') });

// chat mode: ask
await page.getByRole('button', { name: /Teach mode/i }).click();
await page.waitForTimeout(20000);
await say('What is my favorite fruit?');
await page.waitForTimeout(15000);
await page.screenshot({ path: out('3_answer') });

const text = await page.evaluate(() => document.body.innerText + ' ' + [...document.querySelectorAll('flt-semantics')].map((e) => e.getAttribute('aria-label') || e.textContent).join(' | '));
console.log('--- page text (tail) ---\n' + text.slice(-700));
console.log(/dragonfruit/i.test(text.split('What is my favorite fruit?').pop() ?? '') ? 'RESULT: PASS (answer mentions dragonfruit)' : 'RESULT: FAIL');
await browser.close();
