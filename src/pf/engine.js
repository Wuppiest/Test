// Kern: Zeit-System (Updater/Hitstop/Tween), Sequenzen, Partikel (ParticleEmitter),
// Beams + Trails — Roblox-Semantik nachgebaut.
import * as THREE from 'three';
import { clamp } from './noise.js';

export const V3 = THREE.Vector3;
export const lerp = (a, b, t) => a + (b - a) * t;
export const rad = d => d * Math.PI / 180;
export const rnd = (a, b) => a + Math.random() * (b - a);
export const easeOutCubic = t => 1 - (1 - t) ** 3;
export const easeInOutCubic = t => t < 0.5 ? 4 * t * t * t : 1 - ((-2 * t + 2) ** 3) / 2;
export const easeOutBack = t => { const c1 = 1.70158; return 1 + (c1 + 1) * (t - 1) ** 3 + c1 * (t - 1) ** 2; };
export const quadOut = t => 1 - (1 - t) * (1 - t);
export function randUnit() {
  const z = Math.random() * 2 - 1, th = Math.random() * Math.PI * 2, r = Math.sqrt(1 - z * z);
  return new V3(r * Math.cos(th), r * Math.sin(th), z);
}
export function basis(axis) {
  const ref = Math.abs(axis.y) < 0.95 ? new V3(0, 1, 0) : new V3(1, 0, 0);
  const u = axis.clone().cross(ref).normalize();
  return [u, axis.clone().cross(u).normalize()];
}

// Farben: Skript arbeitet in sRGB (Color3) -> fuer Rendering linear
export const rgb = (r, g, b) => [r / 255, g / 255, b / 255];
export const lerpC = (a, b, t) => [lerp(a[0], b[0], t), lerp(a[1], b[1], t), lerp(a[2], b[2], t)];
const _c = new THREE.Color();
export function lin(c, out = new THREE.Color()) { return out.setRGB(c[0], c[1], c[2], THREE.SRGBColorSpace); }

// NumberSequence / ColorSequence
export const ns = pts => pts.map(p => [p[0], p[1], p[2] || 0]);
export const cs = pts => pts.map(p => [p[0], lin(p[1])]);
export const NR = (a, b = a) => [a, b];
export function evalNS(seq, t, r = 0) {
  if (typeof seq === 'number') return seq;
  if (t <= seq[0][0]) return seq[0][1] + seq[0][2] * r;
  for (let i = 1; i < seq.length; i++) {
    const b = seq[i];
    if (t <= b[0]) {
      const a = seq[i - 1], k = (t - a[0]) / Math.max(1e-6, b[0] - a[0]);
      return lerp(a[1], b[1], k) + lerp(a[2], b[2], k) * r;
    }
  }
  const l = seq[seq.length - 1];
  return l[1] + l[2] * r;
}
export function evalCS(seq, t, out) {
  if (t <= seq[0][0]) return out.copy(seq[0][1]);
  for (let i = 1; i < seq.length; i++) {
    if (t <= seq[i][0]) {
      const a = seq[i - 1], b = seq[i];
      return out.copy(a[1]).lerp(b[1], (t - a[0]) / Math.max(1e-6, b[0] - a[0]));
    }
  }
  return out.copy(seq[seq.length - 1][1]);
}

/* ================= ZEIT-SYSTEM ================= */
// Jede Szene hat ihren eigenen Zeit-/Emitter-Kontext (mehrere Previews auf einer Seite)
export const newCtx = () => ({ timeScale: 1, updaters: new Set(), waits: [], delays: [], tweens: new Map(), clock: 0, hb: [], emitters: [] });
export let T = newCtx();
export let allEmitters = T.emitters;
export function useCtx(c) { T = c; allEmitters = c.emitters; }
// RunService.Heartbeat:Wait() * timeScale
export const heartbeat = () => new Promise(res => T.hb.push(res));
export const addUpdater = fn => T.updaters.add(fn);
export function animate(duration, step, onDone) {
  let t = 0;
  addUpdater(dt => {
    t += dt;
    const a = clamp(t / duration, 0, 1);
    step(a, dt);
    if (a >= 1) { if (onDone) onDone(); return false; }
    return true;
  });
}
export const scaledWait = s => new Promise(res => T.waits.push({ left: s, res }));
export const delay = (s, fn) => T.delays.push({ left: s, fn });
export const wait = s => new Promise(res => delay(s, res));

