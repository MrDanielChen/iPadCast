// Render core: linear HDR, 4x MSAA, sub-frame motion blur, bloom, one grade.
import * as T from 'three';
export {T};
export const FPS = 60, U = 1080;               // overlay units are 1080p pixels, centre origin
const Q = new URLSearchParams(location.search);
export const H = +(Q.get('h') || 540), W = Math.round(H * 16 / 9), K = H / 1080;
export const canvas = document.createElement('canvas'); canvas.width = W; canvas.height = H; document.body.append(canvas);
export const R = new T.WebGLRenderer({canvas, antialias: false, powerPreference: 'high-performance'});
R.setPixelRatio(1); R.setSize(W, H, false); R.autoClear = false; R.outputColorSpace = T.LinearSRGBColorSpace; R.toneMapping = T.NoToneMapping;

// ---- maths ----
export const clamp = (x, a = 0, b = 1) => Math.min(b, Math.max(a, x)), lerp = (a, b, x) => a + (b - a) * x;
export const ease = {lin: x => x, io: x => x < .5 ? 4*x*x*x : 1 - (2 - 2*x) ** 3 / 2, ioq: x => x < .5 ? 16*x**5 : 1 - (2 - 2*x) ** 5 / 2,
  out: x => 1 - (1 - x) ** 3, outq: x => 1 - (1 - x) ** 5, in: x => x ** 3, inq: x => x ** 5, expo: x => x >= 1 ? 1 : 1 - 2 ** (-10 * x),
  back: x => 1 + 2.4 * (x - 1) ** 3 + 1.4 * (x - 1) ** 2, spring: x => x >= 1 ? 1 : 1 - Math.exp(-6.5 * x) * Math.cos(11 * x)};
export const seg = (t, a, b, e = 'io') => ease[e](clamp((t - a) / (b - a)));
export const inout = (t, a, b, i = .35, o = .3) => seg(t, a, a + i, 'out') * (1 - seg(t, b - o, b, 'in'));
export function kf(t, ks) {                     // [[time, value|array, ease], ...]
  if (t <= ks[0][0]) return ks[0][1];
  for (let i = 1; i < ks.length; i++) if (t < ks[i][0]) {
    const a = ks[i-1], b = ks[i], x = ease[b[2] || 'io']((t - a[0]) / (b[0] - a[0]));
    return Array.isArray(a[1]) ? a[1].map((v, j) => lerp(v, b[1][j], x)) : lerp(a[1], b[1], x);
  }
  return ks[ks.length-1][1];
}
export const rnd = s => { let a = s * 1e4 | 0 || 1; return () => { a = a + 0x6D2B79F5 | 0; let t = Math.imul(a ^ a >>> 15, 1 | a); t = t + Math.imul(t ^ t >>> 7, 61 | t) ^ t; return ((t ^ t >>> 14) >>> 0) / 4294967296; }; };
export const wob = (t, s = 0) => Math.sin(t*.9 + s) * .6 + Math.sin(t*1.7 + s*2.1) * .3 + Math.sin(t*2.9 + s*3.7) * .1;
export const col = c => new T.Color(c);

// ---- targets and full-screen passes ----
export const rt = (w, h, o = {}) => new T.WebGLRenderTarget(Math.round(w), Math.round(h), {type: T.HalfFloatType, depthBuffer: false, ...o});
const quadCam = new T.OrthographicCamera(-1, 1, 1, -1, 0, 1), quad = new T.Mesh(new T.PlaneGeometry(2, 2)), quadScene = new T.Scene(); quad.frustumCulled = false; quadScene.add(quad);
export const VERT = 'varying vec2 vUv; void main(){ vUv=uv; gl_Position=vec4(position.xy,0.,1.); }';
export const pass = (frag, uniforms = {}, o = {}) => new T.ShaderMaterial({vertexShader: VERT, fragmentShader: 'varying vec2 vUv;\n' + frag, depthTest: false, depthWrite: false, uniforms: Object.fromEntries(Object.entries(uniforms).map(([k, v]) => [k, {value: v}])), ...o});
export function blit(mat, target, clear = true) { quad.material = mat; R.setRenderTarget(target); if (clear) R.clear(); R.render(quadScene, quadCam); }
export const mipRT = (w, h, o = {}) => rt(w, h, {generateMipmaps: true, minFilter: T.LinearMipmapLinearFilter, ...o});

