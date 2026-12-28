#!/usr/bin/env node
/*
 * Synthesizes Emojio's animal voices and puts them in the app's voice set.
 *
 * Each animal is modelled the way animals make noise: a pitched source (throat,
 * syrinx or lips) with its own pitch contour, shaped by the resonances of a
 * moving mouth, plus breath and roughness. Everything is computed here; there
 * are no recordings.
 *
 * The note on the staff is the pitch the call settles on, so tunes still work.
 * `semi` moves an animal to its natural register, but always by whole octaves
 * from the offset it had in 1.1.8, so songs made before keep their notes.
 *
 * Run:  node tools/generate-animal-voices.js [--wav <dir>] [name ...]
 *   --wav <dir>  only write WAVs there, to listen to; the app is left alone
 * Needs oggenc (brew install vorbis-tools).
 */
const fs = require('fs');
const os = require('os');
const path = require('path');
const { execFileSync } = require('child_process');

const SR = 44100;
const BLOCK = 64; // resonances and levels are updated this often
const VOICES_DIR = path.resolve(__dirname, '../app/assets/voices');
const MANIFEST = path.join(VOICES_DIR, 'manifest.json');
const STAFF_MID = 67; // G4, the middle of the staff (G3..G5)
const ZONES = [-16, -12, -8, -4, 0, 4, 8, 12, 16]; // around the middle

const hz = (m) => 440 * Math.pow(2, (m - 69) / 12);
const NOTES = ['C', 'C#', 'D', 'D#', 'E', 'F', 'F#', 'G', 'G#', 'A', 'A#', 'B'];
const noteName = (m) => NOTES[m % 12] + (Math.floor(m / 12) - 1);

function prng(seed) {
  let a = seed >>> 0;
  return () => {
    a = (a + 0x6d2b79f5) >>> 0;
    let t = Math.imul(a ^ (a >>> 15), 1 | a);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return (((t ^ (t >>> 14)) >>> 0) / 4294967296) * 2 - 1;
  };
}

// A number, or breakpoints [[seconds, value], ...] joined by smooth curves.
function at(c, t) {
  if (typeof c === 'number') return c;
  if (c === undefined) return 0;
  if (t <= c[0][0]) return c[0][1];
  for (let i = 1; i < c.length; i++) {
    if (t <= c[i][0]) {
      const [t0, a] = c[i - 1];
      const [t1, b] = c[i];
      const x = (t - t0) / (t1 - t0);
      return a + (b - a) * x * x * (3 - 2 * x);
    }
  }
  return c[c.length - 1][1];
}

/*
 * One call. All of these may be curves over time:
 *   pitch   semitones from the note        amp     loudness of the voiced part
 *   mouth   [[Hz, width, gain], ...]       breath  loudness of the noise
 *   tilt    how fast overtones fade (0 bright .. 2 pure)
 *   rough   depth of the growl, at roughHz sub     level of the octave-down rasp
 *   vib     depth in semitones, at vibHz   jitter  random pitch, in semitones
 * hiss is noise resonances apart from the mouth's; body keeps the plain note
 * audible under the resonances; drive overdrives the whole thing.
 */
