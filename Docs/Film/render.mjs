// node render.mjs still 540 1.0,2.5,...        -> out/stills/*.jpg and a contact sheet
// node render.mjs video 2160 0 4080 part.mp4   -> frames [a, b)
// node render.mjs hash 270 0 4080 out.txt 10    -> a digest of every 10th frame, to compare two versions
import {chromium} from 'playwright';
import v8 from 'v8'; import vm from 'vm'; v8.setFlagsFromString('--expose-gc'); const gc = vm.runInNewContext('gc'); // 12 MB a frame at 2160: collect often
import http from 'http'; import fs from 'fs'; import path from 'path'; import {spawn, execFileSync} from 'child_process';
const [mode, h, ...a] = process.argv.slice(2), root = process.cwd(); let ff = null, sink = null; const mime = {js: 'text/javascript', html: 'text/html', json: 'application/json', css: 'text/css', woff2: 'font/woff2'};
const srv = http.createServer((q, s) => { if (q.method === 'POST') { q.on('data', d => { if (!ff.stdin.write(d)) { q.pause(); ff.stdin.once('drain', () => q.resume()); } }); q.on('end', () => s.end()); return; }
  const f = path.join(root, decodeURIComponent(q.url.split('?')[0])); fs.readFile(f, (e, b) => { if (e) { s.statusCode = 404; return s.end(); } s.setHeader('content-type', mime[f.split('.').pop()] || 'application/octet-stream'); s.end(b); }); }).listen(0, '127.0.0.1');
await new Promise(r => srv.once('listening', r)); const base = `http://127.0.0.1:${srv.address().port}`;
const b = await chromium.launch({args: ['--use-gl=angle', '--use-angle=swiftshader', '--enable-unsafe-swiftshader', '--ignore-gpu-blocklist', '--js-flags=--max-old-space-size=3000 --expose-gc']});
const p = await b.newPage(); p.setDefaultTimeout(0); const bad = m => /ERR|THREE\.|Error|BOOT|error/.test(m); p.on('console', m => { if (bad(m.text())) console.log(m.text().slice(0, 1800)); }); p.on('pageerror', e => console.log('PAGE', e.message));
const rg = mode !== 'still' ? `&a=${a[0]/60}&b=${a[1]/60}` : ''; await p.goto(`${base}/film.html?h=${h}${rg}${process.env.Q || ''}`); await p.waitForFunction('window.ready', null, {timeout: 60000}); if (await p.evaluate('window.ready') < 0) process.exit(1);
if (mode === 'still') { fs.mkdirSync('out/stills', {recursive: true}); const ts = a[0].split(',').map(Number), out = a[1] || 'out/sheet.jpg', fs_ = []; const t0 = Date.now();
  for (const t of ts) { const q0 = Date.now(), d = await p.evaluate(n => still(n), Math.round(t * 60)); if (process.env.TIME) console.log(t, Date.now() - q0, JSON.stringify(await p.evaluate(() => { const x = Object.fromEntries(Object.entries(globalThis.P_ || {}).map(([k, v]) => [k, Math.round(v)])); globalThis.P_ = {}; return x; }))); const f = `out/stills/${t.toFixed(2)}.jpg`; fs.writeFileSync(f, Buffer.from(d.split(',')[1], 'base64')); fs_.push(f); }
  console.log(((Date.now() - t0) / ts.length | 0) + ' ms/frame'); const cols = +(a[2] || 3), w = +(a[3] || 640);
  execFileSync(process.env.PYTHON || 'python3', ['-c', `import sys\nfrom PIL import Image,ImageDraw,ImageFont\nfs=sys.argv[4:];c=int(sys.argv[2]);w=int(sys.argv[3]);h=w*9//16;S=Image.new('RGB',(c*w,-(-len(fs)//c)*h))\nfor i,f in enumerate(fs):\n  im=Image.open(f).resize((w,h),Image.LANCZOS);d=ImageDraw.Draw(im);d.rectangle((0,0,52,16),fill=(0,0,0));d.text((3,2),f.split('/')[-1][:-4],fill=(255,230,0));S.paste(im,(i%c*w,i//c*h))\nS.save(sys.argv[1],quality=90)`, out, String(cols), String(w), ...fs_]);
} else if (mode === 'hash') { const [A, B, out, step = 1] = a, L = []; ff = {stdin: null}; const {createHash} = await import('crypto');
  for (let n = +A; n < +B; n += +step) { const H = createHash('md5'); ff.stdin = {write: d => (H.update(d), true)}; await p.evaluate(async ([n, u]) => { await push(n, u); if (n % 8 === 0) gc(); }, [n, base + '/f']); L.push(n + ' ' + H.digest('hex')); } fs.writeFileSync(out, L.join('\n') + '\n');
} else { const [A, B, out, crf = '9'] = a, w = Math.round(h * 16 / 9);
  ff = spawn('ffmpeg', ['-v', 'error', '-y', '-f', 'rawvideo', '-pix_fmt', 'yuv420p', '-s', `${w}x${h}`, '-r', '60', '-color_range', 'tv', '-colorspace', 'bt709', '-i', '-', '-c:v', 'libx264', '-preset', 'ultrafast', '-crf', crf, '-g', '30', '-color_primaries', 'bt709', '-color_trc', 'bt709', '-colorspace', 'bt709', '-color_range', 'tv', '-threads', '2', out], {stdio: ['pipe', 'inherit', 'inherit']});
  const t0 = Date.now(); let A_ = 0, B_ = 0; for (let n = +A; n < +B; n++) { const [x, y] = await p.evaluate(async ([n, u]) => { const r = await push(n, u); if (n % 3 === 0 && globalThis.gc) gc(); return r; }, [n, base + '/f']); A_ += x; B_ += y; if (n % 4 === 0) gc(); const k = n + 1 - A; if (k % 30 === 0 || n === B - 1) console.log(`${out} ${k}/${B - A} render ${A_/k | 0} ms, send ${B_/k | 0} ms`); }
  ff.stdin.end(); await new Promise(r => ff.on('close', r)); }
await b.close(); srv.close();