const S = globalThis.QUALITY = {samples: +(Q.get('msaa') || 4)};
const big = rt(W, H, {depthBuffer: true, samples: S.samples, resolveDepthBuffer: false}), sm_ = .62, small = rt(W*sm_, H*sm_, {depthBuffer: true, samples: S.samples, resolveDepthBuffer: false}), acc = rt(W*sm_, H*sm_);
let sceneRT = big; export const RES = {value: new T.Vector2(W, H)}; export const SUB = {i: 0};   // blurred frames use a smaller buffer
const reflRT = mipRT(W / 2, H / 2, {depthBuffer: true});
export const backRT = mipRT(W / 2, H / 2, {depthBuffer: true});   // whatever sits behind glass
const LV = 6, down = [...Array(LV)].map((_, i) => rt(W >> (i + 1), H >> (i + 1))), upRT = [...Array(LV - 1)].map((_, i) => rt(W >> (i + 1), H >> (i + 1)));
const addMat = pass('uniform sampler2D a; uniform float g; void main(){ gl_FragColor=texture2D(a,vUv)*g; }', {a: null, g: 1}, {blending: T.CustomBlending, blendSrc: T.OneFactor, blendDst: T.OneFactor});
const dnMat = pass(`uniform sampler2D a; uniform vec2 px; uniform float first; void main(){ vec3 s=vec3(0.); float w=0.;
  for(int y=0;y<=1;y++)for(int x=0;x<=1;x++){ vec3 c=texture2D(a,vUv+(vec2(x,y)*2.-1.)*px).rgb; if(first>.5) c=min(c,vec3(14.)); float k=1.;
  if(first>.5) k/=1.+max(c.r,max(c.g,c.b)); s+=c*k; w+=k; } s/=w; if(first>.5){ float l=max(s.r,max(s.g,s.b)); s*=smoothstep(.55,1.5,l); } gl_FragColor=vec4(s,1.); }`, {a: null, px: new T.Vector2(), first: 0});
const upMat = pass(`uniform sampler2D a,b; uniform vec2 px; void main(){ vec3 s=vec3(0.);
  s+=texture2D(b,vUv).rgb*4.; s+=(texture2D(b,vUv+vec2(px.x,0.)).rgb+texture2D(b,vUv-vec2(px.x,0.)).rgb+texture2D(b,vUv+vec2(0.,px.y)).rgb+texture2D(b,vUv-vec2(0.,px.y)).rgb)*2.;
  s+=texture2D(b,vUv+px).rgb+texture2D(b,vUv-px).rgb+texture2D(b,vUv+vec2(px.x,-px.y)).rgb+texture2D(b,vUv+vec2(-px.x,px.y)).rgb; gl_FragColor=vec4(texture2D(a,vUv).rgb+s/16.,1.); }`, {a: null, b: null, px: new T.Vector2()});
const OUT = {rt: null};
export const post = {};                         // set by each shot, every sub-frame
export const postReset = () => Object.assign(post, {bloom: .16, exp: 1, flash: 0, flashCol: [1, 1, 1], sat: 1, vig: .32, ca: .0011, grain: 1, zoomBlur: 0});
postReset();
const fin = pass(`uniform sampler2D a,b; uniform float bloom,exp_,flash,sat,vig,ca,grain,seed,zb; uniform vec2 res; uniform vec3 fc;
  float h(vec2 p){ vec3 q=fract(vec3(p.xyx)*.1031); q+=dot(q,q.yzx+33.33); return fract((q.x+q.y)*q.z); }
  vec3 shoulder(vec3 x){ return mix(x, .72+.28*(1.-exp(-(x-.72)/.28)), step(.72,x)); }
  void main(){ vec2 d=vUv-.5; vec3 c;
    if(zb>.0005){ c=vec3(0.); float n=h(gl_FragCoord.xy+seed); for(int i=0;i<26;i++){ c+=texture2D(a,.5+d*(1.-zb*(float(i)+n)/26.)).rgb; } c/=26.; }
    else { float r=dot(d,d)*ca*4.; c=vec3(texture2D(a,vUv-d*r).r,texture2D(a,vUv).g,texture2D(a,vUv+d*r).b); }
    c+=texture2D(b,vUv).rgb*bloom; c*=exp_; { vec2 fd=d*vec2(1.25,1.); float fr=exp(-dot(fd,fd)*5.5); c+=fc*flash*mix(.10,1.,fr)*mix(smoothstep(.0,.9,flash),1.,fr); }
    float l=dot(c,vec3(.2126,.7152,.0722)); c=mix(vec3(l),c,sat); c*=1.-vig*smoothstep(.12,.75,dot(d,d)*1.55);
    c=shoulder(max(c,0.)); c=mix(c*12.92,1.055*pow(max(c,1e-5),vec3(1./2.4))-.055,step(.0031308,c));
    float g=h(gl_FragCoord.xy+seed*61.7)+h(gl_FragCoord.xy*1.3+seed*17.3+9.)-1.; c+=g*(1.1+grain*1.4*(1.-l))/255.;
    gl_FragColor=vec4(c,1.); }`, {a: null, b: null, bloom: 0, exp_: 1, flash: 0, sat: 1, vig: 0, ca: 0, grain: 1, seed: 0, zb: 0, res: new T.Vector2(W, H), fc: new T.Vector3()});

