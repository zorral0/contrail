"""Turns FlightGear aircraft (AC3D models and painted liveries) into the small meshes and textures Contrail loads.

    python3 tools/make_planes.py <folder holding the downloaded projects> <output folder>

Projects that aren't in the folder are left out, and what they made before stays as it is.

Mesh file: "CTM1", group count, then per group: slot byte, RGBA floats, vertex count, index count,
vertices (position 3f, normal 3f, uv 2f), indices (u32). All little endian.
"""
import sys, os, re, math, struct, json, subprocess
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from ac3d import parse
SRC, OUT = sys.argv[1:3]; os.makedirs(OUT, exist_ok=True)
A, B, C, D = [os.path.join(SRC, x, 'Models') for x in ('legoboyvdlp_A320-family', 'IskenderWang_787-family', 'YV3399_737-800YV', 'GodBoyBr_CSeries')]
SLOT = {'body': 0, 'engine': 1, 'plain': 2, 'glass': 3, 'fan': 4, 'wing': 5}
# Engine cores and closed doors share names with parts that stay out, so they are let back in by name.
keep = re.compile(r'^Engine\w+[LR]\.Inner$|^MLGGearDoor[LR]$|^NLGForewardDoor[LR]$|^RatDoor[LR]$|fairing$|gearibdoor$')
gear = r'gear|wheel|NLG|MLG|Tires|Bearing|mgl|axle|strut|toggle|shield|Placards|\.Inner$|Actuator|ULD|Rat|SideStay|NurbsPath|interior|windows?\.int|LockStay|LandL|hlink|lhmgdouter|lhgdmid|Group20|vstable$|Circle|ngww|lhww|rhww'
# name -> (files, parts to leave out, texture name -> slot)
MODELS = {
  'a320': ([f'{A}/Fuselage/res/A320-216.ac', f'{A}/Fuselage/res/CFM56.ac'], gear + r'|Sharklet|sharklet|Static-El', {'Fuse-Main.png': 'body', 'engine-CFM56.png': 'engine'}),
  'a320neo': ([f'{A}/Fuselage/res/A320-216.ac', f'{A}/Fuselage/res/CFMLEAP1A.ac'], gear + r'|WingtipFence|^navglass$|Static-El', {'Fuse-Main.png': 'body', 'engine-leap1a.png': 'engine'}),
  'a320pw': ([f'{A}/Fuselage/res/A320-216.ac', f'{A}/Fuselage/res/PW1100G.ac'], gear + r'|WingtipFence|^navglass$|Static-El', {'Fuse-Main.png': 'body', 'engine-pwpp.png': 'engine'}),
  'b738': ([f'{C}/{x}.ac' for x in ('737-800', 'LWing', 'RWing', 'HorzStab', 'VertStab', 'winglet2')], gear + r'|oorr?h|cargodoor$', {'737-800.png': 'body', 'newwings.png': 'wing', 'HorzStab.png': 'wing', 'Fairing.png': 'wing', 'fans-spiral.png': 'fan'}),
  'bcs3': ([f'{D}/CS300.ac'], gear, {'cs300.png': 'body', 'engines.png': 'engine'}),
  'bcs1': ([f'{D}/CS100.ac'], gear, {'cs100.png': 'body', 'engines.png': 'engine'}),
}
for n, e in (('8', 'GEnx'), ('9', 'GEnx'), ('10', 'GEnx'), ('8', 'Trent1000'), ('9', 'Trent1000'), ('10', 'Trent1000')):
  MODELS[f'b78{n[0] if n != "10" else "x"}{"g" if e == "GEnx" else "t"}'] = ([f'{B}/787-{n}.ac', f'{B}/{e}.ac'],
    gear + r'|fans$|lhfan$|rhfan$|inside|ring$|reversergrid|windows-bright|landlt|lltcover|lights?\b|beacon|turnoff|wiper|_$|tlight|navlite', {'787-8.png': 'body', '787-9.png': 'body', '787-10.png': 'body', 'GEnx.png': 'engine', 'Trent1000.png': 'engine', 'landing-gears.png': None, 'wings.png': 'wing', 'Window.png': 'glass', 'windows-dim.png': 'glass'})

