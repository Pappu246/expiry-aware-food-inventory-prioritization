'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

const root = path.resolve(__dirname, '..');
const app = fs.readFileSync(path.join(root, 'app.js'), 'utf8');

test('movement CSV export fetches the full paginated history on demand', () => {
  assert.match(app, /async function restAll\(path,pageSize=500\)/);
  assert.match(app, /Range:\`\$\{from\}-\$\{from\+pageSize-1\}\`/);
  assert.match(app, /if\(d\.length<pageSize\)return all/);
  assert.match(app, /restAll\('freshtrack_movements\?select=\*&order=created_at\.asc'\)/);
});

test('movement CSV export does not reuse the dashboard 80-row preview', () => {
  const start = app.indexOf("$('movesCsv').addEventListener('click'");
  const end = app.indexOf("\n async function backup()", start);
  assert.ok(start >= 0 && end > start, 'movement export handler should exist');
  const handler = app.slice(start, end);
  assert.match(handler, /allMovements\.map\(/);
  assert.doesNotMatch(handler, /movements\.map\(/);
  assert.match(app, /freshtrack_movements\?select=\*&order=created_at\.desc&limit=80/);
});

test('movement CSV export reports success or failure and restores the button state', () => {
  const start = app.indexOf("$('movesCsv').addEventListener('click'");
  const end = app.indexOf("\n async function backup()", start);
  const handler = app.slice(start, end);
  assert.match(handler, /setBusy\(button,true,'Preparing CSV…'\)/);
  assert.match(handler, /Exported \$\{allMovements\.length\} movement records\./);
  assert.match(handler, /Movement export failed:/);
  assert.match(handler, /finally\{setBusy\(button,false\)\}/);
});

test('FreshTrack app remains syntactically valid after export changes', () => {
  assert.doesNotThrow(() => new vm.Script(app, { filename: 'app.js' }));
});
