// Only display preferences survive in the user-controlled settings file.
import fs from 'node:fs';
import path from 'node:path';
const [base, agent, pref] = process.argv.slice(2);
const settings = JSON.parse(fs.readFileSync(path.join(base,'settings.json'), 'utf8').replace(/^\uFEFF/, ''));
if (!fs.existsSync(pref)) {
  fs.writeFileSync(pref, JSON.stringify({terminal:settings.terminal}), {flag:'wx',mode:0o600});
}
const s = fs.lstatSync(pref);
if (!s.isFile() || s.nlink !== 1 || s.size > 65536) throw Error('Invalid display preferences file');
let display;
try { display = JSON.parse(fs.readFileSync(pref,'utf8')).terminal; } catch {}
for(const k of ['showImages','bigImages']) {
  if(typeof display?.[k]==='boolean') settings.terminal[k]=display[k];
}
if ([60,120].includes(display?.imageWidthCells)) settings.terminal.imageWidthCells=display.imageWidthCells;
fs.writeFileSync(path.join(agent,'settings.json'),JSON.stringify(settings),{flag:'wx',mode:0o600});
const models=JSON.parse(fs.readFileSync(path.join(base,'models.json'),'utf8'));
const model=models.providers.llamacpp.models[0];
model.contextWindow=Number(process.env.QWEN4_CTX_SIZE);
if (!Number.isInteger(model.contextWindow) || model.contextWindow < 65536) throw Error("Invalid context window");
fs.writeFileSync(path.join(agent,'models.json'),JSON.stringify(models),{flag:'wx',mode:0o600});
if (process.env.FEATURES.split(',').includes('clipboard')) fs.copyFileSync(path.join(base,'keybindings.json'),path.join(agent,'keybindings.json'));
