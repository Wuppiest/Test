// PURPLE FUSION v2 – WebGL-Nachbau des Roblox-LocalScripts (gleiche Werte, gleicher Ablauf).
import * as THREE from 'three';
import { EffectComposer } from 'three/examples/jsm/postprocessing/EffectComposer.js';
import { RenderPass } from 'three/examples/jsm/postprocessing/RenderPass.js';
import { UnrealBloomPass } from 'three/examples/jsm/postprocessing/UnrealBloomPass.js';
import { ShaderPass } from 'three/examples/jsm/postprocessing/ShaderPass.js';
import { Pass, FullScreenQuad } from 'three/examples/jsm/postprocessing/Pass.js';
import { noise, fbm3, smooth, clamp, Random } from './noise.js';
import { generateTextures } from './textures.js';
import {
  V3, lerp, rad, rnd, easeOutCubic, easeInOutCubic, easeOutBack, randUnit, basis, rgb, lerpC, lin, ns, cs, NR, evalNS,
  T, newCtx, useCtx, addUpdater, animate, scaledWait, delay, wait, tween, stepTime, allEmitters, Emitter, createParticleRenderer,
  Beam, Trail, createRibbonRenderer,
} from './engine.js';

/* ---------------- CONFIG (1:1 aus dem Script) ---------------- */
const CFG = {
  Blue: rgb(70, 150, 255), BlueCore: rgb(210, 238, 255), BlueDark: rgb(10, 25, 70),
  Red: rgb(255, 45, 60), RedCore: rgb(255, 220, 210), RedDark: rgb(70, 8, 14),
  Purple: rgb(160, 70, 255), PurpleCore: rgb(248, 232, 255), PurpleDark: rgb(35, 8, 70),
  BaseFOV: 70, ProjectileRange: 150, ProjectileTime: 1.15, ProjectileRadius: 7,
};
const FLOOR_Y = 0;
const PARK = new V3(0, 1e4, 0);
const WHITE = [1, 1, 1];

// Umrechnung Roblox-Licht -> three.js (Helligkeits-Kalibrierung)
const LIGHT_K = 7;
const NEON_GAIN = 2.0;

