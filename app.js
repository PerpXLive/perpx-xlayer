import * as home from './home.js';
import * as trade from './trade.js';
import { still } from './wave.js';
const $ = (i) => document.getElementById(i);
let trading = false;
function route() {
  const h = location.hash.slice(1), was = trading;
  trading = /^trade(-|$)/.test(h);
  $('homeview').hidden = trading; $('tradeview').hidden = !trading;
  document.querySelector('nav a').toggleAttribute('aria-current', trading); document.querySelector('header .btn').hidden = trading;
  if (trading) { if (!was) scrollTo(0, 0); trade.pick(h.slice(6)); } else { home.draw(); if (h) $(h)?.scrollIntoView(); }
  wake();
}
// Each poll waits for the last one to finish, and none run while the tab is hidden.
const loops = [[() => trading, trade.pull, 1000], [() => trading, trade.pullAll, 5000], [() => !trading, home.pullHome, 4000]].map(([when, run, every]) => ({ when, run, every, busy: false, next: 0 }));
function tick() {
  if (document.hidden) return;
  for (const l of loops) if (l.when() && !l.busy && Date.now() >= l.next) { l.busy = true; l.run().catch(console.error).finally(() => { l.busy = false; l.next = Date.now() + l.every; }); }
}
function wake() { loops.forEach((l) => { l.next = 0; }); tick(); }
setInterval(tick, 250); addEventListener('hashchange', route); addEventListener('visibilitychange', wake);
new ResizeObserver(() => (trading ? trade.paint() : home.draw())).observe(document.body);
let last = 0;
const anim = (n) => { requestAnimationFrame(anim); if (document.hidden || n - last < 32) return; last = n; trading ? trade.frame(n) : home.frame(n); };
route(); document.fonts?.ready.then(() => (trading ? trade.paint() : home.draw()));
if (!still) requestAnimationFrame(anim);
