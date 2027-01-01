// Checks that the contracts on X Layer came from this code. Run `npx forge build` first, then `node script/verify.mjs`.
// Each address is a hash of its contract's code and settings, so a matching address means matching code and settings.
import { readFileSync } from 'node:fs';
import { bytes, hex, keccak } from '../../lock.js';
const GUARDIAN = '0xcafe106db6816946bfea73d80819d4e096cf2f11', FACTORY = '4e59b44847b379578588920ca78fbf26c0b4956c', HOOK_SALT = 6130;
const USDT0 = '0x779Ded0c9e1022225f8E0630b35a9b54bE713736', XBTC = '0xb7C00000bcDEeF966b20B3D884B98E64d2b06b4f', BTC_USD = '0x4D6f6488a2B3a5f7b088f276887f608a1e9805c4', MANAGER = '0x360E68faCcca8cA495c1B759Fd9EEe466db9FB32';
const LOCK = '0x14e04de78928641e13b384c6f292704fec8596e5', ENGINE = '0x901e60a6c72d25c30879c00a8f94044179532d59', HOOK = '0xbf4805515812b4bfb81e5c277d0c4dba2d92a0c0';
const word = (v) => BigInt(v).toString(16).padStart(64, '0');
const code = (n, args) => JSON.parse(readFileSync(new URL(`../out/${n}.sol/${n}.json`, import.meta.url))).bytecode.object + args.map(word).join('');
const address = (salt, init) => '0x' + hex(keccak(bytes('0xff' + FACTORY + word(salt) + hex(keccak(bytes(init))).slice(2)))).slice(-40);
let bad = 0;
for (const [name, at, salt, args] of [['QuantumLock', LOCK, 0, [USDT0]], ['PerpXEngine', ENGINE, 0, [LOCK, BTC_USD, GUARDIAN, 6, 5e6, 5000e6, 1]], ['PerpXHook', HOOK, HOOK_SALT, [MANAGER, ENGINE, XBTC]]]) {
  const same = address(salt, code(name, args)) === at;
  const r = await (await fetch('https://rpc.xlayer.tech', { method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify({ jsonrpc: '2.0', id: 1, method: 'eth_getCode', params: [at, 'latest'] }) })).json();
  const there = r.result?.length > 2; bad |= !same || !there;
  console.log(name, at, same ? 'matches this code' : 'DOES NOT MATCH', there ? 'and is on X Layer' : 'but is NOT on X Layer');
}
process.exitCode = bad;
