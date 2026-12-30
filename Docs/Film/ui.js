// The iPadCast interface, redrawn from the SwiftUI sources in Sources/App.
import {T, K, R, W, H, RES, col, panel, FONT, HAN, pill, clamp, lerp} from './core.js';
const P = s => new Path2D(s);
export const IC = {
  chev: [P('M9.2 5l6.8 7-6.8 7')], pause: [, P('M6.6 4.6h2.9a1 1 0 0 1 1 1v12.8a1 1 0 0 1-1 1H6.6a1 1 0 0 1-1-1V5.6a1 1 0 0 1 1-1zM14.5 4.6h2.9a1 1 0 0 1 1 1v12.8a1 1 0 0 1-1 1h-2.9a1 1 0 0 1-1-1V5.6a1 1 0 0 1 1-1z')],
  play: [, P('M7 4.8v14.4a.9.9 0 0 0 1.4.8l11-7.2a.95.95 0 0 0 0-1.6l-11-7.2A.9.9 0 0 0 7 4.8z')], bookmark: [P('M7.4 3.4h9.2a1.5 1.5 0 0 1 1.5 1.5v15.7L12 15.9l-6.1 4.7V4.9a1.5 1.5 0 0 1 1.5-1.5z')],
  retake: [P('M5.2 8.1A8 8 0 1 1 4 12.4M4.6 3.7v4.9h4.9')], slip: [P('M5.4 4.4h13.2a2.2 2.2 0 0 1 2.2 2.2v8.2a2.2 2.2 0 0 1-2.2 2.2h-6.2L8.2 20.6V17H5.4a2.2 2.2 0 0 1-2.2-2.2V6.6a2.2 2.2 0 0 1 2.2-2.2zM7.4 9h9.2M7.4 12.6h6')],
  stop: [, P('M6.4 4.8h11.2a1.6 1.6 0 0 1 1.6 1.6v11.2a1.6 1.6 0 0 1-1.6 1.6H6.4a1.6 1.6 0 0 1-1.6-1.6V6.4a1.6 1.6 0 0 1 1.6-1.6z')], speaker: [P('M3.4 9.6v4.8h3.3l4.6 3.8V5.8L6.7 9.6zM14.4 9.2a4 4 0 0 1 0 5.6M17.2 6.7a7.6 7.6 0 0 1 0 10.6')],
  cam: [P('M4.6 6.4h8.6a2.2 2.2 0 0 1 2.2 2.2v6.8a2.2 2.2 0 0 1-2.2 2.2H4.6a2.2 2.2 0 0 1-2.2-2.2V8.6a2.2 2.2 0 0 1 2.2-2.2zM15.4 11.2l5.4-3.4v8.4l-5.4-3.4')], mic: [P('M12 3.2a2.9 2.9 0 0 1 2.9 2.9v5.4a2.9 2.9 0 0 1-5.8 0V6.1A2.9 2.9 0 0 1 12 3.2zM5.7 11.4a6.3 6.3 0 0 0 12.6 0M12 17.7v3.2M8.8 20.9h6.4')],
  ipad: [P('M4.2 5h15.6a2 2 0 0 1 2 2v10a2 2 0 0 1-2 2H4.2a2 2 0 0 1-2-2V7a2 2 0 0 1 2-2zM9.6 16.4h4.8')], mirror: [P('M7.4 14.6H4.6a1.8 1.8 0 0 1-1.8-1.8V6.2a1.8 1.8 0 0 1 1.8-1.8h9a1.8 1.8 0 0 1 1.8 1.8v1.2M10.4 9.6h9a1.8 1.8 0 0 1 1.8 1.8V18a1.8 1.8 0 0 1-1.8 1.8h-9A1.8 1.8 0 0 1 8.6 18v-6.6a1.8 1.8 0 0 1 1.8-1.8z')],
  check: [P('M5 12.6l4.6 4.6L19.4 7')], down: [P('M12 4v12.4M6.6 11.2l5.4 5.4 5.4-5.4M5 20.4h14')], wave: [P('M3 12h1.6M7 8.4v7.2M10.4 5v14M13.8 8v8M17.2 10v4M20.4 12h.6')], folder: [P('M3 7.4a2 2 0 0 1 2-2h4.4l2 2.4H19a2 2 0 0 1 2 2v7.4a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2z')],
};
export function icon(g, n, x, y, s, c = '#fff', lw = 1.75) { const [st, fl] = IC[n]; g.save(); g.translate(x - s/2, y - s/2); g.scale(s/24, s/24); g.lineWidth = lw; g.lineCap = g.lineJoin = 'round'; g.strokeStyle = g.fillStyle = c; if (st) g.stroke(st); if (fl) g.fill(fl); g.restore(); }
export const rrect = (g, x, y, w, h, r) => { g.beginPath(); g.roundRect(x, y, w, h, r); };
export const txt = (g, s, x, y, size, {w = 500, c = '#fff', a = 'left', track = 0, tn = false} = {}) => { g.font = `${w} ${size}px ${FONT}`; g.letterSpacing = (HAN(s) ? 0 : track * size) + 'px'; g.fontVariantNumeric = tn ? 'tabular-nums' : 'normal'; g.fillStyle = c; g.textAlign = a; g.textBaseline = 'middle'; g.fillText(s, x, y); g.letterSpacing = '0px'; };
export const clock = s => { s = Math.max(0, s); const m = Math.floor(s / 60), q = Math.floor(s % 60); return String(m).padStart(2, '0') + ':' + String(q).padStart(2, '0'); };
export const stamp = s => { const m = Math.floor(s / 60), q = Math.floor(s % 60), z = Math.floor(s * 1000 % 1000); return `00:${String(m).padStart(2, '0')}:${String(q).padStart(2, '0')}.${String(z).padStart(3, '0')}`; };

