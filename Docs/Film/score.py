"""iPadCast film score. Everything is synthesised here: no samples, no licences.
120 BPM, 48 kHz. A beat is 0.5 s, so every hit lands on a whole 60 fps frame."""
import json, sys
from functools import lru_cache
import numpy as np
from scipy import signal
from scipy.io import wavfile

SR, DUR = 48000, 68.0
N = int(SR * DUR)
rng = np.random.default_rng(7)
BEAT, BAR = 0.5, 2.0
sec = lambda s: int(round(s * SR))
tt = lambda d: np.arange(sec(d)) / SR
midi = lambda n: 440.0 * 2 ** ((n - 69) / 12)
db = lambda x: 10 ** (x / 20)

class Bus:
    def __init__(s): s.x = np.zeros((N, 2))
    def add(s, t, sig, gain=1.0, pan=0.0):
        if sig.ndim == 1:
            a = (pan + 1) * np.pi / 4
            sig = np.stack([sig * np.cos(a), sig * np.sin(a)], 1) * 1.2
        i = sec(t); j = max(0, -i); k = min(len(sig), N - i)
        if k > j: s.x[i + j:i + k] += sig[j:k] * gain

drums, bass, chords, lead, vox, pad, fx, dry = (Bus() for _ in range(8))

def filt(x, kind, f, order=2):
    return signal.sosfilt(signal.butter(order, f, kind, fs=SR, output='sos'), x, axis=0)

def sweep(x, f0, f1, order=2, kind='lowpass', curve=1.0, block=512):
    """Block-wise moving filter with carried state."""
    y = np.empty_like(x); n = len(x); zi = None
    for a in range(0, n, block):
        p = (a / max(1, n - 1)) ** curve
        f = f0 * (f1 / f0) ** p
        sos = signal.butter(order, min(f, SR * .45), kind, fs=SR, output='sos')
        if zi is None: zi = np.zeros((sos.shape[0], 2) + x.shape[1:])
        y[a:a + block], zi = signal.sosfilt(sos, x[a:a + block], axis=0, zi=zi)
    return y

def env(d, a=.005, r=.05, curve=1):
    n = sec(d); e = np.ones(n); A = max(1, sec(a)); R = max(1, sec(r))
    e[:A] = np.linspace(0, 1, A); e[-R:] *= np.linspace(1, 0, R) ** curve
    return e

def saw(f, d, ph=0.0):
    p = (tt(d) * f + ph) % 1.0; dt = f / SR
    y = 2 * p - 1
    a = p < dt; b = p > 1 - dt
    y[a] -= (2 * p[a] / dt - (p[a] / dt) ** 2 - 1)
    q = (p[b] - 1) / dt; y[b] -= q * q + 2 * q + 1
    return y

@lru_cache(None)
def supersaw(f, d, spread=.012, voices=7):
    out = np.zeros((sec(d), 2))
    for v in range(voices):
        k = (v / (voices - 1) - .5) * 2
        s = saw(f * (1 + k * spread), d, rng.random())
        out += np.stack([s * (.5 - .42 * k), s * (.5 + .42 * k)], 1)
    return out / voices ** .5

# ---------- drums ----------
def kick(d=.42):
    t = tt(d); f = 47 + 150 * np.exp(-t * 34) + 500 * np.exp(-t * 260)
    y = np.sin(2 * np.pi * np.cumsum(f) / SR) * np.exp(-t * 7.5)
    y += .25 * filt(rng.standard_normal(len(t)), 'highpass', 2500) * np.exp(-t * 320)
    return np.tanh(y * 2.1) * .9 * env(d, .0005, .06)
def clap():
    t = tt(.34); n = filt(filt(rng.standard_normal((len(t), 2)), 'highpass', 850), 'lowpass', 8500)
    e = sum(np.where(t >= o, np.exp(-(t - o) * 130), 0) for o in (0, .011, .022)) * .6
    e += np.where(t >= .03, np.exp(-(t - .03) * 17), 0)
    return n * e[:, None] * .55
