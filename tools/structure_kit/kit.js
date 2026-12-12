// Structure kit (#2377): calls for dressing a structure model in kiln, drawn from the patterns the infrastructure
// concept art shares. A kiln program cannot import, so `assemble.mjs` pastes this file (and the palette's role table)
// in place of the program's `// @structure-kit` line. See README.md.
//
// Frame: the game's site frame, x east, y up, the front toward -z; metres. Every part is built in place (identity
// transforms), named `<group>_<role>`, with one material per palette role, named after the role.
//
//   const kit = structureKit(root);
//   const hall = kit.mass('Hall', { x0, x1, z0, z1, y0, y1 }, { chamfer, corner, plinth });
//   const front = kit.face(hall, 'south');          // u: 0 at the wall's centre, + to the right seen from outside
//   kit.opening(front, { id, kind, at: [u, sill], size: [w, h], hood, lamp, hazard });
//   kit.bays(front, { pitch, width });               // where the clear bays fall, for centring openings
//   kit.ribs(front, { pitch, width, depth, foot });  // skips the openings already on the wall
//   const roof = kit.roofSlab(hall, { overhang, thickness, soffit: 'corbels', pitch });
//   kit.lightStrip(kit.face(roof, 'south'), { at: [0, 0.1], length, dash });
//   const tank = kit.drum('Tank', { x, z, r, y0, y1 });   // then kit.ribsAround, kit.band, kit.lampBand
//   kit.gland(back, { id, at: [u, v], gauge: 'hub' });   // a seat and a socket: the network lays the cable
//   const port = kit.pipePort(side, { id, at: [u, v], radius });
//   kit.pipeRun('Pipe', [port.tip, ...points], { radius, saddles, collars });
//   kit.strut('Stay', from, to, { radius });  kit.grille(side, { id, at, size });
//   kit.legs(hall, { ground, count });  kit.foundation(hall);  const tier = kit.cantilever(front, { reach });
//   kit.latticeMast('Mast', [x, y, z], { height });  kit.gantry('Gantry', a, b, { height });
//   kit.tunnelPort(side, { id, at });  kit.mount(front, { kind, id, at });  kit.ladder(side, { id, at });
//   kit.envelope(hall, { levels });     // recorded for layouts, not built
//   kit.report();
function structureKit(root, roles = KIT_ROLES) {
  const SIDES = { south: [0, 0, -1], north: [0, 0, 1], east: [1, 0, 0], west: [-1, 0, 0] };
  const WORLD = { o: [0, 0, 0], a: [1, 0, 0], n: [0, 0, 1] };
  const mats = {};
  const stats = [];
  const sockets = [];
  const skipped = [];      // ribs left out because an opening was in the way
  const envelopes = [];
  const counts = {};
  const seq = (key) => (counts[key] = (counts[key] ?? 0) + 1);

  const fail = (msg) => { throw new Error(`structureKit: ${msg}`); };
  const sub = (p, q) => [p[0] - q[0], p[1] - q[1], p[2] - q[2]];
  const dot = (p, q) => p[0] * q[0] + p[1] * q[1] + p[2] * q[2];
  const cross = (p, q) => [p[1] * q[2] - p[2] * q[1], p[2] * q[0] - p[0] * q[2], p[0] * q[1] - p[1] * q[0]];
  const mean = (ps) => ps.reduce((s, p) => [s[0] + p[0] / ps.length, s[1] + p[1] / ps.length, s[2] + p[2] / ps.length], [0, 0, 0]);

  function mat(role) {
    if (mats[role]) return mats[role];
    const r = roles[role];
    if (!r) fail(`no palette role '${role}'`);
    const o = { roughness: r.roughness, metalness: r.metallic, name: role };
    if (r.glow !== undefined) { o.emissive = r.glow; o.emissiveIntensity = r.energy; }
    mats[role] = gameMaterial(r.color, o);
    return mats[role];
  }

  function group(name, parent = root) {
    const g = new THREE.Group();
    g.name = name;
    parent.add(g);
    return g;
  }

  // ---- Geometry: triangles gathered by role, then one part per role.
  const gather = () => ({});
  // A closed solid through rings of equal point count, in the same order round each ring. The triangles are wound
  // consistently and the whole solid is turned outward by its signed volume, so the rings' direction does not matter
  // and flat steps between rings are safe.
  function loft(acc, role, rings) {
    const ts = [], n = rings[0].length, last = rings.length - 1;
    const tri = (p, q, r) => {
      const nrm = cross(sub(q, p), sub(r, p));
      if (dot(nrm, nrm) > 1e-14) ts.push([p, q, r]);
    };
    for (let i = 0; i < last; i++) {
      const A = rings[i], B = rings[i + 1];
      for (let k = 0; k < n; k++) {
        const k1 = (k + 1) % n;
        tri(A[k], A[k1], B[k1]);
        tri(A[k], B[k1], B[k]);
      }
    }
    const c0 = mean(rings[0]), c1 = mean(rings[last]);
    for (let k = 0; k < n; k++) {
      const k1 = (k + 1) % n;
      tri(c0, rings[0][k1], rings[0][k]);
      tri(c1, rings[last][k], rings[last][k1]);
    }
    const ref = ts.length ? ts[0][0] : [0, 0, 0];
    let vol = 0;
    for (const [p, q, r] of ts) vol += dot(sub(p, ref), cross(sub(q, ref), sub(r, ref)));
    const out = (acc[role] ??= []);
    for (const [p, q, r] of ts) out.push(...p, ...(vol < 0 ? r : q), ...(vol < 0 ? q : r));
  }
  function emit(parent, name, acc, call) {
    let tris = 0;
    for (const role of Object.keys(acc)) {
      const geo = new THREE.BufferGeometry();
      geo.setAttribute('position', new THREE.Float32BufferAttribute(acc[role], 3));
      geo.computeVertexNormals();
      createPart(`${name}_${role}`, geo, mat(role), { parent });
      tris += acc[role].length / 9;
    }
    stats.push({ call, name, tris });
  }

  // A point in a frame: u along, v up (from the frame's origin height), w outward.
  const P = (f, u, v, w) => [f.o[0] + f.a[0] * u + f.n[0] * w, f.o[1] + v, f.o[2] + f.a[2] * u + f.n[2] * w];
  // A level rectangle in (u, w) at height v; `c` cuts its four corners.
  function rect(f, u0, u1, w0, w1, v, c = 0) {
    if (c <= 0) return [P(f, u0, v, w0), P(f, u1, v, w0), P(f, u1, v, w1), P(f, u0, v, w1)];
    return [P(f, u0 + c, v, w0), P(f, u1 - c, v, w0), P(f, u1, v, w0 + c), P(f, u1, v, w1 - c),
      P(f, u1 - c, v, w1), P(f, u0 + c, v, w1), P(f, u0, v, w1 - c), P(f, u0, v, w0 + c)];
  }
  const box = (acc, role, f, u0, u1, v0, v1, w0, w1) => loft(acc, role, [rect(f, u0, u1, w0, w1, v0), rect(f, u0, u1, w0, w1, v1)]);
  // A prism along u with the cross-section `profile` ([w, v] points, convex).
  const prism = (acc, role, f, u0, u1, profile) => loft(acc, role, [u0, u1].map((u) => profile.map(([w, v]) => P(f, u, v, w))));

  // ---- mass: a block with cut corners, a chamfered top edge and a stepped base.
  // box { x0, x1, z0, z1, y0, y1 }. opts: chamfer (top edge, m), corner (vertical edges, m), role,
  // floor (the height walls are measured from; default the higher of y0 and 0),
  // plinth { out, height, steps = 1, chamfer = 0.08, role }.
  function mass(name, b, opts = {}) {
    const { chamfer = 0, corner = 0, role = 'concrete', floor = Math.max(b.y0, 0), plinth = null, parent = root } = opts;
    if (!(b.x1 > b.x0 && b.z1 > b.z0 && b.y1 > b.y0)) fail(`mass '${name}': empty box`);
    const g = group(name, parent), acc = gather();
    const rings = [rect(WORLD, b.x0, b.x1, b.z0, b.z1, b.y0, corner)];
    if (chamfer > 0) {
      rings.push(rect(WORLD, b.x0, b.x1, b.z0, b.z1, b.y1 - chamfer, corner));
      rings.push(rect(WORLD, b.x0 + chamfer, b.x1 - chamfer, b.z0 + chamfer, b.z1 - chamfer, b.y1, corner));
    } else rings.push(rect(WORLD, b.x0, b.x1, b.z0, b.z1, b.y1, corner));
    loft(acc, role, rings);
    let base = 0;
    if (plinth) {
      const { out, height, steps = 1, chamfer: pc = 0.08, role: prole = role } = plinth;
      const bottom = Math.min(b.y0, floor - 0.3);
      for (let k = 0; k < steps; k++) {
        const e = out * (steps - k) / steps, top = floor + height * (k + 1) / steps;
        loft(acc, prole, [rect(WORLD, b.x0 - e, b.x1 + e, b.z0 - e, b.z1 + e, bottom, corner),
          rect(WORLD, b.x0 - e, b.x1 + e, b.z0 - e, b.z1 + e, top - pc, corner),
          rect(WORLD, b.x0 - e + pc, b.x1 + e - pc, b.z0 - e + pc, b.z1 + e - pc, top, corner)]);
      }
      base = height;
    }
    emit(g, name, acc, 'mass');
    return { name, box: b, floor, base, plinthOut: plinth ? plinth.out : 0, corner, group: g, faces: {} };
  }

  // ---- face: a wall's frame. u runs along the wall, 0 at its centre and + to the right seen from outside; v is the
  // height above the mass's floor; w is the distance out from the wall. `base` is the top of the plinth.
  function face(m, side) {
    if (m.faces[side]) return m.faces[side];
    const n = SIDES[side] ?? fail(`face: side '${side}' is not south, north, east or west`);
    const b = m.box, a = [n[2], 0, -n[0]];
    const cx = (b.x0 + b.x1) / 2, cz = (b.z0 + b.z1) / 2;
    const o = [n[0] > 0 ? b.x1 : n[0] < 0 ? b.x0 : cx, m.floor, n[2] > 0 ? b.z1 : n[2] < 0 ? b.z0 : cz];
    const f = { mass: m, side, o, a, n, width: n[0] !== 0 ? b.z1 - b.z0 : b.x1 - b.x0, height: b.y1 - m.floor, base: m.base, openings: [] };
    m.faces[side] = f;
    return f;
  }

  // One rib on a frame at u, sunk `sink` into the surface behind it.
  function ribSolid(acc, role, f, u, o, sink = 0.05) {
    const { width, depth, from, to, foot, slope } = o, h = width / 2, rings = [];
    if (foot) {
      rings.push(rect(f, u - h - foot.flare, u + h + foot.flare, -sink, depth + foot.flare, from));
      rings.push(rect(f, u - h, u + h, -sink, depth, from + foot.height));
    } else rings.push(rect(f, u - h, u + h, -sink, depth, from));
    if (slope > 0) {
      rings.push(rect(f, u - h, u + h, -sink, depth, to - slope));
      rings.push(rect(f, u - h, u + h, -sink, 0.02, to));
    } else rings.push(rect(f, u - h, u + h, -sink, depth, to));
    loft(acc, role, rings);
  }
  function ribPositions(f, opts) {
    const { pitch, count, width = 0.6, ends = true } = opts;
    if (opts.at) return [...opts.at].sort((p, q) => p - q);
    const span = f.width - width - 2 * f.mass.corner;
    const n = count ?? Math.max(2, Math.round(span / (pitch ?? fail('ribs: give pitch or count'))) + 1);
    const us = [];
    for (let i = ends ? 0 : 1; i < (ends ? n : n - 1); i++) us.push(-span / 2 + i * span / (n - 1));
    return us;
  }
  // ---- bays: the clear spaces between the ribs that `ribs` would build from the same options, left to right, as
  // { u (centre), width }. Use it to centre openings in bays before calling `ribs`.
  function bays(f, opts = {}) {
    const us = ribPositions(f, { ...opts, ends: true }), width = opts.width ?? 0.6;
    return us.slice(1).map((u, i) => ({ u: (u + us[i]) / 2, width: u - us[i] - width }));
  }

  // ---- ribs: pilasters or fins along a wall. Give `pitch` (a target spacing, m), `count`, or `at` (their u positions).
  // opts: width, depth, from (default the plinth's top), to (default the wall's top; a negative value is measured
  // down from it), ends (a rib at each corner, default true), foot { flare, height }, slope (the top's fall, m),
  // margin (clearance kept round openings), role. Returns the u positions of the ribs it built.
  function ribs(f, opts = {}) {
    const { width = 0.6, depth = 0.4, foot = null, slope = 0, margin = 0.1, role = 'concrete' } = opts;
    const from = opts.from ?? f.base;
    const to = opts.to === undefined ? f.height : opts.to <= 0 ? f.height + opts.to : opts.to;
    const all = ribPositions(f, opts), us = [], acc = gather();
    for (const u of all) {
      const hit = f.openings.some((q) => u + width / 2 + margin > q.u0 && u - width / 2 - margin < q.u1 && to > q.v0 && from < q.v1);
      if (hit) { skipped.push({ wall: `${f.mass.name} ${f.side}`, u: +u.toFixed(2) }); continue; }
      ribSolid(acc, role, f, u, { width, depth, from, to, foot, slope });
      us.push(u);
    }
    emit(f.mass.group, `${f.mass.name}_${f.side}_Ribs`, acc, 'ribs');
    return { us };
  }

  // ---- roofSlab: a slab over a mass, overhanging it, with a fascia band and a dressed underside.
  // opts: overhang, thickness, chamfer (top edge), fascia { height, out, role } or false,
  // soffit 'corbels' | 'ribs' | 'none', or one of those per side ({ south: 'corbels', east: 'ribs' }), pitch, bracket { width, drop, lip }, sides (which walls get brackets), role.
  // Returns the slab as a mass, so it takes faces, ribs and light strips, and things can stand on it.
  function roofSlab(m, opts = {}) {
    const { overhang = 1.2, thickness = 0.6, chamfer = 0.1, fascia = {}, soffit = 'corbels', pitch = 1.3, bracket = {},
      sides = ['south', 'north', 'east', 'west'], role = 'concrete' } = opts;
    const b = m.box, y = b.y1;
    const slab = mass(`${m.name}Roof`, { x0: b.x0 - overhang, x1: b.x1 + overhang, z0: b.z0 - overhang, z1: b.z1 + overhang, y0: y, y1: y + thickness },
      { chamfer, corner: m.corner, role, floor: y, parent: m.group });
    const acc = gather();
    if (fascia) {
      const { height = thickness * 0.45, out = 0.06, role: frole = 'concrete_dark' } = fascia;
      const v0 = y + (thickness - chamfer - height) / 2, e = overhang + out;
      loft(acc, frole, [rect(WORLD, b.x0 - e, b.x1 + e, b.z0 - e, b.z1 + e, v0, m.corner), rect(WORLD, b.x0 - e, b.x1 + e, b.z0 - e, b.z1 + e, v0 + height, m.corner)]);
    }
    const top = y - m.floor;
    for (const side of sides) {
      const kind = typeof soffit === 'string' ? soffit : soffit[side] ?? 'none';
      if (kind === 'none') continue;
      if (kind !== 'corbels' && kind !== 'ribs') fail(`roofSlab: soffit '${kind}' is not corbels, ribs or none`);
      const { width = 0.3, drop = kind === 'corbels' ? overhang * 0.9 : 0.35, lip = 0.25 } = bracket;
      // Seen in section, out from the wall: a corbel tapers from `drop` at the wall to `lip` at the slab's edge.
      const profile = kind === 'corbels'
        ? [[-0.05, top], [overhang, top], [overhang, top - lip], [0.3, top - drop], [-0.05, top - drop]]
        : [[-0.05, top], [overhang, top], [overhang, top - drop], [-0.05, top - drop]];
      const f = face(m, side), span = f.width - width - 2 * m.corner, n = Math.max(2, Math.round(span / pitch) + 1);
      for (let i = 0; i < n; i++) {
        const u = -span / 2 + i * span / (n - 1);
        prism(acc, role, f, u - width / 2, u + width / 2, profile);
      }
    }
    emit(m.group, `${m.name}Roof_Trim`, acc, 'roofSlab');
    return slab;
  }

  // A socket: an empty node at (u, v) on a wall, +Z out of the wall and +Y up, and its record for the report.
  function addSocket(f, kind, id, u, v, size, live) {
    const node = new THREE.Object3D();
    node.name = `Socket_${kind}_${id}`;
    const p = P(f, u, v, 0);
    node.position.set(p[0], p[1], p[2]);
    node.quaternion.setFromRotationMatrix(new THREE.Matrix4().makeBasis(new THREE.Vector3(...f.a), new THREE.Vector3(0, 1, 0), new THREE.Vector3(...f.n)));
    f.mass.group.add(node);
    const socket = { name: node.name, id, kind, live, mass: f.mass.name, side: f.side, position: p.map((x) => +x.toFixed(4)), normal: f.n, size };
    sockets.push(socket);
    return socket;
  }

  // ---- opening: a framed opening on a wall, and its socket. The wall is not cut: the leaf sits in a proud frame.
  // opts: id, kind 'hatch' | 'door' | 'window' | 'panel' (or 'tunnel', through tunnelPort), at [u of the centre, v of the sill], size [w, h],
  // frame (border width), proud (frame depth), bolts (default true for a hatch or panel),
  // hood true | { out, height } , lamp true | role, hazard (a striped sill), live (false blanks it with a concrete plate).
  // Adds a node `Socket_<kind>_<id>` at the opening's centre on the wall: +Z out of the wall, +Y up.
  function opening(f, opts = {}) {
    const { id = fail('opening: give an id'), kind = 'hatch', at, size, frame = 0.16, proud = 0.12, hazard = false, live = true } = opts;
    const bolts = opts.bolts ?? (kind === 'hatch' || kind === 'panel');
    const [u, sill] = at, [w, h] = size, name = `${f.mass.name}_${f.side}_${id}`, acc = gather();
    const u0 = u - w / 2, u1 = u + w / 2, v0 = sill, v1 = sill + h, fr = frame;
    if (u0 - fr < -f.width / 2 || u1 + fr > f.width / 2 || v1 + fr > f.height) fail(`opening '${id}' runs off the ${f.side} wall of ${f.mass.name}`);
    const leaf = !live || kind === 'tunnel' ? 'concrete_dark' : kind === 'window' ? 'glass' : 'infra_metal';
    box(acc, leaf, f, u0, u1, v0, v1, -0.05, live ? proud * 0.35 : proud * 0.6);
    for (const [a0, a1, b0, b1] of [[u0 - fr, u1 + fr, v1, v1 + fr], [u0 - fr, u1 + fr, v0 - fr, v0], [u0 - fr, u0, v0, v1], [u1, u1 + fr, v0, v1]]) {
      if (b1 > f.base + 0.01) box(acc, 'concrete_dark', f, a0, a1, Math.max(b0, f.base + 0.002), b1, -0.05, proud);
    }
    if (bolts && live) {
      const s = 0.07, d = proud + 0.03, nu = Math.max(2, Math.round(w / 0.6) + 1), nv = Math.max(2, Math.round(h / 0.6) + 1);
      for (let i = 0; i < nu; i++) {
        const bu = u0 - fr / 2 + (i / (nu - 1)) * (w + fr);
        for (const bv of [v0 - fr / 2, v1 + fr / 2]) if (bv > s) box(acc, 'infra_metal_light', f, bu - s / 2, bu + s / 2, bv - s / 2, bv + s / 2, proud - 0.01, d);
      }
      for (let i = 1; i < nv - 1; i++) {
        const bv = v0 - fr / 2 + (i / (nv - 1)) * (h + fr);
        for (const bu of [u0 - fr / 2, u1 + fr / 2]) box(acc, 'infra_metal_light', f, bu - s / 2, bu + s / 2, bv - s / 2, bv + s / 2, proud - 0.01, d);
      }
    }
    if (kind === 'hatch' && live) {     // a wheel boss and two hinge blocks, enough to read as a hatch from a distance
      const r = Math.min(w, h) * 0.16, cv = (v0 + v1) / 2;
      loft(acc, 'infra_metal_light', [rect(f, u - r, u + r, proud * 0.35, proud * 0.9, cv - r, 0), rect(f, u - r, u + r, proud * 0.35, proud * 0.9, cv + r, 0)]);
      for (const hv of [v0 + h * 0.2, v1 - h * 0.2]) box(acc, 'infra_metal_light', f, u0 - fr * 0.6, u0 + 0.08, hv - 0.09, hv + 0.09, proud, proud + 0.05);
    }
    let top = v1 + fr;
    const lamp = opts.lamp === true ? 'infra_lamp_amber' : opts.lamp;
    if (lamp && live) {
      box(acc, lamp, f, u0, u1, top + 0.03, top + 0.11, -0.05, proud * 0.8);
      top += 0.14;
    }
    if (opts.hood) {
      const { out = 0.45, height = 0.3 } = opts.hood === true ? {} : opts.hood;
      if (top + height > f.height) fail(`opening '${id}': the hood runs over the top of the wall`);
      prism(acc, 'concrete', f, u0 - fr - 0.08, u1 + fr + 0.08, [[-0.05, top], [out, top], [out, top + height * 0.35], [-0.05, top + height]]);
      top += height;
    }
    if (hazard) {     // a striped band under the frame, or a threshold on the plinth when the sill stands on it
      if (v0 - fr - 0.24 > f.base) box(acc, 'hazard_stripe', f, u0 - fr, u1 + fr, v0 - fr - 0.22, v0 - fr - 0.02, -0.05, proud * 0.5);
      else box(acc, 'hazard_stripe', f, u0 - fr, u1 + fr, f.base - 0.05, f.base + 0.015, 0.0, Math.max(f.mass.plinthOut * 0.5, proud + 0.3));
    }
    emit(f.mass.group, name, acc, 'opening');
    const side = fr + (opts.hood ? 0.08 : 0);
    f.openings.push({ id, u0: u0 - side, u1: u1 + side, v0: 0, v1: top });

    return addSocket(f, kind, id, u, (v0 + v1) / 2, [w, h], live);
  }

  // ---- lightStrip: an emissive strip on a wall, level or upright, whole or dashed.
  // opts: at [u of the centre, v of the centre], length, dash { on, gap } or none, thick, proud, upright, role.
  function lightStrip(f, opts = {}) {
    const { at, length, dash = null, thick = 0.08, proud = 0.05, upright = false, role = 'infra_lamp_amber' } = opts;
    const [u, v] = at, acc = gather(), runs = [];
    if (dash) {
      const n = Math.max(1, Math.floor((length + dash.gap) / (dash.on + dash.gap))), total = n * dash.on + (n - 1) * dash.gap;
      for (let i = 0; i < n; i++) runs.push([-total / 2 + i * (dash.on + dash.gap), -total / 2 + i * (dash.on + dash.gap) + dash.on]);
    } else runs.push([-length / 2, length / 2]);
    for (const [s0, s1] of runs) {
      if (upright) box(acc, role, f, u - thick / 2, u + thick / 2, v + s0, v + s1, -0.03, proud);
      else box(acc, role, f, u + s0, u + s1, v - thick / 2, v + thick / 2, -0.03, proud);
    }
    emit(f.mass.group, `${f.mass.name}_${f.side}_Light${seq(`${f.mass.name}_${f.side}_Light`)}`, acc, 'lightStrip');
  }

  // ================= Round masses =================
  const TAU = Math.PI * 2;
  const circle = (x, z, r, y, seg) => Array.from({ length: seg }, (_, k) => [x + r * Math.cos(k / seg * TAU), y, z + r * Math.sin(k / seg * TAU)]);
  // The frame of a round mass at an angle (degrees, 0 toward +x, 90 toward +z), on the radius R.
  function radial(d, deg, R = d.r) {
    const t = deg * Math.PI / 180, n = [Math.cos(t), 0, Math.sin(t)];
    return { o: [d.x + R * n[0], d.floor, d.z + R * n[2]], a: [n[2], 0, -n[0]], n };
  }
  const sag = (R, width) => R - Math.sqrt(Math.max(R * R - width * width / 4, 0));   // how far a chord sits inside the arc

  // ---- drum: a round mass: a tank, a containment drum, a stack, a stepped dome.
  // c { x, z, r, y0, y1 }. opts: segments, chamfer (top edge), role, floor,
  // profile [[r, y], ...] from the bottom up, which replaces r, y0 and y1's straight wall (steps and tapers; a last
  // radius of 0 closes a dome). Heights on a drum are measured from its floor, as on a wall.
  function drum(name, c, opts = {}) {
    const { segments = 32, chamfer = 0, role = 'concrete', parent = root } = opts;
    const profile = opts.profile ?? (chamfer > 0 ? [[c.r, c.y0], [c.r, c.y1 - chamfer], [c.r - chamfer, c.y1]] : [[c.r, c.y0], [c.r, c.y1]]);
    if (profile.length < 2) fail(`drum '${name}': the profile needs two points or more`);
    const g = group(name, parent), acc = gather();
    loft(acc, role, profile.map(([r, y]) => circle(c.x, c.z, Math.max(r, 0), y, segments)));
    emit(g, name, acc, 'drum');
    const y0 = profile[0][1], y1 = profile[profile.length - 1][1];
    return { name, round: true, x: c.x, z: c.z, r: c.r ?? Math.max(...profile.map((q) => q[0])), y0, y1,
      floor: opts.floor ?? Math.max(y0, 0), height: y1 - (opts.floor ?? Math.max(y0, 0)), segments, group: g };
  }

  // ---- ribsAround: flutes or fins round a drum, evenly spaced.
  // opts: count, width, depth, from, to (a negative value is measured down from the top), foot { flare, height },
  // slope, start (degrees), role.
  function ribsAround(d, opts = {}) {
    const { count = fail('ribsAround: give a count'), width = 0.5, depth = 0.3, foot = null, slope = 0, start = 0, role = 'concrete' } = opts;
    const from = opts.from ?? 0, to = opts.to === undefined ? d.height : opts.to <= 0 ? d.height + opts.to : opts.to;
    const acc = gather(), sink = sag(d.r, width + (foot ? 2 * foot.flare : 0)) + 0.05;
    for (let i = 0; i < count; i++) ribSolid(acc, role, radial(d, start + i * 360 / count), 0, { width, depth, from, to, foot, slope }, sink);
    emit(d.group, `${d.name}_Ribs${seq(`${d.name}_Ribs`)}`, acc, 'ribsAround');
  }

  // ---- band: a collar round a drum: a cornice, a tank strap, a bolted flange.
  // opts: at (height of its middle), height, out, chamfer, bolts (a count), role.
  function band(d, opts = {}) {
    const { at, height = 0.3, out = 0.15, chamfer = 0, bolts = 0, role = 'concrete' } = opts;
    const y = d.floor + at, R = d.r + out, acc = gather(), c = Math.min(chamfer, height / 2 - 0.01, out);
    loft(acc, role, [[d.r - 0.05, y - height / 2], [R - c, y - height / 2], [R, y - height / 2 + c], [R, y + height / 2 - c], [R - c, y + height / 2], [d.r - 0.05, y + height / 2]]
      .map(([r, yy]) => circle(d.x, d.z, r, yy, d.segments)));
    for (let i = 0; i < bolts; i++) {
      const s = Math.min(0.09, height * 0.4);
      box(acc, 'infra_metal_light', radial(d, (i + 0.5) * 360 / bolts, R), -s / 2, s / 2, at - s / 2, at + s / 2, -0.03, 0.04);
    }
    emit(d.group, `${d.name}_Band${seq(`${d.name}_Band`)}`, acc, 'band');
  }

  // ---- lampBand: a ring of lamps round a drum, on a dark collar.
  // opts: at (height of its middle), count, height, out, fill (share of the pitch each lamp takes, 0 to 1),
  // start (degrees), role (the lamps), collar (the collar's role, or false for none).
  function lampBand(d, opts = {}) {
    const { at, count = fail('lampBand: give a count'), height = 0.3, out = 0.12, fill = 0.6, start = 0, role = 'infra_lamp_amber', collar = 'concrete_dark' } = opts;
    const R = d.r + (collar ? out : 0), acc = gather();
    if (collar) {
      loft(acc, collar, [[d.r - 0.05, at - height * 0.8], [R, at - height * 0.8], [R, at + height * 0.8], [d.r - 0.05, at + height * 0.8]]
        .map(([r, v]) => circle(d.x, d.z, r, d.floor + v, d.segments)));
    }
    const width = Math.min(2 * R * Math.sin(Math.PI / count) * fill, 2 * R * 0.6);
    for (let i = 0; i < count; i++) {
      box(acc, role, radial(d, start + i * 360 / count, R), -width / 2, width / 2, at - height / 2, at + height / 2, -sag(R, width) - 0.03, 0.05);
    }
    emit(d.group, `${d.name}_Lamps${seq(`${d.name}_Lamps`)}`, acc, 'lampBand');
  }

  // ================= Services =================
  const norm = (p) => { const l = Math.hypot(p[0], p[1], p[2]) || 1; return [p[0] / l, p[1] / l, p[2] / l]; };
  const lerp = (p, q, t) => [p[0] + (q[0] - p[0]) * t, p[1] + (q[1] - p[1]) * t, p[2] + (q[2] - p[2]) * t];
  const dist = (p, q) => Math.hypot(p[0] - q[0], p[1] - q[1], p[2] - q[2]);
  // A ring round the point p, square to the direction t: a circle (seg points) or a rectangle (half sizes hw, hd).
  // `e1` carries the ring's start direction from one ring to the next so a swept solid does not twist.
  function ringAt(p, t, e1, shape) {
    let e = e1 ? sub(e1, [t[0] * dot(e1, t), t[1] * dot(e1, t), t[2] * dot(e1, t)]) : cross(t, [0, 1, 0]);
    if (dot(e, e) < 1e-8) e = cross(t, [1, 0, 0]);
    e = norm(e);
    const e2 = cross(t, e), at = (x, y) => [p[0] + e[0] * x + e2[0] * y, p[1] + e[1] * x + e2[1] * y, p[2] + e[2] * x + e2[2] * y];
    const ring = shape.r !== undefined
      ? Array.from({ length: shape.seg }, (_, k) => at(shape.r * Math.cos(k / shape.seg * TAU), shape.r * Math.sin(k / shape.seg * TAU)))
      : [at(-shape.hw, -shape.hd), at(shape.hw, -shape.hd), at(shape.hw, shape.hd), at(-shape.hw, shape.hd)];
    return { ring, e };
  }

  // ---- pipePort: a flanged, bolted port on a wall where one of the structure's own pipes leaves it.
  // opts: id, at [u, v of the centre], radius, length, bolts (a count), role.
  // Returns { tip (the point a pipe starts from), out (the wall's normal) }. Ribs skip it like an opening.
  function pipePort(f, opts = {}) {
    const { id = fail('pipePort: give an id'), at, radius = 0.4, length = 0.6, bolts = 8, segments = 16, role = 'infra_metal' } = opts;
    const [u, v] = at, acc = gather(), R = radius * 1.45;
    if (v - R < f.base - 0.3 || v + R > f.height || Math.abs(u) + R > f.width / 2) fail(`pipePort '${id}' runs off the ${f.side} wall of ${f.mass.name}`);
    const disc = (r, w) => Array.from({ length: segments }, (_, k) => P(f, u + r * Math.cos(k / segments * TAU), v + r * Math.sin(k / segments * TAU), w));
    loft(acc, role, [[R, -0.05], [R, 0.12], [radius, 0.12], [radius, length - 0.14], [radius * 1.18, length - 0.14], [radius * 1.18, length]].map(([r, w]) => disc(r, w)));
    for (let i = 0; i < bolts; i++) {
      const t = (i + 0.5) / bolts * TAU, bu = u + radius * 1.22 * Math.cos(t), bv = v + radius * 1.22 * Math.sin(t), s = Math.min(0.08, radius * 0.2);
      box(acc, 'infra_metal_light', f, bu - s / 2, bu + s / 2, bv - s / 2, bv + s / 2, 0.11, 0.16);
    }
    emit(f.mass.group, `${f.mass.name}_${f.side}_${id}`, acc, 'pipePort');
    f.openings.push({ id, u0: u - R, u1: u + R, v0: Math.max(v - R, 0), v1: v + R });
    return { tip: P(f, u, v, length - 0.05), out: f.n };
  }

  // ---- gland: where a network cable joins the structure. The network's construction routine lays the cable at
  // runtime, and the cable gland is an existing part (assets/models/facility_parts/cable_gland), so this builds only
  // a low concrete seat for it and records the socket: `Socket_gland_<id>`, on the wall, +Z out along the cable.
  // opts: id, at [u, v of the centre], gauge 'field' | 'trunk' | 'hub' (the gland part's size), seat (false for none).
  // Ribs skip it like an opening.
  const GLAND_RADIUS = { field: 0.1944, trunk: 0.324, hub: 0.518 };     // the cable_gland part's brim radius, m
  function gland(f, opts = {}) {
    const { id = fail('gland: give an id'), at, gauge = 'trunk', seat = true, segments = 16 } = opts;
    const radius = GLAND_RADIUS[gauge] ?? fail(`gland '${id}': gauge '${gauge}' is not field, trunk or hub`);
    const [u, v] = at, R = radius * 1.3;
    if (v + R > f.height || Math.abs(u) + R > f.width / 2) fail(`gland '${id}' runs off the ${f.side} wall of ${f.mass.name}`);
    if (seat) {
      const acc = gather();
      const disc = (r, w) => Array.from({ length: segments }, (_, k) => P(f, u + r * Math.cos(k / segments * TAU), v + r * Math.sin(k / segments * TAU), w));
      loft(acc, 'concrete_dark', [disc(R, -0.05), disc(R, 0.05), disc(R - 0.04, 0.09)]);
      emit(f.mass.group, `${f.mass.name}_${f.side}_${id}`, acc, 'gland');
    }
    f.openings.push({ id, u0: u - R, u1: u + R, v0: Math.max(v - R, 0), v1: v + R });
    const socket = addSocket(f, 'gland', id, u, v, [2 * radius, 2 * radius], true);
    socket.gauge = gauge;
    return socket;
  }

  // ---- pipeRun: one of the structure's own pipes through points, with its supports: fixed plumbing between its
  // parts. Never a network cable: those are laid at runtime from a gland's socket.
  // points [[x, y, z], ...] in the site frame (start it at a pipePort's `tip`). opts: radius, bend (corner radius),
  // collars (spacing of the raised rings along it, 0 for none), saddles (spacing of the concrete saddles where it
  // runs near the ground, 0 for none), ground (the ground's height), role.
  function pipeRun(name, points, opts = {}) {
    const { radius = 0.15, bend = 1.5, collars = 0, saddles = 0, ground = 0, segments = 8, role = 'infra_metal' } = opts;
    if (points.length < 2) fail(`pipeRun '${name}': two points or more`);
    const path = [points[0]];
    for (let i = 1; i + 1 < points.length; i++) {           // round each corner with a short curve
      const p = points[i], r0 = Math.min(bend, dist(points[i - 1], p) / 2), r1 = Math.min(bend, dist(p, points[i + 1]) / 2);
      const a = lerp(p, points[i - 1], r0 / dist(points[i - 1], p)), b = lerp(p, points[i + 1], r1 / dist(p, points[i + 1]));
      for (let k = 0; k <= 4; k++) path.push(lerp(lerp(a, p, k / 4), lerp(p, b, k / 4), k / 4));
    }
    path.push(points[points.length - 1]);
    const tan = path.map((p, i) => norm(sub(path[Math.min(i + 1, path.length - 1)], path[Math.max(i - 1, 0)])));
    const acc = gather(), rings = [];
    let e = null;
    for (let i = 0; i < path.length; i++) {
      const got = ringAt(path[i], tan[i], e, { r: radius, seg: segments });
      rings.push(got.ring);
      e = got.e;
    }
    loft(acc, role, rings);
    // Walk the path by length to place collars and saddles.
    const along = (spacing, place) => {
      let next = spacing / 2, run = 0;
      for (let i = 0; i + 1 < path.length; i++) {
        const len = dist(path[i], path[i + 1]);
        while (next <= run + len) {
          place(lerp(path[i], path[i + 1], (next - run) / len), norm(sub(path[i + 1], path[i])));
          next += spacing;
        }
        run += len;
      }
    };
    if (collars > 0) {
      along(collars, (p, t) => {
        const h = 0.09, a = [p[0] - t[0] * h, p[1] - t[1] * h, p[2] - t[2] * h], b = [p[0] + t[0] * h, p[1] + t[1] * h, p[2] + t[2] * h];
        const ra = ringAt(a, t, null, { r: radius * 1.3, seg: segments });
        loft(acc, role, [ra.ring, ringAt(b, t, ra.e, { r: radius * 1.3, seg: segments }).ring]);
      });
    }
    if (saddles > 0) {
      along(saddles, (p, t) => {
        const flat = Math.hypot(t[0], t[2]);
        if (p[1] - radius - ground > 0.45 || flat < 0.5) return;
        const n = [t[0] / flat, 0, t[2] / flat], f = { o: [p[0], ground, p[2]], a: [n[2], 0, -n[0]], n };
        const top = p[1] - ground + radius * 0.5;
        loft(acc, 'concrete', [rect(f, -radius * 2.4, radius * 2.4, -0.22, 0.22, -0.3), rect(f, -radius * 2.0, radius * 2.0, -0.18, 0.18, top)]);
      });
    }
    emit(group(name), name, acc, 'pipeRun');
  }

  // ---- strut: a straight brace between two points: a stack's stay, an A-frame's leg, a stilt.
  // opts: section [w, d] (a box) or radius (a tube), role, pads 'a' | 'b' | 'both' with pad { size, height }: a block
  // at that end for the strut to land on.
  function strut(name, a, b, opts = {}) {
    const { section = null, radius = 0.15, role = 'infra_metal', pads = null, pad = {}, segments = 8 } = opts;
    const t = norm(sub(b, a)), acc = gather();
    const shape = section ? { hw: section[0] / 2, hd: section[1] / 2 } : { r: radius, seg: segments };
    const ra = ringAt(a, t, null, shape);
    loft(acc, role, [ra.ring, ringAt(b, t, ra.e, shape).ring]);
    const { size = (section ? Math.max(...section) : 2 * radius) * 2.2, height = 0.35, role: prole = 'concrete' } = pad;
    for (const [key, p] of [['a', a], ['b', b]]) {
      if (pads !== key && pads !== 'both') continue;
      box(acc, prole, WORLD, p[0] - size / 2, p[0] + size / 2, p[1] - height / 2, p[1] + height / 2, p[2] - size / 2, p[2] + size / 2);
    }
    emit(group(name), name, acc, 'strut');
  }

  // ---- grille: a barred intake or outfall on a wall. Ribs skip it like an opening.
  // opts: id, at [u of the centre, v of the sill], size [w, h], pitch (bar spacing), level (bars run level, not
  // upright), frame, proud, role (the bars).
  function grille(f, opts = {}) {
    const { id = fail('grille: give an id'), at, size, pitch = 0.3, level = false, frame = 0.14, proud = 0.14, role = 'infra_metal' } = opts;
    const [u, sill] = at, [w, h] = size, u0 = u - w / 2, u1 = u + w / 2, v0 = sill, v1 = sill + h, fr = frame, acc = gather();
    if (u0 - fr < -f.width / 2 || u1 + fr > f.width / 2 || v1 + fr > f.height) fail(`grille '${id}' runs off the ${f.side} wall of ${f.mass.name}`);
    box(acc, 'concrete_dark', f, u0, u1, v0, v1, -0.05, 0.02);
    for (const [a0, a1, b0, b1] of [[u0 - fr, u1 + fr, v1, v1 + fr], [u0 - fr, u1 + fr, v0 - fr, v0], [u0 - fr, u0, v0, v1], [u1, u1 + fr, v0, v1]]) {
      if (b1 > f.base + 0.01) box(acc, 'concrete', f, a0, a1, Math.max(b0, f.base + 0.002), b1, -0.05, proud);
    }
    const span = level ? h : w, n = Math.max(1, Math.round(span / pitch) - 1), bar = Math.min(0.07, span / (n + 1) * 0.4);
    for (let i = 1; i <= n; i++) {
      const c = (level ? v0 : u0) + i * span / (n + 1);
      if (level) box(acc, role, f, u0, u1, c - bar / 2, c + bar / 2, 0.02, proud * 0.8);
      else box(acc, role, f, c - bar / 2, c + bar / 2, v0, v1, 0.02, proud * 0.8);
    }
    emit(f.mass.group, `${f.mass.name}_${f.side}_${id}`, acc, 'grille');
    f.openings.push({ id, u0: u0 - fr, u1: u1 + fr, v0: Math.max(v0 - fr, 0), v1: v1 + fr });
  }

  // ================= Support and reach =================
  // A square bar between two points (a truss member).
  function bar(acc, role, a, b, size) {
    const t = norm(sub(b, a)), ra = ringAt(a, t, null, { hw: size / 2, hd: size / 2 });
    loft(acc, role, [ra.ring, ringAt(b, t, ra.e, { hw: size / 2, hd: size / 2 }).ring]);
  }
  const span = (lo, hi, n) => Array.from({ length: n }, (_, i) => (n === 1 ? (lo + hi) / 2 : lo + (hi - lo) * i / (n - 1)));

  // ---- legs: stilts under a mass, down to the ground, each on a pad.
  // opts: ground (its height), count [along x, along z], inset (from the mass's edge), section [w, d],
  // splay (how far the outer legs' feet stand out, m), kind 'post' | 'aframe' (two legs from one head, spread along x),
  // spread (an A-frame's half width at the ground), pad { size, height, role } or false,
  // region { x0, x1, z0, z1 } (the part of the mass that is supported: a cantilevered shell's back), role.
  // Returns the feet [[x, ground, z], ...], for the late pads the terrain stamps.
  function legs(m, opts = {}) {
    const { ground = 0, count = [4, 2], inset = 0.6, section = [0.8, 0.8], splay = 0, kind = 'post', pad = {}, region = m.box, role = 'concrete' } = opts;
    const top = m.box.y0 + 0.05, [w, d] = section, acc = gather(), feet = [];
    if (top - ground < 0.3) fail(`legs: ${m.name} is not above the ground at ${ground}`);
    const spread = opts.spread ?? (top - ground) * 0.35;
    const xs = span(region.x0 + inset, region.x1 - inset, count[0]), zs = span(region.z0 + inset, region.z1 - inset, count[1]);
    const leg = (x, z, fx, fz) => {
      loft(acc, role, [rect(WORLD, fx - w / 2, fx + w / 2, fz - d / 2, fz + d / 2, ground - 0.3), rect(WORLD, fx - w / 2, fx + w / 2, fz - d / 2, fz + d / 2, ground),
        rect(WORLD, x - w / 2, x + w / 2, z - d / 2, z + d / 2, top)]);
      if (pad) {
        const { size = Math.max(w, d) * 2.2, height = 0.4, role: prole = role } = pad;
        loft(acc, prole, [rect(WORLD, fx - size / 2, fx + size / 2, fz - size / 2, fz + size / 2, ground - 0.4),
          rect(WORLD, fx - size / 2, fx + size / 2, fz - size / 2, fz + size / 2, ground + height - 0.08),
          rect(WORLD, fx - size / 2 + 0.08, fx + size / 2 - 0.08, fz - size / 2 + 0.08, fz + size / 2 - 0.08, ground + height)]);
      }
      feet.push([+fx.toFixed(3), ground, +fz.toFixed(3)]);
    };
    xs.forEach((x, i) => zs.forEach((z, j) => {
      const sx = xs.length > 1 ? (i === 0 ? -1 : i === xs.length - 1 ? 1 : 0) : 0, sz = zs.length > 1 ? (j === 0 ? -1 : j === zs.length - 1 ? 1 : 0) : 0;
      if (kind === 'aframe') { leg(x, z, x - spread, z + sz * splay); leg(x, z, x + spread, z + sz * splay); }
      else leg(x, z, x + sx * splay, z + sz * splay);
    }));
    emit(m.group, `${m.name}_Legs`, acc, 'legs');
    return feet;
  }

  // ---- foundation: the ground slab a mass (or its legs) stands on.
  // opts: out (how far it runs past the mass's footprint), ground, thickness (above the ground), chamfer, role,
  // region (as for legs). Returns the slab as a mass.
  function foundation(m, opts = {}) {
    const { out = 1.0, ground = 0, thickness = 0.35, chamfer = 0.1, role = 'concrete_dark', region = m.box } = opts;
    return mass(`${m.name}Foundation`, { x0: region.x0 - out, x1: region.x1 + out, z0: region.z0 - out, z1: region.z1 + out, y0: ground - 0.6, y1: ground + thickness },
      { chamfer, corner: m.corner, role, floor: ground, parent: m.group });
  }

  // ---- cantilever: a tier reaching out from a wall past the mass's base, with a haunched, ribbed underside.
  // opts: reach, from and to (its bottom and top on the wall; default the upper third), at and width (along the wall;
  // default the whole wall), haunch (how much deeper it is at the wall than at its edge),
  // soffit 'ribs' | 'none', pitch, rib { width, drop }, struts (a count of splayed struts from the wall's foot up to
  // its front edge) with strut { section }, role. Returns the tier as a mass: it takes faces, openings and light strips.
  function cantilever(f, opts = {}) {
    const { reach = 3, haunch = 0.8, soffit = 'ribs', pitch = 1.6, rib = {}, struts = 0, strut: so = {}, role = 'concrete' } = opts;
    const to = opts.to ?? f.height, from = opts.from ?? f.height * 0.66, width = opts.width ?? f.width, u = opts.at ?? 0;
    const u0 = u - width / 2, u1 = u + width / 2, name = `${f.mass.name}_${f.side}_Tier${seq(`${f.mass.name}_${f.side}_Tier`)}`, acc = gather();
    if (u0 < -f.width / 2 - 1e-6 || u1 > f.width / 2 + 1e-6 || to > f.height + 1e-6 || from - haunch < 0) fail(`cantilever runs off the ${f.side} wall of ${f.mass.name}`);
    prism(acc, role, f, u0, u1, [[-0.05, from - haunch], [reach, from], [reach, to], [-0.05, to]]);
    if (soffit === 'ribs') {
      const { width: rw = 0.35, drop = 0.5 } = rib, n = Math.max(2, Math.round((width - rw) / pitch) + 1);
      for (const ru of span(u0 + rw / 2, u1 - rw / 2, n)) {
        prism(acc, role, f, ru - rw / 2, ru + rw / 2, [[-0.05, from - haunch - drop], [reach - 0.1, from - 0.12], [reach - 0.1, from + 0.05], [-0.05, from + 0.05]]);
      }
    }
    if (struts > 0) {
      const { section = 0.5 } = so;
      for (const su of span(u0 + section, u1 - section, struts)) bar(acc, role, P(f, su, f.base + 0.1, 0.1), P(f, su, from - 0.05, reach * 0.85), section);
    }
    const g = group(name, f.mass.group);
    emit(g, name, acc, 'cantilever');
    const c = [P(f, u0, from, 0), P(f, u1, to, reach)];
    const b = { x0: Math.min(c[0][0], c[1][0]), x1: Math.max(c[0][0], c[1][0]), z0: Math.min(c[0][2], c[1][2]), z1: Math.max(c[0][2], c[1][2]), y0: c[0][1], y1: c[1][1] };
    return { name, box: b, floor: b.y0, base: 0, plinthOut: 0, corner: 0, group: g, faces: {} };
  }

  // ---- latticeMast: a tapered steel lattice mast on a pad.
  // at [x, y, z] (its foot's centre). opts: height, base and top (its widths), bays, chord and brace (member sizes),
  // pad { size, height } or false, role. Returns the point at its head.
  function latticeMast(name, at, opts = {}) {
    const { height = 12, base = 1.6, top = 0.5, bays = 8, chord = 0.12, brace = 0.07, pad = {}, role = 'infra_metal' } = opts;
    const acc = gather(), [x, y, z] = at;
    const corner = (k, lvl) => { const hw = (base + (top - base) * lvl / bays) / 2, yy = y + height * lvl / bays; return [x + (k === 0 || k === 3 ? -hw : hw), yy, z + (k < 2 ? -hw : hw)]; };
    for (let k = 0; k < 4; k++) bar(acc, role, corner(k, 0), corner(k, bays), chord);
    for (let lvl = 0; lvl < bays; lvl++) {
      for (let k = 0; k < 4; k++) {
        const k1 = (k + 1) % 4;
        bar(acc, role, corner(k, lvl + 1), corner(k1, lvl + 1), brace);
        bar(acc, role, (lvl + k) % 2 ? corner(k, lvl) : corner(k1, lvl), (lvl + k) % 2 ? corner(k1, lvl + 1) : corner(k, lvl + 1), brace);
      }
    }
    if (pad) {
      const { size = base * 1.5, height: ph = 0.4, role: prole = 'concrete' } = pad;
      box(acc, prole, WORLD, x - size / 2, x + size / 2, y - 0.3, y + ph, z - size / 2, z + size / 2);
    }
    emit(group(name), name, acc, 'latticeMast');
    return [x, y + height, z];
  }

  // ---- gantry: a steel truss beam on a splayed trestle at each end.
  // a and b: the ground points under its ends. opts: height (to the beam's top), depth (the truss's),
  // stance (a trestle's width at the ground, across the beam), bays, chord and brace (member sizes), pads, role.
  function gantry(name, a, b, opts = {}) {
    const { height = 6, depth = 1.0, stance = 3.0, bays = 6, chord = 0.16, brace = 0.09, pads = true, role = 'infra_metal' } = opts;
    const acc = gather(), t = norm([b[0] - a[0], 0, b[2] - a[2]]), side = [t[2], 0, -t[0]];
    const up = (p, h) => [p[0], p[1] + h, p[2]], off = (p, s) => [p[0] + side[0] * s, p[1], p[2] + side[2] * s];
    for (const end of [a, b]) {
      for (const s of [-stance / 2, stance / 2]) {
        const foot = off(end, s);
        bar(acc, role, foot, up(end, height - depth / 2), chord);
        if (pads) box(acc, 'concrete', WORLD, foot[0] - 0.4, foot[0] + 0.4, foot[1] - 0.3, foot[1] + 0.3, foot[2] - 0.4, foot[2] + 0.4);
      }
      bar(acc, role, off(up(end, height * 0.45), -stance * 0.275), off(up(end, height * 0.45), stance * 0.275), brace);
    }
    bar(acc, role, up(a, height), up(b, height), chord);
    bar(acc, role, up(a, height - depth), up(b, height - depth), chord);
    for (let i = 0; i <= bays; i++) {
      const p = lerp(a, b, i / bays);
      bar(acc, role, up(p, height - depth), up(p, height), brace);
      if (i < bays) bar(acc, role, up(p, i % 2 ? height : height - depth), up(lerp(a, b, (i + 1) / bays), i % 2 ? height - depth : height), brace);
    }
    emit(group(name), name, acc, 'gantry');
  }

  // ================= Places for other assets =================
  // ---- tunnelPort: where a tunnel joins a wall: a heavy concrete portal, blanked until a tunnel is fitted, and the
  // socket `Socket_tunnel_<id>`. Tunnel segments are their own scenes. opts: id, at [u, sill], size [w, h], live.
  function tunnelPort(f, opts = {}) {
    return opening(f, { kind: 'tunnel', size: [2.4, 2.4], frame: 0.3, proud: 0.35, bolts: false, ...opts });
  }

  // ---- mount: a socket on a wall and nothing else: the place for an existing part or scene (a readout housing, a
  // service hatch, a docking collar). opts: kind, id, at [u, v of the centre], size [w, h], clear (keep ribs off it,
  // default true). `Socket_<kind>_<id>`.
  function mount(f, opts = {}) {
    const { kind = fail('mount: give a kind'), id = fail('mount: give an id'), at, size = [0.6, 0.6], clear = true } = opts;
    if (clear) f.openings.push({ id, u0: at[0] - size[0] / 2, u1: at[0] + size[0] / 2, v0: at[1] - size[1] / 2, v1: at[1] + size[1] / 2 });
    return addSocket(f, kind, id, at[0], at[1], size, true);
  }

  // ---- ladder: the place for a ladder on a wall, without building it. The ladder is one shared asset (its rung
  // spacing, collision and the climb animation belong together); the scene that uses this model fits it here.
  // opts: id, at [u, v of its foot], to (v of its head; default the wall's top), width. Ribs keep clear of it.
  // `Socket_ladder_<id>` at its foot on the wall, +Z out of the wall, with its rise recorded.
  function ladder(f, opts = {}) {
    // The shared ladder asset (assets/models/facility_parts/ladder) is 0.4 m wide with a rung every 0.3 m, so the
    // rise is taken to the nearest whole number of rungs and the socket records the count.
    const PITCH = 0.3;
    const { id = fail('ladder: give an id'), at, width = 0.4 } = opts, want = opts.to ?? f.height;
    if (want <= at[1]) fail(`ladder '${id}': its head is not above its foot`);
    const rungs = Math.max(2, Math.round((want - at[1]) / PITCH)), to = at[1] + rungs * PITCH;
    f.openings.push({ id, u0: at[0] - width / 2 - 0.1, u1: at[0] + width / 2 + 0.1, v0: at[1], v1: to });
    const socket = addSocket(f, 'ladder', id, at[0], at[1], [width, +(to - at[1]).toFixed(3)], true);
    socket.rise = socket.size[1];
    socket.rungs = rungs;
    return socket;
  }

  // ---- envelope: the room a mass has inside, one box per level, for fitting layouts. Recorded, not built.
  // opts: levels (a count), wall and slab (thicknesses kept clear of the outside), from (the lowest floor's height;
  // default the mass's floor). Returns the boxes.
  function envelope(m, opts = {}) {
    const { levels = 1, wall = 0.5, slab = 0.35 } = opts, b = m.box, from = opts.from ?? m.floor, h = (b.y1 - from) / levels;
    const out = [];
    for (let k = 0; k < levels; k++) {
      const e = { mass: m.name, level: k, x0: b.x0 + wall, x1: b.x1 - wall, z0: b.z0 + wall, z1: b.z1 - wall, y0: +(from + k * h + slab).toFixed(3), y1: +(from + (k + 1) * h - (k === levels - 1 ? slab : 0)).toFixed(3) };
      if (e.x1 <= e.x0 || e.z1 <= e.z0 || e.y1 <= e.y0) fail(`envelope: ${m.name} has no room inside at level ${k}`);
      envelopes.push(e);
      out.push(e);
    }
    return out;
  }

  // ---- anchor: a socket that is not on a wall: where an existing part stands (a marker mast on a roof, a lamp post).
  // `Socket_<kind>_<id>` at the point, +Y up and +Z toward `facing` (a side name, default south).
  function anchor(kind, id, at, opts = {}) {
    const n = SIDES[opts.facing ?? 'south'] ?? fail(`anchor: facing '${opts.facing}' is not a side`);
    const f = { o: [at[0], at[1], at[2]], a: [n[2], 0, -n[0]], n, side: 'free', mass: { name: opts.on ?? 'site', group: opts.parent ?? root } };
    return addSocket(f, kind, id, 0, 0, opts.size ?? null, true);
  }

  // ---- report: triangle counts by call, any ribs left out for openings, and the sockets, on the root node's
  // `userData.kit`, which the GLB carries as `extras` (`sockets.mjs` prints it).
  function report() {
    const by = {};
    for (const s of stats) by[s.call] = (by[s.call] ?? 0) + s.tris;
    root.userData.kit = { tris: { total: stats.reduce((t, x) => t + x.tris, 0), ...by }, ribsLeftOut: skipped, sockets, envelopes };
    return { stats, sockets };
  }

  return { mass, face, bays, ribs, roofSlab, opening, lightStrip, drum, ribsAround, band, lampBand, gland, pipePort, pipeRun, strut, grille, legs, foundation, cantilever, latticeMast, gantry, tunnelPort, mount, ladder, envelope, anchor, report, mat, group };
}
