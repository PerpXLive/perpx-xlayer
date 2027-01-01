// Puts the contracts on X Layer from the visitor's own wallet, through the standard CREATE2 factory.
// Addresses follow from the code and the guardian, so a reload picks up where it stopped.
import { bytes, hex, keccak } from './lock.js';
const $ = (i) => document.getElementById(i), eth = window.ethereum;
const CHAIN = '0xc4', FACTORY = '0x4e59b44847b379578588920ca78fbf26c0b4956c';
const USDT0 = '0x779Ded0c9e1022225f8E0630b35a9b54bE713736', XBTC = '0xb7C00000bcDEeF966b20B3D884B98E64d2b06b4f';
const BTC_USD = '0x4D6f6488a2B3a5f7b088f276887f608a1e9805c4', MANAGER = '0x360E68faCcca8cA495c1B759Fd9EEe466db9FB32';
const MIN_MARGIN = 5e6, CAP = 5000e6, FLAGS = 0x20c0; // beforeInitialize, beforeSwap, afterSwap
const word = (v) => BigInt(v).toString(16).padStart(64, '0'), strip = (h) => h.slice(2), ZERO = '0x' + word(0);
const ask = (method, params = []) => eth.request({ method, params });
const create2 = (salt, codeHash) => '0x' + hex(keccak(bytes('0xff' + strip(FACTORY) + strip(salt) + strip(codeHash)))).slice(-40);
const say = (t) => { $('note').textContent = t; };
$('cap').textContent = `$${(CAP / 1e6).toLocaleString('en-US')}`;
let me, code, plan = [];

async function mine(codeHash) {
  for (let n = 0; ; n++) {
    const salt = '0x' + word(n), at = create2(salt, codeHash);
    if ((parseInt(at.slice(-4), 16) & 0x3fff) === FLAGS) return [salt, at];
    if (n % 200 === 0) { say(`Finding an address for the hook. ${n.toLocaleString('en-US')} tried.`); await new Promise((r) => setTimeout(r)); }
  }
}
async function prepare() {
  const make = (name, args) => code[name] + args.map(word).join(''), hash = (init) => hex(keccak(bytes(init)));
  const lock = make('QuantumLock', [USDT0]), lockAt = create2(ZERO, hash(lock));
  const engine = make('PerpXEngine', [lockAt, BTC_USD, me, 6, MIN_MARGIN, CAP, 1]), engineAt = create2(ZERO, hash(engine));
  const hook = make('PerpXHook', [MANAGER, engineAt, XBTC]), [salt, hookAt] = await mine(hash(hook));
  plan = [['Quantum lock', lockAt, ZERO, lock], ['Trading engine and pool', engineAt, ZERO, engine], ['Quantum hook', hookAt, salt, hook]].map(([name, at, s, init]) => ({ name, at, data: s + strip(init), done: false }));
}
async function refresh() {
  for (const s of plan) s.done = (await ask('eth_getCode', [s.at, 'latest'])).length > 2;
  const next = plan.findIndex((s) => !s.done);
  $('steps').innerHTML = plan.map((s, i) => `<li><div><b>${i + 1}. ${s.name}</b><small>${s.at}</small></div>${s.done ? '<span>On X Layer</span>' : `<button class="btn" data-i="${i}" ${i === next ? '' : 'disabled'}>Sign</button>`}</li>`).join('');
  if (next < 0) {
    say('All three are on X Layer. Keep a copy of these addresses. They are public, not secret.');
    $('out').hidden = false; $('out').textContent = plan.map((s) => `${s.name}: ${s.at}`).join('\n') + `\nGuardian: ${me}`;
  } else say(`Step ${next + 1} of 3 is ready to sign.`);
}
async function run(f) { try { await f(); } catch (e) { say(e.code === 4001 ? 'You cancelled. Nothing was sent.' : `That didn’t work: ${e.message || e}`); } }

$('ok').addEventListener('change', (e) => { $('connect').disabled = !e.target.checked || !eth; if (!eth) say('No wallet found. Open this page in your wallet’s own browser, or install its extension.'); });
$('connect').addEventListener('click', () => run(async () => {
  [me] = await ask('eth_requestAccounts');
  if ((await ask('eth_chainId')) !== CHAIN) {
    try { await ask('wallet_switchEthereumChain', [{ chainId: CHAIN }]); } catch (e) {
      if (e.code !== 4902) throw e;
      await ask('wallet_addEthereumChain', [{ chainId: CHAIN, chainName: 'X Layer', nativeCurrency: { name: 'OKB', symbol: 'OKB', decimals: 18 }, rpcUrls: ['https://rpc.xlayer.tech'], blockExplorerUrls: ['https://www.oklink.com/xlayer'] }]);
    }
  }
  if ((await ask('eth_chainId')) !== CHAIN) throw new Error('your wallet is not on X Layer');
  code ??= await (await fetch('launch.json')).json();
  $('connect').textContent = `${me.slice(0, 6)}…${me.slice(-4)}`; await prepare(); await refresh();
}));
$('steps').addEventListener('click', (e) => run(async () => {
  const s = plan[e.target.dataset?.i]; if (!s || s.done) return;
  if ((await ask('eth_chainId')) !== CHAIN) throw new Error('switch your wallet back to X Layer');
  e.target.disabled = true; say('Check the details in your wallet, then sign.');
  let failed;
  try {
    const tx = await ask('eth_sendTransaction', [{ from: me, to: FACTORY, data: s.data }]); say('Sent. Waiting for X Layer to confirm it.');
    for (let i = 0; i < 90; i++) { const r = await ask('eth_getTransactionReceipt', [tx]); if (r) { if (r.status !== '0x1') throw new Error('the transaction failed on X Layer'); break; } await new Promise((r) => setTimeout(r, 1000)); }
  } catch (x) { failed = x; }
  await refresh(); if (failed) throw failed;
}));
eth?.on?.('accountsChanged', () => location.reload());
