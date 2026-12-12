#!/usr/bin/env node
/* Pre-renders the Xpense cat into WebP atlases (assets/cat/{light,dark}/<clip>.webp + assets/cat/manifest.json).
 *
 *   node tool/cat/render_cat.js [--out assets/cat] [--clips walk,sit] [--variants light,dark] [--q 80] [--work <dir>]
 *
 * Needs: Google Chrome (headless, WebGL through SwiftShader), cwebp (brew install webp), Node 22+.
 * three.js is not vendored: it is lifted out of docs/superpowers/specs/2026-12-12-cat-concept.html.
 * The model is cat_rig.js, the animation timelines cat_clips.js, the per-frame renderer cat_page.js.
 * Output is deterministic for a given Chrome/SwiftShader build. */
const fs = require('fs'), path = require('path'), os = require('os'), cp = require('child_process');
const arg = (k, d) => { const i = process.argv.indexOf('--' + k); return i > 0 ? process.argv[i + 1] : d; };
const here = __dirname, repo = path.resolve(here, '../..');
const outDir = path.resolve(arg('out', path.join(repo, 'assets/cat')));
const work = path.resolve(arg('work', fs.mkdtempSync(path.join(os.tmpdir(), 'catrender-'))));
const variants = arg('variants', 'light,dark').split(',');
const quality = arg('q', '80');
const CHROME = process.env.CHROME || '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome';
const only = arg('clips', '');

function buildHarness() {
  const concept = fs.readFileSync(path.join(repo, 'docs/superpowers/specs/2026-12-12-cat-concept.html'), 'utf8');
  const grab = (id) => { const m = concept.match(new RegExp('<script type="text/plain" id="' + id + '">([\\s\\S]*?)</script>')); if (!m) throw new Error('concept is missing ' + id); return m[1]; };
  const own = ['cat_rig.js', 'cat_clips.js', 'cat_page.js'].map((f) => fs.readFileSync(path.join(here, f), 'utf8'));
  const html = '<!doctype html><meta charset="utf-8"><body>' +
    '<script type="text/plain" id="three-core">' + grab('three-core') + '</script>' +
    '<script type="text/plain" id="three-mod">' + grab('three-mod') + '</script>' +
    own.map((s, i) => '<script type="text/plain" class="own">' + s + '</script>').join('') +
    '<script>(async()=>{const core=document.getElementById("three-core").textContent,mod=document.getElementById("three-mod").textContent;' +
    'const cu=URL.createObjectURL(new Blob([core],{type:"text/javascript"}));' +
    'const mu=URL.createObjectURL(new Blob([mod.split("./three.core.min.js").join(cu)],{type:"text/javascript"}));' +
    'window.THREE=await import(mu);document.querySelectorAll("script.own").forEach(s=>(0,eval)(s.textContent));})().catch(e=>{window.catError=String(e&&e.stack||e)})</script>';
  const f = path.join(work, 'harness.html'); fs.writeFileSync(f, html); return f;
}

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
async function main() {
  fs.mkdirSync(work, { recursive: true });
  const page = buildHarness();
  const port = 9300 + Math.floor(Math.random() * 500);
  const chrome = cp.spawn(CHROME, ['--headless=new', '--remote-debugging-port=' + port, '--user-data-dir=' + path.join(work, 'profile'), '--no-first-run',
    '--use-angle=swiftshader', '--enable-unsafe-swiftshader', '--ignore-gpu-blocklist', '--hide-scrollbars', 'file://' + page], { stdio: 'ignore' });
  try {
    let ws;
    for (let i = 0; i < 60 && !ws; i++) {
      await sleep(500);
      try { const tabs = await (await fetch('http://127.0.0.1:' + port + '/json')).json(); const t = tabs.find((x) => x.type === 'page'); if (t) ws = t.webSocketDebuggerUrl; } catch (_) {}
    }
    if (!ws) throw new Error('Chrome did not start');
    const sock = new WebSocket(ws); await new Promise((r, j) => { sock.onopen = r; sock.onerror = j; });
    let id = 0; const pend = new Map();
    sock.onmessage = (m) => { const d = JSON.parse(m.data); if (d.id && pend.has(d.id)) { pend.get(d.id)(d); pend.delete(d.id); } };
    const ev = (expr) => new Promise((res, rej) => { const i = ++id; pend.set(i, (d) => d.error ? rej(new Error(JSON.stringify(d.error))) : d.result.exceptionDetails ? rej(new Error(JSON.stringify(d.result.exceptionDetails))) : res(d.result.result.value));
      sock.send(JSON.stringify({ id: i, method: 'Runtime.evaluate', params: { expression: expr, returnByValue: true } })); });
    for (let i = 0; i < 120; i++) { if (await ev('window.catReady===true')) break; const e = await ev('window.catError||""'); if (e) throw new Error(e); await sleep(500); }
    const stage = await ev('JSON.stringify(window.CatStage)');
    const order = await ev('JSON.stringify(window.CatClips.order)');
    const clips = (only ? only.split(',') : JSON.parse(order));
    const manifest = { cell: JSON.parse(stage).CELL, anchor: JSON.parse(stage).ANCHOR, pxPerUnit: JSON.parse(stage).PX_PER_UNIT, webpQuality: +quality, clips: {} };
    let total = 0;
    for (const v of variants) {
      fs.mkdirSync(path.join(outDir, v), { recursive: true });
      for (const c of clips) {
        const t0 = Date.now();
        const r = JSON.parse(await ev('JSON.stringify(renderClip(' + JSON.stringify(c) + ',' + JSON.stringify(v) + '))'));
        const png = path.join(work, v + '_' + c + '.png'); fs.writeFileSync(png, Buffer.from(r.png.split(',')[1], 'base64'));
        const dst = path.join(outDir, v, c + '.webp');
        cp.execFileSync('cwebp', ['-quiet', '-q', quality, '-alpha_q', '85', '-m', '6', '-sharp_yuv', png, '-o', dst]);
        const size = fs.statSync(dst).size; total += size;
        const m = manifest.clips[c] || (manifest.clips[c] = Object.assign({}, r.meta, { edge: {} }));
        if (manifest.clips[c] !== m || v !== variants[0]) m.boxes = m.boxes.map((b, i) => { const o = r.meta.boxes[i]; const x0 = Math.min(b[0], o[0]), y0 = Math.min(b[1], o[1]); return [x0, y0, Math.max(b[0] + b[2], o[0] + o[2]) - x0, Math.max(b[1] + b[3], o[1] + o[3]) - y0]; });
        m.edge[v] = r.edge; m['bytes_' + v] = size;
        console.log(v.padEnd(5), c.padEnd(11), String(r.meta.frames).padStart(3) + ' frames', String((size / 1024) | 0).padStart(5) + ' KB', 'edge>=3:1 canvas ' + r.edge.ge3Canvas + ' card ' + r.edge.ge3Card, ((Date.now() - t0) / 1000).toFixed(1) + 's');
      }
    }
    console.log('total ' + (total / 1024 / 1024).toFixed(2) + ' MB');
    if (!only) fs.writeFileSync(path.join(outDir, 'manifest.json'), JSON.stringify(manifest));
    else fs.writeFileSync(path.join(work, 'manifest.partial.json'), JSON.stringify(manifest));
    sock.close();
  } finally { chrome.kill(); }
}
main().catch((e) => { console.error(e); process.exit(1); });
