import fs from 'node:fs/promises';
import {fileURLToPath} from 'node:url';
import {parseEnv} from 'node:util';
import {loadMapKey} from '../../apps/wechat/scripts/map-config.mjs';
const appDirectory = fileURLToPath(new URL('../../apps/wechat/', import.meta.url));
const key = await loadMapKey({appDirectory, env: {...process.env, WECHAT_ALLOW_MISSING_MAP_KEY: process.env.IOS_REQUIRE_MAP_KEY === '1' ? '0' : '1'}});
const output = new URL('../Xunju/Resources/NativeConfiguration.json', import.meta.url);
// Take the pair from one source. A partial environment must not pick up the other project's host or token.
let source = process.env;
if (!source.CI && !source.CI_XCODE_CLOUD && source.IOS_POSTHOG_PROJECT_TOKEN === undefined && source.IOS_POSTHOG_HOST === undefined) {
  try {
    source = parseEnv(await fs.readFile(new URL('../.env.posthog.local', import.meta.url), 'utf8'));
  } catch (error) {
    if (error.code !== 'ENOENT') throw error;
  }
}
const projectToken = source.IOS_POSTHOG_PROJECT_TOKEN?.trim() || '';
const host = source.IOS_POSTHOG_HOST?.trim() || '';
let replay;
if (projectToken || host) {
  if (!/^phc_[A-Za-z0-9_-]+$/.test(projectToken)) throw Error('Expected a public PostHog project token (phc_).');
  const url = URL.parse(host);
  if (!/^https:\/\//i.test(host) || url?.protocol !== 'https:' || !url.hostname || url.username || url.password || url.search || url.hash)
    throw Error('Expected an HTTPS PostHog ingestion host.');
  replay = {projectToken, host: url.href.replace(/\/$/, '')};
}
const text = JSON.stringify({tiandituKey: key, replay});
if (await fs.readFile(output, 'utf8').catch(() => '') !== text) await fs.writeFile(output, text);
console.log(`Native map configuration: ${key ? 'configured' : 'manual entry only'}`);
