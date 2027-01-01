// Skelf's empty screens as moving isometric drawings of its own things, built from solid parts and painted from the back to the front.
const { cos, sin, PI, min, max, hypot, floor, exp, abs } = Math;
const WIDE = 320, HIGH = 250, TAU = 2 * PI;
const CX = cos(PI / 6), flat = (p) => [(p[0] - p[1]) * CX, (p[0] + p[1]) * 0.5 - p[2]], see = (n) => n[0] + n[1] + n[2] > 1e-4;
const cl = (x, a = 0, b = 1) => min(b, max(a, x)), seg = (t, a, b) => cl((t - a) / (b - a)), mix = (a, b, t) => a + (b - a) * t;
const ease = (x) => (x < 0.5 ? 4 * x ** 3 : 1 - (-2 * x + 2) ** 3 / 2), back = (x) => 1 - cos(x * 9) * exp(-5.5 * x), go = (t, a, b) => ease(seg(t, a, b));
/** There and back again: 0 until a, 1 from b to c, 0 after d. */
const trip = (t, a, b, c, d) => go(t, a, b) - go(t, c, d), wave = (t, every, late = 0) => sin(((t - late) / every) * TAU);

// Turning
const ONE = [[1, 0, 0], [0, 1, 0], [0, 0, 1]];
const mul = (a, b) => a.map((r) => [0, 1, 2].map((j) => r[0] * b[0][j] + r[1] * b[1][j] + r[2] * b[2][j]));
const on = (m, q) => m.map((r) => r[0] * q[0] + r[1] * q[1] + r[2] * q[2]);
/** About the upright axis, then the one to the left, then the one to the right. */
const rot = (z = 0, y = 0, x = 0) => mul(mul([[cos(z), -sin(z), 0], [sin(z), cos(z), 0], [0, 0, 1]], [[cos(y), 0, sin(y)], [0, 1, 0], [-sin(y), 0, cos(y)]]), [[1, 0, 0], [0, cos(x), -sin(x)], [0, sin(x), cos(x)]]);

// Outlines
const rr = (w, h, r, n = 7) => { const o = []; [[w - r, h - r, 0], [r, h - r, 1], [r, r, 2], [w - r, r, 3]].forEach(([x, y, q]) => { for (let i = 0; i <= n; i++) { const a = ((q + i / n) * PI) / 2; o.push([x + r * cos(a), y + r * sin(a)]); } }); return o; };
const el = (r, n = 26) => Array.from({ length: n }, (_, i) => [r * cos((i / n) * TAU), r * sin((i / n) * TAU)]);
const shift = (o, x, y) => o.map((p) => [p[0] + x, p[1] + y]);
const starry = (r, k = 0.46, turn = PI / 2) => Array.from({ length: 10 }, (_, i) => { const d = i % 2 ? r * k : r, a = (i / 10) * TAU + turn; return [d * cos(a), d * sin(a)]; });

