// Real trading against the PerpX engine on X Layer, through the visitor's own wallet.
import { hex, keccak } from './lock.js';
const ENGINE = '0x901e60a6c72d25c30879c00a8f94044179532d59';
const USDT0 = '0x779Ded0c9e1022225f8E0630b35a9b54bE713736', CHAIN = '0xc4', RPC = 'https://rpc.xlayer.tech';
const $ = (i) => document.getElementById(i), eth = window.ethereum, E6 = 1000000n;
const sel = (s) => hex(keccak(new TextEncoder().encode(s))).slice(0, 10), word = (v) => BigInt(v).toString(16).padStart(64, '0');
const call = (sig, ...a) => sel(sig) + a.map(word).join('');
const ERR = Object.fromEntries(Object.entries({
  'PrivateRun()': 'This is a private run. Only the PerpX wallet can trade or add money for now.', 'Paused()': 'New trades are paused.', 'PoolFull()': 'The pool is too small for this trade right now. Try a smaller margin.', 'TooOneSided()': 'Too many trades already lean this way. Try a smaller margin, or both sides.',
  'DepositsFull()': 'The pool has reached its limit.', 'NotFilled()': 'Still waiting for the next Chainlink price.', 'AlreadyFilled()': 'This order has already been filled. Close it instead.', 'AlreadyClosing()': 'This position is already closing.',
  'Slippage()': 'The pool changed while you were deciding. Try again.', 'BadInput()': 'Check the amount. The smallest margin is $5.', 'NotSynced()': 'NOT_SYNCED',
}).map(([k, v]) => [sel(k), v]));
let me, side = 2, busy = false, S = null;

const send = (method, params = []) => eth.request({ method, params });
async function read(to, data, from) {
  const tx = { to, data, ...(from && { from }) };
  if (me) return send('eth_call', [tx, 'latest']);
  const r = await (await fetch(RPC, { method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify({ jsonrpc: '2.0', id: 1, method: 'eth_call', params: [tx, 'latest'] }) })).json();
  if (r.error) throw r.error; return r.result;
}
const words = (h) => (h.slice(2).match(/.{64}/g) || []).map((x) => BigInt('0x' + x));
const num = async (to, sig, ...a) => words(await read(to, call(sig, ...a)))[0];
const usd = (v) => (v < 0n ? '−$' : '$') + (Number(v < 0n ? -v : v) / 1e6).toLocaleString('en-US', { minimumFractionDigits: 2, maximumFractionDigits: 2 });
const units = (s) => { const m = /^(\d+)(?:\.(\d{1,6})\d*)?$/.exec(String(s).trim()); return m ? BigInt(m[1]) * E6 + BigInt((m[2] || '').padEnd(6, '0')) : 0n; };
const price = (v) => '$' + (Number(v) / 1e8).toLocaleString('en-US', { maximumFractionDigits: 0 });
const say = (t) => { $('msg').textContent = t; };
const rows = (r) => r.map(([k, v]) => `<div><dt>${k}</dt><dd>${v}</dd></div>`).join('');
/** Wallets put the contract's answer in different places, so look for a known one anywhere in the error. */
function why(e) {
  if (e.code === 4001) return 'You cancelled. Nothing was sent.';
  let t = ''; for (let x = e, i = 0; x && i < 5; x = x.data?.originalError || x.data || x.cause || x.error, i++) t += ' ' + (typeof x === 'string' ? x : `${x.message || ''} ${typeof x.data === 'string' ? x.data : ''}`);
  const k = Object.keys(ERR).find((s) => t.includes(s)); return k ? ERR[k] : `That didn’t work: ${e.message || e}`;
}
async function wait(tx) {
  for (let i = 0; i < 90; i++) { const r = await send('eth_getTransactionReceipt', [tx]); if (r) { if (r.status !== '0x1') throw new Error('the transaction failed on X Layer'); return; } await new Promise((r) => setTimeout(r, 1000)); }
  throw new Error('X Layer has not confirmed it yet. Check your wallet before trying again');
}
/** Tries the call for free first, so a trade that would be refused never costs gas. */
async function write(to, data, label) {
  if ((await send('eth_chainId')) !== CHAIN) throw new Error('switch your wallet back to X Layer');
  for (let i = 0; ; i++) {
    try { await read(to, data, me); break; } catch (e) {
      if (why(e) !== 'NOT_SYNCED' || i > 5) throw e;
      say('The contract is behind on prices. Sign once to bring it up to date.'); await wait(await send('eth_sendTransaction', [{ from: me, to: ENGINE, data: call('sync(uint256)', 100) }]));
    }
  }
  say(`${label} Check the details in your wallet, then sign.`);
  const tx = await send('eth_sendTransaction', [{ from: me, to, data }]); say('Sent. Waiting for X Layer to confirm it.'); await wait(tx);
}
async function spend(amount) {
  if ((await num(USDT0, 'balanceOf(address)', me)) < amount) throw new Error(`you need ${usd(amount)} of USDT0 on X Layer`);
  if ((await num(USDT0, 'allowance(address,address)', me, ENGINE)) < amount) await write(USDT0, call('approve(address,uint256)', ENGINE, amount), `First, let PerpX use exactly ${usd(amount)}.`);
}
const act = (f, done) => async (e) => {
  e?.preventDefault?.(); if (busy || !me) return; busy = true; paint();
  try { const m = await f(e); await load(); say(m || done); } catch (x) { say(why(x)); } finally { busy = false; paint(); }
};

