// UNLIMITED VOID – DOMAIN EXPANSION – WebGL-Nachbau des Roblox-LocalScripts (gleiche Werte, gleicher Ablauf).
import * as THREE from 'three';
import { EffectComposer } from 'three/examples/jsm/postprocessing/EffectComposer.js';
import { RenderPass } from 'three/examples/jsm/postprocessing/RenderPass.js';
import { UnrealBloomPass } from 'three/examples/jsm/postprocessing/UnrealBloomPass.js';
import { ShaderPass } from 'three/examples/jsm/postprocessing/ShaderPass.js';
import { Pass, FullScreenQuad } from 'three/examples/jsm/postprocessing/Pass.js';
import { noise, fbm3, smooth, clamp, Random } from './noise.js';
import { generateTextures } from './textures.js';
import { generateVoidTextures } from './void_textures.js';
import {
  V3, lerp, rad, rnd, easeOutCubic, easeInOutCubic, randUnit, rgb, lerpC, lin, ns, cs, NR,
  T, newCtx, useCtx, heartbeat, addUpdater, animate, scaledWait, delay, wait, tween, stepTime, allEmitters, Emitter, createParticleRenderer,
  Beam, createRibbonRenderer,
} from './engine.js';

/* ---------------- CONFIG (1:1 aus dem Script) ---------------- */
const CFG = {
  DomainRadius: 110, DomainDuration: 8, ExpandTime: 1.6, CinematicCamera: true,
  TitleSmall: 'DOMAIN EXPANSION', TitleBig: 'UNLIMITED VOID', TitleKanji: '領域展開',
  White: rgb(240, 245, 255), Ice: rgb(150, 210, 255), Cyan: rgb(90, 200, 255), Violet: rgb(150, 100, 255), DeepBlue: rgb(20, 30, 90),
  BaseFOV: 70,
};
const FLOOR_Y = 0;
const R_MAX = CFG.DomainRadius;
const PARK = new V3(0, 1e4, 0);
const WHITE = [1, 1, 1];
const LIGHT_K = 7;
const NEON_GAIN = 2.0;
const PL_K = Math.PI;
const easeInExpo = t => (t <= 0 ? 0 : 2 ** (10 * t - 10));
const sineOut = t => Math.sin(t * Math.PI / 2);
const lum = c => 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b;