// Parts. `role` says what a part is made of, `tone` (0 to 1) takes it from light to ink.
/** An outline drawn out along one axis. */
function sol(role, o, h, ax, at, { R = ONE, off = [0, 0, 0], a = 1, tone = 0 } = {}) {
  const ways = (u, v, w) => (ax === 'z' ? [u, v, w] : ax === 'x' ? [w, u, v] : [u, w, v]), dir = (u, v, w) => on(R, ways(u, v, w)), M = (u, v, w) => on(R, ways(u, v, w).map((x, i) => x + off[i])).map((x, i) => x + at[i]);
  const n = o.length, F = [], L = [], N = []; let area = 0; for (let i = 0; i < n; i++) { const p = o[i], q = o[(i + 1) % n]; area += p[0] * q[1] - q[0] * p[1]; } const sg = area > 0 ? 1 : -1;
  for (let i = 0; i < n; i++) { const p = o[i], q = o[(i + 1) % n], dx = q[0] - p[0], dy = q[1] - p[1], l = hypot(dx, dy) || 1; N.push(dir((sg * dy) / l, (-sg * dx) / l, 0)); }
  const lo = o.map((p) => M(p[0], p[1], 0)), hi = o.map((p) => M(p[0], p[1], h)), vis = N.map(see), up = dir(0, 0, 1), ring = see(up) ? hi : see(up.map((x) => -x)) ? lo : null, far = ring === hi ? lo : hi;
  for (let i = 0; i < n; i++) { const j = (i + 1) % n, k = (i + n - 1) % n; if (vis[i]) { F.push({ p: [lo[i], lo[j], hi[j], hi[i]], n: N[i] }); L.push([far[i], far[j]]); if (!ring) L.push([ring === hi ? hi[i] : lo[i], ring === hi ? hi[j] : lo[j]]); } if (vis[i] !== vis[k] || (vis[i] && N[i][0] * N[k][0] + N[i][1] * N[k][1] + N[i][2] * N[k][2] < 0.75)) L.push([lo[i], hi[i]]); }
  if (ring) { F.push({ p: ring, n: ring === hi ? up : up.map((x) => -x) }); ring.forEach((p, i) => L.push([p, ring[(i + 1) % n]])); }
  return { role, F, L, a, tone };
}
/** The same, its side faces sorted: for an outline that goes in and out. */
const apart = (p) => [...p.F.slice(0, -1).sort((a, b) => a.p.reduce((s, q) => s + q[0] + q[1] + q[2], 0) - b.p.reduce((s, q) => s + q[0] + q[1] + q[2], 0)), p.F.at(-1)].map((f) => ({ ...p, F: [f], L: f.p.map((q, i) => [q, f.p[(i + 1) % f.p.length]]) }));
/** A flat piece, seen from either side. */
function pla(role, pts, { at = [0, 0, 0], R = ONE, a = 1, tone = 0 } = {}) { const p = pts.map(([x, y, z = 0]) => on(R, [x, y, z]).map((q, i) => q + at[i])), u = p[1].map((v, i) => v - p[0][i]), w = p[2].map((v, i) => v - p[0][i]); let n = [u[1] * w[2] - u[2] * w[1], u[2] * w[0] - u[0] * w[2], u[0] * w[1] - u[1] * w[0]]; const l = hypot(...n) || 1; n = n.map((v) => v / l); if (!see(n)) n = n.map((v) => -v); return { role, F: [{ p, n }], L: p.map((q, i) => [q, p[(i + 1) % p.length]]), a, tone }; }
const lin = (role, pts, w, { at = [0, 0, 0], R = ONE, a = 1, tone = 0, shut = false } = {}) => ({ role, pts: pts.map((q) => on(R, q).map((x, i) => x + at[i])), w, a, tone, shut });
/** An outline lying flat at a height, as a dashed line: a place with nothing in it. */
const slot = (o, x, y, z = 0, a = 1, w = 1.5) => lin('dash', o.map((p) => [p[0], p[1], 0]), w, { at: [x, y, z], a, shut: true });

