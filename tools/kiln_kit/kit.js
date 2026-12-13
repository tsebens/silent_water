// Structure dressing kit (#2377): helper calls ("endpoints") for building structure models in kiln quickly and
// alike. A kiln program is one script with nothing to import, so `build.py` puts this file in front of a structure's
// program; the program calls `structureKit(root)` and builds with what it returns.
//
// Rules every endpoint keeps:
// - The game's site frame: metres, x east, y up from the seabed (y = 0), the front toward -z.
// - A material is named by its palette role (`concrete`, `trim_black`, ...); the colours here are for kiln's
//   preview only. The game puts its own material on each name.
// - Part names are stable: the name given, with a suffix where an endpoint makes several parts.
// - A socket (where the game places a part: a hatch, a readout, a gland) is an empty node `Joint_Socket_<name>` whose
//   extras carry its kind, size and outward normal; `build.py` writes them to `<name>.sockets.json`.
//
// A wall is named by the way it faces: 'south' (-z, the front), 'north' (+z), 'east' (+x), 'west' (-x). A position
// along a wall is the site coordinate that runs along it (x on south and north, z on east and west), so numbers come
// straight from a site program.

const KIT_PREVIEW = {
  concrete: [0x7d8286, 0.92, 0.0], concrete_dark: [0x62676b, 0.92, 0.0], concrete_light: [0x8f9498, 0.9, 0.0],
  trim_black: [0x1d2023, 0.7, 0.3], infra_metal: [0x3f4448, 0.6, 0.5], infra_metal_light: [0x6a7075, 0.6, 0.5],
  pipe_metal: [0x2c3033, 0.7, 0.4], hazard_stripe: [0xd9a21a, 0.7, 0.0],
};
const KIT_LAMPS = { infra_lamp_amber: 0xf2a21f, infra_lamp_red: 0xd0302a, infra_lamp_yellow: 0xf0d060 };
const KIT_SIDES = {
  south: { along: 'x', sign: -1 }, north: { along: 'x', sign: 1 },
  east: { along: 'z', sign: 1 }, west: { along: 'z', sign: -1 },
};

