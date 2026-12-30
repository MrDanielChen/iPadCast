// The picture that runs through the film: Victoria Harbour in one line of light.
import {T, K, clamp, lerp, pass, blit, mipRT, R, SUB, col, rnd} from './core.js';

export const SILK = `
vec3 silk(vec2 p,float t){
  vec3 c=mix(vec3(.02,.30,.98),vec3(.16,.68,1.),smoothstep(.25,1.05,p.y));
  c=mix(c,vec3(.80,.62,1.),smoothstep(.6,1.6,p.x)*smoothstep(.3,.95,p.y)*.75);
  for(int i=0;i<6;i++){ float f=float(i),k=f/5.;
    float y=.84-.15*f+.115*sin(p.x*(2.0+.33*f)+f*1.73+t*(.21+.035*f))+.05*sin(p.x*(4.1-.35*f)-f*2.4-t*.33);
    float d=y-p.y, w=fwidth(d)+.0006, m=smoothstep(-w,w,d);
    float fold=.5+.5*sin(p.x*4.2+f*2.1+d*10.+t*.45);
    vec3 lit=mix(vec3(.03,.50,1.),vec3(.42,.93,1.),fold);
    lit=mix(lit,vec3(.70,.50,1.),smoothstep(.75,1.65,p.x+.22*sin(f*2.+t*.2))*.9);
    vec3 deep=mix(vec3(.0,.20,.92),vec3(.0,.045,.50),k);
    vec3 s=mix(deep,lit,exp(-max(d,0.)*(5.5+4.*fold)));
    s+=vec3(.05,.18,.35)*pow(fold,6.)*exp(-max(d,0.)*5.);
    s+=vec3(.45,.8,1.)*exp(-max(d,0.)*220.)*.75;
    c=mix(c*(1.-.42*exp(-max(-d,0.)*11.)),s,m);
  }
  return pow(max(c,0.),vec3(2.2));
}`;
export const silkMat = o => pass(SILK + `uniform float t,g,asp,zoom; uniform vec2 off; void main(){ vec2 p=(vUv-.5)*zoom+.5+off; p.x=(p.x-.5)*asp+.8; gl_FragColor=vec4(silk(p,t)*g,1.); }`, {t: 0, g: 1, asp: 16/9, zoom: 1, off: new T.Vector2(), ...o});