// Skelf's own things
/** The pictures `pic` can show, in this order: six cards, and the logo in white and in black. */
const PICS = ['write', 'design', 'plan', 'review', 'ship', 'debug', 'mark-white', 'mark-black'], MARK = 6;
const CW = 30, CH = 40;
/** A picture on a flat piece: `c` is where its top left, top right and bottom left corners are, `p` what of it shows. */
const pic = (i, c, p, a = 1) => ({ role: 'pic', i, c, F: [{ p, n: [0, 0, 1] }], L: [], a, tone: 0 });
/** One of Skelf's cards, lying around its middle. */
function skill(i, at, { s = 1, a = 1, T = 2.6 } = {}) {
  const w = CW * s, h = CH * s, o = shift(rr(w, h, 3.4 * s, 5), -w / 2, -h / 2), P = (u, v) => [at[0] + u, at[1] + v, at[2] + T / 2 + 0.05];
  return [sol('body', o, T, 'z', [at[0], at[1], at[2] - T / 2], { a }), pic(i, [P(-w / 2, -h / 2), P(w / 2, -h / 2), P(-w / 2, h / 2)], o.map((q) => P(q[0], q[1])), a)];
}
const shadow = (x, y, z, w, h, a) => pla('shade', shift(rr(w, h, 4, 4), -w / 2, -h / 2), { at: [x, y, z], a });
const gap = (x, y, z, s = 1, a = 1, w = 1.2) => slot(shift(rr(CW * s, CH * s, 3.4 * s, 5), (-CW * s) / 2, (-CH * s) / 2), x, y, z, a, w);
const star = (x, y, z, r, turn, a = 1) => apart(sol('ink', starry(r, 0.5), r * 0.34, 'x', [x, y, z], { R: rot(turn), off: [-r * 0.17, 0, 0], a }));
/** What floats is painted after what lies deeper: every `[depth, ...parts]` in its turn. */
const deep = (list) => list.sort((a, b) => a[0] - b[0]).flatMap((l) => l.slice(1).flat());
/** Skelf's search, as a bar of glass. `said` is how much is typed. */
function search(x, y, z, { l = 92, said = 1, a = 1 } = {}) {
  const h = 24, m = { at: [x - l / 2, y - h / 2, z], a }, T = 5.1, o = rr(l, h, 11.9, 9);
  const I = [sol('glass', o, 5, 'z', m.at, { a }), lin('word', el(4.1, 16).map(([u, v]) => [13 + u, 11.4 + v, T]), 1.8, { ...m, shut: true }), lin('word', [[16, 14.4, T], [19.4, 17.8, T]], 1.8, m)];
  if (said > 0.02) I.push(lin('word', [[28, h / 2, T], [28 + (l - 44) * said, h / 2, T]], 3, m));
  return I;
}
/** A folder is a card, too: four of its skills and its name. `s` 1 is as wide as two cards and a gap. */
const FW = 65, FH = 85;
const quarter = (k, x, y, s) => [x + (k % 2 ? 1 : -1) * 15.2 * s, y + (k < 2 ? -25.5 : 4.5) * s];
function folder(x, y, z, s = 1) {
  const I = [sol('body', shift(rr(FW * s, FH * s, 6 * s, 6), (-FW * s) / 2, (-FH * s) / 2), 5, 'z', [x, y, z - 5])];
  for (let k = 0; k < 4; k++) { const [u, v] = quarter(k, x, y, s); I.push(slot(shift(rr(26 * s, 26 * s, 3 * s, 4), -13 * s, -13 * s), u, v, z + 0.1, 1, 1.1)); }
  const v = y + 31 * s; I.push(lin('word', [[x - 25 * s, v, z + 0.1], [x - 2 * s, v, z + 0.1]], 3.4 * s), lin('word', [[x + 24 * s, v, z + 0.1], [x + 24.6 * s, v, z + 0.1]], 3.4 * s, { a: 0.5 }));
  return I;
}

// A Skelf window with room for eight cards.
const WW = 156, WD = 113, ROWS = [0, 1, 2, 3, 4, 5, 6, 7], FACE = [0, 5, 2, 3, 2, 3, 1, 4];
const place = (k) => [-52.5 + (k % 4) * 35, -18 + floor(k / 4) * 45];
function window_() {
  const X = -WW / 2, Y = -WD / 2, I = [sol('body', shift(rr(WW, WD, 9, 7), X, Y), 6, 'z', [0, 0, -6])];
  for (let k = 0; k < 3; k++) I.push(pla('spot', shift(el(2, 14), X + 9 + k * 6.4, Y + 8.5), { at: [0, 0, 0.1] }));
  I.push(pic(MARK, [[-16, Y - 0.2, 0.1], [-3, Y - 0.2, 0.1], [-16, Y + 17.2, 0.1]], [[-16, Y + 1, 0.1], [-3, Y + 1, 0.1], [-3, Y + 16, 0.1], [-16, Y + 16, 0.1]]));
  I.push(lin('word', [[2, Y + 8.5, 0.1], [16, Y + 8.5, 0.1]], 3.2), pla('spot', shift(el(4.4, 20), -X - 10, Y + 8.5), { at: [0, 0, 0.1] }));
  return I;
}