export function create(container) {
  const ctx = newCtx();
  useCtx(ctx);
  /* ---------------- DOM ---------------- */
  const glCanvas = document.createElement('canvas');
  const ovCanvas = document.createElement('canvas');
  for (const c of [glCanvas, ovCanvas]) Object.assign(c.style, { position: 'absolute', inset: '0', width: '100%', height: '100%' });
  ovCanvas.style.touchAction = 'none';
  container.append(glCanvas, ovCanvas);
  const octx = ovCanvas.getContext('2d');

  const renderer = new THREE.WebGLRenderer({ canvas: glCanvas, antialias: false, powerPreference: 'high-performance' });
  renderer.setPixelRatio(Math.min(window.devicePixelRatio || 1, 1.75));
  renderer.shadowMap.enabled = true;
  renderer.shadowMap.type = THREE.PCFSoftShadowMap;
  renderer.toneMapping = THREE.NoToneMapping;

  const scene = new THREE.Scene();
  const camera = new THREE.PerspectiveCamera(70, 1, 0.1, 2000);

  /* ---------------- STATE ---------------- */
  const S = {
    ready: false, loadText: 'Generiere VFX-Assets ...', loadAlpha: 1, active: false,
    casting: false, autoLoop: true,
  };
  let IMG, TEX = {};

  /* =========================================================
     LIGHTING + POST (Lighting-Properties & PostEffects als Objekte)
     ========================================================= */
  const Lighting = { ExposureCompensation: -0.15, Brightness: 1.2 };
  const post = {
    atmo: { Density: 0.38, Color: rgb(40, 34, 60), Decay: rgb(14, 10, 24), Haze: 1.6 },
    bloom: { Intensity: 1.1, Size: 40, Threshold: 0.9 },
    grade: { Contrast: 0.14, Saturation: -0.05, TintColor: rgb(236, 232, 255), Brightness: 0 },
    flash: { Brightness: 0, Contrast: 0, Saturation: 0, TintColor: WHITE },
    dof: { FarIntensity: 0.22, NearIntensity: 0.12, FocusDistance: 16, InFocusRadius: 20 },
    rays: { Intensity: 0.015, Spread: 0.6 },
  };
  const MOODS = {
    idle: { exposure: -0.15, contrast: 0.14, sat: -0.05, tint: rgb(236, 232, 255), density: 0.38, bloom: 1.1 },
    charge: { exposure: -0.75, contrast: 0.3, sat: -0.3, tint: rgb(222, 212, 255), density: 0.5, bloom: 1.5 },
    release: { exposure: -0.35, contrast: 0.24, sat: 0.05, tint: rgb(242, 222, 255), density: 0.44, bloom: 1.7 },
  };
  let currentMood = MOODS.idle;
  function setMood(name, t) {
    const m = MOODS[name];
    currentMood = m;
    tween(Lighting, t, { ExposureCompensation: m.exposure });
    tween(post.grade, t, { Contrast: m.contrast, Saturation: m.sat, TintColor: m.tint });
    tween(post.atmo, t, { Density: m.density });
    tween(post.bloom, t, { Intensity: m.bloom });
  }

  // Atmosphere -> exponentieller Nebel
  const fogColor = new THREE.Color();
  const fog = new THREE.FogExp2(0x000000, 0.006);
  scene.fog = fog;
  const env = {
    fogColor,
    fogAt: d => 1 - Math.exp(-((fog.density * d) ** 2)),
    litAt: null,
  };

  // Licht (ClockTime 0: Mond, Ambient, OutdoorAmbient)
  const ambient = new THREE.AmbientLight(lin(rgb(24, 22, 36)), 28);
  scene.add(ambient);
  const hemi = new THREE.HemisphereLight(lin(rgb(60, 52, 96)), lin(rgb(10, 9, 16)), 3.2);
  scene.add(hemi);
  const moon = new THREE.DirectionalLight(lin(rgb(170, 175, 220)), 1.4);
  moon.position.set(-40, 110, 70);
  moon.target.position.set(0, 0, -20);
  moon.castShadow = true;
  Object.assign(moon.shadow.camera, { left: -150, right: 150, top: 150, bottom: -150, near: 1, far: 400 });
  moon.shadow.mapSize.set(2048, 2048);
  moon.shadow.bias = -0.0006;
  moon.shadow.radius = 3;
  scene.add(moon, moon.target);

  const pointLights = [];
  function PointLight(color, brightness, range, shadows) {
    const l = new THREE.PointLight(lin(color), brightness * LIGHT_K, range, 1);
    l.userData = { B: brightness, color: color.slice() };
    if (shadows) { l.castShadow = true; l.shadow.mapSize.set(256, 256); l.shadow.bias = -0.01; l.shadow.camera.near = 0.3; }
    pointLights.push(l);
    scene.add(l);
    return l;
  }
  const setBright = (l, b) => { l.userData.B = b; l.intensity = b * LIGHT_K; };
  const setLColor = (l, c) => { l.userData.color = c; lin(c, l.color); };

  // LightInfluence fuer Partikel: Ambient + Punktlichter
  const AMB_P = lin(rgb(70, 64, 100));
  const _l = new THREE.Color();
  env.litAt = (p, out) => {
    out.copy(AMB_P);
    for (const l of pointLights) {
      if (l.intensity <= 0 || !l.visible) continue;
      const d = l.position.distanceTo(p);
      if (d >= l.distance) continue;
      const k = (1 - d / l.distance) ** 2 * l.userData.B * 0.55;
      lin(l.userData.color, _l);
      out.r += _l.r * k; out.g += _l.g * k; out.b += _l.b * k;
    }
    return out;
  };

  /* ---------------- POST-PROCESSING ---------------- */
  const rt = new THREE.WebGLRenderTarget(4, 4, { type: THREE.HalfFloatType });
  rt.depthTexture = new THREE.DepthTexture(4, 4);
  const composer = new EffectComposer(renderer, rt);
  composer.addPass(new RenderPass(scene, camera));

  // DepthOfFieldEffect (Far/Near-Intensity, FocusDistance, InFocusRadius)
  class DoFPass extends Pass {
    constructor() {
      super();
      this.mat = new THREE.ShaderMaterial({
        uniforms: { tColor: { value: null }, tDepth: { value: null }, near: { value: 0.1 }, far: { value: 2000 }, focus: { value: 16 }, radius: { value: 20 },
          farI: { value: 0.22 }, nearI: { value: 0.12 }, res: { value: new THREE.Vector2(1, 1) } },
        vertexShader: 'varying vec2 vUv; void main(){ vUv = uv; gl_Position = vec4(position.xy, 0.0, 1.0); }',
        fragmentShader: `#include <packing>
          uniform sampler2D tColor, tDepth; uniform float near, far, focus, radius, farI, nearI; uniform vec2 res; varying vec2 vUv;
          float dist(vec2 uv){ return -perspectiveDepthToViewZ(texture2D(tDepth, uv).x, near, far); }
          float coc(float d){
            float f = farI * smoothstep(focus + radius, focus + radius + 60.0, d);
            float n = nearI * (1.0 - smoothstep(max(focus - radius, 0.0) * 0.5, max(focus - radius, 0.0), d));
            return clamp(max(f, n), 0.0, 1.0);
          }
          void main(){
            vec4 base = texture2D(tColor, vUv);
            float c0 = coc(dist(vUv));
            if (c0 < 0.01) { gl_FragColor = base; return; }
            float px = c0 * 14.0 * res.y / 720.0;
            vec3 acc = base.rgb; float wsum = 1.0;
            for (int i = 0; i < 20; i++) {
              float fi = float(i);
              float a = fi * 2.39996;
              float r = sqrt((fi + 0.5) / 20.0);
              vec2 o = vec2(cos(a), sin(a)) * r * px / res;
              float cs = coc(dist(vUv + o));
              float w = clamp(cs / max(c0, 0.001), 0.0, 1.0);
              acc += texture2D(tColor, vUv + o).rgb * w; wsum += w;
            }
            gl_FragColor = vec4(acc / wsum, base.a);
          }`,
        depthTest: false, depthWrite: false,
      });
      this.fsQuad = new FullScreenQuad(this.mat);
    }
    render(r, writeBuffer, readBuffer) {
      const u = this.mat.uniforms;
      u.tColor.value = readBuffer.texture; u.tDepth.value = readBuffer.depthTexture;
      u.near.value = camera.near; u.far.value = camera.far;
      u.focus.value = post.dof.FocusDistance; u.radius.value = post.dof.InFocusRadius;
      u.farI.value = post.dof.FarIntensity; u.nearI.value = post.dof.NearIntensity;
      u.res.value.set(readBuffer.width, readBuffer.height);
      r.setRenderTarget(this.renderToScreen ? null : writeBuffer);
      this.fsQuad.render(r);
    }
  }
  const dofPass = new DoFPass();
  composer.addPass(dofPass);
  const bloomPass = new UnrealBloomPass(new THREE.Vector2(256, 256), 1, 0.5, 0.9);
  composer.addPass(bloomPass);

  // Exposure + Tonemapping + ColorCorrection(Grade) + ColorCorrection(Flash) + sRGB
  const finalPass = new ShaderPass({
    uniforms: { tDiffuse: { value: null }, exposure: { value: 1 }, gC: { value: 0 }, gS: { value: 0 }, gT: { value: new THREE.Vector3(1, 1, 1) },
      fB: { value: 0 }, fC: { value: 0 }, fS: { value: 0 } },
    vertexShader: 'varying vec2 vUv; void main(){ vUv = uv; gl_Position = projectionMatrix * modelViewMatrix * vec4(position,1.0); }',
    fragmentShader: `uniform sampler2D tDiffuse; uniform float exposure, gC, gS, fB, fC, fS; uniform vec3 gT; varying vec2 vUv;
      vec3 aces(vec3 x){ return clamp((x*(2.51*x+0.03))/(x*(2.43*x+0.59)+0.14), 0.0, 1.0); }
      vec3 toSRGB(vec3 c){ return mix(c * 12.92, 1.055 * pow(c, vec3(1.0/2.4)) - 0.055, step(0.0031308, c)); }
      vec3 cc(vec3 c, float b, float con, float sat, vec3 tint){
        c += b; c = (c - 0.5) * (1.0 + con) + 0.5;
        float l = dot(c, vec3(0.299, 0.587, 0.114)); c = mix(vec3(l), c, 1.0 + sat);
        return c * tint;
      }
      void main(){
        vec3 c = texture2D(tDiffuse, vUv).rgb * exposure;
        c = toSRGB(aces(c));
        c = cc(c, 0.0, gC, gS, gT);
        c = cc(c, fB, fC, fS, vec3(1.0));
        gl_FragColor = vec4(clamp(c, 0.0, 1.0), 1.0);
      }`,
  });
  composer.addPass(finalPass);

  function applyPost() {
    const atmoK = post.atmo.Density / 0.38;
    fog.density = 0.0058 * atmoK;
    lin(lerpC(post.atmo.Color, post.atmo.Decay, 0.35), fogColor).multiplyScalar(0.55);
    fog.color.copy(fogColor);
    bloomPass.strength = post.bloom.Intensity * 0.34;
    bloomPass.radius = clamp(post.bloom.Size / 100, 0, 1);
    bloomPass.threshold = post.bloom.Threshold;
    const u = finalPass.uniforms;
    u.exposure.value = Math.pow(2, Lighting.ExposureCompensation) * 1.9;
    u.gC.value = post.grade.Contrast; u.gS.value = post.grade.Saturation;
    u.gT.value.set(...post.grade.TintColor);
    u.fB.value = post.flash.Brightness; u.fC.value = post.flash.Contrast; u.fS.value = post.flash.Saturation;
    skyMat.uniforms.horizon.value.copy(fogColor);
  }

  /* ---------------- SKY (StarCount 4000, keine Himmelskoerper) ---------------- */
  const skyMat = new THREE.ShaderMaterial({
    uniforms: { horizon: { value: new THREE.Color() }, zenith: { value: lin(rgb(4, 3, 9)) } },
    vertexShader: 'varying vec3 vDir; void main(){ vDir = position; gl_Position = projectionMatrix * modelViewMatrix * vec4(position,1.0); }',
    fragmentShader: `uniform vec3 horizon, zenith; varying vec3 vDir;
      void main(){ float h = normalize(vDir).y; gl_FragColor = vec4(mix(horizon * 1.25, zenith, smoothstep(-0.02, 0.55, h)), 1.0); }`,
    side: THREE.BackSide, depthWrite: false, fog: false,
  });
  const sky = new THREE.Mesh(new THREE.SphereGeometry(1500, 32, 16), skyMat);
  sky.renderOrder = -10;
  scene.add(sky);
  {
    const N = 4000, pos = new Float32Array(N * 3), sz = new Float32Array(N), br = new Float32Array(N);
    for (let i = 0; i < N; i++) {
      const u = randUnit(); u.y = Math.abs(u.y);
      pos.set([u.x * 1400, u.y * 1400, u.z * 1400], i * 3);
      sz[i] = 0.8 + Math.random() ** 3 * 2.2; br[i] = 0.25 + Math.random() * 0.75;
    }
    const g = new THREE.BufferGeometry();
    g.setAttribute('position', new THREE.BufferAttribute(pos, 3));
    g.setAttribute('sz', new THREE.BufferAttribute(sz, 1));
    g.setAttribute('br', new THREE.BufferAttribute(br, 1));
    const m = new THREE.ShaderMaterial({
      uniforms: { pr: { value: 1 } },
      vertexShader: `attribute float sz, br; uniform float pr; varying float vB;
        void main(){ vec4 mv = modelViewMatrix * vec4(position,1.0); gl_Position = projectionMatrix * mv; gl_PointSize = sz * pr;
          float h = normalize(position).y; vB = br * smoothstep(0.04, 0.4, h); }`,
      fragmentShader: `varying float vB; void main(){ vec2 d = gl_PointCoord - 0.5; float a = smoothstep(0.5, 0.1, length(d)); gl_FragColor = vec4(vec3(0.9,0.9,1.0) * vB * a * 0.6, 0.0); }`,
      transparent: true, depthWrite: false, blending: THREE.AdditiveBlending, fog: false,
    });
    const stars = new THREE.Points(g, m);
    stars.renderOrder = -9;
    stars.frustumCulled = false;
    scene.add(stars);
    S.starMat = m;
  }

  /* =========================================================
     MESHES (EditableMesh-Port)
     ========================================================= */
  function fixSeam(geo, cols, rows) {
    const n = geo.attributes.normal;
    for (let j = 0; j < rows; j++) {
      const a = j * (cols + 1), b = a + cols;
      const x = n.getX(a) + n.getX(b), y = n.getY(a) + n.getY(b), z = n.getZ(a) + n.getZ(b);
      const l = Math.hypot(x, y, z) || 1;
      n.setXYZ(a, x / l, y / l, z / l); n.setXYZ(b, x / l, y / l, z / l);
    }
    n.needsUpdate = true;
  }
  function buildSphere(segU, segV, posFn) {
    const P = [], UV = [], dirs = [], I = [];
    for (let j = 0; j <= segV; j++) {
      const phi = Math.PI * j / segV;
      for (let i = 0; i <= segU; i++) {
        const th = 2 * Math.PI * (i % segU) / segU;
        const dir = new V3(Math.sin(phi) * Math.cos(th), Math.cos(phi), Math.sin(phi) * Math.sin(th));
        const p = posFn(dir, i / segU, j / segV);
        P.push(p.x, p.y, p.z); UV.push(i / segU, j / segV); dirs.push(dir);
      }
    }
    const id = (j, i) => j * (segU + 1) + i;
    for (let j = 0; j < segV; j++) for (let i = 0; i < segU; i++) {
      const a = id(j, i), b = id(j, i + 1), c = id(j + 1, i), d = id(j + 1, i + 1);
      if (j !== 0) I.push(a, b, c);
      if (j !== segV - 1) I.push(b, d, c);
    }
    const g = new THREE.BufferGeometry();
    g.setAttribute('position', new THREE.Float32BufferAttribute(P, 3));
    g.setAttribute('uv', new THREE.Float32BufferAttribute(UV, 2));
    g.setIndex(I);
    g.computeVertexNormals();
    fixSeam(g, segU, segV + 1);
    g.userData = { dirs, segU, segV };
    return g;
  }
  function fitToSize(geo) { // MeshPart: Bounding-Box -> Einheitswuerfel (Size skaliert)
    geo.computeBoundingBox();
    const b = geo.boundingBox, c = b.getCenter(new V3()), s = b.getSize(new V3());
    geo.translate(-c.x, -c.y, -c.z);
    geo.scale(1 / s.x, 1 / s.y, 1 / s.z);
    geo.computeBoundingBox(); geo.computeBoundingSphere();
    return geo;
  }
  function buildColumn(seed) {
    const NA = 44, ys = [];
    for (let k = 0; k <= 12; k++) ys.push(0.13 * k / 12);
    for (let k = 1; k <= 14; k++) ys.push(0.13 + 0.73 * k / 14);
    for (let k = 1; k <= 12; k++) ys.push(0.86 + 0.14 * k / 12);
    const bump = (y, c, w) => Math.exp(-(((y - c) / w) ** 2));
    let maxR = 0;
    const P = [], UV = [], I = [];
    for (const y of ys) {
      const baseR = (1 - 0.07 * y) + 0.32 * bump(y, 0.03, 0.028) + 0.16 * bump(y, 0.085, 0.014) + 0.15 * bump(y, 0.9, 0.014) + 0.34 * bump(y, 0.965, 0.03);
      const shaft = smooth(0.1, 0.13, y) * (1 - smooth(0.86, 0.89, y));
      for (let i = 0; i <= NA; i++) {
        const th = 2 * Math.PI * (i % NA) / NA;
        const flute = ((0.5 + 0.5 * Math.cos(th * 18)) ** 3) * 0.065 * shaft;
        const n = fbm3(Math.cos(th) * 1.6 + seed, y * 6, Math.sin(th) * 1.6 - seed, 4);
        const chip = Math.max(0, n - 0.16) * 0.9;
        const r = baseR * (1 - flute) * (1 - chip);
        maxR = Math.max(maxR, r);
        P.push(Math.cos(th) * r, y, Math.sin(th) * r);
        UV.push(i / NA * 2, y * 3);
      }
    }
    const id = (j, i) => j * (NA + 1) + i;
    for (let j = 0; j < ys.length - 1; j++) for (let i = 0; i < NA; i++) {
      const a = id(j, i), b = id(j, i + 1), c = id(j + 1, i), d = id(j + 1, i + 1);
      I.push(a, c, b, b, c, d);
    }
    const side = new THREE.BufferGeometry();
    side.setAttribute('position', new THREE.Float32BufferAttribute(P, 3));
    side.setAttribute('uv', new THREE.Float32BufferAttribute(UV, 2));
    side.setIndex(I);
    side.computeVertexNormals();
    fixSeam(side, NA, ys.length);
    // Deckel (flache Normalen)
    const CP = [], CN = [], CU = [];
    const last = ys.length - 1;
    for (let i = 0; i < NA; i++) {
      const b0 = id(0, i), b1 = id(0, i + 1), t0 = id(last, i), t1 = id(last, i + 1);
      CP.push(0, 0, 0, P[b0 * 3], P[b0 * 3 + 1], P[b0 * 3 + 2], P[b1 * 3], P[b1 * 3 + 1], P[b1 * 3 + 2]);
      CN.push(0, -1, 0, 0, -1, 0, 0, -1, 0);
      CP.push(0, 1, 0, P[t1 * 3], P[t1 * 3 + 1], P[t1 * 3 + 2], P[t0 * 3], P[t0 * 3 + 1], P[t0 * 3 + 2]);
      CN.push(0, 1, 0, 0, 1, 0, 0, 1, 0);
      for (let k = 0; k < 6; k++) CU.push(0.5, 0.5);
    }
    const caps = new THREE.BufferGeometry();
    caps.setAttribute('position', new THREE.Float32BufferAttribute(CP, 3));
    caps.setAttribute('normal', new THREE.Float32BufferAttribute(CN, 3));
    caps.setAttribute('uv', new THREE.Float32BufferAttribute(CU, 2));
    const g = mergeGeos([side.toNonIndexed(), caps]);
    return { geo: fitToSize(g), maxR };
  }
  function mergeGeos(list) {
    let n = 0;
    for (const g of list) n += g.attributes.position.count;
    const P = new Float32Array(n * 3), N = new Float32Array(n * 3), U = new Float32Array(n * 2);
    let o = 0;
    for (const g of list) {
      P.set(g.attributes.position.array, o * 3); N.set(g.attributes.normal.array, o * 3); U.set(g.attributes.uv.array, o * 2);
      o += g.attributes.position.count;
    }
    const g = new THREE.BufferGeometry();
    g.setAttribute('position', new THREE.BufferAttribute(P, 3));
    g.setAttribute('normal', new THREE.BufferAttribute(N, 3));
    g.setAttribute('uv', new THREE.BufferAttribute(U, 2));
    return g;
  }
  const rockPos = seed => dir => {
    const n = fbm3(dir.x * 1.6 + seed, dir.y * 1.6, dir.z * 1.6 - seed, 4);
    const ridge = clamp(1 - Math.abs(fbm3(dir.x * 3.5, dir.y * 3.5 + seed, dir.z * 3.5, 3) * 2.2), 0, 1) ** 3;
    const r = 1 + n * 0.6 + ridge * 0.12;
    const p = dir.clone().multiplyScalar(r);
    if (p.y < -0.3) p.y = -0.3 + (p.y + 0.3) * 0.15;
    return new V3(p.x * 1.15, p.y * 0.8, p.z);
  };

  /* ---------------- Stein-Material (Part-Farbe + Texture-Overlay) ---------------- */
  function stoneMixMaterial(rough = 0.85) {
    const m = new THREE.MeshStandardMaterial({ map: TEX.stone, vertexColors: true, roughness: rough, metalness: 0 });
    m.onBeforeCompile = sh => {
      sh.vertexShader = sh.vertexShader
        .replace('#include <common>', '#include <common>\nattribute vec3 tint; attribute float texAmt; varying vec3 vTint; varying float vTexAmt;')
        .replace('#include <begin_vertex>', '#include <begin_vertex>\nvTint = tint; vTexAmt = texAmt;');
      sh.fragmentShader = sh.fragmentShader
        .replace('#include <common>', '#include <common>\nvarying vec3 vTint; varying float vTexAmt;')
        .replace('#include <map_fragment>', 'vec4 sampledDiffuseColor = texture2D( map, vMapUv );\ndiffuseColor.rgb = mix(vColor.rgb, sampledDiffuseColor.rgb * vTint, vTexAmt);')
        .replace('#include <color_fragment>', '');
    };
    return m;
  }
  const FACES = {
    Right: [new V3(1, 0, 0), new V3(0, 0, -1)], Left: [new V3(-1, 0, 0), new V3(0, 0, 1)],
    Top: [new V3(0, 1, 0), new V3(1, 0, 0)], Bottom: [new V3(0, -1, 0), new V3(1, 0, 0)],
    Back: [new V3(0, 0, 1), new V3(1, 0, 0)], Front: [new V3(0, 0, -1), new V3(-1, 0, 0)],
  };
  class Builder {
    constructor() { this.P = []; this.N = []; this.U = []; this.C = []; this.Tn = []; this.A = []; }
    box(size, mat4, color, texs = {}) {
      const nm = new THREE.Matrix3().getNormalMatrix(mat4);
      const half = size.clone().multiplyScalar(0.5);
      const col = lin(color);
      for (const name in FACES) {
        const [n, u] = FACES[name], v = n.clone().cross(u);
        const hn = Math.abs(n.dot(half)), hu = Math.abs(u.x * half.x + u.y * half.y + u.z * half.z), hv = Math.abs(v.x * half.x + v.y * half.y + v.z * half.z);
        const tx = texs[name];
        const tint = tx ? lin(tx.tint) : col;
        const amt = tx ? 1 - tx.transp : 0;
        const corners = [[-1, -1], [1, -1], [1, 1], [-1, 1]];
        const wn = n.clone().applyMatrix3(nm).normalize();
        const pts = corners.map(([a, b]) => n.clone().multiplyScalar(hn).addScaledVector(u, a * hu).addScaledVector(v, b * hv).applyMatrix4(mat4));
        const uvs = corners.map(([a, b]) => tx ? [(a * hu + hu + tx.ou) / tx.studs, (b * hv + hv + tx.ov) / tx.studs] : [0, 0]);
        for (const k of [0, 1, 2, 0, 2, 3]) {
          this.P.push(pts[k].x, pts[k].y, pts[k].z); this.N.push(wn.x, wn.y, wn.z); this.U.push(uvs[k][0], uvs[k][1]);
          this.C.push(col.r, col.g, col.b); this.Tn.push(tint.r, tint.g, tint.b); this.A.push(amt);
        }
      }
    }
    geometry() {
      const g = new THREE.BufferGeometry();
      g.setAttribute('position', new THREE.Float32BufferAttribute(this.P, 3));
      g.setAttribute('normal', new THREE.Float32BufferAttribute(this.N, 3));
      g.setAttribute('uv', new THREE.Float32BufferAttribute(this.U, 2));
      g.setAttribute('color', new THREE.Float32BufferAttribute(this.C, 3));
      g.setAttribute('tint', new THREE.Float32BufferAttribute(this.Tn, 3));
      g.setAttribute('texAmt', new THREE.Float32BufferAttribute(this.A, 1));
      return g;
    }
  }
  const CF = (pos, ex = 0, ey = 0, ez = 0) => new THREE.Matrix4().compose(pos, new THREE.Quaternion().setFromEuler(new THREE.Euler(ex, ey, ez, 'XYZ')), new V3(1, 1, 1));
  const stoneTex = (tint, studs, transp) => ({ tint, studs, transp, ou: Math.random() * studs, ov: Math.random() * studs });

  /* =========================================================
     SCENE
     ========================================================= */
  const COLUMN_MESHES = [], ROCK_MESHES = [];
  const pillars = [];
  let staticMat, columnMat, rockMat;

  function buildScene() {
    staticMat = stoneMixMaterial(0.88);
    columnMat = new THREE.MeshStandardMaterial({ map: TEX.stone, roughness: 0.55, metalness: 0 });
    rockMat = new THREE.MeshStandardMaterial({ map: TEX.stone, roughness: 0.95, metalness: 0 });
    const B = new Builder();
    // Boden
    {
      const rng = Random(42), TILE = 16, N = 16;
      B.box(new V3(TILE * N + 8, 2, TILE * N + 8), CF(new V3(0, -1.15, 0)), rgb(8, 7, 12));
      for (let ix = 0; ix < N; ix++) for (let iz = 0; iz < N; iz++) {
        const x = (ix - N / 2 + 0.5) * TILE, z = (iz - N / 2 + 0.5) * TILE;
        const shade = rng.NextNumber();
        const m = CF(new V3(x, rng.NextNumber(-0.03, 0.03) - 1, z), 0, 0, rad(rng.NextNumber(-0.15, 0.15)));
        rng.NextInteger(1, 5);
        B.box(new V3(TILE - 0.18, 2, TILE - 0.18), m, lerpC(rgb(26, 24, 32), rgb(44, 41, 52), shade),
          { Top: stoneTex(lerpC(rgb(70, 66, 84), rgb(100, 95, 115), shade), rng.NextNumber(9, 14), 0.35) });
      }
    }
    // Saeulen
    const rng = Random(7);
    [22, 2, -18, -38, -58, -80].forEach((z, zi) => {
      for (const x of [-24, -10, 10, 24]) makePillar(new V3(x + rng.NextNumber(-2, 2), 0, z + rng.NextNumber(-3, 3)), rng.NextNumber(10, 16), (zi + 1) * 100 + x + 50);
    });
    [12, -28, -68].forEach((z, i) => makePillar(new V3(rng.NextNumber(-3, 3), 0, z), rng.NextNumber(11, 15), 900 + i + 1));
    // Felsen
    for (let i = 1; i <= 22; i++) {
      const x = rng.NextNumber(-60, 60), z = rng.NextNumber(-105, 65);
      if (Math.abs(x) > 8) makeRock(new V3(x, 0, z), rng.NextNumber(1.2, 3.4), 500 + i);
    }
    // Ruinenmauern
    const wall = (pos, length, yaw, seed) => {
      const r = Random(seed), segs = Math.floor(length / 6);
      for (let i = 0; i < segs; i++) {
        const h = r.NextNumber(4, 16);
        const m = CF(pos, 0, yaw).multiply(CF(new V3((i - segs / 2) * 6, h / 2, 0))).multiply(CF(new V3(), 0, 0, rad(r.NextNumber(-2, 2))));
        const t = rgb(80, 76, 92);
        B.box(new V3(5.8, h, 3), m, lerpC(rgb(38, 36, 46), rgb(58, 55, 68), r.NextNumber()), { Front: stoneTex(t, 6, 0.4), Back: stoneTex(t, 6, 0.4) });
      }
    };
    wall(new V3(0, 0, -112), 140, 0, 1);
    wall(new V3(-70, 0, -20), 150, rad(90), 2);
    wall(new V3(70, 0, -20), 150, rad(90), 3);
    wall(new V3(0, 0, 75), 140, 0, 4);
    const mesh = new THREE.Mesh(B.geometry(), staticMat);
    mesh.receiveShadow = true; mesh.castShadow = true;
    scene.add(mesh);
  }

  function makePillar(pos, height, seed) {
    const rng = Random(seed);
    const group = new THREE.Group();
    const stone = lerpC(rgb(78, 74, 90), rgb(56, 54, 66), rng.NextNumber());
    const entry = { group, pos, radius: 2.3, height: height + 3, lights: [], alive: true, stone };
    const dark = lerpC(stone, [0, 0, 0], 0.3);
    const t = rgb(90, 86, 104);
    const B = new Builder();
    B.box(new V3(4.4, 1, 4.4), CF(pos.clone().add(new V3(0, 0.5, 0))), dark, { Front: stoneTex(t, 4, 0.3), Back: stoneTex(t, 4, 0.3), Left: stoneTex(t, 4, 0.3), Right: stoneTex(t, 4, 0.3) });
    const col = COLUMN_MESHES[seed % COLUMN_MESHES.length];
    const s = 1.45 / col.maxR;
    const shaft = new THREE.Mesh(col.geo, columnMat);
    shaft.scale.set(2 * col.maxR * s, height + 1.6, 2 * col.maxR * s);
    shaft.position.copy(pos).add(new V3(0, 1 + (height + 1.6) / 2, 0));
    shaft.rotation.y = rng.NextNumber(0, Math.PI * 2);
    shaft.castShadow = shaft.receiveShadow = true;
    group.add(shaft);
    B.box(new V3(3.9, 0.7, 3.9), CF(pos.clone().add(new V3(0, 2.95 + height, 0)), 0, rad(rng.NextNumber(-8, 8))), dark, { Front: stoneTex(t, 4, 0.3), Right: stoneTex(t, 4, 0.3) });
    const bm = new THREE.Mesh(B.geometry(), staticMat);
    bm.castShadow = bm.receiveShadow = true;
    group.add(bm);
    if (rng.NextNumber() < 0.55) {
      const cr = new THREE.Mesh(new THREE.BoxGeometry(0.6, 1.4, 0.6), neonMat(rgb(115, 90, 255)));
      cr.position.copy(pos).add(new V3(0, 4.2 + height, 0));
      cr.rotation.set(rad(45), rad(rng.NextNumber(0, 90)), rad(45));
      group.add(cr);
      const l = PointLight(rgb(120, 100, 255), 1.3, 15, false);
      l.position.copy(cr.position);
      entry.lights.push(l);
    }
    scene.add(group);
    pillars.push(entry);
  }

  function makeRock(pos, s, seed) {
    const rng = Random(seed);
    const n = rng.NextInteger(1, 3);
    for (let i = 1; i <= n; i++) {
      const sc = s * (i === 1 ? 1 : rng.NextNumber(0.35, 0.6));
      const m = new THREE.Mesh(ROCK_MESHES[rng.NextInteger(0, ROCK_MESHES.length - 1)], rockMat);
      m.scale.set(rng.NextNumber(1.6, 2.4) * sc, rng.NextNumber(1, 1.6) * sc, rng.NextNumber(1.6, 2.4) * sc);
      m.position.copy(pos).add(new V3(rng.NextNumber(-0.7, 0.7) * s, 0.35 * sc, rng.NextNumber(-0.7, 0.7) * s));
      m.rotation.set(rng.NextNumber(-0.2, 0.2), rng.NextNumber(0, Math.PI * 2), rng.NextNumber(-0.2, 0.2));
      m.castShadow = m.receiveShadow = true;
      scene.add(m);
    }
  }

  /* ---------------- Material-Fabriken ---------------- */
  function neonMat(color, transp = 0) {
    const m = new THREE.MeshBasicMaterial({ color: lin(color).multiplyScalar(NEON_GAIN), transparent: transp > 0, opacity: 1 - transp });
    m.userData.base = color;
    return m;
  }
  function glassMat(color) {
    return new THREE.MeshPhysicalMaterial({
      color: lin(lerpC(color, WHITE, 0.35)), metalness: 0, roughness: 0.04, transmission: 1, thickness: 1.2, ior: 1.33,
      transparent: true, opacity: 0, specularIntensity: 1, envMapIntensity: 0, depthWrite: false,
    });
  }
  function forceFieldMat(color) {
    return new THREE.ShaderMaterial({
      uniforms: { tex: { value: TEX.plasma }, color: { value: lin(color) }, opacity: { value: 0 }, time: { value: 0 } },
      vertexShader: `varying vec2 vUv; varying vec3 vN; varying vec3 vV;
        void main(){ vUv = uv; vec4 mv = modelViewMatrix * vec4(position,1.0); vN = normalize(normalMatrix * normal); vV = -mv.xyz; gl_Position = projectionMatrix * mv; }`,
      fragmentShader: `uniform sampler2D tex; uniform vec3 color; uniform float opacity, time; varying vec2 vUv; varying vec3 vN; varying vec3 vV;
        void main(){
          float ndv = abs(dot(normalize(vN), normalize(vV)));
          float fr = pow(1.0 - ndv, 2.2);
          float p1 = texture2D(tex, vUv * vec2(2.0, 1.0) + vec2(time * 0.06, -time * 0.21)).r;
          float p2 = texture2D(tex, vUv * vec2(1.0, 2.0) + vec2(-time * 0.11, time * 0.07)).r;
          float k = (p1 * 0.85 + p2 * 0.45) * (0.3 + 1.6 * fr) + fr * 0.45;
          gl_FragColor = vec4(color * k * 2.4 * opacity, 0.0);
        }`,
      transparent: true, depthWrite: false, side: THREE.DoubleSide,
      blending: THREE.CustomBlending, blendSrc: THREE.OneFactor, blendDst: THREE.OneMinusSrcAlphaFactor,
    });
  }
  // Highlight (Fresnel-Rim / Fill), DepthMode Occluded
  function highlightSphereMat() {
    return new THREE.ShaderMaterial({
      uniforms: { fill: { value: new THREE.Color() }, outline: { value: new THREE.Color() }, fillA: { value: 0 }, outA: { value: 0 } },
      vertexShader: `varying vec3 vN; varying vec3 vV; void main(){ vec4 mv = modelViewMatrix * vec4(position,1.0); vN = normalize(normalMatrix * normal); vV = -mv.xyz; gl_Position = projectionMatrix * mv; }`,
      fragmentShader: `uniform vec3 fill, outline; uniform float fillA, outA; varying vec3 vN; varying vec3 vV;
        void main(){ float ndv = abs(dot(normalize(vN), normalize(vV))); float w = fwidth(ndv);
          float e = 1.0 - smoothstep(0.0, w * 3.0 + 0.015, ndv);
          float a = max(fillA * (1.0 - e), outA * e); vec3 c = mix(fill, outline, e);
          gl_FragColor = vec4(c * a, a); }`,
      transparent: true, depthWrite: false,
      blending: THREE.CustomBlending, blendSrc: THREE.OneFactor, blendDst: THREE.OneMinusSrcAlphaFactor,
    });
  }
  function outlineMat() {
    return new THREE.ShaderMaterial({
      uniforms: { color: { value: new THREE.Color() }, alpha: { value: 0 }, px: { value: 1.6 }, res: { value: new THREE.Vector2(1, 1) } },
      vertexShader: `uniform float px; uniform vec2 res;
        void main(){ vec4 clip = projectionMatrix * modelViewMatrix * vec4(position,1.0);
          vec3 nv = normalize(normalMatrix * normal); vec2 d = (projectionMatrix * vec4(nv, 0.0)).xy;
          d = length(d) > 1e-5 ? normalize(d) : vec2(0.0); clip.xy += d * px * 2.0 / res * clip.w; gl_Position = clip; }`,
      fragmentShader: 'uniform vec3 color; uniform float alpha; void main(){ gl_FragColor = vec4(color * alpha, alpha); }',
      side: THREE.BackSide, transparent: true, depthWrite: false,
      blending: THREE.CustomBlending, blendSrc: THREE.OneFactor, blendDst: THREE.OneMinusSrcAlphaFactor,
    });
  }

  /* =========================================================
     ATMOSPHERE-PARTIKEL, FX-EMITTER, POOLS
     ========================================================= */
  const Q0 = new THREE.Quaternion();
  const host = (kind, pos, size = new V3(), quat = Q0) => ({ kind, pos, size, quat });
  let FX = {}, fxHost, particleR, ribbonE, ribbonF;

  function buildEmitters() {
    new Emitter(host('box', new V3(0, 9, -15), new V3(120, 18, 140)), 'glow', {
      Rate: 55, Lifetime: NR(8, 12), Speed: NR(0.1, 0.5), SpreadAngle: [180, 180],
      Size: ns([[0, 0.06, 0.03], [1, 0.09, 0.04]]), Transparency: ns([[0, 1], [0.2, 0.4], [0.8, 0.5], [1, 1]]),
      Color: cs([[0, rgb(210, 200, 255)], [1, rgb(150, 140, 200)]]), LightEmission: 0.4, LightInfluence: 1,
    });
    new Emitter(host('box', new V3(0, 1.2, -15), new V3(160, 1, 170)), 'wisp', {
      Rate: 12, Lifetime: NR(10, 14), Speed: NR(0.2, 0.7), SpreadAngle: [180, 10],
      Size: ns([[0, 10, 3], [1, 18, 4]]), Transparency: ns([[0, 1], [0.25, 0.86, 0.04], [0.75, 0.88, 0.04], [1, 1]]),
      Color: cs([[0, rgb(70, 60, 100)], [1, rgb(34, 30, 50)]]), LightEmission: 0, LightInfluence: 1, Rotation: NR(0, 360), RotSpeed: NR(-6, 6),
    });
    fxHost = host('point', new V3());
    const P = CFG;
    FX.streaks = new Emitter(fxHost, 'streak', {
      Rate: 0, Lifetime: NR(0.35, 0.8), Speed: NR(25, 60), SpreadAngle: [180, 180], Drag: 3.2, Acceleration: new V3(0, -55, 0), Orientation: 'VelocityParallel',
      Size: ns([[0, 0.35, 0.1], [1, 0]]), Squash: ns([[0, 1.8], [1, 1]]), Color: cs([[0, WHITE], [0.3, P.PurpleCore], [1, P.Purple]]),
      Transparency: ns([[0, 0], [0.8, 0.2], [1, 1]]), LightEmission: 1, LightInfluence: 0, Brightness: 5, ZOffset: 1,
    });
    FX.embers = new Emitter(fxHost, 'glow', {
      Rate: 0, Lifetime: NR(0.8, 1.8), Speed: NR(4, 14), SpreadAngle: [180, 180], Drag: 1.6, Acceleration: new V3(0, 5, 0), Size: ns([[0, 0.22, 0.08], [1, 0]]),
      Color: cs([[0, P.PurpleCore], [0.5, P.Purple], [1, rgb(255, 80, 160)]]), Transparency: ns([[0, 0], [0.7, 0.3, 0.2], [1, 1]]), LightEmission: 1, LightInfluence: 0, Brightness: 3,
    });
    FX.smoke = new Emitter(fxHost, 'erode', {
      Rate: 0, Lifetime: NR(1.4, 2.4), Speed: NR(3, 10), SpreadAngle: [180, 180], Drag: 2, Acceleration: new V3(0, 3, 0), Size: ns([[0, 2.5, 0.6], [1, 8, 1.5]]),
      Transparency: ns([[0, 0.15], [1, 0.3]]), Color: cs([[0, rgb(70, 35, 110)], [1, rgb(18, 13, 26)]]),
      LightEmission: 0.15, LightInfluence: 0.6, Rotation: NR(0, 360), RotSpeed: NR(-40, 40), Flipbook: true,
    });
    FX.flare = new Emitter(fxHost, 'star', {
      Rate: 0, Lifetime: NR(0.2, 0.3), Speed: NR(0), Size: ns([[0, 7], [1, 16]]), Transparency: ns([[0, 0], [1, 1]]), Color: cs([[0, P.PurpleCore], [1, P.Purple]]),
      LightEmission: 1, LightInfluence: 0, Brightness: 6, ZOffset: 2, Rotation: NR(0, 360),
    });
    FX.implode = new Emitter(fxHost, 'ring', {
      Rate: 0, Lifetime: NR(0.5, 0.6), Speed: NR(0), Size: ns([[0, 16], [1, 1.5]]), Transparency: ns([[0, 1], [0.3, 0.1], [1, 1]]), Color: cs([[0, P.Purple], [1, P.PurpleCore]]),
      LightEmission: 1, LightInfluence: 0, Brightness: 3, Rotation: NR(0, 360), RotSpeed: NR(-90, 90),
    });
    FX.shockBig = new Emitter(fxHost, 'ring', {
      Rate: 0, Lifetime: NR(0.7), Speed: NR(0.01), EmissionDirection: 'Top', Orientation: 'VelocityPerpendicular', Size: ns([[0, 2], [1, 50]]),
      Transparency: ns([[0, 0], [0.6, 0.55], [1, 1]]), Color: cs([[0, P.PurpleCore], [1, P.Purple]]), LightEmission: 1, LightInfluence: 0, Brightness: 3, Rotation: NR(0, 360),
    });
    FX.shockAir = new Emitter(fxHost, 'ring', {
      Rate: 0, Lifetime: NR(0.45), Speed: NR(0), Size: ns([[0, 1], [1, 26]]), Transparency: ns([[0, 0], [1, 1]]), Color: cs([[0, WHITE], [1, P.Purple]]),
      LightEmission: 1, LightInfluence: 0, Brightness: 4, Rotation: NR(0, 360),
    });
    FX.dust = new Emitter(fxHost, 'erode', {
      Rate: 0, Lifetime: NR(0.9, 1.7), Speed: NR(6, 16), EmissionDirection: 'Top', SpreadAngle: [80, 80], Drag: 3, Acceleration: new V3(0, -2, 0),
      Size: ns([[0, 1.4, 0.4], [1, 5, 1]]), Transparency: ns([[0, 0.3], [1, 0.5]]), Color: cs([[0, rgb(80, 72, 96)], [1, rgb(35, 32, 42)]]),
      LightEmission: 0, LightInfluence: 1, Rotation: NR(0, 360), RotSpeed: NR(-30, 30), Flipbook: true,
    });
    FX.chips = new Emitter(fxHost, 'glow', {
      Rate: 0, Lifetime: NR(0.6, 1.2), Speed: NR(14, 30), SpreadAngle: [70, 70], EmissionDirection: 'Top', Acceleration: new V3(0, -70, 0), Drag: 0.5,
      Size: ns([[0, 0.18, 0.08], [1, 0.1]]), Color: cs([[0, rgb(90, 85, 100)], [1, rgb(50, 46, 58)]]), Transparency: ns([[0, 0], [0.85, 0], [1, 1]]), LightEmission: 0, LightInfluence: 1,
    });
  }
  const fxAt = (pos, name, n) => { fxHost.pos.copy(pos); FX[name].Emit(n); };

  // Glas-Distortion-Kugeln (Pool)
  const glassPool = [];
  function distortionSphere(pos, from, to, dur) {
    let m = glassPool.pop();
    if (!m) {
      m = new THREE.Mesh(new THREE.SphereGeometry(0.5, 48, 32), glassMat(rgb(210, 190, 255)));
      m.renderOrder = 5;
      scene.add(m);
    }
    m.visible = true;
    animate(dur, a => {
      m.scale.setScalar(lerp(from, to, easeOutCubic(a)));
      m.position.copy(pos);
      m.material.opacity = 1 - lerp(0.3, 1, a ** 0.8);
      m.material.thickness = m.scale.x * 0.35;
    }, () => { m.visible = false; glassPool.push(m); });
  }

  // Fels-Debris (Pool 70) mit einfacher Physik
  const debrisPool = [], activeDebris = [];
  function makeDebris() {
    const mat = new THREE.MeshStandardMaterial({ map: TEX.stone, roughness: 0.9, transparent: true });
    const m = new THREE.Mesh(ROCK_MESHES[Math.floor(Math.random() * ROCK_MESHES.length)], mat);
    m.castShadow = true; m.visible = false;
    m.userData.stoneMat = mat;
    m.userData.neonMat = new THREE.MeshBasicMaterial({ transparent: true });
    scene.add(m);
    return m;
  }
  const releaseDebris = d => { d.visible = false; d.material = d.userData.stoneMat; d.material.opacity = 1; d.material.color.setRGB(1, 1, 1); d.userData.phys = null; debrisPool.push(d); };

  // Trench (Scorch + Glow SurfaceGuis) & Boden-Glow
  function surfacePlane(tex, color, brightness, lit, z) {
    const mat = lit
      ? new THREE.MeshStandardMaterial({ map: tex, transparent: true, depthWrite: false, roughness: 1, polygonOffset: true, polygonOffsetFactor: -1 - z, polygonOffsetUnits: -1 - z })
      : new THREE.MeshBasicMaterial({ map: tex, color: lin(color).multiplyScalar(brightness), transparent: true, depthWrite: false, polygonOffset: true, polygonOffsetFactor: -1 - z, polygonOffsetUnits: -1 - z });
    // Oberseite: Bild-x = Part-X, Bild-y = Laenge (Part-Z)
    const g = new THREE.PlaneGeometry(1, 1);
    g.rotateX(-Math.PI / 2);
    const uv = g.attributes.uv;
    for (let i = 0; i < uv.count; i++) uv.setY(i, 1 - uv.getY(i));
    const m = new THREE.Mesh(g, mat);
    m.renderOrder = 2 + z;
    m.receiveShadow = !!lit;
    return m;
  }
  const trenchPool = [], activeTrenches = [];
  function getTrench() {
    let tr = trenchPool.pop();
    if (!tr) {
      const part = new THREE.Group();
      const scorch = surfacePlane(TEX.scorch, WHITE, 1, true, 0);
      const glow = surfacePlane(TEX.trenchGlow, CFG.Purple, 3, false, 1);
      part.add(scorch, glow);
      scene.add(part);
      tr = { part, scorch, glow, glowT: 0 };
    }
    tr.part.visible = true; tr.glowT = 0; tr.scorch.material.opacity = 1; tr.glow.material.opacity = 1;
    return tr;
  }
  let groundGlow;

  /* =========================================================
     ORB
     ========================================================= */
  class Orb {
    constructor(def) {
      this.def = def; this.radius = def.radius; this.appliedRadius = -1; this.alpha = 0; this.dissolve = 0;
      this.cf = { p: new V3(0, -60, 0), q: new THREE.Quaternion() };
      this.t = Math.random() * 10;
      this.group = new THREE.Group(); scene.add(this.group);
      this.layers = [];
      const layer = L => {
        let mesh;
        if (L.mesh) {
          const geo = buildSphere(28, 18, dir => dir.clone());
          L.meshData = { geo, amp: L.mesh.amp, freq: L.mesh.freq, speed: L.mesh.speed, seed: def.seed + this.layers.length * 3.1, frame: 0 };
          mesh = new THREE.Mesh(geo, forceFieldMat(L.color));
        } else {
          const mat = L.mat === 'Glass' ? glassMat(L.color) : neonMat(L.color, L.transp);
          mesh = new THREE.Mesh(new THREE.SphereGeometry(0.5, 40, 28), mat);
        }
        mesh.renderOrder = 3 + this.layers.length * 0.01;
        this.group.add(mesh);
        L.part = mesh; L.spin = L.spin || new V3();
        this.layers.push(L);
        return mesh;
      };
      this.core = layer({ name: 'Core', factor: 0.8, mat: 'Neon', color: def.core, transp: 0, isCore: true });
      layer({ name: 'Veil', factor: 1.02, mat: 'Glass', color: def.dark, transp: 0.6, isCore: true });
      layer({ name: 'Halo', factor: 1.35, mat: 'Neon', color: def.main, transp: 0.64, isCore: true });
      layer({ name: 'PlasmaA', factor: 1.75, mat: 'ForceField', color: def.main, transp: 0, spin: new V3(1.3, 2.1, 0.4), mesh: { amp: 0.12, freq: 2.3, speed: 1.7 } });
      layer({ name: 'PlasmaB', factor: 2.1, mat: 'ForceField', color: def.accentA, transp: 0.05, spin: new V3(-1.7, 0.6, 1.1), mesh: { amp: 0.16, freq: 1.7, speed: -1.3 } });
      if (def.accentB) layer({ name: 'PlasmaC', factor: 1.95, mat: 'ForceField', color: def.accentB, transp: 0.05, spin: new V3(0.8, -1.9, -0.7), mesh: { amp: 0.14, freq: 2.0, speed: 1.1 } });
      layer({ name: 'Heat', factor: 2.55, mat: 'Glass', color: def.core, transp: 0.9 });
      // Fresnel-Rim (Highlight)
      this.rim = new THREE.Mesh(new THREE.SphereGeometry(0.5, 40, 28), highlightSphereMat());
      this.rim.renderOrder = 4; this.rim.visible = false;
      lin(def.core, this.rim.material.uniforms.fill.value); lin(def.main, this.rim.material.uniforms.outline.value);
      scene.add(this.rim);

      this.shellHost = host('ball', new V3().copy(PARK), new V3(1, 1, 1));
      this.attHost = host('point', this.cf.p, new V3(), this.cf.q);
      this.light = PointLight(def.main, 0, 12, !!def.shadows);

      const inward = def.inward;
      const io = inward ? 'Inward' : 'Outward';
      this.flow = new Emitter(this.shellHost, 'streak', {
        Shape: 'Sphere', ShapeStyle: 'Surface', ShapeInOut: io, Orientation: 'VelocityParallel', Rate: def.flowRate, Enabled: false,
        Lifetime: NR(0.32, 0.48), Drag: inward ? 0 : 5, Color: cs([[0, def.core], [0.5, def.main], [1, def.main]]), Transparency: ns([[0, 0.15], [0.7, 0.25], [1, 1]]),
        LightEmission: 1, LightInfluence: 0, Brightness: 3, ZOffset: 0.2,
      });
      this.motes = new Emitter(this.shellHost, 'glow', {
        Shape: 'Sphere', ShapeStyle: 'Volume', ShapeInOut: io, Rate: 50, Enabled: false, Lifetime: NR(0.4, 0.7),
        Color: cs([[0, def.core], [1, def.main]]), Transparency: ns([[0, 1], [0.2, 0], [0.8, 0.2], [1, 1]]), LightEmission: 1, LightInfluence: 0, Brightness: 2.5,
      });
      this.wisp = new Emitter(this.attHost, 'erode', {
        Rate: 40, Enabled: false, Lifetime: NR(0.5, 0.9), SpreadAngle: [180, 180], Rotation: NR(0, 360), RotSpeed: NR(-140, 140),
        Color: cs([[0, def.core], [0.35, def.main], [1, lerpC(def.main, [0, 0, 0], 0.6)]]), Transparency: ns([[0, 0.15], [1, 0.35]]),
        LightEmission: 1, LightInfluence: 0, Brightness: 2, Flipbook: true,
      });
      this.darkWisp = new Emitter(this.attHost, 'erode', {
        Rate: 14, Enabled: false, Lifetime: NR(0.7, 1.1), SpreadAngle: [180, 180], Rotation: NR(0, 360), RotSpeed: NR(-60, 60),
        Color: cs([[0, def.dark], [1, [0, 0, 0]]]), Transparency: ns([[0, 0.45], [1, 0.7]]), LightEmission: 0, LightInfluence: 0.3, ZOffset: -0.5, Flipbook: true,
      });
      this.flare = new Emitter(this.attHost, 'star', {
        Rate: 16, Enabled: false, Lifetime: NR(0.15, 0.25), Speed: NR(0), LockedToPart: true, Rotation: NR(0, 360), Transparency: ns([[0, 0.3], [1, 1]]),
        Color: cs([[0, def.core], [1, def.main]]), LightEmission: 1, LightInfluence: 0, Brightness: 3, ZOffset: 1,
      });
      this.haze = new Emitter(this.attHost, 'glow', {
        Rate: 8, Enabled: false, Lifetime: NR(0.4, 0.6), Speed: NR(0), LockedToPart: true, Transparency: ns([[0, 1], [0.3, 0.72], [1, 1]]),
        Color: cs([[0, def.main], [1, def.main]]), LightEmission: 1, LightInfluence: 0, Brightness: 1.5, ZOffset: -1,
      });
      this.pulse = new Emitter(this.attHost, 'ring', {
        Rate: 3, Enabled: false, Lifetime: NR(0.5), Speed: NR(0), LockedToPart: true, Rotation: NR(0, 360), Transparency: ns([[0, 0.25], [1, 1]]),
        Color: cs([[0, def.core], [1, def.main]]), LightEmission: 1, LightInfluence: 0, Brightness: 3,
      });
      this.sparks = new Emitter(this.attHost, 'streak', {
        Rate: 0, Lifetime: NR(0.3, 0.65), SpreadAngle: [180, 180], Drag: 2.5, Acceleration: new V3(0, -35, 0), Orientation: 'VelocityParallel',
        Color: cs([[0, def.core], [1, def.main]]), Transparency: ns([[0, 0], [1, 1]]), LightEmission: 1, LightInfluence: 0, Brightness: 4,
      });
      // Orbiter mit Flow-Ribbons
      this.orbiters = [];
      const rng = Random(def.seed);
      for (let i = 1; i <= def.orbiters; i++) {
        const col = def.orbColors[(i - 1) % def.orbColors.length];
        const m = new THREE.Mesh(new THREE.SphereGeometry(0.05, 8, 6), neonMat(col));
        m.visible = false; scene.add(m);
        let axis = new V3(rng.NextNumber(-1, 1), rng.NextNumber(-1, 1), rng.NextNumber(-1, 1));
        if (axis.length() < 0.1) axis = new V3(0, 1, 0);
        const [u, v] = basis(axis.normalize());
        const ob = {
          part: m, u, v, on: false, theta: rng.NextNumber(0, Math.PI * 2), speed: rng.NextNumber(6, 10) * (rng.NextNumber() < 0.5 ? -1 : 1),
          dist: rng.NextNumber(1.25, 1.6), w: 0.2, a0: new V3(), a1: new V3(),
        };
        ob.trail = new Trail({
          Lifetime: 0.26, MinLength: 0.02, Color: cs([[0, WHITE], [0.25, col], [1, col]]), Transparency: ns([[0, 0], [1, 1]]),
          WidthScale: ns([[0, 1], [1, 0]]), Brightness: 3, tex: 'flow',
          att: () => [m.position.clone().add(ob.a0), m.position.clone().add(ob.a1)],
        });
        trails.push(ob.trail);
        this.orbiters.push(ob);
      }
    }
    applyEmitterScale(r) {
      const inward = this.def.inward;
      this.flow.Size = ns([[0, 0.1 * r], [0.35, 0.32 * r], [1, 0]]);
      this.flow.Speed = inward ? NR(6 * r, 8 * r) : NR(7 * r, 12 * r);
      this.motes.Size = ns([[0, 0.05 * r, 0.02 * r], [1, 0.02 * r]]);
      this.motes.Speed = inward ? NR(3 * r, 5 * r) : NR(3 * r, 6 * r);
      this.wisp.Size = ns([[0, 0.8 * r, 0.15 * r], [1, 2.2 * r, 0.5 * r]]);
      this.wisp.Speed = NR(0.4 * r, 1.4 * r);
      this.darkWisp.Size = ns([[0, 1.2 * r, 0.2 * r], [1, 2.8 * r, 0.4 * r]]);
      this.darkWisp.Speed = NR(0.3 * r, 1 * r);
      this.flare.Size = ns([[0, 2.6 * r], [1, 3.6 * r]]);
      this.haze.Size = ns([[0, 4.5 * r], [1, 5.5 * r]]);
      this.pulse.Size = ns([[0, 1 * r], [1, 4.2 * r]]);
      this.sparks.Size = ns([[0, 0.15 + 0.1 * r, 0.05], [1, 0]]);
      this.sparks.Speed = NR(10 + 6 * r, 22 + 12 * r);
      this.light.distance = clamp(10 * r, 8, 60);
      this.appliedRadius = r;
    }
    burst(n) { this.sparks.Emit(n); }
    setPos(p, lookDir) {
      this.cf.p.copy(p);
      if (lookDir) this.cf.q.setFromRotationMatrix(new THREE.Matrix4().lookAt(p, p.clone().add(lookDir), new V3(0, 1, 0)));
      else this.cf.q.identity();
    }
    update(dt) {
      if (this.alpha <= 0.001 && !this.wasVisible) return;
      this.t += dt;
      const t = this.t, a = this.alpha, d = this.dissolve, seed = this.def.seed;
      const r = this.radius * (1 + 0.05 * Math.sin(t * 23) + 0.05 * noise(t * 6, seed, 0.5));
      const pop = a ** 0.4;
      for (const L of this.layers) {
        const mul = L.isCore ? (1 - 0.9 * d) : (1 + 0.55 * d);
        const size = Math.max(0.05, L.factor * r * pop * mul);
        const md = L.meshData;
        if (md) {
          L.part.scale.setScalar(size / 2);
          md.frame++;
          if (md.frame % 2 === 0 && a > 0.01) {
            const tt = t * md.speed, k = clamp(1 + 2.5 * d, 1, 3);
            const P = md.geo.attributes.position, dirs = md.geo.userData.dirs;
            for (let i = 0; i < dirs.length; i++) {
              const dir = dirs[i];
              const n = noise(dir.x * md.freq + tt, dir.y * md.freq - tt * 0.7, dir.z * md.freq + md.seed);
              const s = 1 + md.amp * clamp(n * 1.6 * k, -1, 1);
              P.setXYZ(i, dir.x * s, dir.y * s, dir.z * s);
            }
            P.needsUpdate = true;
            md.geo.computeVertexNormals();
            fixSeam(md.geo, 28, 19);
          }
          L.part.material.uniforms.opacity.value = (1 - L.transp) * a;
          L.part.material.uniforms.time.value = T.clock;
        } else {
          L.part.scale.setScalar(size);
          const op = (1 - L.transp) * a;
          const m = L.part.material;
          if (L.mat === 'Glass') { m.opacity = op; m.thickness = size * 0.4; }
          else { const tr = op < 0.999; if (m.transparent !== tr) { m.transparent = tr; m.needsUpdate = true; } m.opacity = op; }
        }
        L.part.position.copy(this.cf.p);
        L.part.quaternion.copy(this.cf.q).multiply(new THREE.Quaternion().setFromEuler(new THREE.Euler(t * L.spin.x, t * L.spin.y, t * L.spin.z, 'XYZ')));
        L.part.visible = a > 0.001;
      }
      this.shellHost.size.setScalar(Math.max(0.1, r * (this.def.inward ? 4.5 : 0.6)));
      this.shellHost.pos.copy(this.cf.p);
      if (this.appliedRadius < 0 || Math.abs(this.radius - this.appliedRadius) / this.appliedRadius > 0.06) this.applyEmitterScale(this.radius);

      const on = a > 0.35;
      this.flow.Enabled = on && d < 0.2;
      this.motes.Enabled = on && d < 0.2;
      this.wisp.Enabled = on;
      this.darkWisp.Enabled = on;
      this.flare.Enabled = on && d < 0.5;
      this.haze.Enabled = on;
      this.pulse.Enabled = on && d < 0.3;
      this.light.position.copy(this.cf.p);
      setBright(this.light, a * this.def.lightBrightness * (0.85 + 0.15 * Math.sin(t * 31)));

      this.rim.visible = a > 0.05;
      this.rim.position.copy(this.cf.p);
      this.rim.scale.setScalar(Math.max(0.05, 2.55 * r * pop * (1 + 0.55 * d)) * 1.0);
      this.rim.material.uniforms.outA.value = 0.75 * a * (1 - d);
      this.rim.material.uniforms.fillA.value = 0.18 * a * (1 - d);

      const noiseAcc = new V3(noise(t * 1.3, 1, seed), noise(t * 1.3, 2, seed) + 0.4, noise(t * 1.3, 3, seed)).multiplyScalar(6 * this.radius);
      this.wisp.Acceleration = noiseAcc;
      this.darkWisp.Acceleration = noiseAcc.clone().multiplyScalar(0.6);

      for (const ob of this.orbiters) {
        ob.theta += dt * ob.speed;
        const R = r * ob.dist * (1 + 0.6 * d);
        ob.part.position.copy(this.cf.p).addScaledVector(ob.u, Math.cos(ob.theta) * R).addScaledVector(ob.v, Math.sin(ob.theta) * R);
        ob.part.visible = on;
        const w = ob.w * this.radius;
        ob.a0.set(0, w * 0.5, 0); ob.a1.set(0, -w * 0.5, 0);
        if (on !== ob.on) { ob.on = on; ob.trail.Enabled = on; if (on) ob.trail.Clear(); }
      }
      this.wasVisible = a > 0.001;
      if (!this.wasVisible) {
        for (const L of this.layers) L.part.visible = false;
        this.shellHost.pos.copy(PARK);
        this.rim.visible = false;
      }
    }
  }

  /* =========================================================
     CHARACTER (R15 Blocky) + Highlight
     ========================================================= */
  const rig = {};
  function buildCharacter() {
    const yellow = rgb(245, 205, 48), blue = rgb(13, 105, 172), green = rgb(164, 189, 71);
    const plastic = c => new THREE.MeshStandardMaterial({ color: lin(c), roughness: 0.55, metalness: 0 });
    const outlines = [];
    const olMat = outlineMat();
    const part = (parent, size, pos, color, geo) => {
      const g = geo || new THREE.BoxGeometry(size.x, size.y, size.z);
      const m = new THREE.Mesh(g, plastic(color));
      m.position.copy(pos); m.castShadow = true; m.receiveShadow = true;
      parent.add(m);
      // Outline-Geometrie mit glatten Normalen
      const og = g.clone();
      const P = og.attributes.position, N = og.attributes.normal;
      for (let i = 0; i < P.count; i++) { const v = new V3(P.getX(i) / size.x, P.getY(i) / size.y, P.getZ(i) / size.z).normalize(); N.setXYZ(i, v.x, v.y, v.z); }
      const o = new THREE.Mesh(og, olMat);
      o.renderOrder = 6;
      m.add(o);
      outlines.push(o);
      return m;
    };
    const root = new THREE.Group();
    scene.add(root);
    rig.root = { obj: root, p: new V3(0, FLOOR_Y + 3, 45), vel: new V3(), yaw: 0 };
    part(root, new V3(2, 0.4, 1), new V3(0, -0.8, 0), blue);
    const waist = new THREE.Group(); waist.position.set(0, -0.6, 0); root.add(waist);
    part(waist, new V3(2, 1.6, 1), new V3(0, 0.8, 0), blue);
    // Kopf: klassischer abgerundeter Zylinder
    const prof = [];
    const hr = 0.6, hh = 0.6, rr = 0.18;
    prof.push(new THREE.Vector2(0, -hh));
    for (let i = 0; i <= 6; i++) { const a = -Math.PI / 2 + i / 6 * Math.PI / 2; prof.push(new THREE.Vector2(hr - rr + Math.cos(a) * rr, -hh + rr + Math.sin(a) * rr)); }
    for (let i = 0; i <= 6; i++) { const a = i / 6 * Math.PI / 2; prof.push(new THREE.Vector2(hr - rr + Math.cos(a) * rr, hh - rr + Math.sin(a) * rr)); }
    prof.push(new THREE.Vector2(0, hh));
    const headGeo = new THREE.LatheGeometry(prof, 32);
    const head = part(waist, new V3(1.2, 1.2, 1.2), new V3(0, 2.2, 0), yellow, headGeo);
    // Gesicht
    const fc = document.createElement('canvas'); fc.width = 256; fc.height = 128;
    const fx = fc.getContext('2d');
    fx.fillStyle = '#111';
    fx.beginPath(); fx.ellipse(98, 46, 9, 15, 0, 0, Math.PI * 2); fx.fill();
    fx.beginPath(); fx.ellipse(158, 46, 9, 15, 0, 0, Math.PI * 2); fx.fill();
    fx.strokeStyle = '#111'; fx.lineWidth = 7; fx.lineCap = 'round';
    fx.beginPath(); fx.arc(128, 58, 34, Math.PI * 0.2, Math.PI * 0.8); fx.stroke();
    const ft = new THREE.CanvasTexture(fc); ft.colorSpace = THREE.SRGBColorSpace;
    const faceGeo = new THREE.CylinderGeometry(0.605, 0.605, 0.9, 24, 1, true, Math.PI - 1.1, 2.2);
    const face = new THREE.Mesh(faceGeo, new THREE.MeshStandardMaterial({ map: ft, transparent: true, roughness: 0.6, polygonOffset: true, polygonOffsetFactor: -2 }));
    head.add(face);
    // Arme (Schulter-Pivot an Torso-Kante), R15: UpperArm/LowerArm/Hand
    const arm = side => {
      const piv = new THREE.Group(); piv.position.set(side, 1.36, 0); waist.add(piv);
      part(piv, new V3(1, 1.2, 1), new V3(0.5 * side, -0.39, 0), yellow);
      part(piv, new V3(1, 0.5, 1), new V3(0.5 * side, -1.24, 0), yellow);
      part(piv, new V3(1, 0.3, 1), new V3(0.5 * side, -1.64, 0), yellow);
      const grip = new THREE.Object3D(); grip.position.set(0.5 * side, -1.79, 0); piv.add(grip);
      return { piv, grip };
    };
    rig.rArm = arm(1); rig.lArm = arm(-1);
    for (const side of [1, -1]) {
      part(root, new V3(1, 1.2, 1), new V3(0.5 * side, -1.6, 0), green);
      part(root, new V3(1, 0.6, 1), new V3(0.5 * side, -2.5, 0), green);
      part(root, new V3(1, 0.2, 1), new V3(0.5 * side, -2.9, 0), green);
    }
    rig.waist = waist; rig.head = head;
    rig.joints = { r: new THREE.Quaternion(), l: new THREE.Quaternion(), w: new THREE.Quaternion() };
    rig.idleT = 0;
    // Highlight (Character)
    rig.highlight = { OutlineColor: rgb(150, 130, 255), OutlineTransparency: 0.75, mat: olMat };
  }
  const POSES = {
    charge: { r: [75, 0, 38], l: [75, 0, -38], w: [0, 0, 0] },
    merge: { r: [92, 0, -14], l: [92, 0, 14], w: [-4, 0, 0] },
    launch: { r: [92, 0, -6], l: [-15, 0, -12], w: [0, 22, 0] },
    rest: { r: [0, 0, 0], l: [0, 0, 0], w: [0, 0, 0] },
  };
  const qE = a => new THREE.Quaternion().setFromEuler(new THREE.Euler(rad(a[0]), rad(a[1]), rad(a[2]), 'XYZ'));
  function setPose(name, dur) {
    const pose = POSES[name];
    const from = { r: rig.joints.r.clone(), l: rig.joints.l.clone(), w: rig.joints.w.clone() };
    const to = { r: qE(pose.r), l: qE(pose.l), w: qE(pose.w) };
    animate(dur, a => {
      const e = easeOutCubic(a);
      for (const k of ['r', 'l', 'w']) rig.joints[k].slerpQuaternions(from[k], to[k], e);
    });
  }
  function updateRig(rawDt) {
    const R = rig.root;
    // Humanoid bremst bei WalkSpeed 0 schnell ab
    R.p.addScaledVector(R.vel, rawDt);
    R.vel.multiplyScalar(Math.exp(-rawDt * 11));
    R.obj.position.copy(R.p);
    R.obj.rotation.set(0, R.yaw, 0);
    // Idle-Animation (pausiert im Hitstop wie AnimationTracks)
    if (T.timeScale >= 1) rig.idleT += rawDt;
    const br = Math.sin(rig.idleT * 1.6);
    const idle = new THREE.Quaternion().setFromEuler(new THREE.Euler(0, 0, rad(2.5 * br)));
    const idleL = new THREE.Quaternion().setFromEuler(new THREE.Euler(0, 0, rad(-2.5 * br)));
    rig.rArm.piv.quaternion.copy(rig.joints.r).multiply(idle);
    rig.lArm.piv.quaternion.copy(rig.joints.l).multiply(idleL);
    rig.waist.quaternion.copy(rig.joints.w);
    rig.waist.position.y = -0.6 + 0.02 * br;
    R.obj.updateMatrixWorld(true);
    const h = rig.highlight;
    h.mat.uniforms.res.value.set(W, H);
    lin(h.OutlineColor, h.mat.uniforms.color.value);
    h.mat.uniforms.alpha.value = 1 - h.OutlineTransparency;
  }
  const rootLook = () => new V3(-Math.sin(rig.root.yaw), 0, -Math.cos(rig.root.yaw));
  const rootRight = () => new V3(Math.cos(rig.root.yaw), 0, -Math.sin(rig.root.yaw));

  /* =========================================================
     KAMERA (Standard-3rd-Person + VFX_Camera-Binding)
     ========================================================= */
  const cam = { yaw: 0, pitch: rad(-17), dist: 12.5, zoom: 1 };
  S.cam = cam;
  let trauma = 0, fovBase = 0, fovKick = 0, fovTarget = 0, speedIntensity = 0, camT = 0;
  const addShake = a => { trauma = Math.min(1, trauma + a); };
  function updateCamera(dt) {
    const focus = rig.root.p.clone().add(new V3(0, 1.5, 0));
    const look = new V3(-Math.sin(cam.yaw) * Math.cos(cam.pitch), Math.sin(cam.pitch), -Math.cos(cam.yaw) * Math.cos(cam.pitch));
    camera.position.copy(focus).addScaledVector(look, -cam.dist * cam.zoom);
    camera.up.set(0, 1, 0);
    camera.lookAt(focus);
    // VFX_Camera
    camT += dt;
    fovKick *= Math.exp(-dt * 5.5);
    fovBase += (fovTarget - fovBase) * (1 - Math.exp(-dt * 5));
    camera.fov = CFG.BaseFOV + fovBase + fovKick;
    camera.updateProjectionMatrix();
    trauma = Math.max(0, trauma - dt * 1.5);
    const s = trauma * trauma;
    if (s > 0.0005) {
      const f = 26;
      const ox = noise(camT * f, 0.3, 1.7) * s, oy = noise(camT * f, 5.1, 2.3) * s;
      const rx = noise(camT * f, 13.3, 6.6) * rad(2.2) * s, rz = noise(camT * f, 9.7, 4.1) * rad(4.5) * s;
      camera.translateX(ox); camera.translateY(oy);
      camera.rotateX(rx); camera.rotateZ(rz);
    }
    camera.updateMatrixWorld();
    post.dof.FocusDistance = camera.position.distanceTo(rig.root.p);
  }

  /* =========================================================
     SCREEN OVERLAY (Vignette, Grain, Chroma, Flash, Speedlines)
     ========================================================= */
  const gui = {
    vignetteGT: 0.15,
    flash: { T: 1 },
    caRed: { T: 1, x: 0 }, caCyan: { T: 1, x: 0 },
    lines: Array.from({ length: 40 }, () => ({ vis: false })),
  };
  let tinted = {};
  function tintCanvas(src, c) {
    const cv = document.createElement('canvas'); cv.width = src.width; cv.height = src.height;
    const x = cv.getContext('2d');
    x.drawImage(src, 0, 0);
    x.globalCompositeOperation = 'source-in';
    x.fillStyle = `rgb(${c.map(v => Math.round(v * 255)).join(',')})`;
    x.fillRect(0, 0, cv.width, cv.height);
    return cv;
  }
  const vignetteTo = (v, t) => tween(gui, t, { vignetteGT: v });
  function chroma(strength) {
    gui.caRed.T = 1 - 0.6 * strength; gui.caCyan.T = 1 - 0.6 * strength;
    gui.caRed.x = -12 * strength; gui.caCyan.x = 12 * strength;
    tween(gui.caRed, 0.35, { T: 1, x: 0 });
    tween(gui.caCyan, 0.35, { T: 1, x: 0 });
  }
  let grainPat = null;
  function drawOverlay() {
    const W = ovCanvas.width, H = ovCanvas.height, dpr = W / Math.max(1, ovCanvas.clientWidth);
    octx.setTransform(1, 0, 0, 1, 0, 0);
    octx.clearRect(0, 0, W, H);
    if (IMG) {
      // Vignette (CanvasGroup)
      octx.globalAlpha = 1 - gui.vignetteGT;
      octx.drawImage(IMG.vignette, 0, 0, W, H);
      // Grain (2 Kachel-Layer, jedes Frame zufaellig versetzt)
      if (!grainPat) grainPat = octx.createPattern(IMG.grain, 'repeat');
      for (const [tile, tr, j] of [[128, 0.955, 60], [96, 0.965, 48]]) {
        octx.save();
        octx.globalAlpha = 1 - tr;
        const sc = tile / 128 * dpr;
        octx.translate(-0.1 * W + (Math.random() * 2 - 1) * j * dpr, -0.1 * H + (Math.random() * 2 - 1) * j * dpr);
        octx.scale(sc, sc);
        octx.fillStyle = grainPat;
        octx.fillRect(0, 0, W * 1.2 / sc, H * 1.2 / sc);
        octx.restore();
      }
      // Chromatische Aberration
      for (const [l, img] of [[gui.caRed, tinted.red], [gui.caCyan, tinted.cyan]]) {
        if (l.T >= 0.999) continue;
        octx.globalAlpha = 1 - l.T;
        octx.drawImage(img, -0.03 * W + l.x * dpr, -0.03 * H, 1.06 * W, 1.06 * H);
      }
      // Speedlines
      octx.globalAlpha = 1;
      for (const fr of gui.lines) {
        if (!fr.vis) continue;
        octx.save();
        octx.translate(fr.x * dpr, fr.y * dpr);
        octx.rotate(rad(fr.rot));
        const w = fr.w * dpr, h = fr.h * dpr;
        const gr = octx.createLinearGradient(0, -h / 2, 0, h / 2);
        const a = 1 - fr.T;
        gr.addColorStop(0, 'rgba(235,220,255,0)'); gr.addColorStop(0.4, `rgba(235,220,255,${a})`); gr.addColorStop(1, 'rgba(235,220,255,0)');
        octx.fillStyle = gr;
        octx.fillRect(-w / 2, -h / 2, w, h);
        octx.restore();
      }
      // Flash-Frame
      if (gui.flash.T < 0.999) { octx.globalAlpha = 1 - gui.flash.T; octx.fillStyle = 'rgb(245,235,255)'; octx.fillRect(0, 0, W, H); }
    }
    // Loading-Screen
    if (S.loadAlpha > 0.001) {
      octx.globalAlpha = S.loadAlpha;
      octx.fillStyle = 'rgb(6,4,12)'; octx.fillRect(0, 0, W, H);
      octx.fillStyle = 'rgb(200,180,255)';
      octx.font = `500 ${Math.round(13 * dpr)}px system-ui, -apple-system, sans-serif`;
      octx.textAlign = 'center'; octx.textBaseline = 'middle';
      octx.fillText(S.loadText, W / 2, H / 2);
    }
    octx.globalAlpha = 1;
  }
  function updateSpeedLines() {
    const vw = ovCanvas.clientWidth, vh = ovCanvas.clientHeight;
    for (const fr of gui.lines) {
      if (speedIntensity > 0.02 && Math.random() < 0.55) {
        const ang = Math.random() * Math.PI * 2;
        const rr = (0.3 + Math.random() * 0.35) * Math.max(vw, vh);
        fr.vis = true;
        fr.w = 1 + Math.floor(Math.random() * 3);
        fr.h = (0.08 + Math.random() * 0.24) * vh * speedIntensity;
        fr.x = vw / 2 + Math.cos(ang) * rr; fr.y = vh / 2 + Math.sin(ang) * rr;
        fr.rot = ang * 180 / Math.PI + 90;
        fr.T = 1 - (0.25 + Math.random() * 0.4) * speedIntensity;
      } else fr.vis = false;
    }
  }

  /* =========================================================
     HIT FEEDBACK
     ========================================================= */
  let hitstopToken = 0;
  function hitstop(dur) {
    hitstopToken++;
    const my = hitstopToken;
    T.timeScale = 0.03;
    for (const e of allEmitters) e.TimeScale = 0.05;
    delay(dur, () => {
      if (my === hitstopToken) { T.timeScale = 1; for (const e of allEmitters) e.TimeScale = 1; }
    });
  }
  function impactFrame(dur, strength = 1) {
    gui.flash.T = 1 - 0.85 * strength;
    tween(gui.flash, 0.22, { T: 1 });
    post.flash.Brightness = 0.45 * strength; post.flash.Contrast = 0.6 * strength; post.flash.Saturation = -0.55 * strength;
    tween(post.flash, 0.4, { Brightness: 0, Contrast: 0, Saturation: 0 });
    post.bloom.Intensity = currentMood.bloom + 2 * strength;
    post.bloom.Size = 56;
    tween(post.bloom, 0.5, { Intensity: currentMood.bloom, Size: 40 });
    chroma(strength);
    if (dur && dur > 0) hitstop(dur);
  }

  /* =========================================================
     OBJEKTE: Orbs, Beams, Trails, Rim-Licht
     ========================================================= */
  const trails = [], beams = [];
  let blue, red, purple, orbs, linkBeam, linkBeam2, arcs, purpleTrail, purpleTrail2, rimLight, rimTarget;
  function buildFX() {
    blue = new Orb({ name: 'OrbBlue', radius: 0.55, main: CFG.Blue, core: CFG.BlueCore, dark: CFG.BlueDark, accentA: rgb(40, 90, 255), inward: true, flowRate: 90, orbiters: 4, orbColors: [CFG.BlueCore, CFG.Blue], lightBrightness: 5, seed: 11 });
    red = new Orb({ name: 'OrbRed', radius: 0.55, main: CFG.Red, core: CFG.RedCore, dark: CFG.RedDark, accentA: rgb(255, 100, 40), inward: false, flowRate: 80, orbiters: 4, orbColors: [CFG.RedCore, CFG.Red], lightBrightness: 5, seed: 23 });
    purple = new Orb({ name: 'OrbPurple', radius: 1, main: CFG.Purple, core: CFG.PurpleCore, dark: CFG.PurpleDark, accentA: rgb(90, 110, 255), accentB: rgb(255, 60, 120), inward: true, flowRate: 130, orbiters: 8, orbColors: [CFG.Blue, CFG.Red, CFG.PurpleCore], lightBrightness: 9, seed: 37, shadows: true });
    orbs = [blue, red, purple];
    addUpdater(dt => { for (const o of orbs) o.update(dt); return true; });

    const att = (orb, local) => () => {
      const p = orb.cf.p.clone().add(local.clone().applyQuaternion(orb.cf.q));
      return [p, new V3(1, 0, 0).applyQuaternion(orb.cf.q)];
    };
    linkBeam = new Beam({ a0: att(blue, new V3()), a1: att(red, new V3()), Segments: 30, Width0: 0.6, Width1: 0.6, TextureSpeed: 2.5, TextureLength: 1,
      Color: cs([[0, CFG.Blue], [0.5, CFG.PurpleCore], [1, CFG.Red]]), Transparency: ns([[0, 0.1], [0.5, 0], [1, 0.1]]), Brightness: 4, tex: 'electric' });
    linkBeam2 = new Beam({ ...linkBeam, TextureSpeed: -3.5, tex: 'flow', offset: 0 });
    beams.push(linkBeam, linkBeam2);
    arcs = [];
    for (let i = 1; i <= 6; i++) {
      const l0 = new V3(), l1 = new V3();
      const b = new Beam({ a0: att(purple, l0), a1: att(purple, l1), Segments: 18, TextureSpeed: i % 2 === 0 ? 4 : -4,
        Color: cs([[0, CFG.PurpleCore], [0.5, i % 2 === 0 ? CFG.Blue : CFG.Red], [1, CFG.PurpleCore]]), Transparency: ns([[0, 0.3], [0.5, 0], [1, 0.3]]), Brightness: 5, tex: 'electric' });
      beams.push(b);
      arcs.push({ l0, l1, beam: b });
    }
    const pA0 = new V3(), pA1 = new V3();
    const pAtt = () => [purple.cf.p.clone().add(pA0.clone().applyQuaternion(purple.cf.q)), purple.cf.p.clone().add(pA1.clone().applyQuaternion(purple.cf.q))];
    purpleTrail = new Trail({ Lifetime: 0.45, MinLength: 0.05, Color: cs([[0, CFG.PurpleCore], [0.3, CFG.Purple], [1, CFG.PurpleDark]]), Transparency: ns([[0, 0.1], [0.6, 0.55], [1, 1]]), WidthScale: ns([[0, 1], [1, 0.3]]), Brightness: 3, tex: 'flow', att: pAtt });
    purpleTrail2 = new Trail({ Lifetime: 0.25, MinLength: 0.05, Color: cs([[0, WHITE], [1, CFG.Purple]]), Transparency: ns([[0, 0], [1, 1]]), WidthScale: ns([[0, 1], [1, 0.3]]), Brightness: 5, tex: 'electric', att: pAtt });
    trails.push(purpleTrail, purpleTrail2);

    let arcTimer = 0;
    addUpdater(dt => {
      const r = purple.radius;
      const on = purple.alpha > 0.3 && purple.dissolve < 0.6;
      arcTimer += dt;
      if (arcTimer > 0.045) {
        arcTimer = 0;
        for (const arc of arcs) {
          if (on && Math.random() < 0.7) {
            arc.beam.Enabled = true;
            arc.l0.copy(randUnit().multiplyScalar(r * 1.05));
            arc.l1.copy(randUnit().multiplyScalar(r * 1.15));
            arc.beam.CurveSize0 = (Math.random() - 0.5) * r * 2;
            arc.beam.CurveSize1 = (Math.random() - 0.5) * r * 2;
            arc.beam.Width0 = 0.15 + Math.random() * 0.2 * r;
            arc.beam.Width1 = 0.1 + Math.random() * 0.12 * r;
          } else arc.beam.Enabled = false;
        }
      }
      pA0.set(0, r * 0.8, 0); pA1.set(0, -r * 0.8, 0);
      if (linkBeam.Enabled) {
        linkBeam.CurveSize0 = (Math.random() - 0.5) * 1.6;
        linkBeam.CurveSize1 = (Math.random() - 0.5) * 1.6;
        linkBeam2.CurveSize0 = -linkBeam.CurveSize0 * 0.6;
        linkBeam2.CurveSize1 = -linkBeam.CurveSize1 * 0.6;
      }
      // Boden-Kontaktlicht
      if (purple.alpha > 0.05) {
        const p = purple.cf.p;
        const h = Math.max(0, p.y - FLOOR_Y);
        const k = clamp(1 - h / (r * 3 + 8), 0, 1);
        const s = r * 4.5 + 4;
        groundGlow.visible = true;
        groundGlow.scale.set(s, 1, s);
        groundGlow.position.set(p.x, FLOOR_Y + 0.08, p.z);
        groundGlow.material.opacity = 0.85 * k * purple.alpha * (1 - purple.dissolve);
      } else groundGlow.visible = false;
      return true;
    });

    // Rim-Licht (SpotLight hinter dem Charakter)
    rimLight = new THREE.SpotLight(lin(rgb(140, 120, 255)), 2 * LIGHT_K, 18, rad(40), 0.4, 1);
    rimLight.userData = { B: 2, color: rgb(140, 120, 255) };
    rimTarget = new THREE.Object3D();
    scene.add(rimLight, rimTarget);
    rimLight.target = rimTarget;
    addUpdater(() => {
      const away = rig.root.p.clone().sub(camera.position); away.y = 0;
      if (away.length() > 0.1) away.normalize(); else away.set(0, 0, 1);
      rimLight.position.copy(rig.root.p).addScaledVector(away, 5).add(new V3(0, 3.5, 0));
      rimTarget.position.copy(rig.root.p).add(new V3(0, 1, 0));
      return true;
    });
  }
  const rimProps = { Brightness: 2, Color: rgb(140, 120, 255) };
  function fadeOrb(orb, target, dur) {
    if (dur <= 0) { orb.alpha = target; return; }
    const from = orb.alpha;
    animate(dur, a => { orb.alpha = lerp(from, target, easeOutCubic(a)); });
  }

  /* =========================================================
     PILLAR ERASE / RESET
     ========================================================= */
  function erasePillar(pl, orbPos, dir) {
    if (!pl.alive) return;
    pl.alive = false;
    pl.group.visible = false;
    for (const l of pl.lights) setBright(l, 0);
    const center = pl.pos.clone().add(new V3(0, pl.height * 0.5, 0));
    fxAt(center, 'streaks', 35);
    fxAt(center, 'embers', 25);
    fxAt(center, 'smoke', 6);
    fxAt(pl.pos.clone().add(new V3(0, 0.5, 0)), 'chips', 30);
    fxAt(pl.pos.clone().add(new V3(0, 0.3, 0)), 'dust', 8);
    for (let i = 0; i < 24; i++) {
      const d = debrisPool.pop() || makeDebris();
      const s = 0.5 + Math.random() * 1.2;
      const baseSize = new V3(s, s * (0.6 + Math.random() * 0.8), s * (0.6 + Math.random() * 0.6));
      d.scale.copy(baseSize);
      d.material = d.userData.stoneMat;
      d.material.color.setRGB(1, 1, 1); d.material.opacity = 1;
      d.position.copy(pl.pos).add(new V3((Math.random() - 0.5) * 2.4, 1 + Math.random() * pl.height, (Math.random() - 0.5) * 2.4));
      d.rotation.set(Math.random() * 6, Math.random() * 6, Math.random() * 6);
      d.visible = true;
      const away = d.position.clone().sub(orbPos); away.y = 0;
      if (away.length() > 0.01) away.normalize(); else away.set(1, 0, 0);
      const vel = away.multiplyScalar(16 + Math.random() * 20).addScaledVector(dir, 28 + Math.random() * 30).add(new V3(0, 8 + Math.random() * 24, 0));
      const ang = new V3(Math.random() - 0.5, Math.random() - 0.5, Math.random() - 0.5).multiplyScalar(22);
      d.userData.phys = { vel, ang };
      activeDebris.push(d);
      const life = 0.9 + Math.random() * 1.0;
      const stone = pl.stone;
      delay(0.05 + Math.random() * 0.5, () => {
        animate(life, a => {
          const c = lerpC(lerpC(stone, CFG.Purple, Math.min(1, a * 2.2)), CFG.PurpleCore, Math.max(0, a * 2 - 1));
          if (a > 0.3 && d.material !== d.userData.neonMat) d.material = d.userData.neonMat;
          if (d.material === d.userData.neonMat) lin(c, d.material.color).multiplyScalar(NEON_GAIN);
          d.scale.copy(baseSize).multiplyScalar(Math.max(0.05, 1 - a ** 1.6));
          d.material.opacity = 1 - a ** 3;
        }, () => { const k = activeDebris.indexOf(d); if (k >= 0) activeDebris.splice(k, 1); releaseDebris(d); });
      });
    }
  }
  function stepDebris(dt) {
    for (const d of activeDebris) {
      const ph = d.userData.phys;
      if (!ph) continue;
      ph.vel.y -= 196.2 * dt;
      d.position.addScaledVector(ph.vel, dt);
      d.rotation.x += ph.ang.x * dt; d.rotation.y += ph.ang.y * dt; d.rotation.z += ph.ang.z * dt;
      const hy = d.scale.y * 0.4;
      if (d.position.y < FLOOR_Y + hy) {
        d.position.y = FLOOR_Y + hy;
        if (ph.vel.y < 0) ph.vel.y *= -0.3;
        ph.vel.x *= 0.75; ph.vel.z *= 0.75; ph.ang.multiplyScalar(0.7);
      }
    }
  }
  function resetScene() {
    for (const pl of pillars) {
      if (!pl.alive) { pl.alive = true; pl.group.visible = true; for (const l of pl.lights) setBright(l, 1.3); }
    }
    for (const tr of activeTrenches) { tr.part.visible = false; trenchPool.push(tr); }
    activeTrenches.length = 0;
  }

  /* =========================================================
     THE CAST
     ========================================================= */
  async function cast() {
    if (S.casting || !S.ready) return;
    S.casting = true;
    const R = rig.root;
    const fwd = camera.getWorldDirection(new V3());
    let flat = new V3(fwd.x, 0, fwd.z);
    flat = flat.length() > 0.01 ? flat.normalize() : new V3(0, 0, -1);
    R.yaw = Math.atan2(-flat.x, -flat.z);
    R.vel.set(0, 0, 0);
    const rightV = rootRight();
    updateRig(0);
    const handPos = (armObj, side) => armObj.grip.getWorldPosition(new V3()).add(new V3(0, 0.45, 0)).addScaledVector(rightV, 0.25 * side).addScaledVector(flat, 0.25);
    const hl = rig.highlight;

    // 1. CHARGE
    setMood('charge', 0.6);
    vignetteTo(0, 0.6);
    fovTarget = -7;
    setPose('charge', 0.35);
    blue.radius = 0.5; red.radius = 0.5;
    blue.setPos(handPos(rig.lArm, -1)); red.setPos(handPos(rig.rArm, 1));
    fadeOrb(blue, 1, 0.35); fadeOrb(red, 1, 0.35);
    let phase = 'hold', mergeA = 0, P, startB, startR;
    addUpdater(() => {
      if (phase === 'hold') { blue.setPos(handPos(rig.lArm, -1)); red.setPos(handPos(rig.rArm, 1)); return true; }
      if (phase === 'merge') {
        const e = easeInOutCubic(mergeA), ang = mergeA * Math.PI * 3;
        const off = rightV.clone().multiplyScalar(Math.cos(ang)).add(new V3(0, Math.sin(ang), 0)).multiplyScalar(1.1 * Math.sin(Math.PI * e));
        blue.setPos(startB.clone().lerp(P, e).add(off));
        red.setPos(startR.clone().lerp(P, e).sub(off));
        return true;
      }
      return false;
    });
    let sparkAcc = 0;
    animate(1.25, (a, dt) => {
      blue.radius = lerp(0.5, 0.8, easeOutCubic(a)); red.radius = blue.radius;
      trauma = Math.max(trauma, 0.12 + 0.2 * a);
      sparkAcc += dt;
      if (sparkAcc > 0.12) { sparkAcc = 0; blue.burst(4); red.burst(6); }
      hl.OutlineColor = lerpC(CFG.Blue, CFG.Red, 0.5 + 0.5 * Math.sin(performance.now() / 1000 * 12));
      hl.OutlineTransparency = lerp(0.75, 0.2, a);
      rimProps.Brightness = lerp(2, 4.5, a);
      rimProps.Color = lerpC(CFG.Blue, CFG.Red, 0.5 + 0.5 * Math.sin(performance.now() / 1000 * 7));
    });
    await scaledWait(1.25);

    // 2. MERGE
    P = R.p.clone().add(new V3(0, 1.4, 0)).addScaledVector(flat, 3.2);
    startB = blue.cf.p.clone(); startR = red.cf.p.clone();
    phase = 'merge';
    setPose('merge', 0.3);
    linkBeam.Enabled = true; linkBeam2.Enabled = true;
    animate(0.6, a => {
      mergeA = a;
      trauma = Math.max(trauma, 0.25 + 0.3 * a);
      fovTarget = lerp(-7, -12, a);
      const w = 0.3 + 0.7 * a;
      linkBeam.Width0 = linkBeam.Width1 = w;
      linkBeam2.Width0 = linkBeam2.Width1 = w * 1.6;
    });
    await scaledWait(0.6);
    phase = 'done';
    linkBeam.Enabled = false; linkBeam2.Enabled = false;

    // 3. FUSION IMPACT
    fadeOrb(blue, 0, 0); fadeOrb(red, 0, 0);
    purple.setPos(P);
    purple.radius = 0.6; purple.dissolve = 0; purple.alpha = 1;
    impactFrame(0.12, 1);
    addShake(0.6);
    fovKick += 9;
    distortionSphere(P.clone(), 1, 18, 0.55);
    fxAt(P, 'streaks', 70); fxAt(P, 'embers', 30); fxAt(P, 'flare', 2); fxAt(P, 'shockAir', 2);
    purple.burst(40);
    setMood('release', 0.4);
    hl.OutlineColor = CFG.Purple;
    rimProps.Color = CFG.Purple;
    await scaledWait(0.12);

    // 4. GROW
    fxAt(P, 'implode', 2);
    animate(0.8, a => {
      purple.radius = lerp(0.6, 2.0, easeOutBack(a));
      purple.setPos(P.clone().add(new V3(0, Math.sin(a * Math.PI) * 0.25, 0)));
      trauma = Math.max(trauma, 0.3);
    });
    await scaledWait(0.45);
    setPose('launch', 0.2);
    await scaledWait(0.35);

    // 5. LAUNCH
    const Sp = P.clone();
    const Rmax = CFG.ProjectileRadius;
    const endY = FLOOR_Y + Rmax * 0.55;
    impactFrame(0.07, 0.8);
    addShake(0.85);
    fovKick += 18;
    speedIntensity = 1;
    tween(post.dof, 0.2, { FarIntensity: 0.5 });
    const feet = new V3(R.p.x, FLOOR_Y + 0.15, R.p.z);
    fxAt(feet, 'shockBig', 1); fxAt(feet, 'dust', 25); fxAt(Sp, 'shockAir', 1);
    R.vel.copy(flat).multiplyScalar(-28);
    purpleTrail.Enabled = purpleTrail2.Enabled = true;
    purpleTrail.Clear(); purpleTrail2.Clear();
    const trench = getTrench();
    activeTrenches.push(trench);
    let acc = 0;
    animate(CFG.ProjectileTime, (a, dt) => {
      const dist = CFG.ProjectileRange * (0.65 * a + 0.35 * a * a);
      const grow = easeOutCubic(clamp(a / 0.18, 0, 1));
      purple.radius = lerp(2.0, Rmax, grow);
      const pos = Sp.clone().addScaledVector(flat, dist);
      pos.y = lerp(Sp.y, endY, grow);
      purple.setPos(pos, flat);
      const startG = new V3(Sp.x, FLOOR_Y + 0.07, Sp.z).addScaledVector(flat, 2);
      const endG = new V3(pos.x, FLOOR_Y + 0.07, pos.z);
      const len = Math.max(0.1, endG.clone().sub(startG).dot(flat));
      const mid = startG.clone().addScaledVector(flat, len / 2);
      trench.part.scale.set(purple.radius * 1.7, 1, len);
      trench.part.position.copy(mid);
      trench.part.rotation.set(0, Math.atan2(-flat.x, -flat.z), 0);
      for (const pl of pillars) {
        if (!pl.alive) continue;
        const dx = Math.hypot(pl.pos.x - pos.x, pl.pos.z - pos.z);
        if (dx < purple.radius + pl.radius) { erasePillar(pl, pos, flat); addShake(0.22); fovKick += 2; }
      }
      acc += dt;
      if (acc > 0.03) {
        acc = 0;
        const g = new V3(pos.x, FLOOR_Y + 0.2, pos.z);
        fxAt(g.clone().addScaledVector(rightV, purple.radius * 0.8), 'dust', 2);
        fxAt(g.clone().addScaledVector(rightV, -purple.radius * 0.8), 'dust', 2);
        fxAt(g.clone().addScaledVector(rightV, purple.radius * 0.6), 'chips', 2);
        fxAt(g.clone().addScaledVector(rightV, -purple.radius * 0.6), 'chips', 2);
        fxAt(g, 'embers', 4);
      }
      trauma = Math.max(trauma, 0.45 * (1 - a) + 0.15);
      speedIntensity = 1 - a * 0.6;
    });
    await scaledWait(CFG.ProjectileTime);

    // 6. DISSOLVE
    const endPos = purple.cf.p.clone();
    speedIntensity = 0;
    purpleTrail.Enabled = purpleTrail2.Enabled = false;
    distortionSphere(endPos, Rmax * 1.5, Rmax * 5, 0.75);
    fxAt(new V3(endPos.x, FLOOR_Y + 0.15, endPos.z), 'shockBig', 1);
    fxAt(endPos, 'shockAir', 2); fxAt(endPos, 'streaks', 60); fxAt(endPos, 'smoke', 18);
    purple.wisp.Emit(30); purple.darkWisp.Emit(14);
    impactFrame(0, 0.45);
    addShake(0.4);
    fovKick += 6;
    animate(0.8, a => {
      purple.dissolve = a;
      purple.alpha = 1 - a ** 1.5;
      purple.radius = Rmax * (1 + 0.15 * a);
    }, () => { purple.alpha = 0; purple.dissolve = 0; });
    tween(trench, 2.5, { glowT: 1 });
    setMood('idle', 1.2);
    fovTarget = 0;
    vignetteTo(0.15, 1);
    tween(post.dof, 0.8, { FarIntensity: 0.22 });
    setPose('rest', 0.5);
    tween(hl, 0.8, { OutlineTransparency: 0.75, OutlineColor: rgb(150, 130, 255) });
    tween(rimProps, 0.8, { Brightness: 2, Color: rgb(140, 120, 255) });
    await scaledWait(0.6);
    S.casting = false;
  }

  async function loop() {
    await wait(1.2);
    while (S.autoLoop) {
      await cast();
      await wait(1.2);
      if (S.autoLoop) resetScene();
      await wait(0.6);
    }
  }

  /* =========================================================
     INIT (Generierung mit Loading-Screen)
     ========================================================= */
  function dataTex(cv, repeat, srgb) {
    const t = new THREE.DataTexture(cv.data, cv.width, cv.height, THREE.RGBAFormat);
    t.wrapS = t.wrapT = repeat ? THREE.RepeatWrapping : THREE.ClampToEdgeWrapping;
    t.magFilter = THREE.LinearFilter; t.minFilter = THREE.LinearMipmapLinearFilter; t.generateMipmaps = true;
    if (srgb) t.colorSpace = THREE.SRGBColorSpace;
    t.anisotropy = 4;
    t.needsUpdate = true;
    return t;
  }
  function buildAtlas() {
    const W = 1024, H = 512, data = new Uint8Array(W * H * 4), regions = {};
    const put = (key, cv, x0, y0, frames) => {
      for (let y = 0; y < cv.height; y++) data.set(cv.data.subarray(y * cv.width * 4, (y + 1) * cv.width * 4), ((y0 + y) * W + x0) * 4);
      const r = (x, y, w, h) => [(x + 0.5) / W, (y + 0.5) / H, (x + w - 0.5) / W, (y + h - 0.5) / H];
      regions[key] = r(x0, y0, cv.width, cv.height);
      if (frames) regions[key].frames = Array.from({ length: 16 }, (_, f) => r(x0 + (f % 4) * 64, y0 + Math.floor(f / 4) * 64, 64, 64));
    };
    put('erode', IMG.erode, 0, 0, true);
    put('wisp', IMG.wisp, 256, 0);
    put('ring', IMG.ring, 512, 0);
    put('glow', IMG.glow, 768, 0);
    put('star', IMG.star, 896, 0);
    put('streak', IMG.streak, 768, 160);
    const tex = new THREE.DataTexture(data, W, H, THREE.RGBAFormat);
    tex.colorSpace = THREE.SRGBColorSpace;
    tex.magFilter = THREE.LinearFilter; tex.minFilter = THREE.LinearMipmapLinearFilter; tex.generateMipmaps = true;
    tex.needsUpdate = true;
    return { tex, regions };
  }

  async function init() {
    const status = s => { S.loadText = s; };
    const tick = () => new Promise(r => setTimeout(r, 0)).then(() => useCtx(ctx));
    IMG = await generateTextures(status);
    useCtx(ctx);
    TEX.stone = dataTex(IMG.stone, true, true);
    TEX.plasma = dataTex(IMG.plasma, true, false);
    TEX.electric = dataTex(IMG.electric, true, false); TEX.electric.wrapT = THREE.ClampToEdgeWrapping;
    TEX.flow = dataTex(IMG.flow, true, false); TEX.flow.wrapT = THREE.ClampToEdgeWrapping;
    TEX.scorch = dataTex(IMG.scorch, false, true);
    TEX.trenchGlow = dataTex(IMG.trenchGlow, false, false);
    TEX.glow = dataTex(IMG.glow, false, false);
    tinted.red = tintCanvas(IMG.edge, rgb(255, 30, 70));
    tinted.cyan = tintCanvas(IMG.edge, rgb(40, 210, 255));
    const atlas = buildAtlas();

    status('Meshes: kannelierte Saeulen ...'); await tick();
    for (let k = 1; k <= 3; k++) COLUMN_MESHES.push(buildColumn(k * 3.7));
    status('Meshes: Noise-Felsen ...'); await tick();
    for (let k = 1; k <= 4; k++) ROCK_MESHES.push(fitToSize(buildSphere(28, 18, rockPos(k * 5.3))));
    status('Szene: Boden / Saeulen / Ruinen ...'); await tick();
    buildScene();
    buildEmitters();
    status('Pools: Fels-Debris ...'); await tick();
    for (let i = 0; i < 70; i++) debrisPool.push(makeDebris());
    for (let i = 0; i < 4; i++) { const m = new THREE.Mesh(new THREE.SphereGeometry(0.5, 48, 32), glassMat(rgb(210, 190, 255))); m.visible = false; m.renderOrder = 5; scene.add(m); glassPool.push(m); }
    groundGlow = surfacePlane(TEX.glow, CFG.Purple, 2.5, false, 2);
    groundGlow.visible = false;
    scene.add(groundGlow);
    status('Orbs: Plasma-Huellen ...'); await tick();
    particleR = createParticleRenderer(atlas.tex, atlas.regions, scene, env);
    ribbonE = createRibbonRenderer(TEX.electric, scene);
    ribbonF = createRibbonRenderer(TEX.flow, scene);
    buildCharacter();
    buildFX();
    setMood('idle', 0.1);
    // Atmosphaeren-Partikel vorsimulieren (laufen in Roblox seit dem Laden)
    for (let i = 0; i < 120; i++) for (const e of allEmitters) e.step(0.1);
    status('Bereit  |  Texturen: prozedural  |  Meshes: prozedural');
    S.ready = true;
    renderer.compile(scene, camera);
    await wait(0.6);
    tween(S, 0.6, { loadAlpha: 0 });
    loop();
  }

  /* =========================================================
     FRAME
     ========================================================= */
  let W = 0, H = 0;
  function resize() {
    const w = container.clientWidth, h = container.clientHeight;
    if (w === W && h === H) return;
    W = w; H = h;
    renderer.setSize(w, h, false);
    composer.setPixelRatio(renderer.getPixelRatio());
    composer.setSize(w, h);
    bloomPass.resolution.set(w, h);
    camera.aspect = w / h;
    // Handy-Format: weiter rauszoomen, damit gleich viel zu sehen ist wie auf 16:9
    cam.zoom = clamp(1.25 / camera.aspect, 1, 2.2);
    const dpr = Math.min(window.devicePixelRatio || 1, 2);
    ovCanvas.width = Math.round(w * dpr); ovCanvas.height = Math.round(h * dpr);
    if (S.starMat) S.starMat.uniforms.pr.value = renderer.getPixelRatio();
    if (rig.highlight) rig.highlight.mat.uniforms.res.value.set(w, h);
  }

  // Kamera drehen (wie Roblox: Finger ziehen)
  let drag = null;
  ovCanvas.addEventListener('pointerdown', e => { drag = [e.clientX, e.clientY]; ovCanvas.setPointerCapture(e.pointerId); });
  ovCanvas.addEventListener('pointermove', e => {
    if (!drag) return;
    cam.yaw -= (e.clientX - drag[0]) * 0.008;
    cam.pitch = clamp(cam.pitch - (e.clientY - drag[1]) * 0.006, rad(-75), rad(20));
    drag = [e.clientX, e.clientY];
  });
  const end = () => (drag = null);
  ovCanvas.addEventListener('pointerup', end);
  ovCanvas.addEventListener('pointercancel', end);
  ovCanvas.addEventListener('wheel', e => { e.preventDefault(); cam.dist = clamp(cam.dist * (1 + e.deltaY * 0.001), 4, 40); }, { passive: false });

  // adaptive Aufloesung (Handy-GPUs)
  let perfAcc = 0, perfN = 0, pr = Math.min(window.devicePixelRatio || 1, 1.75);
  function adapt(rawDt) {
    perfAcc += rawDt; perfN++;
    if (perfN < 45) return;
    const avg = perfAcc / perfN; perfAcc = 0; perfN = 0;
    const next = avg > 1 / 38 ? Math.max(0.75, pr - 0.25) : (avg < 1 / 57 ? Math.min(Math.min(window.devicePixelRatio || 1, 1.75), pr + 0.25) : pr);
    if (next !== pr) { pr = next; renderer.setPixelRatio(pr); W = 0; }
  }
  function frame(rawDt, skipRender) {
    useCtx(ctx);
    if (!skipRender && S.ready && !S.noAdapt) adapt(rawDt);
    resize();
    if (!S.ready) { stepTime(rawDt); drawOverlay(); return; }
    stepTime(rawDt);
    for (const e of allEmitters) e.step(rawDt);
    stepDebris(rawDt);
    updateRig(rawDt);
    updateCamera(rawDt);
    updateSpeedLines();
    // Rim-Licht & Trench-Glow
    rimLight.intensity = rimProps.Brightness * LIGHT_K; lin(rimProps.Color, rimLight.color); rimLight.userData.B = rimProps.Brightness; rimLight.userData.color = rimProps.Color;
    for (const tr of activeTrenches) tr.glow.material.opacity = 1 - tr.glowT;
    applyPost();
    // Trails/Beams
    for (const tr of trails) tr.sample(T.clock);
    ribbonE.begin(camera); ribbonF.begin(camera);
    for (const bm of beams) (bm.tex === 'flow' ? ribbonF : ribbonE).beam(bm, rawDt, env.fogAt);
    for (const tr of trails) (tr.tex === 'flow' ? ribbonF : ribbonE).trail(tr, T.clock, env.fogAt);
    ribbonE.end(); ribbonF.end();
    if (skipRender) return;
    particleR.draw(camera);
    sky.position.copy(camera.position);
    composer.render();
    drawOverlay();
  }

  init();
  return {
    frame,
    // Debug/Test: Simulation deterministisch vorspulen
    async advance(sec, step = 1 / 30) { const n = Math.round(sec / step); for (let i = 0; i < n; i++) { frame(step, i < n - 1); for (let k = 0; k < 6; k++) await null; } },
    cast: () => { useCtx(ctx); if (!S.casting) cast(); },
    get ready() { return S.ready; }, set noAdapt(v) { S.noAdapt = v; }, get casting() { return S.casting; },
    setLoop: v => { S.autoLoop = v; },
  };
}