# The Embraer, Dash 8 and A330 projects.
E, F, G = os.path.join(SRC, 'YV3399_E-jet-family-YV', 'Models'), os.path.join(SRC, 'toczler_fg-aircraft-dhc8', 'DHC-8', 'Models'), os.path.join(SRC, 'JMaverick16_Airbus_A330', 'Models')
for n in ('170', '175', '190', '195'):
  MODELS['e' + n] = ([f'{E}/erj{n}.ac'], r'^gear\.|^tire|beacon|strobe|light|\.in$|^box(\.00[12])?$|^geardoor\.b|disc', {'blank.png': 'body', 'blank175.png': 'body', 'blank190.png': 'body', 'blank195.png': 'body', 'embraerhouse.png': 'body', 'wing.png': 'wing', 'door.png': 'body'})
for n, t in (('d', 'dhc-8-400.png'), ('c', 'dhc-8-300.png')):
  MODELS['dh8' + n] = ([f'{F}/DH8{n.upper()}.ac'], r'^[Ww]heel|^gear[A-Z]|propdisc|LightGlass|\.int$|^stairs', {t: 'body', 'common.png': 'fan', 'propdisc.png': None})
for n in ('2', '3'):
  for k, e in (('r', 'trent772b-60'), ('g', 'cf6-80e1'), ('p', 'pw4000')):
    MODELS[f'a33{n}{k}'] = ([f'{G}/a330-{n}00-main.ac', f'{G}/{e}.ac'], r'open|slide|beacon|strobe|light|landing-|^sphere$|hyd|\.in$', {**{f'{x}_blank.png': 'body' for x in ('203', '223', '243', '303', '323', '343')},
      'landing-gears.png': None, 'windshield_pane.png': 'glass', 'windshield.png': 'body', 'wings_main.png': 'wing', 'wings_tail.png': 'wing', 'ge_extra.png': 'wing', 'pw_extra.png': 'wing', 'ge_fan.png': 'fan', 'pw_fan.png': 'fan', 'rr_fan.png': 'fan', 'pw_inside.png': 'fan'})

P = os.path.join(SRC, 'painted')  # made by paint_liveries.swift
MODELS['e295'] = ([f'{E}/erj195.ac', f'{E}/erj175-e2.ac'], MODELS['e195'][1], {**MODELS['e195'][2], 'cowl': 'engine'})

