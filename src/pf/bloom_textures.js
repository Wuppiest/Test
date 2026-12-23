// Nachtbluete: 1:1-Port von generateTextures() (Werte aus dem Script).
import { noise, fbm3 as fbm, fbmTileU as fbmU, smooth, clamp, Random } from './noise.js';
import { bake } from './textures.js';

const c01 = x => clamp(x, 0, 1);
const lerp = (a, b, t) => a + (b - a) * t;
const tick = () => new Promise(r => setTimeout(r, 0));
const radial = (u, v) => { const dx = (u - 0.5) * 2, dy = (v - 0.5) * 2; return [Math.sqrt(dx * dx + dy * dy), dx, dy]; };
const cloud = (u, v, seed) => {
  const qx = fbm(u * 3, v * 3, seed, 3), qy = fbm(u * 3 + 5.2, v * 3 + 1.3, seed, 3);
  return fbm(u * 4 + qx * 1.7, v * 4 + qy * 1.7, seed + 7, 4) * 1.25 + 0.5;
};
const HEAT = [[0, 0.2, 0.03, 0.26], [0.3, 0.74, 0.07, 0.42], [0.58, 1, 0.3, 0.26], [0.8, 1, 0.66, 0.32], [1, 1, 0.95, 0.86]];
function heat(x) {
  x = c01(x);
  for (let i = 1; i < HEAT.length; i++) {
    const b = HEAT[i];
    if (x <= b[0]) { const a = HEAT[i - 1], t = (x - a[0]) / (b[0] - a[0]); return [lerp(a[1], b[1], t), lerp(a[2], b[2], t), lerp(a[3], b[3], t)]; }
  }
  return [1, 0.95, 0.86];
}
const DISC_IN = 0.3;
function discDensity(ang, r, seed) {
  const a = ang * Math.PI * 2 + Math.log(r + 0.32) * 2.6, ca = Math.cos(a), sa = Math.sin(a);
  const warp = fbm(ca * 1.4 + seed, sa * 1.4, r * 3, 3);
  const fine = fbm(ca * 2.1 + seed, sa * 2.1 - seed, r * 26 + warp * 5, 4);
  const broad = fbm(ca * 1.3 - seed, sa * 1.3, r * 7 + warp * 3, 3);
  const d = 0.52 + fine * 1.15 + broad * 0.95;
  const gaps = 1 - 0.55 * Math.exp(-(((r - 0.42 - warp * 0.06) / 0.035) ** 2)) - 0.4 * Math.exp(-(((r - 0.7 - warp * 0.08) / 0.03) ** 2));
  return [c01(d * gaps), warp];
}

