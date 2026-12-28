import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {stripTypeScriptTypes} from 'node:module';
import test from 'node:test';
import vm from 'node:vm';
import {EventEmitter, once} from 'node:events';

test('preflight, transport retry, repeated reads and cloud handoff', async () => {
  const hooks = new Map(), calls = [];
  let leased = false, fail = true;
  const spawn = (_, args) => {
    calls.push(args.join(' '));
    assert.equal(leased, false);
    leased = true;
    const child = new EventEmitter();
    child.stdout = new EventEmitter();
    child.stderr = new EventEmitter();
    child.stdin = Object.assign(new EventEmitter(), {end() { leased = false; child.emit('close', 0); }});
    queueMicrotask(() => child.stdout.emit('data', 'ready\n'));
    return child;
  };
  const source = readFileSync(new URL('./index.ts', import.meta.url), 'utf8');
  // No module loader, network or real subprocess in the plugin fixture.
  const plugin = vm.runInNewContext(stripTypeScriptTypes(source)
    .replace(/^import .*$/gm, '').replace('export default ', ''), {
      Plugin: {define: x => x}, execFile: null, homedir: () => '/fixture',
      spawn, once, AbortSignal, AbortController, setTimeout, clearTimeout,
      fetch: async () => {
        assert(leased);
        if (fail) throw Error('connection lost');
        return new Response('OK');
      },
      promisify: () => async (_, args) => calls.push(args.join(' ')), URL, Request,
    });
  await plugin.setup({session: {hook: (name, fn) => hooks.set(name, fn)}});
  const send = async (model, messages = [], url = 'http://127.0.0.1:11434/v1/chat/completions') => {
    const request = new Request(url, {method: 'POST', body: JSON.stringify({model, messages, tools: ['read']})});
    const event = {request, kind: 'primary', sessionID: 'fixture'};
    await hooks.get('http.request')(event);
    return event.request.json();
  };
  await assert.rejects(send('--help'), /Unmanaged/);
  const model = 'mimo-v2.6:agent128k';
  const pair = [{role: 'assistant', tool_calls: [{function: {name: 'read', arguments: '{}'}}]},
    {role: 'tool', content: 'unchanged'}];
  await assert.rejects(send(model, pair), /connection lost/);
  assert.equal(leased, false);
  fail = false;
  assert.deepEqual((await send(model, pair)).tools, ['read']);
  assert.equal((await send(model, [...pair, ...pair, ...pair])).tools, undefined);
  await send('cloud', [], 'https://example.invalid/chat');
  assert.deepEqual(calls, [...Array(3).fill(`${model} --lease`), `${model} --release`]);
});
