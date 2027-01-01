// Two wave packets. Each peak's height is what that half of a position is worth.
export const B = '#6f9dff', R = '#ff6152', FONT = '"Host Grotesk",sans-serif';
export const still = matchMedia('(prefers-reduced-motion:reduce)').matches;
export const usd = (v, d = 2) => (v < 0 ? '−$' : '$') + Math.abs(v).toLocaleString('en-US', { minimumFractionDigits: d, maximumFractionDigits: d });
export function fit(c) {
  const r = c.getBoundingClientRect(), k = Math.min(devicePixelRatio || 1, 2), x = c.getContext('2d');
  c.width = r.width * k; c.height = r.height * k; x.setTransform(k, 0, 0, k, 0, 0);
  return [x, r.width, r.height];
}
/** heights and text are [short, long]; a height of 1 is the starting value, and text '' hides a label. */
export function packets(canvas, n, heights, text) {
  const [x, W, H] = fit(canvas); if (!W) return;
  const T = still ? 0 : n / 900, rowsN = W < 600 ? 28 : 40, Q = W < 600 ? 130 : 240, lift = H * 0.24;
  const g = x.createLinearGradient(0, 0, W, 0);
  [[0, '#2a2a30'], [0.12, R], [0.38, R], [0.5, '#fff'], [0.62, B], [0.88, B], [1, '#2a2a30']].forEach((q) => g.addColorStop(...q));
  x.strokeStyle = g; x.fillStyle = '#050506'; x.lineWidth = W < 600 ? 1 : 1.4;
  const top = heights.map((h) => Math.min(h, 2.3) * lift);
  for (let j = 0; j < rowsN; j++) {
    const t = j / (rowsN - 1), y0 = H * 0.33 + t * H * 0.62, row = Math.exp(-(((t - 0.5) / 0.22) ** 2)), line = new Path2D();
    for (let i = 0; i <= Q; i++) {
      const u = (i / Q) * 2 - 1; let y = y0 - Math.sin(u * 31 + j * 1.9 + T) * 1.1;
      [-0.44, 0.44].forEach((c, s) => { y -= top[s] * Math.exp(-(((u - c) / 0.19) ** 2)) * row * (0.66 + 0.34 * Math.cos((u - c) * 48 + (s ? -1 : 1) * T * 2.4 + j * 0.55)); });
      i ? line.lineTo((i / Q) * W, y) : line.moveTo(0, y);
    }
    const body = new Path2D(line); body.lineTo(W, H); body.lineTo(0, H); x.fill(body); x.stroke(line);
  }
  x.font = `500 ${W < 400 ? 14 : 17}px ${FONT}`; x.textAlign = 'center'; x.lineJoin = 'round'; x.strokeStyle = '#050506'; x.lineWidth = 9;
  text.forEach((s, i) => { const X = W * (i ? 0.72 : 0.28), y = Math.max(18, H * 0.6 - top[i] - 20); x.strokeText(s, X, y); x.fillStyle = i ? B : R; x.fillText(s, X, y); });
}