def snare():
    t = tt(.3); y = np.sin(2 * np.pi * (185 + 90 * np.exp(-t * 60)) * t) * np.exp(-t * 22)
    return np.tanh(1.6 * (y * .8 + filt(rng.standard_normal(len(t)), 'highpass', 1400) * np.exp(-t * 19) * .6)) * .7
def hat(d=.06, dec=70):
    t = tt(d); m = sum(np.sign(np.sin(2 * np.pi * f * t)) for f in (3127, 4211, 5333, 6521, 8089))
    return filt(m * .16 + rng.standard_normal(len(t)) * .5, 'highpass', 7800) * np.exp(-t * dec) * .5
def tom(f):
    t = tt(.4); return np.tanh(1.7 * np.sin(2 * np.pi * np.cumsum(f * (1 + .9 * np.exp(-t * 26))) / SR)) * np.exp(-t * 9) * .8
K, C, S, H, O = kick(), clap(), snare(), hat(), hat(.26, 14)

# ---------- pitched ----------
CH = {'Bm': (47, (59, 62, 66, 69, 73)), 'G': (43, (59, 62, 66, 67, 74)), 'D': (50, (57, 62, 66, 69, 76)),
      'A': (45, (57, 61, 64, 69, 71)), 'Em': (40, (55, 59, 62, 66, 71))}
bars = {4:'Bm',5:'G',6:'D',7:'A',8:'Bm',9:'G',11:'Bm',12:'G',13:'D',14:'A',15:'Bm',17:'G',18:'Bm',19:'G',20:'D',
        21:'Bm',22:'G',23:'D',24:'A',25:'Bm',26:'G',27:'A',28:'Bm',29:'A',30:'G',31:'A',32:'D',33:'D'}

@lru_cache(None)
def pluck(n, d=.5, bright=1.0):
    f = midi(n); t = tt(d); y = np.zeros(len(t))
    for h in range(1, 22):
        if f * h > 15000: break
        y += np.sin(2 * np.pi * f * h * t * (1 + .00012 * h * h) + h) / h * np.exp(-t * (5 + h * 2.6 / bright))
    return y * env(d, .001, .08) * .55
@lru_cache(None)
def bell(n, d=1.8, idx=2.2):
    f = midi(n); t = tt(d)
    return np.sin(2*np.pi*f*t + idx*np.exp(-t*5)*np.sin(2*np.pi*f*3.5*t)) * np.exp(-t*3.1) * env(d,.001,.2) * .5
@lru_cache(None)
def reese(n, d, f0=500, f1=1400):
    f = midi(n); y = saw(f*.996, d, .1) + saw(f*1.004, d, .6) + .6*np.sign(np.sin(2*np.pi*f*.5*tt(d)))
    return np.tanh(sweep(y, f0, f1, 4) * .8) * env(d, .004, .03) * .5
@lru_cache(None)
def sub(n, d):
    f = midi(n); f = f if f > 38 else f * 2
    return np.tanh(1.3 * np.sin(2 * np.pi * f * tt(d))) * env(d, .006, .03) * .62
VOW = {'a': ((800, 80), (1200, 90), (2600, 130), (3500, 160)), 'o': ((450, 60), (820, 80), (2600, 120), (3400, 150)),
       'e': ((420, 60), (1950, 100), (2650, 120), (3500, 150)), 'u': ((330, 50), (720, 80), (2500, 120), (3400, 150))}
@lru_cache(None)
def sing(n, d, v0='o', v1='a', vib=1.0, scoop=2.0):
    """A small formant singer. It stands in for the microphone track."""
    t = tt(d); f = midi(n - scoop * np.exp(-t * 26)) * (1 + .007 * vib * np.sin(2 * np.pi * 5.4 * t) * np.clip(t * 3, 0, 1))
    ph = np.cumsum(f) / SR; p = ph % 1
    g = np.where(p < .6, np.sin(np.pi * p / .6) ** 2, 0); g = np.diff(g, prepend=0) * 22
    g += rng.standard_normal(len(t)) * .02
    out = np.zeros(len(t))
    for v, w in ((v0, np.exp(-t * 9)), (v1, 1 - np.exp(-t * 9))):
        for (fc, bw), amp in zip(VOW[v], (1, .7, .32, .2)):
            b, a = signal.iirpeak(fc, fc / bw, fs=SR); out += signal.lfilter(b, a, g) * amp * w
    return out * env(d, .018, .09) * .9

