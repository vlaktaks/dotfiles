import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import {execFileSync} from 'node:child_process';

test('preserve user settings and model overrides across repeated merges', t => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'merge-'));
  t.after(() => fs.rmSync(dir, {recursive: true}));
  const file = path.join(dir, 'opencode.json');
  const merge = () => execFileSync(process.execPath, [
    'install/merge_opencode_config.mjs', file, '.config/opencode/opencode.json',
  ], {stdio: 'pipe'});
  const override = {'mimo-v2.6:agent128k': {name: 'custom'}};
  fs.writeFileSync(file, JSON.stringify({model: 'custom/model', providers: {ollama: {models: override}}}));
  merge();
  const first = fs.readFileSync(file, 'utf8');
  const config = JSON.parse(first);
  assert.equal(config.model, 'custom/model');
  assert.deepEqual(config.providers.ollama.models['mimo-v2.6:agent128k'], override['mimo-v2.6:agent128k']);
  merge();
  assert.equal(fs.readFileSync(file, 'utf8'), first);
  fs.writeFileSync(file, '{');
  assert.throws(merge);
  assert.equal(fs.readFileSync(file, 'utf8'), '{');
});