// Folded rail, 56 x 634 pt in a 698 pt window.
export const RAIL = {w: 56, h: 634, r: 28};
export function railIcons(g, w, h, {rec = false, time = 0, paused = false, count = 0, press = '', dot = 1} = {}) {
  const x = w/2, ink = 'rgba(255,255,255,.94)'; let y = 28; icon(g, 'chev', x, y, 19, ink, 2); y = 74; icon(g, 'mirror', x, y, 21, ink, 1.6);
  if (!rec) { y = 116; g.strokeStyle = g.fillStyle = '#ff453a'; g.lineWidth = 2.5; const k = press === 'rec' ? .86 : 1; g.beginPath(); g.arc(x, y, 12.4*k, 0, 7); g.stroke(); g.beginPath(); g.arc(x, y, 8*k, 0, 7); g.fill(); }
  else {
    y = 101; if (paused) icon(g, 'pause', x - 17, y, 9, ink); else { g.globalAlpha = dot; g.fillStyle = '#ff453a'; g.beginPath(); g.arc(x - 17, y, 3, 0, 7); g.fill(); g.globalAlpha = 1; } txt(g, clock(time), x - 10.5, y + .5, 11, {w: 600, tn: true, c: ink});
    const b = [['pause', paused ? 'play' : 'pause'], ['ex', 'bookmark'], ['re', 'retake'], ['sl', 'slip']]; y = 134; for (const [k, i] of b) { if (press === k) { g.fillStyle = 'rgba(255,255,255,.2)'; g.beginPath(); g.arc(x, y, 19, 0, 7); g.fill(); } icon(g, i, x, y, k === 'pause' ? 17 : 20, paused && k !== 'pause' ? 'rgba(255,255,255,.35)' : ink); y += 44; }
    if (press === 'stop') { g.fillStyle = 'rgba(255,69,58,.3)'; g.beginPath(); g.arc(x, y, 19, 0, 7); g.fill(); } icon(g, 'stop', x, y, 19, '#ff453a'); y += 38; g.fillStyle = 'rgba(255,255,255,.16)'; rrect(g, x - 14, y - 10, 28, 20, 10); g.fill(); txt(g, String(count), x, y + .5, 12, {w: 600, a: 'center', tn: true});
  }
  icon(g, 'speaker', x, h - 74, 21, ink); icon(g, 'cam', x, h - 30, 21, ink);
}
export const railPanel = (world, scale) => panel(RAIL.w, RAIL.h, (g, w, h, o) => railIcons(g, w, h, o), {world, scale});