# ---------- effects ----------
def riser(d, f0=250, f1=9000):
    n = rng.standard_normal((sec(d), 2)); y = sweep(n, f0, f1, 2, 'highpass', 1.2) * .5
    e = np.linspace(0, 1, sec(d)) ** 2.4
    tone = np.zeros(sec(d)); t = tt(d)
    for k in (0, 7, 12): tone += np.sin(2*np.pi*np.cumsum(midi(47+k)*2**(t/d*2))/SR)
    return (filt(y, 'lowpass', 6500) * .42 + tone[:, None] * .13) * e[:, None]
def boom(d=2.6):
    t = tt(d); y = np.sin(2*np.pi*np.cumsum(33 + 70*np.exp(-t*9))/SR) * np.exp(-t*1.9)
    n = filt(rng.standard_normal((len(t), 2)), 'lowpass', 3000) * np.exp(-t*6)[:, None] * .45
    return (np.tanh(1.9*y)[:, None] * .8 + n) * env(d, .001, .4)[:, None]
def whoosh(d=.7, f0=300, f1=5000, pan0=-.8, pan1=.8, peak=.55):
    n = sec(d); x = np.linspace(0, 1, n); y = sweep(rng.standard_normal(n), f0, f1, 2, 'bandpass' if 0 else 'lowpass', .8)
    y = filt(y, 'highpass', 180); e = np.exp(-((x - peak) / .2) ** 2)
    a = (pan0 + (pan1 - pan0) * x + 1) * np.pi / 4
    return np.stack([y*e*np.cos(a), y*e*np.sin(a)], 1) * .7
def click(f=2600, d=.03):
    t = tt(d); return (np.sin(2*np.pi*f*t)*np.exp(-t*240) + .5*np.sin(2*np.pi*f*.31*t)*np.exp(-t*150)) * .7
def key(f=210):
    t = tt(.12); y = np.sin(2*np.pi*f*(1+.6*np.exp(-t*90))*t)*np.exp(-t*48)
    return np.tanh(2*(y + filt(rng.standard_normal(len(t)), 'bandpass', (1800, 6000))*np.exp(-t*150)*.7)) * .55
def scratch(d, rate=9):
    n = sec(d); t = tt(d); y = filt(filt(rng.standard_normal(n), 'highpass', 2200), 'lowpass', 7800)
    m = .5 + .5*np.sin(2*np.pi*np.cumsum(rate*(1+.5*np.sin(2*np.pi*.7*t)))/SR)
    grain = np.abs(filt(rng.standard_normal(n), 'lowpass', 60)); grain /= grain.max()
    return y * (.25 + .75*m) * (.35 + grain) * env(d, .03, .12) * .28

# ================= arrangement =================
# 0-8 s: a pencil line in the dark
dry.add(.5, key(300), .5); dry.add(.5, bell(86, 2.4, 1.2), .16)
for a, d in ((.55, 1.25), (1.95, .95), (3.05, .85), (4.05, 1.3), (5.45, .9), (6.45, .95)): dry.add(a, scratch(d), .62, -.12)
for t0, ch, d in ((0.3, 'Bm', 3.9), (4.0, 'G', 2.1), (6.0, 'A', 1.55)):
    y = sum(supersaw(midi(n), d, .008) for n in CH[ch][1]); e = env(d, 1.1 if t0 < 1 else .25, .25)
    pad.add(t0, sweep(y, 260 if t0 < 4 else 700, 900 if t0 < 4 else (1800 if t0 < 6 else 5200)) * e[:, None], .085)
