/* Procedural black cat rig for the pre-render pipeline (tool/cat/render_cat.js).
 * Derived from docs/superpowers/specs/2026-12-12-cat-concept.html with two owner changes:
 *   1. ears are sharp: an extruded, slightly curved triangle with a crisp tip and an inner-ear tint
 *   2. smoother: denser geometry, 12-segment tail, explicit eased poses (no frame-rate dependent damping),
 *      oscillators quantised to the clip length so loops are seamless.
 * Needs a global THREE. Everything is deterministic: a frame is a pure function of (pose, time). */
(function (g) {
const T = g.THREE;
const clamp = (x, a, b) => Math.min(b, Math.max(a, x)), lerp = (a, b, t) => a + (b - a) * t;

const rimK = { value: 0.55 }, rimC = { value: new T.Color(0x9fb4ff) };
const furMat = new T.MeshStandardMaterial({ color: 0x16161b, roughness: 0.62, metalness: 0 });
furMat.onBeforeCompile = (sh) => {
  sh.uniforms.uRimC = rimC; sh.uniforms.uRimK = rimK;
  sh.fragmentShader = sh.fragmentShader
    .replace('#include <common>', '#include <common>\nuniform vec3 uRimC;uniform float uRimK;')
    .replace('#include <opaque_fragment>', 'float rimF=pow(1.0-clamp(dot(normalize(normal),normalize(vViewPosition)),0.0,1.0),3.0);outgoingLight+=uRimC*rimF*uRimK;\n#include <opaque_fragment>');
};
const eyeMat = new T.MeshBasicMaterial({ color: 0xd6f23c });
const pupMat = new T.MeshBasicMaterial({ color: 0x050506 });
const pinkMat = new T.MeshStandardMaterial({ color: 0xd98a95, roughness: 0.6 });
const noseMat = new T.MeshStandardMaterial({ color: 0x2a1c22, roughness: 0.5 });
const earInMat = new T.MeshStandardMaterial({ color: 0x5b3a47, roughness: 0.7, polygonOffsetFactor: -2, polygonOffsetUnits: -2, polygonOffset: true });

/* A pointed ear: triangle, outer edge bowed out, inner edge bowed in, tip leaning outward. side = +1 / -1 (z). */
function earGeometry(side, w, h, depth, bevel, zOff) {
  const s = new T.Shape();
  const lean = -0.012;
  s.moveTo(-w, -0.03);
  s.quadraticCurveTo(-w * 1.0, h * 0.55, lean, h);
  s.quadraticCurveTo(w * 0.55, h * 0.45, w, -0.03);
  s.lineTo(-w, -0.03);
  const geo = new T.ExtrudeGeometry(s, { depth, bevelEnabled: bevel > 0, bevelThickness: bevel, bevelSize: bevel, bevelSegments: 3, curveSegments: 20, steps: 1 });
  geo.translate(0, 0, -depth / 2 + (zOff || 0));
  geo.rotateY(Math.PI / 2 - 0.75);   // flat face looks forward and 43 degrees outward, so a side view still shows a triangle
  if (side < 0) geo.scale(1, 1, -1);
  if (side < 0) { // mirrored: flip winding
    const idx = geo.index; if (idx) { for (let i = 0; i < idx.count; i += 3) { const a = idx.getX(i + 1); idx.setX(i + 1, idx.getX(i + 2)); idx.setX(i + 2, a); } }
    else { const p = geo.attributes.position, n = geo.attributes.normal; for (let i = 0; i < p.count; i += 3) for (const at of [p, n]) { const x = at.getX(i + 1), y = at.getY(i + 1), z = at.getZ(i + 1); at.setXYZ(i + 1, at.getX(i + 2), at.getY(i + 2), at.getZ(i + 2)); at.setXYZ(i + 2, x, y, z); } }
  }
  geo.computeVertexNormals();
  return geo;
}

function buildCat() {
  const root = new T.Group(), lift = new T.Group(), torso = new T.Group();
  root.scale.setScalar(0.82); root.add(lift); lift.add(torso);
  const samples = [];
  const ell = (rx, ry, rz, seg = 44) => { const g2 = new T.SphereGeometry(1, seg, Math.round(seg * 0.7)); g2.scale(rx, ry, rz); return g2; };
  const limb = (len, r) => { const g2 = new T.CapsuleGeometry(r, len, 8, 28); g2.translate(0, -(len / 2 + r), 0); return g2; };
  const M = (geo, zone, mat = furMat) => { const m = new T.Mesh(geo, mat); m.castShadow = true; return m; };
  const add = (p, m, x = 0, y = 0, z = 0) => { m.position.set(x, y, z); p.add(m); return m; };
  const haunch = add(torso, M(ell(0.225, 0.22, 0.2, 52)));
  const bg = new T.CapsuleGeometry(0.215, 0.47, 14, 44); bg.rotateZ(Math.PI / 2); bg.scale(1, 0.97, 0.93);
  const belly = add(torso, M(bg), 0.235, 0, 0);
  const chestG = new T.Group(); chestG.position.set(0.47, 0.0, 0); torso.add(chestG);
  const chest = add(chestG, M(ell(0.215, 0.215, 0.2, 52)));
  const legs = {};
  const mkLeg = (parent, x, y, z, uLen, uR, lLen, lR, pawR) => {
    const u = new T.Group(); u.position.set(x, y, z); parent.add(u);
    add(u, M(limb(uLen, uR)));
    const l = new T.Group(); l.position.set(0, -(uLen + 2 * uR) + uR * 0.8, 0); u.add(l);
    add(l, M(limb(lLen, lR)));
    const p = new T.Group(); p.position.set(0, -(lLen + 2 * lR) + lR * 0.7, 0); l.add(p);
    add(p, M(ell(pawR * 1.35, pawR * 0.72, pawR, 28)), pawR * 0.45, -pawR * 0.4, 0);
    samples.push({ o: p, r: pawR * 1.15, dy: -pawR * 0.4 });
    return { u, l, p };
  };
  legs.FL = mkLeg(chestG, 0, -0.12, 0.1, 0.085, 0.07, 0.08, 0.058, 0.062);
  legs.FR = mkLeg(chestG, 0, -0.12, -0.1, 0.085, 0.07, 0.08, 0.058, 0.062);
  legs.HL = mkLeg(torso, -0.02, -0.06, 0.12, 0.09, 0.095, 0.08, 0.058, 0.068);
  legs.HR = mkLeg(torso, -0.02, -0.06, -0.12, 0.09, 0.095, 0.08, 0.058, 0.068);
  samples.push({ o: haunch, r: 0.2, dy: 0 }, { o: belly, r: 0.17, dy: 0 }, { o: chest, r: 0.2, dy: 0 });
  const neckG = new T.Group(); neckG.position.set(0.15, 0.1, 0); chestG.add(neckG);
  add(neckG, M(limb(0.07, 0.1)), 0, 0.21, 0);
  const headG = new T.Group(); headG.position.set(0, 0.2, 0); neckG.add(headG);
  const headY = new T.Group(); headG.add(headY);
  const headR = new T.Group(); headY.add(headR);
  add(headR, M(ell(0.15, 0.13, 0.16, 56)), 0.04, 0.04, 0);
  add(headR, M(ell(0.085, 0.062, 0.1, 40)), 0.15, -0.012, 0);
  add(headR, M(ell(0.08, 0.06, 0.07, 36)), 0.05, -0.04, 0.11);
  add(headR, M(ell(0.08, 0.06, 0.07, 36)), 0.05, -0.04, -0.11);
  add(headR, M(ell(0.018, 0.014, 0.024, 20)), 0.232, 0.014, 0).material = noseMat;
  const tongue = add(headR, new T.Mesh(ell(0.04, 0.009, 0.026, 20), pinkMat), 0.18, -0.058, 0);
  samples.push({ o: headR, r: 0.12, dy: 0 });
  const eyes = [];
  for (const s of [1, -1]) {
    const eg = new T.Group(); eg.position.set(0.158, 0.065, 0.075 * s); eg.rotation.y = 0.35 * s; headR.add(eg);
    const ball = new T.Mesh(new T.SphereGeometry(0.036, 28, 20), eyeMat); ball.scale.set(0.55, 1, 1.0); eg.add(ball);
    const pup = new T.Mesh(new T.SphereGeometry(0.036, 20, 16), pupMat); pup.scale.set(0.2, 0.95, 0.28); pup.position.x = 0.011; eg.add(pup);
    eyes.push(eg);
  }
  const ears = [];
  for (const s of [1, -1]) {
    const eg = new T.Group(); eg.position.set(-0.01, 0.12, 0.092 * s); headR.add(eg);
    add(eg, M(earGeometry(s, 0.072, 0.2, 0.03, 0.005)));
    add(eg, new T.Mesh(earGeometry(s, 0.042, 0.15, 0.004, 0, 0.0205), earInMat), 0, 0, 0);
    ears.push(eg);
  }
  const wm = new T.LineBasicMaterial({ color: 0x9a9aa6, transparent: true, opacity: 0.7 });
  for (const s of [1, -1]) for (const a of [-0.25, 0, 0.25]) {
    const g2 = new T.BufferGeometry().setFromPoints([new T.Vector3(0, 0, 0), new T.Vector3(0.02, a * 0.09, s * 0.17)]);
    const l = new T.Line(g2, wm); l.position.set(0.2, -0.005, s * 0.05); headR.add(l);
  }
  const tailG = new T.Group(); tailG.position.set(-0.24, 0.04, 0); torso.add(tailG);
  const tail = []; let par = tailG; const SEG = 12, SL = 0.05;
  for (let i = 0; i < SEG; i++) {
    const g2 = new T.Group(); if (i > 0) g2.position.x = -SL; par.add(g2);
    const r = lerp(0.056, 0.034, i / (SEG - 1));
    const cg = new T.CapsuleGeometry(r, SL * 0.95, 6, 24); cg.rotateZ(Math.PI / 2); cg.translate(-SL / 2, 0, 0);
    const m = M(cg); g2.add(m); tail.push({ g: g2, m, r });
    par = g2;
  }
  return { root, lift, torso, chestG, neckG, headG, headY, headR, legs, tail, tailG, tongue, eyes, ears, samples, haunch };
}

/* ---- poses: every angle is world-referenced (rad) ---- */
const DEF = { pitch: 0, spine: 0, neck: 0.32, head: -0.05, hyaw: 0, hroll: 0, fu: 0.06, fl: -0.04, fp: 0, hu: -0.45, hl: 0.45, hp: 0,
  tailBase: 0.28, tailCurl: 0.45, tailYaw: 0, earZ: 0.08, earX: 0.16, eye: 1, tongue: 0, puff: 1, squash: 1 };
const POSES = {
  stand: {},
  sit: { pitch: 0.82, spine: -0.12, neck: 0.1, head: 0.0, fu: 0.0, fl: 0, hu: 1.25, hl: 0.05, hp: 0, tailBase: -0.1, tailCurl: 0.1, tailYaw: 0.55 },
  lie: { pitch: 0.04, spine: 0, neck: 0.62, head: -0.28, fu: 1.05, fl: -0.55, fp: 0, hu: 1.25, hl: -1.15, hp: 0, tailBase: -0.02, tailCurl: 0.1, tailYaw: 0.7, squash: 0.9, eye: 0.5 },
  sleep: { pitch: 0.04, spine: 0, neck: 0.95, head: -0.65, hyaw: 0.35, fu: 1.15, fl: -0.5, hu: 1.25, hl: -1.15, hp: 0, tailBase: -0.02, tailCurl: 0.1, tailYaw: 1.0, eye: 0, earZ: 0.45, earX: 0.35, squash: 0.86 },
  groom: { pitch: 0.8, spine: -0.3, neck: 0.6, head: -0.55, hyaw: 0.0, fu: 0.0, fl: 0, fuR: 1.3, flR: 2.5, hu: 1.25, hl: 0.05, hp: 0, tailBase: -0.1, tailCurl: 0.1, tailYaw: 0.55, eye: 0.5 },
  lick: { pitch: 0.55, spine: -0.5, neck: 0.9, head: -0.95, hyaw: 0, fu: 0.0, fl: 0, hu: 1.28, hl: 0.08, hp: 0, huR: 2.05, hlR: 2.05, hpR: 1.9, tailBase: -0.1, tailCurl: 0.2, tailYaw: 0.7, eye: 0.55 },
  stretch: { pitch: -0.42, spine: 0, neck: 0.5, head: 0.2, fu: 1.28, fl: 1.38, fp: 0.4, hu: -0.2, hl: 0.1, hp: 0, tailBase: 0.6, tailCurl: 0.5, eye: 0.45 },
  startled: { pitch: 0.22, spine: -0.5, neck: 0.05, head: -0.1, fu: 0.0, fl: 0, hu: 0.0, hl: 0, hp: 0, tailBase: 0.7, tailCurl: 0.3, earZ: 1.05, earX: 0.65, eye: 1.28, puff: 1.7 }
};
const EARS = { up: { earZ: 0.08, earX: 0.16 }, forward: { earZ: -0.2, earX: 0.05 }, side: { earZ: 0.5, earX: 0.5 }, back: { earZ: 0.8, earX: 0.35 }, flat: { earZ: 1.1, earX: 0.7 } };
const SIDE = ['fu', 'fl', 'fp', 'hu', 'hl', 'hp'];
function pose(name, over) {
  const b = Object.assign({}, DEF, POSES[name] || {}, over || {});
  for (const k of SIDE) for (const s of ['L', 'R']) if (b[k + s] === undefined) b[k + s] = b[k];
  return b;
}
const ease = (k) => { k = clamp(k, 0, 1); return k * k * (3 - 2 * k); };
const easeOut = (k) => { k = clamp(k, 0, 1); return 1 - Math.pow(1 - k, 3); };
function mix(a, b, k) { const o = {}; for (const key in b) if (typeof b[key] === 'number') o[key] = lerp(a[key] === undefined ? b[key] : a[key], b[key], k); return o; }

let Q = (w) => w;                       // oscillator quantiser, set per clip (loops need whole cycles)
function setQuantiser(durationSec) { Q = durationSec ? (w) => Math.max(1, Math.round(w * durationSec / (2 * Math.PI))) * 2 * Math.PI / durationSec : (w) => w; }

/* extras e: walk, phase, groom, lick, flick, lash, knead, jump, breathe (default 1), yaw */
function applyPose(rig, p, e, t) {
  const R = rig, w = e.walk || 0, ph = e.phase || 0;
  const groomA = e.groom || 0, lickA = e.lick || 0, flick = e.flick || 0, lash = e.lash || 0;
  const gOsc = Math.sin(t * Q(17)), lOsc = Math.sin(t * Q(14));
  const base = p.pitch + p.spine;
  const br = Math.sin(t * Q(2.2)) * 0.012 * (e.breathe === undefined ? 1 : e.breathe);
  R.torso.rotation.z = p.pitch + w * Math.sin(ph * 2) * 0.03;
  R.chestG.rotation.z = p.spine;
  R.torso.scale.set(1, 1 + br * 1.5, 1 + br);
  const leg = (L, uW, lW, pW, parentW) => { L.u.rotation.z = uW - parentW; L.l.rotation.z = lW - uW; L.p.rotation.z = pW - lW; };
  const swing = Math.sin, up = (q) => Math.max(0, Math.cos(q));
  let fuL = p.fuL + w * 0.55 * swing(ph), flL = p.flL - w * 0.9 * up(ph);
  let fuR = p.fuR + w * 0.55 * swing(ph + Math.PI), flR = p.flR - w * 0.9 * up(ph + Math.PI);
  let huL = p.huL + w * 0.5 * swing(ph + Math.PI), hlL = p.hlL - w * 0.7 * up(ph + Math.PI);
  let huR = p.huR + w * 0.5 * swing(ph), hlR = p.hlR - w * 0.7 * up(ph);
  fuR += groomA * gOsc * 0.1; flR += groomA * gOsc * 0.22;
  huR += lickA * lOsc * 0.05; hlR += lickA * lOsc * 0.08;
  leg(R.legs.FL, fuL, flL, p.fpL, base);
  leg(R.legs.FR, fuR, flR, p.fpR, base);
  leg(R.legs.HL, huL, hlL, p.hpL, p.pitch);
  leg(R.legs.HR, huR, hlR, p.hpR, p.pitch);
  R.neckG.rotation.z = -p.neck - base;
  R.headG.rotation.z = p.head + groomA * gOsc * 0.13 + lickA * lOsc * 0.1 + p.neck + (e.nod || 0);
  R.headY.rotation.y = p.hyaw + Math.sin(t * Q(0.7)) * 0.04 * (1 - groomA) + (e.hyaw || 0);
  R.headR.rotation.x = p.hroll;
  R.ears.forEach((ea, i) => { const s = i ? -1 : 1; ea.rotation.z = p.earZ + (e.earTwitch ? Math.sin(t * Q(23)) * 0.12 * (i ? 0 : 1) * e.earTwitch : 0); ea.rotation.x = s * -p.earX; });
  R.eyes.forEach((ey) => { const o = p.eye; ey.visible = o > 0.12; ey.scale.set(1, clamp(o, 0.05, 1.3), clamp(o, 0.4, 1.2)); });
  R.tongue.scale.setScalar(Math.max(0.001, (p.tongue || 0) * Math.max(0, gOsc * 0.5 + 0.6) + (lickA > 0.3 ? Math.max(0, lOsc) : 0) * lickA));
  const tailW = -(p.tailBase + Math.sin(t * Q(1.3)) * 0.03) - p.pitch;
  R.tailG.rotation.z = tailW;
  const n = R.tail.length, ps = 0.55 * 8 / n;
  R.tail.forEach((s, i) => {
    const k = i / (n - 1);
    const flickW = Math.sin(t * Q(lash > 0.3 ? 10 : 7) - i * ps) * (flick * 0.55 + lash * 0.35) * (0.25 + k);
    const idle = Math.sin(t * Q(1.6) - i * ps * 0.9) * 0.05 * k;
    s.g.rotation.z = (i === 0 ? 0 : -p.tailCurl / (n - 1) * 0.9) + idle * 0.5;
    s.g.rotation.y = (i === 0 ? 0 : p.tailYaw / (n - 1) * 1.6) + flickW + idle;
    const pf = lerp(1, p.puff, k * 0.9 + 0.1); s.m.scale.set(1, pf, pf);
  });
  R.root.rotation.y = e.yaw || 0;
  // ground contact
  R.lift.position.y = 0; R.root.updateMatrixWorld(true);
  let minY = 1e9; const v = new T.Vector3();
  for (const sm of R.samples) { sm.o.getWorldPosition(v); minY = Math.min(minY, v.y + sm.dy - sm.r); }
  R.lift.position.y = -minY + Math.max(0, e.jump || 0) + w * 0.012 * Math.abs(Math.sin(ph));
}

g.CatRig = { T, buildCat, pose, mix, ease, easeOut, applyPose, setQuantiser, rimK, rimC, furMat, EARS, clamp, lerp };
})(window);