function call(midi, v, seed) {
  const n = Math.ceil(v.dur * SR);
  const out = new Float32Array(n);
  const rnd = prng(seed);
  const base = hz(midi);
  // A higher note comes from a smaller animal: resonances follow part-way.
  const size = Math.pow(2, ((midi - STAFF_MID - v.semi) / 12) * 0.3);
  const body = v.body ?? 0.12;
  const bands = [...(v.mouth || []), ...(v.hiss || [])].map((b, i) => ({
    b, voiced: i < (v.mouth || []).length, s1: 0, s2: 0,
  }));
  const gainAt = (f, t) => {
    let g = 0.015;
    for (const [fc, bw, lv] of v.mouth || []) {
      const x = (f - at(fc, t) * size) / ((at(bw, t) * size) / 2);
      g += at(lv, t) / Math.sqrt(1 + x * x);
    }
    return g;
  };
  // Partials of half the pitch: the even ones are the note's own overtones,
  // the odd ones the rasp of a throat pushed too hard.
  const step = v.sub ? 1 : 2;
  const maxPartials = Math.min(400, Math.floor((2 * 16000) / (base * 0.6)));
  let prev = new Float64Array(maxPartials + 1);
  let next = new Float64Array(maxPartials + 1);
  const offsets = Float64Array.from(prev, () => rnd() * 0.6);
  let phase = 0, growl = 0, vib = 0, wander = 0, wanderTo = 0, flutter = 0;

  for (let start = 0; start < n; start += BLOCK) {
    const t = start / SR;
    if ((start / BLOCK) % 6 === 0) wanderTo = rnd();
    wander += (wanderTo - wander) * 0.3;
    flutter += (rnd() - flutter) * 0.2;
    const f = base * Math.pow(2, (at(v.pitch, t) + at(v.jitter, t) * wander +
      at(v.vib, t) * Math.sin(vib)) / 12);
    vib += (2 * Math.PI * at(v.vibHz ?? 6, t) * BLOCK) / SR;
    const tilt = at(v.tilt ?? 1, t);
    const sub = at(v.sub, t);
    [prev, next] = [next, prev];
    for (let m = step; m <= maxPartials; m += step) {
      const pf = (m * f) / 2;
      let a = 0;
      if (pf < 16000) {
        a = (gainAt(pf, t) * Math.pow(Math.max(1, m / 2), -tilt)) * (m % 2 ? sub : 1);
        if (m === 2) a += body;
      }
      next[m] = a;
    }
    if (start === 0) prev.set(next);
    for (const s of bands) {
      const fc = Math.min(15000, at(s.b[0], t) * size);
      s.g = Math.tan((Math.PI * fc) / SR);
      s.k = Math.max(0.05, (at(s.b[1], t) * size) / fc);
      s.lv = at(s.b[2], t);
    }
    const amp0 = at(v.amp, t), amp1 = at(v.amp, t + BLOCK / SR);
    const br0 = at(v.breath, t), br1 = at(v.breath, t + BLOCK / SR);
    const rough = at(v.rough, t);
    const roughHz = at(v.roughHz ?? 30, t) * (1 + 0.35 * flutter);

    for (let i = 0; i < BLOCK && start + i < n; i++) {
      const x = i / BLOCK;
      phase += (Math.PI * f) / SR; // half the pitch
      growl += (2 * Math.PI * roughHz) / SR;
      let s = 0;
      for (let m = step; m <= maxPartials; m += step) {
        const a = prev[m] + (next[m] - prev[m]) * x;
        if (a > 1e-4) s += a * Math.sin(m * phase + offsets[m]);
      }
      const white = rnd();
      let noise = 0, hiss = 0;
      for (const b of bands) {
        const d = 1 / (1 + b.g * (b.g + b.k));
        const bp = d * (b.s1 + b.g * (white - b.s2));
        const lp = b.s2 + b.g * bp;
        b.s1 = 2 * bp - b.s1;
        b.s2 = 2 * lp - b.s2;
        if (b.voiced) noise += b.lv * b.k * bp; else hiss += b.lv * b.k * bp;
      }
      // Growl opens and shuts like a throat: quick on, slower off.
      const g = 1 - rough * Math.pow(0.5 - 0.5 * Math.cos(growl), 0.7);
      out[start + i] = g * (s * (amp0 + (amp1 - amp0) * x) +
        noise * 2.2 * (br0 + (br1 - br0) * x)) + hiss;
    }
  }
  return out;
}

// A run of small calls: each [start, level, call overrides].
function sequence(midi, v, seed) {
  const out = new Float32Array(Math.ceil(v.dur * SR));
  v.calls.forEach(([start, level, over], i) => {
    const part = call(midi, { ...v, ...over }, seed + i * 977);
    const from = Math.round(start * SR);
    for (let j = 0; j < part.length && from + j < out.length; j++) out[from + j] += part[j] * level;
  });
  return out;
}

// Loudness as an ear (or a phone speaker) has it: lows count for less.
function loudness(x) {
  const a = Math.exp((-2 * Math.PI * 350) / SR);
  let lp = 0, best = 0, sum = 0;
  const w = Math.round(0.08 * SR);
  const sq = new Float32Array(x.length);
  for (let i = 0; i < x.length; i++) {
    lp = a * lp + (1 - a) * x[i];
    const y = x[i] - lp;
    sq[i] = y * y;
    sum += sq[i] - (i >= w ? sq[i - w] : 0);
    best = Math.max(best, sum / w);
  }
  return Math.sqrt(best);
}