for i, n in enumerate((71, 74, 78, 81, 78, 83, 86, 85)): lead.add(1.0 + i*.375, pluck(n, .9, .8), .2, (-1)**i*.45)
for i in range(16): lead.add(4.0 + i*.21875, pluck((71,74,78,81,83,86,90,93)[i % 8], .5, 1 + i*.05), .13 + .008*i, (-1)**i*.55)
fx.add(4.0, boom(2.4), .42); fx.add(3.55, whoosh(.9, 200, 3000), .5); fx.add(5.4, riser(2.1), .62)
for i in range(14):
    t0 = 6 + (i*.125 if i < 8 else 1 + (i-8)*.0833); drums.add(t0, snare(), .10 + .022*i)
# 7.5-8.0 is silence.

def groove(b0, b1, hats=1, claps=1, four=True, ghost=True):
    for b in range(b0, b1):
        t0 = b*BAR
        for q in range(4):
            if four or q in (0, 2): drums.add(t0+q*BEAT, K, .92); kicks.append(t0+q*BEAT)
            if claps and q % 2: drums.add(t0+q*BEAT, C, .62)
            if hats:
                drums.add(t0+q*BEAT+.25, O, .42, .2)
                for s in range(4): drums.add(t0+q*BEAT+s*.125, H, (.42, .2, .32, .25)[s], (-.35, .3)[s % 2])
        if ghost: drums.add(t0+1.875, S, .2, .25); drums.add(t0+.875, K, .35)
kicks = []
RHY = ((0, .36), (.375, .36), (.75, .22), (1.0, .36), (1.375, .36), (1.75, .23))
@lru_cache(None)
def stab_(notes, d, cut):
    return sweep(sum(supersaw(midi(n), d, .013) for n in notes), cut[1], cut[0], 2) * env(d, .003, .07)[:, None]
def harmony(b0, b1, cut=(1500, 6500), g=.115, stab=True, bassy=True, arp=.17):
    for b in range(b0, b1):
        ch = bars.get(b)
        if not ch: continue
        root, notes = CH[ch]; t0 = b*BAR
        if stab:
            for o, d in RHY:
                chords.add(t0+o, stab_(notes, d, cut), g)
        y = sum(supersaw(midi(n), BAR, .009, 5) for n in notes[:4])
        pad.add(t0, filt(y, 'lowpass', cut[0]*1.3) * env(BAR, .05, .12)[:, None], .05)
        if bassy:
            for o, d in RHY: bass.add(t0+o, sub(root, d), .85); bass.add(t0+o, reese(root, d, 1500, 420), .34)
        if arp:
            seq = [notes[k]+12 for k in (0, 2, 4, 1, 3, 2, 4, 3, 0, 2, 4, 1, 3, 4, 2, 1)]
            for s, n in enumerate(seq): lead.add(t0+s*.125, pluck(n, .4, 1.3), arp*(1 if s % 4 else 1.35), (-1)**s*.5)
HOOK = ((0, 78, .34, 'o', 'a'), (.375, 81, .34, 'a', 'o'), (.75, 83, .7, 'o', 'e'), (1.5, 81, .22, 'e', 'a'), (1.75, 78, .24, 'a', 'o'),
        (2.0, 76, .34, 'o', 'a'), (2.375, 78, .34, 'a', 'o'), (2.75, 74, 1.0, 'o', 'a'))
def hook(t0, g=.5, tr=0):
    for o, n, d, a, b in HOOK:
        v = sing(n-12+tr, d, a, b); vox.add(t0+o, v, g); vox.add(t0+o+.012, sing(n+tr, d, a, b), g*.32, .35)

