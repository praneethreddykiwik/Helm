// r306-tablet-width.test.mjs - Settings forms and Event-day command fit beside the menu on a tablet (561 - 1180 px).
import { readFileSync } from 'node:fs'; import assert from 'node:assert/strict';
const rd = (f) => readFileSync(new URL('../public/' + f, import.meta.url), 'utf8');
const c = rd('control-split.css'), m = rd('command-polish.css');
assert.match(c, /@media \(min-width:561px\) and \(max-width:1180px\)\{#app\.cs-on \.grid\{grid-template-columns:repeat\(2,minmax\(0,1fr\)\)\}\}/);
assert.match(c, /#app\.cs-on \.grid > \.fld\{min-width:0\}/);
assert.match(m, /@media \(max-width:1100px\)\{#app > \.grid\{grid-template-columns:minmax\(0,1fr\)\}\}/); assert.match(m, /#app > \.grid > \*\{min-width:0\}/);
assert.match(rd('control.html'), /control-split\.css\?v=/); assert.match(rd('command.html'), /command-polish\.css\?v=/);
console.log('r306-tablet-width: passed');