// TweenService (Echtzeit, Quad/Out Standard). Neuer Tween auf gleiche Property ersetzt alten.
export function tween(obj, dur, props, ease = quadOut) {
  for (const k in props) {
    const from = obj[k], to = props[k];
    const key = obj;
    let m = T.tweens.get(key);
    if (!m) T.tweens.set(key, (m = {}));
    m[k] = { from: Array.isArray(from) ? from.slice() : from, to, t: 0, dur: Math.max(1e-4, dur), ease };
  }
}
function stepTweens(dt) {
  for (const [obj, m] of T.tweens) {
    let any = false;
    for (const k in m) {
      const tw = m[k];
      tw.t += dt;
      const a = tw.ease(clamp(tw.t / tw.dur, 0, 1));
      obj[k] = Array.isArray(tw.to) ? lerpC(tw.from, tw.to, a) : lerp(tw.from, tw.to, a);
      if (tw.t >= tw.dur) delete m[k]; else any = true;
    }
    if (!any) T.tweens.delete(obj);
  }
}

export function stepTime(rawDt) {
  T.clock += rawDt;
  // Heartbeat: scaledWait (rohes dt * timeScale) + task.delay (Echtzeit)
  for (let i = T.waits.length - 1; i >= 0; i--) {
    const w = T.waits[i];
    w.left -= rawDt * T.timeScale;
    if (w.left <= 0) { T.waits.splice(i, 1); w.res(); }
  }
  if (T.hb.length) { const l = T.hb; T.hb = []; for (const r of l) r(rawDt * T.timeScale); }
  for (let i = T.delays.length - 1; i >= 0; i--) {
    const d = T.delays[i];
    d.left -= rawDt;
    if (d.left <= 0) { T.delays.splice(i, 1); d.fn(); }
  }
  // RenderStepped-Updater
  const dt = Math.min(rawDt, 1 / 20) * T.timeScale;
  for (const fn of [...T.updaters]) {
    let keep;
    try { keep = fn(dt); } catch (e) { console.warn('[VFX] updater', e); keep = false; }
    if (keep === false) T.updaters.delete(fn);
  }
  stepTweens(rawDt);
}

/* ================= PARTIKEL ================= */
const DEF = {
  Enabled: true, Rate: 20, Lifetime: NR(5, 10), Speed: NR(5), SpreadAngle: [0, 0], Drag: 0, Acceleration: new V3(),
  Size: ns([[0, 1], [1, 1]]), Transparency: ns([[0, 0], [1, 0]]), Color: null, LightEmission: 0, LightInfluence: 0,
  Brightness: 1, Rotation: NR(0), RotSpeed: NR(0), Orientation: 'FacingCamera', Squash: 0, ZOffset: 0, LockedToPart: false,
  EmissionDirection: 'Top', Shape: 'Box', ShapeStyle: 'Volume', ShapeInOut: 'Outward', Flipbook: false, TimeScale: 1,
};
const WHITE = cs([[0, [1, 1, 1]], [1, [1, 1, 1]]]);
const DIRS = { Top: new V3(0, 1, 0), Bottom: new V3(0, -1, 0), Front: new V3(0, 0, -1), Back: new V3(0, 0, 1), Right: new V3(1, 0, 0), Left: new V3(-1, 0, 0) };