// Refracting glass. It bends whatever was rendered into backRT behind it.
export function glass(w, h, r, {lod = 2.6, tint = '#0b1a3a', ta = .32, bend = .05, rim = 1, water = 0, g = 1} = {}) {
  const m = new T.ShaderMaterial({transparent: true, depthWrite: false, uniforms: {back: {value: null}, res: RES, s: {value: new T.Vector2(w, h)}, r: {value: r}, lod: {value: lod}, tint: {value: col(tint)}, ta: {value: ta}, bend: {value: bend}, rim: {value: rim}, lvl: {value: water}, t: {value: 0}, a: {value: 1}, g: {value: g}, lit: {value: new T.Vector2(-.6, .8)}, wc: {value: col('#1f8bff')}, hue: {value: 0}},
    vertexShader: 'uniform vec2 s; varying vec2 p; void main(){ p=position.xy*s; gl_Position=projectionMatrix*modelViewMatrix*vec4(p,0.,1.); }',
    fragmentShader: `uniform sampler2D back; uniform vec2 res,s,lit; uniform float r,lod,ta,bend,rim,lvl,t,a,g,hue; uniform vec3 tint,wc; varying vec2 p;
     float sd(vec2 p){ vec2 q=abs(p)-s*.5+r; return min(max(q.x,q.y),0.)+length(max(q,0.))-r; }
     vec3 tap(vec2 u,float l){ vec2 q=exp2(l)*1.1/(res*.5); return (textureLod(back,u,l).rgb*2.+textureLod(back,u+q,l).rgb+textureLod(back,u-q,l).rgb+textureLod(back,u+vec2(q.x,-q.y),l).rgb+textureLod(back,u+vec2(-q.x,q.y),l).rgb)/6.; }
     void main(){ float d=sd(p), w=fwidth(d); float al=smoothstep(w*.6,-w*.6,d); if(al<=0.) discard; float e=1e-3*s.x; vec2 n=normalize(vec2(sd(p+vec2(e,0.))-sd(p-vec2(e,0.)),sd(p+vec2(0.,e))-sd(p-vec2(0.,e)))+1e-6);
      float in_=-d/r, lens=pow(clamp(1.-in_*1.9,0.,1.),2.2); vec2 u=gl_FragCoord.xy/res; vec2 o=n*lens*bend*vec2(res.y/res.x,1.); float L=lod*(1.-lens*.55);
      vec3 c=vec3(tap(u-o*1.12,L).r,tap(u-o,L).g,tap(u-o*.88,L).b)*g; c=mix(c,tint+c*.35,ta);
      if(lvl>.001){ float x=p.x/s.x, y=p.y/s.y+.5, z=s.x/s.y; float hh=min(1.,12.*lvl)*.075*z;
        float w1=lvl+hh*sin(x*5.2+t*3.1)+hh*.5*sin(x*9.-t*4.3), w2=lvl+hh*1.1*sin(x*4.4-t*2.4+1.8)+hh*.4; float fy=fwidth(y);
        c=mix(c,c*.55+wc*.30,smoothstep(fy,-fy,y-w2)*.55); c=mix(c,c*.42+wc*(.42+.55*exp(-(w1-y)*5.)),smoothstep(fy,-fy,y-w1)*.8); float ln=abs(y-w1); c+=vec3(.55,.88,1.)*exp(-ln*ln/(z*z*.00016))*1.5; }
      float k=dot(n,normalize(lit)); float edge=smoothstep(-w*3.2-r*.045,-w*.4,d); c+=vec3(1.)*edge*rim*(.10+.95*pow(max(k,0.),2.)+.55*pow(max(-k,0.),3.)); c+=vec3(.55,.75,1.)*lens*.10*rim;
      gl_FragColor=vec4(c,al*a); }`});
  const M = new T.Mesh(new T.PlaneGeometry(1, 1), m); M.u = m.uniforms; M.frustumCulled = false; return M;
}

