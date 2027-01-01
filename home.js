import { B, FONT, R, fit, packets, still, usd } from './wave.js';
import { digest, digits, hex, makeKey, recover, sign } from './lock.js';
import { MARKETS, candles, fmt, fresh, ticker } from './feed.js';
const $ = (i) => document.getElementById(i), on = (i, e, f) => $(i).addEventListener(e, f);
const figs = (id, list) => { $(id).innerHTML = list.map(([n, t]) => `<div><b>${n}</b>${t}</div>`).join(''); };

// Cliff against curve. Trimming keeps leverage at its starting level, so margin left is (1 - fall)^leverage.
function cliff() {
  const L = +$('lev').value, d = +$('fall').value / 1000, liq = 0.5 / L, left = 100 * (1 - d) ** L, back = left * (1 + (L * d) / (1 - d)), out = d >= liq, cash = 100 * (0.5 - 0.005 * L);
  $('fallo').textContent = (d * 100).toFixed(1) + '%';
  const s = $('cliff'), W = s.clientWidth || 500, H = 330, X = (v) => 8 + (v / 0.1) * (W - 16), Y = (v) => 28 + (1 - v) * (H - 62), size = (1 - d) ** (L - 1), right = d > 0.06;
  let p = ''; for (let i = 0; i <= 100; i++) p += (i ? 'L' : 'M') + X(i / 1000).toFixed(1) + ' ' + Y((1 - i / 1000) ** (L - 1)).toFixed(1);
  s.setAttribute('viewBox', `0 0 ${W} ${H}`);
  s.innerHTML = `<path d="M8 ${Y(0)}H${W - 8}" stroke="#000"/><path d="M${X(0)} ${Y(1)}H${X(liq)}V${Y(0)}" fill="none" stroke="#000" stroke-width="2" stroke-dasharray="5 5"/><path d="${p}L${X(0.1)} ${Y(0)}L8 ${Y(0)}Z" opacity=".12"/><path d="${p}" fill="none" stroke="#000" stroke-width="4"/><path d="M${X(d)} ${Y(0)}V${Y(size)}" stroke="#000"/><circle cx="${X(d)}" cy="${Y(size)}" r="9"/><g font-size="15" font-weight="500"><text x="${L < 10 ? X(0) : X(liq) + 10}" y="${L < 10 ? 18 : Y(1) + 6}">Ordinary perp liquidated at −${(liq * 100).toFixed((liq * 100) % 1 ? 1 : 0)}%</text><text x="${X(d) + (right ? -6 : 14)}" y="${Y(size) + (L < 10 ? 34 : -16)}" text-anchor="${right ? 'end' : 'start'}">${Math.round(size * 100)}% of size left</text><text x="8" y="${H - 10}">Entry</text><text x="${W - 8}" y="${H - 10}" text-anchor="end">−10%</text></g>`;
  $('res').innerHTML = `<div>PerpX, if the price then returns to entry<b>${usd(back, 0)}</b>${usd(left, 0)} at the low, still open</div><div>Ordinary perp<b>${out ? usd(cash, 0) : '$100'}</b>${out ? 'Liquidated, out of the trade' : 'Survives and returns to entry'}</div>`;
}

