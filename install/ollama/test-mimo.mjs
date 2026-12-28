// Offline: never connect to the workstation's Ollama service.
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';
import {execFileSync} from 'node:child_process';
import {fileURLToPath} from 'node:url';

test('create missing tags once, preserve overrides and reject conflicts', async t => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'mimo-'));
  t.after(() => fs.rmSync(dir, {recursive: true}));
  const file = path.join(dir, 'config.json');
  const config = JSON.parse(fs.readFileSync(new URL('../../.config/opencode/opencode.json', import.meta.url)));
  execFileSync(process.execPath, [fileURLToPath(new URL('../merge_opencode_config.mjs', import.meta.url)),
    file, fileURLToPath(new URL('../../.config/opencode/opencode.json', import.meta.url))]);
  assert.equal(JSON.parse(fs.readFileSync(file)).model, undefined);
  const tags = new Map();
  let fail = true;
  t.mock.method(globalThis, 'fetch', async (url, opts) => {
    const body = JSON.parse(opts.body ?? '{}');
    switch (url) {
      case 'http://127.0.0.1:11434/api/tags':
        return Response.json({models: [...tags.keys()].map(name => ({name,
          digest: 'cc58eacf0e3e4a96556657fe6f29c80ca38401bf242eec83f4eee074dd02bc86'}))});
      case 'http://127.0.0.1:11434/api/create':
        assert.equal(body.from, 'mimo-v2.6:latest');
        assert(!tags.has(body.model));
        if (fail && body.model.endsWith('128k')) return new Response(null, {status: 500});
        tags.set(body.model, body.parameters);
        return Response.json({status: 'success'});
      case 'http://127.0.0.1:11434/api/show':
        return Response.json({modelfile: 'FROM /weights\nFROM /projector',
          parameters: Object.entries(tags.get(body.model)).map(pair => pair.join(' ')).join('\n')});
      default: assert.fail(url);
    }
  });
  process.argv[2] = file;
  await assert.rejects(import('./mimo.mjs?absent'), /Missing local/);
  tags.set('mimo-v2.6:latest', {});
  await assert.rejects(import('./mimo.mjs?partial'), /HTTP 500/);
  assert.equal(JSON.parse(fs.readFileSync(file)).model, undefined);
  fail = false;
  await import('./mimo.mjs?first');
  assert.equal(tags.size, 4);
  assert.equal(tags.get('mimo-v2.6:agent256k').num_gpu, 19);
  assert.equal(JSON.parse(fs.readFileSync(file)).model, 'ollama/mimo-v2.6:agent128k');
  config.model = 'custom/local';
  fs.writeFileSync(file, JSON.stringify(config));
  await import('./mimo.mjs?second');
  process.argv.splice(2, 1, '--check', file);
  await import('./mimo.mjs?check');
  assert.deepEqual(JSON.parse(fs.readFileSync(file)), config);
  tags.get('mimo-v2.6:agent128k').num_ctx = 32768;
  await assert.rejects(import('./mimo.mjs?conflict'), /Conflicting/);
});