async function load() {
  const g = (s, ...a) => num(ENGINE, s, ...a);
  const [count, last, balance, locked, supply, cap, next, longs, shorts, paused, feed] = await Promise.all(['count()', 'lastRound()', 'balance()', 'locked()', 'totalSupply()', 'maxDeposits()', 'nextId()', 'longReserve()', 'shortReserve()', 'opensPaused()', 'feed()'].map((s) => g(s)));
  const [round, now] = words(await read('0x' + word(feed).slice(-40), call('latestRoundData()')));
  const s = { count, balance, locked, supply, cap, longs, shorts, paused, now, seen: round > last ? count + 1n : count, mine: [], shares: 0n, usdt: 0n };
  if (me) {
    [s.shares, s.usdt] = await Promise.all([g('balanceOf(address)', me), num(USDT0, 'balanceOf(address)', me)]);
    const ids = Array.from({ length: Number(next) - 1 }, (_, i) => i + 1);
    for (let i = 0; i < ids.length; i += 20) await Promise.all(ids.slice(i, i + 20).map(async (id) => {
      const p = words(await read(ENGINE, call('positions(uint256)', id)));
      if (p[0] !== BigInt(me)) return;
      const filled = s.count > p[3];
      s.mine.push({ id, side: Number(p[1]), lev: p[2], open: p[3], close: p[4], margin: p[7], value: await g('valueOf(uint256)', id), entry: filled ? await g('priceAt(uint256)', p[3]) : 0n });
    }));
    s.mine.sort((a, b) => b.id - a.id);
  }
  S = s; paint();
}
const NAME = ['Long', 'Short', 'Long and short'];
function paint() {
  const m = units($('margin').value), lev = BigInt($('lev').value), size = m * lev, fee = size / 2000n;
  $('levo').textContent = lev + 'x';
  $('sum').innerHTML = rows([['Position size', usd(size)], ['You pay now', usd(m + fee)], ['Most you can be paid', usd(m * 5n)], ['Fee to close', usd(fee)], ['Fee for each day held', `${usd(size / 1000n)} to ${usd(size / 500n)}`], ['Most you can lose', usd(m + fee)]]);
  $('go').textContent = `Open ${NAME[side].toLowerCase()} BTC`;
  for (const i of ['go', 'put', 'take']) $(i).disabled = busy || !me || !S;
  if (!S) return;
  if (S.paused) $('go').disabled = true;
  if (!S.shares) $('take').disabled = true;
  const pool = S.balance - S.locked + S.longs + S.shorts, room = S.cap > S.balance ? S.cap - S.balance : 0n;
  $('stats').innerHTML = rows([['Latest Chainlink BTC price', price(S.now)], ['In the pool', usd(pool)], ...(me ? [['Your USDT0', usd(S.usdt)]] : [])]);
  $('pools').innerHTML = rows([['Room for new deposits', usd(room)], ...(S.shares ? [['Your share, if taken out now', usd((S.shares * (S.balance - S.locked)) / S.supply)]] : [])]);
  if (!me) return;
  $('list').innerHTML = S.mine.map((p) => {
    const [state, label, op] = S.seen <= p.open ? ['Waiting for the next price', 'Cancel', 'cancel'] : !p.close ? [S.count > p.open ? `From ${price(p.entry)}. Worth ${usd(p.value)} after fees, at the last recorded price` : 'Filled. Value shows once the price is recorded', 'Close', 'close'] : S.seen <= p.close ? ['Closing at the next price', '', ''] : ['Closed. Your money is ready', 'Collect', 'settle'];
    return `<div class="one"><div>${NAME[p.side]} BTC, ${p.lev}x, ${usd(p.margin)} margin<small>${state}</small></div>${op ? `<button class="out" data-op="${op}" data-id="${p.id}" ${busy ? 'disabled' : ''}>${label}</button>` : ''}</div>`;
  }).join('') || '<p class="empty">None yet.</p>';
}