export class Emitter {
  // host: { kind: 'point'|'box'|'ball', pos: V3, quat: Quaternion, size: V3 }
  constructor(host, tex, props) {
    Object.assign(this, DEF, props);
    if (!this.Color) this.Color = WHITE;
    this.host = host; this.tex = tex; this.acc = 0; this.parts = [];
    allEmitters.push(this);
  }
  spawn() {
    const h = this.host;
    const p = h.pos.clone();
    let dir;
    if (this.Shape === 'Sphere' && h.kind !== 'point') {
      const u = randUnit();
      const R = h.size.x / 2 * (this.ShapeStyle === 'Volume' ? Math.cbrt(Math.random()) : 1);
      p.addScaledVector(u, R);
      dir = this.ShapeInOut === 'Inward' ? u.negate() : u;
    } else {
      if (h.kind === 'box') p.add(new V3(rnd(-0.5, 0.5) * h.size.x, rnd(-0.5, 0.5) * h.size.y, rnd(-0.5, 0.5) * h.size.z).applyQuaternion(h.quat));
      dir = DIRS[this.EmissionDirection].clone().applyQuaternion(h.quat);
    }
    const [sx, sy] = this.SpreadAngle;
    if (sx || sy) {
      const [u, v] = basis(dir);
      dir.applyAxisAngle(u, rad(rnd(-sx, sx))).applyAxisAngle(v, rad(rnd(-sy, sy)));
    }
    const sp = rnd(this.Speed[0], this.Speed[1]);
    const q = {
      p, v: dir.multiplyScalar(sp), age: 0, life: rnd(this.Lifetime[0], this.Lifetime[1]),
      rs: rnd(-1, 1), rt: rnd(-1, 1), rot: rnd(this.Rotation[0], this.Rotation[1]), rotSpeed: rnd(this.RotSpeed[0], this.RotSpeed[1]),
      local: this.LockedToPart ? p.clone().sub(h.pos) : null,
    };
    this.parts.push(q);
  }
  Emit(n) { for (let i = 0; i < n; i++) this.spawn(); }
  Clear() { this.parts.length = 0; }
  step(rawDt) {
    const dt = rawDt * this.TimeScale;
    if (this.Enabled && this.Rate > 0) {
      this.acc += this.Rate * dt;
      while (this.acc >= 1) { this.acc -= 1; this.spawn(); }
    } else this.acc = 0;
    const drag = this.Drag ? Math.pow(2, -this.Drag * dt) : 1;
    const A = this.Acceleration;
    for (let i = this.parts.length - 1; i >= 0; i--) {
      const q = this.parts[i];
      q.age += dt;
      if (q.age >= q.life) { this.parts.splice(i, 1); continue; }
      q.v.multiplyScalar(drag).addScaledVector(A, dt);
      if (q.local) { q.local.addScaledVector(q.v, dt); q.p.copy(this.host.pos).add(q.local); }
      else q.p.addScaledVector(q.v, dt);
      q.rot += q.rotSpeed * dt;
    }
  }
}

