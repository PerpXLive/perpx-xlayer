// Writes the compiled contracts to launch.json, for launch.html. Run from contracts/ after forge build.
import { readFileSync, writeFileSync } from 'node:fs';
const code = Object.fromEntries(['QuantumLock', 'PerpXEngine', 'PerpXHook'].map((n) => [n, JSON.parse(readFileSync(`out/${n}.sol/${n}.json`)).bytecode.object]));
writeFileSync('../launch.json', JSON.stringify(code));
for (const [n, c] of Object.entries(code)) console.log(n, c.length / 2 - 1, 'bytes');