function render(name, midi) {
  const v = ANIMALS[name];
  let seed = 2166136261;
  for (const c of `${name}:${midi}`) seed = Math.imul(seed ^ c.charCodeAt(0), 16777619);
  const x = v.calls ? sequence(midi, v, seed) : call(midi, v, seed);
  let peak = 0;
  for (const s of x) peak = Math.max(peak, Math.abs(s));
  if (v.drive) {
    for (let i = 0; i < x.length; i++) x[i] = Math.tanh((x[i] / peak) * v.drive);
  }
  const fade = Math.round(0.012 * SR);
  for (let i = 0; i < fade; i++) x[x.length - 1 - i] *= i / fade;
  for (let i = 0; i < 44; i++) x[i] *= i / 44;
  peak = 0;
  for (const s of x) peak = Math.max(peak, Math.abs(s));
  const gain = Math.min(0.9 / peak, (LEVEL * (v.level ?? 1)) / loudness(x));
  for (let i = 0; i < x.length; i++) x[i] *= gain;
  return x;
}

const LEVEL = 0.13; // the middle of the app's other voices, measured the same way

// ---------------------------------------------------------------- the animals

const ANIMALS = {
  // "Ruff!": a cough of breath, the mouth snapping open and shut.
  dog: {
    emoji: '🐶', semi: 0, dur: 0.24,
    pitch: [[0, -5], [0.035, 1], [0.09, 0], [0.22, -8]],
    amp: [[0, 0], [0.012, 1], [0.08, 0.9], [0.14, 0.35], [0.23, 0]],
    breath: [[0, 0.5], [0.03, 0.45], [0.12, 0.2], [0.23, 0]],
    mouth: [[[[0, 420], [0.05, 900], [0.2, 450]], 220, 1], [[[0, 900], [0.05, 1500], [0.2, 900]], 320, 0.8], [2700, 600, 0.35]],
    tilt: 0.75, rough: 0.35, roughHz: 62, sub: 0.35, jitter: 0.5, drive: 1.8,
  },
  // Two thin, yelping barks.
  fox: {
    emoji: '🦊', semi: 5, dur: 0.4,
    pitch: [[0, -3], [0.04, 2], [0.09, 0], [0.15, -6]],
    amp: [[0, 0], [0.012, 1], [0.09, 0.8], [0.16, 0]],
    breath: [[0, 0.25], [0.1, 0.3], [0.17, 0]],
    mouth: [[[[0, 700], [0.05, 1250], [0.15, 800]], 350, 1], [[[0, 1700], [0.05, 2500], [0.15, 1800]], 500, 0.7], [4000, 900, 0.3]],
    tilt: 0.8, rough: 0.3, roughHz: 75, sub: 0.4, jitter: 0.5, drive: 1.5,
    calls: [[0, 1, {}], [0.19, 0.85, {}]],
  },
  // "M-e-ow": nasal, then wide open, then rounding off.
  cat: {
    emoji: '🐱', semi: 0, dur: 0.68,
    pitch: [[0, -4], [0.1, 0], [0.24, 1.5], [0.42, 0], [0.66, -5]],
    amp: [[0, 0], [0.03, 0.45], [0.09, 0.6], [0.2, 1], [0.4, 0.8], [0.67, 0]],
    breath: [[0, 0.02], [0.25, 0.07], [0.66, 0.02]],
    mouth: [
      [[[0, 320], [0.08, 420], [0.24, 1050], [0.4, 850], [0.64, 420]], 200, 1],
      [[[0, 1500], [0.1, 2500], [0.26, 1900], [0.44, 1300], [0.64, 800]], 260, 0.9],
      [[[0, 2900], [0.2, 3500], [0.64, 2800]], 500, [[0, 0.1], [0.12, 0.45], [0.6, 0.15]]],
    ],
    tilt: 0.7, vib: 0.2, vibHz: 7, jitter: 0.25,
  },
  // "Oink": a snort through the nose that breaks into a squeal.
  pig: {
    emoji: '🐷', semi: -12, dur: 0.36,
    pitch: [[0, -3], [0.1, -1], [0.2, 2], [0.28, 0], [0.35, -3]],
    amp: [[0, 0], [0.015, 0.9], [0.1, 0.8], [0.2, 1], [0.35, 0]],
    breath: [[0, 0.7], [0.1, 0.6], [0.19, 0.2], [0.35, 0.1]],
    mouth: [[[[0, 420], [0.12, 520], [0.22, 380]], 160, 1], [[[0, 950], [0.12, 1150], [0.24, 2300]], 240, 1], [[[0, 2300], [0.24, 3100]], 450, 0.6]],
    tilt: 0.55, rough: [[0, 0.95], [0.13, 0.8], [0.22, 0.2], [0.35, 0.3]], roughHz: 38, sub: [[0, 0.5], [0.2, 0.1]], jitter: 0.5, drive: 1.6,
  },
  // Two deep chesty grunts.
  boar: {
    emoji: '🐗', semi: -19, dur: 0.42,
    pitch: [[0, 1], [0.05, 0], [0.18, -4]],
    amp: [[0, 0], [0.012, 1], [0.1, 0.8], [0.19, 0]],
    breath: [[0, 0.8], [0.12, 0.6], [0.2, 0]],
    mouth: [[[[0, 380], [0.06, 560], [0.18, 360]], 180, 1], [[[0, 900], [0.18, 1000]], 260, 0.9], [2100, 500, 0.4]],
    tilt: 0.55, rough: 0.9, roughHz: 33, sub: 0.6, body: 0.35, jitter: 0.6, drive: 2.2,
    calls: [[0, 1, {}], [0.21, 0.8, {}]],
  },
  // "Rib-bit": a creak of fast pulses, the second half higher.
  ribbit: {
    emoji: '🐸', semi: 0, dur: 0.4,
    pitch: [[0, -5], [0.13, -4], [0.17, -2], [0.2, -0.3], [0.36, 0.5]],
    amp: [[0, 0], [0.015, 0.8], [0.12, 1], [0.15, 0.08], [0.18, 0.1], [0.2, 1], [0.32, 0.9], [0.39, 0]],
    breath: 0.04,
    mouth: [[[[0, 620], [0.14, 850], [0.2, 900], [0.36, 1250]], 180, 1], [[[0, 1500], [0.2, 2100], [0.36, 2600]], 260, 0.7], [3300, 500, 0.2]],
    tilt: 0.6, rough: 1, roughHz: [[0, 42], [0.16, 50], [0.36, 62]], jitter: 0.2, drive: 1.4,
  },
  // "B'gawk!"
  chicken: {
    emoji: '🐔', semi: 0, dur: 0.42,
    pitch: [[0, -2], [0.035, -1], [0.07, -5], [0.1, -2], [0.16, 1], [0.26, 0], [0.4, -6]],
    amp: [[0, 0], [0.008, 0.9], [0.035, 0.6], [0.062, 0.05], [0.085, 0.3], [0.12, 1], [0.27, 0.85], [0.41, 0]],
    breath: [[0, 0.15], [0.1, 0.2], [0.3, 0.2], [0.41, 0]],
    mouth: [[[[0, 650], [0.08, 750], [0.18, 1350], [0.4, 850]], 260, 1], [[[0, 1600], [0.18, 2500], [0.4, 1900]], 380, 0.8], [3700, 700, 0.4]],
    tilt: 0.6, rough: 0.35, roughHz: 70, sub: [[0, 0.1], [0.14, 0.45], [0.4, 0.3]], jitter: 0.4, drive: 1.5,
  },
  // Flat, nasal and rude.
  quack: {
    emoji: '🦆', semi: -12, dur: 0.27,
    pitch: [[0, 0], [0.03, 2], [0.12, 0], [0.26, -4]],
    amp: [[0, 0], [0.01, 1], [0.14, 0.9], [0.26, 0]],
    breath: [[0, 0.2], [0.26, 0.12]],
    mouth: [[[[0, 900], [0.05, 1250], [0.25, 1000]], 190, 1], [[[0, 2100], [0.05, 2500], [0.25, 2200]], 260, 1], [3500, 450, 0.5], [450, 200, 0.2]],
    tilt: 0.3, rough: 0.25, roughHz: 55, sub: 0.4, jitter: 0.3, drive: 1.6,
  },
  // A colony bray: one breath chopped into honks.
  penguin: {
    emoji: '🐧', semi: -7, dur: 0.62,
    pitch: [[0, -1], [0.1, 1], [0.4, 0], [0.6, -3]],
    amp: [[0, 0], [0.02, 1], [0.45, 0.9], [0.61, 0]],
    breath: 0.18,
    mouth: [[[[0, 600], [0.3, 800], [0.6, 600]], 200, 1], [[[0, 1500], [0.3, 1750], [0.6, 1400]], 280, 0.9], [2900, 600, 0.35]],
    tilt: 0.5, rough: 0.85, roughHz: 13, sub: 0.35, jitter: 0.3, drive: 1.5,
  },
  // A roar that opens up and falls away.
  roar: {
    emoji: '🦁', semi: -12, dur: 1.05,
    pitch: [[0, -4], [0.14, 1], [0.4, 0], [1.0, -7]],
    amp: [[0, 0], [0.05, 0.8], [0.2, 1], [0.5, 0.8], [1.04, 0]],
    breath: [[0, 0.5], [0.2, 0.95], [0.6, 0.8], [1.04, 0]],
    mouth: [[[[0, 320], [0.2, 720], [0.5, 620], [1, 330]], 260, 1], [[[0, 800], [0.2, 1250], [1, 750]], 380, 0.8], [2400, 800, 0.35]],
    tilt: 0.8, rough: 0.7, roughHz: [[0, 34], [0.3, 28], [1, 19]], sub: 0.8, body: 0.35, jitter: 1, drive: 2.6,
  },
  // Higher, shorter and spat out: a snarl.
  tiger: {
    emoji: '🐯', semi: -9, dur: 0.66,
    pitch: [[0, 3], [0.1, 1], [0.3, 0], [0.65, -6]],
    amp: [[0, 0], [0.02, 1], [0.25, 0.9], [0.65, 0]],
    breath: [[0, 1.1], [0.2, 0.9], [0.65, 0]],
    mouth: [[[[0, 750], [0.12, 950], [0.6, 450]], 320, 1], [[[0, 1800], [0.15, 1650], [0.6, 1100]], 450, 0.8], [3400, 1100, 0.4]],
    tilt: 0.65, rough: 0.8, roughHz: [[0, 46], [0.6, 26]], sub: 0.7, body: 0.35, jitter: 0.9, drive: 2.6,
  },
  // A long low grumble in the chest.
  bear: {
    emoji: '🐻', semi: -17, dur: 0.95,
    pitch: [[0, -2], [0.2, 0], [0.5, -0.5], [0.94, -4]],
    amp: [[0, 0], [0.04, 0.9], [0.5, 1], [0.94, 0]],
    breath: [[0, 0.4], [0.4, 0.6], [0.94, 0]],
    mouth: [[[[0, 300], [0.35, 520], [0.94, 300]], 180, 1], [[[0, 750], [0.35, 950], [0.94, 700]], 260, 0.7], [1900, 600, 0.22]],
    tilt: 0.75, rough: 0.92, roughHz: [[0, 18], [0.4, 24], [0.94, 14]], sub: 0.9, body: 0.35, jitter: 0.8, drive: 2.4,
  },
  // "Mmm-ooo".
  moo: {
    emoji: '🐮', semi: -12, dur: 1.25,
    pitch: [[0, -4], [0.2, -0.5], [0.45, 0], [0.9, 0], [1.23, -4]],
    amp: [[0, 0], [0.05, 0.6], [0.25, 0.75], [0.45, 1], [0.95, 0.85], [1.24, 0]],
    breath: 0.04,
    mouth: [
      [[[0, 240], [0.22, 270], [0.45, 560], [0.9, 480], [1.23, 300]], 130, 1],
      [[[0, 1000], [0.22, 950], [0.45, 1000], [1.23, 700]], 200, [[0, 0.12], [0.22, 0.2], [0.42, 0.75], [1.2, 0.4]]],
      [2300, 450, [[0, 0.03], [0.25, 0.05], [0.45, 0.2], [1.2, 0.08]]],
    ],
    tilt: 0.6, rough: [[0, 0.1], [0.45, 0.22], [1.2, 0.35]], roughHz: 24, sub: 0.18, jitter: 0.3, drive: 1.3,
  },
  // Koalas bellow like a snoring pig: in, then out.
  koala: {
    emoji: '🐨', semi: -17, dur: 0.82,
    pitch: [[0, 4], [0.22, 5], [0.3, 1], [0.4, 0], [0.8, -3]],
    amp: [[0, 0], [0.03, 0.35], [0.22, 0.45], [0.29, 0.05], [0.35, 1], [0.6, 0.8], [0.81, 0]],
    breath: [[0, 0.3], [0.05, 0.9], [0.23, 0.9], [0.29, 0.1], [0.36, 0.5], [0.81, 0]],
    mouth: [[[[0, 600], [0.25, 700], [0.34, 420], [0.8, 330]], 180, 1], [[[0, 1500], [0.25, 1700], [0.34, 950], [0.8, 800]], 320, 0.8], [2600, 700, 0.3]],
    tilt: 0.6, rough: 0.92, roughHz: [[0, 36], [0.25, 40], [0.35, 25], [0.8, 19]], sub: 0.6, body: 0.35, jitter: 0.5, drive: 2,
  },
  // A whinny: high, shaking hard, tumbling down.
  horse: {
    emoji: '🐴', semi: 5, dur: 1.0,
    pitch: [[0, -4], [0.06, 1], [0.3, 1], [0.6, -2], [0.98, -11]],
    amp: [[0, 0], [0.03, 0.9], [0.3, 1], [0.7, 0.7], [0.99, 0]],
    breath: [[0, 0.25], [0.5, 0.25], [0.8, 0.4], [0.99, 0]],
    mouth: [[[[0, 900], [0.3, 1150], [0.98, 600]], 380, 1], [[[0, 2100], [0.3, 2400], [0.98, 1500]], 500, 0.8], [3700, 800, 0.35]],
    tilt: 0.75, vib: [[0, 0.3], [0.12, 1.5], [0.6, 2], [0.98, 1.2]], vibHz: [[0, 13], [0.98, 9]], rough: [[0, 0.3], [0.98, 0.75]], roughHz: [[0, 13], [0.98, 9]], sub: 0.25, jitter: 0.4, drive: 1.4,
  },
  // "Tweet-tweet": a pure whistle flicking up, then down.
  chirp: {
    emoji: '🐦', semi: 24, dur: 0.3, level: 0.55,
    pitch: [[0, -5], [0.035, 1], [0.07, 0], [0.1, -2]],
    amp: [[0, 0], [0.012, 1], [0.07, 0.9], [0.105, 0]],
    breath: 0, mouth: [], body: 1, tilt: 1.8,
    calls: [[0, 1, { dur: 0.12 }], [0.14, 0.9, { dur: 0.15, pitch: [[0, 5], [0.05, 1], [0.1, 0], [0.14, -3]], amp: [[0, 0], [0.012, 1], [0.09, 0.9], [0.14, 0]] }]],
  },
  // "Keeee-arr": a long rasping scream, sliding down.
  eagle: {
    emoji: '🦅', semi: 17, dur: 0.85, level: 0.65,
    pitch: [[0, -3], [0.05, 3], [0.25, 1], [0.5, 0], [0.83, -5]],
    amp: [[0, 0], [0.025, 1], [0.4, 0.9], [0.84, 0]],
    breath: [[0, 0.15], [0.3, 0.35], [0.84, 0.1]],
    mouth: [[[[0, 2600], [0.3, 2900], [0.84, 2100]], 900, 1], [4800, 1400, 0.5]],
    body: 0.5, tilt: 0.9, rough: 0.45, roughHz: 85, sub: 0.18, jitter: 0.25, drive: 1.4,
  },
  // "Hoo, hoooo": hollow, nearly a pure tone, with air in it.
  owl: {
    emoji: '🦉', semi: -5, dur: 0.85,
    pitch: [[0, -1], [0.05, 0], [0.14, -1], [0.22, -1], [0.3, 0.3], [0.5, 0], [0.84, -2]],
    amp: [[0, 0], [0.03, 0.8], [0.1, 0.7], [0.16, 0.02], [0.22, 0.05], [0.3, 1], [0.55, 0.85], [0.84, 0]],
    breath: [[0, 0.1], [0.16, 0.03], [0.3, 0.14], [0.84, 0.02]],
    mouth: [[430, 260, 0.6], [900, 260, 0.1]],
    body: 1, tilt: 1.7, vib: 0.15, vibHz: 5,
  },
  // Slides up, holds, and sinks.
  howl: {
    emoji: '🐺', semi: 0, dur: 1.9,
    pitch: [[0, -8], [0.12, -5], [0.32, 0.4], [0.5, 0], [1.2, 0], [1.55, -1.5], [1.88, -7]],
    amp: [[0, 0], [0.05, 0.5], [0.3, 0.95], [0.8, 1], [1.4, 0.75], [1.89, 0]],
    breath: [[0, 0.08], [0.5, 0.05], [1.88, 0.03]],
    mouth: [[[[0, 380], [0.35, 620], [1.2, 560], [1.88, 380]], 240, 1], [[[0, 800], [0.35, 1150], [1.88, 800]], 260, 0.4], [2600, 600, 0.07]],
    body: 0.5, tilt: 1.15, vib: [[0, 0], [0.5, 0.1], [1.2, 0.3], [1.8, 0.2]], vibHz: 5, jitter: 0.12,
  },
  // Long glides with the sea around them.
  whale: {
    emoji: '🐳', semi: -7, dur: 2.0,
    pitch: [[0, -7], [0.35, 0], [0.8, 0], [1.1, 3], [1.35, -1], [1.75, -8]],
    amp: [[0, 0], [0.12, 0.8], [0.6, 1], [1.1, 0.8], [1.4, 0.6], [1.75, 0]],
    breath: 0.03,
    mouth: [[[[0, 350], [0.5, 650], [1.1, 1100], [1.7, 400]], 260, 1], [[[0, 1100], [1.1, 1900], [1.7, 1000]], 350, 0.3]],
    body: 0.5, tilt: 1.1, vib: [[0, 0], [0.8, 0.25], [1.7, 0.4]], vibHz: 6.5, sub: 0.1, jitter: 0.2,
    calls: [[0, 1, {}], [0.21, 0.28, {}], [0.39, 0.14, {}]],
  },
  // A swooping whistle over a rattle of clicks.
  dolphin: {
    emoji: '🐬', semi: 24, dur: 0.5, level: 0.5,
    pitch: [[0, -7], [0.14, 2], [0.22, 0], [0.32, 4], [0.48, -4]],
    amp: [[0, 0], [0.02, 0.7], [0.15, 1], [0.35, 0.9], [0.49, 0]],
    breath: 0, mouth: [], body: 1, tilt: 1.6,
    vib: 0.5, vibHz: 24,
    calls: [[0, 1, {}], [0, 0.5, { amp: 0, breath: [[0, 1], [0.3, 0.8], [0.46, 0]], mouth: [[5200, 2200, 1]], body: 0, rough: 1, roughHz: [[0, 34], [0.46, 85]] }]],
  },
  // Two tiny squeaks.
  mouse: {
    emoji: '🐭', semi: 24, dur: 0.2, level: 0.55,
    pitch: [[0, -3], [0.03, 2], [0.06, 0], [0.085, -2]],
    amp: [[0, 0], [0.008, 1], [0.05, 0.9], [0.088, 0]],
    breath: 0.04, mouth: [[4200, 1500, 0.5]], body: 0.9, tilt: 1.1, jitter: 0.5,
    calls: [[0, 1, { dur: 0.095 }], [0.1, 0.8, { dur: 0.095 }]],
  },
  // "Oo-oo-ah-ah!"
  monkey: {
    emoji: '🐵', semi: -2, dur: 0.56,
    pitch: [[0, -3], [0.04, 0], [0.1, -2]],
    amp: [[0, 0], [0.015, 1], [0.07, 0.8], [0.115, 0]],
    breath: [[0, 0.1], [0.1, 0.15], [0.12, 0]],
    mouth: [[420, 170, 1], [850, 200, 0.5], [2700, 500, 0.08]],
    tilt: 0.9, jitter: 0.3, drive: 1.3,
    calls: [
      [0, 0.8, { dur: 0.125 }], [0.13, 0.85, { dur: 0.125 }],
      ...[[0.265, 1], [0.41, 0.9]].map(([t, g]) => [t, g, {
        dur: 0.14, pitch: [[0, 0], [0.04, 5], [0.13, 0]], breath: [[0, 0.3], [0.13, 0]],
        amp: [[0, 0], [0.012, 1], [0.08, 0.8], [0.135, 0]],
        mouth: [[[[0, 700], [0.05, 1050], [0.13, 750]], 260, 1], [1650, 350, 0.8], [3000, 600, 0.35]], sub: 0.3, rough: 0.3, roughHz: 70,
      }]),
    ],
  },
  // Air through a narrow gap; the note is only a tint in it.
  hiss: {
    emoji: '🐍', semi: 0, dur: 0.7, level: 0.5,
    pitch: 0, amp: 0, body: 0, mouth: [],
    hiss: [
      [[[0, 5200], [0.15, 6800], [0.68, 5600]], 3000, [[0, 0], [0.03, 1], [0.35, 0.85], [0.68, 0]]],
      [[[0, 8500], [0.68, 9500]], 4000, [[0, 0], [0.05, 0.7], [0.4, 0.5], [0.68, 0]]],
      [3136, 260, [[0, 0], [0.05, 0.5], [0.4, 0.35], [0.68, 0]]],
    ],
  },
  // Wingbeats: a buzzy drone that swerves as it goes by.
  buzz: {
    emoji: '🐝', semi: -12, dur: 0.75, level: 0.8,
    pitch: [[0, 0.6], [0.2, 0], [0.45, 0.3], [0.73, -1.2]],
    amp: [[0, 0], [0.05, 0.8], [0.3, 1], [0.5, 0.8], [0.74, 0]],
    breath: 0.05,
    mouth: [[[[0, 900], [0.35, 1300], [0.73, 800]], 900, 0.8], [3100, 1500, 0.5], [350, 250, 0.4]],
    tilt: 0.45, rough: 0.22, roughHz: 21, vib: 0.22, vibHz: 11, jitter: 0.45, sub: 0.12,
  },
  // A brassy blast through the trunk.
  elephant: {
    emoji: '🐘', semi: 0, dur: 0.98,
    pitch: [[0, -9], [0.07, -1], [0.18, 1.5], [0.45, 0], [0.7, 1], [0.96, -6]],
    amp: [[0, 0], [0.03, 0.8], [0.18, 1], [0.65, 0.9], [0.97, 0]],
    breath: [[0, 0.3], [0.2, 0.2], [0.7, 0.35], [0.97, 0]],
    mouth: [[[[0, 600], [0.18, 1100], [0.96, 700]], 500, 1], [[[0, 1600], [0.18, 2300], [0.96, 1500]], 700, 0.9], [3800, 1200, 0.5]],
    tilt: 0.4, rough: [[0, 0.2], [0.4, 0.35], [0.96, 0.7]], roughHz: [[0, 48], [0.96, 30]], sub: [[0, 0.15], [0.5, 0.5], [0.96, 0.6]], vib: 0.4, vibHz: 8, jitter: 0.6, drive: 2,
  },
  // Bubbles: each one a blip that rises as it shrinks.
  bubbles: {
    emoji: '🐠', semi: 7, dur: 0.5, level: 0.7,
    pitch: [[0, -2], [0.03, 0], [0.1, 7]],
    amp: [[0, 0], [0.006, 1], [0.04, 0.6], [0.11, 0]],
    breath: 0, mouth: [], body: 1, tilt: 2,
    calls: [[0, 1, { dur: 0.12 }], [0.13, 0.6, { dur: 0.1, pitch: [[0, 5], [0.08, 12]] }], [0.21, 0.75, { dur: 0.12, pitch: [[0, 2], [0.1, 10]] }], [0.35, 0.45, { dur: 0.1, pitch: [[0, 9], [0.08, 16]] }]],
  },
};