/* --- Partikel-Renderer: alle Emitter, global tiefensortiert, ein Draw --- */
const MAXQ = 9000;
export function createParticleRenderer(atlasTex, regions, scene, env) {
  const g = new THREE.BufferGeometry();
  const pos = new Float32Array(MAXQ * 12), uv = new Float32Array(MAXQ * 8), col = new Float32Array(MAXQ * 16);
  const idx = new Uint32Array(MAXQ * 6);
  for (let i = 0; i < MAXQ; i++) idx.set([i * 4, i * 4 + 1, i * 4 + 2, i * 4, i * 4 + 2, i * 4 + 3], i * 6);
  g.setAttribute('position', new THREE.BufferAttribute(pos, 3).setUsage(THREE.DynamicDrawUsage));
  g.setAttribute('uv', new THREE.BufferAttribute(uv, 2).setUsage(THREE.DynamicDrawUsage));
  g.setAttribute('pcolor', new THREE.BufferAttribute(col, 4).setUsage(THREE.DynamicDrawUsage));
  g.setIndex(new THREE.BufferAttribute(idx, 1));
  const mat = new THREE.ShaderMaterial({
    uniforms: { atlas: { value: atlasTex } },
    vertexShader: `attribute vec4 pcolor; varying vec4 vC; varying vec2 vUv;
      void main(){ vUv = uv; vC = pcolor; gl_Position = projectionMatrix * modelViewMatrix * vec4(position,1.0); }`,
    fragmentShader: `uniform sampler2D atlas; varying vec4 vC; varying vec2 vUv;
      void main(){ vec4 t = texture2D(atlas, vUv); gl_FragColor = vec4(vC.rgb * t.rgb * t.a, vC.a * t.a); }`,
    transparent: true, depthWrite: false, depthTest: true,
    blending: THREE.CustomBlending, blendSrc: THREE.OneFactor, blendDst: THREE.OneMinusSrcAlphaFactor,
    blendSrcAlpha: THREE.OneFactor, blendDstAlpha: THREE.OneMinusSrcAlphaFactor,
  });
  const mesh = new THREE.Mesh(g, mat);
  mesh.frustumCulled = false;
  mesh.renderOrder = 10;
  scene.add(mesh);

  const list = [];
  const cR = new V3(), cU = new V3(), cF = new V3(), camP = new V3(), tmpC = new THREE.Color(), lit = new THREE.Color();
  const R = new V3(), U = new V3(), vv = new V3(), c = new V3();

  function draw(camera) {
    camera.getWorldPosition(camP);
    const m = camera.matrixWorld.elements;
    cR.set(m[0], m[1], m[2]); cU.set(m[4], m[5], m[6]); cF.set(-m[8], -m[9], -m[10]);
    list.length = 0;
    for (const e of allEmitters) if (!e.hidden) for (const q of e.parts) {
      q.depth = (q.p.x - camP.x) * cF.x + (q.p.y - camP.y) * cF.y + (q.p.z - camP.z) * cF.z - e.ZOffset;
      if (q.depth < 0.05) continue;
      q.e = e; list.push(q);
    }
    list.sort((a, b) => b.depth - a.depth);
    const n = Math.min(list.length, MAXQ);
    for (let i = 0; i < n; i++) {
      const q = list[i], e = q.e, t = q.age / q.life;
      const size = Math.max(0, evalNS(e.Size, t, q.rs));
      const alpha = 1 - clamp(evalNS(e.Transparency, t, q.rt), 0, 1);
      evalCS(e.Color, t, tmpC);
      // Licht + Nebel (Atmosphere)
      if (e.LightInfluence > 0) { env.litAt(q.p, lit); tmpC.r *= lerp(1, lit.r, e.LightInfluence); tmpC.g *= lerp(1, lit.g, e.LightInfluence); tmpC.b *= lerp(1, lit.b, e.LightInfluence); }
      const fog = env.fogAt(q.p.distanceTo(camP));
      const LE = e.LightEmission;
      const br = e.Brightness;
      let r = tmpC.r * br, gg = tmpC.g * br, b = tmpC.b * br;
      if (LE >= 0.999) { r *= 1 - fog; gg *= 1 - fog; b *= 1 - fog; }
      else { r = lerp(r, env.fogColor.r, fog); gg = lerp(gg, env.fogColor.g, fog); b = lerp(b, env.fogColor.b, fog); }
      const pa = alpha, ao = alpha * (1 - LE);
      // Orientierung
      let w = size / 2, hgt = size / 2;
      if (e.Squash) { const sq = evalNS(e.Squash, t), s = 1 + Math.abs(sq); if (sq >= 0) { hgt *= s; w /= s; } else { w *= s; hgt /= s; } }
      c.copy(q.p).addScaledVector(cF, -e.ZOffset);
      if (e.Orientation === 'VelocityParallel') {
        vv.copy(q.v).addScaledVector(cF, -q.v.dot(cF));
        if (vv.lengthSq() < 1e-8) vv.copy(cU);
        if (e.AlongWidth) { R.copy(vv).normalize(); U.crossVectors(cF, R).normalize(); }
        else { U.copy(vv).normalize(); R.crossVectors(U, cF).normalize(); }
      } else if (e.Orientation === 'VelocityPerpendicular') {
        const nrm = q.v.lengthSq() > 1e-10 ? q.v.clone().normalize() : new V3(0, 1, 0);
        const [bu, bv] = basis(nrm);
        const cr = Math.cos(rad(q.rot)), sr = Math.sin(rad(q.rot));
        R.copy(bu).multiplyScalar(cr).addScaledVector(bv, sr);
        U.copy(bv).multiplyScalar(cr).addScaledVector(bu, -sr);
      } else {
        const cr = Math.cos(rad(q.rot)), sr = Math.sin(rad(q.rot));
        R.copy(cR).multiplyScalar(cr).addScaledVector(cU, sr);
        U.copy(cU).multiplyScalar(cr).addScaledVector(cR, -sr);
      }
      R.multiplyScalar(w); U.multiplyScalar(hgt);
      const o = i * 12;
      pos[o] = c.x - R.x + U.x; pos[o + 1] = c.y - R.y + U.y; pos[o + 2] = c.z - R.z + U.z;
      pos[o + 3] = c.x + R.x + U.x; pos[o + 4] = c.y + R.y + U.y; pos[o + 5] = c.z + R.z + U.z;
      pos[o + 6] = c.x + R.x - U.x; pos[o + 7] = c.y + R.y - U.y; pos[o + 8] = c.z + R.z - U.z;
      pos[o + 9] = c.x - R.x - U.x; pos[o + 10] = c.y - R.y - U.y; pos[o + 11] = c.z - R.z - U.z;
      let rg = regions[e.tex];
      if (rg.frames) rg = rg.frames[Math.min(15, Math.floor(t * 16))];
      const u0 = rg[0], v0 = rg[1], u1 = rg[2], v1 = rg[3];
      const k = i * 8;
      uv[k] = u0; uv[k + 1] = v0; uv[k + 2] = u1; uv[k + 3] = v0; uv[k + 4] = u1; uv[k + 5] = v1; uv[k + 6] = u0; uv[k + 7] = v1;
      const cc = i * 16;
      for (let j = 0; j < 4; j++) { col[cc + j * 4] = r * pa; col[cc + j * 4 + 1] = gg * pa; col[cc + j * 4 + 2] = b * pa; col[cc + j * 4 + 3] = ao; }
    }
    g.setDrawRange(0, n * 6);
    g.attributes.position.needsUpdate = true;
    g.attributes.uv.needsUpdate = true;
    g.attributes.pcolor.needsUpdate = true;
  }
  return { draw, mesh };
}

