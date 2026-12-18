// E2E: clean-mode chat keeps nothing, learn-mode chat shows thumbs, Brain tab renders.
// Usage: KNOX_API_KEY=... PLAYWRIGHT_DIR=<playwright dir> node tool/e2e_features.mjs [url]
import { createRequire } from 'node:module';
const require = createRequire(process.env.PLAYWRIGHT_DIR + '/');
const { chromium } = require('playwright');
const url = process.argv[2] ?? 'http://localhost:8080';
const H = { Authorization: `Bearer ${process.env.KNOX_API_KEY}`, 'Content-Type': 'application/json' };
const home = () => fetch('https://api.knox.chat/api/knox-ms/memory/home', { headers: H }).then((r) => r.json()).then((j) => j.data.overview.session.memories);
const results = [];
const check = (n, ok) => { results.push(ok); console.log(ok ? 'PASS' : 'FAIL', '-', n); };

const browser = await chromium.launch();
const page = await browser.newPage({ viewport: { width: 420, height: 900 } });
const calls = [];
page.on('request', (r) => r.url().includes('/outcome') && calls.push(r.url()));
await page.goto(url, { waitUntil: 'networkidle' });
await page.waitForTimeout(2500);
await page.evaluate(() => document.querySelector('flt-semantics-placeholder')?.click());
await page.waitForTimeout(800);
const FIELD = '[data-semantics-role="text-field"]:not([disabled])';
const text = () => page.evaluate(() => [...document.querySelectorAll('flt-semantics')].map((e) => e.getAttribute('aria-label') || e.textContent).join(' | '));
await page.locator(FIELD).first().click();
await page.keyboard.type('Maya');
await page.locator('flt-semantics[role="button"]').filter({ hasText: 'OK' }).click();
await page.waitForTimeout(1000);

const ask = async (q) => { await page.locator(FIELD).first().click(); await page.keyboard.type(q); await page.keyboard.press('Enter'); await page.waitForTimeout(14000); };

// 1) default Clean mode: nothing stored
const before = await home();
await ask('What is the office address?');
const after = await home();
check(`Clean mode stores nothing (session memories ${before} -> ${after})`, after === before);

// 2) Learn mode: thumbs appear and rating hits /outcome
await page.keyboard.press('Escape');
await page.waitForTimeout(800);
await page.locator('flt-semantics[role="button"]').filter({ hasText: 'Memory mode' }).first().click();
await page.waitForTimeout(1200);
await page.getByRole('menuitem', { name: /Learn/ }).click({ force: true });
await page.waitForTimeout(500);
await ask('What is my wife allergic to?');
check('Learn mode chip is shown', (await text()).includes('Learn mode'));
await page.locator('flt-semantics[role="button"]').filter({ hasText: 'Helpful' }).first().click();
await page.waitForTimeout(2500);
check('thumbs up sent to /outcome', calls.length === 1);

// 3) Brain tab
await page.locator('flt-semantics[role="tab"][aria-label*="Memory"]').click();
await page.waitForTimeout(1500);
await page.locator('flt-semantics[role="tab"][aria-label*="Brain"]').click();
await page.waitForTimeout(3000);
const t = await text();
check('Brain tab shows stats and actions', t.includes("Bern's brain") && t.includes('Load demo data') && t.includes('Export'));
await page.screenshot({ path: '/tmp/bern_brain.png' });
await browser.close();
console.log(results.every(Boolean) ? 'RESULT: PASS' : 'RESULT: FAIL');
process.exit(results.every(Boolean) ? 0 : 1);
