// node shoot.js <model.glb> <out_dir> '<[[name, azimuth, elevation], ...]>' : one PNG per view, in headless Chromium.
const {chromium} = require('playwright'); const http = require('http'), fs = require('fs'), path = require('path');
const [model, outDir, spec] = process.argv.slice(2);
const types = {'.js': 'text/javascript', '.html': 'text/html'};
const srv = http.createServer((q, s) => {
  const u = decodeURIComponent(q.url.split('?')[0]);
  const f = u === '/model.glb' ? model : path.join(__dirname, u);
  fs.readFile(f, (e, d) => { if (e) { s.writeHead(404); s.end(); return; }
    s.writeHead(200, {'content-type': types[path.extname(f)] || 'application/octet-stream'}); s.end(d); });
}).listen(0, async () => {
  const b = await chromium.launch({args: ['--use-gl=angle', '--use-angle=swiftshader', '--enable-unsafe-swiftshader']});
  const p = await b.newPage({viewport: {width: 1200, height: 900}, deviceScaleFactor: 1});
  await p.goto(`http://localhost:${srv.address().port}/index.html`);
  await p.waitForFunction('window.ready', null, {timeout: 180000});
  for (const [n, az, el] of JSON.parse(spec)) { await p.evaluate(`shot(${az},${el})`); await p.screenshot({path: path.join(outDir, `${n}.png`)}); }
  await b.close(); srv.close();
});
