import { B, FONT, R, fit, packets, still, usd } from './wave.js';
import { MARKETS, book, candles, fmt, fresh, setPrice, ticker, trades } from './feed.js';
import { CAP, FEE, HOLD, see, seeCandles, value } from './engine.js';
import { dayChange } from './home.js';
const $ = (i) => document.getElementById(i), on = (i, e, f) => $(i).addEventListener(e, f);
const NAME = { '-1': 'Short', 0: 'Long and short', 1: 'Long' }, TONE = { '-1': 'dn', 0: '', 1: 'up' }, BARS = { '1m': 6e4, '5m': 3e5, '15m': 9e5, '1H': 36e5 };
let cur = MARKETS[0], bar = '1m', side = 0, cash = 1000, pos = [], list = [], hover = null, loading = 0;

// Play money is kept in this browser only.
const save = () => { try { localStorage.setItem('perpx-play', JSON.stringify({ cash, pos })); } catch {} };
try { const d = JSON.parse(localStorage.getItem('perpx-play')); if (d && Number.isFinite(d.cash) && Array.isArray(d.pos)) ({ cash, pos } = d); } catch {}
const market = (o) => MARKETS.find((m) => m.s === o.s), mine = () => pos.find((o) => o.s === cur.s);
const say = (t) => { $('msg').textContent = t; };

export function pick(s) {
  const m = MARKETS.find((m) => m.s === s) || cur;
  if (m !== cur || !list.length) { cur = m; list = []; $('asks').innerHTML = $('bids').innerHTML = $('prints').innerHTML = ''; $('mid').textContent = '–'; load(); }
  $('mkt').value = cur.s; $('whatif').value = 0; paint();
}
async function load() {
  const m = cur, b = bar, n = ++loading;
  try { const c = await candles(m, b, 300); if (n === loading) { list = c; paint(); } } catch { /* pull() tries again */ }
}
/** Once a second: the newest candles, the order book and the latest trades. */
export async function pull() {
  const m = cur, b = bar, same = () => m === cur && b === bar;
  if (!list.length) await load();
  await Promise.allSettled([
    candles(m, b, 3).then((c) => { if (!c.length) return; setPrice(m, c.at(-1)[4]); if (!same() || !list.length) return; const first = c[0][0]; if (first > list.at(-1)[0] + BARS[b]) return load(); list = list.filter((k) => k[0] < first).concat(c).slice(-300); }),
    book(m).then((k) => { if (same()) depth(k); }),
    trades(m).then((t) => { if (same()) prints(t); }),
  ]);
  settle(); paint();
}
/** Every few seconds: the day's figures, and every price that open positions in any market have passed. */
export async function pullAll() {
  await Promise.allSettled(MARKETS.filter((m) => m === cur || pos.some((o) => o.s === m.s)).map(ticker));
  await Promise.allSettled([...new Set(pos.map(market))].map(async (m) => {
    const held = pos.filter((o) => o.s === m.s), old = held.some((o) => Date.now() - o.at > 290 * 6e4);
    for (const c of await Promise.all([candles(m, '1m', 300), ...(old ? [candles(m, '1H', 300)] : [])])) held.forEach((o) => seeCandles(o, c));
  }));
  settle();
}
function settle() {
  for (const o of pos) {
    const m = market(o); if (!fresh(m)) continue;
    see(o, m.p);
    if (value(o, m.p).net <= 0) { pos = pos.filter((z) => z !== o); say(`Your ${o.s} trade shrank to nothing and closed at $0.`); }
  }
  save();
}

const amount = (q) => (q < 0.0001 ? '<0.0001' : q.toLocaleString('en-US', { maximumFractionDigits: q < 1 ? 4 : 2 }));
function depth(k) {
  const row = ([p, q], max, c) => `<div class="lv ${c}"><i style="width:${((q / max) * 100).toFixed(0)}%"></i><span>${fmt(cur, +p)}</span><span>${amount(+q).replace('<', '&lt;')}</span></div>`;
  const a = k.asks.slice(0, 11), b = k.bids.slice(0, 11), max = Math.max(...a.concat(b).map((v) => +v[1]));
  $('asks').innerHTML = a.reverse().map((v) => row(v, max, 'dn')).join(''); $('bids').innerHTML = b.map((v) => row(v, max, 'up')).join('');
}
const clock = (t, s) => new Date(t).toLocaleTimeString([], { hour: '2-digit', minute: '2-digit', ...(s && { second: '2-digit' }), hour12: false });
function prints(t) {
  $('prints').innerHTML = t.slice(0, 24).map((v) => `<div class="lv ${v.side === 'buy' ? 'up' : 'dn'}"><span>${fmt(cur, +v.px)}</span><span>${amount(+v.sz).replace('<', '&lt;')}</span><span>${clock(+v.ts, true)}</span></div>`).join('');
}

