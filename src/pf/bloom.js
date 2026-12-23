// NACHTBLUETE – Blossom Singularity – WebGL-Nachbau des Roblox-LocalScripts (gleiche Werte, gleicher Ablauf).
import * as THREE from 'three';
import { EffectComposer } from 'three/examples/jsm/postprocessing/EffectComposer.js';
import { RenderPass } from 'three/examples/jsm/postprocessing/RenderPass.js';
import { UnrealBloomPass } from 'three/examples/jsm/postprocessing/UnrealBloomPass.js';
import { ShaderPass } from 'three/examples/jsm/postprocessing/ShaderPass.js';
import { Pass, FullScreenQuad } from 'three/examples/jsm/postprocessing/Pass.js';
import { noise, fbm3 as fbm, smooth, clamp, Random } from './noise.js';
import { generateBloomTextures } from './bloom_textures.js';
import {
  V3, lerp, rad, rnd, randUnit, basis, rgb, lerpC, lin, ns, cs, NR, evalNS,
  T, newCtx, useCtx, heartbeat, addUpdater, animate, scaledWait, delay, wait, tween, stepTime, allEmitters, Emitter, createParticleRenderer,
  Beam, Trail, createRibbonRenderer,
} from './engine.js';

/* ---------------- CONFIG (1:1 aus dem Script) ---------------- */
const CFG = {
  FlightForward: 104, FlightHeight: 60, FlightTime: 1.55, HoleRadius: 15, DiscScale: 4.4, GrowTime: 6.4, HoldTime: 3.2, FlashStrength: 1,
  Petal: rgb(255, 150, 196), PetalHot: rgb(255, 226, 236), Gold: rgb(255, 200, 120), Coral: rgb(255, 112, 84), Magenta: rgb(226, 42, 124), Plum: rgb(58, 12, 66),
  BaseFOV: 70,
};
const FLOOR_Y = 0;
const PARK = new V3(0, 12000, 0);
const UP = new V3(0, 1, 0);
const WHITE = [1, 1, 1], BLACK = [0, 0, 0];
const NEON_GAIN = 2.0;
const PL_K = Math.PI;
const PANEL_K = 0.75; // SurfaceGui-Brightness -> HDR
const c01 = x => clamp(x, 0, 1);
const outCubic = t => 1 - (1 - t) ** 3;
const inCubic = t => t * t * t;
const inOut = t => (t < 0.5 ? 4 * t * t * t : 1 - ((-2 * t + 2) ** 3) / 2);
const outBack = t => { const c = 1.70158; return 1 + (c + 1) * (t - 1) ** 3 + c * (t - 1) ** 2; };
const lum = c => 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b;
const PARTICLE_SIZE = 0.6;

