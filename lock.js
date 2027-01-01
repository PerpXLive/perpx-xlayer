// The quantum lock: one-time hash-based signatures (Winternitz, 67 chains of 15 keccak256 steps).
// Matches contracts/src/QuantumLock.sol. Forging one means running a hash backwards.
const RC = [1n, 0x8082n, 0x800000000000808an, 0x8000000080008000n, 0x808bn, 0x80000001n, 0x8000000080008081n, 0x8000000000008009n, 0x8an, 0x88n, 0x80008009n, 0x8000000an, 0x8000808bn, 0x800000000000008bn, 0x8000000000008089n, 0x8000000000008003n, 0x8000000000008002n, 0x8000000000000080n, 0x800an, 0x800000008000000an, 0x8000000080008081n, 0x8000000000008080n, 0x80000001n, 0x8000000080008008n];
const ROT = [0, 1, 62, 28, 27, 36, 44, 6, 55, 20, 3, 10, 43, 25, 39, 41, 45, 15, 21, 8, 18, 2, 61, 56, 14].map(BigInt);
const MASK = (1n << 64n) - 1n;
const rotl = (v, n) => (n ? ((v << n) | (v >> (64n - n))) & MASK : v);

/** keccak256 of a Uint8Array, as a Uint8Array. */
export function keccak(data) {
  const padded = new Uint8Array((Math.floor(data.length / 136) + 1) * 136);
  padded.set(data);
  padded[data.length] = 1;
  padded[padded.length - 1] |= 128;
  const view = new DataView(padded.buffer), a = Array(25).fill(0n), b = Array(25), c = Array(5);
  for (let off = 0; off < padded.length; off += 136) {
    for (let i = 0; i < 17; i++) a[i] ^= view.getBigUint64(off + i * 8, true);
    for (const rc of RC) {
      for (let x = 0; x < 5; x++) c[x] = a[x] ^ a[x + 5] ^ a[x + 10] ^ a[x + 15] ^ a[x + 20];
      for (let x = 0; x < 5; x++) {
        const d = c[(x + 4) % 5] ^ rotl(c[(x + 1) % 5], 1n);
        for (let y = 0; y < 25; y += 5) a[x + y] ^= d;
      }
      for (let x = 0; x < 5; x++) for (let y = 0; y < 5; y++) b[y + 5 * ((2 * x + 3 * y) % 5)] = rotl(a[x + 5 * y], ROT[x + 5 * y]);
      for (let y = 0; y < 25; y += 5) for (let x = 0; x < 5; x++) a[x + y] = b[x + y] ^ (~b[((x + 1) % 5) + y] & MASK & b[((x + 2) % 5) + y]);
      a[0] ^= rc;
    }
  }
  const out = new Uint8Array(32), o = new DataView(out.buffer);
  for (let i = 0; i < 4; i++) o.setBigUint64(i * 8, a[i], true);
  return out;
}

export const CHAINS = 67, TOP = 15;
export const hex = (u) => '0x' + [...u].map((v) => v.toString(16).padStart(2, '0')).join('');
export const bytes = (h) => Uint8Array.from(h.slice(2).match(/../g) || [], (v) => parseInt(v, 16));
const join = (...p) => { const u = new Uint8Array(p.reduce((n, x) => n + x.length, 0)); let i = 0; for (const x of p) { u.set(x, i); i += x.length; } return u; };
const word = (v) => bytes('0x' + BigInt(v).toString(16).padStart(64, '0'));
const climb = (seed, chain, from, to, v) => { for (let s = from; s < to; s++) v = keccak(join(seed, Uint8Array.of(chain, s), v)); return v; };

/** The one-time key number `n` that belongs to a 32-byte master secret. */
export function makeKey(master, n) {
  const seed = keccak(join(master, word(n), Uint8Array.of(255)));
  const secret = Array.from({ length: CHAINS }, (_, i) => keccak(join(master, word(n), Uint8Array.of(i))));
  return { seed, secret, id: keccak(join(seed, ...secret.map((s, i) => climb(seed, i, 0, TOP, s)))) };
}

/** What gets signed. Any change to any part gives different digits. */
export const digest = ({ chainId, lock, owner, to, amount, nonce, next }) =>
  keccak(join(word(chainId), word(lock), word(owner), word(to), word(amount), word(nonce), next));

/** 64 digits of the message, then 3 that count down as the others count up. */
export function digits(m) {
  const d = [...m].flatMap((v) => [v >> 4, v & 15]), sum = d.reduce((n, v) => n + TOP - v, 0);
  return [...d, sum >> 8, (sum >> 4) & 15, sum & 15];
}
export const sign = (key, m) => digits(m).map((d, i) => climb(key.seed, i, 0, d, key.secret[i]));
export const recover = (seed, sig, m) => keccak(join(seed, ...digits(m).map((d, i) => climb(seed, i, d, TOP, sig[i]))));