function chart() {
  const m = cur, [x, W, H] = fit($('candles')); if (!W) return;
  x.font = `13px ${FONT}`; x.textBaseline = 'middle';
  if (!list.length) { x.fillStyle = '#a3a3a8'; x.textAlign = 'center'; x.fillText('Loading live prices from OKX', W / 2, H / 2); return; }
  const w = W < 600 ? 7 : 9, R0 = W - 76, h = list.slice(-Math.floor((R0 - 8) / w)), hi = Math.max(...h.map((c) => c[2])), lo = Math.min(...h.map((c) => c[3])), pad = (hi - lo) * 0.08 || 1, base = H - 26, Y = (v) => base - ((v - lo + pad) / (hi - lo + 2 * pad)) * (base - 24);
  for (let i = 1; i < 5; i++) { const v = lo + ((hi - lo) * i) / 5, y = Y(v); x.fillStyle = '#1c1c20'; x.fillRect(0, y, R0, 1); if (Math.abs(y - Y(m.p)) > 18) { x.fillStyle = '#a3a3a8'; x.fillText(fmt(m, v), W - 70, y); } }
  x.textAlign = 'center'; const gap = Math.ceil(90 / w);
  h.forEach((c, i) => {
    const X = i * w + 4, c0 = c[4] >= c[1] ? B : R; x.fillStyle = c0;
    x.fillRect(X + w / 2 - 1, Y(c[2]), 1, Math.max(1, Y(c[3]) - Y(c[2]))); x.fillRect(X + 1, Y(Math.max(c[1], c[4])), w - 3, Math.max(1, Math.abs(Y(c[1]) - Y(c[4]))));
    if ((c[0] / BARS[bar]) % gap === 0 && X > 24 && X < R0 - 24) { x.fillStyle = '#a3a3a8'; x.fillText(clock(c[0]), X + w / 2, H - 11); }
  });
  x.textAlign = 'left'; const o = mine();
  if (o && o.entry < hi + pad && o.entry > lo - pad) { x.setLineDash([5, 5]); x.strokeStyle = '#fff'; x.beginPath(); x.moveTo(0, Y(o.entry)); x.lineTo(R0, Y(o.entry)); x.stroke(); x.setLineDash([]); x.fillStyle = '#fff'; x.fillText('Your entry', 8, Y(o.entry) - 11); }
  const k = hover && hover[0] < R0 ? h[Math.floor((hover[0] - 4) / w)] : null;
  if (k) { x.fillStyle = '#77777e'; x.fillRect(hover[0], 0, 1, base); x.fillRect(0, hover[1], R0, 1); x.fillStyle = '#fff'; x.fillText(`${clock(k[0])}   Open ${fmt(m, k[1])}   High ${fmt(m, k[2])}   Low ${fmt(m, k[3])}   Close ${fmt(m, k[4])}`, 8, 12); }
  const y = Math.min(base, Math.max(12, Y(m.p))); x.fillStyle = fresh(m) ? '#fff' : '#77777e'; x.fillRect(R0, y - 11, 76, 22); x.fillStyle = '#000'; x.fillText(fmt(m), W - 70, y + 1);
}