// ---- one-line skyline, 1000 units wide, waterline at 0 ----
const arc = (x0, y0, cx, cy, x1, y1, n = 14) => [...Array(n)].map((_, i) => { const u = (i + 1) / n, v = 1 - u; return [v*v*x0 + 2*u*v*cx + u*u*x1, v*v*y0 + 2*u*v*cy + u*u*y1]; });
export const MAIN = (() => {
  const p = [[-14, 3]]; const go = (...q) => { for (const a of q) p.push(a); }, last = () => p[p.length-1];
  const bl = (w, h, roof) => { const [x] = last(); go([x, h]); if (roof === 's') go([x+w*.3, h], [x+w*.3, h+14], [x+w*.7, h+14], [x+w*.7, h]); if (roof === 't') go([x+w*.5, h+18]); if (roof === 'a') go([x+w*.5, h], [x+w*.5, h+34], [x+w*.5, h]); go([x+w, h]); };
  go([18, 3]); bl(26, 58); bl(22, 92, 's'); bl(24, 70); go([98, 16]);
  // Convention Centre: three sweeping roofs
  for (const [a, b, c, d, e, f] of [[98,16,118,66,158,58],[158,58,150,40,150,36],[150,36,176,86,226,70],[226,70,214,48,212,42],[212,42,240,74,276,34],[276,34,280,18,290,16]]) go(...arc(a, b, c, d, e, f));
  bl(20, 120); bl(22, 168, 's');
  // Central Plaza
  go([338, 236], [338, 302], [344, 302], [352, 332], [362, 352], [362, 420], [362, 352], [372, 332], [380, 302], [386, 302], [386, 150]);
  bl(22, 150); bl(20, 206, 's'); bl(22, 176); go([456, 120]);
  // Bank of China: the prism, its bracing and two masts
  go([456, 226], [508, 122], [508, 226], [456, 120], [456, 226], [482, 278], [508, 226], [508, 330], [482, 278], [482, 382], [488, 394], [488, 452], [488, 394], [496, 380], [496, 440], [496, 380], [508, 330], [508, 96]);
  bl(30, 96); go([538, 208], [548, 208], [548, 224], [578, 224], [578, 208], [588, 208], [588, 130]); // HSBC
  bl(44, 272); bl(18, 150); bl(24, 192, 'a'); go([674, 110]);
  // Two IFC and its crown
  go([674, 372], [679, 398], [684, 414], [689, 424], [692, 412], [696, 429], [700, 414], [704, 431], [708, 414], [712, 429], [716, 412], [719, 424], [724, 414], [729, 398], [734, 372], [734, 104]);
  bl(26, 104); bl(26, 214, 's'); bl(16, 138); go([802, 268], [812, 300], [818, 300], [818, 348], [818, 300], [824, 300], [834, 268], [834, 128]); // The Center
  bl(24, 128); bl(24, 178); bl(22, 118, 's'); bl(26, 146); bl(24, 84); bl(24, 104, 't'); go([978, 3], [1014, 3]);
  return p;
})();
const cr = (P, n = 10) => { const o = []; for (let i = 0; i < P.length - 1; i++) { const [a, b, c, d] = [P[Math.max(0, i-1)], P[i], P[i+1], P[Math.min(P.length-1, i+2)]]; for (let j = 0; j < n; j++) { const u = j / n; o.push([0, 1].map(k => .5 * (2*b[k] + (c[k]-a[k])*u + (2*a[k]-5*b[k]+4*c[k]-d[k])*u*u + (3*b[k]-a[k]-3*c[k]+d[k])*u*u*u))); } } o.push(P[P.length-1]); return o; };
export const PEAK = cr([[-20,120],[60,168],[130,205],[215,238],[300,300],[380,330],[450,356],[520,398],[585,412],[640,392],[700,352],[770,318],[850,262],[930,214],[1020,160]]);
export const DETAIL = (() => { const r = rnd(5), L = [], T_ = [[18,44,58],[44,66,92],[66,90,70],[290,310,120],[310,332,168],[342,382,296],[388,406,150],[408,426,206],[430,450,176],[512,534,96],[592,632,272],[636,650,150],[654,674,192],[680,728,366],[736,758,104],[762,784,214],[788,800,138],[806,830,262],[836,856,128],[860,880,178],[884,902,118],[908,930,146],[934,954,84]];
  for (const [a, b, h] of T_) { const v = r() < .5; if (v) for (let x = a + 5; x < b - 2; x += 5.5) L.push([[x, 8 + r()*14], [x, h - 8 - r()*20]]); else for (let y = 14; y < h - 6; y += 7.5) L.push([[a + 4, y], [b - 3 - (r() < .3 ? r()*10 : 0), y]]); } return L; })();
export const FERRY = [[[-52,10],[-58,24],[58,24],[50,10],[-52,10]], [[-46,24],[-46,38],[46,38],[46,24]], [[-38,38],[-38,49],[38,49],[38,38]], [[-10,49],[-10,64],[8,64],[8,49]], [[-30,49],[-30,78]], [[30,49],[30,78]], ...[-36,-24,-12,0,12,24,36].map(x => [[x,27],[x,35]])];
export const plen = P => { const l = [0]; for (let i = 1; i < P.length; i++) l.push(l[i-1] + Math.hypot(P[i][0]-P[i-1][0], P[i][1]-P[i-1][1])); return l; };
const ML = plen(MAIN); export const MLEN = ML[ML.length-1];
export function at(s, P = MAIN, L = ML) { s = clamp(s, 0, L[L.length-1]); let i = 1; while (i < L.length - 1 && L[i] < s) i++; const u = (s - L[i-1]) / (L[i] - L[i-1] || 1); return [lerp(P[i-1][0], P[i][0], u), lerp(P[i-1][1], P[i][1], u)]; }