const PF = Q.get('prof'), mark = n => { if (!PF) return; const b = new Uint16Array(4); R.readRenderTargetPixels(down[5], 0, 0, 1, 1, b); const x = performance.now(); (globalThis.P_ ||= {})[n] = ((globalThis.P_[n]) || 0) + x - (globalThis.p0 || x); globalThis.p0 = x; };
const GL = R.getContext();
export const uiCam = new T.OrthographicCamera(-960, 960, 540, -540, -1000, 1000);
export function drawScene(shot) {
  if (shot.back && SUB.i % 3 === 0) { R.setRenderTarget(backRT); R.setClearColor(0, 1); R.clear(); shot.back(backRT); }
  if (shot.floor && shot.floor.visible) {       // mirror the set through y=0, same camera
    shot.floor.visible = false; shot.set.scale.y = -1; shot.set.updateMatrixWorld(true);
    R.setRenderTarget(reflRT); R.setClearColor(0, 1); R.clear(); R.render(shot.scene, shot.cam);
    shot.set.scale.y = 1; shot.set.updateMatrixWorld(true); shot.floor.visible = true; shot.floor.material.uniforms.refl.value = reflRT.texture;
  }
  R.setRenderTarget(sceneRT); R.setClearColor(shot.clear || 0, 1); R.clear();
  if (shot.scene) { if (shot.ui) { GL.blitFramebuffer = GL.invalidateFramebuffer = () => {}; } R.render(shot.scene, shot.cam); delete GL.blitFramebuffer; delete GL.invalidateFramebuffer; } // one resolve, after the overlay
  if (shot.ui) { R.clearDepth(); R.render(shot.ui, uiCam); }
}
export function frame(t, pick, frameNo) {
  globalThis.p0 = performance.now(); const s0 = pick(t), n = Math.max(1, Math.round((s0.blur ? s0.blur(t) : 1) * +(Q.get('mb') || 1)));
  sceneRT = n > 2 ? small : big; RES.value.set(sceneRT.width, sceneRT.height);
  for (let i = 0; i < n; i++) { SUB.i = i;
    const ts = t + i / n * .55 / FPS, s = pick(ts); postReset(); s.update(ts, ts - s.a); mark('update'); drawScene(s); mark('scene');
    if (n > 1) { addMat.uniforms.a.value = sceneRT.texture; addMat.uniforms.g.value = 1 / n; blit(addMat, acc, i === 0); mark('acc'); }
  }
  let src = n > 1 ? acc : sceneRT;
  for (let i = 0; i < LV; i++) { dnMat.uniforms.a.value = src.texture; dnMat.uniforms.px.value.set(1 / src.width, 1 / src.height); dnMat.uniforms.first.value = i ? 0 : 1; blit(dnMat, down[i]); src = down[i]; }
  for (let i = LV - 2; i >= 0; i--) { upMat.uniforms.a.value = down[i].texture; upMat.uniforms.b.value = src.texture; upMat.uniforms.px.value.set(1 / src.width, 1 / src.height); blit(upMat, upRT[i]); src = upRT[i]; }
  const u = fin.uniforms; u.a.value = (n > 1 ? acc : sceneRT).texture; mark('bloom'); u.b.value = src.texture;
  u.bloom.value = post.bloom; u.exp_.value = post.exp; u.flash.value = post.flash; u.sat.value = post.sat; u.vig.value = post.vig; u.ca.value = post.ca; u.grain.value = post.grain; u.zb.value = post.zoomBlur; u.fc.value.fromArray(post.flashCol); u.seed.value = (frameNo * .618) % 1 * 97;
  blit(fin, OUT.rt); mark('final');
}