// ----------------------------------------------------------------- writing them

function wav(x) {
  const b = Buffer.alloc(44 + x.length * 2);
  b.write('RIFF', 0); b.writeUInt32LE(36 + x.length * 2, 4); b.write('WAVEfmt ', 8);
  b.writeUInt32LE(16, 16); b.writeUInt16LE(1, 20); b.writeUInt16LE(1, 22);
  b.writeUInt32LE(SR, 24); b.writeUInt32LE(SR * 2, 28); b.writeUInt16LE(2, 32); b.writeUInt16LE(16, 34);
  b.write('data', 36); b.writeUInt32LE(x.length * 2, 40);
  x.forEach((s, i) => b.writeInt16LE(Math.round(Math.max(-1, Math.min(1, s)) * 32767), 44 + i * 2));
  return b;
}

function main() {
  const args = process.argv.slice(2);
  const w = args.indexOf('--wav');
  const wavDir = w >= 0 ? args.splice(w, 2)[1] : null;
  const names = args.length ? args : Object.keys(ANIMALS);
  const unknown = names.filter((n) => !ANIMALS[n]);
  if (unknown.length) throw new Error(`no such animal: ${unknown.join(', ')}`);
  const dir = wavDir || fs.mkdtempSync(path.join(os.tmpdir(), 'emojio-animals-'));
  fs.mkdirSync(dir, { recursive: true });
  const manifest = JSON.parse(fs.readFileSync(MANIFEST, 'utf8'));

  for (const name of names) {
    const v = ANIMALS[name];
    const zones = ZONES.map((z) => {
      const midi = STAFF_MID + v.semi + z;
      const file = `${name}_${String(midi).padStart(3, '0')}`;
      fs.writeFileSync(path.join(dir, `${file}.wav`), wav(render(name, midi)));
      return { midi, note: noteName(midi), file: `${file}.ogg`, durSec: v.dur };
    });
    if (wavDir) continue;
    for (const z of manifest.voices[name]?.zones || []) fs.rmSync(path.join(VOICES_DIR, z.file), { force: true });
    for (const z of zones) {
      execFileSync('oggenc', ['-Q', '-q', '6', '-o', path.join(VOICES_DIR, z.file), path.join(dir, z.file.replace('.ogg', '.wav'))]);
    }
    manifest.voices[name] = { type: 'oneshot', volumeDb: 0, zones };
    manifest.emojiVoices[v.emoji] = { ...manifest.emojiVoices[v.emoji], synth: name, semi: v.semi };
  }
  if (!wavDir) {
    fs.writeFileSync(MANIFEST, JSON.stringify(manifest, null, 2) + '\n');
    fs.rmSync(dir, { recursive: true, force: true });
  }
  console.log(`${names.length} animals, ${ZONES.length} pitches each -> ${wavDir || VOICES_DIR}`);
}

main();