// Lines are capsules with an analytic core and halo. MAX blending keeps the joints clean.
export function ribbon(paths, {w = 2.2, halo = 9, color = '#8fdcff', hot = '#fff', gain = 1, flip = false, k = .16} = {}) {
  const p = [], a = [], b = [], l = [], ix = []; let L = 0; const e = w + halo;
  for (const P of paths) { for (let i = 1; i < P.length; i++) { const A = P[i-1], B = P[i], d = Math.hypot(B[0]-A[0], B[1]-A[1]); if (d < 1e-6) continue; const ux = (B[0]-A[0])/d*e, uy = (B[1]-A[1])/d*e, n = p.length / 3;
    p.push(A[0]-ux-uy, A[1]-uy+ux, 0, A[0]-ux+uy, A[1]-uy-ux, 0, B[0]+ux-uy, B[1]+uy+ux, 0, B[0]+ux+uy, B[1]+uy-ux, 0); for (let j = 0; j < 4; j++) { a.push(...A); b.push(...B); l.push(L, d); } ix.push(n, n+1, n+2, n+2, n+1, n+3); L += d; } }
  const g = new T.BufferGeometry(); g.setAttribute('position', new T.Float32BufferAttribute(p, 3)); g.setAttribute('A', new T.Float32BufferAttribute(a, 2)); g.setAttribute('B', new T.Float32BufferAttribute(b, 2)); g.setAttribute('L', new T.Float32BufferAttribute(l, 2)); g.setIndex(ix);
  const m = new T.ShaderMaterial({transparent: true, depthWrite: false, side: T.DoubleSide, blending: T.CustomBlending, blendEquation: T.MaxEquation, blendSrc: T.OneFactor, blendDst: T.OneFactor,
    uniforms: {w: {value: w}, h: {value: halo}, c: {value: col(color)}, hot: {value: col(hot)}, g: {value: gain}, prog: {value: 1e9}, tail: {value: -1e9}, gap: {value: 0}, k: {value: k}, t: {value: 0}, rip: {value: flip ? 1 : 0}, head: {value: 0}, pulse: {value: -1e9}},
    vertexShader: 'attribute vec2 A,B,L; varying vec2 v,vA,vB,vL; uniform float rip,t; void main(){ v=position.xy; vA=A; vB=B; vL=L; vec3 q=position; if(rip>.5){ q.y=-q.y*.62; q.x+=(sin(q.y*.17+t*1.9)*2.6+sin(q.y*.41-t*2.7)*1.3)*min(1.,-q.y*.03); } gl_Position=projectionMatrix*modelViewMatrix*vec4(q,1.); }',
    fragmentShader: `uniform float w,h,g,prog,tail,k,rip,head,pulse,gap; uniform vec3 c,hot; varying vec2 v,vA,vB,vL;
     void main(){ vec2 d=vB-vA; float ln=vL.y, u=clamp(dot(v-vA,d)/(ln*ln),0.,1.), l=vL.x+u*ln; float mx=clamp((prog-vL.x)/ln,0.,1.), mn=clamp((tail-vL.x)/ln,0.,1.);
      if(vL.x>prog||vL.x+ln<tail) discard; u=clamp(u,mn,mx); l=vL.x+u*ln; float r=length(v-vA-d*u), f=fwidth(r)+1e-5;
      float core=smoothstep(w*.5+f*.6,w*.5-f*.6,r), gl=exp(-r*r/(h*h*.18))*k; float hd=head*exp(-(prog-l)*.035)+1.6*exp(-pow((l-pulse)*.02,2.));
      vec3 o=(mix(c,hot,.35+.4*clamp(hd,0.,1.))*core+c*gl)*(1.+hd*3.)*g; if(rip>.5) o*=exp(-abs(v.y)*.0075)*.55; if(gap>.5) o*=smoothstep(gap,gap+170.,abs(v.x)); gl_FragColor=vec4(o,1.); }`});
  const M = new T.Mesh(g, m); M.frustumCulled = false; M.u = m.uniforms; M.len = L; return M;
}