// ---- canvas textures ----
export function tex(cv, o = {}) { const x = new T.CanvasTexture(cv); x.colorSpace = T.SRGBColorSpace; x.anisotropy = 8; x.minFilter = T.LinearMipmapLinearFilter; Object.assign(x, o); return x; }
export function cv(w, h) { const c = document.createElement('canvas'); c.width = Math.ceil(w); c.height = Math.ceil(h); return c; }
import {CJ, LANG} from './strings.js';
export const HAN = s => /[\u2e80-\u9fff]/.test(s);
export const FONT = CJ ? `'Inter Display','Noto Sans ${LANG === 'zh-HK' ? 'HK' : 'SC'} Variable'` : "'Inter Display','Noto Sans CJK HK'", MONO = "'Inter Display'";

// ---- kinetic type: one quad per glyph, animated on the GPU ----
const typeMat = o => new T.ShaderMaterial({transparent: true, depthWrite: false, side: T.DoubleSide, uniforms: {
  map: {value: null}, i: {value: 1}, o: {value: 0}, a: {value: 1}, c1: {value: col('#fff')}, c2: {value: col('#fff')}, gain: {value: 1}, stag: {value: 1.2}, rise: {value: .55}, blur: {value: 5}, em: {value: 1}, tilt: {value: 0}, spread: {value: 0}, wid: {value: 1}, sweep: {value: -1}},
  vertexShader: `attribute float ci; attribute vec2 cc; attribute float gy; uniform float i,o,stag,rise,blur,em,tilt,spread,wid; varying vec2 vUv; varying float vA,vB,vG,vX;
   void main(){ float p=clamp(i*(1.+stag)-ci*stag,0.,1.), q=clamp(o*(1.+stag)-ci*stag,0.,1.); p=1.-pow(1.-p,4.); q=q*q*q;
    vec3 v=position; vec2 d=v.xy-cc; float s=mix(1.+tilt,1.,p)*(1.+q*.08); v.xy=cc*(1.+spread*(1.-p)+q*.03)+d*s; v.y+=em*rise*(q-(1.-p));
    vA=smoothstep(.08,.8,p)*(1.-smoothstep(.1,.85,q)); vB=blur*((1.-p)+q); vUv=uv; vG=gy; vX=v.x/wid; gl_Position=projectionMatrix*modelViewMatrix*vec4(v,1.); }`,
  fragmentShader: `uniform sampler2D map; uniform vec3 c1,c2; uniform float a,gain,sweep; varying vec2 vUv; varying float vA,vB,vG,vX;
   void main(){ float m=texture2D(map,vUv,vB-.35).a; vec3 c=mix(c2,c1,clamp(vG,0.,1.)); if(sweep>-.9) c+=c1*1.6*exp(-pow((vX+vG*.03-sweep)*9.,2.)); gl_FragColor=vec4(c*gain,m*a*vA); }`, ...o});
