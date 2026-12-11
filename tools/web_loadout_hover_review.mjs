import assert from 'node:assert/strict';
import { createRequire } from 'node:module';
import { resolve } from 'node:path';
import { mkdir, writeFile } from 'node:fs/promises';

const require = createRequire(import.meta.url);
const { createQqServer } = require('../server/server.js');
const { chromium } = process.env.QQ_NODE_MODULES
  ? createRequire(resolve(process.env.QQ_NODE_MODULES, '../package.json'))('playwright') : require('playwright');
const output = resolve('tools/.local/loadout-hover-review');
await mkdir(output, { recursive: true });
const app = createQqServer({ publicDir: resolve('build/web-layout-review') });
await new Promise(done => app.server.listen(0, '127.0.0.1', done));
const browser = await chromium.launch({ channel: 'chrome', headless: true });
const errors = [];
const cases = [];
let sequence = 0;
try {
  const page = await browser.newPage({ viewport: { width: 1440, height: 900 } });
  page.on('pageerror', error => errors.push(String(error)));
  page.on('console', message => {
    if (message.type() === 'error' && /SCRIPT ERROR|ERROR:|Parse Error/.test(message.text())) errors.push(message.text());
  });
  await page.goto(`http://127.0.0.1:${app.server.address().port}/?pack=local`);
  await page.waitForFunction(() => window.qqLoadMetrics?.some(item => item.event === 'scene_transition' && item.details.screen === 'Hub'), undefined, { timeout: 90000 });
  await page.waitForSelector('#status', { state: 'detached' });
  async function inspect(screen) {
    const expected = ++sequence;
    await page.evaluate(payload => window.qqLayoutCommand(JSON.stringify(payload)), { action: screen ? 'screen' : 'inspect', screen, sequence: expected });
    await page.waitForFunction(seq => JSON.parse(window.qqLayoutState || '{}').sequence === seq, expected);
    return page.evaluate(() => JSON.parse(window.qqLayoutState));
  }
  function point(rect, state, offset = 0) {
    const [x, y, w, h] = rect;
    const viewport = page.viewportSize();
    return [(x + w / 2 + offset) * viewport.width / state.viewport[0], (y + h / 2) * viewport.height / state.viewport[1]];
  }
  const sizes = [{ width: 1440, height: 900 }, { width: 960, height: 600 }, { width: 900, height: 1200 }];
  for (const { screen, size } of sizes.flatMap(size => ['map', 'arena'].map(screen => ({ screen, size })))) {
    await page.setViewportSize(size);
    await page.mouse.move(1, 1);
    let state = await inspect(screen === 'map' ? 'map_loadout' : screen);
    if (screen === 'map' && state.map.drawer) {
      const open = state.controls.find(item => item.name === 'MapLoadoutButton');
      assert(open, 'Missing loadout drawer button');
      await page.mouse.click(...point(open.rect, state));
      state = await inspect();
      assert(state.map.loadout_open);
    }
    assert(state.loadout.cards.every(card => !card.close));
    assert(state.loadout.rows.every(row => !row.actions && row.buttons === 2));
    const initialCount = state.loadout.cards.length;
    const initialCard = state.loadout.cards[0];
    const initialRows = state.loadout.rows.length;
    if (screen === 'map') {
      assert.equal(initialRows, 2);
      assert(state.loadout.rows.every(row => row.id === initialCard.id && row.cost === '2'));
      assert.equal(new Set(state.loadout.rows.map(row => row.name)).size, 2);
      for (const row of state.loadout.rows) {
        assert.equal(row.cost_rect[0], row.art_rect[0]);
        assert(row.cost_rect[1] > row.art_rect[1] + row.art_rect[3] / 2);
      }
    } else {
      assert(state.loadout.rows.every(row => row.cost === ''), 'Arena acquired the map-only badge');
    }
    await page.mouse.move(...point(initialCard.rect, state));
    state = await inspect();
    assert(state.loadout.cards[0].close, `${screen}: missing hover close`);
    const [,, width, height] = state.loadout.cards[0].close_rect;
    assert.equal(width, 22, `${screen}: unequip frame width`);
    assert.equal(height, 22, `${screen}: unequip frame is not square`);
    await page.screenshot({ path: resolve(output, `${screen}-${size.width}x${size.height}-deck-close.png`) });
    for (let index = 0; index < 8; index++) {
      await page.mouse.move(...point(state.loadout.cards[0].close_rect, state, index % 2 ? 4 : -4));
      state = await inspect();
      assert(state.loadout.cards[0].close, `${screen}: close button flickered`);
    }
    await page.mouse.click(...point(state.loadout.cards[0].close_rect, state));
    state = await inspect();
    assert.equal(state.loadout.cards.length, initialCount - 1);
    if (screen === 'map') assert.equal(state.loadout.rows.length, initialRows + 1);
    const rowName = screen === 'arena' ? `ArenaLoadoutCardFrame_${initialCard.id}` : `LoadoutCardFrame_${initialCard.id}_0`;
    let row = state.loadout.rows.find(item => item.name === rowName);
    assert(row, 'Unequipped card vanished from owned inventory');
    const frameBefore = row.rect;
    const rowBefore = structuredClone(row);
    await page.mouse.move(...point(row.rect, state));
    state = await inspect();
    row = state.loadout.rows.find(item => item.name === rowName);
    assert(row.actions);
    await writeFile(resolve(output, `${screen}-${size.width}x${size.height}-layout.json`), JSON.stringify({ before: rowBefore, after: row, columns: state.loadout.columns }, null, 2));
    assert.deepEqual(row.rect, frameBefore, 'Showing actions resized the frame');
    for (let index = 0; index < 8; index++) {
      await page.mouse.move(...point(row.equip_rect, state, index % 2 ? 4 : -4));
      state = await inspect();
      row = state.loadout.rows.find(item => item.name === rowName);
      assert(row.actions, 'Inventory action flickered while moving across buttons');
    }
    await page.screenshot({ path: resolve(output, `${screen}-${size.width}x${size.height}-inventory-actions.png`) });
    await page.mouse.click(...point(row.equip_rect, state));
    state = await inspect();
    assert.equal(state.loadout.cards.length, initialCount, 'Inventory equip button failed');
    if (screen === 'map') assert.equal(state.loadout.rows.length, initialRows);
    await page.mouse.move(1, 1);
    state = await inspect();
    assert(state.loadout.rows.every(item => !item.actions) && state.loadout.cards.every(card => !card.close), 'Actions stuck after cursor exited');
    // Scroll under a stationary cursor, then leave the browser canvas.
    row = state.loadout.rows.find(item => item.name === rowName);
    await page.mouse.move(...point(row.rect, state));
    await page.mouse.wheel(0, 420);
    await page.mouse.move(1, 1);
    state = await inspect();
    assert(state.loadout.rows.every(item => !item.actions), 'Scrolled actions remained visible');
    cases.push(`${screen} ${size.width}x${size.height}: tight 22px square, real hover, stable close button, unequip/equip, fixed frame size, child hover, scroll and missed exit`);
  }
  assert.deepEqual(errors, []);
  console.log('WEB_LOADOUT_HOVER_OK', cases);
} finally {
  await writeFile(resolve(output, 'report.json'), JSON.stringify({ cases, errors }, null, 2));
  await browser.close();
  await new Promise(done => app.server.close(done));
}