// ---- the finished picture, rendered live into a texture ----
export class Harbour {
  constructor(w = 2048, asp = 1.43) {
    this.asp = asp; this.rt = mipRT(w * Math.min(1, K + .35), w * Math.min(1, K + .35) / asp, {anisotropy: 8}); this.tex = this.rt.texture; this.WL = .335;
    this.bg = pass(SILK + `uniform float t,fill,WL,asp,sky; void main(){ vec2 p=vUv; float y=p.y;
      vec3 s=mix(vec3(.020,.085,.30),vec3(.0015,.004,.020),smoothstep(WL,WL+.55,y)); s+=vec3(.10,.03,.30)*exp(-pow((p.x-.62)*2.2,2.)-pow((y-.62)*3.2,2.))*.55*sky; s+=vec3(.0,.16,.42)*exp(-(y-WL)*13.)*.5*sky;
      vec2 q=vec2(p.x*asp+.2, y/WL*.98); vec3 w=silk(q,t*1.5); float dp=smoothstep(0.,.9,y/WL); w=mix(w*.85,w*.34,dp*.65);
      vec3 dk=vec3(.002,.007,.028)+vec3(.0,.02,.07)*smoothstep(.0,1.,y/WL); w=mix(dk,w,fill);
      float e=fwidth(y); vec3 c=mix(w,s,smoothstep(WL-e,WL+e,y)); c+=vec3(.2,.7,1.)*exp(-abs(y-WL)*420.)*.35*fill; c*=1.-.55*pow(abs(p.x-.5)*2.,4.)*1.; gl_FragColor=vec4(c,1.); }`, {t: 0, fill: 1, WL: this.WL, asp, sky: 1});
    this.scene = new T.Scene(); this.cam = new T.OrthographicCamera(0, 1000, 1000 / asp, 0, -10, 10); const y0 = this.WL * 1000 / asp;
    const add = (P, o) => { const r = ribbon(P, o); r.position.y = y0; this.scene.add(r); return r; };
    this.peak = add([PEAK], {w: 1.5, halo: 8, color: '#7a6cff', gain: .75}); this.det = add(DETAIL, {w: .9, halo: 2.5, color: '#2f8bff', gain: .42, k: .1});
    this.main = add([MAIN], {w: 2.7, halo: 13, gain: 1.45}); this.refl = add([MAIN], {w: 3, halo: 9, gain: .8, flip: true});
    this.ferry = add(FERRY, {w: 2.1, halo: 9, color: '#ffc46b', gain: 1.3}); this.ferryR = add(FERRY, {w: 2.4, halo: 7, color: '#ffb04a', gain: .6, flip: true}); this.y0 = y0;
  }
  // p: how much of the line is drawn, fill: water light, d: secondary detail
  render(t, {p = 1, fill = 1, d = 1, ferry = 1, pulse = -1e9, head = 0, g = 1} = {}) {
    if (SUB.i % 4) return this.tex;
    Object.assign(this.bg.uniforms.t, {value: t}); this.bg.uniforms.fill.value = fill; this.bg.uniforms.sky.value = .25 + .75 * fill; blit(this.bg, this.rt);
    const pr = p >= 1 ? 1e9 : p * MLEN; for (const r of [this.main, this.refl]) { r.u.prog.value = pr; r.u.t.value = t; r.u.head.value = head; r.u.pulse.value = pulse; } this.main.u.g.value = 1.45 * g; this.refl.u.g.value = .8 * (.25 + .75 * fill);
    this.det.u.g.value = .42 * d; this.det.visible = d > .01; this.peak.u.prog.value = d >= 1 ? 1e9 : d * this.peak.len; this.peak.visible = d > .01;
    const x = 210 + ((t * 13) % 760); for (const f of [this.ferry, this.ferryR]) { f.visible = ferry > .01; f.position.set(x, this.y0 - 96 + Math.sin(t*1.6)*1.5, 0); f.scale.set(1.15, 1.15, 1); f.u.t.value = t; } this.ferry.u.g.value = 1.3 * ferry; this.ferryR.u.g.value = .6 * ferry;
    R.setRenderTarget(this.rt); R.render(this.scene, this.cam); return this.tex;
  }
}