export function type(str, {size = 100, weight = 700, track = -.022, color = '#fff', color2, align = 'c', px, font = FONT, tnum = false, outline = 0, world, ...o} = {}) {
  if (HAN(str)) track = Math.max(track, .012);
  const P = Math.min(px || size * K * 1.15, 900), pad = .3, c0 = cv(8, 8).getContext('2d'), f = `${weight} ${P}px ${font}`; c0.font = f; c0.fontKerning = 'normal'; if (tnum) c0.fontVariantNumeric = 'tabular-nums';
  const ch = [...str], x = [], wd = ch.map(c => c0.measureText(c).width); let pre = '';
  ch.forEach((c, i) => { x.push(c0.measureText(pre + c).width - wd[i] + i * track * P); pre += c; });
  const total = x.length ? x[x.length-1] + wd[wd.length-1] : 0, cw = ch.map((c, i) => wd[i] + 2 * pad * P), rowH = P * (1.25 + 2 * pad), maxW = 4096;
  const cell = []; let cx = 0, cy = 0; ch.forEach((_, i) => { if (cx + cw[i] > maxW) { cx = 0; cy += rowH; } cell.push([cx, cy]); cx += cw[i] + 2; });
  const c = cv(cy ? maxW : cx, cy + rowH), g = c.getContext('2d'); g.font = f; g.fillStyle = g.strokeStyle = '#fff'; g.textBaseline = 'alphabetic'; g.lineWidth = outline * P; g.lineJoin = 'round';
  ch.forEach((k, i) => { const X = cell[i][0] + pad * P, Y = cell[i][1] + P * (pad + .97); outline ? g.strokeText(k, X, Y) : g.fillText(k, X, Y); });
  const s = size / P, off = align === 'c' ? -total / 2 : align === 'r' ? -total : 0, pos = [], uv = [], ci = [], cc = [], gy = [], ix = [];
  const vis = ch.length - 1 || 1;
  ch.forEach((k, i) => { if (k === ' ') return; const l = (x[i] + off - pad * P) * s, r = l + cw[i] * s, top = (.97 + pad) * P * s, bot = top - rowH * s, b = pos.length / 3;
    pos.push(l, top, 0, r, top, 0, l, bot, 0, r, bot, 0); const u0 = cell[i][0] / c.width, u1 = (cell[i][0] + cw[i]) / c.width, v0 = 1 - cell[i][1] / c.height, v1 = 1 - (cell[i][1] + rowH) / c.height;
    uv.push(u0, v0, u1, v0, u0, v1, u1, v1); for (let j = 0; j < 4; j++) { ci.push(i / vis); cc.push((l + r) / 2, size * .36); gy.push(j < 2 ? top / size / .75 : bot / size / .75); } ix.push(b, b+2, b+1, b+1, b+2, b+3); });
  const G = new T.BufferGeometry(); G.setAttribute('position', new T.Float32BufferAttribute(pos, 3)); G.setAttribute('uv', new T.Float32BufferAttribute(uv, 2)); G.setAttribute('ci', new T.Float32BufferAttribute(ci, 1)); G.setAttribute('cc', new T.Float32BufferAttribute(cc, 2)); G.setAttribute('gy', new T.Float32BufferAttribute(gy, 1)); G.setIndex(ix);
  const m = typeMat(o), u = m.uniforms; u.map.value = tex(c, {generateMipmaps: true}); u.c1.value = col(color); u.c2.value = col(color2 || color); u.em.value = size; u.blur.value = Math.max(1, Math.log2(P * .085)); u.wid.value = total * s || 1;
  const M = new T.Mesh(G, m); M.frustumCulled = false; M.width = total * s; M.u = u; M.show = (i, o = 0, a = 1) => { u.i.value = i; u.o.value = o; u.a.value = a; M.visible = i > 0 && o < 1 && a > .001; return M; };
  M.at = (x, y, z = 0) => { M.position.set(x, y, z); return M; }; return M;
}

