// Signs withdrawals with the website's own code, for QuantumLock.t.sol to check. node test/vectors.mjs
import { writeFileSync } from 'node:fs';
import { digest, digits, hex, keccak, makeKey, sign } from '../../lock.js';
const lock = '0x00000000000000000000000000000000000010c4', owner = '0x0000000000000000000000000000000000000b0b', to = '0x0000000000000000000000000000000000000e7e';
const master = keccak(new TextEncoder().encode('test only')), keys = [0, 1, 2, 3].map((n) => makeKey(master, n));
const out = { empty: hex(keccak(new Uint8Array())), long: hex(keccak(new Uint8Array(500).fill(7))), keys: keys.map((k) => hex(k.id)), seeds: keys.map((k) => hex(k.seed)), amounts: [], sigs: [], digits: [] };
[40e6, 1, 0].forEach((amount, n) => {
  const m = digest({ chainId: 31337, lock, owner, to, amount, nonce: n, next: keys[n + 1].id });
  out.amounts.push(amount); out.sigs.push(...sign(keys[n], m).map(hex)); out.digits.push(...digits(m));
});
writeFileSync(new URL('./lock-vectors.json', import.meta.url), JSON.stringify(out));