# 8-20 title and mirror
fx.add(8.0, boom(3.2), .95); fx.add(8.0, whoosh(1.4, 9000, 400, 0, 0, .05), .55)
groove(4, 10); harmony(4, 10); hook(8.0); hook(16.0)
for i, t0 in enumerate((10.0, 10.5, 11.0)): fx.add(t0, tom((98, 123, 147)[i]), .5)
fx.add(11.55, whoosh(.8), .7); fx.add(13.6, whoosh(.7, 400, 4000, .8, -.8), .55); fx.add(15.6, whoosh(.7), .5); fx.add(17.7, whoosh(.5, 300, 3500, .6, -.6), .5)
dry.add(12.0, key(150), .7); dry.add(12.02, bell(90, .8, 1), .14)                       # plug
for i in range(3): dry.add(14.0+i*.25, bell(83+i*5, 1.0, .8), .15, (-.4, 0, .4)[i])       # radio rings
dry.add(18.5, click(), .7); dry.add(18.625, click(), .7); fx.add(19.0, whoosh(.55, 500, 6000, -.5, .5), .55)
# 20-22 the red circle
fx.add(20.0, boom(2.2), 1.0)
for q in range(3): t0 = 20+q*.5; drums.add(t0, tom(62), .55); drums.add(t0+.16, tom(56), .3)
y = supersaw(midi(35), 1.9, .01) + supersaw(midi(42), 1.9, .01); bass.add(20.0, sweep(y, 120, 1600, 4, curve=2)*env(1.9, .05, .05)[:, None], .26)
fx.add(20.6, riser(1.35), .5); dry.add(21.5, click(1900, .05), 1.0); dry.add(21.5, bell(78, 1.2, 1.5), .2)
# 22-32 recording
fx.add(22.0, boom(2.6), .8); groove(11, 16); harmony(11, 16, (900, 4200), .1); hook(24.0, .42)
for t0 in (24.0, 24.5, 25.0): dry.add(t0, bell({24.0:78, 24.5:81, 25.0:85}[t0], .7, 1.2), .16)
fx.add(27.55, whoosh(.7), .6)
for i, t0 in enumerate((28.0, 29.0, 30.0)):
    dry.add(t0-.12, key(230), .55); dry.add(t0-.06, key(205), .6); dry.add(t0, key(160), 1.0)
    fx.add(t0, tom((123, 110, 98)[i]), .6); dry.add(t0+.02, bell((86, 83, 78)[i], 1.0, 1.8), .2)
for i in range(6): dry.add(30.5+i*.0833, click(1500+i*260, .02), .4, -.4+.16*i)
# 32.0 Pause: the music bus is cut on this exact sample. 34.0 resumes.
dry.add(32.0, key(140), 1.0); dry.add(33.88, key(230), .6); dry.add(33.94, key(200), .7); dry.add(34.0, key(150), 1.0)
groove(17, 18); harmony(17, 18, (1800, 8000), .13); fx.add(34.0, boom(2.4), .95); hook(34.0-2.0, 0)
for o, n, d, a, b in HOOK[:5]: vox.add(34.0+o, sing(n-12, d, a, b), .5); vox.add(34.012+o, sing(n, d, a, b), .16, .35)
dry.add(35.0, click(1700, .05), 1.0); dry.add(35.02, bell(81, 1.2, 1), .2); dry.add(35.14, bell(86, 1.4, 1), .2); fx.add(35.5, whoosh(.6), .55)
# 36-42 Original -> Tuned; the tuned half is the same phrase without the damage
groove(18, 21); harmony(18, 21, (1700, 7500), .125); hook(36.0, .56); hook(40.0, .4)
fx.add(37.4, riser(.62, 500, 9000), .5); fx.add(38.0, boom(1.8), .6); dry.add(38.0, bell(90, 1.6, 1), .2); dry.add(40.0, click(), .7)
fx.add(41.6, whoosh(.7, 300, 5000, .7, -.7), .6)
# 42-46 stems (see the mutes below)
groove(21, 23); harmony(21, 23, (1700, 7500), .125); hook(42.0, .62)
for t0 in (42.0, 43.0, 44.0): dry.add(t0, click(2100, .04), .8)
# 46-52 camera
fx.add(45.6, whoosh(.8), .6); fx.add(46.0, boom(2.2), .7); groove(23, 26); harmony(23, 26, (1500, 7000), .115); hook(48.0, .45)
for i in range(5): dry.add(48.0+i*.125, bell((74, 78, 81, 86, 90)[i], .8, .9), .15, -.5+.25*i)
dry.add(48.0, click(), .6); fx.add(51.4, riser(.65, 400, 9000), .5)
# 52-60 everything else, one hit a second
fx.add(52.0, boom(2.4), .9); groove(26, 30); harmony(26, 30, (2000, 9000), .13, arp=.2); hook(52.0, .5); hook(56.0, .5)
for i in range(8): fx.add(51.78+i, whoosh(.42, 600, 6500, (-.7, .7)[i % 2], (.7, -.7)[i % 2]), .42); dry.add(52.0+i, click(1500+130*i, .04), .55)
fx.add(58.0, riser(2.0), .7)
for i in range(20): drums.add(58+(i*.125 if i < 8 else 1+(i-8)*.0833), S, .08+.017*i)
# 60-68 home
fx.add(60.0, boom(4.0), 1.0)
for b, ch in ((30, 'G'), (31, 'A'), (32, 'D')):
    d = BAR if b < 32 else 3.9; y = sum(supersaw(midi(n), d, .01) for n in CH[ch][1])
    pad.add(b*BAR, sweep(y, 3800, 1500 if b < 32 else 350)*env(d, .02, .15 if b < 32 else 2.6)[:, None], .12)
    bass.add(b*BAR, sub(CH[ch][0], min(d, 2.6))*env(min(d, 2.6), .01, .5), .8)
