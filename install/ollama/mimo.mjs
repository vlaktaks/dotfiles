// Only use a local source. The native create API reuses both GGUF layers.
import fs from 'node:fs';

const check = process.argv[2] === '--check';
const file = process.argv[check ? 3 : 2];
const managed = JSON.parse(fs.readFileSync(new URL('../../.config/opencode/opencode.json', import.meta.url)));
const original = fs.readFileSync(file, 'utf8');
const config = JSON.parse(original);
const provider = config.providers?.ollama;
if (provider?.settings?.baseURL !== 'http://127.0.0.1:11434/v1') {
  throw Error('Expected the managed loopback Ollama provider');
}

async function api(path, body) {
  const res = await fetch(`http://127.0.0.1:11434/api/${path}`, {
    method: body ? 'POST' : 'GET', body: JSON.stringify(body),
    redirect: 'error', signal: AbortSignal.timeout(30000),
  });
  if (!res.ok) throw Error(`${path}: HTTP ${res.status}`);
  return res.json();
}

const source = 'mimo-v2.6:latest';
const local = new Map((await api('tags')).models.map(m => [m.name, m.digest]));
if (!local.has(source)) throw Error(`Missing local ${source}; no download attempted`);
if (local.get(source) !== 'cc58eacf0e3e4a96556657fe6f29c80ca38401bf242eec83f4eee074dd02bc86')
  throw Error('Unexpected MiMo digest; review local weights before provisioning');
const layers = info => info.modelfile.split('\n').filter(line => line.startsWith('FROM ')).sort().join('\n');
const base = layers(await api('show', {model: source}));
if (!base) throw Error('Cannot identify MiMo layers');
for (const k of [64, 128, 256]) {
  const model = `mimo-v2.6:agent${k}k`;
  const limit = provider.models[model]?.limit;
  const num_ctx = k * 1024;
  if (limit?.context !== num_ctx || limit.input !== num_ctx - 16384 || limit.output !== 16384)
    throw Error(`Unexpected OpenCode limits for ${model}`);
  const parameters = k === 256 ? {num_ctx, num_gpu: 19} : {num_ctx};
  if (!check && !local.has(model))
    await api('create', {model, from: source, parameters, stream: false});
  const info = await api('show', {model});
  const params = Object.fromEntries(info.parameters.trim().split('\n').map(line => line.split(/\s+/)));
  if (layers(info) !== base || Number(params.num_ctx) !== num_ctx ||
      params.num_gpu !== parameters.num_gpu?.toString())
    throw Error(`Conflicting ${model}; inspect before replacing`);
  console.log(`${model}: verified shared layers and limits`);
}

const defaults = [undefined, 'strata/mistral-5-nano-95b-iq2-xxs', 'magnitude/qwen4-35b-a3b:iq2s'];
if (!check && defaults.includes(config.model)) {
  if (fs.lstatSync(file).isSymbolicLink() || fs.readFileSync(file, 'utf8') !== original)
    throw Error('Config changed or linked; refusing to overwrite');
  config.model = managed.model;
  fs.copyFileSync(file, `${file}.before-mimo.${Date.now()}`, fs.constants.COPYFILE_EXCL);
  const tmp = `${file}.mimo-${process.pid}`;
  fs.writeFileSync(tmp, JSON.stringify(config, null, 2) + '\n', {flag: 'wx', mode: 0o600});
  fs.renameSync(tmp, file);
}
if (config.model === managed.model) console.log('MiMo 128K default verified');
else if (defaults.includes(config.model)) throw Error('MiMo default not applied');
else console.warn('Custom OpenCode default preserved');
