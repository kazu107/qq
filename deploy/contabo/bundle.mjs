import { readFile, writeFile } from 'node:fs/promises';
import { resolve } from 'node:path';
import { pathToFileURL } from 'node:url';

const current = 'https://qq.kazu107.xyz/releases/current.json';

function pin(source, manifestUrl) {
  if (source.split(current).length !== 2) throw new Error('Expected exactly one unpinned release URL');
  return source.replace(current, manifestUrl);
}

export async function bundle(root, commit) {
  if (!/^[a-f0-9]{40}$/.test(commit ?? '')) throw new Error('A full Git commit is required');
  const manifestUrl = `https://qq.kazu107.xyz/releases/${commit}.json`;
  const html = resolve(root, 'build/web/index.html');
  const worker = resolve(root, 'server/ranking/worker.js');
  const gameVersion = JSON.parse(await readFile(resolve(root, 'server/ranking/build.json'), 'utf8')).game_version;
  if (!/^QQ-\d+\.\d+\.\d+$/.test(gameVersion ?? '')) throw new Error('Invalid game version');
  const htmlText = pin(await readFile(html, 'utf8'), manifestUrl);
  const workerText = pin(await readFile(worker, 'utf8'), manifestUrl);
  await writeFile(html, htmlText);
  await writeFile(worker, workerText);
  await writeFile(resolve(root, 'build/web/contabo-release.json'), `${JSON.stringify({ commit, game_version: gameVersion, manifest_url: manifestUrl })}\n`);
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  await bundle(process.cwd(), process.argv[2]);
}