for q in range(8): drums.add(60+q*.5, K, .7 if q < 7 else 0); kicks.append(60+q*.5)
for q in range(4): drums.add(60.5+q, C, .42)
hook(60.0, .4)
for i, n in enumerate((74, 78, 81, 86, 90, 93)): lead.add(64.0+i*.25, bell(n, 2.6, .8), .17, (-1)**i*.5)
dry.add(65.9, scratch(.5, 7), .3); dry.add(66.5, key(300), .4); dry.add(66.5, bell(86, 1.5, 1.2), .15)

# ================= mix =================
def reverb(x, d=2.4, pre=.018, lo=260, hi=7500):
    n = sec(d); t = tt(d); ir = rng.standard_normal((n, 2)) * np.exp(-t*6.2/d)[:, None]
    ir = filt(filt(ir, 'highpass', lo), 'lowpass', hi); ir /= np.sqrt((ir**2).sum(0))
    y = np.stack([signal.fftconvolve(x[:, c], ir[:, c])[:N] for c in (0, 1)], 1)
    p = sec(pre); return np.concatenate([np.zeros((p, 2)), y[:-p]])
def delay(x, d=.375, fb=.42, n=5):
    y = np.zeros_like(x)
    for k in range(1, n+1):
        o = sec(d*k)
        if o < N: y[o:] += (x[:N-o, ::-1] if k % 2 else x[:N-o]) * fb**k
    return filt(filt(y, 'highpass', 400), 'lowpass', 6000)
duck = np.ones(N); t = tt(.34); shape = 1 - .86*np.exp(-((t-.0)/.115)**1.6)
for k in kicks:
    i = sec(k); m = min(len(shape), N-i)
    if m > 0: duck[i:i+m] = np.minimum(duck[i:i+m], shape[:m])
D = duck[:, None]
for b in (chords, pad): b.x = filt(b.x, 'highpass', 170)
bass.x = filt(bass.x, 'highpass', 32)
def gate(b, keep):
    """Solo a stem: 6 ms fades keep the joins free of clicks."""
    g = np.ones(N); g[sec(42):sec(44)] = 0
    for a, z in keep: g[sec(a):sec(z)] = 1
    k = np.hanning(sec(.006)); b.x *= signal.fftconvolve(g, k/k.sum(), 'same')[:, None]