export function createBloom(container) {
  const ctx = newCtx();
  useCtx(ctx);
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
  const S = { ready: false, loadText: '', loadFrac: 0, loadAlpha: 1, active: false, autoLoop: true };
  let IMG, TEX = {};

  /* ================= LICHT + POST ================= */
  const MOODS = {
    idle: { exposure: 0.1, bright: 1.6, contrast: 0.12, sat: 0, tint: rgb(240, 234, 255), density: 0.33, bloom: 0.8, shift: BLACK, ambient: rgb(44, 40, 58), outdoor: rgb(104, 96, 128) },
    bloom: { exposure: -0.25, bright: 0.7, contrast: 0.2, sat: 0.04, tint: rgb(255, 236, 246), density: 0.4, bloom: 1.0, shift: BLACK, ambient: rgb(34, 28, 44), outdoor: rgb(84, 72, 104) },
    dread: { exposure: -0.4, bright: 0.6, contrast: 0.32, sat: -0.3, tint: rgb(232, 218, 240), density: 0.12, bloom: 0.8, shift: BLACK, ambient: rgb(26, 20, 34), outdoor: rgb(64, 54, 84) },
    after: { exposure: 0.3, bright: 2.6, contrast: 0.12, sat: 0.05, tint: rgb(255, 238, 246), density: 0.3, bloom: 0.9, shift: rgb(70, 24, 48), ambient: rgb(58, 50, 58), outdoor: rgb(132, 114, 128) },
    hole: { exposure: 0, bright: 3.2, contrast: 0.24, sat: 0.06, tint: rgb(255, 238, 236), density: 0.07, bloom: 0.65, shift: rgb(120, 44, 26), ambient: rgb(40, 26, 36), outdoor: rgb(98, 72, 90) },
  };
  const Lighting = { ExposureCompensation: 0.1, Brightness: 1.6, Ambient: rgb(44, 40, 58), OutdoorAmbient: rgb(104, 96, 128), ColorShift_Top: BLACK };
  const post = {
    atmo: { Density: 0.33, Color: rgb(58, 44, 66), Decay: rgb(16, 10, 24), Haze: 1.8 },
    bloom: { Intensity: 0.8, Size: 34, Threshold: 1.1 },
    grade: { Contrast: 0.12, Saturation: 0, TintColor: rgb(240, 234, 255), Brightness: 0 },
    flash: { Brightness: 0, Contrast: 0, Saturation: 0 },
    dof: { FarIntensity: 0.15, NearIntensity: 0.2, FocusDistance: 16, InFocusRadius: 22 },
    blur: { Size: 0 }, motion: { Size: 0 },
  };
  let mood = MOODS.idle;
  function setMood(name, t) {
    mood = MOODS[name];
    tween(Lighting, t, { ExposureCompensation: mood.exposure, Brightness: mood.bright, Ambient: mood.ambient, OutdoorAmbient: mood.outdoor, ColorShift_Top: mood.shift });
    tween(post.grade, t, { Contrast: mood.contrast, Saturation: mood.sat, TintColor: mood.tint });
    tween(post.atmo, t, { Density: mood.density });
    tween(post.bloom, t, { Intensity: mood.bloom });
  }
  const fogColor = new THREE.Color();
  const fog = new THREE.FogExp2(0x000000, 0.005);
  scene.fog = fog;
  const env = { fogColor, fogAt: d => 1 - Math.exp(-((fog.density * d) ** 2)), litAt: null };

  const ambient = new THREE.AmbientLight(0xffffff, 9);
  scene.add(ambient);
  const hemi = new THREE.HemisphereLight(lin(rgb(90, 74, 110)), lin(rgb(14, 10, 18)), 1.4);
  scene.add(hemi);
  const moon = new THREE.DirectionalLight(lin(rgb(176, 172, 220)), 1);
  moon.castShadow = true;
  Object.assign(moon.shadow.camera, { left: -110, right: 110, top: 110, bottom: -110, near: 1, far: 620 });
  moon.shadow.mapSize.set(2048, 2048);
  moon.shadow.bias = -0.0008;
  moon.shadow.radius = 3;
  scene.add(moon, moon.target);
  function aimKeyLight(dir) {
    moon.target.position.set(0, 0, -10);
    moon.position.copy(moon.target.position).addScaledVector(dir.clone().normalize(), 300);
  }
  aimKeyLight(new V3(0.45, 0.6, -0.66));

  const pointLights = [];
  function PointLight(color, brightness, range, shadows) {
    const l = new THREE.PointLight(lin(color), brightness * PL_K, Math.min(60, range), 0);
    l.userData = { B: brightness, color: color.slice() };
    if (shadows) { l.castShadow = true; l.shadow.mapSize.set(256, 256); l.shadow.bias = -0.01; l.shadow.camera.near = 0.5; }
    pointLights.push(l);
    scene.add(l);
    return l;
  }
  const setLight = (l, b, c, range) => {
    l.userData.B = b; l.intensity = b * PL_K;
    if (c) { l.userData.color = c; lin(c, l.color); }
    if (range) l.distance = Math.min(60, range);
  };
  const AMB_P = new THREE.Color();
  const _l = new THREE.Color();
  env.litAt = (p, out) => {
    out.copy(AMB_P);
    for (const l of pointLights) {
      if (l.intensity <= 0) continue;
      const d = l.position.distanceTo(p);
      if (d >= l.distance) continue;
      const k = (1 - d / l.distance) ** 2 * l.userData.B * 0.55;
      lin(l.userData.color, _l);
      out.r += _l.r * k; out.g += _l.g * k; out.b += _l.b * k;
    }
    return out;
  };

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
      const px = Math.hypot(post.blur.Size, post.motion.Size) * 0.5 * (h / 720);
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

  const IDLE_OUT = lum(lin(rgb(104, 96, 128)));
  function applyPost() {
    const atmoK = post.atmo.Density / 0.33;
    fog.density = 0.0046 * atmoK;
    lin(lerpC(post.atmo.Color, post.atmo.Decay, 0.35), fogColor).multiplyScalar(0.55);
    fog.color.copy(fogColor);
    bloomPass.strength = post.bloom.Intensity * 0.34;
    bloomPass.radius = clamp(post.bloom.Size / 100, 0, 1);
    bloomPass.threshold = post.bloom.Threshold;
    blurPass.enabled = post.blur.Size + post.motion.Size > 0.08;
    const u = finalPass.uniforms;
    u.exposure.value = Math.pow(2, Lighting.ExposureCompensation) * 1.5;
    u.gC.value = post.grade.Contrast; u.gS.value = post.grade.Saturation;
    u.gT.value.set(...post.grade.TintColor);
    u.fB.value = post.flash.Brightness; u.fC.value = post.flash.Contrast; u.fS.value = post.flash.Saturation;
    skyMat.uniforms.horizon.value.copy(fogColor);
    lin(Lighting.OutdoorAmbient, ambient.color);
    const k = lum(ambient.color) / IDLE_OUT;
    hemi.intensity = 1.4 * k;
    AMB_P.copy(ambient.color).multiplyScalar(1.4);
    moon.intensity = Lighting.Brightness * 0.75;
    lin(rgb(176, 172, 220), moon.color);
    const sh = lin(Lighting.ColorShift_Top, _l);
    moon.color.r += sh.r * 2; moon.color.g += sh.g * 2; moon.color.b += sh.b * 2;
  }

  /* ---------------- SKY (StarCount 4000, keine Himmelskoerper) ---------------- */
  const skyMat = new THREE.ShaderMaterial({
    uniforms: { horizon: { value: new THREE.Color() }, zenith: { value: lin(rgb(8, 5, 14)) } },
    vertexShader: 'varying vec3 vDir; void main(){ vDir = position; gl_Position = projectionMatrix * modelViewMatrix * vec4(position,1.0); }',
    fragmentShader: `uniform vec3 horizon, zenith; varying vec3 vDir;
      void main(){ float h = normalize(vDir).y; gl_FragColor = vec4(mix(horizon * 1.25, zenith, smoothstep(-0.02, 0.55, h)), 1.0); }`,
    side: THREE.BackSide, depthWrite: false, fog: false,
  });
  const sky = new THREE.Mesh(new THREE.SphereGeometry(1500, 32, 16), skyMat);
  sky.renderOrder = -10;
  scene.add(sky);
  {
    const N = 5000, pos = new Float32Array(N * 3), sz = new Float32Array(N), br = new Float32Array(N);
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

  /* ================= MESHES (EditableMesh-Port) ================= */
  // Raster-Flaeche wie addGrid(): pos(u, v), Einheiten bleiben Mesh-Einheiten (Part-Skalierung = scale)
  function grid(nu, nv, pos, o = {}) {
    const P = [], U = [], I = [];
    for (let j = 0; j <= nv; j++) for (let i = 0; i <= nu; i++) {
      const p = pos((o.wrap && i === nu ? 0 : i) / nu, j / nv);
      P.push(p.x, p.y, p.z); U.push(i / nu * (o.uvU || 1), j / nv * (o.uvV || 1));
    }
    const id = (j, i) => j * (nu + 1) + i;
    const tri = (a, b, c) => (o.flip ? I.push(a, c, b) : I.push(a, b, c));
    for (let j = 0; j < nv; j++) for (let i = 0; i < nu; i++) {
      const a = id(j, i), b = id(j, i + 1), c = id(j + 1, i + 1), d = id(j + 1, i);
      if (!(o.pole0 && j === 0)) tri(a, b, c);
      if (!(o.pole1 && j === nv - 1)) tri(a, c, d);
    }
    const g = new THREE.BufferGeometry();
    g.setAttribute('position', new THREE.Float32BufferAttribute(P, 3));
    g.setAttribute('uv', new THREE.Float32BufferAttribute(U, 2));
    g.setIndex(I);
    g.computeVertexNormals();
    if (o.wrap) seam(g, nu, nv);
    return g;
  }
  function seam(g, nu, nv) {
    const n = g.attributes.normal;
    for (let j = 0; j <= nv; j++) {
      const a = j * (nu + 1), b = a + nu;
      const x = n.getX(a) + n.getX(b), y = n.getY(a) + n.getY(b), z = n.getZ(a) + n.getZ(b), l = Math.hypot(x, y, z) || 1;
      n.setXYZ(a, x / l, y / l, z / l); n.setXYZ(b, x / l, y / l, z / l);
    }
  }
  function mergeGeos(list) {
    const P = [], N = [], U = [];
    for (const src of list) {
      const g = src.index ? src.toNonIndexed() : src;
      P.push(...g.attributes.position.array); N.push(...g.attributes.normal.array); U.push(...g.attributes.uv.array);
    }
    const g = new THREE.BufferGeometry();
    g.setAttribute('position', new THREE.Float32BufferAttribute(P, 3));
    g.setAttribute('normal', new THREE.Float32BufferAttribute(N, 3));
    g.setAttribute('uv', new THREE.Float32BufferAttribute(U, 2));
    return g;
  }
  /* ---- Blatt-Geometrie ---- */
  const PN = 12, PV = 16;
  const petalWidth = v => 0.47 * v ** 0.62 * Math.max(1 - v, 0) ** 0.24 * 1.32 + 0.035 * (1 - v);
  function petalShape(open, curl, cup, wave, seed) {
    const cy = [], cz = [], ang = [];
    let y = 0, z = 0;
    for (let j = 0; j <= PV; j++) {
      const v = j / PV, a = open + curl * v * v;
      cy.push(y); cz.push(z); ang.push(a);
      y += Math.cos(a) / PV; z += Math.sin(a) / PV;
    }
    return (u, v) => {
      const j = Math.min(Math.floor(v * PV + 0.5), PV);
      const x = (u - 0.5) * 2, w = petalWidth(v), a = ang[j];
      const notch = 0.1 * smooth(0.72, 1, v) * Math.exp(-((x / 0.24) ** 2));
      const iy = Math.sin(a), iz = -Math.cos(a);
      const lift = cup * x * x * w + wave * Math.sin(x * 5.2 + v * 6 + seed) * v * v * Math.abs(x);
      return { x: x * w, y: cy[j] - Math.cos(a) * notch + iy * lift, z: cz[j] - Math.sin(a) * notch + iz * lift };
    };
  }
  function deformPetal(m, open, curl, cup, wave) {
    const pos = petalShape(open, curl, cup, wave, m.seed), P = m.geo.attributes.position;
    for (let j = 0; j <= PV; j++) for (let i = 0; i <= PN; i++) {
      const p = pos(i / PN, j / PV);
      P.setXYZ(j * (PN + 1) + i, p.x, p.y, p.z);
    }
    P.needsUpdate = true;
    m.geo.computeVertexNormals();
  }
  const MESH = {};
  function buildMeshes() {
    MESH.petal = [1.0, 2.7, 4.1].map(seed => ({ seed, geo: grid(PN, PV, petalShape(0.1, 0.2, 0.3, 0.02, seed)) }));
    MESH.petalStatic = [1, 2, 3].map(k => grid(PN, PV, petalShape(0.55, 0.5 + k * 0.2, 0.42, 0.05, k * 2.3)));
    {
      const rng = Random(8), parts = [];
      for (let k = 1; k <= 16; k++) {
        const th = k / 16 * Math.PI * 2 + rng.NextNumber(-0.15, 0.15);
        const lean = rng.NextNumber(0.22, 0.62), len = rng.NextNumber(0.34, 0.52);
        const out = new V3(Math.cos(th), 0, Math.sin(th)), side = new V3(-Math.sin(th), 0, Math.cos(th));
        const center = v => { const a = lean * v * 1.5; return out.clone().multiplyScalar(0.03 + Math.sin(a) * len * v).addScaledVector(UP, Math.cos(a) * len * v); };
        parts.push(grid(6, 6, (u, v) => { const a = u * Math.PI * 2, r = lerp(0.011, 0.006, v); return center(v).addScaledVector(side, Math.cos(a) * r).addScaledVector(out, Math.sin(a) * r); }, { wrap: true, flip: true }));
        const tip = center(1);
        parts.push(grid(8, 6, (u, v) => { const a = u * Math.PI * 2, b = v * Math.PI; return tip.clone().add(new V3(Math.cos(a) * Math.sin(b) * 0.026, Math.cos(b) * 0.02, Math.sin(a) * Math.sin(b) * 0.036)); }, { wrap: true, pole0: true, pole1: true }));
      }
      MESH.stamen = mergeGeos(parts);
    }
    MESH.sphere = grid(56, 36, (u, v) => { const a = u * Math.PI * 2, b = v * Math.PI; return new V3(Math.cos(a) * Math.sin(b), Math.cos(b), Math.sin(a) * Math.sin(b)); }, { wrap: true, pole0: true, pole1: true });
    MESH.ring = [[0.52, 3.1, 0.05], [0.46, 7.7, 0.09], [0.4, 12.9, 0.13]].map(([inner, seed, bulge]) => grid(112, 8, (u, v) => {
      const a = u * Math.PI * 2, r = lerp(inner, 1, v);
      return new V3(Math.cos(a) * r, fbm(Math.cos(a) * 1.7 + seed, Math.sin(a) * 1.7, r * 4, 3) * bulge * (0.4 + r), Math.sin(a) * r);
    }, { wrap: true, uvU: 2 }));
    const column = (seed, broken) => {
      const ys = [];
      for (let k = 0; k <= 10; k++) ys.push(0.12 * k / 10);
      for (let k = 1; k <= 18; k++) ys.push(0.12 + 0.76 * k / 18);
      for (let k = 1; k <= 10; k++) ys.push(0.88 + 0.12 * k / 10);
      const bump = (y, c, w) => Math.exp(-(((y - c) / w) ** 2));
      const top = broken ? 0.66 : 1, nv = ys.length + 1;
      return grid(48, nv, (u, v) => {
        const j = Math.floor(v * nv + 0.5), th = u * Math.PI * 2, c = Math.cos(th), s = Math.sin(th);
        if (j === 0) return new V3(0, -0.5, 0);
        const y = ys[Math.min(j, ys.length) - 1];
        const shaft = smooth(0.09, 0.13, y) * (1 - smooth(0.87, 0.91, y));
        let r = (0.72 - 0.06 * y) + 0.24 * bump(y, 0.03, 0.026) + 0.13 * bump(y, 0.08, 0.013);
        if (!broken) r += 0.11 * bump(y, 0.9, 0.013) + 0.26 * bump(y, 0.965, 0.028);
        const flute = ((0.5 + 0.5 * Math.cos(th * 16)) ** 3) * 0.07 * shaft;
        r *= (1 - flute) * (1 - Math.max(0, fbm(c * 1.6 + seed, y * 6, s * 1.6 - seed, 4) - 0.12) * 0.85);
        let yy = y * top;
        if (broken) yy = Math.min(yy, top * (0.86 + fbm(c * 1.1, seed, s * 1.1, 3) * 0.5));
        if (j === nv) r = 0;
        return new V3(c * r, yy - 0.5, s * r);
      }, { wrap: true, flip: true, pole0: true, pole1: true, uvU: 2, uvV: 4 });
    };
    MESH.column = [column(3.7), column(7.4), column(11.1, true)];
    MESH.rock = [1, 2, 3, 4, 5].map(k => {
      const seed = k * 5.3;
      return grid(32, 20, (u, v) => {
        const a = u * Math.PI * 2, b = v * Math.PI;
        const d = new V3(Math.cos(a) * Math.sin(b), Math.cos(b), Math.sin(a) * Math.sin(b));
        let r = 0.86 + fbm(d.x * 1.3 + seed, d.y * 1.3, d.z * 1.3 - seed, 4) * 0.55;
        for (let i = 1; i <= 6; i++) {
          const f = new V3(Math.sin(i * 2.4 + seed), Math.cos(i * 1.7 + seed * 2), Math.sin(i * 4.1 - seed)).normalize();
          r = Math.min(r, 0.66 / Math.max(f.dot(d), 0.05));
        }
        r += fbm(d.x * 5 + seed, d.y * 5, d.z * 5, 3) * 0.09;
        return new V3(d.x * 1.12, d.y * 0.82, d.z).multiplyScalar(r);
      }, { wrap: true, pole0: true, pole1: true, uvU: 2 });
    });
    const floor = (seed, n) => {
      const rng = Random(seed), tilt = [];
      for (let i = 0; i < 16; i++) tilt.push([rng.NextNumber(-0.05, 0.05), rng.NextNumber(-0.012, 0.012), rng.NextNumber(-0.012, 0.012)]);
      return grid(n, n, (u, v) => {
        const x = (u - 0.5) * 32, z = (v - 0.5) * 32, fx = u * 4, fz = v * 4;
        const cx = Math.min(Math.floor(fx), 3), cz = Math.min(Math.floor(fz), 3), lx = fx - cx - 0.5, lz = fz - cz - 0.5;
        const edge = Math.min(0.5 - Math.abs(lx), 0.5 - Math.abs(lz)), t = tilt[cx + cz * 4];
        const rim = smooth(0, 0.055, edge), border = smooth(0, 0.06, Math.min(u, 1 - u, v, 1 - v));
        const h = (t[0] + t[1] * lx * 8 + t[2] * lz * 8) * border;
        const rough = fbm(x * 0.4 + seed, seed, z * 0.4, 4) * 0.1 * border;
        const chip = Math.max(0, fbm(x * 0.9, 3, z * 0.9 + seed, 3) - 0.12) * (1 - smooth(0.05, 0.2, edge)) * 0.5;
        return new V3(x, -0.24 + rim * 0.24 + (h + rough - chip) * rim, z);
      }, { flip: true, uvU: 3, uvV: 3 });
    };
    MESH.floorNear = [floor(21, 64), floor(58, 64)];
    MESH.floorFar = [floor(21, 32), floor(58, 32)];
  }

  /* ================= SZENE ================= */
  const stoneMats = new Map();
  function stone(tint) {
    const key = tint.map(v => v.toFixed(2)).join();
    let m = stoneMats.get(key);
    if (!m) {
      m = new THREE.MeshStandardMaterial({ map: TEX.stone, normalMap: TEX.stoneN, roughnessMap: TEX.stoneR, roughness: 1, metalness: 0, color: lin(tint) });
      stoneMats.set(key, m);
    }
    return m;
  }
  const addMesh = (geo, mat, cast = true) => {
    const m = new THREE.Mesh(geo, mat);
    m.castShadow = cast; m.receiveShadow = true;
    scene.add(m);
    return m;
  };
  let fogEm;
  const Q0 = new THREE.Quaternion();
  const host = (kind, pos, size = new V3(), quat = Q0) => ({ kind, pos, size, quat });
  function buildArena() {
    const rng = Random(42);
    addMesh(new THREE.BoxGeometry(420, 1, 420), new THREE.MeshStandardMaterial({ color: lin(rgb(12, 10, 15)), roughness: 0.9 }), false).position.set(0, -0.85, 0);
    const n = 9;
    for (let ix = 0; ix < n; ix++) for (let iz = 0; iz < n; iz++) {
      const x = (ix - (n - 1) / 2) * 32, z = (iz - (n - 1) / 2) * 32;
      const kind = rng.NextInteger(1, 2) - 1, shade = rng.NextNumber(0.8, 1.05);
      const set = Math.abs(x) <= 32 && z <= 64 && z >= -96 ? MESH.floorNear : MESH.floorFar;
      const m = addMesh(set[kind], stone([0.66 * shade, 0.6 * shade, 0.7 * shade].map(v => Math.round(v * 40) / 40)), false);
      m.position.set(x, 0, z);
      m.rotation.y = rng.NextInteger(0, 3) * Math.PI / 2;
    }
    for (const side of [-1, 1]) for (let i = 0; i < 8; i++) {
      const x = side * (19 + (i % 2) * 5 + rng.NextNumber(-1, 1)), z = 38 - i * 17 + rng.NextNumber(-2, 2);
      const h = rng.NextNumber(15, 23), kind = i % 3 === 2 ? 3 : rng.NextInteger(1, 2);
      const col = addMesh(MESH.column[kind - 1], stone([0.92, 0.86, 0.96]));
      col.scale.set(2.1, h, 2.1); col.position.set(x, h / 2 + 0.55, z); col.rotation.y = rng.NextNumber(0, 6.28);
      const pl = addMesh(MESH.rock[0], stone([0.76, 0.7, 0.8]));
      pl.scale.set(2.9, 0.9, 2.9); pl.position.set(x, 0.15, z); pl.rotation.y = rng.NextNumber(0, 6.28);
      for (let k = 0; k < 3; k++) {
        const a = rng.NextNumber(0, 6.28), d = rng.NextNumber(2.6, 5), s = rng.NextNumber(0.3, 0.95);
        const r = addMesh(MESH.rock[rng.NextInteger(1, 5) - 1], stone([0.78, 0.72, 0.84]));
        r.scale.setScalar(s); r.position.set(x + Math.cos(a) * d, s * 0.38, z + Math.sin(a) * d);
        r.rotation.set(rng.NextNumber(-0.4, 0.4), a, 0);
      }
    }
    for (let i = 0; i < 26; i++) {
      const s = rng.NextNumber(4, 12), side = rng.NextNumber() < 0.5 ? -1 : 1, a = rng.NextNumber(0, 6.28);
      const px = side * rng.NextNumber(44, 120), pz = rng.NextNumber(-140, 70);
      const r = addMesh(MESH.rock[rng.NextInteger(1, 5) - 1], stone([0.68, 0.62, 0.74]));
      r.position.set(px, s * 0.18, pz);
      r.rotation.set(rng.NextNumber(-0.3, 0.3), a, rng.NextNumber(-0.3, 0.3));
      r.scale.set(s, s * rng.NextNumber(0.8, 1.7), s);
    }
    emitter(host('box', new V3(0, 10, -10), new V3(110, 20, 130)), 'dot', {
      Rate: 60, Lifetime: NR(8, 12), Speed: NR(0.1, 0.5), SpreadAngle: [180, 180],
      Size: ns([[0, 0.07, 0.03], [1, 0.1, 0.04]]), Transparency: ns([[0, 1], [0.2, 0.35], [0.8, 0.45], [1, 1]]),
      Color: cs([[0, rgb(255, 226, 236)], [1, rgb(190, 170, 215)]]), LightEmission: 0.5, LightInfluence: 1,
    });
    fogEm = emitter(host('box', new V3(0, 1.6, -20), new V3(170, 1, 190)), 'wisp', {
      Rate: 14, Lifetime: NR(10, 14), Speed: NR(0.2, 0.7), SpreadAngle: [180, 10],
      Size: ns([[0, 9, 3], [1, 17, 4]]), Transparency: ns([[0, 1], [0.25, 0.86, 0.04], [0.75, 0.88, 0.04], [1, 1]]),
      Color: cs([[0, rgb(96, 76, 112)], [1, rgb(48, 38, 62)]]), LightEmission: 0, LightInfluence: 1, Rotation: NR(0, 360), RotSpeed: NR(-6, 6),
    });
  }
  function emitter(h, tex, props) {
    const p = { ...props };
    if (p.Size) p.Size = p.Size.map(k => [k[0], k[1] * PARTICLE_SIZE, k[2] * PARTICLE_SIZE]);
    return new Emitter(h, tex, p);
  }

  /* ================= ONE-SHOT-PARTIKEL ================= */
  const FX = {};
  function defineFx(name, tex, props) {
    const h = host('point', new V3(), new V3(), new THREE.Quaternion());
    FX[name] = { h, em: emitter(h, tex, { ...props, Rate: 0, Enabled: false }) };
  }
  function burst(name, pos, n, dir) {
    const f = FX[name];
    f.h.pos.copy(pos);
    if (dir) f.h.quat.setFromUnitVectors(UP, dir.clone().normalize()); else f.h.quat.identity();
    f.em.Emit(Math.max(0, Math.floor(n)));
  }
  const ALL = [180, 180];
  const PETAL_SEQ = cs([[0, WHITE], [0.35, CFG.PetalHot], [1, CFG.Petal]]);
  const EMBER_SEQ = cs([[0, rgb(255, 244, 226)], [0.35, CFG.Gold], [0.7, CFG.Coral], [1, CFG.Magenta]]);
  const VP = { Orientation: 'VelocityParallel', AlongWidth: true };
  function buildFxEmitters() {
    defineFx('sparks', 'streak', { ...VP, Lifetime: NR(0.35, 0.85), Speed: NR(18, 58), SpreadAngle: ALL, Drag: 3, Acceleration: new V3(0, -48, 0), Squash: -1.1, Size: ns([[0, 0.32, 0.12], [1, 0]]), Color: EMBER_SEQ, Transparency: ns([[0, 0], [0.8, 0.2], [1, 1]]), LightEmission: 1, Brightness: 5, ZOffset: 0.5 });
    defineFx('bigSparks', 'streak', { ...VP, Lifetime: NR(0.6, 1.5), Speed: NR(60, 190), SpreadAngle: ALL, Drag: 2.2, Squash: -1.2, Size: ns([[0, 1.9, 0.8], [1, 0]]), Color: EMBER_SEQ, Transparency: ns([[0, 0], [0.8, 0.2], [1, 1]]), LightEmission: 1, Brightness: 5 });
    defineFx('pollen', 'dot', { Lifetime: NR(0.9, 2.2), Speed: NR(1, 7), SpreadAngle: ALL, Drag: 1.6, Acceleration: new V3(0, 1.5, 0), Size: ns([[0, 0.05], [0.2, 0.14, 0.06], [1, 0]]), Color: cs([[0, WHITE], [0.4, CFG.Gold], [1, CFG.Petal]]), Transparency: ns([[0, 0], [0.7, 0.25, 0.2], [1, 1]]), LightEmission: 1, Brightness: 3 });
    defineFx('petals', 'petalSprite', { Lifetime: NR(1.2, 2.6), Speed: NR(6, 22), SpreadAngle: ALL, Drag: 2.4, Acceleration: new V3(0, -4, 0), Rotation: NR(0, 360), RotSpeed: NR(-260, 260), Size: ns([[0, 0.1], [0.12, 0.3, 0.12], [1, 0.16]]), Squash: ns([[0, 0], [0.25, 0.8], [0.5, 0], [0.75, 0.8], [1, 0]]), Color: PETAL_SEQ, Transparency: ns([[0, 0], [0.75, 0.1], [1, 1]]), LightEmission: 0.35, LightInfluence: 0.2, Brightness: 1.8 });
    defineFx('flash', 'star', { Lifetime: NR(0.2, 0.32), Speed: NR(0), Size: ns([[0, 1.4], [1, 4.4]]), Rotation: NR(0, 360), Color: cs([[0, WHITE], [1, CFG.Petal]]), Transparency: ns([[0, 0], [1, 1]]), LightEmission: 1, Brightness: 6, ZOffset: 1 });
    const RING = { Speed: NR(0.01), Orientation: 'VelocityPerpendicular', Rotation: NR(0, 360), LightEmission: 1 };
    defineFx('ring', 'ring', { ...RING, Lifetime: NR(0.5), Size: ns([[0, 0.6], [1, 11]]), Color: cs([[0, WHITE], [1, CFG.Petal]]), Transparency: ns([[0, 0], [0.5, 0.45], [1, 1]]), Brightness: 2.4 });
    defineFx('ringSmall', 'ring', { ...RING, Lifetime: NR(0.45), Size: ns([[0, 0.15], [1, 2.1]]), Color: cs([[0, WHITE], [1, CFG.Petal]]), Transparency: ns([[0, 0.2], [0.5, 0.55], [1, 1]]), Brightness: 2 });
    defineFx('flashBig', 'star', { Lifetime: NR(0.3, 0.45), Speed: NR(0), Size: ns([[0, 14], [1, 64]]), Rotation: NR(0, 360), Color: cs([[0, WHITE], [1, CFG.Coral]]), Transparency: ns([[0, 0], [1, 1]]), LightEmission: 1, Brightness: 5 });
    defineFx('ground', 'ring', { ...RING, Lifetime: NR(0.75), Size: ns([[0, 2], [1, 40]]), Color: cs([[0, WHITE], [1, CFG.Petal]]), Transparency: ns([[0, 0.1], [0.6, 0.55], [1, 1]]), Brightness: 1.5 });
    const SM = { Rotation: NR(0, 360), Flipbook: true };
    defineFx('smoke', 'erode', { ...SM, Lifetime: NR(1.1, 2), Speed: NR(4, 14), SpreadAngle: ALL, Drag: 2.6, Acceleration: new V3(0, 2, 0), Size: ns([[0, 1.2, 0.4], [1, 5, 1.2]]), Transparency: ns([[0, 0.35], [1, 0.5]]), RotSpeed: NR(-40, 40), Color: cs([[0, rgb(168, 120, 150)], [1, rgb(50, 38, 58)]]), LightEmission: 0.1, LightInfluence: 0.8 });
    defineFx('dust', 'erode', { ...SM, Lifetime: NR(1, 2), Speed: NR(6, 18), SpreadAngle: [82, 82], Drag: 3, Acceleration: new V3(0, 1, 0), Size: ns([[0, 1.4, 0.4], [1, 5.5, 1.4]]), Transparency: ns([[0, 0.4], [1, 0.6]]), RotSpeed: NR(-30, 30), Color: cs([[0, rgb(104, 92, 112)], [1, rgb(44, 38, 50)]]), LightEmission: 0, LightInfluence: 1 });
    defineFx('nova', 'erode', { ...SM, Lifetime: NR(1, 2.3), Speed: NR(14, 62), SpreadAngle: ALL, Drag: 2.4, Size: ns([[0, 10, 4], [1, 34, 9]]), Transparency: ns([[0, 0.6], [1, 0.75]]), RotSpeed: NR(-50, 50), Color: cs([[0, CFG.PetalHot], [0.16, CFG.Coral], [0.55, CFG.Magenta], [1, CFG.Plum]]), LightEmission: 0.9, Brightness: 1.1 });
    defineFx('supernova', 'erode', { ...SM, Lifetime: NR(1.4, 3), Speed: NR(30, 130), SpreadAngle: ALL, Drag: 2.1, Size: ns([[0, 14, 6], [1, 66, 16]]), Transparency: ns([[0, 0.58], [1, 0.78]]), RotSpeed: NR(-30, 30), Color: cs([[0, CFG.PetalHot], [0.14, CFG.Gold], [0.36, CFG.Coral], [0.65, CFG.Magenta], [1, CFG.Plum]]), LightEmission: 0.9, Brightness: 1 });
  }

  const trails = [], beams = [];
  const newTrail = (p, att) => { const t = new Trail({ ...p, att }); trails.push(t); return t; };

  /* ---------------- Funken mit Physik (Pool 40) ---------------- */
  const sparkPool = [];
  function newSpark() {
    const mat = new THREE.MeshBasicMaterial({ color: lin(CFG.Gold).multiplyScalar(NEON_GAIN) });
    const m = new THREE.Mesh(new THREE.CylinderGeometry(0.5, 0.5, 1, 6).rotateZ(-Math.PI / 2), mat);
    m.visible = false; scene.add(m);
    const a0 = new V3(0, 0.035, 0), a1 = new V3(0, -0.035, 0);
    const trail = newTrail({ Lifetime: 0.16, MinLength: 0.05, Color: cs([[0, CFG.Gold], [1, CFG.Coral]]), Transparency: ns([[0, 0], [1, 1]]), Brightness: 4, tex: 'flow' },
      () => [m.position.clone().add(a0.clone().applyQuaternion(m.quaternion)), m.position.clone().add(a1.clone().applyQuaternion(m.quaternion))]);
    return { m, trail };
  }
  const _mat = new THREE.Matrix4();
  const fromMatrix = (q, x, y, z) => q.setFromRotationMatrix(_mat.makeBasis(x, y, z));
  function physSparks(pos, dir, n, speed, spread) {
    for (let i = 0; i < n; i++) {
      const s = sparkPool.pop();
      if (!s) return;
      const vel = dir.clone().addScaledVector(randUnit(), spread).normalize().multiplyScalar(speed * (0.4 + Math.random() * 0.8));
      const p = pos.clone();
      s.m.position.copy(p); s.m.visible = true; s.trail.Clear(); s.trail.Enabled = true;
      animate(0.7 + Math.random() * 0.9, (a, dt) => {
        vel.y -= 62 * dt;
        p.addScaledVector(vel, dt);
        if (p.y < FLOOR_Y + 0.06) { p.y = FLOOR_Y + 0.06; vel.set(vel.x * 0.62, Math.abs(vel.y) * 0.42, vel.z * 0.62); }
        const d = vel.length() > 0.05 ? vel.clone().normalize() : UP.clone();
        const [u, v] = basis(d);
        fromMatrix(s.m.quaternion, d, u, v);
        s.m.position.copy(p);
        s.m.scale.set(clamp(vel.length() * 0.014, 0.05, 0.7), 0.05 * (1 - a * 0.7), 0.05 * (1 - a * 0.7));
        lin(lerpC(CFG.Gold, CFG.Magenta, a * a), s.m.material.color).multiplyScalar(NEON_GAIN);
      }, () => { s.trail.Enabled = false; s.m.visible = false; s.m.position.copy(PARK); sparkPool.push(s); });
    }
  }

  /* ---------------- Distortion (Glas, Pool 3) ---------------- */
  const glassPool = [];
  function distortion(pos, from, to, dur) {
    const m = glassPool.pop();
    if (!m) return;
    m.visible = true;
    animate(dur, a => {
      m.scale.setScalar(lerp(from, to, outCubic(a)));
      m.position.copy(pos);
      m.material.opacity = 1 - lerp(0.55, 1, a ** 0.7);
      m.material.thickness = m.scale.x * 0.35;
    }, () => { m.visible = false; glassPool.push(m); });
  }

  /* ---------------- Leuchtflaechen (SurfaceGui auf unsichtbarem Part) ---------------- */
  function lightPanel(image, color, brightness, flat) {
    const g = new THREE.PlaneGeometry(1, 1);
    if (flat) g.rotateX(-Math.PI / 2);
    const uv = g.attributes.uv;
    for (let i = 0; i < uv.count; i++) uv.setY(i, 1 - uv.getY(i));
    const mat = new THREE.MeshBasicMaterial({ map: TEX[image], transparent: true, opacity: 0, depthWrite: false, side: flat ? THREE.DoubleSide : THREE.FrontSide, fog: false });
    const m = new THREE.Mesh(g, mat);
    m.visible = false; scene.add(m);
    const panel = { m, color, brightness };
    const paint = () => lin(panel.color, mat.color).multiplyScalar(panel.brightness * PANEL_K);
    paint();
    panel.set = (alpha, bright) => { mat.opacity = c01(alpha); m.visible = alpha > 0.002; if (bright !== undefined) panel.brightness = bright; paint(); };
    panel.tint = c => { panel.color = c; paint(); };
    return panel;
  }
  const park = p => { p.m.position.copy(PARK); p.m.visible = false; };
  function faceCamera(panel, pos, sx, sy, away = 0, up) {
    const c = camera.position, d = pos.clone().sub(c);
    if (d.length() < 0.1) return;
    d.normalize();
    const camUp = new V3(0, 1, 0).applyQuaternion(camera.quaternion);
    let u = up || camUp;
    if (Math.abs(u.dot(d)) > 0.98) u = camUp;
    panel.m.scale.set(Math.max(sx, 0.05), Math.max(sy, 0.05), 1);
    panel.m.position.copy(pos).addScaledVector(d, away);
    panel.m.up.copy(u);
    panel.m.lookAt(c);
  }

  /* ================= DIE BLUETE ================= */
  const bloom = { petals: [], cf: { p: PARK.clone(), q: new THREE.Quaternion() }, visible: false, scale: 0.5, open: 0, spin: 0, t: 0, wilt: 0, burn: 0, glow: 0, detached: false, spinSpeed: 1, threading: false };
  function petalMaterial(tint) {
    const m = new THREE.MeshStandardMaterial({ map: TEX.petal, emissiveMap: TEX.petalMask, color: lin(tint), emissive: lin(rgb(255, 176, 210)), emissiveIntensity: 0.4, roughness: 0.55, metalness: 0, side: THREE.DoubleSide });
    m.onBeforeCompile = sh => {
      // Emissive = ColorMap * EmissiveTint * Maske * Staerke
      sh.fragmentShader = sh.fragmentShader.replace('#include <emissivemap_fragment>', 'totalEmissiveRadiance *= texture2D( emissiveMap, vEmissiveMapUv ).r * mix(vec3(1.0), texture2D( map, vMapUv ).rgb, 0.75);');
    };
    return m;
  }
  function buildBlossom() {
    [7, 7, 5].forEach((count, li) => {
      const layer = li + 1;
      const mat = petalMaterial(WHITE);
      MESH.petal[li].mat = mat;
      for (let i = 1; i <= count; i++) {
        const part = new THREE.Mesh(MESH.petal[li].geo, mat);
        part.frustumCulled = false; part.visible = false; scene.add(part);
        bloom.petals.push({ part, layer, az: (i / count + layer * 0.31) * Math.PI * 2, size: [1, 0.8, 0.56][li] * (0.94 + Math.random() * 0.12), lag: Math.random(), tilt: (Math.random() - 0.5) * 0.16 });
      }
    });
    bloom.stamen = new THREE.Mesh(MESH.stamen, new THREE.MeshBasicMaterial({ color: lin(rgb(255, 176, 92)).multiplyScalar(NEON_GAIN) }));
    bloom.stamen.visible = false; scene.add(bloom.stamen);
    bloom.light = PointLight(rgb(255, 160, 200), 0, 14, false);
    bloom.halo = lightPanel('glow', CFG.Petal, 1.6);
    bloom.starP = lightPanel('star', CFG.PetalHot, 3);
    bloom.flare = lightPanel('flare', rgb(255, 190, 214), 2.5);

    bloom.anchorHost = host('point', PARK.clone(), new V3(), new THREE.Quaternion());
    const anchor = (tex, p) => emitter(bloom.anchorHost, tex, { ...p, Enabled: false });
    bloom.em = {
      pollen: anchor('dot', { Rate: 70, Lifetime: NR(0.6, 1.4), Speed: NR(0.5, 3), SpreadAngle: ALL, Size: ns([[0, 0.09, 0.04], [1, 0]]), Color: cs([[0, WHITE], [0.5, CFG.Gold], [1, CFG.Petal]]), Transparency: ns([[0, 0], [1, 1]]), LightEmission: 1, Brightness: 3 }),
      shed: anchor('petalSprite', { Rate: 26, Lifetime: NR(1.2, 2.4), Speed: NR(2, 7), SpreadAngle: ALL, Drag: 1.4, Acceleration: new V3(0, -5, 0), Rotation: NR(0, 360), RotSpeed: NR(-240, 240), Size: ns([[0, 0.34, 0.14], [1, 0.14]]), Color: PETAL_SEQ, Squash: ns([[0, 0], [0.3, 0.9], [0.6, 0], [1, 0.9]]), Transparency: ns([[0, 0.05], [0.8, 0.2], [1, 1]]), LightEmission: 0.5, LightInfluence: 0.1, Brightness: 2.2 }),
      mist: anchor('erode', { Rate: 26, Lifetime: NR(0.5, 0.95), Speed: NR(0.4, 2), SpreadAngle: ALL, Rotation: NR(0, 360), RotSpeed: NR(-90, 90), Size: ns([[0, 0.7, 0.2], [1, 2.6, 0.6]]), Color: cs([[0, CFG.PetalHot], [0.4, CFG.Petal], [1, CFG.Magenta]]), Transparency: ns([[0, 0.8], [1, 0.9]]), LightEmission: 1, Brightness: 1, Flipbook: true }),
    };
    bloom.shell = host('ball', PARK.clone(), new V3(6.4, 6.4, 6.4));
    const gather = (tex, p) => emitter(bloom.shell, tex, { ...p, Shape: 'Sphere', ShapeStyle: 'Surface', ShapeInOut: 'Inward', Enabled: false });
    bloom.em.gather = gather('streak', { ...VP, Rate: 70, Lifetime: NR(0.5, 0.56), Speed: NR(5.6, 6.2), Squash: -1.1, Size: ns([[0, 0.03], [0.6, 0.2, 0.08], [1, 0]]), Color: cs([[0, CFG.Magenta], [0.6, CFG.Petal], [1, WHITE]]), Transparency: ns([[0, 1], [0.3, 0.2], [1, 0]]), LightEmission: 1, Brightness: 2.4 });
    bloom.em.gatherDots = gather('dot', { Rate: 45, Lifetime: NR(0.7, 0.85), Speed: NR(3.8, 4.4), Size: ns([[0, 0.02], [0.5, 0.1, 0.04], [1, 0.02]]), Color: cs([[0, CFG.Gold], [1, CFG.PetalHot]]), Transparency: ns([[0, 1], [0.25, 0.1], [1, 0]]), LightEmission: 1, Brightness: 2.6 });

    bloom.ribbons = [1, 2, 3, 4, 5].map(i => {
      const col = [CFG.PetalHot, CFG.Petal, CFG.Gold, CFG.Magenta, WHITE][i - 1];
      const r = { pos: PARK.clone(), h: 0.085, phase: i * Math.PI * 2 / 4, core: i === 5 };
      r.trail = newTrail({ Lifetime: i === 5 ? 0.35 : 0.75, MinLength: 0.1, Color: cs([[0, WHITE], [0.1, col], [1, CFG.Magenta]]), Transparency: ns([[0, 0.5], [0.1, 0.2], [0.5, 0.5], [1, 1]]), WidthScale: ns([[0, 0], [0.12, 1], [1, 0.1]]), Brightness: i === 5 ? 1.6 : 1.1, tex: i === 5 ? 'electric' : 'flow' },
        () => [r.pos.clone().add(new V3(0, r.h, 0).applyQuaternion(r.q || Q0)), r.pos.clone().add(new V3(0, -r.h, 0).applyQuaternion(r.q || Q0))]);
      return r;
    });
    addUpdater(dt => { bloomUpdate(dt); return true; });
  }
  const ribbons = on => { for (const r of bloom.ribbons) { if (on) r.trail.Clear(); r.trail.Enabled = on; } };
  const emitBloom = (names, on) => { for (const n of names) bloom.em[n].Enabled = on; };
  function hideBloom() {
    bloom.visible = bloom.detached = bloom.threading = false;
    for (const pt of bloom.petals) pt.part.visible = false;
    bloom.stamen.visible = false;
    bloom.anchorHost.pos.copy(PARK); bloom.shell.pos.copy(PARK);
    park(bloom.halo); park(bloom.starP); park(bloom.flare);
    setLight(bloom.light, 0);
    ribbons(false);
    emitBloom(['pollen', 'shed', 'mist', 'gather', 'gatherDots'], false);
  }
  const _q = new THREE.Quaternion(), _q2 = new THREE.Quaternion(), AX = new V3(1, 0, 0), AZ = new V3(0, 0, 1);
  function bloomUpdate(dt) {
    if (!bloom.visible) return;
    bloom.t += dt;
    const t = bloom.t, s = bloom.scale, w = bloom.wilt;
    bloom.spin += dt * bloom.spinSpeed;
    const q = bloom.cf.q.clone().multiply(_q.setFromAxisAngle(UP, bloom.spin)), pos = bloom.cf.p;
    for (let layer = 1; layer <= 3; layer++) {
      const o = c01(bloom.open * 1.25 - (layer - 1) * 0.12);
      const open = lerp(0.1, [1.18, 0.86, 0.5][layer - 1], o) + Math.sin(t * 2.1 + layer) * 0.025;
      const curl = lerp(-0.42, [0.62, 0.42, 0.2][layer - 1], o) - w * 1.5;
      deformPetal(MESH.petal[layer - 1], open, curl, lerp(0.95, 0.42, o) + w * 0.5, 0.035 + w * 0.12);
    }
    const tint = lerpC(WHITE, rgb(84, 40, 66), c01(w * 1.15));
    const emit = lerpC(rgb(255, 176, 210), CFG.Coral, c01(w * 1.4));
    const strength = lerp(0.4 + 0.35 * bloom.glow, 5 + 24 * bloom.burn, w);
    for (const m of MESH.petal) { lin(tint, m.mat.color); lin(emit, m.mat.emissive); m.mat.emissiveIntensity = strength * 0.55; }
    for (const pt of bloom.petals) {
      pt.part.visible = true;
      if (bloom.detached) continue;
      pt.part.quaternion.copy(q).multiply(_q.setFromAxisAngle(UP, pt.az)).multiply(_q2.setFromAxisAngle(AZ, pt.tilt));
      pt.part.position.copy(pos).add(new V3(0, 0, 0.045 * s).applyQuaternion(pt.part.quaternion));
      pt.part.scale.setScalar(s * pt.size);
    }
    bloom.stamen.visible = true;
    if (!bloom.detached) {
      bloom.stamen.position.copy(pos); bloom.stamen.quaternion.copy(q);
      bloom.stamen.scale.setScalar(s * 0.9 * smooth(0.15, 0.8, bloom.open) * (1 - w * 0.6) + 0.001);
      lin(lerpC(rgb(255, 176, 92), CFG.Magenta, w), bloom.stamen.material.color).multiplyScalar(NEON_GAIN);
    }
    bloom.anchorHost.pos.copy(pos); bloom.anchorHost.quat.copy(q);
    const pulse = 1 + 0.06 * Math.sin(t * 17) + 0.06 * noise(t * 5, 2.2, 0.7);
    const g = bloom.glow * (1 - w);
    faceCamera(bloom.halo, pos, s * 5.2 * pulse, s * 5.2 * pulse, s * 0.6);
    bloom.halo.tint(lerpC(CFG.Petal, CFG.Magenta, w));
    bloom.halo.set(c01(0.12 + g * 0.14 + w * 0.34), 0.8 + g * 0.35);
    faceCamera(bloom.starP, pos, s * 4.4 * pulse, s * 4.4 * pulse, s * 0.4);
    bloom.starP.set(c01(g * 0.2), 1.4 + g * 0.8);
    faceCamera(bloom.flare, pos, s * 15 * pulse, s * 0.7, s * 0.3);
    bloom.flare.set(c01(g * 0.24), 1.6 + g * 0.6);
    bloom.light.position.copy(pos);
    setLight(bloom.light, (0.5 + g * 1.1) * (1 - w * 0.7) * pulse, lerpC(rgb(255, 160, 200), CFG.Coral, w), clamp(9 + s * 16, 8, 60));
    if (bloom.threading) return;
    for (const r of bloom.ribbons) {
      const a = r.phase + t * 15, rr = r.core ? 0 : s * 0.95;
      r.pos.set(Math.cos(a) * rr, 0, Math.sin(a) * rr).applyQuaternion(bloom.cf.q).add(pos);
      r.q = bloom.cf.q;
      r.h = (r.core ? 0.9 : 0.28) * s;
    }
  }

  /* ================= DAS SCHWARZE LOCH ================= */
  const hole = { active: false, pos: new V3(), R: 0, t: 0, core: 0, photon: 0, inner: 0, mid: 0, outer: 0, arc: 0, jets: 0, pull: 0, heat: 1, collapse: 0, basis: new THREE.Quaternion(), reach: 0 };
  function ringMaterial(maps, glow) {
    return new THREE.ShaderMaterial({
      uniforms: { map: { value: TEX['polar' + maps] }, mask: { value: TEX['polarMask' + maps] }, tint: { value: lin(rgb(255, 226, 214)) }, strength: { value: glow }, opacity: { value: 0 } },
      vertexShader: 'varying vec2 vUv; void main(){ vUv = uv; gl_Position = projectionMatrix * modelViewMatrix * vec4(position,1.0); }',
      fragmentShader: `uniform sampler2D map, mask; uniform vec3 tint; uniform float strength, opacity; varying vec2 vUv;
        void main(){ vec4 c = texture2D(map, vUv); float m = texture2D(mask, vUv).r;
          gl_FragColor = vec4(c.rgb * (0.3 + m * strength * tint * 0.9), c.a * opacity); }`,
      transparent: true, depthWrite: false, side: THREE.DoubleSide,
    });
  }
  function buildHole() {
    hole.sphere = new THREE.Mesh(MESH.sphere, new THREE.MeshBasicMaterial({ color: 0x000000, fog: false }));
    hole.sphere.castShadow = true; hole.sphere.visible = false; scene.add(hole.sphere);
    hole.glow = lightPanel('glow', rgb(190, 34, 104), 1);
    hole.glowHot = lightPanel('glow', CFG.Coral, 1.4);
    hole.lens = lightPanel('lens', rgb(226, 214, 255), 1.6);
    hole.halo = lightPanel('halo', WHITE, 2.4);
    hole.halo2 = lightPanel('halo', rgb(255, 190, 170), 1.6);
    hole.ring = lightPanel('photon', WHITE, 5);
    hole.flare = lightPanel('flare', rgb(255, 196, 176), 2);
    hole.star = lightPanel('star', WHITE, 4);
    hole.discs = [
      { panel: lightPanel('disc', WHITE, 1.5, true), speed: 0.55, scale: 1, h: 0, bright: 1.5, key: 'mid' },
      { panel: lightPanel('disc', rgb(255, 226, 206), 1.9, true), speed: 1.5, scale: 0.62, h: 0.012, bright: 1.9, key: 'inner' },
      { panel: lightPanel('disc', rgb(255, 150, 176), 1, true), speed: 0.28, scale: 1.34, h: -0.014, bright: 1, key: 'outer' },
    ];
    hole.rings = [
      { key: 'inner', scale: 0.62, speed: 1.9, maps: 1, glow: 3, h: 0.03 },
      { key: 'mid', scale: 0.92, speed: 0.95, maps: 2, glow: 2.2, h: -0.03 },
      { key: 'outer', scale: 1.24, speed: 0.45, maps: 1, glow: 1.5, h: 0.045 },
    ].map((def, i) => {
      def.part = new THREE.Mesh(MESH.ring[i], ringMaterial(def.maps, def.glow));
      def.part.visible = false; scene.add(def.part);
      return def;
    });
    hole.light = PointLight(rgb(255, 150, 110), 0, 60, true);

    hole.shell = host('ball', PARK.clone(), new V3(1, 1, 1));
    const shell = (tex, p) => emitter(hole.shell, tex, { ...p, Shape: 'Sphere', ShapeStyle: 'Surface', ShapeInOut: 'Inward', Enabled: false });
    hole.em = {
      infall: shell('streak', { ...VP, Rate: 150, Lifetime: NR(0.56, 0.62), Speed: NR(40, 60), Squash: -1.2, Size: ns([[0, 0.4], [0.5, 1.5, 0.5], [1, 0]]), Color: cs([[0, CFG.Magenta], [0.6, CFG.Coral], [1, WHITE]]), Transparency: ns([[0, 1], [0.25, 0.2], [1, 0.1]]), LightEmission: 1, Brightness: 3 }),
      petals: shell('petalSprite', { Rate: 60, Lifetime: NR(0.95, 1.1), Speed: NR(28, 42), Rotation: NR(0, 360), RotSpeed: NR(-300, 300), Size: ns([[0, 0.9, 0.4], [1, 0.1]]), Color: cs([[0, CFG.Petal], [1, CFG.Coral]]), Transparency: ns([[0, 1], [0.2, 0], [1, 0.1]]), LightEmission: 0.6, Brightness: 2 }),
      smoke: shell('erode', { Rate: 26, Lifetime: NR(1, 1.7), Speed: NR(14, 24), Rotation: NR(0, 360), RotSpeed: NR(-60, 60), Size: ns([[0, 9, 3], [1, 3, 1]]), Color: cs([[0, CFG.Plum], [0.6, CFG.Magenta], [1, CFG.Coral]]), Transparency: ns([[0, 0.72], [1, 0.86]]), LightEmission: 0.7, Brightness: 1.2, Flipbook: true }),
    };
    hole.orbiters = [];
    for (let i = 0; i < 16; i++) {
      const col = [CFG.Gold, CFG.Coral, CFG.Magenta, CFG.PetalHot][i % 4];
      const o = { pos: PARK.clone(), w: 0.1, th: Math.random() * 6.28, r: 1.5 + Math.random() * 3.2, dr: 0.35 + Math.random() * 0.5, h: (Math.random() - 0.5) * 0.22, on: false };
      o.trail = newTrail({ Lifetime: 0.55, MinLength: 0.2, Color: cs([[0, col], [0.4, col], [1, CFG.Magenta]]), Transparency: ns([[0, 0.7], [0.15, 0.25], [0.5, 0.55], [1, 1]]), WidthScale: ns([[0, 0], [0.2, 1], [1, 0]]), Brightness: 1.1, tex: 'flow' },
        () => { const up = new V3(0, o.w, 0).applyQuaternion(hole.basis); return [o.pos.clone().add(up), o.pos.clone().sub(up)]; });
      hole.orbiters.push(o);
    }
    const inBase = v => v.clone().applyQuaternion(hole.basis).add(hole.pos);
    const axis = () => new V3(1, 0, 0).applyQuaternion(hole.basis);
    const JET = [
      { tex: 'flow', width: 1.7, speed: 1.1, bright: 1.1, a: 0.5, hot: CFG.Magenta, cold: CFG.Plum },
      { tex: 'flow', width: 0.44, speed: 2.4, bright: 1.3, a: 0.15, hot: CFG.PetalHot, cold: CFG.Magenta },
      { tex: 'electric', width: 0.8, speed: 3.4, bright: 1.6, a: 0.4, hot: CFG.Gold, cold: CFG.Coral },
    ];
    const newBeam = p => { const b = new Beam(p); beams.push(b); return b; };
    hole.jets3 = [];
    for (let i = 1; i <= 6; i++) {
      const sgn = i <= 3 ? 1 : -1, j = JET[(i - 1) % 3], a1 = new V3();
      const beam = newBeam({ a0: () => [hole.pos.clone(), axis()], a1: () => [inBase(a1), axis()], Segments: 20, TextureLength: 1.5, TextureSpeed: j.speed, tex: j.tex,
        Color: cs([[0, WHITE], [0.25, j.hot], [1, j.cold]]), Transparency: ns([[0, 1], [0.1, j.a], [0.45, lerp(j.a, 1, 0.45)], [1, 1]]), Brightness: j.bright });
      hole.jets3.push({ beam, a1, sgn, width: j.width });
    }
    hole.arcs = [];
    for (let i = 1; i <= 6; i++) {
      const a0 = new V3(), a1 = new V3();
      const beam = newBeam({ a0: () => [inBase(a0), axis()], a1: () => [inBase(a1), axis()], Segments: 16, TextureSpeed: i % 2 === 0 ? 4 : -4, tex: 'electric',
        Color: cs([[0, CFG.Gold], [0.5, WHITE], [1, CFG.Coral]]), Transparency: ns([[0, 0.4], [0.5, 0], [1, 0.4]]), Brightness: 2.2 });
      hole.arcs.push({ beam, a0, a1 });
    }
    hole.streams = [];
    for (let i = 1; i <= 7; i++) {
      const s = { p: new V3(), dir: new V3(0, 1, 0), seed: i * 1.7, ang: i / 7 * Math.PI * 2 };
      s.beam = newBeam({ a0: () => [s.p.clone(), s.dir.clone()], a1: () => [hole.pos.clone(), axis()], Segments: 40, TextureLength: 2.2, TextureSpeed: 0.7 + i * 0.09, tex: 'flow',
        Color: cs([[0, rgb(84, 62, 92)], [0.6, CFG.Magenta], [1, CFG.Coral]]), Transparency: ns([[0, 1], [1, 1]]), LightEmission: 0.75, Brightness: 1.6, Width0: 9, Width1: 1.5 });
      hole.streams.push(s);
    }
    addUpdater(dt => { holeUpdate(dt); return true; });
  }
  const holeEmit = (names, on) => { for (const n of names) hole.em[n].Enabled = on; };
  let sheen, sheenPool, sigil, arcClock = 0;
  function holeUpdate(dt) {
    if (!hole.active) return;
    hole.t += dt;
    const t = hole.t, R = Math.max(hole.R, 0.02), pos = hole.pos;
    const wob = 1 + 0.012 * Math.sin(t * 9) + 0.02 * noise(t * 3, 1.1, 0.3);
    const normal = new V3(0, 1, 0).applyQuaternion(hole.basis);
    const fade = 1 - hole.collapse, h = hole.heat;
    hole.sphere.visible = true;
    hole.sphere.position.copy(pos); hole.sphere.quaternion.copy(hole.basis); hole.sphere.scale.setScalar(R * wob);
    const reach = Math.max(R * 4.5, 24);
    hole.shell.size.setScalar(reach * 2); hole.shell.pos.copy(pos); hole.shell.quat.copy(hole.basis);
    if (Math.abs(reach - hole.reach) > 1.5) {
      hole.reach = reach;
      hole.em.infall.Speed = NR(reach / 0.66, reach / 0.6);
      hole.em.petals.Speed = NR(reach / 1.25, reach / 1.05);
      hole.em.smoke.Speed = NR(reach / 2.1, reach / 1.7);
    }
    const D = R * CFG.DiscScale;
    const g = Math.max(hole.inner, hole.photon * 0.35);
    faceCamera(hole.glow, pos, D * 4.6, D * 4.0, R * 1.2, normal); hole.glow.set(0.32 * g * fade, 0.7 * h);
    faceCamera(hole.glowHot, pos, D * 2.1, D * 1.7, R * 0.9, normal); hole.glowHot.set(0.3 * g * fade, 0.9 * h);
    faceCamera(hole.lens, pos, R * 12, R * 12, R * 0.6, normal); hole.lens.set(0.42 * hole.arc * fade);
    const hs = R * 2 / 0.36 * wob;
    faceCamera(hole.halo2, pos, hs * 1.12, hs * 1.16, R * 0.12, normal); hole.halo2.set(0.45 * hole.arc * fade, 0.9 * h);
    faceCamera(hole.halo, pos, hs, hs, R * 0.06, normal); hole.halo.set(0.95 * hole.arc * fade, 1.5 * h);
    const ps = R * 2 * 1.045 / 0.9 * wob;
    faceCamera(hole.ring, pos, ps, ps, R * 0.03, normal); hole.ring.set(hole.photon * fade, (2.8 + Math.sin(t * 13) * 0.4) * h);
    faceCamera(hole.flare, pos, R * 17 * (0.94 + 0.06 * Math.sin(t * 7)), R * 0.8, R * 0.2); hole.flare.set(0.34 * hole.inner * fade, 1.6 * h);
    const birth = hole.core * (1 - smooth(1.2, 4, R));
    faceCamera(hole.star, pos, 9 * birth + 0.1, 9 * birth + 0.1, 0.4); hole.star.set(0.85 * birth * fade);

    for (const d of hole.discs) {
      const k = hole[d.key], s = D * 2 * d.scale * lerp(0.34, 1, outCubic(k)), m = d.panel.m;
      m.scale.set(Math.max(s, 0.05), 1, Math.max(s, 0.05));
      m.position.set(0, d.h * R, 0).applyQuaternion(hole.basis).add(pos);
      m.quaternion.copy(hole.basis).multiply(_q.setFromAxisAngle(UP, t * d.speed + d.scale * 3));
      d.panel.set(k * fade, d.bright * h * (0.92 + 0.08 * Math.sin(t * 5 + d.scale * 9)));
    }
    hole.rings.forEach((d, idx) => {
      const i = idx + 1, k = hole[d.key], s = D * d.scale * lerp(0.42, 1, outCubic(k)), m = d.part;
      m.scale.set(Math.max(s, 0.01), Math.max(s * 0.55, 0.01), Math.max(s, 0.01));
      m.position.set(0, d.h * R, 0).applyQuaternion(hole.basis).add(pos);
      m.quaternion.copy(hole.basis).multiply(_q.setFromEuler(new THREE.Euler(Math.sin(t * 0.4 + i) * 0.03, t * d.speed + i, Math.cos(t * 0.33 + i) * 0.03, 'XYZ')));
      m.material.uniforms.opacity.value = 0.96 * k * fade;
      m.material.uniforms.strength.value = d.glow * h;
      m.visible = k * fade > 0.003;
    });
    const bright = (hole.inner * 0.3 + hole.mid * 0.35 + hole.outer * 0.35) * fade;
    hole.light.position.copy(pos);
    setLight(hole.light, bright * 4 * h + hole.photon * 0.6 * fade);

    for (const o of hole.orbiters) {
      const on = (hole.inner > 0.3 || hole.core > 0.35) && hole.collapse < 0.35;
      const Ro = Math.max(R, 2.1 * (1 - hole.photon));
      if (on) {
        o.r -= dt * o.dr * (1 + 1.6 / o.r);
        if (o.r < 1.05) { o.r = 2.4 + Math.random() * 2.6 * (0.5 + hole.outer * 0.5); o.th = Math.random() * 6.28; o.trail.Clear(); }
        o.th += dt * 7.5 / o.r ** 1.5;
        o.pos.set(Math.cos(-o.th) * o.r * Ro, o.h * Ro * (o.r - 1) * 0.4, Math.sin(-o.th) * o.r * Ro).applyQuaternion(hole.basis).add(pos);
        o.w = Ro * 0.03 * o.r;
      }
      if (on !== o.on) { o.on = on; o.trail.Clear(); o.trail.Enabled = on; }
    }
    for (const j of hole.jets3) {
      const k = hole.jets * fade;
      j.beam.Enabled = k > 0.02;
      j.a1.set(0, j.sgn * R * 9 * k, 0);
      const w = R * j.width * k * (0.9 + 0.1 * Math.sin(t * 21 + j.sgn));
      j.beam.Width0 = w * 0.45; j.beam.Width1 = w * 1.7;
    }
    arcClock += dt;
    if (arcClock > 0.05) {
      arcClock = 0;
      for (const a of hole.arcs) {
        const on = hole.inner > 0.4 && hole.collapse < 0.3 && Math.random() < 0.5;
        a.beam.Enabled = on;
        if (!on) continue;
        const th = Math.random() * 6.28, r0 = R * (1.35 + Math.random() * 0.3), r1 = R * (1.5 + Math.random() * 0.8), dth = 0.35 + Math.random() * 0.7;
        a.a0.set(Math.cos(th) * r0, 0, Math.sin(th) * r0);
        a.a1.set(Math.cos(th + dth) * r1, R * (Math.random() - 0.5) * 0.3, Math.sin(th + dth) * r1);
        a.beam.CurveSize0 = (Math.random() - 0.5) * R * 0.8; a.beam.CurveSize1 = (Math.random() - 0.5) * R * 0.8;
        a.beam.Width0 = R * 0.16; a.beam.Width1 = R * 0.1;
      }
    }
    const foot = new V3(pos.x, FLOOR_Y, pos.z);
    for (const s of hole.streams) {
      const k = hole.pull * fade;
      s.beam.Enabled = k > 0.02;
      if (!s.beam.Enabled) continue;
      const a = s.ang + t * 0.22, rr = 34 + 12 * Math.sin(s.seed * 3 + t * 0.3);
      s.p.copy(foot).add(new V3(Math.cos(a) * rr, 0.4, Math.sin(a) * rr));
      s.dir.set(-Math.sin(a) * 0.9, 0.8, Math.cos(a) * 0.9).normalize();
      s.beam.CurveSize0 = 46; s.beam.CurveSize1 = R * 2.6;
      s.beam.Width0 = 8 + 3 * Math.sin(t + s.seed); s.beam.Width1 = R * 0.5;
      const o = 1 - 0.42 * k;
      s.beam.Transparency = ns([[0, 1], [0.16, o], [0.7, lerp(o, 1, 0.25)], [0.96, 1], [1, 1]]);
    }
    // nasser Steinboden: gestreckte Spiegelung in Richtung Kamera
    const flat = new V3(camera.position.x - foot.x, 0, camera.position.z - foot.z);
    if (flat.length() > 4 && bright > 0.01) {
      const len = flat.length() * 0.96, d = flat.normalize();
      sheen.m.scale.set(len * 0.62, 1, len);
      sheen.m.position.copy(foot).addScaledVector(d, len * 0.5); sheen.m.position.y = 0.16;
      sheen.m.rotation.set(0, Math.atan2(-d.x, -d.z), 0);
      sheen.set(0.55 * bright, 1.1 * h);
      sheenPool.m.scale.set(150, 1, 150);
      sheenPool.m.position.set(foot.x, 0.14, foot.z);
      sheenPool.set(0.3 * bright);
    } else { park(sheen); park(sheenPool); }
  }
  function hideHole() {
    hole.active = false;
    for (const k of ['core', 'photon', 'inner', 'mid', 'outer', 'arc', 'jets', 'pull', 'collapse']) hole[k] = 0;
    hole.R = 0; hole.heat = 1;
    hole.sphere.visible = false; hole.shell.pos.copy(PARK);
    for (const p of [hole.glow, hole.glowHot, hole.lens, hole.halo, hole.halo2, hole.ring, hole.flare, hole.star, sheen, sheenPool]) park(p);
    for (const d of hole.discs) park(d.panel);
    for (const d of hole.rings) d.part.visible = false;
    for (const o of hole.orbiters) { o.trail.Enabled = false; o.on = false; }
    for (const list of [hole.jets3, hole.arcs, hole.streams]) for (const b of list) b.beam.Enabled = false;
    setLight(hole.light, 0);
    holeEmit(['infall', 'petals', 'smoke'], false);
  }

  /* ---------------- Angesaugte Felsen (Pool 34) ---------------- */
  const rockPool = [], rainPool = [];
  function buildPools() {
    for (let i = 0; i < 34; i++) { const m = addMesh(MESH.rock[i % 5], stone([0.8, 0.74, 0.86])); m.visible = false; rockPool.push(m); }
    for (let i = 0; i < 84; i++) {
      const mat = petalMaterial(WHITE);
      lin(rgb(255, 170, 205), mat.emissive); mat.emissiveIntensity = 1.2 * 0.55;
      const m = addMesh(MESH.petalStatic[i % 3], mat);
      m.visible = false; rainPool.push(m);
    }
    for (let i = 0; i < 40; i++) sparkPool.push(newSpark());
    for (let i = 0; i < 3; i++) {
      const m = new THREE.Mesh(new THREE.SphereGeometry(0.5, 48, 32), glassMat(rgb(255, 232, 240)));
      m.renderOrder = 5; m.visible = false; scene.add(m); glassPool.push(m);
    }
  }
  function liftRock() {
    const p = rockPool.pop();
    if (!p) return;
    const foot = new V3(hole.pos.x, FLOOR_Y, hole.pos.z);
    const a = Math.random() * 6.28, d = 12 + Math.random() * 62, s = 0.5 + Math.random() ** 2 * 3.4;
    const from = foot.clone().add(new V3(Math.cos(a) * d, s * 0.3, Math.sin(a) * d));
    const spin = randUnit(), swirl = 1.6 + Math.random() * 1.4;
    let shaken = false;
    animate(2.6 + Math.random() * 1.6, t => {
      p.visible = true;
      if (t < 0.2) {
        const j = t / 0.2;
        p.position.copy(from).add(new V3((Math.random() - 0.5) * 0.14 * j, j * 0.1, (Math.random() - 0.5) * 0.14 * j));
        p.quaternion.setFromAxisAngle(UP, a);
        p.scale.setScalar(s);
        return;
      }
      if (!shaken) { shaken = true; burst('dust', from, 3); }
      const k = (t - 0.2) / 0.8, e = k ** 2.1, top = hole.pos;
      const ang = a + swirl * k * k * 3, rr = d * (1 - e), y = lerp(from.y, top.y, k ** 1.7);
      p.position.set(top.x + Math.cos(ang) * rr, y, top.z + Math.sin(ang) * rr);
      const pullIn = smooth(0.72, 1, k);
      const dir = top.clone().sub(p.position);
      if (dir.length() > 0.1) dir.normalize(); else dir.copy(UP);
      const u = basis(dir)[0];
      p.quaternion.setFromAxisAngle(spin, k * 9).slerp(fromMatrix(_q, u, dir, u.clone().cross(dir)), pullIn);
      p.scale.set(s * (1 - pullIn * 0.85), Math.max(0.01, s * (1 + pullIn * 3) * (1 - smooth(0.93, 1, k))), s * (1 - pullIn * 0.85));
    }, () => { p.visible = false; rockPool.push(p); });
  }
  function dropPetal(from, vel0, drift) {
    const p = rainPool.pop();
    if (!p) return;
    const pos = from.clone(), size = 0.38 + Math.random() * 0.42, seed = Math.random() * 50, yaw = Math.random() * 6.28;
    const vel = vel0.clone(), rest = new THREE.Quaternion(), lie = new THREE.Quaternion(), restP = new V3(), lieP = new V3();
    let landed = null, age = 0;
    addUpdater(dt => {
      age += dt;
      p.visible = true;
      if (landed === null) {
        const goal = new V3(noise(age * 0.9, seed, 1) * 9, -5.2 - 2 * Math.sin(age * 2.6 + seed), noise(age * 0.9, seed, 7) * 9).add(drift);
        vel.lerp(goal, 1 - Math.exp(-dt * 1.9));
        pos.addScaledVector(vel, dt);
        const flap = age * 2.4 + seed;
        p.position.copy(pos);
        p.quaternion.setFromAxisAngle(UP, yaw + age * 0.9).multiply(_q.setFromEuler(new THREE.Euler(Math.sin(flap) * 1.1 + 1.2, 0, Math.cos(flap * 0.8) * 0.8, 'XYZ')));
        p.scale.setScalar(size);
        if (pos.y < FLOOR_Y + 0.05) { landed = age; rest.copy(p.quaternion); restP.copy(p.position); }
      } else {
        const k = age - landed, e = smooth(0, 0.35, k);
        lie.setFromAxisAngle(UP, yaw).multiply(_q.setFromAxisAngle(AX, Math.PI / 2 - 0.5));
        p.quaternion.copy(rest).slerp(lie, e);
        p.position.copy(restP).lerp(lieP.set(pos.x, FLOOR_Y + 0.03, pos.z), e);
        const out = smooth(3.2, 4.6, k);
        p.scale.setScalar(size * (1 - out) + 0.001);
        p.material.emissiveIntensity = (1.2 + out * 5) * 0.55;
      }
      if (age > 16 || (landed !== null && age - landed > 4.6)) {
        p.material.emissiveIntensity = 1.2 * 0.55;
        p.visible = false; rainPool.push(p);
        return false;
      }
      return true;
    });
  }

  /* ================= CHARAKTER (R15 Blocky, alle Gelenke) ================= */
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
    rig.joints = {};
    const joint = (key, parent, x, y, z) => {
      const g = new THREE.Group(); g.position.set(x, y, z); parent.add(g);
      rig.joints[key] = { g, y };
      return g;
    };
    const root = new THREE.Group(); scene.add(root);
    rig.root = { obj: root, p: new V3(0, FLOOR_Y + 3, 46), vel: new V3(), yaw: 0 };
    const lower = joint('root', root, 0, -0.8, 0);
    part(lower, new V3(2, 0.4, 1), new V3(), blue);
    const waist = joint('waist', lower, 0, 0.2, 0);
    part(waist, new V3(2, 1.6, 1), new V3(0, 0.8, 0), blue);
    const neck = joint('neck', waist, 0, 1.6, 0);
    const prof = [], hr = 0.6, hh = 0.6, rr = 0.18;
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
    head.add(new THREE.Mesh(new THREE.CylinderGeometry(0.605, 0.605, 0.9, 24, 1, true, Math.PI - 1.1, 2.2),
      new THREE.MeshStandardMaterial({ map: ft, transparent: true, roughness: 0.6, polygonOffset: true, polygonOffsetFactor: -2 })));
    for (const [side, s] of [[1, 'r'], [-1, 'l']]) {
      const sh = joint(s + 's', waist, side, 1.36, 0);
      part(sh, new V3(1, 1.2, 1), new V3(0.5 * side, -0.39, 0), yellow);
      const el = joint(s + 'e', sh, 0.5 * side, -0.99, 0);
      part(el, new V3(1, 0.5, 1), new V3(0, -0.25, 0), yellow);
      const wr = joint(s + 'w', el, 0, -0.5, 0);
      const hand = part(wr, new V3(1, 0.3, 1), new V3(0, -0.15, 0), yellow);
      if (side === 1) rig.rHand = hand;
      const hip = joint(s + 'h', lower, 0.5 * side, -0.2, 0);
      part(hip, new V3(1, 1.2, 1), new V3(0, -0.6, 0), green);
      const knee = joint(s + 'k', hip, 0, -1.2, 0);
      part(knee, new V3(1, 0.6, 1), new V3(0, -0.3, 0), green);
      const ankle = joint(s + 'a', knee, 0, -0.6, 0);
      part(ankle, new V3(1, 0.2, 1), new V3(0, -0.1, 0), green);
    }
    rig.highlight = { OutlineColor: CFG.Petal, OutlineTransparency: 0.8, mat: olMat };
    rig.weight = 0; rig.to = null; rig.from = {}; rig.cur = {}; rig.t = 1; rig.dur = 1; rig.ease = outCubic;
  }
  const A = (x = 0, y = 0, z = 0) => ({ q: new THREE.Quaternion().setFromEuler(new THREE.Euler(rad(x), rad(y), rad(z), 'XYZ')), y: 0 });
  const ID = A();
  const STANCE = { rh: A(-20), rk: A(-10), ra: A(30), lh: A(30), lk: A(-45), la: A(15) };
  const pose = (dy, j) => ({ ...STANCE, root: { q: ID.q, y: dy }, ...j });
  const POSES = {
    channel: pose(-0.12, { waist: A(4, 10), neck: A(-10, -8), rs: A(48, 0, 6), re: A(52, -90, 0), rw: A(-12), ls: A(-8, 0, -16), le: A(28), lw: A(0) }),
    charge: pose(-0.16, { waist: A(-2, 14), neck: A(4, -10), rs: A(62, 0, 4), re: A(46, -90, 0), rw: A(-8), ls: A(58, 0, 14), le: A(70, 60, 0), lw: A(-10) }),
    windup: pose(-0.24, { waist: A(8, -38), neck: A(4, 30), rs: A(-38, 0, 22), re: A(104, -40, 0), rw: A(-30), ls: A(84, 0, -6), le: A(12), lw: A(20) }),
    throw: pose(-0.18, { waist: A(-12, 34), neck: A(16, -26), rs: A(126, 0, 2), re: A(4, -40, 0), rw: A(24), ls: A(-34, 0, -28), le: A(36), lw: A(0) }),
    watch: pose(-0.1, { waist: A(6, 8), neck: A(20, -4), rs: A(8, 0, 12), re: A(24), rw: A(0), ls: A(-4, 0, -12), le: A(20), lw: A(0) }),
    brace: pose(-0.26, { waist: A(-14, 16), neck: A(18, -10), rs: A(92, 0, -26), re: A(86, 0, 0), rw: A(0), ls: A(18, 0, -26), le: A(30), lw: A(0) }),
  };
  function setPose(name, dur, ease) {
    rig.from = {};
    for (const k in rig.cur) rig.from[k] = { q: rig.cur[k].q.clone(), y: rig.cur[k].y };
    rig.to = name ? POSES[name] : false; rig.t = 0; rig.dur = dur; rig.ease = ease || outCubic;
  }
  function updateRig(dt) {
    const R = rig.root;
    R.p.addScaledVector(R.vel, dt * Math.max(T.timeScale, 0.03));
    R.vel.multiplyScalar(Math.exp(-dt * 11 * T.timeScale));
    R.obj.position.copy(R.p);
    R.obj.rotation.set(0, R.yaw, 0);
    if (rig.to !== null) {
      rig.t = Math.min(1, rig.t + dt * T.timeScale / rig.dur);
      const e = clamp(rig.ease(rig.t), 0, 1.15), target = rig.to;
      rig.weight = target ? Math.min(1, rig.weight + dt * 6) : 1 - rig.t;
      for (const k in rig.joints) {
        const from = rig.from[k] || ID, goal = target ? (target[k] || ID) : from;
        const cur = rig.cur[k] || (rig.cur[k] = { q: new THREE.Quaternion(), y: 0 });
        cur.q.copy(from.q).slerp(goal.q, Math.min(1, e));
        cur.y = lerp(from.y, goal.y, e);
        const j = rig.joints[k];
        j.g.quaternion.identity().slerp(cur.q, c01(rig.weight));
        j.g.position.y = j.y + cur.y * c01(rig.weight);
      }
      if (!target && rig.t >= 1) {
        for (const k in rig.joints) { rig.joints[k].g.quaternion.identity(); rig.joints[k].g.position.y = rig.joints[k].y; }
        rig.to = null; rig.cur = {};
      }
    }
    R.obj.updateMatrixWorld(true);
    const h = rig.highlight;
    h.mat.uniforms.res.value.set(W, H);
    lin(h.OutlineColor, h.mat.uniforms.color.value);
    h.mat.uniforms.alpha.value = 1 - h.OutlineTransparency;
  }
  const palm = () => rig.rHand.getWorldPosition(new V3()).add(new V3(0, -0.12, 0).applyQuaternion(rig.rHand.getWorldQuaternion(new THREE.Quaternion())));

  /* ================= KAMERA ================= */
  const cam = { yaw: 0, pitch: rad(-17), dist: 12.5, zoom: 1, trauma: 0, fovBase: 0, fovKick: 0, fovTarget: 0, speed: 0, t: 0, shot: null, focus: null, last: null };
  const addShake = a => { cam.trauma = Math.min(1, cam.trauma + a); };
  const holdShake = a => { cam.trauma = Math.max(cam.trauma, a); };
  function lookAt(eye, target) {
    _mat.lookAt(eye, target, UP);
    return { p: eye.clone(), q: new THREE.Quaternion().setFromRotationMatrix(_mat) };
  }
  const lerpCF = (a, b, t) => ({ p: a.p.clone().lerp(b.p, t), q: a.q.clone().slerp(b.q, t) });
  const camCF = () => ({ p: camera.position.clone(), q: camera.quaternion.clone() });
  function updateCamera(dt) {
    cam.t += dt;
    if (cam.shot) {
      const cf = cam.shot(dt * Math.max(T.timeScale, 0.25));
      if (cf.p.y < FLOOR_Y + 0.7) cf.p.y = FLOOR_Y + 0.7;
      camera.position.copy(cf.p); camera.quaternion.copy(cf.q);
    } else {
      const focus = rig.root.p.clone().add(new V3(0, 1.5, 0));
      const look = new V3(-Math.sin(cam.yaw) * Math.cos(cam.pitch), Math.sin(cam.pitch), -Math.cos(cam.yaw) * Math.cos(cam.pitch));
      camera.position.copy(focus).addScaledVector(look, -cam.dist * cam.zoom);
      camera.up.set(0, 1, 0);
      camera.lookAt(focus);
    }
    cam.fovKick *= Math.exp(-dt * 5);
    cam.fovBase += (cam.fovTarget - cam.fovBase) * (1 - Math.exp(-dt * 4));
    camera.fov = clamp(CFG.BaseFOV + cam.fovBase + cam.fovKick, 20, 115);
    camera.updateProjectionMatrix();
    const lookNow = camera.getWorldDirection(new V3());
    const turn = cam.last ? Math.acos(clamp(lookNow.dot(cam.last), -1, 1)) / Math.max(dt, 1 / 240) : 0;
    cam.last = lookNow;
    const want = turn < 14 ? clamp((turn - 0.5) * 1.7, 0, 5) : 0;
    post.motion.Size += (want - post.motion.Size) * (1 - Math.exp(-dt * 12));
    cam.trauma = Math.max(0, cam.trauma - dt * 1.4);
    const s = cam.trauma * cam.trauma;
    if (s > 0.0004) {
      const f = cam.t * 24;
      camera.translateX(noise(f, 0.3, 1.7) * s * 0.9); camera.translateY(noise(f, 5.1, 2.3) * s * 0.9);
      camera.rotateX(noise(f, 13.3, 6.6) * 0.045 * s); camera.rotateY(noise(f, 3.3, 8.2) * 0.03 * s); camera.rotateZ(noise(f, 9.7, 4.1) * 0.08 * s);
    }
    camera.updateMatrixWorld();
    const focus = cam.focus || rig.root.p;
    post.dof.FocusDistance += (camera.position.distanceTo(focus) - post.dof.FocusDistance) * (1 - Math.exp(-dt * 8));
  }
  const releaseCamera = () => { cam.shot = null; cam.focus = null; };

  /* ================= SCREEN OVERLAY ================= */
  const gui = { vig: { T: 0.2 }, flash: { T: 1 }, dark: { T: 1 }, caRed: { T: 1, x: 0 }, caCyan: { T: 1, x: 0 }, lines: Array.from({ length: 36 }, () => ({ vis: false })) };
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
  function chroma(k) {
    for (const [l, x] of [[gui.caRed, -14], [gui.caCyan, 14]]) {
      l.T = 1 - 0.6 * k; l.x = x * k;
      tween(l, 0.4, { T: 1, x: 0 });
    }
  }
  let grainPat = null;
  function drawOverlay() {
    const W = ovCanvas.width, H = ovCanvas.height, dpr = W / Math.max(1, ovCanvas.clientWidth);
    octx.setTransform(1, 0, 0, 1, 0, 0);
    octx.clearRect(0, 0, W, H);
    if (IMG) {
      octx.globalAlpha = c01(1 - gui.vig.T);
      octx.drawImage(IMG.vignette, 0, 0, W, H);
      if (!grainPat) grainPat = octx.createPattern(IMG.grain, 'repeat');
      for (const [tile, tr, j] of [[128, 0.955, 60], [97, 0.965, 48]]) {
        octx.save();
        octx.globalAlpha = 1 - tr;
        const sc = tile / 128 * dpr;
        octx.translate(-0.1 * W + Math.round((Math.random() * 2 - 1) * j) * dpr, -0.1 * H + Math.round((Math.random() * 2 - 1) * j) * dpr);
        octx.scale(sc, sc);
        octx.fillStyle = grainPat;
        octx.fillRect(0, 0, W * 1.3 / sc, H * 1.3 / sc);
        octx.restore();
      }
      for (const [l, img] of [[gui.caRed, tinted.red], [gui.caCyan, tinted.cyan]]) {
        if (l.T >= 0.999) continue;
        octx.globalAlpha = 1 - l.T;
        octx.drawImage(img, l.x * dpr, 0, W, H);
      }
      octx.globalAlpha = 1;
      for (const fr of gui.lines) {
        if (!fr.vis) continue;
        octx.save();
        octx.translate(fr.x * dpr, fr.y * dpr);
        octx.rotate(rad(fr.rot));
        const w = fr.w * dpr, h = fr.h * dpr, gr = octx.createLinearGradient(0, -h / 2, 0, h / 2), a = 1 - fr.T;
        gr.addColorStop(0, 'rgba(255,230,240,0)'); gr.addColorStop(0.4, `rgba(255,230,240,${a})`); gr.addColorStop(1, 'rgba(255,230,240,0)');
        octx.fillStyle = gr;
        octx.fillRect(-w / 2, -h / 2, w, h);
        octx.restore();
      }
      if (gui.dark.T < 0.999) { octx.globalAlpha = 1 - gui.dark.T; octx.fillStyle = '#000'; octx.fillRect(0, 0, W, H); }
      if (gui.flash.T < 0.999) { octx.globalAlpha = 1 - gui.flash.T; octx.fillStyle = 'rgb(255,240,246)'; octx.fillRect(0, 0, W, H); }
    }
    if (S.loadAlpha > 0.001) {
      octx.globalAlpha = S.loadAlpha;
      octx.fillStyle = 'rgb(7,4,9)'; octx.fillRect(0, 0, W, H);
      octx.fillStyle = 'rgb(255,200,220)';
      octx.font = `500 ${Math.round(13 * dpr)}px system-ui, -apple-system, sans-serif`;
      octx.textAlign = 'center'; octx.textBaseline = 'middle';
      octx.fillText(S.loadText, W / 2, H / 2);
      const bw = Math.min(260 * dpr, W * 0.7);
      octx.fillStyle = 'rgb(60,34,52)'; octx.fillRect(W / 2 - bw / 2, H * 0.57, bw, 2 * dpr);
      octx.fillStyle = 'rgb(255,150,196)'; octx.fillRect(W / 2 - bw / 2, H * 0.57, bw * S.loadFrac, 2 * dpr);
    }
    octx.globalAlpha = 1;
  }
  function updateSpeedLines() {
    const vw = ovCanvas.clientWidth, vh = ovCanvas.clientHeight;
    for (const fr of gui.lines) {
      fr.vis = cam.speed > 0.03 && Math.random() < 0.5;
      if (!fr.vis) continue;
      const ang = Math.random() * Math.PI * 2, rr = (0.3 + Math.random() * 0.35) * Math.max(vw, vh);
      fr.w = 1 + Math.floor(Math.random() * 3);
      fr.h = (0.08 + Math.random() * 0.26) * vh * cam.speed;
      fr.x = vw / 2 + Math.cos(ang) * rr; fr.y = vh / 2 + Math.sin(ang) * rr;
      fr.rot = ang * 180 / Math.PI + 90;
      fr.T = 1 - (0.2 + Math.random() * 0.4) * cam.speed;
    }
  }

  /* ================= TREFFER-FEEDBACK ================= */
  let stopToken = 0;
  const setEmitterSpeed = s => { for (const e of allEmitters) e.TimeScale = s; };
  function hitstop(dur) {
    const my = ++stopToken;
    T.timeScale = 0.03;
    setEmitterSpeed(0.05);
    delay(dur, () => { if (my === stopToken) { T.timeScale = 1; setEmitterSpeed(1); } });
  }
  function impact(dur, k, invert) {
    const f = CFG.FlashStrength;
    gui.flash.T = 1 - (invert ? 0.1 : 0.36) * k * f;
    tween(gui.flash, 0.24, { T: 1 });
    post.flash.Brightness = (invert ? -0.06 : 0.12) * k * f;
    post.flash.Contrast = (invert ? 1 : 0.35) * k * f;
    post.flash.Saturation = (invert ? -1 : -0.6) * k * f;
    tween(post.flash, 0.4, { Brightness: 0, Contrast: 0, Saturation: 0 });
    post.bloom.Intensity = mood.bloom + 1.2 * k;
    tween(post.bloom, 0.5, { Intensity: mood.bloom });
    post.blur.Size = 9 * k;
    tween(post.blur, 0.3, { Size: 0 });
    chroma(k);
    if (dur > 0) hitstop(dur);
  }

  /* ---------------- Rim-Licht ---------------- */
  const rimProps = { Brightness: 2.2 };
  let rimLight, rimTarget;
  function buildRim() {
    rimLight = new THREE.SpotLight(lin(rgb(255, 176, 208)), 2.2 * 7, 18, rad(40), 0.4, 1);
    rimTarget = new THREE.Object3D();
    scene.add(rimLight, rimTarget);
    rimLight.target = rimTarget;
  }

  /* ================= DER CAST ================= */
  function stageKick(k) {
    addShake(0.5 * k);
    cam.fovKick += 6 * k;
    post.bloom.Intensity = mood.bloom + 0.6 * k;
    tween(post.bloom, 0.4, { Intensity: mood.bloom });
    chroma(0.35 * k);
  }
  function stagePulse(k) {
    addShake(0.28 + 0.4 * k);
    cam.fovKick += 5 * k;
    hole.heat = 1.7;
    animate(0.7, a => { hole.heat = lerp(1.7, 1, outCubic(a)); });
    burst('bigSparks', hole.pos, 24 * k);
    post.bloom.Intensity = mood.bloom + 0.7 * k;
    tween(post.bloom, 0.6, { Intensity: mood.bloom });
    chroma(0.45 * k);
  }
  const grow = (key, dur, ease) => animate(dur, a => { hole[key] = (ease || outCubic)(a); });
  const bezier = (a, b, c, t) => a.clone().lerp(b, t).lerp(b.clone().lerp(c, t), t);
  function axisCF(pos, up) {
    const u = basis(up)[0];
    return { p: pos.clone(), q: fromMatrix(new THREE.Quaternion(), u, up, u.clone().cross(up)) };
  }
  const setCF = (cf, v) => { cf.p.copy(v.p); cf.q.copy(v.q); };

  async function runCast() {
    const R = rig.root;
    const fwd = camera.getWorldDirection(new V3());
    let flat = new V3(fwd.x, 0, fwd.z);
    flat = flat.length() > 0.01 ? flat.normalize() : new V3(0, 0, -1);
    R.yaw = Math.atan2(-flat.x, -flat.z);
    R.vel.set(0, 0, 0);
    const Bp = R.p.clone(), Byaw = R.yaw;
    const B = (x, y, z) => new V3(x, y, z).applyAxisAngle(UP, Byaw).add(Bp);
    const feet = new V3(R.p.x, FLOOR_Y, R.p.z);
    const right = new V3(1, 0, 0).applyAxisAngle(UP, Byaw);
    const P = feet.clone().addScaledVector(flat, CFG.FlightForward).addScaledVector(UP, CFG.FlightHeight);
    const hl = rig.highlight;
    updateRig(0);

    // 1. KEIMEN
    setMood('bloom', 0.7);
    cam.fovTarget = -16;
    setPose('channel', 0.55, inOut);
    tween(post.dof, 0.5, { NearIntensity: 0.35, FarIntensity: 0.4, InFocusRadius: 5 });
    tween(gui.vig, 0.6, { T: 0 });
    tween(hl, 0.8, { OutlineColor: CFG.PetalHot, OutlineTransparency: 0.45 });
    tween(rimProps, 0.8, { Brightness: 3 });
    sigil.m.position.set(feet.x, 0.12, feet.z); sigil.m.rotation.set(0, 0, 0);
    let holding = true, charge = 0;
    Object.assign(bloom, { visible: true, open: 0, wilt: 0, glow: 0, burn: 0, scale: 0.02, detached: false, spinSpeed: 0.8 });
    cam.focus = new V3();
    const holdUpd = () => {
      if (!holding) return false;
      const p = palm();
      const tilt = UP.clone().addScaledVector(flat, 0.22 * charge).lerp(UP, 0.4).normalize();
      setCF(bloom.cf, axisCF(p.clone().addScaledVector(UP, 0.16 + 0.1 * charge).addScaledVector(right, -0.04), tilt));
      cam.focus = p.clone().addScaledVector(UP, 0.35);
      bloom.shell.pos.copy(bloom.cf.p);
      return true;
    };
    updateRig(0); holdUpd();
    addUpdater(holdUpd);
    {
      let t = 0;
      cam.shot = dt => {
        t += dt;
        const a = inOut(c01(t / 2.6));
        const target = bloom.cf.p.clone().addScaledVector(UP, 0.22);
        const off = flat.clone().lerp(right, 0.28 + a * 0.34).normalize().multiplyScalar(lerp(4.8, 2.5, a)).addScaledVector(UP, lerp(0.35, 1.55, a));
        return lookAt(target.clone().add(off), target);
      };
    }
    bloom.threading = true;
    ribbons(true);
    let threadT = 0;
    addUpdater(dt => {
      if (!holding || threadT > 1.25) { bloom.threading = false; ribbons(false); return false; }
      threadT += dt;
      const k = c01(threadT / 1.2);
      bloom.ribbons.forEach((r, idx) => {
        const i = idx + 1, a = r.phase * 1.3 + k * 9, rr = lerp(3.4, 0.05, inOut(k)), y = lerp(0.2, 0, k);
        const from = feet.clone().add(new V3(Math.cos(a) * rr, y + 0.3 * i * (1 - k), Math.sin(a) * rr));
        r.pos.copy(from).lerp(bloom.cf.p.clone().add(new V3(Math.cos(a), 0, Math.sin(a)).multiplyScalar(rr * 0.6)), smooth(0.1, 1, k));
        r.q = null; r.h = 0.085;
      });
      return true;
    });
    animate(1.0, a => {
      const s = lerp(3, 11, outCubic(a));
      sigil.m.scale.set(s, 1, s);
      sigil.set(0.8 * a, 2.2);
    });
    emitBloom(['pollen', 'gather', 'gatherDots'], true);
    animate(0.8, a => { bloom.scale = lerp(0.02, 0.36, outBack(a)); });
    await scaledWait(0.85);

    animate(0.95, (a, dt) => {
      bloom.open = outBack(a) * 0.96;
      bloom.scale = lerp(0.36, 0.52, outCubic(a));
      bloom.glow = a;
      charge = a;
      holdShake(0.1 + 0.12 * a);
      sigil.m.rotation.y += dt * 1.2;
    });
    await scaledWait(0.28);
    emitBloom(['gather', 'gatherDots'], false);
    stageKick(0.5);
    const up2 = () => bloom.cf.p.clone().addScaledVector(UP, 0.2);
    burst('pollen', up2(), 26);
    burst('petals', up2(), 14);
    burst('ringSmall', bloom.cf.p, 1, UP);
    setPose('charge', 0.5, inOut);
    await scaledWait(0.72);

    // 2. AUSHOLEN UND SCHUSS
    setPose('windup', 0.34, outCubic);
    cam.fovTarget = 2;
    tween(post.dof, 0.3, { NearIntensity: 0.1, FarIntensity: 0.12, InFocusRadius: 30 });
    {
      let t = 0;
      cam.shot = dt => {
        t += dt;
        const a = outCubic(c01(t / 0.9));
        const eye = B(lerp(3.6, 4.4, a), lerp(-1.9, -2.1, a), lerp(4.6, 7.4, a));
        const aim = B(0, 1.2, -4).lerp(bloom.cf.p, 0.35 + 0.45 * smooth(0.45, 0.9, t));
        return lookAt(eye, aim);
      };
    }
    bloom.spinSpeed = 14;
    animate(0.34, a => { bloom.glow = 1 + a * 0.7; holdShake(0.25 * a); });
    await scaledWait(0.34);

    setPose('throw', 0.13, outCubic);
    await scaledWait(0.075);
    holding = false;
    const Sp = palm();
    const ctrl = Sp.clone().addScaledVector(flat, CFG.FlightForward * 0.34).addScaledVector(UP, CFG.FlightHeight * 1.12);
    let aimDir = ctrl.clone().sub(Sp).normalize();
    burst('flash', Sp, 1);
    burst('sparks', Sp, 46);
    burst('petals', Sp, 26, aimDir);
    burst('smoke', Sp, 9, aimDir.clone().negate());
    burst('ring', Sp, 1, aimDir);
    burst('ring', Sp.clone().addScaledVector(aimDir, 1.6), 1, aimDir);
    burst('ground', feet.clone().addScaledVector(UP, 0.2), 1, UP);
    burst('dust', feet.clone().addScaledVector(UP, 0.2), 22);
    physSparks(Sp, aimDir, 24, 26, 0.75);
    distortion(Sp, 0.6, 9, 0.35);
    for (let i = 0; i < 7; i++) dropPetal(Sp, aimDir.clone().multiplyScalar(9 + Math.random() * 10).addScaledVector(randUnit(), 6), new V3());
    impact(0.11, 1);
    addShake(0.75);
    cam.fovKick += 20;
    cam.speed = 1;
    animate(0.6, a => sigil.set(0.8 * (1 - a), 2 + 1.5 * (1 - a)), () => park(sigil));
    R.vel.copy(flat).multiplyScalar(-16);

    // 3. FLUG
    aimKeyLight(P.clone().sub(feet));
    const vd = P.clone().sub(B(3, 0, 13)).normalize();
    const nearEye = k => P.clone().addScaledVector(vd, -lerp(27, 31, k)).addScaledVector(right, lerp(6, -4.5, k)).addScaledVector(UP, -lerp(2.5, 0.5, k));
    ribbons(true);
    emitBloom(['shed', 'mist'], true);
    const pos = Sp.clone();
    let nextRing = 0.07, arrived = false;
    animate(CFG.FlightTime, (a, dt) => {
      const e = 1 - (1 - a) ** 2.3;
      const p = bezier(Sp, ctrl, P, e);
      const wob = 1.7 * Math.sin(Math.PI * a) * (1 - a);
      const d = p.clone().sub(pos);
      if (d.length() > 1e-3) aimDir.lerp(d.normalize(), 0.35).normalize();
      pos.copy(p);
      const [u, v] = basis(aimDir);
      const face = aimDir.clone().lerp(camera.position.clone().sub(p).normalize(), smooth(0.62, 1, a) * 0.8).normalize();
      setCF(bloom.cf, axisCF(p.clone().addScaledVector(u, Math.cos(a * 26) * wob).addScaledVector(v, Math.sin(a * 26) * wob), face));
      bloom.scale = lerp(0.52, 2.6, smooth(0, 0.9, a));
      bloom.spinSpeed = lerp(22, 3, a);
      bloom.glow = lerp(1.7, 1, a);
      cam.focus = p.clone();
      cam.speed = (1 - a) ** 1.4;
      holdShake(0.34 * (1 - a));
      nextRing -= dt;
      if (nextRing <= 0 && a < 0.6) { nextRing = 0.11; burst('ring', p, 1, aimDir); burst('sparks', p, 8); }
    }, () => { arrived = true; });
    {
      let t = 0;
      let eye = B(4.4, -1.9, 7.4);
      cam.shot = dt => {
        t += dt;
        const a = c01(t / CFG.FlightTime);
        const chase = bloom.cf.p.clone().addScaledVector(aimDir, -lerp(9, 17, a)).addScaledVector(right, 3.4).addScaledVector(UP, -2.4);
        const goal = chase.lerp(nearEye(0), smooth(0.5, 1, a));
        eye.lerp(goal, 1 - Math.exp(-dt * lerp(5, 9, a)));
        return lookAt(eye, bloom.cf.p);
      };
    }
    setPose('watch', 0.8, inOut);
    while (!arrived) await scaledWait(1 / 60);

    // 4. UMSCHLAG
    cam.speed = 0;
    ribbons(false);
    emitBloom(['shed'], false);
    setMood('dread', 1.4);
    cam.fovTarget = -6;
    burst('ring', P, 1, camera.position.clone().sub(P).normalize());
    {
      let t = 0;
      const start = camCF();
      cam.shot = dt => { t += dt; return lerpCF(start, lookAt(nearEye(smooth(0, 4.4, t)), P), smooth(0, 0.7, t)); };
    }
    const toCam = camera.position.clone().sub(P).normalize();
    animate(1.15, a => {
      bloom.scale = lerp(2.6, 9.5, outBack(a) * 0.9 + a * 0.1);
      bloom.open = lerp(0.96, 1.22, a);
      bloom.glow = lerp(1, 0.6, a);
      setCF(bloom.cf, axisCF(P.clone().addScaledVector(UP, Math.sin(a * Math.PI) * 1.4), aimDir.clone().lerp(toCam, 0.86).normalize()));
      cam.focus = P.clone();
    });
    await scaledWait(0.95);
    animate(1.25, a => {
      bloom.wilt = inOut(a);
      bloom.spinSpeed = lerp(3, 11, a * a);
      holdShake(0.12 + 0.2 * a);
    });
    emitBloom(['mist', 'pollen'], false);
    await scaledWait(0.75);

    // Neigung der Scheibe zur Blickachse
    const view = vd.clone();
    const sideAxis = view.clone().cross(UP).normalize();
    const upAxis = sideAxis.clone().cross(view).normalize();
    const n = upAxis.clone().multiplyScalar(Math.cos(rad(13))).addScaledVector(view, -Math.sin(rad(13))).normalize().applyAxisAngle(view, rad(-17));
    const u = basis(n)[0];
    fromMatrix(hole.basis, u, n, u.clone().cross(n));
    hole.pos.copy(P); hole.t = 0; hole.active = true;

    // Blaetter reissen ab und wickeln sich als Gasbahnen auf
    bloom.detached = true;
    const inv = hole.basis.clone().invert();
    for (const pt of bloom.petals) {
      const startP = pt.part.position.clone(), startQ = pt.part.quaternion.clone();
      const l = startP.clone().sub(P).applyQuaternion(inv);
      const th0 = -pt.az, r0 = [9.5, 7.6, 5.4][pt.layer - 1], delayT = pt.lag * 0.5;
      animate(1.55 + pt.lag * 0.55, a => {
        const k = c01((a - delayT * 0.4) / (1 - delayT * 0.4)), e = inCubic(k);
        const rr = r0 * (1 - e) + 0.15, th = th0 - 2.2 * k - 9 * e;
        const q = new V3(Math.cos(th) * rr, l.y * (1 - k), Math.sin(th) * rr).applyQuaternion(hole.basis).add(P);
        const tangent = new V3(Math.sin(th), 0, -Math.cos(th)).applyQuaternion(hole.basis);
        const x = n.clone().cross(tangent).normalize();
        const wound = fromMatrix(new THREE.Quaternion(), x, tangent, x.clone().cross(tangent));
        const m = smooth(0, 0.35, k);
        pt.part.position.copy(startP).lerp(q, m);
        pt.part.quaternion.copy(startQ).slerp(wound, m);
        const s = bloom.scale * pt.size * lerp(1, 0.56, smooth(0, 0.4, k)) * (1 - smooth(0.75, 1, k));
        pt.part.scale.set(s * lerp(1, 0.14, smooth(0, 0.8, k)) + 0.001, s * lerp(1, 1.35, smooth(0.2, 0.9, k)) + 0.001, s * lerp(1, 0.2, k) + 0.001);
      });
    }
    animate(0.9, a => { bloom.burn = a; });
    animate(1.6, a => { bloom.stamen.scale.setScalar(bloom.scale * 0.36 * (1 - a) + 0.001); });
    hole.R = 0.05;
    grow('core', 0.9, inOut);
    holeEmit(['infall', 'petals'], true);
    animate(1.7, a => { hole.R = lerp(0.05, 1.1, inOut(a)); holdShake(0.2 + 0.18 * a); });
    await scaledWait(1.5);

    // 5. GEBURT
    setPose('brace', 0.35, outCubic);
    tween(gui.dark, 0.22, { T: 0.45 });
    tween(post.grade, 0.22, { Saturation: -0.85 });
    await scaledWait(0.36);
    tween(gui.dark, 0.12, { T: 1 });
    impact(0.13, 0.95, true);
    hideBloom();
    setMood('hole', 1.6);
    burst('ring', P, 1, n);
    burst('bigSparks', P, 60);
    burst('nova', P, 30);
    distortion(P, 3, 60, 0.5);
    addShake(0.85);
    cam.fovKick += 13;
    grow('photon', 0.5);

    // 6. ENTWICKLUNG
    const G = CFG.GrowTime, Rm = CFG.HoleRadius;
    const radiusTo = (target, dur) => { const from = hole.R; animate(dur, a => { hole.R = lerp(from, target, inOut(a)); }); };
    cam.fovTarget = 0;
    {
      let t = 0;
      const near = nearEye(1).addScaledVector(vd, -14);
      cam.shot = dt => {
        t += dt;
        const out = inOut(c01((t - 0.7) / (G * 0.58)));
        const a = smooth(G * 0.5, G + CFG.HoldTime + 1, t);
        const wideEye = B(lerp(5.5, -5.0, a), lerp(-1.1, -1.5, a), lerp(15, 11.5, a));
        const wideAim = feet.clone().lerp(P, 0.86).addScaledVector(UP, lerp(-5, -10, a));
        return lookAt(near.clone().lerp(wideEye, out), P.clone().lerp(wideAim, out));
      };
    }
    let pulling = true, rockT = 0;
    addUpdater(dt => {
      if (!pulling) return false;
      rockT -= dt;
      if (rockT <= 0) { rockT = lerp(0.3, 0.09, hole.outer); if (hole.inner > 0.4) liftRock(); }
      holdShake(0.1 + 0.16 * hole.outer + 0.05 * Math.sin(hole.t * 2.4));
      return true;
    });
    fogEm.Acceleration = new V3(0, 1.6, 0);
    radiusTo(Rm * 0.38, G * 0.24);
    grow('inner', G * 0.24);
    await scaledWait(G * 0.24);
    stagePulse(0.6);
    burst('ring', P, 1, n);
    radiusTo(Rm * 0.68, G * 0.28);
    grow('mid', G * 0.3);
    grow('arc', G * 0.45, inOut);
    grow('pull', G * 0.5, inOut);
    holeEmit(['smoke'], true);
    await scaledWait(G * 0.28);
    stagePulse(0.8);
    burst('ring', P, 1, n);
    radiusTo(Rm * 0.9, G * 0.26);
    grow('outer', G * 0.4);
    await scaledWait(G * 0.26);
    stagePulse(1);
    impact(0.05, 0.35);
    burst('nova', P, 16);
    radiusTo(Rm, G * 0.22);
    grow('jets', 0.5, outBack);
    await scaledWait(G * 0.22);

    let beat = 0, held = 0;
    while (held < CFG.HoldTime) {
      const dt = await heartbeat();
      held += dt; beat += dt;
      if (beat > 1.05) { beat = 0; stagePulse(0.45); }
    }

    // 7. KOLLAPS
    pulling = false;
    holeEmit(['infall', 'petals', 'smoke'], false);
    const from = hole.R;
    animate(0.75, a => {
      const e = inCubic(a);
      hole.R = from * (1 + 0.18 * Math.sin(a * Math.PI)) * (1 - e) + 0.04;
      hole.heat = 1 + 2.2 * e;
      hole.jets = 1 - a;
      hole.collapse = smooth(0.8, 1, a);
      holdShake(0.3 + 0.4 * e);
      cam.fovBase -= e * 0.35;
    });
    await scaledWait(0.75);
    impact(0.12, 1);
    addShake(1);
    cam.fovKick += 18;
    burst('flashBig', P, 1);
    burst('supernova', P, 46);
    burst('bigSparks', P, 110);
    burst('ring', P, 1, n);
    burst('ground', feet.clone().addScaledVector(UP, 0.2), 1, UP);
    burst('dust', feet.clone().addScaledVector(UP, 0.2), 18);
    distortion(P, 6, 120, 0.7);
    hideHole();
    fogEm.Acceleration = new V3();
    setMood('after', 1.2);
    setPose('watch', 0.9, inOut);
    cam.fovTarget = -4;
    for (let i = 1; i <= 76; i++) {
      const near = i > 20;
      const a = Math.random() * 6.28, d = Math.sqrt(Math.random()) * (near ? 13 : 36);
      const c = feet.clone().addScaledVector(flat, near ? -2 : 30);
      dropPetal(c.add(new V3(Math.cos(a) * d, 5 + Math.random() * 19, Math.sin(a) * d)), randUnit().multiplyScalar(4), flat.clone().multiplyScalar(-0.8));
    }
    burst('petals', feet.clone().addScaledVector(UP, 9).addScaledVector(flat, 5), 30);
    {
      let t = 0;
      const start = camCF();
      cam.focus = R.p.clone();
      cam.shot = dt => {
        t += dt;
        const a = inOut(c01(t / 4.2));
        const eye = B(lerp(-5, -4.2, a), lerp(-1.4, 1.1, a), lerp(11.5, 7.5, a));
        const aim = R.p.clone().addScaledVector(UP, lerp(4, 1.6, a)).addScaledVector(flat, 3);
        return lerpCF(start, lookAt(eye, aim), smooth(0, 1.4, t));
      };
    }
    await scaledWait(3.6);
  }
  function finish() {
    hideBloom();
    hideHole();
    park(sigil);
    cam.speed = 0; cam.fovTarget = 0;
    T.timeScale = 1;
    setEmitterSpeed(1);
    fogEm.Acceleration = new V3();
    gui.dark.T = 1;
    setMood('idle', 1);
    tween(gui.vig, 1, { T: 0.2 });
    tween(post.dof, 0.8, { NearIntensity: 0.2, FarIntensity: 0.15, InFocusRadius: 22 });
    tween(rimProps, 0.8, { Brightness: 2.2 });
    tween(rig.highlight, 0.8, { OutlineTransparency: 0.8 });
    setPose(null, 0.6);
    releaseCamera();
    aimKeyLight(new V3(0.45, 0.6, -0.66));
    // Vorschau: die Figur startet wieder an derselben Stelle
    rig.root.p.set(0, FLOOR_Y + 3, 46); rig.root.vel.set(0, 0, 0);
    S.active = false;
  }
  async function cast() {
    if (S.active || !S.ready) return;
    S.active = true;
    try { await runCast(); } catch (e) { console.warn('[NACHTBLUETE]', e); }
    finish();
  }
  async function loop() {
    await wait(1.2);
    while (S.autoLoop) {
      await cast();
      await wait(1.4);
    }
  }

  /* ================= INIT ================= */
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
    const W = 1024, H = 1024, data = new Uint8Array(W * H * 4), regions = {};
    const put = (key, cv, x0, y0, frames) => {
      for (let y = 0; y < cv.height; y++) data.set(cv.data.subarray(y * cv.width * 4, (y + 1) * cv.width * 4), ((y0 + y) * W + x0) * 4);
      const r = (x, y, w, h) => [(x + 0.5) / W, (y + 0.5) / H, (x + w - 0.5) / W, (y + h - 0.5) / H];
      regions[key] = r(x0, y0, cv.width, cv.height);
      if (frames) regions[key].frames = Array.from({ length: 16 }, (_, f) => r(x0 + (f % 4) * 128, y0 + Math.floor(f / 4) * 128, 128, 128));
    };
    put('erode', IMG.erode, 0, 0, true);
    put('wisp', IMG.wisp, 512, 0);
    put('ring', IMG.ring, 768, 0);
    put('glow', IMG.glow, 512, 256);
    put('star', IMG.star, 640, 256);
    put('petalSprite', IMG.petalSprite, 768, 256);
    put('dot', IMG.dot, 896, 256);
    put('streak', IMG.streak, 512, 400);
    const tex = new THREE.DataTexture(data, W, H, THREE.RGBAFormat);
    tex.colorSpace = THREE.SRGBColorSpace;
    tex.magFilter = THREE.LinearFilter; tex.minFilter = THREE.LinearMipmapLinearFilter; tex.generateMipmaps = true;
    tex.needsUpdate = true;
    return { tex, regions };
  }
  let particleR, ribbonE, ribbonF;
  async function init() {
    const status = (s, f) => { S.loadText = s; S.loadFrac = f; };
    const tick = () => new Promise(r => setTimeout(r, 0)).then(() => useCtx(ctx));
    IMG = await generateBloomTextures(status);
    useCtx(ctx);
    for (const k of ['petal', 'stone']) TEX[k] = dataTex(IMG[k], true, true);
    for (const k of ['petalMask', 'stoneN', 'stoneR', 'polarMask1', 'polarMask2']) TEX[k] = dataTex(IMG[k], true, false);
    for (const k of ['polar1', 'polar2']) { TEX[k] = dataTex(IMG[k], true, true); TEX[k].wrapT = THREE.ClampToEdgeWrapping; }
    for (const k of ['flow', 'electric']) { TEX[k] = dataTex(IMG[k], true, false); TEX[k].wrapT = THREE.ClampToEdgeWrapping; }
    for (const k of ['glow', 'flare', 'star', 'disc', 'halo', 'photon', 'lens', 'sigil', 'sheen']) TEX[k] = dataTex(IMG[k], false, true);
    tinted.red = tintCanvas(IMG.edge, rgb(255, 40, 80));
    tinted.cyan = tintCanvas(IMG.edge, rgb(40, 210, 255));
    const atlas = buildAtlas();
    status('Meshes: Bluete, Saeulen, Felsen, Boden', 0.9); await tick();
    buildMeshes();
    status('Szene: Arena', 0.95); await tick();
    buildArena();
    buildFxEmitters();
    status('Bluete und Schwarzes Loch zusammensetzen', 0.98); await tick();
    particleR = createParticleRenderer(atlas.tex, atlas.regions, scene, env);
    ribbonE = createRibbonRenderer(TEX.electric, scene);
    ribbonF = createRibbonRenderer(TEX.flow, scene);
    buildCharacter();
    buildBlossom();
    sheen = lightPanel('sheen', rgb(255, 142, 110), 1.2, true);
    sheenPool = lightPanel('glow', rgb(255, 120, 120), 0.8, true);
    sigil = lightPanel('sigil', CFG.Petal, 2.2, true);
    buildHole();
    buildPools();
    buildRim();
    hideBloom();
    hideHole();
    setMood('idle', 0.1);
    for (let i = 0; i < 120; i++) for (const e of allEmitters) e.step(0.1);
    status('Bereit', 1);
    S.ready = true;
    renderer.compile(scene, camera);
    await wait(0.5);
    tween(S, 0.6, { loadAlpha: 0 });
    loop();
  }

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
    updateRig(rawDt);
    updateCamera(rawDt);
    updateSpeedLines();
    const away = rig.root.p.clone().sub(camera.position); away.y = 0;
    if (away.length() > 0.1) away.normalize(); else away.set(0, 0, 1);
    rimLight.position.copy(rig.root.p).addScaledVector(away, 5).add(new V3(0, 3.5, 0));
    rimTarget.position.copy(rig.root.p).add(UP);
    rimLight.intensity = rimProps.Brightness * 7;
    hole.light.shadow.autoUpdate = hole.light.intensity > 0;
    applyPost();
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
    async advance(sec, step = 1 / 30) { const n = Math.round(sec / step); for (let i = 0; i < n; i++) { frame(step, i < n - 1); for (let k = 0; k < 6; k++) await null; } },
    cast: () => { useCtx(ctx); cast(); },
    get ready() { return S.ready; }, set noAdapt(v) { S.noAdapt = v; }, get casting() { return S.active; },
    setLoop: v => { S.autoLoop = v; },
  };
}
