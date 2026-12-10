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
//   kit.report();
function structureKit(root, roles = KIT_ROLES) {
  const SIDES = { south: [0, 0, -1], north: [0, 0, 1], east: [1, 0, 0], west: [-1, 0, 0] };
  const WORLD = { o: [0, 0, 0], a: [1, 0, 0], n: [0, 0, 1] };
  const mats = {};
  const stats = [];
  const sockets = [];
  const skipped = [];      // ribs left out because an opening was in the way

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
  function tri(acc, role, p, q, r, out) {
    const nrm = cross(sub(q, p), sub(r, p));
    if (dot(nrm, nrm) < 1e-14) return;
    const flip = dot(nrm, out) < 0;
    (acc[role] ??= []).push(...p, ...(flip ? r : q), ...(flip ? q : r));
  }
  // A closed solid through rings of equal point count (each ring convex and planar). Faces are turned outward from
  // the line through the rings' centres, so the rings' winding does not matter.
  function loft(acc, role, rings) {
    const cs = rings.map(mean);
    for (let i = 0; i + 1 < rings.length; i++) {
      const A = rings[i], B = rings[i + 1], mid = mean([cs[i], cs[i + 1]]), n = A.length;
      for (let k = 0; k < n; k++) {
        const a0 = A[k], a1 = A[(k + 1) % n], b0 = B[k], b1 = B[(k + 1) % n];
        const out = sub(mean([a0, a1, b0, b1]), mid);
        tri(acc, role, a0, a1, b1, out);
        tri(acc, role, a0, b1, b0, out);
      }
    }
    const last = rings.length - 1;
    for (const [ring, c, out] of [[rings[0], cs[0], sub(cs[0], cs[1])], [rings[last], cs[last], sub(cs[last], cs[last - 1])]]) {
      for (let k = 0; k < ring.length; k++) tri(acc, role, c, ring[k], ring[(k + 1) % ring.length], out);
    }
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

  function ribPositions(f, opts) {
    const { pitch, count, width = 0.6, ends = true } = opts;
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

  // ---- ribs: pilasters or fins along a wall. Give `pitch` (a target spacing, m) or `count`.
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
      const h = width / 2, rings = [];
      if (foot) {
        rings.push(rect(f, u - h - foot.flare, u + h + foot.flare, -0.05, depth + foot.flare, from));
        rings.push(rect(f, u - h, u + h, -0.05, depth, from + foot.height));
      } else rings.push(rect(f, u - h, u + h, -0.05, depth, from));
      if (slope > 0) {
        rings.push(rect(f, u - h, u + h, -0.05, depth, to - slope));
        rings.push(rect(f, u - h, u + h, -0.05, 0.02, to));
      } else rings.push(rect(f, u - h, u + h, -0.05, depth, to));
      loft(acc, role, rings);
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

  // ---- opening: a framed opening on a wall, and its socket. The wall is not cut: the leaf sits in a proud frame.
  // opts: id, kind 'hatch' | 'door' | 'window' | 'panel', at [u of the centre, v of the sill], size [w, h],
  // frame (border width), proud (frame depth), bolts (default true for a hatch or panel),
  // hood true | { out, height } , lamp true | role, hazard (a striped sill), live (false blanks it with a concrete plate).
  // Adds a node `Socket_<kind>_<id>` at the opening's centre on the wall: +Z out of the wall, +Y up.
  function opening(f, opts = {}) {
    const { id = fail('opening: give an id'), kind = 'hatch', at, size, frame = 0.16, proud = 0.12, hazard = false, live = true } = opts;
    const bolts = opts.bolts ?? (kind === 'hatch' || kind === 'panel');
    const [u, sill] = at, [w, h] = size, name = `${f.mass.name}_${f.side}_${id}`, acc = gather();
    const u0 = u - w / 2, u1 = u + w / 2, v0 = sill, v1 = sill + h, fr = frame;
    if (u0 - fr < -f.width / 2 || u1 + fr > f.width / 2 || v1 + fr > f.height) fail(`opening '${id}' runs off the ${f.side} wall of ${f.mass.name}`);
    const leaf = !live ? 'concrete_dark' : kind === 'window' ? 'glass' : 'infra_metal';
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

    const node = new THREE.Object3D();
    node.name = `Socket_${kind}_${id}`;
    const p = P(f, u, (v0 + v1) / 2, 0);
    node.position.set(p[0], p[1], p[2]);
    node.quaternion.setFromRotationMatrix(new THREE.Matrix4().makeBasis(new THREE.Vector3(...f.a), new THREE.Vector3(0, 1, 0), new THREE.Vector3(...f.n)));
    f.mass.group.add(node);
    const socket = { name: node.name, id, kind, live, mass: f.mass.name, side: f.side, position: p.map((x) => +x.toFixed(4)), normal: f.n, size: [w, h] };
    sockets.push(socket);
    return socket;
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
    stats.strips = (stats.strips ?? 0) + 1;
    emit(f.mass.group, `${f.mass.name}_${f.side}_Light${stats.strips}`, acc, 'lightStrip');
  }

  // ---- report: triangle counts by call, any ribs left out for openings, and the sockets, on the root node's
  // `userData.kit`, which the GLB carries as `extras` (`sockets.mjs` prints it).
  function report() {
    const by = {};
    for (const s of stats) by[s.call] = (by[s.call] ?? 0) + s.tris;
    root.userData.kit = { tris: { total: stats.reduce((t, x) => t + x.tris, 0), ...by }, ribsLeftOut: skipped, sockets };
    return { stats, sockets };
  }

  return { mass, face, bays, ribs, roofSlab, opening, lightStrip, report, mat, group };
}