/* ================= BEAMS + TRAILS ================= */
export class Beam {
  constructor(p) {
    Object.assign(this, { Enabled: false, Segments: 10, Width0: 1, Width1: 1, CurveSize0: 0, CurveSize1: 0, TextureSpeed: 1, TextureLength: 1, Brightness: 1, LightEmission: 1, offset: 0 }, p);
  }
}
export class Trail {
  constructor(p) {
    Object.assign(this, { Enabled: false, Lifetime: 2, MinLength: 0.1, Brightness: 1, pts: [] }, p);
    this.WidthScale = this.WidthScale || ns([[0, 1], [1, 1]]);
  }
  Clear() { this.pts.length = 0; }
  sample(now) {
    while (this.pts.length && now - this.pts[this.pts.length - 1].time > this.Lifetime) this.pts.pop();
    if (!this.Enabled) return;
    const [a, b] = this.att();
    const mid = a.clone().add(b).multiplyScalar(0.5);
    const head = this.pts[0];
    if (!head || head.fixed) {
      this.pts.unshift({ a, b, mid, time: now, fixed: false });
    } else {
      head.a = a; head.b = b; head.mid = mid; head.time = now;
    }
    const prev = this.pts[1];
    if (!prev || prev.mid.distanceTo(mid) >= this.MinLength) this.pts[0].fixed = true;
  }
}

