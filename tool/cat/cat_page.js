/* Harness driver: renders a clip to an atlas. Called from render_cat.js over the DevTools protocol. */
(function (g) {
const { T, buildCat, applyPose, setQuantiser, rimK, rimC } = g.CatRig;
const DARK_RIM = 3.2;
const CELL = 256, SS = 4, COLS = 8;
const gl = document.createElement('canvas');
const renderer = new T.WebGLRenderer({ canvas: gl, alpha: true, antialias: true, preserveDrawingBuffer: true });
renderer.setPixelRatio(1); renderer.setSize(CELL * SS, CELL * SS, false); renderer.setClearColor(0x000000, 0);
renderer.shadowMap.enabled = true; renderer.shadowMap.type = T.PCFSoftShadowMap;
const scene = new T.Scene();
const cam = new T.PerspectiveCamera(20, 1, 0.1, 50);
const CAM = { x: -0.08, y: 0.62, dist: 5.9, camY: 1.15 };
cam.position.set(CAM.x, CAM.camY, CAM.dist); cam.lookAt(CAM.x, CAM.y, 0); cam.updateMatrixWorld();
const rig = buildCat(); scene.add(rig.root);
const hemi = new T.HemisphereLight(0x9aa6c8, 0x2a2a30, 1.0); scene.add(hemi);
const key = new T.DirectionalLight(0xffffff, 1.9); key.position.set(-2, 3.2, 3.2); key.castShadow = true;
key.shadow.mapSize.set(1024, 1024); Object.assign(key.shadow.camera, { left: -1.8, right: 1.8, top: 1.8, bottom: -1.8, near: 0.5, far: 12 }); key.shadow.radius = 5; key.shadow.bias = -0.0008;
scene.add(key);
const back = new T.DirectionalLight(0xa9b8ff, 2.4); back.position.set(2.4, 2, -3); scene.add(back);
const fill = new T.DirectionalLight(0xffe9d0, 0.5); fill.position.set(3, 0.5, 2.5); scene.add(fill);
const ground = new T.Mesh(new T.PlaneGeometry(8, 8), new T.ShadowMaterial({ opacity: 0.2 }));
ground.rotation.x = -Math.PI / 2; ground.receiveShadow = true; scene.add(ground);
const o = new T.Vector3(0, 0, 0).project(cam);
const ANCHOR = { x: (o.x + 1) / 2 * CELL, y: (1 - o.y) / 2 * CELL };
const px1 = new T.Vector3(1, 0, 0).project(cam);
const PX_PER_UNIT = ((px1.x - o.x) / 2) * CELL;

function setVariant(v) {
  const dark = v === 'dark';
  rimK.value = dark ? DARK_RIM : 0.22; rimC.value.set(dark ? 0xc4d2ff : 0x8f9ab8);
  hemi.intensity = dark ? 1.05 : 0.8; key.intensity = dark ? 1.9 : 2.1;
  ground.visible = !dark;
}
const out = document.createElement('canvas'); out.width = CELL; out.height = CELL;
const octx = out.getContext('2d', { willReadFrequently: true });
octx.imageSmoothingEnabled = true; octx.imageSmoothingQuality = 'high';
const lum = (r, gg, b) => { const f = (v) => { v /= 255; return v <= 0.03928 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4); }; return 0.2126 * f(r) + 0.7152 * f(gg) + 0.0722 * f(b); };
const BG = { dark: [[11, 11, 13], [26, 26, 29]], light: [[242, 242, 244], [255, 255, 255]] };

function frame(spec, variant) {
  setQuantiser(spec.q ? spec.q : 0);
  applyPose(rig, spec.p, spec.e, spec.t);
  renderer.render(scene, cam);
  octx.clearRect(0, 0, CELL, CELL); octx.drawImage(gl, 0, 0, CELL, CELL);
  const id = octx.getImageData(0, 0, CELL, CELL), d = id.data;
  let x0 = CELL, y0 = CELL, x1 = -1, y1 = -1;
  const al = (x, y) => d[(y * CELL + x) * 4 + 3];
  for (let y = 0; y < CELL; y++) for (let x = 0; x < CELL; x++) if (d[(y * CELL + x) * 4 + 3] > 128) { if (x < x0) x0 = x; if (x > x1) x1 = x; if (y < y0) y0 = y; if (y > y1) y1 = y; }
  // edge contrast against both surfaces of the current theme
  const bgs = BG[variant]; const res = [0, 0], tot = [0, 0], ok15 = [0, 0];
  for (let y = 3; y < CELL - 3; y++) for (let x = 3; x < CELL - 3; x++) {
    if (al(x, y) < 230) continue;
    if (!(al(x + 2, y) < 25 || al(x - 2, y) < 25 || al(x, y + 2) < 25 || al(x, y - 2) < 25)) continue;
    const i = (y * CELL + x) * 4, L = lum(d[i], d[i + 1], d[i + 2]);
    for (let b = 0; b < 2; b++) { const Lb = lum(...bgs[b]); const cr = (Math.max(L, Lb) + 0.05) / (Math.min(L, Lb) + 0.05); tot[b]++; if (cr >= 3) res[b]++; if (cr >= 1.5) ok15[b]++; }
  }
  return { bbox: [x0, y0, x1 - x0 + 1, y1 - y0 + 1], edge: { n: tot[0], ge3: res, ge15: ok15 } };
}

g.renderClip = function (name, variant) {
  setVariant(variant);
  const c = g.CatClips.CLIPS[name]();
  const specs = c.intro.concat(c.loop);
  const rows = Math.ceil(specs.length / COLS);
  const atlas = document.createElement('canvas'); atlas.width = COLS * CELL; atlas.height = rows * CELL;
  const actx = atlas.getContext('2d');
  const boxes = []; let n = 0, ge3 = [0, 0], ge15 = [0, 0];
  specs.forEach((s, i) => {
    const r = frame(s, variant);
    actx.drawImage(out, (i % COLS) * CELL, Math.floor(i / COLS) * CELL);
    boxes.push(r.bbox); n += r.edge.n; for (let b = 0; b < 2; b++) { ge3[b] += r.edge.ge3[b]; ge15[b] += r.edge.ge15[b]; }
  });
  return {
    name, variant, png: atlas.toDataURL('image/png'),
    meta: { frames: specs.length, introFrames: c.intro.length, loopFrames: c.loop.length, introFps: c.introFps, loopFps: c.loopFps, loopMode: c.loopMode, hubIn: c.hub[0], hubOut: c.hub[1], cols: COLS, rows, boxes },
    edge: { px: n, ge3Canvas: +(ge3[0] / Math.max(n, 1)).toFixed(3), ge3Card: +(ge3[1] / Math.max(n, 1)).toFixed(3), ge15Canvas: +(ge15[0] / Math.max(n, 1)).toFixed(3) }
  };
};
g.CatStage = { CELL, SS, COLS, ANCHOR, PX_PER_UNIT, setRim(k) { rimK.value = k; } };
g.catReady = true;
})(window);
