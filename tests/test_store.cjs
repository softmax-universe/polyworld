// Standalone store smoke test. Run with Playwright and Chrome available.
const assert = require('node:assert/strict');
const {chromium} = require('playwright');
const {pathToFileURL} = require('node:url');
const path = require('node:path');

const home = pathToFileURL(path.resolve(__dirname, '../store/index.html')).href;

async function testStore(browser) {
  const page = await browser.newPage({viewport: {width: 1280, height: 800}});
  const errors = [];
  page.on('pageerror', error => errors.push(error.message));
  page.setDefaultTimeout(5000);
  await page.goto(home);
  const titles = page.locator('.game h2');
  const games = await titles.allTextContents();
  assert.equal(games.length, 8);
  assert(await page.locator('img').evaluateAll(imgs => imgs.every(img => img.naturalWidth > 0)));
  const targets = new Set();
  for (const [index, name] of games.entries()) {
    await titles.nth(index).click();
    await page.locator('.official .version').waitFor();
    assert.equal(await page.locator('.summary h1').textContent(), name);
    assert.equal(await page.locator('.official .version').count(), 1);
    assert(await page.locator('.variants .version').count() >= 1);
    const links = await page.locator('.version').evaluateAll(rows =>
      rows.map(a => ({url: a.href, target: a.target})));
    for (const link of links) {
      const url = new URL(link.url);
      assert.equal(link.target, '_blank');
      assert.equal(url.protocol, 'https:');
      assert(['games.polyworld.gg', 'polyworld.gg'].includes(url.host));
      assert(!url.searchParams.has('replay'));
      assert(!targets.has(link.url), 'Duplicate launch ' + link.url);
      targets.add(link.url);
    }
    await page.goBack();
    await page.locator('#catalog').waitFor();
  }
  await page.locator('[data-step="1"]').click();
  await page.locator('.primary').click();
  await page.locator('#details').waitFor();
  assert.equal(await page.locator('.summary h1').textContent(), 'Gods of the Arena');
  await page.locator('.summary .favorite').click();
  await page.locator('[data-category="Favorites"]').click();
  await page.locator('#catalog').waitFor();
  await page.reload();
  assert.deepEqual(await titles.allTextContents(), ['Gods of the Arena']);
  await page.locator('[data-category="All games"]').click();
  await page.locator('#feature').waitFor();
  await page.locator('[data-view="list"]').click();
  await page.selectOption('select', 'name');
  assert.deepEqual(await titles.allTextContents(), [...games].sort());
  await page.fill('#search', 'unknown title');
  assert(await page.locator('.empty').isVisible());
  await page.fill('#search', 'LvD');
  assert.deepEqual(await titles.allTextContents(), ['Light vs Dark']);
  await page.locator('.list .game').click();
  await page.locator('.official').waitFor();
  await page.reload();
  assert.equal(await page.locator('.summary h1').textContent(), 'Light vs Dark');

  // Intercept the new tab so this test never starts real matches.
  await page.context().route('https://games.polyworld.gg/**', route =>
    route.fulfill({contentType: 'text/html', body: 'Game client'}));
  const opened = page.waitForEvent('popup');
  await page.locator('.variants .play').first().click();
  const game = await opened;
  assert.equal(new URL(game.url()).searchParams.get('seconds'), '300');
  await game.close();
  await page.setViewportSize({width: 390, height: 844});
  await page.locator('#menu').click();
  await page.locator('[data-category="Recently played"]').click();
  await page.locator('#catalog').waitFor();
  assert.deepEqual(await titles.allTextContents(), ['Light vs Dark']);
  await page.locator('#menu').click();
  await page.locator('[data-category="Battle arena"]').click();
  await page.getByRole('heading', {name:'Battle arena'}).waitFor();
  assert.deepEqual(await titles.allTextContents(), ['Gods of the Arena']);
  await page.locator('.game').click();
  await page.locator('#details').waitFor();
  assert(await page.evaluate(() => document.body.scrollWidth <= innerWidth));
  assert.deepEqual(errors, []);
  console.log('Store checks passed for ' + games.length + ' games and ' + targets.size + ' distinct game URLs.');
}

(async () => {
  const browser = await chromium.launch({channel: 'chrome'});
  try {
    await testStore(browser);
  } finally {
    await browser.close();
  }
})().catch(error => {
  console.error(error);
  process.exitCode = 1;
});