// Both directions at once: $50 each side at 20x. The losing half is trimmed, the winning half is not.
const longHalf = (r) => (r > 0 ? 50 * (1 + 20 * r) : 50 * (1 + r) ** 20), shortHalf = (r) => (r < 0 ? 50 * (1 - 20 * r) : 50 * (1 + r) ** -20);
const move = () => +$('mv').value / 1000;
function wave() {
  const r = move(), s = $('wave'), W = s.clientWidth || 500, H = 340, X = (v) => 8 + ((v + 0.1) / 0.2) * (W - 16), Y = (v) => H - 34 - (v / 190) * (H - 60), sum = (v) => longHalf(v) + shortHalf(v), t = sum(r), end = r > 0.03 ? 'end' : r < -0.03 ? 'start' : 'middle';
  const ln = (f) => Array.from({ length: 81 }, (_, i) => i / 400 - 0.1).map((v, i) => (i ? 'L' : 'M') + X(v).toFixed(1) + ' ' + Y(f(v)).toFixed(1)).join('');
  s.setAttribute('viewBox', `0 0 ${W} ${H}`);
  s.innerHTML = `<path d="M8 ${Y(0)}H${W - 8}" stroke="#fff"/><path d="M8 ${Y(100)}H${W - 8}" stroke="#fff" stroke-dasharray="2 6"/><path d="${ln(longHalf)}" fill="none" stroke="${B}" stroke-width="4"/><path d="${ln(shortHalf)}" fill="none" stroke="${R}" stroke-width="4"/><path d="${ln(sum)}" fill="none" stroke="#fff" stroke-width="5"/><path d="M${X(r)} ${Y(0)}V${Y(t)}" stroke="#fff"/><circle fill="#fff" cx="${X(r)}" cy="${Y(t)}" r="9"/><g fill="#fff" font-size="15" font-weight="500"><text x="${X(r)}" y="${Y(t) - 18}" text-anchor="${end}">Together ${usd(t, 0)}</text><text x="${W - 8}" y="${Y(shortHalf(0.1)) - 10}" text-anchor="end" fill="${R}">Short half</text><text x="8" y="${Y(longHalf(-0.1)) - 10}" fill="${B}">Long half</text><text x="8" y="${H - 8}">−10%</text><text x="${X(0)}" y="${H - 8}" text-anchor="middle">Entry</text><text x="${W - 8}" y="${H - 8}" text-anchor="end">+10%</text></g>`;
  figs('both2', [[(r < 0 ? '−' : r > 0 ? '+' : '') + Math.abs(r * 100).toFixed(1) + '%', 'Price move from entry'], [usd(shortHalf(r)), 'Short half, from $50'], [usd(longHalf(r)), 'Long half, from $50'], [usd(t), 'Together, from $100']]);
}
const amp = [1, 1];
function psi(n) {
  [shortHalf(move()), longHalf(move())].forEach((v, i) => { amp[i] += (v / 50 - amp[i]) * (still ? 1 : 0.14); });
  packets($('psi'), n, amp, [`Short ${usd(amp[0] * 50, 0)}`, `Long ${usd(amp[1] * 50, 0)}`]);
}

// The quantum lock, running the same code the contract is tested against.
let key, next, sig, signed;
const order = (cents) => digest({ chainId: 196, lock: 1, owner: 2, to: 3, amount: Math.round(cents), nonce: 0, next: next.id });
function signNow() {
  const r = crypto.getRandomValues(new Uint8Array(32));
  key = makeKey(r, 0); next = makeKey(r, 1);
  signed = Math.max(0, +$('amt').value || 0);
  sig = sign(key, order(signed * 100)); check();
}
function check() {
  if (!sig) return;
  const now = Math.max(0, +$('amt').value || 0), m = order(now * 100), a = digits(order(signed * 100)), b = digits(m);
  const ok = hex(recover(key.seed, sig, m)) === hex(key.id), bad = a.filter((v, i) => v !== b[i]).length;
  const s = $('bars'), W = s.clientWidth || 600, H = 220, w = W / 67;
  s.setAttribute('viewBox', `0 0 ${W} ${H}`);
  s.innerHTML = a.map((v, i) => { const h = 8 + (v / 15) * (H - 16), h2 = 8 + (b[i] / 15) * (H - 16), x = (i * w).toFixed(2), bw = (w * 0.66).toFixed(2); return `<rect x="${x}" y="${H - h}" width="${bw}" height="${h}" fill="${v === b[i] ? '#000' : '#d3d3d8'}"/>` + (v === b[i] ? '' : `<rect x="${x}" y="${H - h2 - 3}" width="${bw}" height="6" fill="#d8311f"/>`); }).join('');
  $('verdict').innerHTML = ok ? `<b>The lock opens</b>All 67 pieces of the signature fit a withdrawal of ${usd(signed)}.` : `<b class="no">Rejected</b>The signature is for ${usd(signed)}, not ${usd(now)}. ${bad} of its 67 pieces don’t fit.`;
  $('kid').textContent = hex(key.id).slice(0, 18) + '…';
}