export async function generateBloomTextures(status) {
  const I = {};
  const step = async (t, f) => { status(t, f); await tick(); };
  await step('Texturen: Funken und Licht', 0.02);
  I.glow = bake(128, 128, (u, v) => { const a = c01(1 - radial(u, v)[0]); return [1, 1, 1, a * a * (0.55 + 0.45 * a)]; });
  I.dot = bake(64, 64, (u, v) => { const d = radial(u, v)[0]; return [1, 1, 1, c01(Math.exp(-((d / 0.2) ** 2)) + c01(1 - d) ** 4 * 0.35)]; });
  I.streak = bake(256, 64, (u, v) => {
    const dx = (v - 0.5) * 2, dy = (u - 0.5) * 2;
    const l = c01(1 - Math.abs(dy)) ** 1.3, core = Math.exp(-dx * dx * 220) * l, c = 0.78 + 0.22 * core;
    return [c, c, c, c01(Math.exp(-dx * dx * 28) * l * 0.7 + core)];
  });
  I.star = bake(128, 128, (u, v) => {
    const [d, dx, dy] = radial(u, v);
    const rays = Math.exp(-Math.abs(dx) * 34) * c01(1 - Math.abs(dy)) ** 2 + Math.exp(-Math.abs(dy) * 34) * c01(1 - Math.abs(dx)) ** 2;
    return [1, 1, 1, c01(c01(1 - d) ** 3 * 0.9 + rays * 0.85)];
  });
  I.flare = bake(512, 32, (u, v) => {
    const dx = (u - 0.5) * 2, dy = (v - 0.5) * 2, l = c01(1 - Math.abs(dx));
    return [1, 1, 1, c01(Math.exp(-((dy / (0.1 + 0.5 * l ** 6)) ** 2)) * l ** 1.6)];
  });
  await step('Texturen: Rauch mit Erosion (16 Frames)', 0.06);
  I.erode = bake(512, 512, (_u, _v, x, y) => {
    const t = (Math.floor(y / 128) * 4 + Math.floor(x / 128)) / 15;
    const lu = (x % 128 + 0.5) / 128, lv = (y % 128 + 0.5) / 128, s = 0.82 + 0.16 * t;
    const cu = (lu - 0.5) / s + 0.5, cv = (lv - 0.5) / s + 0.5;
    const m = c01(1 - radial(cu, cv)[0]) ** 1.05;
    const n = cloud(cu * 0.9, cv * 0.9, 3.3 + t * 0.55);
    const dens = n * m * 1.4, thr = 0.05 + t * 0.56;
    const rim = smooth(thr, thr + 0.1, dens) - smooth(thr + 0.12, thr + 0.34, dens);
    const c = c01(0.5 + 0.45 * n + Math.max(rim, 0) * 0.4);
    return [c, c, c, smooth(thr - 0.04, thr + 0.5, dens) * m ** 0.45];
  });
  I.wisp = bake(256, 256, (u, v) => {
    const m = c01(1 - radial(u, v)[0]) ** 1.2, n = cloud(u, v, 1.7), c = 0.68 + 0.32 * c01(n);
    return [c, c, c, smooth(0.2, 0.85, n * m * 1.25 + m * 0.12)];
  });
  await step('Texturen: Ringe, Baender, Blitze', 0.2);
  I.ring = bake(256, 256, (u, v) => {
    const [d, dx, dy] = radial(u, v), ang = Math.atan2(dy, dx);
    const br = fbm(Math.cos(ang) * 2.5, Math.sin(ang) * 2.5, d * 3, 4) * 1.6 + 0.5;
    const ring = Math.exp(-(((d - 0.88) / 0.026) ** 2)), inner = Math.exp(-(((d - 0.76) / 0.13) ** 2)) * 0.2;
    return [1, 1, 1, c01(ring * (0.4 + 0.8 * br) + inner * br) * (1 - smooth(0.93, 1, d))];
  });
  // Script: Bildhoehe = laengs. Hier transponiert gebacken (u = laengs), das Bild ist dasselbe.
  I.flow = bake(256, 64, (along, across) => {
    const n = fbmU(along, across, 1.2, 5, 31, 4) * 1.7 + 0.5, c = 0.72 + 0.28 * n;
    return [c, c, c, c01((0.22 + 0.78 * smooth(0.12, 0.88, n)) * Math.sin(Math.PI * across) ** 1.1)];
  });
  I.electric = bake(256, 64, (along, across) => {
    const d1 = Math.abs(across - 0.5 - fbmU(along, 0, 1.6, 1, 11, 4) * 0.55);
    const d2 = Math.abs(across - 0.5 - fbmU(along, 0, 3.4, 1, 23, 3) * 0.42);
    return [1, 1, 1, c01(Math.exp(-((d1 / 0.028) ** 2)) + 0.35 * Math.exp(-((d1 / 0.12) ** 2)) + 0.55 * Math.exp(-((d2 / 0.018) ** 2)))];
  });
  await step('Texturen: Bluetenblaetter', 0.26);
  const petal = (u, v) => {
    const x = (u - 0.5) * 2, fan = x / (0.35 + 0.65 * v);
    let vein = 0;
    for (let k = -4; k <= 4; k++) {
      const c = k * 0.24 * (0.35 + 0.65 * v) + noise(v * 3, k * 1.7, 4) * 0.05;
      vein = Math.max(vein, Math.exp(-(((x - c) / (0.012 + 0.02 * (1 - v))) ** 2)) * (1 - Math.abs(k) * 0.12));
    }
    vein *= smooth(0, 0.12, v) * (1 - smooth(0.72, 0.98, v));
    const n = fbm(x * 2.4, v * 3.2, 7.7, 4), micro = fbm(fan * 16, v * 5, 2.2, 3);
    const base = 1 - smooth(0, 0.42, v + n * 0.12), tip = smooth(0.55, 1, v + n * 0.14);
    const r = 0.99 - 0.05 * base - 0.05 * vein;
    const g = 0.8 - 0.5 * base - 0.2 * tip - 0.2 * vein + micro * 0.1;
    const b = 0.88 - 0.26 * base - 0.1 * tip - 0.12 * vein + micro * 0.07;
    const edge = smooth(0.72, 1, Math.abs(x)) + smooth(0.86, 1, v);
    const mask = 0.09 + 0.34 * vein + 0.55 * c01(edge) ** 1.4 + 0.22 * base + n * 0.1;
    return [c01(r), c01(g), c01(b), 1, c01(mask)];
  };
  I.petal = bake(256, 256, petal);
  I.petalMask = bake(256, 256, (u, v) => { const m = petal(u, v)[4]; return [m, m, m, 1]; });
  I.petalSprite = bake(128, 128, (u, v) => {
    const x = (u - 0.5) * 2, y = 1 - v;
    const w = 0.62 * Math.max(y, 0) ** 0.6 * Math.max(1 - y, 0) ** 0.3 * 1.5;
    const notch = smooth(0.8, 0.98, y + 0.13 * Math.exp(-((x / 0.13) ** 2)));
    const a = smooth(0, 0.06, w - Math.abs(x)) * (1 - notch), vein = Math.exp(-((x / 0.03) ** 2)) * 0.12;
    return [1, c01(0.66 + 0.24 * y - vein), c01(0.8 + 0.12 * y - vein), a];
  });
  await step('Texturen: Akkretionsscheibe 512x512', 0.32);
  I.disc = bake(512, 512, (u, v) => {
    const [d, dx, dy] = radial(u, v);
    if (d < DISC_IN * 0.9 || d > 1) return [0.2, 0.03, 0.2, 0];
    const r = c01((d - DISC_IN) / (1 - DISC_IN));
    const [dens, warp] = discDensity(Math.atan2(dy, dx) / (Math.PI * 2) + 0.5, r, 4.4);
    const inner = smooth(DISC_IN * 0.93, DISC_IN * 1.05, d), outer = 1 - smooth(0.5, 0.97, r + warp * 0.22);
    const [cr, cg, cb] = heat((1 - r) ** 1.25 * 0.86 + dens * 0.26 - 0.06), glow = 0.35 + 0.65 * dens;
    return [cr * glow, cg * glow, cb * glow, c01((0.18 + dens * 1.05) * inner * outer)];
  });
  await step('Texturen: Scheibe polar (Mesh-Layer)', 0.46);
  [9.1, 17.3].forEach((seed, k) => {
    const polar = (u, v) => {
      const [dens, warp] = discDensity(u, v, seed);
      const [cr, cg, cb] = heat((1 - v) ** 1.2 * 0.8 + dens * 0.34 - 0.05);
      const edge = smooth(0, 0.07, v) * (1 - smooth(0.62, 0.99, v + warp * 0.2));
      return [cr, cg, cb, smooth(0.3, 0.92, dens) * edge, c01(0.25 + dens * 0.8)];
    };
    I['polar' + (k + 1)] = bake(512, 128, polar);
    I['polarMask' + (k + 1)] = bake(512, 128, (u, v) => { const m = polar(u, v)[4]; return [m, m, m, 1]; });
  });
  await step('Texturen: Lichtbogen und Photonenring', 0.6);
  I.halo = bake(512, 512, (u, v) => {
    const [d, dx, dy] = radial(u, v);
    if (d < 0.3 || d > 1) return [1, 0.6, 0.4, 0];
    const ang = Math.atan2(dy, dx), top = 0.5 - 0.5 * Math.sin(ang), thick = lerp(0.1, 0.26, top);
    const x = (d - 0.372) / thick, ca = Math.cos(ang), sa = Math.sin(ang);
    const streak = fbm(ca * 1.6, sa * 1.6, d * 34, 4) * 1.5 + 0.55;
    const broad = fbm(ca * 1.8 + 4, sa * 1.8, d * 9, 3) * 0.9 + 0.6;
    const band = smooth(-0.06, 0.05, x) * Math.exp(-Math.max(x, 0) * 2.1), doppler = 0.62 + 0.38 * -ca;
    const [cr, cg, cb] = heat(1.02 - Math.max(x, 0) * 0.55 + (streak - 0.55) * 0.2);
    return [cr, cg, cb, c01(band * (0.6 + 1.1 * streak * broad) * doppler * 1.5)];
  });
  I.photon = bake(512, 512, (u, v) => {
    const [d, dx, dy] = radial(u, v), ang = Math.atan2(dy, dx);
    const w = 0.62 + 0.38 * -Math.cos(ang), n = 0.85 + 0.3 * fbm(Math.cos(ang) * 3, Math.sin(ang) * 3, 1.5, 3);
    const line = Math.exp(-(((d - 0.9) / 0.01) ** 2)), soft = Math.exp(-(((d - 0.905) / 0.036) ** 2)) * 0.38;
    return [1, 0.92, 0.84, c01((line + soft) * w * n * 1.2) * (1 - smooth(0.97, 1, d))];
  });
  I.lens = bake(512, 512, (u, v) => {
    const [d, dx, dy] = radial(u, v), ang = Math.atan2(dy, dx), cell = Math.floor(d * 74);
    const n = noise(Math.cos(ang) * 2.6 + cell * 7.3, Math.sin(ang) * 2.6 - cell * 3.1, cell * 1.7);
    const line = Math.exp(-((((d * 74) % 1 - 0.5) / 0.2) ** 2));
    const a = smooth(0.22, 0.75, n) ** 1.6 * line * smooth(0.3, 0.42, d) * (1 - smooth(0.55, 0.98, d));
    return [0.92, 0.88, 1, a * 0.7];
  });
  await step('Texturen: Boden-Siegel und Lichtsee', 0.72);
  I.sigil = bake(512, 512, (u, v) => {
    const [d, dx, dy] = radial(u, v), th = Math.atan2(dy, dx);
    const line = (x, w) => Math.exp(-((x / w) ** 2)) + 0.28 * Math.exp(-((x / (w * 5)) ** 2));
    let a = line(d - 0.94, 0.006) + line(d - 0.885, 0.004) + line(d - 0.24, 0.005);
    for (const q of [[4, 0.8, 0], [4, 0.8, Math.PI / 8], [2.5, 0.52, 0.3]]) {
      const lobe = q[1] * Math.abs(Math.cos(th * q[0] + q[2] * q[0])) ** 0.62;
      a += line(d - Math.max(lobe, 0.05), 0.006) * smooth(0.1, 0.25, d) * 0.9;
    }
    const tk = Math.abs(Math.sin(th * 36)) ** 40 * smooth(0.89, 0.895, d) * (1 - smooth(0.925, 0.93, d));
    const wear = 0.62 + 0.75 * fbm(dx * 4, dy * 4, 2.8, 4);
    return [1, 0.8, 0.88, c01((a + tk * 0.8) * wear)];
  });
  I.sheen = bake(128, 256, (u, v) => {
    const x = (u - 0.5) * 2, n = fbm(x * 5, v * 26, 6.1, 4) * 1.5 + 0.55, w = 0.3 + 0.45 * v;
    return [1, 1, 1, c01(Math.exp(-((x / w) ** 2)) * n * smooth(0, 0.18, v) * (1 - smooth(0.55, 1, v)))];
  });
  await step('Texturen: Stein mit Normal- und Roughness-Map', 0.8);
  const N = 256, height = new Float32Array(N * N), crack = new Float32Array(N * N);
  const tile = (fn, u, v) => {
    const wu = smooth(0.7, 1, u), wv = smooth(0.7, 1, v);
    let a = fn(u, v);
    if (wu > 0) a = lerp(a, fn(u - 1, v), wu);
    if (wv > 0) { let b = fn(u, v - 1); if (wu > 0) b = lerp(b, fn(u - 1, v - 1), wu); a = lerp(a, b, wv); }
    return a;
  };
  for (let y = 0; y < N; y++) {
    for (let x = 0; x < N; x++) {
      const u = (x + 0.5) / N, v = (y + 0.5) / N;
      const n = tile((p, q) => fbm(p * 7, q * 7, 3.1, 5), u, v);
      let r = c01(1 - Math.abs(tile((p, q) => fbm(p * 3.4 + 9, q * 3.4, 8.7, 5), u, v) * 2.6)) ** 22;
      r *= smooth(-0.12, 0.2, tile((p, q) => fbm(p * 5, q * 5 + 3, 21.4, 2), u, v));
      crack[y * N + x] = r;
      height[y * N + x] = n * 0.8 - r * 0.55 + noise(u * 70, v * 70, 1.3) * 0.07;
    }
    if (y % 32 === 0) await tick();
  }
  const H = (x, y) => height[((y + N) % N) * N + ((x + N) % N)];
  I.stone = bake(N, N, (_u, _v, x, y) => {
    const c = c01(0.52 + H(x, y) * 0.36 - crack[y * N + x] * 0.08 + noise(x * 0.61, y * 0.61, 9.4) * 0.05);
    return [c * 0.96, c * 0.9, c, 1];
  });
  I.stoneN = bake(N, N, (_u, _v, x, y) => {
    const nx = (H(x - 1, y) - H(x + 1, y)) * 3.6, ny = (H(x, y - 1) - H(x, y + 1)) * 3.6, l = Math.sqrt(nx * nx + ny * ny + 1);
    return [nx / l * 0.5 + 0.5, -ny / l * 0.5 + 0.5, 1 / l * 0.5 + 0.5, 1];
  });
  I.stoneR = bake(N, N, (u, v, x, y) => {
    const wet = smooth(-0.05, 0.3, tile((p, q) => fbm(p * 2.2, q * 2.2, 14.2, 3), u, v));
    const g = c01(0.86 - wet * 0.58 + H(x, y) * 0.16);
    return [g, g, g, 1];
  });
  const rng = Random(5);
  I.grain = bake(128, 128, () => { const g = rng.NextNumber(); return [g, g, g, 1]; });
  I.vignette = bake(256, 256, (u, v) => { const dx = (u - 0.5) * 2, dy = (v - 0.5) * 2; return [0, 0, 0, smooth(0.55, 1.4, Math.sqrt(dx * dx * 0.85 + dy * dy)) ** 1.15]; });
  I.edge = bake(256, 256, (u, v) => [1, 1, 1, smooth(0.75, 1.38, radial(u, v)[0])]);
  return I;
}
