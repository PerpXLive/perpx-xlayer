// The play-money engine. Same rules as contracts/src/PerpXEngine.sol: a position depends only on
// its entry price, the lowest and highest price since, and the price now.
export const FEE = 0.0005, HOLD = 0.001, CAP = 5;
export const sides = (side) => (side ? [side] : [1, -1]);

/** Value and share of size left for one leg with margin m. */
function leg(s, m, o, lo, hi, p) {
  const L = o.lev, worst = s > 0 ? lo : hi, r = s > 0 ? worst / o.entry : o.entry / worst;
  return { s, v: m * r ** L * (1 + (s * L * (p - worst)) / worst), size: s > 0 ? r ** (L - 1) : r ** (L + 1) };
}
/** A position at price p. Prices it has not seen yet count as seen, which is what "what if" needs. */
export function value(o, p, now = Date.now()) {
  const list = sides(o.side), lo = Math.min(o.lo, p), hi = Math.max(o.hi, p);
  const legs = list.map((s) => leg(s, o.margin / list.length, o, lo, hi, p));
  const raw = legs.reduce((n, l) => n + l.v, 0), size = legs.reduce((n, l) => n + l.size, 0) / legs.length;
  const fees = o.margin * o.lev * (FEE + (HOLD * (now - o.at)) / 864e5);
  return { legs, size, net: Math.max(0, Math.min(raw, o.margin * CAP) - fees) };
}
export function see(o, lo, hi = lo) { o.lo = Math.min(o.lo, lo); o.hi = Math.max(o.hi, hi); }
/** Only candles that began after the position opened, so it is never trimmed by an older price. */
export function seeCandles(o, list) { for (const [t, , h, l] of list) if (t >= o.at) see(o, l, h); }
