// 1:1-Port von generateTextures() (EditableImage-Bakes)
import { fbm3, fbmTileU, cloud, smooth, clamp, noise, Random } from './noise.js';

const q8 = c => clamp(Math.floor(c * 255 + 0.5), 0, 255);
const tick = () => new Promise(r => setTimeout(r, 0));

export function bake(w, h, fn) {
  const cv = document.createElement('canvas');
  cv.width = w; cv.height = h;
  const ctx = cv.getContext('2d');
  const id = ctx.createImageData(w, h);
  const d = id.data;
  let i = 0;
  for (let y = 0; y < h; y++) {
    const v = (y + 0.5) / h;
    for (let x = 0; x < w; x++) {
      const [r, g, b, a] = fn((x + 0.5) / w, v, x, y);
      d[i] = q8(r); d[i + 1] = q8(g); d[i + 2] = q8(b); d[i + 3] = q8(a);
      i += 4;
    }
  }
  ctx.putImageData(id, 0, 0);
  cv.data = new Uint8Array(d.buffer.slice(0)); // unpremultiplied, Zeile 0 = Roblox v=0
  return cv;
}

export async function generateTextures(status, only) {
  const IMG = {};
  const want = k => !only || only.includes(k);
  status('Texturen: Glow / Streak / Flare ...'); await tick();
  if (want('glow')) IMG.glow = bake(128, 128, (u, v) => {
    const d = Math.sqrt((u - 0.5) ** 2 + (v - 0.5) ** 2) * 2;
    const a = clamp(1 - d, 0, 1);
    return [1, 1, 1, a * a * (0.55 + 0.45 * a)];
  });
  if (want('streak')) IMG.streak = bake(64, 256, (u, v) => {
    const dx = (u - 0.5) * 2, dy = (v - 0.5) * 2;
    const l = clamp(1 - Math.abs(dy), 0, 1) ** 1.3;
    const core = Math.exp(-dx * dx * 220) * l;
    const a = clamp(Math.exp(-dx * dx * 28) * l * 0.7 + core, 0, 1);
    const c = 0.78 + 0.22 * core;
    return [c, c, c, a];
  });
  if (want('star')) IMG.star = bake(128, 128, (u, v) => {
    const dx = (u - 0.5) * 2, dy = (v - 0.5) * 2;
    const d = Math.sqrt(dx * dx + dy * dy);
    const g = clamp(1 - d, 0, 1) ** 3;
    const rays = Math.exp(-Math.abs(dx) * 30) * clamp(1 - Math.abs(dy), 0, 1) ** 2
      + Math.exp(-Math.abs(dy) * 30) * clamp(1 - Math.abs(dx), 0, 1) ** 2;
    const diag = (Math.exp(-Math.abs(dx - dy) * 34) + Math.exp(-Math.abs(dx + dy) * 34)) * clamp(1 - d, 0, 1) ** 3 * 0.45;
    return [1, 1, 1, clamp(g * 0.9 + rays * 0.8 + diag, 0, 1)];
  });

  status('Texturen: Domain-Warp-Rauch ...'); await tick();
  if (want('wisp')) IMG.wisp = bake(256, 256, (u, v) => {
    const d = Math.sqrt((u - 0.5) ** 2 + (v - 0.5) ** 2) * 2;
    const m = clamp(1 - d, 0, 1) ** 1.2;
    const n = cloud(u, v, 1.7);
    const a = smooth(0.22, 0.85, n * m * 1.25 + m * 0.12);
    const c = 0.68 + 0.32 * clamp(n, 0, 1);
    return [c, c, c, a];
  });

  status('Texturen: Erosions-Flipbook (16 Frames) ...'); await tick();
  if (want('erode')) IMG.erode = bake(256, 256, (_u, _v, x, y) => {
    const f = Math.floor(y / 64) * 4 + Math.floor(x / 64);
    const t = f / 15;
    const lu = (x % 64 + 0.5) / 64, lv = (y % 64 + 0.5) / 64;
    const s = 0.82 + 0.28 * t;
    const cu = (lu - 0.5) / s + 0.5, cv = (lv - 0.5) / s + 0.5;
    const d = Math.sqrt((cu - 0.5) ** 2 + (cv - 0.5) ** 2) * 2;
    const m = clamp(1 - d, 0, 1) ** 1.1;
    const n = cloud(cu * 0.85, cv * 0.85, 3.3 + t * 0.5);
    const dens = n * m * 1.35;
    const thr = 0.06 + t * 0.78;
    const a = smooth(thr, thr + 0.12, dens);
    const edge = smooth(thr, thr + 0.04, dens) - smooth(thr + 0.06, thr + 0.22, dens);
    const c = clamp(0.62 + 0.38 * n + Math.max(edge, 0) * 0.7, 0, 1);
    return [c, c, c, a];
  });

  status('Texturen: Shockwave-Ring ...'); await tick();
  if (want('ring')) IMG.ring = bake(256, 256, (u, v) => {
    const dx = (u - 0.5) * 2, dy = (v - 0.5) * 2;
    const d = Math.sqrt(dx * dx + dy * dy);
    const ang = Math.atan2(dy, dx);
    const br = fbm3(Math.cos(ang) * 2.5, Math.sin(ang) * 2.5, d * 3, 4) * 1.6 + 0.5;
    const ring = Math.exp(-(((d - 0.8) / 0.065) ** 2));
    const inner = Math.exp(-(((d - 0.66) / 0.2) ** 2)) * 0.3;
    return [1, 1, 1, clamp(ring * (0.4 + 0.8 * br) + inner * br, 0, 1)];
  });

  status('Texturen: Elektro / Flow-Ribbons ...'); await tick();
  if (want('electric')) IMG.electric = bake(256, 64, (u, v) => {
    const o1 = fbmTileU(u, 0, 1.6, 1, 11, 4) * 0.55;
    const o2 = fbmTileU(u, 0, 3.4, 1, 23, 3) * 0.42;
    const d1 = Math.abs(v - 0.5 - o1), d2 = Math.abs(v - 0.5 - o2);
    const a = Math.exp(-((d1 / 0.028) ** 2)) + 0.35 * Math.exp(-((d1 / 0.12) ** 2)) + 0.55 * Math.exp(-((d2 / 0.018) ** 2));
    return [1, 1, 1, clamp(a, 0, 1)];
  });
  if (want('flow')) IMG.flow = bake(256, 64, (u, v) => {
    const n = fbmTileU(u, v, 1.2, 5, 31, 4) * 1.7 + 0.5;
    const edge = Math.sin(Math.PI * v) ** 0.8;
    const c = 0.72 + 0.28 * n;
    return [c, c, c, clamp(smooth(0.22, 0.82, n) * edge, 0, 1)];
  });

  status('Texturen: Plasma-Pattern ...'); await tick();
  if (want('plasma')) IMG.plasma = bake(256, 256, (u, v) => {
    const w = fbmTileU(u, v, 1.5, 3, 41, 3);
    const n = fbmTileU(u + w * 0.15, v + w * 0.3, 2.5, 6, 47, 4);
    const ridge = clamp(1 - Math.abs(n * 2.3), 0, 1) ** 4;
    const c = clamp(ridge * 0.95 + (n * 1.5 + 0.5) * 0.22, 0, 1);
    return [c, c, c, 1];
  });

  status('Texturen: Stein-Albedo ...'); await tick();
  if (want('stone')) IMG.stone = bake(256, 256, (u, v) => {
    const base = (x, y) => [fbm3(x * 6, y * 6, 3.1, 4), clamp(1 - Math.abs(fbm3(x * 4 + 9, y * 4, 8.7, 3) * 2.4), 0, 1) ** 10];
    const [n1, r1] = base(u, v), [n2, r2] = base(u - 1, v), [n3, r3] = base(u, v - 1), [n4, r4] = base(u - 1, v - 1);
    const w1 = (1 - u) * (1 - v), w2 = u * (1 - v), w3 = (1 - u) * v, w4 = u * v;
    const n = n1 * w1 + n2 * w2 + n3 * w3 + n4 * w4;
    const r = r1 * w1 + r2 * w2 + r3 * w3 + r4 * w4;
    const speck = noise(u * 90, v * 90, 2.2) > 0.42 ? 0.1 : 0;
    const c = clamp(0.42 + n * 0.85 - r * 0.32 + speck, 0.05, 1);
    return [c * 0.94, c * 0.92, c, 1];
  });

  status('Texturen: Scorch / Glow / Screen ...'); await tick();
  if (want('scorch')) IMG.scorch = bake(128, 256, (u, v) => {
    const n = fbmTileU(v, u, 2, 4, 61, 4);
    const e = 1 - Math.abs(u - 0.5) * 2;
    const a = smooth(0.0, 0.5, e + n * 0.6);
    const c = 0.06 + 0.08 * (n + 0.5);
    return [c * 0.9, c * 0.8, c * 1.15, a * 0.95];
  });
  if (want('trenchGlow')) IMG.trenchGlow = bake(128, 256, (u, v) => {
    const n = fbmTileU(v, u, 3, 3, 71, 3) * 1.6 + 0.5;
    const x = u - 0.5 + (n - 0.5) * 0.08;
    const a = Math.exp(-((x / 0.07) ** 2)) * (0.55 + 0.45 * n) + Math.exp(-((x / 0.22) ** 2)) * 0.28;
    return [1, 1, 1, clamp(a, 0, 1)];
  });
  const grng = Random(5);
  if (want('grain')) IMG.grain = bake(128, 128, () => { const g = grng.NextNumber(); return [g, g, g, 1]; });
  if (want('vignette')) IMG.vignette = bake(256, 256, (u, v) => {
    const dx = (u - 0.5) * 2, dy = (v - 0.5) * 2;
    const d = Math.sqrt(dx * dx * 0.85 + dy * dy);
    return [0, 0, 0, smooth(0.55, 1.4, d) ** 1.15];
  });
  if (want('edge')) IMG.edge = bake(256, 256, (u, v) => {
    const dx = (u - 0.5) * 2, dy = (v - 0.5) * 2;
    return [1, 1, 1, smooth(0.75, 1.38, Math.sqrt(dx * dx + dy * dy))];
  });
  return IMG;
}