def windows(mats, objs):
  """Embraer cabin windows come as see-through strips that vanish inside the skin. Cut oval ones, each in a frame, where the strips were."""
  mats += [{'name': 'frame', 'rgb': (0.70, 0.72, 0.75), 'trans': 0}]; spots = {}; keep = []
  for o in objs:
    # Panes sit in one row along the cabin; other tubes share their name.
    if not re.match('cylinder|PassengerWindow|Windscreen', o['name']) or o['tex'] == 'wing.png' or not o['s'] or min(p[1] for p in o['v']) < 0.9 or max(p[1] for p in o['v']) > 1.7: keep.append(o); continue
    if len(o['s']) == 4 and max(p[0] for p in o['v']) < -8: o['name'] = 'window.front'; keep.append(o); continue
    for _, _, refs in o['s']:
      q = [o['v'][r[0]] for r in refs]; x = sum(p[0] for p in q)/len(q); side = 1 if q[0][2] > 0 else -1
      near = next((k for k in spots if k[1] == side and abs(k[0]-x) < 0.36), None) or (x, side); spots.setdefault(near, []).extend(q)
  for name, w, h, lift, mat in (('surround', 0.38, 0.49, 0.03, len(mats)-1), ('window.cabin', 0.26, 0.37, 0.045, 0)):
    o = {'name': name, 'tex': None, 'v': [], 's': [], 'rep': (1, 1), 'off': (0, 0), 'crease': 45}
    for (_, side), q in spots.items():
      x = (min(p[0] for p in q)+max(p[0] for p in q))/2
      ys = sorted((p[1], abs(p[2])) for p in q); y0 = (ys[0][0]+ys[-1][0])/2
      def depth(y):
        for a, b in zip(ys, ys[1:]):
          if a[0] <= y <= b[0] and b[0]-a[0] > 0.01: return a[1]+(b[1]-a[1])*(y-a[0])/(b[0]-a[0])
        a, b = (ys[0], ys[len(ys)//2]) if y < ys[0][0] else (ys[len(ys)//2], ys[-1]); return a[1]+(b[1]-a[1])*(y-a[0])/max(0.01, b[0]-a[0])
      first = len(o['v'])
      for k in range(28):
        t = 2*math.pi*k/28*side; c, s2 = math.cos(t), math.sin(t); f = lambda v: math.copysign(abs(v)**(2/2.4), v)
        y = y0+f(s2)*h/2; o['v'].append((x+f(c)*w/2, y, side*(depth(y)+lift)))
      o['s'].append((0, mat, [(first+k, 0.0, 0.0) for k in range(28)]))
    keep.append(o)
  # The wheels stay out, so their wells need closing: a panel over each, wearing the same paint as the belly around it.
  tire, belly = next((o for o in objs if o['name'] == 'tire.l'), None), next((o for o in objs if o['name'] == 'fuselage'), None)
  if tire and belly:
    a, b = min(p[0] for p in tire['v'])-0.22, max(p[0] for p in tire['v'])+0.17
    edge = [(-0.80, 1.60), (-0.99, 1.565), (-1.13, 1.41), (-1.25, 1.17), (-1.34, 0.89), (-1.415, 0.5), (-1.44, 0.0)]
    o = {**belly, 'name': 'well', 'v': [], 's': []}
    for side in (1, -1):
      for (y0, z0), (y1, z1) in zip(edge, edge[1:]):
        q = [(a, y0, side*z0), (a, y1, side*z1), (b, y1, side*z1), (b, y0, side*z0)]; n = len(o['v']); o['v'] += q
        o['s'].append((0, belly['s'][0][1], [(n+k, 0.0233325*x+0.5066123, 0.0530002*y+0.0969936) for k, (x, y, _) in list(enumerate(q))[::side]]))
    keep.append(o)
  return keep

def cut(o, at):
  """Splits every panel where it crosses x = at, so what's on one side can move without bending the paint on the other."""
  out = []
  for fl, m, refs in o['s']:
    if fl & 15 or len(refs) < 3: out.append((fl, m, refs)); continue
    halves = ([], [])
    for r, n in zip(refs, refs[1:]+refs[:1]):
      p, q = o['v'][r[0]], o['v'][n[0]]; here, there = p[0]-at, q[0]-at
      if here <= 0: halves[0].append(r)
      if here >= 0: halves[1].append(r)
      if here*there < 0:
        k = here/(here-there); o['v'].append(tuple(a+(b-a)*k for a, b in zip(p, q))); v = (len(o['v'])-1, r[1]+(n[1]-r[1])*k, r[2]+(n[2]-r[2])*k); halves[0].append(v); halves[1].append(v)
    out += [(fl, m, h) for h in halves if len(h) > 2]
  o['s'] = out

def longer(x):
  """The E195-E2 is 2.85 m longer than the E195: some ahead of the wing, the rest behind it."""
  a, b = 1.3, 1.55
  return x-a if x < -11.2 else x-a*(-4.2-x)/7 if x < -4.2 else x if x < 1 else x+b*(x-1)/9.9 if x < 10.9 else x+b

def e195e2(path, mats, objs):
  wing = re.compile(r'^(wing|flap|aileron|spoiler|nacelle|reverser|winglet|fan|engine|exhaust|pylon|cylinder\.00[12]$)')
  if path.endswith('erj195.ac'):
    out = [o for o in objs if not wing.match(o['name'])]
    for o in out:
      for x in (-11.2, -4.2, 1, 10.9): cut(o, x)
      o['v'] = [(longer(x), y, z) for x, y, z in o['v']]
    return windows(mats, out)
  out = [o for o in objs if wing.match(o['name'])]
  for o in out:
    if re.match('nacelle|fan|engine', o['name']):  # the same engine family, a third bigger
      k, side = 1.34, 1 if o['v'][0][2] > 0 else -1; o['v'] = [(-2.1+k*(x+2.1), 0.16+k*(y-0.11), side*(4.1+k*(abs(z)-4.1))) for x, y, z in o['v']]
    elif not o['name'].startswith('pylon'):  # and a longer wing, swept back to match
      o['v'] = [(x+max(0, abs(z)-4.3)*0.33, y, z*(1.22 if abs(z) > 4.3 else 1)-(math.copysign(0.95, z) if abs(z) > 4.3 else 0)) for x, y, z in o['v']]
    if o['name'].startswith('nacelle'):
      lo, hi = [[f(p[c] for p in o['v']) for c in (0, 1)] for f in (min, max)]; o['tex'] = 'cowl'; o['rep'], o['off'] = (1, 1), (0, 0)
      o['s'] = [(fl, m, [(r[0], (o['v'][r[0]][0]-lo[0])/(hi[0]-lo[0]), (o['v'][r[0]][1]-lo[1])/(hi[1]-lo[1])) for r in refs]) for fl, m, refs in o['s']]
  return out

# Which picture is which airline: (model, airline, picture). Only paint the airline still flies, or last flew, on that type.
NEW = [('dh8d', 'blank', 'dhc-8-400.png')] + [('dh8d', a, f'Liveries/dhc-8-400-jsb/{x}.png') for a, x in (('POE', 'poe'), ('ACA', 'aca'), ('AUA', 'aua'), ('BTI', 'bti'), ('LGL', 'lgl'), ('LOT', 'lot'), ('QFA', 'qlk'), ('ASA', 'qxe'), ('ICE', 'fxi'), ('SAS', 'sas'), ('BEL', 'bel'), ('BBC', 'bbc'), ('WIF', 'wif'), ('RZO', 'sat'))] \
  + [('dh8c', 'blank', 'dhc-8-300.png')] + [('dh8c', a, f'Liveries/dhc-8-300-jsb/{x}.png') for a, x in (('ANZ', 'anz'), ('ACA', 'aca'), ('WIF', 'wif'))]
EJET = {'170': {'blank': 'blank', 'AFR': 'F-HBXD', 'DAL': 'Delta', 'FIN': 'FIN', 'KQA': 'KQA', 'LOT': 'LOT', 'BAW': 'BritishAirways', 'SVA': 'Saudi'},
  '175': {'blank': 'blank175', 'ACA': 'MAPLE', 'DAL': 'Delta', 'UAL': 'UnitedExpress', 'RJA': 'RoyalJordanian'},
  '190': {'blank': 'blank190', 'ACA': 'ACA', 'AAL': 'AAL', 'AMX': 'AMX', 'AUI': 'AUI', 'AZU': 'Azul', 'CMP': 'CMP', 'DLH': 'CityLine', 'FIN': 'Finnair', 'OAW': 'OAW', 'AFR': 'HOP', 'KLM': 'KLC', 'KZR': 'KZR', 'JBU': 'N178JB', 'QFA': 'QLK', 'VOZ': 'VOZ'},
  '195': {'blank': 'blank195', 'AEA': 'AirEuropa', 'AZU': 'Azul', 'DLH': 'CityLine', 'LOT': 'LOT', 'SAS': 'SVS', 'RJA': 'RoyalJordanian', 'DLA': 'DLA'}}
A330 = {'A332GE': 'AEA AFR AZA_2 EIN EVA IBE KLM2 QFA QTR THY White', 'A332PW': 'ARG AUA BEL CSN DAL HVN KAL MAS TAP', 'A332RR': 'AAL AFL AVA AZU CCA CES CHH FJI GFA GIA HAL MEA MSR OMA SAA TSC VOZ White',
  'A333GE': 'CAL EIN2 FIN IBE KLM2 PAL QFA2 QTR THY White', 'A333PW': 'AAL AAR DAL KAL MAS THA White', 'A333RR': 'ACA2 ALK CCA CEB CES CPA CSN DLH3 MSR SAS SIA SVA SWR THA THY VIR XAX2 White'}

def sub(a, b): return (a[0]-b[0], a[1]-b[1], a[2]-b[2])
def cross(a, b): return (a[1]*b[2]-a[2]*b[1], a[2]*b[0]-a[0]*b[2], a[0]*b[1]-a[1]*b[0])
def unit(a):
  l = math.sqrt(a[0]**2+a[1]**2+a[2]**2); return (a[0]/l, a[1]/l, a[2]/l) if l > 1e-12 else None

def convert(name, files, skip, slots, change=None):
  groups = {}; unknown = set(); lo = [1e9]*3; hi = [-1e9]*3
  for path in files:
    mats, objs = parse(path); rx = re.compile(skip)
    if change: objs = change([o for o in objs if o['s'] and not rx.search(o['name'])])
    if name == 'e295': objs = e195e2(path, mats, objs)
    elif name in ('e170', 'e175', 'e190', 'e195'): objs = windows(mats, objs)
    for o in objs:
      if not o['s'] or (rx.search(o['name']) and not keep.search(o['name'])): continue
      t = o['tex'] and os.path.basename(o['tex'])
      slot = slots.get(t, 'plain')
      if slot is None: continue
      if t and t not in slots: unknown.add(t)
      if re.search(r'indow|indsh', o['name']): slot = 'glass'
      if name.startswith('bcs') and (o['name'].startswith('body.') or o['name'] == 'windows'):  # cabin windows sit flush with the skin: lift them clear of it
        slot = 'glass'; o['v'] = [(x, y, z + math.copysign(0.03, z)) for x, y, z in o['v']]
      V = o['v']; faces = []; at = {}
      for fl, mat, refs in o['s']:
        if fl & 15 or len(refs) < 3: continue
        n = [0.0]*3
        for i in range(len(refs)):  # Newell's method copes with bent polygons
          a, b = V[refs[i][0]], V[refs[(i+1) % len(refs)][0]]
          n[0] += (a[1]-b[1])*(a[2]+b[2]); n[1] += (a[2]-b[2])*(a[0]+b[0]); n[2] += (a[0]-b[0])*(a[1]+b[1])
        u = unit(n)
        if not u: continue
        k = len(faces); faces.append((mat, refs, u, n))
        for r in refs: at.setdefault(tuple(round(c, 4) for c in V[r[0]]), []).append(k)
      limit = math.cos(math.radians(max(40, min(o['crease'], 60))))
      for mat, refs, u, n in faces:
        m = mats[mat]; col = m['rgb'] + (1 - m['trans'],) if slot in ('plain', 'glass') else (1, 1, 1, 1)
        key = (SLOT[slot], tuple(round(c, 2) for c in col)); g = groups.setdefault(key, ([], [], {}))
        ids = []
        for vi, s, t2 in refs:
          p = V[vi]; acc = [0.0]*3
          for k in at[tuple(round(c, 4) for c in p)]:
            w = faces[k]
            if w[2][0]*u[0]+w[2][1]*u[1]+w[2][2]*u[2] >= limit:
              for c in range(3): acc[c] += w[3][c]
          nn = unit(acc) or u
          rec = (round(p[0], 4), round(p[1], 4), round(p[2], 4), round(nn[0], 3), round(nn[1], 3), round(nn[2], 3), round(s*o['rep'][0]+o['off'][0], 5), round(1-(t2*o['rep'][1]+o['off'][1]), 5))
          for c in range(3): lo[c] = min(lo[c], p[c]); hi[c] = max(hi[c], p[c])
          if rec not in g[2]: g[2][rec] = len(g[0]); g[0].append(rec)
          ids.append(g[2][rec])
        for i in range(1, len(ids)-1): g[1].extend((ids[0], ids[i], ids[i+1]))
  with open(f'{OUT}/{name}.mesh', 'wb') as f:
    f.write(b'CTM1' + struct.pack('<I', len(groups)))
    for (slot, col), (v, idx, _) in sorted(groups.items()):
      f.write(struct.pack('<B4fII', slot, *col, len(v), len(idx)))
      f.write(b''.join(struct.pack('<8f', *r) for r in v)); f.write(struct.pack(f'<{len(idx)}I', *idx))
  print(name, 'triangles', sum(len(g[1]) for g in groups.values())//3, 'size', [round(hi[i]-lo[i], 1) for i in range(3)], 'groups', len(groups), 'other textures', unknown)

def size_of(png):
  with open(png, 'rb') as f: return struct.unpack('>II', f.read(24)[16:24])

def texture(src, dst, size):
  subprocess.run(['sips', '-s', 'format', 'heic', '-s', 'formatOptions', '82', '-Z', str(min(size, 4096, max(size_of(src)))), src, '--out', f'{OUT}/{dst}.heic'], check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

# The bigger models came first, and the traffic planes now cover most of what they did. These are the pictures only they have, or have a newer design for.
SAME = {'a320': '320', 'a320neo': '32N', 'a320pw': '32N', 'b738': '738', 'b788': '788', 'b789': '789', 'b78x': '78X', 'a332': '332', 'a333': '333', 'e170': 'E70', 'e175': 'E75', 'e190': 'E90', 'e195': 'E95', 'dh8d': 'DH4', 'dh8c': 'DH3', 'bcs3': '223'}
BETTER = {'a333g-EIN', 'bcs3-blank', 'e295-blank'}
def slim(paints):
  have = {(p['model'], p['airline']) for p in paints}
  if not any(m == '738' for m, _ in have): return paints
  new = lambda m: SAME.get(m) or SAME.get(m[:4])
  keep = [p for p in paints if not new(p['model']) or p['body'] in BETTER or p['airline'] != 'blank' and (new(p['model']), p['airline']) not in have]
  left = {p['model'] for p in keep}; keep += [p for p in paints if p['airline'] == 'blank' and p['model'] in left and p not in keep]
  files = {p['model'] + '.mesh' for p in keep} | {f'{x}.{e}' for p in keep for x in (p.get('skin') or p['body'], p['engine']) for e in ('jpg', 'heic')} | {'liveries.json', 'CREDITS.txt'}
  for f in os.listdir(OUT):
    if f not in files: os.remove(f'{OUT}/{f}')
  return keep

if __name__ == '__main__':
  here = {n for n, (f, _, _) in MODELS.items() if all(map(os.path.exists, f))}
  for n, (f, s, t) in MODELS.items():
    if n in here: convert(n, f, s, t)
  old = f'{OUT}/liveries.json'; paints = [p for p in json.load(open(old)) if p['model'] not in here] if os.path.exists(old) else []
  def add(model, airline, body, engine=None, size=8192):
    k = f'{model}-{airline}'; texture(body, k, size)
    if engine and not os.path.exists(f'{OUT}/{os.path.basename(engine)[:-4]}.heic'): texture(engine, os.path.basename(engine)[:-4], 2048)
    paints.append({'model': model, 'airline': airline, 'body': k, 'engine': os.path.basename(engine)[:-4] if engine else None})
  if 'a320' in here:
    L = f'{A}/Liveries'
    for a in ('AAL', 'DAL', 'SWR', 'AUA'):
      e = f'{L}/CFM/2k/{a}-engine.png'; add('a320', a, f'{L}/CFM/4k/{a}-fuselage.png', e if os.path.exists(e) else f'{L}/CFM/2k/CFM56-white.png')
    for a in ('BAW', 'SAS'): add('a320neo', a, f'{L}/CFM-NEO/4k/{a}-fuselage.png', f'{L}/CFM-NEO/2k/{a}-engine.png')
    add('a320pw', 'DLH', f'{L}/PW-NEO/4k/DLH-fuselage.png', f'{L}/PW-NEO/2k/PW1127-white.png')
    add('a320pw', 'NKS', f'{L}/PW-NEO/4k/NKS-fuselage.png', f'{L}/PW-NEO/2k/NKS-engine.png')
    add('a320neo', 'blank', f'{A}/Fuselage/res/Fuse-Main.png', f'{L}/CFM-NEO/2k/CFM-LEAP-white.png')
    add('a320', 'blank', f'{A}/Fuselage/res/Fuse-Main.png', f'{L}/CFM/2k/CFM56-white.png')
    print('run paint_liveries.swift with the output folder to turn the A320, A220 and 787 blanks white')
  if 'b788g' in here:
    for n in ('8', '9', '10'):
      for e in ('GEnx', 'Trent1000'):
        d = f'{B}/Liveries-{n}/{e}'
        if not os.path.isdir(d): continue
        for x in sorted(os.listdir(d)):
          a = x[:-4]
          if x.endswith('.png') and re.fullmatch('[A-Z]{3}', a) and a not in ('BOE', 'BBC'):
            xml = open(f'{d}/{a}.xml', errors='ignore').read() if os.path.exists(f'{d}/{a}.xml') else ''
            m = re.search(r'<texture-engines>\s*([^<]+?)\s*<', xml); eng = f'{B}/{m.group(1)}' if m else f'{B}/Liveries-engines/{e}.png'
            if not os.path.exists(eng): eng = f'{B}/{e}.png'
            add(f'b78{n if n != "10" else "x"}{"g" if e == "GEnx" else "t"}', a, f'{d}/{x}', eng)
    add('b789g', 'blank', f'{B}/Blank.png', f'{B}/GEnx.png')
  if 'b738' in here:
    for x in sorted(os.listdir(f'{C}/Liveries-800')):
      newer = os.path.exists(f'{C}/Liveries-800/{x[:3]}-new.png')
      if re.fullmatch(r'[A-Z]{3}(-new)?\.png', x) and x != 'BOE.png' and not (newer and len(x) == 7): add('b738', x[:3], f'{C}/Liveries-800/{x}')
    add('b738', 'blank', f'{C}/Liveries-800/blnk.png')
  if 'bcs3' in here:
    add('bcs3', 'BTI', f'{D}/Liveries/CS300/BTI.png', f'{D}/Liveries/CS300/engines-BTI.png'); add('bcs3', 'blank', f'{D}/cs300.png', f'{D}/engines.png')
    for a, n in (('DAL', 'delta'), ('SWR', 'swiss')): add('bcs1', a, f'{D}/Liveries/CS100/{n}.png', f'{D}/Liveries/CS100/engines-{n}.png')
  if 'dh8d' in here:
    for m, a, x in NEW: add(m, a, f'{F}/{x}')
  if 'e190' in here:
    for n, d in EJET.items():
      for a, x in d.items(): add('e' + n, a, f'{E}/{x}.png' if a == 'blank' else f'{E}/Liveries/E{n}/{x}.png')
  if 'e295' in here:
    for a, x in (('POE', f'{P}/e195-POE.png'), ('AZU', f'{E}/Liveries/E195/Azul.png'), ('blank', f'{E}/blank195.png')): add('e295', a, x, f'{P}/E2-engine.png')
  if 'a333r' in here:
    for d, names in A330.items():
      for x in names.split(): add(f'a33{d[3]}{d[4].lower()}', 'blank' if x == 'White' else x[:3], f'{G}/Liveries/{d}/{x}.png')
  if os.path.isdir(f'{SRC}/fgdata/AI/Aircraft'):
    import traffic; paints = [p for p in paints if p['model'] not in traffic.TYPES and p['model'] not in traffic.KITS] + traffic.add(f'{SRC}/fgdata/AI/Aircraft', None, convert, OUT, size_of)
  paints = slim(paints)
  json.dump(paints, open(f'{OUT}/liveries.json', 'w'), indent=0); print(len(paints), 'liveries')
