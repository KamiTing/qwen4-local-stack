import {createInterface} from 'node:readline';
import assert from 'node:assert/strict';
const replies = {};
for await (const line of createInterface({input: process.stdin})) {
  if (!line.startsWith('{')) continue;
  const data=JSON.parse(line);
  if(data.id) replies[data.id]=data.data;
}
assert.equal(replies.state?.model?.id,'qwen4-mtp:128k');
const commands=replies.commands.commands.map(c=>c.name);
assert(commands.includes('stop'));
const flags=process.env.FEATURES.split(',');
for (const [command,feature] of [['pic','clipboard'],['big','images'],['images','images']]) {
  assert.equal(commands.includes(command),flags.includes(feature),command);
}
console.log('PI_RPC_OK', replies.state.model.id, replies.state.thinkingLevel, commands.filter(c=>c.startsWith('skill:')).join(', '));
