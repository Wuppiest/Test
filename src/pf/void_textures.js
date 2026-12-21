// Unlimited Void: zusaetzliche EditableImage-Bakes (1:1 aus generateTextures() des Scripts)
import { fbm3, fbmTileU, smooth, clamp, Random } from './noise.js';
import { bake } from './textures.js';

const tick = () => new Promise(r => setTimeout(r, 0));
const radial = (u, v) => { const dx = (u - 0.5) * 2, dy = (v - 0.5) * 2; return [Math.sqrt(dx * dx + dy * dy), dx, dy]; };

export async function generateVoidTextures(status, IMG) {
  IMG.dot = bake(64, 64, (u, v) => {
    const [d] = radial(u, v);
    return [1, 1, 1, clamp(Math.exp(-((d / 0.18) ** 2)) + clamp(1 - d, 0, 1) ** 4 * 0.35, 0, 1)];
  });
  IMG.ray = bake(64, 256, (u, v) => {
    const x = (u - 0.5) * 2;
    const n = fbmTileU(v, u, 2, 2, 91, 3) * 1.6 + 0.5;
    return [1, 1, 1, clamp(Math.exp(-((x / 0.35) ** 2)) * (0.45 + 0.55 * n), 0, 1)];
  });

  status('Texturen: Sternenfeld 512x256 ...'); await tick();
  const srng = Random(77);
  IMG.starfield = bake(512, 256, (u, v) => {
    const n1 = fbmTileU(u, v, 1.4, 3, 13, 5) * 1.7 + 0.5;
    const n2 = fbmTileU(u, v, 2.6, 6, 29, 4) * 1.7 + 0.5;
    const band = Math.exp(-(((v - 0.5 - 0.12 * Math.sin(u * Math.PI * 2)) / 0.2) ** 2));
    const neb = clamp(n1 * band * 1.35 + n2 * 0.22 - 0.25, 0, 1);
    let r = neb * (0.32 * n2 + 0.12) + 0.008;
    let g = neb * (0.16 + 0.1 * n1) + 0.01;
    let b = neb * 0.6 + 0.025;
    const s = srng.NextNumber();
    if (s < 0.005) { const k = 0.5 + srng.NextNumber() * 0.5; r += k; g += k; b += k; }
    else if (s < 0.022) { const k = 0.25 * srng.NextNumber(); r += k; g += k; b += k * 1.25; }
    return [r, g, b, 1];
  });

  status('Texturen: Nebel / Galaxie ...'); await tick();
  IMG.nebula = bake(256, 256, (u, v) => {
    const n = fbmTileU(u, v, 1.8, 4, 83, 5) * 1.7 + 0.5;
    const w = smooth(0.45, 0.95, n);
    return [w, w, w, 1];
  });
  IMG.galaxy = bake(256, 256, (u, v) => {
    let [r, dx, dy] = radial(u, v);
    r += 1e-4;
    const th = Math.atan2(dy, dx);
    const arms = (0.5 + 0.5 * Math.cos(2 * (th - Math.log(r) * 2.8))) ** 3;
    const n = fbm3(dx * 5, dy * 5, 5.5, 4) * 1.6 + 0.5;
    const disc = Math.exp(-r * 3.2);
    const core = Math.exp(-((r / 0.09) ** 2));
    const a = clamp(core * 1.2 + arms * disc * (0.5 + 0.9 * n) * 1.4 + disc * 0.15, 0, 1) * (1 - smooth(0.85, 1, r));
    return [0.72 + 0.28 * core, 0.78 + 0.12 * core, 1, a];
  });

  status('Texturen: Tinte / Boden / Horizont ...'); await tick();
  IMG.ink = bake(256, 256, (u, v) => {
    const [d, dx, dy] = radial(u, v);
    const ang = Math.atan2(dy, dx);
    const n = fbm3(Math.cos(ang) * 2, Math.sin(ang) * 2, d * 2, 4);
    const edge = 0.8 + n * 0.35;
    const a = 1 - smooth(edge - 0.1, edge, d);
    const spl = fbm3(dx * 9, dy * 9, 3.3, 3) > 0.22 ? smooth(edge + 0.14, edge, d) : 0;
    return [0.02, 0.015, 0.05, clamp(Math.max(a * 0.96, spl * 0.85), 0, 1)];
  });
  IMG.voidFloor = bake(256, 256, (u, v) => {
    const [d, dx, dy] = radial(u, v);
    const ripple = (0.5 + 0.5 * Math.cos(d * 70 - fbm3(dx * 3, dy * 3, 4.4, 3) * 6)) ** 6;
    const fade = clamp(1 - d, 0, 1);
    const n = fbm3(dx * 4, dy * 4, 9.1, 4) * 1.6 + 0.5;
    const a = (ripple * 0.35 + n * 0.2) * fade ** 0.7 + Math.exp(-((d / 0.1) ** 2)) * 0.3;
    return [0.75, 0.84, 1, clamp(a, 0, 1)];
  });
  IMG.horizon = bake(256, 256, (u, v) => {
    const [d] = radial(u, v);
    return [1, 1, 1, clamp(Math.exp(-(((d - 0.965) / 0.012) ** 2)) + 0.45 * Math.exp(-(((d - 0.94) / 0.07) ** 2)), 0, 1)];
  });
  return IMG;
}
