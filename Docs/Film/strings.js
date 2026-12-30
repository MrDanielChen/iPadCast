// Every word on screen. Add a language here and pass ?lang= to the renderer.
export const STR = {
  en: {
    draw: 'Draw on your iPad.', live: 'Live on your Mac.', app: 'iPadCast', words: ['Mirror.', 'Record.', 'Share.'],
    usb: 'USB', usbC: 'Plug in.', wifi: 'Wi‑Fi', wifiC: 'Or go wireless.', sound: 'Sound', soundC: 'Hear it on your Mac, too.', dbl: 'Double-click.', dblC: 'Just the picture.', turn: 'Turn your iPad.', turnC: 'The window follows.',
    rec1: 'Now it', rec2: 'records.', one: 'One click.', src: ['Picture', 'iPad sound', 'Your mic'], lvl: 'Live level.', lvlC: 'Right in the sidebar.',
    marks: ['Example', 'Retake', 'Slip'], csv: 'Marked. Saved to CSV.', pause: 'Pause.', pauseC: 'Cuts the moment you press.', saved: 'Saved.', file: 'Harbour.mov', spec: 'H.264  ·  24-bit PCM  ·  48 kHz',
    tune: 'Check & tune your mic', orig: 'Original', tuned: 'Tuned', bal: 'Balanced', hifi: 'High Fidelity', balC: 'Less noise. Steadier voice.', hifiC: 'Your natural tone. Gain only.',
    tracks: 'Separate tracks.', tracksC: 'Ready for your editor.', tr: ['iPad video', '1  Mix', '2  Voice', '3  iPad'], cam: 'Your iPad is the camera.', camC: '1080p at 30 fps, with VirtualCamera4Mac', you: 'Your iPad', ppl: ['Ava', 'Leo', 'Mia', 'Kai', 'Noa'],
    isnew: 'NEW', since: v => 'NEW IN ' + v,
    b: { upd: ['One-click updates', 'Verified before it installs', 'Update & Restart', 'Restarting…'], part: ['Keeps going', 'If a movie fails, it can continue in Part 2', 'Harbour.mov', 'Harbour Part 2.mov'], wav: ['Audio only', 'No iPad needed', 'Voice.wav'], lufs: ['Even loudness', 'Normalizes your mix', 'LUFS'],
      four: ['Up to 4K', '60 fps and HEVC options', '3840 × 2160'], lang: ['Three languages', 'Follows your Mac'], obs: ['Ready for OBS', 'Clean picture over Syphon', 'Syphon Client'], meter: ['Your sidebar', 'Pick when the meter shows', 'Sidebar volume meter', 'Off', 'Only while recording', 'Always'] },
    end: 'Your iPad. On your Mac.', url: 'github.com/MrDanielChen/iPadCast', req: 'iPadCast 0.2.13   ·   Mac with Apple silicon   ·   macOS 14 or later',
  },
};
export const L = STR[new URLSearchParams(location.search).get('lang') || 'en'];
