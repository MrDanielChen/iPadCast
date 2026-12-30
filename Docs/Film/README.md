# iPadCast introduction film

68 seconds, 4K at 60 fps, no narrator. Nothing here is recorded: three.js draws
the picture and NumPy synthesises the music and effects. The film uses no stock
footage, samples or screenshots.

The iPadCast window is redrawn from the SwiftUI sources, so it is an
illustration. It isn't a capture of the running app.

## Render

You need Node 20 or later, Python 3 with NumPy, SciPy and Pillow, FFmpeg, and the
Inter font family (the film uses Inter Display).

```bash
npm install && npx playwright install chromium
```

```bash
./make.sh
```

A full 4K render takes one to two hours on four CPU cores with 16 GB of memory.
Each job needs up to 4 GB, so three run at once. Set `JOBS` to change that. For a quick draft, use
`./make.sh 540`. To look at single moments, name their times in seconds:

```bash
node render.mjs still 1080 6.0,33.0,41.2 out/check.jpg 3 640
```

## Files

| File | Contents |
| --- | --- |
| `strings.js` | Every word on screen |
| `shots.js` | The 13 shots and their timing |
| `score.py` | Music and sound effects, 120 BPM |
| `art.js` | Harbour skyline and silk waves |
| `devices.js` | iPad, Mac, Pencil and keycaps |
| `ui.js` | iPadCast window, icons and pointer |
| `core.js` | Renderer: motion blur, bloom, glass, type and colour |
| `render.mjs` | Headless browser to stills or video |

## Languages

`strings.js` holds English, Traditional Chinese (Hong Kong) and Simplified
Chinese. Choose one with `LANG_`:

```bash
LANG_=zh-HK ./make.sh
```

The picture and the score keep their timing in every language. After you change
a word, check that it still fits.

## Timing

A beat is half a second, so every hit lands on a whole frame. `score.py` also
writes `out/audio.json`, which moves the meters, waveforms and equaliser. Run it
again after you change the music.
