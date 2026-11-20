import assert from 'node:assert/strict';
import { mkdtemp, mkdir, readFile, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import test from 'node:test';
import { bundle } from '../deploy/contabo/bundle.mjs';

const sha = 'a'.repeat(40);
const oldUrl = 'https://qq.kazu107.xyz/releases/current.json';
const url = `https://qq.kazu107.xyz/releases/${sha}.json`;

test('binds both consumers and the public release marker to one immutable commit', async t => {
  const root = await mkdtemp(join(tmpdir(), 'qq-contabo-'));
  t.after(() => rm(root, { recursive: true, force: true }));
  await mkdir(join(root, 'build/web'), { recursive: true });
  await mkdir(join(root, 'server/ranking'), { recursive: true });
  const html = join(root, 'build/web/index.html');
  const worker = join(root, 'server/ranking/worker.js');
  await writeFile(html, `const url = '${oldUrl}';`);
  await writeFile(worker, `const url = '${oldUrl}';`);
  await writeFile(join(root, 'server/ranking/build.json'), '{"game_version":"QQ-1.0.1"}');
  await assert.rejects(bundle(root, '../../latest'), /full Git commit/);
  await writeFile(worker, 'unexpected format');
  await assert.rejects(bundle(root, sha), /exactly one/);
  assert.match(await readFile(html, 'utf8'), /current\.json/);
  await writeFile(worker, `const url = '${oldUrl}';`);
  await bundle(root, sha);
  assert.equal(await readFile(html, 'utf8'), `const url = '${url}';`);
  assert.equal(await readFile(worker, 'utf8'), `const url = '${url}';`);
  assert.deepEqual(JSON.parse(await readFile(join(root, 'build/web/contabo-release.json'), 'utf8')), { commit: sha, game_version: 'QQ-1.0.1', manifest_url: url });
});
