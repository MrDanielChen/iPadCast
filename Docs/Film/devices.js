// iPad, MacBook, Pencil and keycaps, built in code. One unit is 100 mm.
import {T, R, K, RES, col, pass, panel, FONT, type} from './core.js';
export const rr = (w, h, r, k = .5523) => { const s = new T.Shape(), x = w/2, y = h/2, c = r * k; s.moveTo(-x+r, -y); s.lineTo(x-r, -y); s.bezierCurveTo(x-r+c, -y, x, -y+r-c, x, -y+r); s.lineTo(x, y-r); s.bezierCurveTo(x, y-r+c, x-r+c, y, x-r, y); s.lineTo(-x+r, y); s.bezierCurveTo(-x+r-c, y, -x, y-r+c, -x, y-r); s.lineTo(-x, -y+r); s.bezierCurveTo(-x, -y+r-c, -x+r-c, -y, -x+r, -y); return s; };
export const slab = (w, h, d, r, b = .012, seg = 14) => { const g = new T.ExtrudeGeometry(rr(w-2*b, h-2*b, r-b), {depth: Math.max(1e-4, d-2*b), bevelThickness: b, bevelSize: b, bevelSegments: 4, curveSegments: seg}); g.translate(0, 0, -d/2+b); return g; };
export const face = (w, h, r, seg = 14) => { const g = new T.ShapeGeometry(rr(w, h, r), seg), p = g.attributes.position, u = g.attributes.uv; for (let i = 0; i < p.count; i++) u.setXY(i, p.getX(i)/w+.5, p.getY(i)/h+.5); return g; };
export const metal = (c = '#9aa0aa', r = .32) => new T.MeshStandardMaterial({color: c, metalness: 1, roughness: r});
export const gloss = (c = '#050507', r = .12) => new T.MeshStandardMaterial({color: c, metalness: 0, roughness: r});
export const screenMat = (map, g = 1) => new T.MeshStandardMaterial({color: '#020203', roughness: .1, metalness: 0, emissive: '#fff', emissiveMap: map, emissiveIntensity: g});