export function createRibbonRenderer(tex, scene) {
  const MAXV = 24000;
  const g = new THREE.BufferGeometry();
  const pos = new Float32Array(MAXV * 3), uv = new Float32Array(MAXV * 2), col = new Float32Array(MAXV * 4);
  g.setAttribute('position', new THREE.BufferAttribute(pos, 3).setUsage(THREE.DynamicDrawUsage));
  g.setAttribute('uv', new THREE.BufferAttribute(uv, 2).setUsage(THREE.DynamicDrawUsage));
  g.setAttribute('pcolor', new THREE.BufferAttribute(col, 4).setUsage(THREE.DynamicDrawUsage));
  const idxArr = new Uint32Array(MAXV * 3);
  g.setIndex(new THREE.BufferAttribute(idxArr, 1).setUsage(THREE.DynamicDrawUsage));
  const mat = new THREE.ShaderMaterial({
    uniforms: { tex: { value: tex } },
    vertexShader: `attribute vec4 pcolor; varying vec4 vC; varying vec2 vUv;
      void main(){ vUv = uv; vC = pcolor; gl_Position = projectionMatrix * modelViewMatrix * vec4(position,1.0); }`,
    fragmentShader: `uniform sampler2D tex; varying vec4 vC; varying vec2 vUv;
      void main(){ vec4 t = texture2D(tex, vUv); gl_FragColor = vec4(vC.rgb * t.rgb * t.a, vC.a * t.a); }`,
    transparent: true, depthWrite: false, side: THREE.DoubleSide,
    blending: THREE.CustomBlending, blendSrc: THREE.OneFactor, blendDst: THREE.OneMinusSrcAlphaFactor,
    blendSrcAlpha: THREE.OneFactor, blendDstAlpha: THREE.OneMinusSrcAlphaFactor,
  });
  const mesh = new THREE.Mesh(g, mat);
  mesh.frustumCulled = false; mesh.renderOrder = 11;
  scene.add(mesh);
  let nv = 0, ni = 0;
  const tc = new THREE.Color();
  const camP = new V3();
  function begin(camera) { nv = 0; ni = 0; camera.getWorldPosition(camP); }
  function strip(points, widths, us, colors, alphas, fallbackSide, le = 1) {
    // points: V3[], widths: half-width scalar or explicit side vectors
    const n = points.length;
    if (n < 2 || nv + n * 2 > MAXV) return;
    const base = nv;
    for (let i = 0; i < n; i++) {
      const p = points[i];
      const tan = points[Math.min(n - 1, i + 1)].clone().sub(points[Math.max(0, i - 1)]);
      const toCam = camP.clone().sub(p);
      let side = tan.cross(toCam);
      if (side.lengthSq() < 1e-8) side = (fallbackSide ? fallbackSide[i] : new V3(0, 1, 0)).clone();
      side.normalize().multiplyScalar(widths[i] / 2);
      const o = nv * 3;
      pos[o] = p.x + side.x; pos[o + 1] = p.y + side.y; pos[o + 2] = p.z + side.z;
      pos[o + 3] = p.x - side.x; pos[o + 4] = p.y - side.y; pos[o + 5] = p.z - side.z;
      uv[nv * 2] = us[i]; uv[nv * 2 + 1] = 0; uv[nv * 2 + 2] = us[i]; uv[nv * 2 + 3] = 1;
      const c = colors[i], a = alphas[i];
      for (let j = 0; j < 2; j++) { const k = (nv + j) * 4; col[k] = c.r * a; col[k + 1] = c.g * a; col[k + 2] = c.b * a; col[k + 3] = a * (1 - le); }
      nv += 2;
    }
    for (let i = 0; i < n - 1; i++) {
      const a = base + i * 2;
      idxArr.set([a, a + 1, a + 2, a + 1, a + 3, a + 2], ni);
      ni += 6;
    }
  }
  function beam(bm, dt, fogAt) {
    bm.offset += bm.TextureSpeed * dt;
    if (!bm.Enabled) return;
    const [P0, ax0] = bm.a0(), [P3, ax1] = bm.a1();
    const P1 = P0.clone().addScaledVector(ax0, bm.CurveSize0), P2 = P3.clone().addScaledVector(ax1, -bm.CurveSize1);
    const N = bm.Segments, pts = [], ws = [], us = [], cols = [], as = [];
    for (let i = 0; i <= N; i++) {
      const t = i / N, it = 1 - t;
      const p = P0.clone().multiplyScalar(it * it * it).addScaledVector(P1, 3 * it * it * t).addScaledVector(P2, 3 * it * t * t).addScaledVector(P3, t * t * t);
      pts.push(p); ws.push(lerp(bm.Width0, bm.Width1, t)); us.push(t / bm.TextureLength - bm.offset);
      evalCS(bm.Color, t, tc); const f = 1 - fogAt(p.distanceTo(camP));
      cols.push(tc.clone().multiplyScalar(bm.Brightness * f)); as.push(1 - clamp(evalNS(bm.Transparency, t), 0, 1));
    }
    strip(pts, ws, us, cols, as, null, bm.LightEmission);
  }
  function trail(tr, now, fogAt) {
    const n = tr.pts.length;
    if (n < 2) return;
    const pts = [], ws = [], us = [], cols = [], as = [], fb = [];
    for (let i = 0; i < n; i++) {
      const q = tr.pts[i], f = clamp((now - q.time) / tr.Lifetime, 0, 1);
      pts.push(q.mid); fb.push(q.b.clone().sub(q.a));
      ws.push(q.a.distanceTo(q.b) * evalNS(tr.WidthScale, f));
      us.push(i / (n - 1));
      evalCS(tr.Color, f, tc); const fg = 1 - fogAt(q.mid.distanceTo(camP));
      cols.push(tc.clone().multiplyScalar(tr.Brightness * fg)); as.push(1 - clamp(evalNS(tr.Transparency, f), 0, 1));
    }
    strip(pts, ws, us, cols, as, fb);
  }
  function end() {
    g.setDrawRange(0, ni);
    g.attributes.position.needsUpdate = true; g.attributes.uv.needsUpdate = true; g.attributes.pcolor.needsUpdate = true; g.index.needsUpdate = true;
  }
  return { begin, beam, trail, end, mesh };
}