/** `at`: how large, and how far to the right and down. `rest`: the moment for whoever wants no motion. */
const SCENES = {
  none: { at: [1.26, 0, 22], rest: 1.13, loop: 8, of(t) {
  const list = [0, 1, 2, 3, 4].map((k) => {
    const [x, y] = place(k), b = 0.3 + k * 0.62, d = back(seg(t, b, b + 1)), up = go(t, 6 + k * 0.12, 6.9 + k * 0.12), z = 1.4 + 74 * (1 - d) + 60 * up, a = min(seg(t, b, b + 0.25), 1 - up);
    return [x + y + z * 2, shadow(x, y, 0.3, CW, CH, a * 0.16 * (1 - min(1, z / 90))), skill(FACE[k], [x, y, z], { a })];
  });
  return [...window_(), ...ROWS.map((k) => gap(...place(k), 0.2)), ...deep(list)];
  } },
  folder: { at: [1.26, 0, 22], rest: 0.98, loop: 8.4, of(t) {
  const fx = -35, fy = 4.5, from = [2, 3, 6, 7], list = from.map((p, k) => {
    const b = 0.4 + k * 0.75, m = go(t, b, b + 1.1) - go(t, 6 + k * 0.15, 7.1 + k * 0.15), [x0, y0] = place(p), [x1, y1] = quarter(k, fx, fy, 1), x = mix(x0, x1, m), y = mix(y0, y1, m), z = 1.5 + 46 * sin(m * PI);
    return [x + y + z * 2, skill(FACE[p], [x, y, z], { s: mix(1, 0.6, m) })];
  });
  return [...window_(), ...from.map((p) => gap(...place(p), 0.2)), ...folder(fx, fy, 1), ...deep(list)];
  } },
  star: { at: [1.26, 0, 30], rest: 1.5, loop: 7.8, of(t) {
  const who = [6, 1, 3], list = ROWS.map((k) => {
    const [x, y] = place(k), n = who.indexOf(k), b = n * 2.6, h = n < 0 ? 0 : back(seg(t, b + 0.2, b + 1.2)) * (1 - go(t, b + 2, b + 2.6)), z = 1.4 + 26 * h, r = 15 * h;
    return [x + y + z * 2, skill(FACE[k], [x, y, z]), r > 1 ? star(x, y, z + 6 + r, r, PI / 4 + (1 - seg(t, b + 0.2, b + 1.6)) ** 2 * 4) : []];
  });
  return [...window_(), ...deep(list)];
  } },
  lost: { at: [1.26, 0, 22], rest: 3.6, loop: 8.4, of(t) {
  const x = -58 + 116 * go(t, 0.3, 2.5) - 58 * go(t, 2.6, 3.3) + 11 * sin((t - 3.5) * 11) * seg(t, 3.5, 3.7) * (1 - seg(t, 4.1, 4.9)) - 58 * go(t, 7.3, 8.2);
  const list = ROWS.map((k) => { const [u, v] = place(k), b = 0.5 + ((u + 52) / 105) * 1.5, a = 1 - go(t, b, b + 0.4) + go(t, 5.9 + k * 0.07, 6.6 + k * 0.07); return [u + v, skill(FACE[k], [u, v, 1.4 - 1.3 * (1 - a)], { a })]; });
  return [...window_(), ...ROWS.map((k) => gap(...place(k), 0.2)), ...deep(list), shadow(x, 6, 2.9, 92, 24, 0.14), ...search(x, 6, 40 + 2 * wave(t, 4.2))];
  } },
  wait: { at: [1.26, 0, 22], rest: 0.7, loop: 6, of(t) {
  const g = (t / 6) * TAU, x = 36 * sin(g), y = 5 + 24 * cos(g);
  const list = ROWS.map((k) => { const [u, v] = place(k), z = 1.4 + 20 * exp(-(((u - x) / 30) ** 2 + ((v - y) / 30) ** 2)); return [u + v, shadow(u, v, 0.3, CW, CH, 0.12), skill(FACE[k], [u, v, z])]; });
  return [...window_(), ...deep(list), ...search(x, y, 46, { said: 0.35 + 0.65 * trip(t, 0.2, 1.8, 4.4, 5.4) })];
  } },
};

