import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {copyFile, mkdir, mkdtemp, readFile, rm, writeFile} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import test from 'node:test';

async function fixture(t) {
  const root = await mkdtemp(join(tmpdir(), 'xunju-posthog-'));
  t.after(() => rm(root, {recursive: true, force: true}));
  for (const path of ['ios/scripts', 'ios/Xunju/Resources', 'apps/wechat/scripts'])
    await mkdir(join(root, path), {recursive: true});
  for (const path of ['ios/scripts/build-native-config.mjs', 'apps/wechat/scripts/map-config.mjs'])
    await copyFile(new URL('../../' + path, import.meta.url), join(root, path));
  const local = join(root, 'ios/.env.posthog.local');
  const build = async (env = {}) => {
    const output = execFileSync(process.execPath, ['ios/scripts/build-native-config.mjs'], {
      cwd: root, env: {TIANDITU_KEY: 'map_fixture', ...env}, encoding: 'utf8', stdio: 'pipe',
    });
    assert.doesNotMatch(output, /phc_/);
    const config = JSON.parse(await readFile(join(root, 'ios/Xunju/Resources/NativeConfiguration.json'), 'utf8'));
    assert.equal(config.tiandituKey, 'map_fixture');
    return config.replay;
  };
  const configure = () => writeFile(local, 'IOS_POSTHOG_PROJECT_TOKEN=phc_local_demo\nIOS_POSTHOG_HOST=https://us.i.posthog.com/\n');
  return {local, configure, build};
}

test('local configuration survives regeneration and can be removed', async t => {
  const {local, configure, build} = await fixture(t);
  assert.equal(await build(), undefined);
  await configure();
  const expected = {projectToken: 'phc_local_demo', host: 'https://us.i.posthog.com'};
  assert.deepEqual(await build(), expected);
  assert.deepEqual(await build(), expected);
  await rm(local);
  assert.equal(await build(), undefined);
});

test('build overrides are atomic and CI never picks up the local project', async t => {
  const {configure, build} = await fixture(t);
  await configure();
  assert.equal(await build({CI: 'true'}), undefined);
  assert.equal(await build({CI_XCODE_CLOUD: 'TRUE'}), undefined);
  assert.equal(await build({IOS_POSTHOG_PROJECT_TOKEN: '', IOS_POSTHOG_HOST: ''}), undefined);
  await assert.rejects(build({IOS_POSTHOG_PROJECT_TOKEN: 'phc_other'}), /HTTPS PostHog/);
  await assert.rejects(build({IOS_POSTHOG_HOST: 'https://eu.i.posthog.com'}), /public PostHog/);
  assert.deepEqual(await build({CI: 'true', IOS_POSTHOG_PROJECT_TOKEN: 'phc_other', IOS_POSTHOG_HOST: 'https://eu.i.posthog.com'}),
    {projectToken: 'phc_other', host: 'https://eu.i.posthog.com'});
});