def stem(x, a, z, n=960):
    m = np.abs(x[sec(a):sec(z)]).max(1); m = m[:len(m)//n*n].reshape(n, -1).max(1); return np.round(m/m.max(), 3).tolist()
stems = {'voice': stem(vox.x, 42, 46), 'pad': stem(drums.x*.8+chords.x+lead.x+pad.x, 42, 46)}; stems['mix'] = np.round(np.maximum(np.array(stems['voice'])*.8, stems['pad']), 3).tolist()
gate(vox, [(42, 43)])
for b in (drums, bass, chords, lead, pad): gate(b, [(43, 44)])

voice = vox.x + delay(vox.x, .375, .34)*.45 + reverb(vox.x, 1.8)*.34
music = drums.x*.92 + bass.x*D*.95 + (chords.x + reverb(chords.x, 1.9)*.22)*(.25+.75*D) \
      + (pad.x + reverb(pad.x, 3.2)*.5)*(.35+.65*D) + (lead.x + delay(lead.x)*.5 + reverb(lead.x, 2.6)*.34)*(.55+.45*D) \
      + voice*(.6+.4*D) + reverb(drums.x, .7, .005, 500)*.07 + fx.x*.8 + reverb(fx.x, 2.8)*.13
# "Original": narrow, dull, boxy, with fan noise and mains hum. It opens in the last few frames.
a, z = sec(36), sec(38); seg = music[a:z]; mono = seg.mean(1, keepdims=True).repeat(2, 1)
bad = filt(filt(mono, 'lowpass', 1500, 2), 'highpass', 260, 2)*1.25; tn = tt(2.0)
hiss = filt(filt(rng.standard_normal((z-a, 1)).repeat(2, 1), 'highpass', 1500, 1), 'lowpass', 9000, 1)*.05
hum = (np.sin(2*np.pi*100*tn) + .6*np.sin(2*np.pi*200*tn) + .3*np.sin(2*np.pi*300*tn))[:, None]*.035
fade = np.ones(z-a); fade[-sec(.02):] = np.linspace(1, 0, sec(.02))
music[a:z] = bad + (hiss + hum)*fade[:, None]
# hard edits: silence before the drop and the pause itself
def cut(x, a, z, f=.0015):
    g = np.ones(N); g[sec(a):sec(z)] = 0; m = sec(f); g[sec(a)-m:sec(a)] = np.linspace(1, 0, m); g[sec(z):sec(z)+m] = np.linspace(0, 1, m); return x*g[:, None]
music = cut(cut(music, 7.52, 8.0), 32.0, 34.0)
mix = music + (dry.x + reverb(dry.x, 2.0)*.22)*.85
def shelf(x, f, g, high):
    A = 10**(g/40); w = 2*np.pi*f/SR; c = np.cos(w); al = np.sin(w)/2*np.sqrt(2); r = 2*np.sqrt(A)*al; q = 1 if high else -1
    b = [A*((A+1)+q*(A-1)*c+r), -2*q*A*((A-1)+q*(A+1)*c), A*((A+1)+q*(A-1)*c-r)]
    a = [(A+1)-q*(A-1)*c+r, 2*q*((A-1)-q*(A+1)*c), (A+1)-q*(A-1)*c-r]
    return signal.lfilter(np.array(b)/a[0], np.array(a)/a[0], x, axis=0)
mix = shelf(shelf(shelf(mix, 105, -4.5, False), 2200, 6.5, True), 7000, 2.5, True)
# bus compression, then a soft ceiling
det = np.sqrt(signal.fftconvolve((mix**2).mean(1), np.hanning(sec(.05))/np.hanning(sec(.05)).sum(), 'same').clip(1e-9))
gr = np.minimum(1, (det/db(-11))**(-.3)); mix = mix*gr[:, None]
mix *= .82/np.percentile(np.abs(mix), 99.95); mix = np.where(np.abs(mix) < .6, mix, np.sign(mix)*(.6 + .4*np.tanh((np.abs(mix)-.6)/.4)))
from scipy.signal import lfilter
def lufs(x):
    y = lfilter([1.53512485958697, -2.69169618940638, 1.19839281085285], [1, -1.69065929318241, .73248077421585], x, axis=0)
    y = lfilter([1, -2, 1], [1, -1.99004745483398, .99007225036621], y, axis=0); return -.691+10*np.log10((y**2).mean(0).sum()+1e-12)
def gated(x):
    v = np.array([lufs(x[i:i+sec(.4)]) for i in range(0, N-sec(.4), sec(.1))]); p = 10**(v/10)
    v2 = v[(v > -70)]; r = 10*np.log10((10**(v2/10)).mean())-10; return 10*np.log10(p[(v > r) & (v > -70)].mean())
end = np.ones(N); end[-sec(1.0):] = np.linspace(1, 0, sec(1.0))**1.5; mix *= end[:, None]
for n, a, z in (('ink',0,4),('build',4,7.5),('title',8,12),('mirror',12,20),('red dot',20,22),('record',22,28),('markers',28,32),('PAUSE',32.4,33.8),('resume',34,36),
                ('original',36,38),('tuned',38,42),('solo voice',42,43),('solo iPad',43,44),('camera',46,52),('more',52,60),('end',60,65)):
    q = mix[sec(a):sec(z)]; sp = np.abs(np.fft.rfft(q.mean(1)))**2; f = np.fft.rfftfreq(len(q), 1/SR); T = sp.sum()+1e-9
    print(f'{n:11s}{lufs(q):7.1f} LUFS  peak {np.abs(q).max():.2f}  <120Hz {sp[f<120].sum()/T:4.0%}  120-2k {sp[(f>=120)&(f<2000)].sum()/T:4.0%}  2k-8k {sp[(f>=2000)&(f<8000)].sum()/T:5.1%}  >8k {sp[f>=8000].sum()/T:5.1%}')
mix *= db(-14.0 - gated(mix))
# look-ahead limiter to -1.5 dBFS leaves room for true peaks and AAC
from scipy.ndimage import maximum_filter1d
pk = maximum_filter1d(np.abs(mix).max(1), sec(.006)); g = np.minimum(1, db(-1.6)/np.maximum(pk, 1e-6))
h = np.hanning(sec(.006)); mix *= signal.fftconvolve(g, h/h.sum(), 'same')[:, None]; print('peak', np.abs(signal.resample_poly(mix, 4, 1, axis=0)).max())
wavfile.write('out/score.wav', SR, (mix*(2**31-1)).astype(np.int32))

# per-frame data so the picture follows the actual sound
F = 60; nf = int(DUR*F); hop = SR//F; mono = mix.mean(1); w = np.hanning(2048); edges = np.geomspace(45, 12000, 33)
fr = np.fft.rfftfreq(2048, 1/SR); bands = np.zeros((nf, 32)); rms = np.zeros(nf); kk = np.zeros(nf)
mp = np.pad(mono, (1024, 2048))
for i in range(nf):
    s = mp[i*hop:i*hop+2048]; m = np.abs(np.fft.rfft(s*w))
    for b in range(32): 
        sel = (fr >= edges[b]) & (fr < max(edges[b+1], edges[b]+24)); bands[i, b] = m[sel].mean() if sel.any() else 0
    rms[i] = np.sqrt((s[512:1536]**2).mean())
bands = bands*(np.arange(32)*.09+1); bands /= np.percentile(bands, 99.3); bands = bands.clip(0, 1)**.6
for i in range(1, nf): bands[i] = np.maximum(bands[i], bands[i-1]*.86); rms[i] = max(rms[i], rms[i-1]*.88)
for k in kicks:
    if 32 <= k < 34: continue
    for j in range(30):
        i = int(round(k*F))+j
        if i < nf: kk[i] = max(kk[i], np.exp(-j/7))
json.dump({**stems, 'bands': np.round(bands, 3).tolist(), 'rms': np.round(rms/rms.max(), 3).tolist(), 'kick': np.round(kk, 3).tolist()}, open('out/audio.json', 'w'))