export function createVoid(container) {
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
    ready: false, loadText: 'Generiere Void-Assets ...', loadAlpha: 1,
    active: false, collapse: false, cine: CFG.CinematicCamera, autoLoop: true,
  };
  let IMG, TEX = {};

  /* =========================================================
     LIGHTING + POST
     ========================================================= */
  const Lighting = { ExposureCompensation: -0.15, Brightness: 1.2, Ambient: rgb(10, 9, 16), OutdoorAmbient: rgb(24, 22, 36) };
  const post = {
    atmo: { Density: 0.38, Color: rgb(36, 38, 60), Decay: rgb(10, 12, 26), Haze: 1.6 },
    bloom: { Intensity: 1.1, Size: 40, Threshold: 0.9 },
    grade: { Contrast: 0.14, Saturation: -0.05, TintColor: rgb(236, 238, 255), Brightness: 0 },
    flash: { Brightness: 0, Contrast: 0, Saturation: 0, TintColor: WHITE },
    dof: { FarIntensity: 0.22, NearIntensity: 0.12, FocusDistance: 16, InFocusRadius: 20 },
    blur: { Size: 0 },
  };
  const MOODS = {
    idle: { exposure: -0.15, contrast: 0.14, sat: -0.05, tint: rgb(236, 238, 255), density: 0.38, haze: 1.6, bloom: 1.1, threshold: 0.9, ambient: rgb(10, 9, 16), outdoor: rgb(24, 22, 36) },
    sign: { exposure: -0.8, contrast: 0.32, sat: -0.45, tint: rgb(215, 222, 255), density: 0.55, haze: 2.2, bloom: 1.4, threshold: 0.85, ambient: rgb(4, 4, 8), outdoor: rgb(8, 8, 14) },
    domain: { exposure: 0.1, contrast: 0.26, sat: 0.15, tint: rgb(232, 238, 255), density: 0, haze: 0, bloom: 1.9, threshold: 0.78, ambient: rgb(70, 78, 110), outdoor: rgb(70, 78, 110) },
  };
  let currentMood = MOODS.idle;
  function setMood(name, t) {
    const m = MOODS[name];
    currentMood = m;
    tween(Lighting, t, { ExposureCompensation: m.exposure, Ambient: m.ambient, OutdoorAmbient: m.outdoor });
    tween(post.grade, t, { Contrast: m.contrast, Saturation: m.sat, TintColor: m.tint });
    tween(post.atmo, t, { Density: m.density, Haze: m.haze });
    tween(post.bloom, t, { Intensity: m.bloom, Threshold: m.threshold });
  }

  // Atmosphere -> exponentieller Nebel
  const fogColor = new THREE.Color();
  const fog = new THREE.FogExp2(0x000000, 0.006);
  scene.fog = fog;
  const env = { fogColor, fogAt: d => 1 - Math.exp(-((fog.density * d) ** 2)), litAt: null };

  // Licht (ClockTime 0: Mond, Ambient/OutdoorAmbient aus dem Mood)
  const AMB_K = 28, HEMI_K = 3.2;
  const IDLE_OUT_LUM = lum(lin(MOODS.idle.outdoor));
  const ambient = new THREE.AmbientLight(lin(Lighting.OutdoorAmbient), AMB_K);
  scene.add(ambient);
  const hemi = new THREE.HemisphereLight(lin(rgb(60, 62, 96)), lin(rgb(9, 9, 16)), HEMI_K);
  scene.add(hemi);
  const moon = new THREE.DirectionalLight(lin(rgb(170, 178, 220)), 1.4);
  {
    // gleiche Richtung wie PurpleFusion, aber weiter weg: die Domain-Kugel (r = 110) muss komplett im Schattenvolumen liegen
    const tgt = new V3(0, 0, -20), dir = new V3(-40, 110, 90).normalize();
    moon.position.copy(tgt).addScaledVector(dir, 320);
    moon.target.position.copy(tgt);
  }
  moon.castShadow = true;
  Object.assign(moon.shadow.camera, { left: -185, right: 185, top: 185, bottom: -185, near: 1, far: 700 });
  moon.shadow.mapSize.set(2048, 2048);
  moon.shadow.bias = -0.0008;
  moon.shadow.radius = 3;
  scene.add(moon, moon.target);

  const pointLights = [];
  function PointLight(color, brightness, range, shadows) {
    // Roblox-PointLight: Helligkeit * Farbe, weicher Abfall bis Range (kein 1/d-Peak nahe der Quelle)
    const l = new THREE.PointLight(lin(color), brightness * PL_K, range, 0);
    l.userData = { B: brightness, color: color.slice() };
    if (shadows) { l.castShadow = true; l.shadow.mapSize.set(256, 256); l.shadow.bias = -0.01; l.shadow.camera.near = 0.3; }
    pointLights.push(l);
    scene.add(l);
    return l;
  }
  const setBright = (l, b) => { l.userData.B = b; l.intensity = b * PL_K; };

  const AMB_P = new THREE.Color();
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

  // BlurEffect (Size in Pixeln, separierbarer Gauss)
  class BlurPass extends Pass {
    constructor() {
      super();
      this.rtA = new THREE.WebGLRenderTarget(4, 4, { type: THREE.HalfFloatType });
      this.mat = new THREE.ShaderMaterial({
        uniforms: { tColor: { value: null }, dir: { value: new THREE.Vector2() } },
        vertexShader: 'varying vec2 vUv; void main(){ vUv = uv; gl_Position = vec4(position.xy, 0.0, 1.0); }',
        fragmentShader: `uniform sampler2D tColor; uniform vec2 dir; varying vec2 vUv;
          void main(){
            vec4 c = texture2D(tColor, vUv) * 0.1964825;
            c += (texture2D(tColor, vUv + dir * 1.411765) + texture2D(tColor, vUv - dir * 1.411765)) * 0.296906;
            c += (texture2D(tColor, vUv + dir * 3.294118) + texture2D(tColor, vUv - dir * 3.294118)) * 0.094470;
            c += (texture2D(tColor, vUv + dir * 5.176471) + texture2D(tColor, vUv - dir * 5.176471)) * 0.010381;
            gl_FragColor = c;
          }`,
        depthTest: false, depthWrite: false,
      });
      this.fsQuad = new FullScreenQuad(this.mat);
    }
    setSize(w, h) { this.rtA.setSize(w, h); }
    render(r, writeBuffer, readBuffer) {
      const w = readBuffer.width, h = readBuffer.height;
      const px = post.blur.Size * 0.5 * (h / 720);
      const u = this.mat.uniforms;
      u.tColor.value = readBuffer.texture; u.dir.value.set(px / 5.18 / w, 0);
      r.setRenderTarget(this.rtA); this.fsQuad.render(r);
      u.tColor.value = this.rtA.texture; u.dir.value.set(0, px / 5.18 / h);
      r.setRenderTarget(this.renderToScreen ? null : writeBuffer); this.fsQuad.render(r);
    }
  }
  const blurPass = new BlurPass();
  blurPass.enabled = false;
  composer.addPass(blurPass);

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
    lin(lerpC(post.atmo.Color, post.atmo.Decay, 0.35), fogColor).multiplyScalar(0.55 * clamp(0.55 + 0.45 * post.atmo.Haze / 1.6, 0, 1.4));
    fog.color.copy(fogColor);
    bloomPass.strength = post.bloom.Intensity * 0.34;
    bloomPass.radius = clamp(post.bloom.Size / 100, 0, 1);
    bloomPass.threshold = post.bloom.Threshold;
    blurPass.enabled = post.blur.Size > 0.05;
    const u = finalPass.uniforms;
    u.exposure.value = Math.pow(2, Lighting.ExposureCompensation) * 1.9;
    u.gC.value = post.grade.Contrast; u.gS.value = post.grade.Saturation;
    u.gT.value.set(...post.grade.TintColor);
    u.fB.value = post.flash.Brightness; u.fC.value = post.flash.Contrast; u.fS.value = post.flash.Saturation;
    skyMat.uniforms.horizon.value.copy(fogColor);
    // Ambient / OutdoorAmbient
    lin(Lighting.OutdoorAmbient, ambient.color);
    const k = lum(ambient.color) / IDLE_OUT_LUM;
    hemi.intensity = HEMI_K * Math.min(k, 1); // Hemisphere = Mondhimmel-Fuellung, Ambient traegt den Mood
    AMB_P.copy(ambient.color).multiplyScalar(lum(lin(rgb(70, 64, 100))) / IDLE_OUT_LUM);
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
  function buildSphere(segU, segV, posFn, inward) {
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
      if (j !== 0) { if (inward) I.push(a, c, b); else I.push(a, b, c); }
      if (j !== segV - 1) { if (inward) I.push(b, c, d); else I.push(b, d, c); }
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

  // facettierter Glas-Splitter (unregelmaessiges, duennes Prisma, flat-shaded)
  function buildShard(seed) {
    const rng = Random(seed);
    const n = rng.NextInteger(3, 5);
    const pts = [];
    for (let i = 1; i <= n; i++) {
      const a = (i / n) * Math.PI * 2 + rng.NextNumber(-0.35, 0.35);
      const r = rng.NextNumber(0.55, 1);
      pts.push(new V3(Math.cos(a) * r, 0, Math.sin(a) * r * rng.NextNumber(0.4, 1)));
    }
    const th = rng.NextNumber(0.06, 0.12);
    const tp = pts.map(p => p.clone().add(new V3(0, th, 0))), bp = pts.map(p => p.clone().sub(new V3(0, th, 0)));
    const P = [], N = [];
    const face = (pa, pb, pc) => {
      let nr = pb.clone().sub(pa).cross(pc.clone().sub(pa));
      const ctr = pa.clone().add(pb).add(pc).divideScalar(3);
      if (nr.dot(ctr) < 0) { [pb, pc] = [pc, pb]; nr.negate(); }
      if (nr.length() < 1e-6) return;
      nr.normalize();
      for (const p of [pa, pb, pc]) { P.push(p.x, p.y, p.z); N.push(nr.x, nr.y, nr.z); }
    };
    for (let i = 1; i < n - 1; i++) { face(tp[0], tp[i], tp[i + 1]); face(bp[0], bp[i], bp[i + 1]); }
    for (let i = 0; i < n; i++) {
      const j = (i + 1) % n;
      face(tp[i], tp[j], bp[i]);
      face(tp[j], bp[j], bp[i]);
    }
    const g = new THREE.BufferGeometry();
    g.setAttribute('position', new THREE.Float32BufferAttribute(P, 3));
    g.setAttribute('normal', new THREE.Float32BufferAttribute(N, 3));
    g.setAttribute('uv', new THREE.Float32BufferAttribute(new Array(P.length / 3 * 2).fill(0), 2));
    return fitToSize(g);
  }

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
     ARENA
     ========================================================= */
  const COLUMN_MESHES = [], ROCK_MESHES = [], SHARD_MESHES = [];
  const arena = new THREE.Group();
  scene.add(arena);
  const arenaEmitters = [];
  let staticMat, columnMat, rockMat;
  let arenaHidden = false;
  function setArenaHidden(h) {
    if (h === arenaHidden) return;
    arenaHidden = h;
    arena.visible = !h;
    for (const e of arenaEmitters) e.hidden = h;
  }

  function buildArena() {
    staticMat = stoneMixMaterial(0.88);
    columnMat = new THREE.MeshStandardMaterial({ map: TEX.stone, roughness: 0.55, metalness: 0 });
    rockMat = new THREE.MeshStandardMaterial({ map: TEX.stone, roughness: 0.95, metalness: 0 });
    const B = new Builder();
    const rng = Random(42), TILE = 16, N = 16;
    B.box(new V3(TILE * N + 8, 2, TILE * N + 8), CF(new V3(0, -1.15, 0)), rgb(8, 7, 12));
    for (let ix = 0; ix < N; ix++) for (let iz = 0; iz < N; iz++) {
      const shade = rng.NextNumber();
      const m = CF(new V3((ix - N / 2 + 0.5) * TILE, rng.NextNumber(-0.03, 0.03) - 1, (iz - N / 2 + 0.5) * TILE));
      rng.NextInteger(1, 4); rng.NextNumber(0, 0.07); // Material, Reflectance
      B.box(new V3(TILE - 0.18, 2, TILE - 0.18), m, lerpC(rgb(26, 24, 32), rgb(44, 41, 52), shade),
        { Top: stoneTex(lerpC(rgb(70, 66, 84), rgb(100, 95, 115), shade), rng.NextNumber(9, 14), 0.35) });
    }
    [18, -10, -40, -70].forEach((z, zi) => {
      [-26, -12, 12, 26].forEach((x, xi) => {
        const pos = new V3(x + rng.NextNumber(-2, 2), 0, z + rng.NextNumber(-3, 3));
        const h = rng.NextNumber(10, 16);
        const stone = lerpC(rgb(78, 74, 90), rgb(56, 54, 66), rng.NextNumber());
        const dark = lerpC(stone, [0, 0, 0], 0.3);
        B.box(new V3(4.4, 1, 4.4), CF(pos.clone().add(new V3(0, 0.5, 0))), dark, { Front: stoneTex(rgb(90, 86, 104), 4, 0.3) });
        const col = COLUMN_MESHES[((zi + 1) + (xi + 1)) % COLUMN_MESHES.length];
        const shaft = new THREE.Mesh(col.geo, columnMat);
        shaft.scale.set(2.9, h + 1.6, 2.9);
        shaft.position.copy(pos).add(new V3(0, 1 + (h + 1.6) / 2, 0));
        shaft.rotation.y = rng.NextNumber(0, 6.28);
        shaft.castShadow = shaft.receiveShadow = true;
        arena.add(shaft);
        B.box(new V3(3.9, 0.7, 3.9), CF(pos.clone().add(new V3(0, 2.95 + h, 0))), dark);
      });
    });
    for (let i = 1; i <= 18; i++) {
      const x = rng.NextNumber(-60, 60), z = rng.NextNumber(-100, 60);
      if (Math.abs(x) > 6) {
        const s = rng.NextNumber(1.2, 3.4);
        const m = new THREE.Mesh(ROCK_MESHES[rng.NextInteger(1, ROCK_MESHES.length) - 1], rockMat);
        m.scale.set(rng.NextNumber(1.6, 2.4) * s, rng.NextNumber(1, 1.6) * s, rng.NextNumber(1.6, 2.4) * s);
        m.position.set(x, 0.35 * s, z);
        m.rotation.y = rng.NextNumber(0, 6.28);
        m.castShadow = m.receiveShadow = true;
        arena.add(m);
      }
    }
    const mesh = new THREE.Mesh(B.geometry(), staticMat);
    mesh.receiveShadow = true; mesh.castShadow = true;
    arena.add(mesh);
    // Nebel-Volumen + Staub
    arenaEmitters.push(new Emitter(host('box', new V3(0, 1.2, -15), new V3(160, 1, 170)), 'wisp', {
      Rate: 12, Lifetime: NR(10, 14), Speed: NR(0.2, 0.7), SpreadAngle: [180, 10],
      Size: ns([[0, 10, 3], [1, 18, 4]]), Transparency: ns([[0, 1], [0.25, 0.86, 0.04], [0.75, 0.88, 0.04], [1, 1]]),
      Color: cs([[0, rgb(60, 62, 95)], [1, rgb(30, 30, 50)]]), LightEmission: 0, LightInfluence: 1, Rotation: NR(0, 360), RotSpeed: NR(-6, 6),
    }));
    arenaEmitters.push(new Emitter(host('box', new V3(0, 9, -15), new V3(120, 18, 140)), 'glow', {
      Rate: 50, Lifetime: NR(8, 12), Speed: NR(0.1, 0.5), SpreadAngle: [180, 180],
      Size: ns([[0, 0.06, 0.03], [1, 0.09, 0.04]]), Transparency: ns([[0, 1], [0.2, 0.4], [0.8, 0.5], [1, 1]]),
      Color: cs([[0, rgb(200, 215, 255)], [1, rgb(140, 150, 200)]]), LightEmission: 0.4, LightInfluence: 1,
    }));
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
  function forceFieldMat(color, tex = TEX.plasma) {
    return new THREE.ShaderMaterial({
      uniforms: { tex: { value: tex }, color: { value: lin(color) }, opacity: { value: 0 }, time: { value: 0 } },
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

  /* =========================================================
     FX-EMITTER, POOLS
     ========================================================= */
  const Q0 = new THREE.Quaternion();
  const host = (kind, pos, size = new V3(), quat = Q0) => ({ kind, pos, size, quat });
  let FX = {}, fxHost, particleR, ribbonR;

  function buildFXEmitters() {
    fxHost = host('point', new V3());
    FX.streaks = new Emitter(fxHost, 'streak', {
      Rate: 0, Lifetime: NR(0.35, 0.8), Speed: NR(25, 60), SpreadAngle: [180, 180], Drag: 3.2, Acceleration: new V3(0, -30, 0), Orientation: 'VelocityParallel',
      Size: ns([[0, 0.35, 0.1], [1, 0]]), Color: cs([[0, WHITE], [0.4, CFG.Ice], [1, CFG.Cyan]]),
      Transparency: ns([[0, 0], [0.8, 0.2], [1, 1]]), LightEmission: 1, LightInfluence: 0, Brightness: 5, ZOffset: 1,
    });
    FX.flare = new Emitter(fxHost, 'star', {
      Rate: 0, Lifetime: NR(0.25, 0.35), Speed: NR(0), Size: ns([[0, 6], [1, 18]]), Transparency: ns([[0, 0], [1, 1]]), Color: cs([[0, WHITE], [1, CFG.Ice]]),
      LightEmission: 1, LightInfluence: 0, Brightness: 6, ZOffset: 2, Rotation: NR(0, 360),
    });
    FX.shockAir = new Emitter(fxHost, 'ring', {
      Rate: 0, Lifetime: NR(0.55), Speed: NR(0), Size: ns([[0, 1], [1, 40]]), Transparency: ns([[0, 0], [1, 1]]), Color: cs([[0, WHITE], [1, CFG.Cyan]]),
      LightEmission: 1, LightInfluence: 0, Brightness: 4, Rotation: NR(0, 360),
    });
    FX.shockGround = new Emitter(fxHost, 'ring', {
      Rate: 0, Lifetime: NR(0.8), Speed: NR(0.01), EmissionDirection: 'Top', Orientation: 'VelocityPerpendicular', Size: ns([[0, 2], [1, 60]]),
      Transparency: ns([[0, 0], [0.6, 0.55], [1, 1]]), Color: cs([[0, WHITE], [1, CFG.Ice]]), LightEmission: 1, LightInfluence: 0, Brightness: 3, Rotation: NR(0, 360),
    });
    FX.tendrils = new Emitter(fxHost, 'erode', {
      Rate: 0, Lifetime: NR(0.9, 1.6), Speed: NR(3, 9), EmissionDirection: 'Top', SpreadAngle: [35, 35], Acceleration: new V3(0, 6, 0), Drag: 1.2,
      Size: ns([[0, 1.2, 0.4], [1, 4.5, 1]]), Transparency: ns([[0, 0.1], [1, 0.3]]), Color: cs([[0, rgb(6, 6, 14)], [1, [0, 0, 0]]]),
      LightEmission: 0, LightInfluence: 0.2, Rotation: NR(0, 360), RotSpeed: NR(-80, 80), Flipbook: true,
    });
    FX.motesUp = new Emitter(fxHost, 'dot', {
      Rate: 0, Lifetime: NR(1, 2), Speed: NR(2, 8), EmissionDirection: 'Top', SpreadAngle: [50, 50], Acceleration: new V3(0, 3, 0),
      Size: ns([[0, 0.18, 0.08], [1, 0]]), Color: cs([[0, WHITE], [1, CFG.Cyan]]), Transparency: ns([[0, 0], [1, 1]]), LightEmission: 1, LightInfluence: 0, Brightness: 3,
    });
  }
  const fxAt = (pos, name, n) => { fxHost.pos.copy(pos); FX[name].Emit(n); };

  // Glas-Distortion-Kugeln (Pool 4)
  const glassPool = [];
  function newGlassBall() {
    const m = new THREE.Mesh(new THREE.SphereGeometry(0.5, 48, 32), glassMat(rgb(210, 225, 255)));
    m.renderOrder = 5; m.visible = false; scene.add(m);
    return m;
  }
  function distortionSphere(pos, from, to, dur) {
    const m = glassPool.pop() || newGlassBall();
    m.visible = true;
    animate(dur, a => {
      m.scale.setScalar(lerp(from, to, easeOutCubic(a)));
      m.position.copy(pos);
      m.material.opacity = 1 - lerp(0.3, 1, a ** 0.8);
      m.material.thickness = m.scale.x * 0.35;
    }, () => { m.visible = false; glassPool.push(m); });
  }

  // Glas-Splitter (Pool 90)
  const shardPool = [];
  function newShard() {
    const glass = new THREE.MeshPhysicalMaterial({ color: lin(rgb(10, 12, 24)), roughness: 0.06, metalness: 0.4, clearcoat: 1, clearcoatRoughness: 0.05, transparent: true, opacity: 0 });
    const neon = new THREE.MeshBasicMaterial({ color: lin(CFG.Ice).multiplyScalar(NEON_GAIN), transparent: true, opacity: 0 });
    const m = new THREE.Mesh(SHARD_MESHES[Math.floor(Math.random() * SHARD_MESHES.length)], glass);
    m.userData = { glass, neon };
    m.visible = false; m.renderOrder = 4;
    scene.add(m);
    return m;
  }
  const releaseShard = s => { s.visible = false; s.material = s.userData.glass; shardPool.push(s); };

  /* =========================================================
     THE DOMAIN
     ========================================================= */
  const D = { center: new V3(), radius: 0, inner: 0 };
  function buildDomain() {
    // 1) Sternenfeld-Kuppel (nach innen gerichtet), SmoothPlastic weiss
    D.sky = new THREE.Mesh(buildSphere(48, 28, dir => dir.clone(), true),
      new THREE.MeshStandardMaterial({ map: TEX.starfield, roughness: 0.6, metalness: 0 }));
    D.sky.receiveShadow = true;
    // 2) Nebel-Huellen (ForceField, Textur = Nebel)
    D.nebula = new THREE.Mesh(buildSphere(40, 24, dir => dir.clone(), true), forceFieldMat(rgb(110, 120, 255), TEX.nebula));
    D.nebula2 = new THREE.Mesh(buildSphere(40, 24, dir => dir.clone(), true), forceFieldMat(rgb(190, 110, 255), TEX.nebula));
    D.nebula.renderOrder = 1; D.nebula2.renderOrder = 1.1;
    // 3) Aussen: schwarze Kugel + ForceField-Schimmer + Highlight (weisser Fresnel-Rand)
    D.outer = new THREE.Mesh(new THREE.SphereGeometry(0.5, 96, 64), new THREE.MeshStandardMaterial({ color: lin(rgb(1, 1, 4)), roughness: 0.35, metalness: 0, shadowSide: THREE.FrontSide }));
    D.outer.castShadow = true; D.outer.receiveShadow = true;
    D.outerFF = new THREE.Mesh(new THREE.SphereGeometry(0.5, 96, 64), forceFieldMat(rgb(170, 200, 255), TEX.plasma));
    D.outerFF.material.uniforms.opacity.value = 0.8;
    D.outerFF.renderOrder = 3;
    D.outerRim = new THREE.Mesh(new THREE.SphereGeometry(0.5, 96, 64), highlightSphereMat());
    D.outerRim.renderOrder = 4;
    lin(CFG.DeepBlue, D.outerRim.material.uniforms.fill.value); D.outerRim.material.uniforms.fillA.value = 0.1;
    lin(WHITE, D.outerRim.material.uniforms.outline.value); D.outerRim.material.uniforms.outA.value = 1;
    D.outerRim.visible = false;
    D.outerLight = PointLight(CFG.Ice, 0, 60, false);
    // 4) Spiegelboden (Glass, Reflectance 0.45) + Boden-/Horizont-SurfaceGuis
    D.floor = new THREE.Mesh(new THREE.BoxGeometry(1, 1, 1), new THREE.MeshStandardMaterial({ color: lin(rgb(4, 6, 14)), roughness: 0.08, metalness: 0.45, transparent: true, opacity: 0.95 }));
    D.floor.receiveShadow = true;
    D.floorImg = surfacePlane(TEX.voidFloor, rgb(190, 215, 255), 1.4, false, 0);
    D.horizonImg = surfacePlane(TEX.horizon, WHITE, 4, false, 1);
    D.inkImg = surfacePlane(TEX.ink, WHITE, 1, false, 2);
    // 5) Galaxien
    D.galaxy = surfacePlane(TEX.galaxy, WHITE, 3, false, 0);
    D.galaxy2 = surfacePlane(TEX.galaxy, rgb(200, 170, 255), 2.2, false, 0);
    for (const k of ['galaxy', 'galaxy2']) { D[k].material.polygonOffset = false; D[k].material.side = THREE.DoubleSide; D[k].material.fog = false; }
    for (const k of ['sky', 'nebula', 'nebula2', 'outer', 'outerFF', 'outerRim', 'floor', 'floorImg', 'horizonImg', 'inkImg', 'galaxy', 'galaxy2']) { D[k].position.copy(PARK); scene.add(D[k]); }
    D.floorImg.material.opacity = 0; D.horizonImg.material.opacity = 0; D.inkImg.material.opacity = 0;
    // 6) Partikel-Volumen
    D.shell = host('ball', PARK.clone(), new V3(1, 1, 1));
    D.stars = new Emitter(D.shell, 'dot', {
      Shape: 'Sphere', ShapeStyle: 'Volume', ShapeInOut: 'Outward', Rate: 0, Lifetime: NR(40), Speed: NR(0, 0.3), Size: ns([[0, 0.35, 0.25], [1, 0.35, 0.25]]),
      Transparency: ns([[0, 1], [0.02, 0.1, 0.1], [0.98, 0.1, 0.1], [1, 1]]), Color: cs([[0, WHITE], [0.5, CFG.Ice], [1, rgb(220, 200, 255)]]),
      LightEmission: 1, LightInfluence: 0, Brightness: 3,
    });
    D.bigStars = new Emitter(D.shell, 'star', {
      Shape: 'Sphere', ShapeStyle: 'Volume', Rate: 0, Lifetime: NR(40), Speed: NR(0), Size: ns([[0, 2.2, 1.2], [1, 2.2, 1.2]]),
      Transparency: ns([[0, 1], [0.02, 0.15, 0.1], [0.98, 0.15, 0.1], [1, 1]]), Rotation: NR(0, 360),
      Color: cs([[0, WHITE], [1, CFG.Ice]]), LightEmission: 1, LightInfluence: 0, Brightness: 4,
    });
    D.clouds = new Emitter(D.shell, 'wisp', {
      Shape: 'Sphere', ShapeStyle: 'Surface', Rate: 0, Lifetime: NR(40), Speed: NR(0, 0.5), Size: ns([[0, 45, 18], [1, 55, 20]]),
      Rotation: NR(0, 360), RotSpeed: NR(-2, 2), Transparency: ns([[0, 1], [0.03, 0.72, 0.1], [0.97, 0.72, 0.1], [1, 1]]),
      Color: cs([[0, rgb(70, 110, 255)], [0.5, rgb(150, 90, 255)], [1, rgb(60, 200, 255)]]), LightEmission: 1, LightInfluence: 0, Brightness: 1.4, ZOffset: -5,
    });
    D.streams = new Emitter(D.shell, 'streak', {
      Shape: 'Sphere', ShapeStyle: 'Surface', ShapeInOut: 'Inward', Rate: 0, Lifetime: NR(0.6, 1.1), Speed: NR(90, 160), Orientation: 'VelocityParallel',
      Size: ns([[0, 0.4, 0.2], [0.5, 1.6, 0.6], [1, 0]]), Squash: ns([[0, 2.5], [1, 2.5]]), Transparency: ns([[0, 1], [0.2, 0.15], [0.85, 0.3], [1, 1]]),
      Color: cs([[0, CFG.Cyan], [0.5, WHITE], [1, CFG.Violet]]), LightEmission: 1, LightInfluence: 0, Brightness: 4,
    });
    D.nearVol = host('ball', PARK.clone(), new V3(40, 40, 40));
    D.nearMotes = new Emitter(D.nearVol, 'dot', {
      Shape: 'Sphere', ShapeStyle: 'Volume', Rate: 0, Lifetime: NR(3, 6), Speed: NR(0.2, 1.2), SpreadAngle: [180, 180],
      Size: ns([[0, 0.12, 0.06], [1, 0.06]]), Transparency: ns([[0, 1], [0.2, 0], [0.8, 0.1], [1, 1]]), Color: cs([[0, WHITE], [1, CFG.Ice]]),
      LightEmission: 1, LightInfluence: 0, Brightness: 3,
    });
    D.nearGlyphs = new Emitter(D.nearVol, 'ring', {
      Shape: 'Sphere', ShapeStyle: 'Volume', Rate: 0, Lifetime: NR(1.5, 2.5), Speed: NR(0.5, 2), Rotation: NR(0, 360),
      Size: ns([[0, 0.4], [1, 2.4]]), Transparency: ns([[0, 1], [0.2, 0.4], [1, 1]]), Color: cs([[0, CFG.Ice], [1, CFG.Violet]]),
      LightEmission: 1, LightInfluence: 0, Brightness: 2,
    });
    // 7) Lichtstrahlen vom Zentrum in die Unendlichkeit
    D.rays = [];
    for (let i = 1; i <= 14; i++) {
      const ray = { pos: PARK.clone(), dir: randUnit(), spin: (Math.random() - 0.5) * 0.2 };
      ray.beam = new Beam({
        a0: () => [D.shell.pos.clone(), new V3(1, 0, 0)], a1: () => [ray.pos.clone(), new V3(1, 0, 0)],
        Enabled: false, Segments: 2, Width0: 0.5, Width1: 10, TextureLength: 1, TextureSpeed: i % 2 === 0 ? 0.6 : -0.4,
        Color: cs([[0, WHITE], [0.4, CFG.Ice], [1, CFG.Violet]]), Transparency: ns([[0, 0.55], [0.5, 0.82], [1, 1]]), Brightness: 2,
      });
      D.rays.push(ray);
    }
    D.coreLight = PointLight(CFG.Ice, 0, 40, true);
    domainHide();
    addUpdater(dt => { domainUpdate(dt); return true; });
  }
  const placeAt = (m, pos) => m.position.copy(pos);
  function domainSetRadius(r) {
    D.radius = r;
    const c = D.center;
    D.sky.scale.setScalar(Math.max(0.2, r * 2) / 2); placeAt(D.sky, c);
    D.outer.scale.setScalar(Math.max(0.2, r * 1.99)); placeAt(D.outer, c);
    D.outerFF.scale.setScalar(Math.max(0.2, r * 2.02)); placeAt(D.outerFF, c);
    D.outerFF.rotation.set(camT * 0.3, camT * 0.5, 0);
    D.outerRim.scale.setScalar(Math.max(0.2, r * 2.02) * 1.002); placeAt(D.outerRim, c);
    D.outerLight.position.copy(c);
    D.shell.size.setScalar(Math.max(0.2, r * 1.9)); D.shell.pos.copy(c);
    if (D.inner > 0) {
      const fy = FLOOR_Y + 0.05;
      D.floor.scale.set(r * 2, 0.2, r * 2);
      D.floor.position.set(c.x, fy - 0.1, c.z);
      for (const k of ['floorImg', 'horizonImg']) { D[k].scale.set(r * 2, 1, r * 2); D[k].position.set(c.x, fy, c.z); }
    }
  }
  const _m = new THREE.Matrix4(), _q = new THREE.Quaternion(), UPV = new V3(0, 1, 0);
  function orientGalaxy(m, gpos, c, spin) {
    _m.lookAt(gpos, c, UPV);
    m.quaternion.setFromRotationMatrix(_m)
      .multiply(_q.setFromEuler(new THREE.Euler(-Math.PI / 2, 0, 0)))
      .multiply(_q.setFromEuler(new THREE.Euler(0, spin, 0)));
    m.position.copy(gpos);
  }
  function domainUpdate(dt) {
    const inside = D.inner, r = D.radius, c = D.center;
    if (r <= 0) return;
    domainSetRadius(r);
    D.nebula.scale.setScalar(r * 1.92 / 2); placeAt(D.nebula, c);
    D.nebula.rotation.set(camT * 0.02, camT * 0.035, 0);
    D.nebula.material.uniforms.opacity.value = 0.75 * inside;
    D.nebula2.scale.setScalar(r * 1.8 / 2); placeAt(D.nebula2, c);
    D.nebula2.rotation.set(-camT * 0.03, -camT * 0.02, camT * 0.01);
    D.nebula2.material.uniforms.opacity.value = 0.55 * inside;
    if (inside > 0) {
      D.galaxy.scale.set(70, 1, 70);
      orientGalaxy(D.galaxy, c.clone().addScaledVector(new V3(-0.35, 0.55, -0.75).normalize(), r * 0.85), c, camT * 0.05);
      D.galaxy.material.opacity = inside;
      D.galaxy2.scale.set(36, 1, 36);
      orientGalaxy(D.galaxy2, c.clone().addScaledVector(new V3(0.7, 0.35, 0.5).normalize(), r * 0.88), c, -camT * 0.08);
      D.galaxy2.material.opacity = 0.9 * inside;
      D.floorImg.material.opacity = inside;
      D.horizonImg.material.opacity = inside;
      for (const ray of D.rays) {
        ray.dir.applyAxisAngle(UPV, ray.spin * dt);
        ray.pos.copy(c).addScaledVector(ray.dir, r * 0.95);
        ray.beam.Enabled = inside > 0.3;
      }
      D.nearVol.pos.copy(rig.root.p);
      setBright(D.coreLight, 1.5 * inside);
      D.coreLight.position.copy(c);
    } else {
      placeAt(D.galaxy, PARK); placeAt(D.galaxy2, PARK);
      for (const ray of D.rays) ray.beam.Enabled = false;
      setBright(D.coreLight, 0);
    }
  }
  function domainSetInside(on) {
    D.inner = on ? 1 : 0;
    if (on) {
      D.stars.Emit(900); D.bigStars.Emit(60); D.clouds.Emit(26);
      D.streams.Rate = 140; D.nearMotes.Rate = 60; D.nearGlyphs.Rate = 4;
    } else {
      D.stars.Clear(); D.bigStars.Clear(); D.clouds.Clear();
      D.streams.Rate = 0; D.streams.Clear();
      D.nearMotes.Rate = 0; D.nearGlyphs.Rate = 0;
      placeAt(D.floor, PARK); placeAt(D.floorImg, PARK); placeAt(D.horizonImg, PARK);
    }
  }
  function domainHide() {
    domainSetInside(false);
    D.radius = 0;
    for (const k of ['sky', 'nebula', 'nebula2', 'outer', 'outerFF', 'outerRim', 'galaxy', 'galaxy2']) placeAt(D[k], PARK);
    D.shell.pos.copy(PARK); D.nearVol.pos.copy(PARK);
    D.outerRim.visible = false;
    setBright(D.outerLight, 0);
    for (const ray of D.rays) ray.beam.Enabled = false;
    setBright(D.coreLight, 0);
  }

  /* =========================================================
     CHARACTER (R15 Blocky, Ellbogen + Nacken) + Highlight
     ========================================================= */
  const rig = {};
  function buildCharacter() {
    const yellow = rgb(245, 205, 48), blue = rgb(13, 105, 172), green = rgb(164, 189, 71);
    const plastic = c => new THREE.MeshStandardMaterial({ color: lin(c), roughness: 0.55, metalness: 0 });
    const olMat = outlineMat();
    const part = (parent, size, pos, color, geo) => {
      const g = geo || new THREE.BoxGeometry(size.x, size.y, size.z);
      const m = new THREE.Mesh(g, plastic(color));
      m.position.copy(pos); m.castShadow = true; m.receiveShadow = true;
      parent.add(m);
      const og = g.clone();
      const P = og.attributes.position, N = og.attributes.normal;
      for (let i = 0; i < P.count; i++) { const v = new V3(P.getX(i) / size.x, P.getY(i) / size.y, P.getZ(i) / size.z).normalize(); N.setXYZ(i, v.x, v.y, v.z); }
      const o = new THREE.Mesh(og, olMat);
      o.renderOrder = 6;
      m.add(o);
      return m;
    };
    const root = new THREE.Group();
    scene.add(root);
    rig.root = { obj: root, p: new V3(0, FLOOR_Y + 3, 35), yaw: 0 };
    part(root, new V3(2, 0.4, 1), new V3(0, -0.8, 0), blue);
    const waist = new THREE.Group(); waist.position.set(0, -0.6, 0); root.add(waist);
    part(waist, new V3(2, 1.6, 1), new V3(0, 0.8, 0), blue);
    // Nacken -> Kopf
    const neck = new THREE.Group(); neck.position.set(0, 1.6, 0); waist.add(neck);
    const prof = [];
    const hr = 0.6, hh = 0.6, rr = 0.18;
    prof.push(new THREE.Vector2(0, -hh));
    for (let i = 0; i <= 6; i++) { const a = -Math.PI / 2 + i / 6 * Math.PI / 2; prof.push(new THREE.Vector2(hr - rr + Math.cos(a) * rr, -hh + rr + Math.sin(a) * rr)); }
    for (let i = 0; i <= 6; i++) { const a = i / 6 * Math.PI / 2; prof.push(new THREE.Vector2(hr - rr + Math.cos(a) * rr, hh - rr + Math.sin(a) * rr)); }
    prof.push(new THREE.Vector2(0, hh));
    const head = part(neck, new V3(1.2, 1.2, 1.2), new V3(0, 0.6, 0), yellow, new THREE.LatheGeometry(prof, 32));
    const fc = document.createElement('canvas'); fc.width = 256; fc.height = 128;
    const fx = fc.getContext('2d');
    fx.fillStyle = '#111';
    fx.beginPath(); fx.ellipse(98, 46, 9, 15, 0, 0, Math.PI * 2); fx.fill();
    fx.beginPath(); fx.ellipse(158, 46, 9, 15, 0, 0, Math.PI * 2); fx.fill();
    fx.strokeStyle = '#111'; fx.lineWidth = 7; fx.lineCap = 'round';
    fx.beginPath(); fx.arc(128, 58, 34, Math.PI * 0.2, Math.PI * 0.8); fx.stroke();
    const ft = new THREE.CanvasTexture(fc); ft.colorSpace = THREE.SRGBColorSpace;
    const face = new THREE.Mesh(new THREE.CylinderGeometry(0.605, 0.605, 0.9, 24, 1, true, Math.PI - 1.1, 2.2),
      new THREE.MeshStandardMaterial({ map: ft, transparent: true, roughness: 0.6, polygonOffset: true, polygonOffsetFactor: -2 }));
    head.add(face);
    // Arme: Schulter -> UpperArm, Ellbogen -> LowerArm + Hand
    const arm = side => {
      const piv = new THREE.Group(); piv.position.set(side, 1.36, 0); waist.add(piv);
      part(piv, new V3(1, 1.2, 1), new V3(0.5 * side, -0.39, 0), yellow);
      const elbow = new THREE.Group(); elbow.position.set(0.5 * side, -0.99, 0); piv.add(elbow);
      part(elbow, new V3(1, 0.5, 1), new V3(0, -0.25, 0), yellow);
      const hand = part(elbow, new V3(1, 0.3, 1), new V3(0, -0.65, 0), yellow);
      return { piv, elbow, hand };
    };
    rig.rArm = arm(1); rig.lArm = arm(-1);
    for (const side of [1, -1]) {
      part(root, new V3(1, 1.2, 1), new V3(0.5 * side, -1.6, 0), green);
      part(root, new V3(1, 0.6, 1), new V3(0.5 * side, -2.5, 0), green);
      part(root, new V3(1, 0.2, 1), new V3(0.5 * side, -2.9, 0), green);
    }
    rig.waist = waist; rig.neck = neck; rig.head = head;
    rig.joints = { r: new THREE.Quaternion(), rE: new THREE.Quaternion(), l: new THREE.Quaternion(), lE: new THREE.Quaternion(), w: new THREE.Quaternion(), n: new THREE.Quaternion() };
    rig.idleT = 0;
    rig.highlight = { OutlineColor: rgb(150, 170, 255), OutlineTransparency: 0.75, mat: olMat };
  }
  const POSES = {
    sign: { r: [58, 0, -22], rE: [108, 0, 0], l: [8, 0, -10], lE: [12, 0, 0], w: [0, -12, 0], n: [-6, 0, 0] },
    open: { r: [40, 0, 28], rE: [25, 0, 0], l: [40, 0, -28], lE: [25, 0, 0], w: [6, 0, 0], n: [10, 0, 0] },
    rest: {},
  };
  const qE = a => new THREE.Quaternion().setFromEuler(new THREE.Euler(rad(a[0]), rad(a[1]), rad(a[2]), 'XYZ'));
  function setPose(name, dur) {
    const pose = POSES[name];
    const list = Object.keys(rig.joints).map(k => ({ k, from: rig.joints[k].clone(), to: pose[k] ? qE(pose[k]) : new THREE.Quaternion() }));
    animate(dur, a => {
      const e = easeOutCubic(a);
      for (const it of list) rig.joints[it.k].slerpQuaternions(it.from, it.to, e);
    });
  }
  function updateRig(rawDt) {
    const R = rig.root;
    R.obj.position.copy(R.p);
    R.obj.rotation.set(0, R.yaw, 0);
    if (T.timeScale >= 1) rig.idleT += rawDt;
    const br = Math.sin(rig.idleT * 1.6);
    const idle = new THREE.Quaternion().setFromEuler(new THREE.Euler(0, 0, rad(2.5 * br)));
    const idleL = new THREE.Quaternion().setFromEuler(new THREE.Euler(0, 0, rad(-2.5 * br)));
    rig.rArm.piv.quaternion.copy(rig.joints.r).multiply(idle);
    rig.lArm.piv.quaternion.copy(rig.joints.l).multiply(idleL);
    rig.rArm.elbow.quaternion.copy(rig.joints.rE);
    rig.lArm.elbow.quaternion.copy(rig.joints.lE);
    rig.waist.quaternion.copy(rig.joints.w);
    rig.neck.quaternion.copy(rig.joints.n);
    rig.waist.position.y = -0.6 + 0.02 * br;
    R.obj.updateMatrixWorld(true);
    const h = rig.highlight;
    h.mat.uniforms.res.value.set(W, H);
    lin(h.OutlineColor, h.mat.uniforms.color.value);
    h.mat.uniforms.alpha.value = 1 - h.OutlineTransparency;
  }

  /* =========================================================
     KAMERA (Standard-3rd-Person, Cinematic-Shots, VOID_Camera)
     ========================================================= */
  const cam = { yaw: 0, pitch: rad(-17), dist: 12.5, zoom: 1 };
  let trauma = 0, fovBase = 0, fovKick = 0, fovTarget = 0, speedIntensity = 0, camT = 0;
  let cineFn = null;
  const addShake = a => { trauma = Math.min(1, trauma + a); };
  function updateCamera(dt) {
    camT += dt;
    if (cineFn) {
      const [pos, look] = cineFn(dt);
      camera.position.copy(pos);
      camera.up.set(0, 1, 0);
      camera.lookAt(look);
    } else {
      const focus = rig.root.p.clone().add(new V3(0, 1.5, 0));
      const look = new V3(-Math.sin(cam.yaw) * Math.cos(cam.pitch), Math.sin(cam.pitch), -Math.cos(cam.yaw) * Math.cos(cam.pitch));
      camera.position.copy(focus).addScaledVector(look, -cam.dist * cam.zoom);
      camera.up.set(0, 1, 0);
      camera.lookAt(focus);
    }
    fovKick *= Math.exp(-dt * 5.5);
    fovBase += (fovTarget - fovBase) * (1 - Math.exp(-dt * 4));
    camera.fov = CFG.BaseFOV + fovBase + fovKick;
    camera.updateProjectionMatrix();
    trauma = Math.max(0, trauma - dt * 1.4);
    const s = trauma * trauma;
    if (s > 0.0005) {
      const f = 24;
      camera.translateX(noise(camT * f, 0.3, 1.7) * s); camera.translateY(noise(camT * f, 5.1, 2.3) * s);
      camera.rotateX(noise(camT * f, 13.3, 6.6) * rad(2.2) * s);
      camera.rotateZ(noise(camT * f, 9.7, 4.1) * rad(4.5) * s);
    }
    camera.updateMatrixWorld();
    post.dof.FocusDistance = camera.position.distanceTo(rig.root.p);
  }
  // CFrame-Anker: Position + Blickrichtung (yaw)
  const cfMul = (a, off) => off.clone().applyAxisAngle(UPV, a.yaw).add(a.p);
  function shot(anchorFn, fromOff, toOff, lookOff, dur, ease = easeInOutCubic) {
    let t = 0;
    return dt => {
      t += dt;
      const a = ease(clamp(t / dur, 0, 1));
      const anc = anchorFn();
      return [cfMul(anc, fromOff.clone().lerp(toOff, a)), cfMul(anc, lookOff)];
    };
  }
  const releaseCamera = () => { cineFn = null; };

  /* =========================================================
     SCREEN OVERLAY (Vignette, Grain, Chroma, Speedlines, Flash, Black, Titelkarte)
     ========================================================= */
  const gui = {
    vignetteGT: 0.15,
    flash: { T: 1 }, black: { T: 1 },
    caRed: { T: 1, x: 0 }, caCyan: { T: 1, x: 0 },
    title: { GT: 1, scale: 1.15 },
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
    tween(gui.caRed, 0.4, { T: 1, x: 0 });
    tween(gui.caCyan, 0.4, { T: 1, x: 0 });
  }
  const css = (c, a = 1) => `rgba(${Math.round(c[0] * 255)},${Math.round(c[1] * 255)},${Math.round(c[2] * 255)},${a})`;
  const TITLE = [
    { text: CFG.TitleKanji, font: '700 %px "Gotham", "Hiragino Sans", "Noto Sans JP", "Yu Gothic", system-ui, sans-serif', size: 26, y: 0.4, transp: 0.15 },
    { text: CFG.TitleSmall, font: '500 %px "Gotham", "Montserrat", system-ui, -apple-system, sans-serif', size: 18, y: 0.455, transp: 0.1 },
    { text: CFG.TitleBig, font: '400 %px "EB Garamond", Garamond, "Cormorant Garamond", "Times New Roman", serif', size: 64, y: 0.53, transp: 0 },
  ];
  function drawTitle(W, H, dpr) {
    const g = 1 - gui.title.GT;
    if (g <= 0.001) return;
    const vw = W / dpr;
    const gs = Math.min(1, vw / 720) * dpr; // GUI-Pixel -> Canvas (kleine Buehne = kleinerer "Bildschirm")
    octx.save();
    octx.scale(gui.title.scale, gui.title.scale); // UIScale um AnchorPoint (0,0)
    const grad = octx.createLinearGradient(0, 0, W, 0);
    grad.addColorStop(0, css(CFG.Ice)); grad.addColorStop(0.5, '#fff'); grad.addColorStop(1, css(CFG.Violet));
    octx.textAlign = 'center'; octx.textBaseline = 'middle';
    for (const t of TITLE) {
      octx.font = t.font.replace('%', String(Math.round(t.size * gs)));
      const a = g * (1 - t.transp);
      octx.globalAlpha = a * 0.4;
      octx.strokeStyle = css(CFG.Cyan); octx.lineWidth = 2 * gs; octx.lineJoin = 'round';
      octx.strokeText(t.text, W / 2, t.y * H);
      octx.globalAlpha = a;
      octx.fillStyle = grad;
      octx.fillText(t.text, W / 2, t.y * H);
    }
    octx.globalAlpha = g;
    octx.fillStyle = '#fff';
    octx.fillRect(W / 2 - 0.16 * W, 0.6 * H - 0.5 * gs, 0.32 * W, Math.max(1, gs));
    octx.restore();
  }
  let grainPat = null;
  function drawOverlay() {
    const W = ovCanvas.width, H = ovCanvas.height, dpr = W / Math.max(1, ovCanvas.clientWidth);
    octx.setTransform(1, 0, 0, 1, 0, 0);
    octx.clearRect(0, 0, W, H);
    if (IMG) {
      octx.globalAlpha = 1 - gui.vignetteGT;
      octx.drawImage(IMG.vignette, 0, 0, W, H);
      if (!grainPat) grainPat = octx.createPattern(IMG.grain, 'repeat');
      for (const [tile, tr, j] of [[128, 0.955, 60], [96, 0.965, 48]]) {
        octx.save();
        octx.globalAlpha = 1 - tr;
        const sc = tile / 128 * dpr;
        octx.translate(-0.1 * W + Math.round((Math.random() * 2 - 1) * j) * dpr, -0.1 * H + Math.round((Math.random() * 2 - 1) * j) * dpr);
        octx.scale(sc, sc);
        octx.fillStyle = grainPat;
        octx.fillRect(0, 0, W * 1.2 / sc, H * 1.2 / sc);
        octx.restore();
      }
      for (const [l, img] of [[gui.caRed, tinted.red], [gui.caCyan, tinted.cyan]]) {
        if (l.T >= 0.999) continue;
        octx.globalAlpha = 1 - l.T;
        octx.drawImage(img, -0.03 * W + l.x * dpr, -0.03 * H, 1.06 * W, 1.06 * H);
      }
      octx.globalAlpha = 1;
      for (const fr of gui.lines) {
        if (!fr.vis) continue;
        octx.save();
        octx.translate(fr.x * dpr, fr.y * dpr);
        octx.rotate(rad(fr.rot));
        const w = fr.w * dpr, h = fr.h * dpr;
        const gr = octx.createLinearGradient(0, -h / 2, 0, h / 2);
        const a = 1 - fr.T;
        gr.addColorStop(0, 'rgba(225,240,255,0)'); gr.addColorStop(0.4, `rgba(225,240,255,${a})`); gr.addColorStop(1, 'rgba(225,240,255,0)');
        octx.fillStyle = gr;
        octx.fillRect(-w / 2, -h / 2, w, h);
        octx.restore();
      }
      if (gui.flash.T < 0.999) { octx.globalAlpha = 1 - gui.flash.T; octx.fillStyle = 'rgb(245,248,255)'; octx.fillRect(0, 0, W, H); }
      if (gui.black.T < 0.999) { octx.globalAlpha = 1 - gui.black.T; octx.fillStyle = '#000'; octx.fillRect(0, 0, W, H); }
      octx.globalAlpha = 1;
      drawTitle(W, H, dpr);
    }
    if (S.loadAlpha > 0.001) {
      octx.globalAlpha = S.loadAlpha;
      octx.fillStyle = 'rgb(2,3,8)'; octx.fillRect(0, 0, W, H);
      octx.fillStyle = 'rgb(190,215,255)';
      octx.font = `500 ${Math.round(13 * dpr)}px system-ui, -apple-system, sans-serif`;
      octx.textAlign = 'center'; octx.textBaseline = 'middle';
      octx.fillText(S.loadText, W / 2, H / 2);
    }
    octx.globalAlpha = 1;
  }
  function updateSpeedLines() {
    const vw = ovCanvas.clientWidth, vh = ovCanvas.clientHeight;
    for (const fr of gui.lines) {
      if (speedIntensity > 0.02 && Math.random() < 0.5) {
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
  function impactFrame(dur, strength = 1, invert = false) {
    gui.flash.T = 1 - 0.9 * strength;
    tween(gui.flash, 0.25, { T: 1 });
    post.flash.Brightness = 0.45 * strength; post.flash.Contrast = (invert ? -0.8 : 0.6) * strength; post.flash.Saturation = -0.7 * strength;
    tween(post.flash, 0.45, { Brightness: 0, Contrast: 0, Saturation: 0 });
    post.bloom.Intensity = currentMood.bloom + 2 * strength;
    post.bloom.Size = 56;
    tween(post.bloom, 0.5, { Intensity: currentMood.bloom, Size: 40 });
    chroma(strength);
    if (dur && dur > 0) hitstop(dur);
  }

  /* ---------------- Rim-Licht (SpotLight hinter dem Charakter) ---------------- */
  const rimProps = { Brightness: 2, Color: rgb(150, 170, 255) };
  let rimLight, rimTarget;
  function buildRim() {
    rimLight = new THREE.SpotLight(lin(rimProps.Color), 2 * LIGHT_K, 18, rad(40), 0.4, 1);
    rimLight.userData = { B: 2, color: rimProps.Color };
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

  /* =========================================================
     SHATTER
     ========================================================= */
  function shatter(center, count, radius) {
    for (let i = 0; i < count; i++) {
      const s = shardPool.pop() || newShard();
      const dir = randUnit();
      const pos = center.clone().addScaledVector(dir, radius * (0.7 + Math.random() * 0.4));
      const sz = 1.5 + Math.random() * 4;
      s.scale.set(sz, sz * 0.15, sz * (0.6 + Math.random() * 0.6));
      const glow = Math.random() < 0.3;
      s.material = glow ? s.userData.neon : s.userData.glass;
      const t0 = glow ? 0.2 : 0.05;
      s.material.opacity = 1 - t0;
      s.visible = true;
      const vel = dir.clone().multiplyScalar(20 + Math.random() * 40).add(new V3(0, Math.random() * 10, 0));
      const rot = new V3(Math.random() - 0.5, Math.random() - 0.5, Math.random() - 0.5).multiplyScalar(8);
      s.position.copy(pos);
      s.quaternion.setFromEuler(new THREE.Euler(Math.random() * 6, Math.random() * 6, Math.random() * 6, 'XYZ'));
      const life = 1.2 + Math.random() * 0.8;
      animate(life, (a, dt) => {
        vel.y -= 40 * dt;
        vel.multiplyScalar(Math.exp(-dt * 0.8));
        pos.addScaledVector(vel, dt);
        s.quaternion.multiply(_q.setFromEuler(new THREE.Euler(rot.x * dt, rot.y * dt, rot.z * dt, 'XYZ')));
        s.position.copy(pos);
        const k = Math.max(0.05, 1 - a * a);
        s.scale.set(sz * k, sz * 0.15 * k, sz * k);
        s.material.opacity = 1 - lerp(t0, 1, a * a);
      }, () => releaseShard(s));
    }
  }

  /* =========================================================
     THE CAST
     ========================================================= */
  async function cast() {
    if (S.active) { S.collapse = true; return; }
    if (!S.ready) return;
    S.active = true; S.collapse = false;
    const R = rig.root;
    const fwd = camera.getWorldDirection(new V3());
    let flat = new V3(fwd.x, 0, fwd.z);
    flat = flat.length() > 0.01 ? flat.normalize() : new V3(0, 0, -1);
    const rootPos = new V3(R.p.x, FLOOR_Y + 3, R.p.z);
    const yaw = Math.atan2(-flat.x, -flat.z);
    R.p.copy(rootPos); R.yaw = yaw;
    const baseCF = { p: rootPos.clone(), yaw };
    const anchor = () => baseCF;
    const hl = rig.highlight;
    const handPos = () => rig.rArm.hand.getWorldPosition(new V3());

    // 1. HANDZEICHEN
    setMood('sign', 0.8);
    vignetteTo(0, 0.6);
    fovTarget = -10;
    setPose('sign', 0.45);
    if (S.cine) cineFn = shot(anchor, new V3(1.8, 1.9, -6.5), new V3(1.1, 1.7, -4.2), new V3(0.3, 1.5, 0), 1.6);
    tween(hl, 0.8, { OutlineColor: [1, 1, 1], OutlineTransparency: 0.35 });
    tween(rimProps, 0.8, { Brightness: 4, Color: CFG.Ice });
    D.inkImg.position.set(rootPos.x, FLOOR_Y + 0.13, rootPos.z);
    D.inkImg.material.opacity = 1;
    let tAcc = 0;
    animate(1.6, (a, dt) => {
      const s = lerp(0.5, 46, easeOutCubic(a));
      D.inkImg.scale.set(s, 1, s);
      trauma = Math.max(trauma, 0.08 + 0.15 * a);
      tAcc += dt;
      if (tAcc > 0.06) {
        tAcc = 0;
        const ang = Math.random() * Math.PI * 2, rr = s * 0.5 * Math.random();
        fxAt(new V3(rootPos.x + Math.cos(ang) * rr, FLOOR_Y + 0.3, rootPos.z + Math.sin(ang) * rr), 'tendrils', 2);
      }
      if (Math.random() < 0.3) fxAt(handPos(), 'motesUp', 1);
    });
    await scaledWait(1.6);

    // 2. EXPANSION
    const C = rootPos.clone().add(new V3(0, -1, 0));
    D.center.copy(C);
    D.inner = 0;
    D.outerRim.visible = true;
    setBright(D.outerLight, 3);
    setPose('open', 0.4);
    impactFrame(0.08, 0.7, true);
    addShake(0.5);
    fovKick += 10;
    fxAt(C.clone().add(new V3(0, 1, 0)), 'flare', 2);
    fxAt(C.clone().add(new V3(0, 1, 0)), 'shockAir', 2);
    fxAt(new V3(C.x, FLOOR_Y + 0.2, C.z), 'shockGround', 1);
    speedIntensity = 0.8;
    tween(post.blur, 0.3, { Size: 6 });
    if (S.cine) cineFn = shot(anchor, new V3(0, 1.2, -14), new V3(0, 5, -34), new V3(0, 1.5, 0), CFG.ExpandTime, easeOutCubic);
    let switched = false, ringAcc = 0;
    const doSwitch = () => { switched = true; setArenaHidden(true); domainSetInside(true); D.outerRim.visible = false; };
    animate(CFG.ExpandTime, (a, dt) => {
      const r = lerp(0.8, R_MAX, easeInExpo(Math.min(1, a * 1.05)) * 0.92 + a * 0.08);
      D.radius = r;
      trauma = Math.max(trauma, 0.25 + 0.35 * a);
      ringAcc += dt;
      if (ringAcc > 0.22) { ringAcc = 0; distortionSphere(C, r * 1.9, r * 2.3, 0.35); }
      if (!switched && camera.position.distanceTo(C) < r * 0.98) doSwitch();
    });
    await scaledWait(CFG.ExpandTime);
    D.radius = R_MAX;
    if (!switched) doSwitch();

    // 3. REVEAL
    setMood('domain', 0.6);
    impactFrame(0.14, 1);
    addShake(0.7);
    fovKick += 16;
    speedIntensity = 0;
    tween(post.blur, 0.6, { Size: 0 });
    tween(post.dof, 0.6, { FarIntensity: 0.12, InFocusRadius: 30 });
    vignetteTo(0.05, 0.6);
    tween(hl, 0.6, { OutlineTransparency: 0.15 });
    gui.title.GT = 1; gui.title.scale = 1.15;
    tween(gui.title, 0.5, { GT: 0 });
    tween(gui.title, 2.6, { scale: 1 }, sineOut);
    delay(2.4, () => tween(gui.title, 0.8, { GT: 1 }));
    let orbitT = 0;
    if (S.cine) {
      cineFn = dt => {
        orbitT += dt;
        const ang = orbitT * 0.22 + Math.PI;
        const rr = lerp(22, 11, easeOutCubic(Math.min(1, orbitT / 3)));
        const pos = rootPos.clone().add(new V3(Math.sin(ang) * rr, 2.2 + Math.sin(orbitT * 0.4) * 1.2, Math.cos(ang) * rr));
        return [pos, rootPos.clone().add(new V3(0, 1.4, 0))];
      };
    } else releaseCamera();
    // Levitation
    let floatT = 0, floating = true;
    addUpdater(dt => {
      if (!floating) return false;
      floatT += dt;
      const lift = Math.min(1, floatT / 1.2);
      baseCF.p.copy(rootPos).add(new V3(0, 1.4 * easeOutCubic(lift) + Math.sin(floatT * 1.6) * 0.15, 0));
      R.p.copy(baseCF.p);
      return true;
    });

    // 4. HOLD (Informations-Pulse)
    let held = 0, pulseAcc = 0;
    while (held < CFG.DomainDuration && !S.collapse) {
      const dt = await heartbeat();
      held += dt; pulseAcc += dt;
      fovTarget = -4 + Math.sin(held * 1.3) * 3;
      if (pulseAcc > 1.35) {
        pulseAcc = 0;
        impactFrame(0, 0.28);
        fovKick += 5;
        addShake(0.15);
        fxAt(rootPos.clone().add(new V3(0, 1.4, 0)), 'shockAir', 1);
        fxAt(new V3(rootPos.x, FLOOR_Y + 0.15, rootPos.z), 'shockGround', 1);
        speedIntensity = 0.6;
        delay(0.25, () => { if (S.active) speedIntensity = 0; });
      }
    }

    // 5. KOLLAPS
    floating = false;
    impactFrame(0.1, 1, true);
    addShake(0.8);
    fovKick += 14;
    gui.black.T = 0.2;
    tween(gui.black, 0.35, { T: 1 });
    shatter(rootPos.clone().add(new V3(0, 2, 0)), 70, 16);
    fxAt(rootPos.clone().add(new V3(0, 1.4, 0)), 'streaks', 80);
    fxAt(rootPos.clone().add(new V3(0, 1.4, 0)), 'flare', 2);
    fxAt(rootPos.clone().add(new V3(0, 1.4, 0)), 'shockAir', 2);
    domainHide();
    setArenaHidden(false);
    tween(D.inkImg.material, 1.2, { opacity: 0 });
    delay(1.3, () => placeAt(D.inkImg, PARK));
    setMood('idle', 1.2);
    vignetteTo(0.15, 1);
    fovTarget = 0;
    speedIntensity = 0;
    tween(post.dof, 0.8, { FarIntensity: 0.22, InFocusRadius: 20 });
    setPose('rest', 0.6);
    tween(hl, 0.8, { OutlineTransparency: 0.75, OutlineColor: rgb(150, 170, 255) });
    tween(rimProps, 0.8, { Brightness: 2, Color: rgb(150, 170, 255) });
    R.p.copy(rootPos); R.yaw = yaw;
    releaseCamera();
    await scaledWait(0.8);
    S.active = false;
  }

  async function loop() {
    await wait(1.2);
    while (S.autoLoop) {
      if (!S.active) await cast();
      await wait(1.5);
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
    put('dot', IMG.dot, 848, 160);
    const tex = new THREE.DataTexture(data, W, H, THREE.RGBAFormat);
    tex.colorSpace = THREE.SRGBColorSpace;
    tex.magFilter = THREE.LinearFilter; tex.minFilter = THREE.LinearMipmapLinearFilter; tex.generateMipmaps = true;
    tex.needsUpdate = true;
    return { tex, regions };
  }

  async function init() {
    const status = s => { S.loadText = s; };
    const tick = () => new Promise(r => setTimeout(r, 0)).then(() => useCtx(ctx));
    status('Texturen: Basis-Partikel ...'); await tick();
    IMG = await generateTextures(status, ['glow', 'streak', 'star', 'wisp', 'erode', 'ring', 'flow', 'plasma', 'stone', 'grain', 'vignette', 'edge']);
    await generateVoidTextures(status, IMG);
    useCtx(ctx);
    TEX.stone = dataTex(IMG.stone, true, true);
    TEX.plasma = dataTex(IMG.plasma, true, false);
    TEX.nebula = dataTex(IMG.nebula, true, false);
    TEX.starfield = dataTex(IMG.starfield, true, true);
    TEX.ray = dataTex(IMG.ray, true, false); TEX.ray.wrapT = THREE.ClampToEdgeWrapping;
    TEX.voidFloor = dataTex(IMG.voidFloor, false, true);
    TEX.horizon = dataTex(IMG.horizon, false, false);
    TEX.ink = dataTex(IMG.ink, false, true);
    TEX.galaxy = dataTex(IMG.galaxy, false, true);
    tinted.red = tintCanvas(IMG.edge, rgb(255, 40, 90));
    tinted.cyan = tintCanvas(IMG.edge, rgb(40, 210, 255));
    const atlas = buildAtlas();

    status('Meshes: Saeulen / Felsen / Splitter ...'); await tick();
    for (let k = 1; k <= 3; k++) COLUMN_MESHES.push(buildColumn(k * 3.7));
    for (let k = 1; k <= 4; k++) ROCK_MESHES.push(fitToSize(buildSphere(28, 18, rockPos(k * 5.3))));
    for (let k = 1; k <= 6; k++) SHARD_MESHES.push(buildShard(k * 17));
    status('Szene: Arena ...'); await tick();
    buildArena();
    buildFXEmitters();
    status('Pools: Glas-Splitter ...'); await tick();
    for (let i = 0; i < 4; i++) glassPool.push(newGlassBall());
    for (let i = 0; i < 90; i++) shardPool.push(newShard());
    status('Domain: Himmelskuppel / Nebel ...'); await tick();
    particleR = createParticleRenderer(atlas.tex, atlas.regions, scene, env);
    ribbonR = createRibbonRenderer(TEX.ray, scene);
    buildCharacter();
    buildDomain();
    buildRim();
    setMood('idle', 0.1);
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
    for (const e of allEmitters) if (!e.hidden) e.step(rawDt);
    updateRig(rawDt);
    updateCamera(rawDt);
    updateSpeedLines();
    rimLight.intensity = rimProps.Brightness * LIGHT_K; lin(rimProps.Color, rimLight.color); rimLight.userData.B = rimProps.Brightness; rimLight.userData.color = rimProps.Color;
    D.coreLight.shadow.autoUpdate = D.coreLight.intensity > 0;
    applyPost();
    ribbonR.begin(camera);
    for (const ray of D.rays) ribbonR.beam(ray.beam, rawDt, env.fogAt);
    ribbonR.end();
    if (skipRender) return;
    particleR.draw(camera);
    sky.position.copy(camera.position);
    composer.render();
    drawOverlay();
  }

  init();
  return {
    frame,
    async advance(sec, step = 1 / 30) { const n = Math.round(sec / step); for (let i = 0; i < n; i++) { frame(step, i < n - 1); for (let k = 0; k < 6; k++) await null; } },
    cast: () => { useCtx(ctx); cast(); },
    get ready() { return S.ready; }, set noAdapt(v) { S.noAdapt = v; }, get casting() { return S.active; },
    setLoop: v => { S.autoLoop = v; },
  };
}