export function studio({top = 2.2, left = 7, right = 6, back = .8, c1 = '#58b4ff', c2 = '#8f6bff'} = {}) {
  const s = new T.Scene(), box = (c, g, x, y, z, w, h, rx = 0, ry = 0) => { const m = new T.Mesh(new T.PlaneGeometry(w, h), new T.MeshBasicMaterial({color: col(c).multiplyScalar(g), side: T.DoubleSide})); m.position.set(x, y, z); m.rotation.set(rx, ry, 0); s.add(m); };
  s.background = col('#010204'); box('#9cc4ff', top, 0, 5, 1, 7, 2.2, Math.PI/2); box(c1, left, -6, 1.6, 1.5, .8, 5, 0, Math.PI/2); box(c2, right, 6, 1.6, .5, .8, 5, 0, -Math.PI/2); box(c1, back, 0, 2, -7, 10, 1.4); box('#ffffff', top*.6, 2.5, 3, 6, 3, .5, 0, Math.PI);
  const p = new T.PMREMGenerator(R), e = p.fromScene(s, .025).texture; p.dispose(); return e;
}
export function iPad(map, g = 1) {
  const o = new T.Group(), w = 2.497, h = 1.775; o.add(new T.Mesh(slab(w, h, .055, .125, .014), metal('#8d939d', .3)));
  const gl = new T.Mesh(face(w-.022, h-.022, .115), gloss('#030304', .1)); gl.position.z = .0282; o.add(gl);
  o.screen = new T.Mesh(face(2.352, 1.645, .055), screenMat(map, g)); o.screen.position.z = .029; o.add(o.screen); o.sw = 2.352; o.sh = 1.645; return o;
}
export function mac(map, g = 1) {
  const o = new T.Group(), W = 3.557, D = 2.481, al = metal('#868c96', .36), dk = gloss('#0a0a0c', .45), base = new T.Mesh(slab(W, D, .105, .11, .022), al); base.rotation.x = -Math.PI/2; base.position.y = .07; o.add(base);
  const well = new T.Mesh(face(2.86, 1.16, .04), gloss('#060608', .6)); well.rotation.x = -Math.PI/2; well.position.set(0, .1232, -.42); o.add(well);
  const rows = [[14, .55], [14, 1], [14, 1], [13, 1], [12, 1], [11, 1]], keyG = slab(1, 1, .5, .13, .06, 3); keyG.rotateX(-Math.PI/2); let n = rows.reduce((a, r) => a + r[0], 0); const keys = new T.InstancedMesh(keyG, dk, n), M = new T.Matrix4(); let i = 0, z = -.965;
  for (const [c, hh] of rows) { const kh = .176 * hh, pw = 2.82 / c; for (let k = 0; k < c; k++) { M.makeScale(pw-.026, .03, kh-.018); M.setPosition(-1.41 + pw*(k+.5), .128, z + kh/2); keys.setMatrixAt(i++, M); } z += kh; } o.add(keys);
  const pad = new T.Mesh(face(1.5, .94, .05), metal('#7f858f', .26)); pad.rotation.x = -Math.PI/2; pad.position.set(0, .1236, .7); o.add(pad);
  const lid = o.lid = new T.Group(); lid.position.set(0, .13, -1.2); o.add(lid); const LH = 2.38;
  const shell = new T.Mesh(slab(W, LH, .05, .11, .014), al); shell.position.set(0, LH/2, -.012); lid.add(shell);
  const bz = new T.Mesh(face(W-.03, LH-.03, .1), gloss('#030304', .14)); bz.position.set(0, LH/2, .0137); lid.add(bz);
  o.sw = 3.44; o.sh = 2.15; const off = new T.Mesh(face(o.sw, o.sh, .055), gloss('#010102', .1)); off.position.set(0, LH/2+.05, .0142); lid.add(off);
  o.pw = o.sh * 1.43; o.screen = new T.Mesh(face(o.pw, o.sh, .02), screenMat(map, g)); o.screen.position.set(0, LH/2+.05, .0148); lid.add(o.screen); // full screen keeps the iPad's proportions
  const nt = new T.Mesh(face(.42, .1, .03), new T.MeshBasicMaterial({color: '#000'})); nt.position.set(0, LH-.1, .0152); lid.add(nt);
  const hg = new T.Mesh(new T.CylinderGeometry(.045, .045, 2.9, 20), gloss('#08080a', .5)); hg.rotation.z = Math.PI/2; hg.position.set(0, .105, -1.2); o.add(hg);
  o.open = x => { lid.rotation.x = T.MathUtils.lerp(Math.PI/2, -.3, x); return o; }; return o.open(1);
}
export function pencil() {
  const o = new T.Group(), wh = new T.MeshStandardMaterial({color: '#eef1f6', roughness: .22, metalness: 0}), r = .0445;
  const pts = [[.0035, 0], [.006, .012], [.0135, .05], [.0375, .185], [r, .235]].map(p => new T.Vector2(...p)); const tip = new T.Mesh(new T.LatheGeometry(new T.SplineCurve(pts).getPoints(30), 40), wh);
  const body = new T.Mesh(new T.CylinderGeometry(r, r, 1.42, 40), wh); body.position.y = .235 + .71; const end = new T.Mesh(new T.SphereGeometry(r, 32, 16), wh); end.position.y = 1.655; const ring = new T.Mesh(new T.CylinderGeometry(r*1.004, r*1.004, .006, 40), gloss('#9298a2', .3)); ring.position.y = .238; o.add(tip, ring, body, end); return o;
}
export function keycap(label, small, {w = 1, c = '#14161d', accent} = {}) {
  const o = new T.Group(), b = new T.Mesh(slab(w, 1, .42, .2, .075, 10), new T.MeshStandardMaterial({color: accent || c, roughness: .3, metalness: .1})); o.add(b);
  const p = panel(w*100, 100, g => { g.fillStyle = '#fff'; g.textAlign = 'center'; g.textBaseline = 'middle'; if (small) { g.font = `600 44px ${FONT}`; g.fillText(label, w*50, 41); g.font = `500 14px ${FONT}`; g.fillStyle = 'rgba(255,255,255,.72)'; g.fillText(small, w*50, 80); } else { g.font = `600 56px ${FONT}`; g.fillText(label, w*50, 53); } }, {scale: 7*K+1, world: .01}); p.draw('x'); p.position.z = .212; p.material.color.setScalar(1.15); o.add(p); o.body = b; return o;
}
// polished floor: samples the mirrored render, softer and dimmer with distance
export function floor(size = 60, {tint = '#071229', k = .5} = {}) {
  const m = new T.ShaderMaterial({uniforms: {refl: {value: null}, res: RES, tint: {value: col(tint)}, k: {value: k}, g: {value: 1}, pool: {value: new T.Vector3(0, 0, 4)}, t: {value: 0}, ring: {value: new T.Vector4(0, 0, 0, 0)}, rc: {value: col('#49b6ff')}},
    vertexShader: 'varying vec3 w; void main(){ vec4 p=modelMatrix*vec4(position,1.); w=p.xyz; gl_Position=projectionMatrix*viewMatrix*p; }',
    fragmentShader: `uniform sampler2D refl; uniform vec2 res; uniform vec3 tint,pool,rc; uniform float k,g,t; uniform vec4 ring; varying vec3 w;
     void main(){ vec3 V=normalize(cameraPosition-w); float fr=.35+.65*pow(1.-max(V.y,0.),3.); vec2 u=gl_FragCoord.xy/res; vec2 n=vec2(sin(w.x*9.+w.z*3.),cos(w.z*11.-w.x*4.))*.0006;
      vec3 r=textureLod(refl,u+n,1.4).rgb*.55+textureLod(refl,u,3.2).rgb*.45; float d=length(w.xz-pool.xy); vec3 c=tint*exp(-d*d/(pool.z*pool.z))*g+r*k*fr;
      if(ring.w>.001){ float q=length(w.xz-ring.xy); for(int i=0;i<4;i++){ float R=ring.z-float(i)*.85; if(R>0.) c+=rc*exp(-pow((q-R)*16.,2.))*ring.w*exp(-R*.34); } }
      gl_FragColor=vec4(c*exp(-max(d-8.,0.)*.12),1.); }`});
  const f = new T.Mesh(new T.PlaneGeometry(size, size), m); f.rotation.x = -Math.PI/2; f.u = m.uniforms; return f;
}
export function dust(n = 500, box = [12, 5, 10], {size = .018, color = '#7cc4ff', g = .7, seed = 3} = {}) {
  const p = new Float32Array(n*3), s = new Float32Array(n*2); let a = seed*7919; const r = () => (a = (a*16807) % 2147483647) / 2147483647; for (let i = 0; i < n; i++) { p.set([(r()-.5)*box[0], r()*box[1], (r()-.5)*box[2]], i*3); s.set([r(), r()], i*2); }
  const q = new T.InstancedBufferGeometry(); q.index = new T.PlaneGeometry(1, 1).index; q.setAttribute('position', new T.PlaneGeometry(1, 1).attributes.position); q.setAttribute('uv', new T.PlaneGeometry(1, 1).attributes.uv); q.setAttribute('c', new T.InstancedBufferAttribute(p, 3)); q.setAttribute('s', new T.InstancedBufferAttribute(s, 2)); q.instanceCount = n;
  const m = new T.ShaderMaterial({transparent: true, depthWrite: false, blending: T.AdditiveBlending, uniforms: {t: {value: 0}, z: {value: size}, col: {value: col(color)}, g: {value: g}, focus: {value: 6}, vel: {value: new T.Vector3(0, .04, 0)}, box: {value: new T.Vector3(...box)}, str: {value: 0}},
    vertexShader: `attribute vec3 c; attribute vec2 s; uniform float t,z,focus,str; uniform vec3 vel,box; varying vec2 u; varying float a; void main(){ vec3 p=c+vel*t*(.5+s.x)+vec3(sin(t*.4+s.y*40.),cos(t*.3+s.x*50.),sin(t*.35+s.x*31.))*.12; p.xz=mod(p.xz+box.xz*.5,box.xz)-box.xz*.5; p.y=mod(p.y,box.y);
      vec4 v=viewMatrix*modelMatrix*vec4(p,1.); float d=-v.z, b=abs(d-focus)/focus, k=z*(.5+s.x)*(1.+b*3.2); vec3 vv=mat3(viewMatrix)*vel*str; v.xy+=position.xy*k; v.xyz+=vv*position.y; u=uv; a=(.35+.65*s.y)/(1.+b*b*22.)*smoothstep(.15,.7,d); gl_Position=projectionMatrix*v; }`,
    fragmentShader: 'uniform vec3 col; uniform float g; varying vec2 u; varying float a; void main(){ float r=length(u-.5)*2.; gl_FragColor=vec4(col*g*a*smoothstep(1.,.2,r),1.); }'});
  const o = new T.Mesh(q, m); o.frustumCulled = false; o.u = m.uniforms; return o;
}