// 1060 x 698 pt window without its rail or picture.
export const WIN = {w: 1060, h: 698, px: 85, pw: 967, ph: 676};
export const chrome = (g, w, h, {a = 1} = {}) => { rrect(g, 0, 0, w, h, 28); g.fillStyle = `rgba(18,20,27,${.88*a})`; g.fill(); g.lineWidth = 1.2; g.strokeStyle = 'rgba(255,255,255,.22)'; rrect(g, .6, .6, w-1.2, h-1.2, 27.4); g.stroke(); ['#ff5f57', '#febc2e', '#28c840'].forEach((c, i) => { g.fillStyle = c; g.beginPath(); g.arc(26 + i*20, 28, 6.4, 0, 7); g.fill(); }); };
export function cursor(size = 46) { const p = P('M5 2.6v17.2l4.5-4.2 2.9 6.6 3.1-1.35-2.85-6.45h6.05z'); const m = panel(28, 28, g => { g.save(); g.translate(1, 1); g.shadowColor = 'rgba(0,0,0,.45)'; g.shadowBlur = 5*K; g.shadowOffsetY = 2*K; g.fillStyle = '#0b0b0d'; g.strokeStyle = '#fff'; g.lineWidth = 1.7; g.lineJoin = 'round'; g.fill(p); g.shadowColor = 'transparent'; g.stroke(p); g.restore(); }, {scale: size/28*2*K, world: size/28}); m.draw('x'); return m; }
export const newTag = (s) => { const m = panel(420, 40, (g, w, h) => { g.font = `700 17px ${FONT}`; g.letterSpacing = '1.6px'; const q = g.measureText(s).width; rrect(g, 1, 4, q + 30, 32, 16); g.fillStyle = 'rgba(255,69,58,.96)'; g.fill(); g.fillStyle = '#fff'; g.textBaseline = 'middle'; g.fillText(s, 16, 21); }, {scale: 2*K}); m.draw('x'); return m; };
export function appIcon(g, x, y, s) { // from Scripts/Icon.swift, y flipped
  g.save(); g.translate(x - s/2, y - s/2); g.scale(s/1024, s/1024); const sq = () => { g.beginPath(); const r = 412; const pt = (a, u, v) => { const c = Math.cos(a), q = Math.sin(a); return [512 + r*(u*c - v*q), 512 + r*(u*q + v*c)]; }; g.moveTo(...pt(0, 1, 0)); for (let i = 0; i < 4; i++) { const a = i*Math.PI/2; g.lineTo(...pt(a, 1, .397)); g.bezierCurveTo(...pt(a, 1, .638), ...pt(a, .988, .752), ...pt(a, .87, .87)); g.bezierCurveTo(...pt(a, .752, .988), ...pt(a, .638, 1), ...pt(a, .397, 1)); g.lineTo(...pt(a, 0, 1)); } g.closePath(); };
  sq(); const gr = g.createLinearGradient(0, 100, 0, 924); gr.addColorStop(0, '#2f8dff'); gr.addColorStop(1, '#0a4fd0'); g.fillStyle = gr; g.fill(); g.lineWidth = 46; g.lineCap = g.lineJoin = 'round'; g.strokeStyle = '#fff'; g.beginPath(); g.roundRect(387, 443, 396, 280, 56); g.fillStyle = '#3985f0'; g.fill(); g.stroke();
  g.beginPath(); g.moveTo(313, 581); g.arcTo(241, 581, 241, 301, 56); g.arcTo(241, 301, 637, 301, 56); g.arcTo(637, 301, 637, 581, 56); g.lineTo(637, 369); g.stroke(); g.restore(); }
