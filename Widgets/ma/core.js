// Shared by the app and its mini widget: the timer lives in host.storage, so
// it keeps running while the window is closed and both show the same time.
const PRESETS = [[25, 5], [50, 10], [15, 3]];
const DEFAULTS = { preset: 0, phase: 'focus', endsAt: null, left: null, sound: true, log: {} };

const dayKey = () => new Date().toISOString().slice(0, 10);
const total = s => PRESETS[s.preset][s.phase === 'focus' ? 0 : 1] * 60;
const remaining = s => s.endsAt ? Math.max(0, Math.ceil((s.endsAt - Date.now()) / 1000)) : (s.left ?? total(s));
const clock = sec => `${String(Math.floor(sec / 60)).padStart(2, '0')}:${String(sec % 60).padStart(2, '0')}`;

async function loadTimer() {
  return Object.assign({}, DEFAULTS, (await store.get('timer')) || {});
}
const saveTimer = s => store.set('timer', s);

/// Ends the phase and starts the next one. A finished focus round counts.
function advance(s, counted) {
  if (s.phase === 'focus' && counted) {
    s.log[dayKey()] = (s.log[dayKey()] || 0) + 1;
    const keys = Object.keys(s.log).sort();
    while (keys.length > 14) delete s.log[keys.shift()];
  }
  s.phase = s.phase === 'focus' ? 'pause' : 'focus';
  s.left = total(s);
  s.endsAt = counted ? Date.now() + s.left * 1000 : null;
  return s;
}

/// When the time is up: whoever sees it first moves on, the other finds it done.
async function finishIfDue(s) {
  if (!s.endsAt || Date.now() < s.endsAt) return { s, finished: false };
  const fresh = await loadTimer();
  if (fresh.endsAt !== s.endsAt) return { s: fresh, finished: false };
  advance(fresh, true);
  await saveTimer(fresh);
  return { s: fresh, finished: true };
}

function chime(s) {
  if (!s.sound) return;
  try {
    const ctx = new AudioContext();
    [660, 990].forEach((f, i) => {
      const o = ctx.createOscillator(), g = ctx.createGain();
      o.type = 'sine'; o.frequency.value = f;
      const t = ctx.currentTime + i * 0.18;
      g.gain.setValueAtTime(0, t);
      g.gain.linearRampToValueAtTime(0.16, t + 0.02);
      g.gain.exponentialRampToValueAtTime(0.0001, t + 1.6);
      o.connect(g).connect(ctx.destination); o.start(t); o.stop(t + 1.7);
    });
  } catch {}
}