$('connect').addEventListener('click', async () => {
  if (!ENGINE) return say('PerpX isn’t on X Layer yet.');
  if (!eth) return say('No wallet found. Open this page in your wallet’s own browser, or install its extension.');
  try {
    const [a] = await send('eth_requestAccounts');
    if ((await send('eth_chainId')) !== CHAIN) {
      try { await send('wallet_switchEthereumChain', [{ chainId: CHAIN }]); } catch (e) { if (e.code !== 4902) throw e; await send('wallet_addEthereumChain', [{ chainId: CHAIN, chainName: 'X Layer', nativeCurrency: { name: 'OKB', symbol: 'OKB', decimals: 18 }, rpcUrls: [RPC], blockExplorerUrls: ['https://www.oklink.com/xlayer'] }]); }
    }
    if ((await send('eth_chainId')) !== CHAIN) throw new Error('your wallet is not on X Layer');
    me = a; $('connect').textContent = `${me.slice(0, 6)}…${me.slice(-4)}`; await load(); say('');
  } catch (e) { say(why(e)); }
});
$('side').addEventListener('click', (e) => { if (!e.target.dataset.v) return; side = +e.target.dataset.v; [...$('side').children].forEach((b) => b.setAttribute('aria-pressed', b === e.target)); paint(); });
['margin', 'lev'].forEach((i) => $(i).addEventListener('input', paint));
$('trade').addEventListener('submit', act(async () => {
  const m = units($('margin').value), lev = BigInt($('lev').value); if (m < 5n * E6) throw new Error('the smallest margin is $5');
  await spend(m + (m * lev) / 2000n); await write(ENGINE, call('open(uint8,uint256,uint256)', side, m, lev), 'Now open the position.');
}, 'Ordered. It fills at the next Chainlink price.'));
$('pool').addEventListener('submit', act(async () => {
  const a = units($('amt').value); if (!a) throw new Error('enter an amount');
  const want = S.supply ? (((a * S.supply) / S.balance) * 995n) / 1000n : 0n;
  await spend(a); await write(ENGINE, call('deposit(uint256,uint256)', a, want), `Now add ${usd(a)} to the pool.`);
}, 'Added to the pool.'));
$('take').addEventListener('click', act(async () => {
  await load(); const out = (S.shares * (S.balance - S.locked)) / S.supply;
  await write(ENGINE, call('withdraw(uint256,uint256)', S.shares, (out * 995n) / 1000n), `Taking out about ${usd(out)}.`);
}, 'Taken out of the pool.'));
$('list').addEventListener('click', (e) => { const { op, id } = e.target.dataset; if (op) act(() => write(ENGINE, call(`${op}(uint256)`, id), { cancel: 'Cancelling the order.', close: 'Closing the position.', settle: 'Collecting your money.' }[op]), { cancel: 'Cancelled, with the fee returned.', close: 'It closes at the next Chainlink price. Come back then to collect.', settle: 'Paid out.' }[op])(); });
eth?.on?.('accountsChanged', () => location.reload()); eth?.on?.('chainChanged', () => location.reload());
paint();
if (ENGINE) { load().catch((e) => say(why(e))); setInterval(() => { if (!busy) load().catch(() => {}); }, 15000); } else say('PerpX isn’t on X Layer yet. This page switches on once it is.');
