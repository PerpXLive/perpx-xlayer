// Live OKX spot prices, through our own server's /okx/ relay (deploy/nginx.conf).
export const MARKETS = [['BTC', 1], ['ETH', 2], ['SOL', 2], ['OKB', 2]].map(([s, d]) => ({ s, d, id: s + '-USDT', p: 0, open: 0, high: 0, low: 0, at: 0, spark: [] }));
export const fmt = (m, v = m.p) => (v ? v.toLocaleString('en-US', { minimumFractionDigits: m.d, maximumFractionDigits: m.d }) : '–');
export const fresh = (m) => m.p > 0 && Date.now() - m.at < 12000;

async function get(path, query) {
  const r = await fetch(`okx/${path}?${new URLSearchParams(query)}`, { signal: AbortSignal.timeout(6000) });
  const j = await r.json();
  if (!r.ok || j.code !== '0') throw new Error(j.msg || r.status);
  return j.data;
}
/** Oldest first, as [time, open, high, low, close]. */
export const candles = async (m, bar, limit) => (await get('candles', { instId: m.id, bar, limit })).map((c) => c.slice(0, 5).map(Number)).reverse();
export const book = async (m) => (await get('books', { instId: m.id, sz: 11 }))[0];
export const trades = (m) => get('trades', { instId: m.id, limit: 24 });
export function setPrice(m, p) { m.p = p; m.at = Date.now(); }
export async function ticker(m) {
  const [t] = await get('ticker', { instId: m.id });
  setPrice(m, +t.last);
  m.open = +t.open24h; m.high = +t.high24h; m.low = +t.low24h;
}