// Where the crowd is: one dot for each slice of open trades, landing like particles on a screen.
const dots = [-0.5, 0.5].map((c, s) => {
  let q = 7 + s * 90; const rnd = () => (q = (q * 16807) % 2147483647) / 2147483647, list = [];
  while (list.length < 1700) { const u = (rnd() + rnd() + rnd() - 1.5) * 0.62; if (rnd() < 0.5 + 0.5 * Math.cos(u * 42)) list.push([c + u, rnd(), 0.7 + rnd()]); }
  return list;
});
function crowd() {
  const a = +$('crowd').value / 100, g = Math.abs(2 * a - 1), heavy = a >= 0.5 ? 'longs' : 'shorts', [x, W, H] = fit($('dots')); if (!W) return;
  const even = g < 0.005;
  [1 - a, a].forEach((w, s) => {
    x.fillStyle = s ? B : R; const k = W < 600 ? 0.8 : 1.25;
    dots[s].slice(0, Math.round(w * 1700)).forEach(([u, v, r]) => { x.beginPath(); x.arc(W / 2 + u * W * 0.5, 44 + v * (H - 54), r * k, 0, 7); x.fill(); });
    x.font = `500 17px ${FONT}`; x.textAlign = 'center'; x.fillText(`${s ? 'Longs' : 'Shorts'} ${Math.round(w * 100)}%`, W * (s ? 0.75 : 0.25), 22);
  });
  figs('figs', [[Math.round(g * 100) + '%', 'Imbalance'], [(g * 0.1).toFixed(3) + '%', even ? 'Extra daily fee' : `Extra daily fee for ${heavy}`], [(0.05 + 0.25 * g).toFixed(2) + '%', even ? 'Swap fee, either way' : `Swap fee to ${heavy === 'longs' ? 'buy' : 'sell'} with the crowd`], ['0.05%', even ? 'Base swap fee' : `Swap fee to ${heavy === 'longs' ? 'sell' : 'buy'} against it`]]);
}

// Live prices along the bottom of the first screen
const change = (m) => (m.open ? m.p / m.open - 1 : 0);
export const pct = (v) => `<span class="${v < 0 ? 'dn' : 'up'}">${v < 0 ? '−' : '+'}${Math.abs(v * 100).toFixed(2)}%</span>`;
export const dayChange = (m) => (m.open ? pct(change(m)) : '–');
$('tape').innerHTML = MARKETS.map((m) => `<a href="#trade-${m.s}"><span>${m.s} <i></i></span><b>–</b><svg viewBox="0 0 86 42" aria-hidden="true"><path fill="none" stroke="currentColor" stroke-width="2" stroke-linejoin="round"/></svg></a>`).join('');
function tape() {
  MARKETS.forEach((m, i) => {
    const e = $('tape').children[i], v = [...m.spark, m.p].filter(Boolean), lo = Math.min(...v), hi = Math.max(...v);
    e.querySelector('b').textContent = fresh(m) ? fmt(m) : '–'; e.querySelector('i').innerHTML = fresh(m) ? dayChange(m) : '';
    e.querySelector('path').setAttribute('d', v.length > 1 && fresh(m) ? v.map((p, j) => (j ? 'L' : 'M') + ((j / (v.length - 1)) * 86).toFixed(1) + ' ' + (38 - ((p - lo) / (hi - lo || 1)) * 34).toFixed(1)).join('') : '');
  });
  $('src').textContent = MARKETS.some(fresh) ? 'Live prices from OKX. Lines show the last hour.' : 'Waiting for live prices from OKX.';
}
export async function pullHome() {
  await Promise.allSettled(MARKETS.map(async (m) => { await ticker(m); if (!(Date.now() - m.sparkAt < 60000)) { m.spark = (await candles(m, '1m', 60)).map((c) => c[4]); m.sparkAt = Date.now(); } }));
  tape();
}
const seen = { psi: false };
new IntersectionObserver((e) => { seen.psi = e.at(-1).isIntersecting; }).observe($('psi'));
new IntersectionObserver((e, o) => { if (e.at(-1).isIntersecting) { o.disconnect(); signNow(); } }, { rootMargin: '300px' }).observe($('lock'));
export const frame = (n) => { if (seen.psi) psi(n); };
export function draw() { cliff(); wave(); crowd(); check(); tape(); if (still) psi(0); }
on('lev', 'input', cliff); on('fall', 'input', cliff); on('crowd', 'input', crowd); on('amt', 'input', check); on('sign', 'click', signNow);
on('mv', 'input', () => { wave(); if (still) psi(0); });
