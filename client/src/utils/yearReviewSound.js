// Synthesized with Web Audio; silent until enable(), which needs a click or key press.

const BPM = 78;
const EIGHTH = 60 / BPM / 2;
const STEPS_PER_CHORD = 16;
const LOOKAHEAD_S = 0.25;

// Cmaj9 – Am9 – Fmaj9 – Gsus, in MIDI notes.
const PROGRESSION = [
  { bass: 36, pad: [60, 64, 67, 71, 74], arp: [72, 76, 79, 83, 86, 79] },
  { bass: 33, pad: [57, 60, 64, 67, 71], arp: [69, 72, 76, 79, 83, 76] },
  { bass: 29, pad: [53, 57, 60, 64, 67], arp: [65, 69, 72, 76, 79, 72] },
  { bass: 31, pad: [55, 60, 62, 67, 69], arp: [67, 72, 74, 79, 81, 74] },
];
// null rests.
const ARP_PATTERN = [0, null, 2, 1, 3, null, 4, 2, 5, null, 3, 1, 2, null, 4, null];
const PENTATONIC = [84, 86, 88, 91, 93, 96, 98];

const hz = (midi) => 440 * 2 ** ((midi - 69) / 12);

export function createReviewSound() {
  let ctx = null;
  let master;
  let music;
  let sfx;
  let send;
  let noise;
  let enabled = false;
  let timer = null;
  let step = 0;
  let nextTime = 0;

  function build() {
    const AudioCtx = window.AudioContext || window.webkitAudioContext;
    if (!AudioCtx) return false;
    ctx = new AudioCtx();
    const compressor = ctx.createDynamicsCompressor();
    compressor.threshold.value = -18;
    compressor.ratio.value = 3;
    compressor.connect(ctx.destination);
    master = ctx.createGain();
    master.gain.value = 0;
    master.connect(compressor);
    music = ctx.createGain();
    music.gain.value = 0.32;
    music.connect(master);
    sfx = ctx.createGain();
    sfx.gain.value = 0.55;
    sfx.connect(master);

    send = ctx.createGain();
    send.gain.value = 0.35;
    const delay = ctx.createDelay(1);
    delay.delayTime.value = EIGHTH * 3;
    const feedback = ctx.createGain();
    feedback.gain.value = 0.38;
    const tone = ctx.createBiquadFilter();
    tone.type = 'lowpass';
    tone.frequency.value = 2600;
    send.connect(delay);
    delay.connect(tone);
    tone.connect(feedback);
    feedback.connect(delay);
    tone.connect(master);

    noise = ctx.createBuffer(1, ctx.sampleRate, ctx.sampleRate);
    const data = noise.getChannelData(0);
    for (let i = 0; i < data.length; i++) data[i] = Math.random() * 2 - 1;
    return true;
  }

  function voice({ freq, type = 'sine', at, attack = 0.01, hold = 0, release = 0.4, gain = 0.2, out = sfx, echo = 0, detune = 0, filter = null }) {
    const osc = ctx.createOscillator();
    osc.type = type;
    osc.frequency.value = freq;
    osc.detune.value = detune;
    const env = ctx.createGain();
    env.gain.setValueAtTime(0, at);
    env.gain.linearRampToValueAtTime(gain, at + attack);
    env.gain.setValueAtTime(gain, at + attack + hold);
    env.gain.exponentialRampToValueAtTime(0.0001, at + attack + hold + release);
    let node = osc;
    if (filter) {
      const f = ctx.createBiquadFilter();
      f.type = 'lowpass';
      f.frequency.value = filter;
      osc.connect(f);
      node = f;
    }
    node.connect(env);
    env.connect(out);
    if (echo) {
      const e = ctx.createGain();
      e.gain.value = echo;
      env.connect(e);
      e.connect(send);
    }
    osc.start(at);
    osc.stop(at + attack + hold + release + 0.05);
  }

  function noiseBurst({ at, duration, from, to, q = 1.2, gain = 0.15, type = 'bandpass' }) {
    const src = ctx.createBufferSource();
    src.buffer = noise;
    const f = ctx.createBiquadFilter();
    f.type = type;
    f.Q.value = q;
    f.frequency.setValueAtTime(from, at);
    f.frequency.exponentialRampToValueAtTime(to, at + duration);
    const env = ctx.createGain();
    env.gain.setValueAtTime(0, at);
    env.gain.linearRampToValueAtTime(gain, at + duration * 0.35);
    env.gain.exponentialRampToValueAtTime(0.0001, at + duration);
    src.connect(f);
    f.connect(env);
    env.connect(sfx);
    src.start(at, Math.random() * 0.5);
    src.stop(at + duration + 0.05);
  }

  function bell(midi, at, gain = 0.12) {
    const f = hz(midi);
    voice({ freq: f, at, attack: 0.005, release: 1.6, gain, echo: 0.6 });
    voice({ freq: f * 2.76, at, attack: 0.005, release: 0.5, gain: gain * 0.25, echo: 0.3 });
  }

  function scheduleStep(at) {
    const chord = PROGRESSION[Math.floor(step / STEPS_PER_CHORD) % PROGRESSION.length];
    const inChord = step % STEPS_PER_CHORD;
    if (inChord === 0) {
      const length = EIGHTH * STEPS_PER_CHORD;
      for (const note of chord.pad) {
        for (const detune of [-7, 7]) {
          voice({ freq: hz(note), type: 'triangle', at, attack: 1.6, hold: length - 2.2, release: 2.4, gain: 0.018, out: music, detune, filter: 1100 });
        }
      }
      voice({ freq: hz(chord.bass), at, attack: 0.4, hold: length * 0.45, release: 1.8, gain: 0.09, out: music, filter: 400 });
    }
    const pick = ARP_PATTERN[inChord];
    if (pick != null) {
      voice({ freq: hz(chord.arp[pick]), at, attack: 0.006, release: 0.9, gain: 0.045 + (inChord % 4 === 0 ? 0.015 : 0), out: music, echo: 0.5, filter: 3200 });
    }
  }

  function scheduler() {
    if (!live()) { stopMusic(); return; }
    while (nextTime < ctx.currentTime + LOOKAHEAD_S) {
      scheduleStep(nextTime);
      nextTime += EIGHTH;
      step++;
    }
  }

  function startMusic() {
    if (timer) return;
    step = 0;
    nextTime = ctx.currentTime + 0.1;
    scheduler();
    timer = setInterval(scheduler, 90);
  }

  function stopMusic() {
    clearInterval(timer);
    timer = null;
  }

  // Its async calls reject once closed.
  const live = () => ctx && ctx.state !== 'closed';
  const quietly = (promise) => promise?.catch(() => {});

  const onVisibility = () => {
    if (!live()) return;
    if (document.hidden) quietly(ctx.suspend());
    else if (enabled) quietly(ctx.resume());
  };

  return {
    get enabled() { return enabled; },

    enable() {
      if (!live() && !build()) return false;
      enabled = true;
      quietly(ctx.resume());
      const now = ctx.currentTime;
      master.gain.cancelScheduledValues(now);
      master.gain.setValueAtTime(master.gain.value, now);
      master.gain.linearRampToValueAtTime(0.9, now + 0.8);
      startMusic();
      document.addEventListener('visibilitychange', onVisibility);
      return true;
    },

    disable() {
      enabled = false;
      if (!live()) return;
      const now = ctx.currentTime;
      master.gain.cancelScheduledValues(now);
      master.gain.setValueAtTime(master.gain.value, now);
      master.gain.linearRampToValueAtTime(0, now + 0.35);
      setTimeout(() => {
        if (enabled) return;
        stopMusic();
        if (live()) quietly(ctx.suspend());
      }, 450);
      document.removeEventListener('visibilitychange', onVisibility);
    },

    dispose() {
      stopMusic();
      document.removeEventListener('visibilitychange', onVisibility);
      if (live()) quietly(ctx.close());
      ctx = null;
      enabled = false;
    },

    whoosh() {
      if (!enabled) return;
      noiseBurst({ at: ctx.currentTime, duration: 0.9, from: 260, to: 1800, gain: 0.07 });
    },

    roll(ms, { ticks = 16, landing = 79 } = {}) {
      if (!enabled) return;
      const start = ctx.currentTime + 0.02;
      const d = ms / 1000;
      for (let i = 0; i < ticks; i++) {
        const at = start + d * (1 - (1 - i / ticks) ** (1 / 2.4));
        voice({ freq: 2400 + (i % 3) * 180, type: 'square', at, attack: 0.001, release: 0.025, gain: 0.018, filter: 5000 });
      }
      bell(landing, start + d, 0.1);
      bell(landing + 7, start + d + 0.06, 0.06);
    },

    chime(midi = 76) {
      if (!enabled) return;
      bell(midi, ctx.currentTime + 0.01, 0.07);
    },

    shutters(count, gapMs = 70, delayMs = 300) {
      if (!enabled) return;
      const base = ctx.currentTime + delayMs / 1000;
      for (let i = 0; i < Math.min(count, 12); i++) {
        const at = base + (i * gapMs) / 1000;
        noiseBurst({ at, duration: 0.05, from: 4000, to: 2500, q: 0.8, gain: 0.12, type: 'highpass' });
        noiseBurst({ at: at + 0.07, duration: 0.04, from: 3000, to: 2000, q: 0.8, gain: 0.08, type: 'highpass' });
      }
    },

    sparkle() {
      if (!enabled) return;
      const now = ctx.currentTime + 0.02;
      PENTATONIC.forEach((note, i) => bell(note, now + i * 0.075, 0.05));
    },
  };
}