const draft = () => ({ s: cur.s, side, lev: +$('tl').value, margin: Math.max(0, +$('margin').value || 0), entry: cur.p, lo: cur.p, hi: cur.p, at: Date.now() });
const dl = (rows) => rows.map(([k, v]) => `<div><dt>${k}</dt><dd>${v}</dd></div>`).join('');
function ticket() {
  const d = draft(), size = d.margin * d.lev, live = fresh(cur);
  $('tlo').textContent = d.lev + 'x'; [['long', 1], ['dual', 0], ['short', -1]].forEach(([i, v]) => $(i).setAttribute('aria-pressed', side === v));
  $('go').textContent = live ? `${NAME[side]} ${cur.s}` : 'Waiting for live prices'; $('go').disabled = !live;
  $('sum').innerHTML = dl([['Position size', usd(size, 0)], ...(side ? [['Starts to shrink', `${side > 0 ? 'Below' : 'Above'} ${fmt(cur)}`], ['Ordinary perp liquidates at', fmt(cur, cur.p * (1 - (side * 0.5) / d.lev))]] : [['You win if', 'The price moves one way'], ['You lose if', 'It goes back and forth']]), ['Most you can be paid', usd(d.margin * CAP)], ['Fees to open and close', usd(size * FEE * 2)], ['Fee for each day held', usd(size * HOLD)], ['Most you can lose', usd(d.margin + size * FEE)]]);
}
function whatIf() {
  const r = +$('whatif').value / 1000, o = mine() || draft();
  $('wo').textContent = (r < 0 ? '−' : r > 0 ? '+' : '') + Math.abs(r * 100).toFixed(1) + '%';
  $('wr').innerHTML = cur.p && o.margin ? `${mine() ? 'Your trade' : 'This order'} would be worth <b>${usd(value(o, cur.p * (1 + r)).net)}</b>` : '';
}
function positions() {
  const ids = pos.map((o) => o.at).join(), box = $('poss');
  if (box.dataset.k !== ids || !box.childElementCount) { box.dataset.k = ids; box.innerHTML = pos.length ? pos.map((o) => `<div class="pos"><div></div><div></div><div></div><div></div><button class="out" data-id="${o.at}">Close</button></div>`).join('') : '<p class="empty">No open positions.</p>'; }
  pos.forEach((o, i) => {
    const m = market(o), v = value(o, m.p || o.entry), pl = v.net - o.margin, d = box.children[i].children;
    [`<span class="${TONE[o.side]}">${NAME[o.side]} ${o.s}</span><small>${o.lev}x from ${fmt(m, o.entry)}</small>`, `${usd(v.net)}<small>Worth now, after fees</small>`, `<span class="${pl < 0 ? 'dn' : 'up'}">${pl < 0 ? '' : '+'}${usd(pl)}</span><small>Profit or loss</small>`, `${Math.round(v.size * 100)}% of size<div class="mass"><i style="width:${v.size * 100}%"></i></div><small>${o.side ? 'Left in the trade' : v.legs.map((l) => `${l.s > 0 ? 'Long' : 'Short'} half ${Math.round(l.size * 100)}%`).join(', ')}</small>`].forEach((t, j) => { d[j].innerHTML = t; });
    d[4].disabled = !fresh(m);
  });
}
export function paint() {
  const m = cur, live = fresh(m);
  $('px').textContent = fmt(m); $('live').textContent = live ? 'Live' : 'Reconnecting'; $('live').classList.toggle('off', !live);
  if (live) $('mid').textContent = fmt(m);
  $('stats').innerHTML = dl([['24h change', dayChange(m)], ['24h high', fmt(m, m.high)], ['24h low', fmt(m, m.low)], ['Play balance', usd(cash)], ['In positions', usd(pos.reduce((s, o) => s + value(o, market(o).p || o.entry).net, 0))]]);
  chart(); ticket(); whatIf(); positions(); if (still) frame(0);
}
// The position in this market as two waves. With none open, the order being typed.
const amp = [1, 1];
export function frame(n) {
  const o = mine(), d = o || draft(); if (!cur.p) return;
  const legs = value(d, cur.p * (1 + $('whatif').value / 1000)).legs, full = d.margin / legs.length || 1;
  const now = [-1, 1].map((s) => legs.find((l) => l.s === s)?.v ?? 0);
  now.forEach((v, i) => { amp[i] += (v / full - amp[i]) * (still ? 1 : 0.14); });
  packets($('state'), n, amp, now.map((v, i) => (d.side && d.side !== (i ? 1 : -1) ? '' : `${i ? 'Long' : 'Short'} ${usd(v)}`)));
  const t = o ? (o.side ? 'Your trade has picked one side.' : 'Your trade is in both states. Price moves decide which half grows.') : 'How this order would start.';
  if ($('statet').textContent !== t) $('statet').textContent = t;
}

MARKETS.forEach((m) => $('mkt').add(new Option(`${m.s} perp`, m.s)));
$('tf').innerHTML = Object.keys(BARS).map((b) => `<button type="button" data-b="${b}" aria-pressed="${b === bar}">${b.toLowerCase()}</button>`).join('');
on('tf', 'click', (e) => { const b = e.target.dataset.b; if (!b || b === bar) return; bar = b; list = []; [...$('tf').children].forEach((c) => c.setAttribute('aria-pressed', c.dataset.b === b)); chart(); load(); });
on('mkt', 'change', (e) => { history.replaceState(null, '', '#trade-' + e.target.value); pick(e.target.value); });
on('ticket', 'submit', (e) => {
  e.preventDefault(); const o = draft(), fee = o.margin * o.lev * FEE;
  if (!fresh(cur)) return say('Waiting for a live price.');
  if (!(o.margin >= 5)) return say('The smallest margin is $5.');
  if (o.margin + fee > cash) return say(`That needs ${usd(o.margin + fee)} with the fee. You have ${usd(cash)} of play money free.`);
  if (mine()) return say(`Close your ${cur.s} position before opening another.`);
  cash -= o.margin + fee; pos.push(o); $('whatif').value = 0; say(`${NAME[side]} ${cur.s} opened at ${fmt(cur)}.`); save(); paint();
});
on('poss', 'click', (e) => { const o = pos.find((o) => o.at === +e.target.dataset.id); if (!o || !fresh(market(o))) return; const v = value(o, market(o).p).net; cash += v; pos = pos.filter((z) => z !== o); say(`Closed for ${usd(v)}, from ${usd(o.margin)} put in.`); save(); paint(); });
on('reset', 'click', () => { cash = 1000; pos = []; say('Back to $1,000 of play money.'); save(); paint(); });
[['long', 1], ['dual', 0], ['short', -1]].forEach(([i, v]) => on(i, 'click', () => { side = v; ticket(); whatIf(); if (still) frame(0); }));
['margin', 'tl', 'whatif'].forEach((i) => on(i, 'input', () => { ticket(); whatIf(); if (still) frame(0); }));
on('candles', 'pointermove', (e) => { const r = e.currentTarget.getBoundingClientRect(); hover = [e.clientX - r.left, e.clientY - r.top]; chart(); });
on('candles', 'pointerleave', () => { hover = null; chart(); });