function structureKit(root) {
  const mats = {};
  // The preview material for a palette role, made once.
  const mat = role => {
    if (!mats[role]) {
      if (KIT_LAMPS[role] !== undefined) {
        mats[role] = gameMaterial(KIT_LAMPS[role], { emissive: KIT_LAMPS[role], emissiveIntensity: 2.0, name: role });
      } else {
        const p = KIT_PREVIEW[role] || [0x808080, 0.8, 0.0];
        mats[role] = gameMaterial(p[0], { roughness: p[1], metalness: p[2], name: role });
      }
    }
    return mats[role];
  };

  // A closed prism: the polygon `poly` ([p, q] pairs) swept from a0 to a1 along `axis`. The polygon's plane is
  // (x, y) for axis z, (z, y) for axis x and (x, z) for axis y. It may be concave; faces come out flat-shaded.
  const prismGeo = (poly, axis, a0, a1) => {
    let pts = poly.map(p => [p[0], p[1]]);
    let area = 0;
    for (let i = 0; i < pts.length; i++) {
      const a = pts[i], b = pts[(i + 1) % pts.length];
      area += a[0] * b[1] - b[0] * a[1];
    }
    if (area < 0) pts.reverse();            // counterclockwise in (p, q)
    if (axis !== 'z') pts.reverse();        // p x q points along -axis for x and y, so turn it over
    const P = (p, a) => axis === 'z' ? [p[0], p[1], a] : axis === 'x' ? [a, p[1], p[0]] : [p[0], a, p[1]];
    const pos = [];
    const tri = (a, b, c) => pos.push(...a, ...b, ...c);
    const n = pts.length;
    for (let i = 0; i < n; i++) {
      const a = pts[i], b = pts[(i + 1) % n];
      tri(P(a, a0), P(b, a0), P(b, a1));
      tri(P(a, a0), P(b, a1), P(a, a1));
    }
    // The triangulation's triangles turn one way whatever way the outline runs; turn each to run as the outline does.
    const turn = (a, b, c) => (b[0] - a[0]) * (c[1] - a[1]) - (c[0] - a[0]) * (b[1] - a[1]);
    const way = axis === 'z' ? 1 : -1;
    const faces = THREE.ShapeUtils.triangulateShape(pts.map(p => new THREE.Vector2(p[0], p[1])), [])
      .map(f => turn(pts[f[0]], pts[f[1]], pts[f[2]]) * way < 0 ? [f[0], f[2], f[1]] : f);
    for (const f of faces) {
      tri(P(pts[f[0]], a1), P(pts[f[1]], a1), P(pts[f[2]], a1));
      tri(P(pts[f[2]], a0), P(pts[f[1]], a0), P(pts[f[0]], a0));
    }
    return meshGeo({ positions: pos });
  };
  const part = (name, geo, role, parent) => createPart(name, geo, mat(role), { parent: parent || root });
  // A box by its site extents.
  const block = (name, x, y, z, role, parent) =>
    createPart(name, boxGeo(x[1] - x[0], y[1] - y[0], z[1] - z[0]), mat(role),
      { position: [(x[0] + x[1]) / 2, (y[0] + y[1]) / 2, (z[0] + z[1]) / 2], parent: parent || root });

  const TAN_HALF = Math.tan(Math.PI / 8);   // how far a 45 degree corner moves when its faces are offset by 1

  // ---- mass: a structure's body, a box by its site extents. `chamfer: { across: 'x' | 'z', size }` cuts the two top
  // edges that run across that axis at 45 degrees (across 'x': the east and west top edges). Returns the mass, which
  // `face` and `ribsAround` read.
  const mass = (name, ext, opts = {}) => {
    const role = opts.role || 'concrete';
    const M = { name, x: ext.x.slice(), y: ext.y.slice(), z: ext.z.slice(), chamfer: opts.chamfer || null, parent: opts.parent || root };
    if (!M.chamfer) {
      M.part = block(name, M.x, M.y, M.z, role, M.parent);
    } else {
      const c = M.chamfer.size, a = M.chamfer.across === 'x' ? M.x : M.z, run = M.chamfer.across === 'x' ? M.z : M.x;
      const poly = [[a[0], M.y[0]], [a[1], M.y[0]], [a[1], M.y[1] - c], [a[1] - c, M.y[1]], [a[0] + c, M.y[1]], [a[0], M.y[1] - c]];
      M.part = part(name, prismGeo(poly, M.chamfer.across === 'x' ? 'z' : 'x', run[0], run[1]), role, M.parent);
    }
    return M;
  };

  // ---- face: the frame of one wall of a mass. `at(u, y, out)` is the site point `out` metres off the wall at
  // position u along it; `slab` is a box on the wall by its extents along it, in height and off it.
  const face = (M, side) => {
    const s = KIT_SIDES[side];
    const wall = s.along === 'x' ? (s.sign < 0 ? M.z[0] : M.z[1]) : (s.sign < 0 ? M.x[0] : M.x[1]);
    const span = s.along === 'x' ? M.x : M.z;
    // The wall is square up to where a chamfer starts, if the chamfer cuts this wall's top edge.
    const cut = M.chamfer && ((M.chamfer.across === 'x') === (s.along === 'z')) ? M.chamfer.size : 0;
    const F = {
      mass: M, side, along: s.along, sign: s.sign, wall, u: span.slice(), y: [Math.max(M.y[0], 0), M.y[1] - cut],
      normal: s.along === 'x' ? [0, 0, s.sign] : [s.sign, 0, 0],
      off: out => wall + s.sign * out,
      at: (u, y, out = 0) => s.along === 'x' ? [u, y, wall + s.sign * out] : [wall + s.sign * out, y, u],
    };
    F.slab = (name, u, y, out, role, parent) => {
      const o = [F.off(out[0]), F.off(out[1])].sort((a, b) => a - b);
      return s.along === 'x' ? block(name, u, y, o, role, parent || M.parent) : block(name, o, y, u, role, parent || M.parent);
    };
    return F;
  };

  // ---- ribs: vertical ribs (pilasters) on a wall, at the positions `at` along it. Each is `w` wide and stands
  // `proud` of the wall from y[0] to y[1]; `foot: { h, flare }` gives each a foot that widens toward the ground.
  const ribs = (F, opts) => {
    const w = opts.w || 0.26, proud = opts.proud || 0.1, y = opts.y || F.y, role = opts.role || 'concrete_dark';
    const name = opts.name || `Rib_${F.side}`;
    opts.at.forEach((u, i) => {
      F.slab(`${name}_${i}`, [u - w / 2, u + w / 2], y, [0, proud], role);
      if (opts.foot) {
        const h = opts.foot.h, fl = opts.foot.flare;
        const poly = [[F.off(0), y[0]], [F.off(proud + fl), y[0]], [F.off(proud), y[0] + h], [F.off(0), y[0] + h]];
        // The foot's profile is in the plane square to the wall, swept along it. On an x-running wall that plane
        // is (z, y), prismGeo's own for axis x; on a z-running wall it is (x, y), its own for axis z.
        part(`${name}_${i}_Foot`, prismGeo(poly, F.along, u - w / 2 - fl, u + w / 2 + fl), role, F.mass.parent);
      }
    });
  };

  // ---- ribsAround: portal ribs that wrap a mass: up one wall, over the roof and down the other, following a
  // chamfered shoulder. `across` is the axis the rib spans ('x': up the west wall, over, down the east); `at` are its
  // positions along the other axis. Each is `w` wide and stands `proud` of the mass, from y0 up.
  const ribsAround = (M, opts) => {
    const across = opts.across || 'x', w = opts.w || 0.26, d = opts.proud || 0.1, y0 = opts.y0 === undefined ? 0 : opts.y0;
    const role = opts.role || 'concrete_dark', name = opts.name || 'Frame';
    const a = across === 'x' ? M.x : M.z, top = M.y[1];
    const c = M.chamfer && M.chamfer.across === across ? M.chamfer.size : 0;
    const k = d * TAN_HALF;
    const outer = c > 0
      ? [[a[1] + d, y0], [a[1] + d, top - c + k], [a[1] - c + k, top + d], [a[0] + c - k, top + d], [a[0] - d, top - c + k], [a[0] - d, y0]]
      : [[a[1] + d, y0], [a[1] + d, top + d], [a[0] - d, top + d], [a[0] - d, y0]];
    const inner = c > 0
      ? [[a[0], y0], [a[0], top - c], [a[0] + c, top], [a[1] - c, top], [a[1], top - c], [a[1], y0]]
      : [[a[0], y0], [a[0], top], [a[1], top], [a[1], y0]];
    opts.at.forEach((v, i) =>
      part(`${name}_${i}`, prismGeo(outer.concat(inner), across === 'x' ? 'z' : 'x', v - w / 2, v + w / 2), role, M.parent));
  };

  // ---- roofSlab: a slab on top of a mass, overhanging every wall by `overhang`, `t` thick, with an optional
  // fascia band round its edge (`fascia: { h, proud }`).
  const roofSlab = (M, opts = {}) => {
    const o = opts.overhang === undefined ? 0.3 : opts.overhang, t = opts.t || 0.25, name = opts.name || 'RoofSlab';
    const x = [M.x[0] - o, M.x[1] + o], z = [M.z[0] - o, M.z[1] + o], y = [M.y[1], M.y[1] + t];
    block(name, x, y, z, opts.role || 'concrete', M.parent);
    if (opts.fascia) {
      const f = opts.fascia, ym = (y[0] + y[1]) / 2;
      block(`${name}_Fascia`, [x[0] - f.proud, x[1] + f.proud], [ym - f.h / 2, ym + f.h / 2], [z[0] - f.proud, z[1] + f.proud],
        opts.fasciaRole || 'concrete_dark', M.parent);
    }
    return { x, y, z };
  };

  const sockets = [];
  // Record a socket: where the game places a part. `at` is its centre on the wall, `size` its [w, h].
  const socket = (name, kind, at, normal, size) => {
    const p = createPivot(`Socket_${name}`, at, root);
    p.userData = { kit_socket: { name, kind, normal, size } };
    sockets.push(name);
    return p;
  };

  // ---- opening: a framed opening on a wall for a part the game places (a hatch, a readout, a socket), centred at
  // (u, y), `w` by `h`. It builds jambs and a sill `frame` wide standing `proud` of the wall, and a lintel; with
  // `hood: { proud, h }` the lintel is a deeper hood. `backing` puts a dark plate on the wall behind the part. It
  // records a socket and returns the opening's extents, which `lightStrip` can sit on.
  const opening = (F, opts) => {
    const { name, u, y, w, h } = opts;
    const fr = opts.frame === undefined ? 0.1 : opts.frame, proud = opts.proud === undefined ? 0.08 : opts.proud;
    const role = opts.role || 'concrete_dark';
    const u0 = u - w / 2, u1 = u + w / 2, y0 = y - h / 2, y1 = y + h / 2;
    const hood = opts.hood || { proud, h: fr };
    if (opts.backing !== false) F.slab(`${name}_Backing`, [u0, u1], [y0, y1], [0, 0.006], opts.backing || 'trim_black');
    F.slab(`${name}_JambA`, [u0 - fr, u0], [y0, y1], [0, proud], role);
    F.slab(`${name}_JambB`, [u1, u1 + fr], [y0, y1], [0, proud], role);
    if (opts.sill !== false) F.slab(`${name}_Sill`, [u0 - fr, u1 + fr], [y0 - fr, y0], [0, proud], role);
    F.slab(`${name}_Hood`, [u0 - fr, u1 + fr], [y1, y1 + hood.h], [0, hood.proud], role);
    socket(name, opts.kind || 'opening', F.at(u, y, 0), F.normal, [w, h]);
    return { u: [u0 - fr, u1 + fr], y: [y0 - (opts.sill !== false ? fr : 0), y1 + hood.h], hood, face: F };
  };

  // ---- lightStrip: a lamp bar on a wall, `w` wide and `h` high about (u, y), standing out[0]..out[1] off the wall.
  const lightStrip = (F, opts) =>
    F.slab(opts.name, [opts.u - opts.w / 2, opts.u + opts.w / 2], [opts.y - (opts.h || 0.05) / 2, opts.y + (opts.h || 0.05) / 2],
      opts.out || [0, 0.03], opts.role || 'infra_lamp_amber');

  // ---- hazard: a hazard-striped plate on a wall, by its extents along the wall and in height.
  const hazard = (F, opts) => F.slab(opts.name, opts.u, opts.y, [0, opts.proud || 0.008], 'hazard_stripe');

  return { mat, prismGeo, part, block, mass, face, ribs, ribsAround, roofSlab, socket, opening, lightStrip, hazard, sockets };
}