// What the parts are made of, in light and in dark. A shade is one grey, a pair is a shade and how much of it shows.
const L0 = [0.36, 0.56, 0.74], lit = (n) => cl((n[0] * L0[0] + n[1] * L0[1] + n[2] * L0[2]) / 0.99);
const INKS = {
  light: { body: [132, 152], ink: [-26, 104], grey: [52, 132], edge: [255, 0.9], inkEdge: [255, 0.2], line: 23, dash: 150, spot: 206, glass: [255, 0.78], glassEdge: [150, 1] },
  dark: { body: [30, 42], ink: [112, 196], grey: [-4, 74], edge: [255, 0.16], inkEdge: [0, 0.14], line: 250, dash: 120, spot: 110, glass: [38, 0.8], glassEdge: [255, 0.45] },
};
const PLAIN = new Set(['shade', 'spot', 'pic']);
/**
 * One moment of a picture, from the back to the front, as one row of whole numbers. Places and widths are in tenths of a point within WIDE by HIGH, `a` is out of 100 and a shade is one grey from 0 to 255.
 *   1, a, shade, seam, n, n places           a filled shape; `seam` 1 draws its own edge too, or a gap shows beside the next one
 *   2, a, shade, width, n, n × 2 places      loose lines
 *   3, a, shade, width, dash, shut, n, places one line through all of them
 *   4, a, which, six of a matrix, n, places  one of PICS, 1 by 1 before the matrix, seen only within the places
 * `time` below 0 is the moment that stands still.
 */
function shapes(screen, time, dark) {
  const it = SCENES[screen], C = INKS[dark ? 'dark' : 'light'], [s, dx, dy] = it.at, ox = WIDE / 2 + dx, oy = HIGH * 0.6 + dy, out = [];
  const shade = (v) => Math.round(cl(v, 0, 255)), W = (w) => Math.round(w * 10), spot = (p) => { const q = flat(p); return [(q[0] * s + ox) * 10, (q[1] * s + oy) * 10]; }, put = (list) => { for (const p of list) out.push(...spot(p).map(Math.round)); };
  const tint = (r, l) => r[0] + r[1] * l, fill = { ink: (l) => tint(C.ink, l), grey: (l) => tint(C.grey, l), spot: () => C.spot, shade: () => 0, glass: () => C.glass[0] };
  const t = time < 0 ? it.rest : time % it.loop;
  for (const p of it.of(t)) {
    const a = cl(p.a); if (a < 0.01) continue; const A = (k = 1) => Math.round(a * k * 100);
    if (p.pts) { out.push(3, A(), p.role === 'dash' ? C.dash : C.line, W(p.w * s), p.role === 'dash' ? W(4 * s) : 0, p.shut ? 1 : 0, p.pts.length); put(p.pts); continue; }
    if (p.role === 'pic') {
      const [o, u, v] = p.c.map(spot), i = p.i === MARK ? MARK + (dark ? 0 : 1) : p.i;       // the logo is dark on light things
      out.push(4, A(), i, ...[u[0] - o[0], u[1] - o[1], v[0] - o[0], v[1] - o[1], o[0], o[1]].map(Math.round), p.F[0].p.length); put(p.F[0].p); continue;
    }
    for (const f of p.F) { const l = lit(f.n); out.push(1, A(p.role === 'glass' ? C.glass[1] : 1), shade((fill[p.role] ?? ((x) => tint(C.body, x)))(l)), a === 1 && p.role !== 'glass' && p.role !== 'shade' ? 1 : 0, f.p.length); put(f.p); }
    if (!p.L.length || PLAIN.has(p.role)) continue;
    const [c, k] = p.role === 'glass' ? C.glassEdge : p.role === 'ink' || p.role === 'grey' ? C.inkEdge : C.edge;
    out.push(2, A(k), c, W(0.9), p.L.length); for (const e of p.L) put(e);
  }
  return out;
}
/** How high a picture reaches and how low, over its whole round: what is empty above and below is taken off, so that picture and words stand in the middle together. */
const reach = (screen) => { let top = 1e9, foot = -1e9; const it = SCENES[screen]; for (let m = 0; m < 60; m++) for (const p of it.of((it.loop * m) / 60)) { if (p.a < 0.3) continue; for (const list of p.pts ? [p.pts] : p.F.map((f) => f.p)) for (const q of list) { const y = flat(q)[1] * it.at[0] + HIGH * 0.6 + it.at[2]; top = min(top, y); foot = max(foot, y); } } return [floor(top - 2), Math.ceil(foot + 2)]; };
/** For the app: the same rows as a block of memory. */
const picture = (screen, time, dark) => Int32Array.from(shapes(screen, time, dark));