// ---- rounded shapes in overlay or world units ----
export function pill(w, h, r, {fill = '#fff', stroke, sw = 0, a = 1, gain = 1, shadow = 0, world, ...o} = {}) {
  const pad = shadow * 2.2 + sw + 4 * (world ? w / 1000 : 1);
  const m = new T.ShaderMaterial({transparent: true, depthWrite: false, side: T.DoubleSide, uniforms: {s: {value: new T.Vector2(w, h)}, r: {value: r}, f: {value: col(fill)}, f2: {value: col(o.fill2 || fill)}, k: {value: col(stroke || fill)}, sw: {value: sw}, a: {value: a}, fa: {value: o.fa ?? 1}, gain: {value: gain}, sh: {value: shadow}, sa: {value: o.sa ?? .5}, pad: {value: pad}, prog: {value: 1}},
    vertexShader: 'uniform vec2 s; uniform float pad; varying vec2 p; void main(){ p=position.xy*(s+2.*pad); gl_Position=projectionMatrix*modelViewMatrix*vec4(p,0.,1.); }',
    fragmentShader: `uniform vec2 s; uniform float r,sw,a,fa,gain,sh,sa,prog; uniform vec3 f,f2,k; varying vec2 p; float sd(vec2 p,vec2 b,float r){ vec2 q=abs(p)-b+r; return min(max(q.x,q.y),0.)+length(max(q,0.))-r; }
     void main(){ float R=min(r,min(s.x,s.y)*.5), d=sd(p,s*.5,R), w=length(vec2(length(dFdx(p)),length(dFdy(p))))*.75; float in_=smoothstep(w*.7,-w*.7,d); vec4 c=vec4(mix(f2,f,clamp(p.y/s.y+.5,0.,1.))*gain,in_*fa*step(p.x/s.x+.5,prog));
      if(sw>0.){ float e=smoothstep(w*.7,-w*.7,abs(d+sw*.5)-sw*.5); c=mix(c,vec4(k*gain,1.),e); }
      if(sh>0.){ float q=sa*exp(-pow(max(sd(p+vec2(0.,sh*.45),s*.5,R)+sh*.35,0.)/sh,2.)*1.6); c=vec4(c.rgb*c.a,c.a)+vec4(0.,0.,0.,q)*(1.-c.a); c.rgb/=max(c.a,1e-4); }
      gl_FragColor=vec4(c.rgb,c.a*a); }`, ...(o.mat || {})});
  const M = new T.Mesh(new T.PlaneGeometry(1, 1), m); M.u = m.uniforms; M.frustumCulled = false; M.at = (x, y, z = 0) => { M.position.set(x, y, z); return M; }; return M;
}
export function panel(w, h, draw, {scale = 2 * K, world = 1, ...o} = {}) {   // canvas drawn in points
  const c = cv(w * scale, h * scale), g = c.getContext('2d'), x = tex(c);
  const M = new T.Mesh(new T.PlaneGeometry(w * world, h * world), new T.MeshBasicMaterial({map: x, transparent: true, depthWrite: false, side: T.DoubleSide, toneMapped: false, ...o}));
  let last; M.draw = (key, ...a) => { if (key === last) return M; last = key; g.setTransform(1, 0, 0, 1, 0, 0); g.clearRect(0, 0, c.width, c.height); g.setTransform(scale, 0, 0, scale, 0, 0); draw(g, w, h, ...a); x.needsUpdate = true; return M; };
  M.at = (x, y, z = 0) => { M.position.set(x, y, z); return M; }; M.op = a => { M.material.opacity = a; M.visible = a > .002; return M; }; M.draw(''); return M;
}

// Dim, soft backdrops are shaded once per frame at half size.
export function backdrop(m) { const r = rt(W / 2, H / 2), q = new T.Mesh(new T.PlaneGeometry(2, 2), pass('uniform sampler2D a; void main(){ gl_FragColor=vec4(texture2D(a,vUv).rgb,1.); }', {a: r.texture})); q.frustumCulled = false; q.renderOrder = -100; q.shade = () => { if (SUB.i === 0) blit(m, r); }; return q; }

// 8-bit BT.709 limited-range planar YUV, packed four samples to a texel, so read-back is 12 MB instead of 33.
const grade = rt(W, H, {type: T.UnsignedByteType}), yuvRT = rt(W / 4, H * 1.5, {type: T.UnsignedByteType, minFilter: T.NearestFilter, magFilter: T.NearestFilter}), yuvBuf = new Uint8Array(W * H * 1.5);
const yuv = pass(`uniform sampler2D a; uniform vec2 r; vec3 c(vec2 p){ return texture2D(a,vec2(p.x,r.y-p.y)/r).rgb; } float Y(vec2 p){ return dot(c(p),vec3(.2126,.7152,.0722))*219./255.+16./255.; }
  float C(vec2 p,float v){ vec3 q=c(p); float y=dot(q,vec3(.2126,.7152,.0722)); return (v<.5?(q.b-y)/1.8556:(q.r-y)/1.5748)*224./255.+128./255.; }
  void main(){ vec2 f=floor(gl_FragCoord.xy); if(f.y<r.y){ float x=f.x*4.; gl_FragColor=vec4(Y(vec2(x+.5,f.y+.5)),Y(vec2(x+1.5,f.y+.5)),Y(vec2(x+2.5,f.y+.5)),Y(vec2(x+3.5,f.y+.5))); }
   else { float n=(f.y-r.y)*(r.x/4.)+f.x, q=r.x*r.y/16., v=step(q,n); n-=v*q; float w=r.x/8., row=floor(n/w), x=(n-row*w)*4.; vec4 o; for(int i=0;i<4;i++) o[i]=C(vec2((x+float(i))*2.+1.,row*2.+1.),v); gl_FragColor=o; } }`, {a: null, r: new T.Vector2(W, H)});
export function frameYUV(t, pick, n) { OUT.rt = grade; frame(t, pick, n); OUT.rt = null; yuv.uniforms.a.value = grade.texture; blit(yuv, yuvRT); R.readRenderTargetPixels(yuvRT, 0, 0, W / 4, H * 1.5, yuvBuf); return yuvBuf; }
