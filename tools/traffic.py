"""The planes FlightGear uses for its background traffic: one small model per type, each with a sheet of paint per airline.

    make_planes.py calls this when <projects>/fgdata is there (https://gitlab.com/flightgear/fgdata, folder AI/Aircraft).
"""
import math, os, re, subprocess

# type -> (model, what its paint files are called)
TYPES = {
  '223': ('220/Models/223.ac', '223-tex'), '339': ('339/Models/339.ac', '339-tex'), '712': ('717/Models/717.ac', '717-2-map'),
  '733': ('733/Models/733.ac', 'B733-tex'), '735': ('735/Models/735.ac', '735-tex'), '736': ('736/Models/736.ac', '736-tex'),
  '738': ('738/Models/737-800.ac', '738-tex'), '739': ('739/Models/73J.ac', '73J-tex'), '744': ('747/Models/744.ac', '744-tex'),
  '752': ('757/Models/757-200.ac', '757-200-tex'), '753': ('757/Models/757-300.ac', '757-300-tex'), '763': ('767/Models/763.ac', '763-tex'),
  '772': ('777/Models/77L.ac', '77L-tex'), '77W': ('777/Models/77W.ac', '77W-tex'), '788': ('787/Models/788.ac', '788-tex'), '789': ('787/Models/789.ac', '789-tex'),
  '319': ('A319/Models/A319.ac', 'A319-tex'), '320': ('A320/Models/A320.ac', 'A320-tex'), '321': ('A321/Models/A321.ac', 'A321-tex'),
  '332': ('A332/Models/A332.ac', 'A332-tex'), '333': ('A333/Models/A333.ac', 'A333-tex'), '342': ('A342/Models/A342.ac', 'A342-tex'), '343': ('A343/Models/A343.ac', 'A343-tex'),
  '345': ('A345/Models/A345.ac', 'A345-tex'), '346': ('A346/Models/A346.ac', 'A346-tex'), '359': ('A350/Models/359.ac', '359-tex'), '388': ('A380/Models/388.ac', '388-tex'),
  'AT4': ('AT4/Models/AT4.ac', 'AT4-tex'), 'AT7': ('AT7/Models/AT7.ac', 'AT7-tex'), 'CR2': ('CR2/Models/CR2.ac', 'CR2-tex'), 'CR7': ('CR7/Models/CR7.ac', 'CR7-tex'), 'CR9': ('CR9/Models/CR9.ac', 'CR9-tex'),
  'DH3': ('DH3/Models/DH3.ac', 'DH3-tex'), 'DH4': ('DH4/Models/DH4.ac', 'DH4-tex'), 'E70': ('E70/Models/ERJ170.ac', 'ERJ170-tex'), 'E75': ('E70/Models/ERJ175.ac', 'ERJ175-tex'),
  'E90': ('E90/Models/E90.ac', 'E90-tex'), 'E95': ('E95/Models/E95.ac', 'E95-tex'), 'ER4': ('ERJ145/Models/ERJ-145.ac', '145-map'),
}
# The newer engines and wing tips, and shorter bodies, are made from the plane they grew out of, so every airline's paint still fits:
# type -> (made from, how).
KITS = {'31N': ('319', 'neo'), '32N': ('320', 'neo'), '32Q': ('321', 'neo'), '38M': ('738', 'max'), '39M': ('739', 'max'), '73G': ('738', 'short'), 'E29': ('E90', 'e2'),
  '78X': ('789', 'x'), '35K': ('359', 'k'), '33N': ('333', 'a330'), '764': ('763', '4'), '748': ('744', '8')}
# Longer planes that only some of those airlines fly.
FLOWN = {'33N': 'MAS GIA VIR', '764': 'DAL UAL', '748': 'DLH KAL CCA', 'E29': 'KZR OAW LOT KLM', '78X': 'UAL KLM SIA BAW EVA ETD SVA HVN KAL ANA AAL', '35K': 'QTR CPA BAW VIR JAL AFR DLH SIA ETH DAL CAL THA'}

def ease(v, a, b): v = min(1, max(0, (v-a)/(b-a))); return v*v*(3-2*v)

def bigger(objs, middle, back, top, k, dx=0, dy=0, wide=1.6):
  """A wider engine: everything around it grows forward and down from where the pylon meets the wing."""
  for o in objs:
    for i, (x, y, z) in enumerate(o['v']):
      off = abs(z)-middle
      if abs(off) > wide or x > back+2.6 or x < back-6: continue
      w = (1-ease(y, top-0.35, top+0.15))*(1-ease(x, back+1.6, back+2.6))
      if w: o['v'][i] = (x+w*((x-back)*(k-1)+dx), y+w*((y-top)*(k-1)+dy), math.copysign(abs(z)+w*off*(k-1), z))

def blade(objs, color_at, points):
  """Adds a thin blade on both wing tips. It takes the color the paint has at `color_at`."""
  best = None
  for o in objs:
    for f, m, r in o['s']:
      for i, s, t in r:
        d = math.dist((o['v'][i][0], o['v'][i][1], abs(o['v'][i][2])), color_at)
        if best is None or d < best[0]: best = (d, o, m, r)
  _, o, m, r = best; u, v = (sum(q[c] for q in r)/len(r) for c in (1, 2))
  for side in (1, -1):
    for a, b in zip(points, points[1:]):
      n = len(o['v']); o['v'] += [(x, y, side*z) for x, y, z in (a[0], a[1], b[1], b[0])]; o['s'].append((0, m, [(n+k, u, v) for k in range(4)]))

def neo(objs):
  bigger(objs, 5.74, -3.0, 3.0, 1.17)
  blade(objs, (4.6, 4.9, 16.92), [((2.75, 4.5, 16.55), (4.4, 4.5, 16.75)), ((3.35, 4.62, 16.95), (4.7, 4.62, 17.05)), ((3.95, 4.95, 17.2), (4.98, 4.95, 17.25)), ((4.45, 5.6, 17.35), (5.3, 5.6, 17.4)), ((5.0, 6.85, 17.5), (5.62, 6.85, 17.5)), ((5.35, 7.02, 17.5), (5.66, 7.02, 17.5))])
  for o in objs:  # the old fences go
    o['s'] = [f for f in o['s'] if not (all(16.86 < abs(o['v'][q[0]][2]) < 16.95 for q in f[2]) and (max(o['v'][q[0]][1] for q in f[2]) > 4.75 or min(o['v'][q[0]][1] for q in f[2]) < 4.3))]
  return objs

def newmax(objs):
  bigger(objs, 4.85, -2.2, 2.75, 1.13, dx=-0.35, dy=0.14)
  tips = [p for o in objs for p in o['v'] if abs(p[2]) > 16.9]; low = min(p[1] for p in tips); base = [p for p in tips if p[1] < low+0.35]; x0, x1 = min(p[0] for p in base), max(p[0] for p in base)
  z = max(abs(p[2]) for p in base); top = max(tips, key=lambda p: p[1])
  blade(objs, (top[0], top[1]-0.7, abs(top[2])), [((x0+0.35, low+0.1, z), (x1, low+0.1, z)), ((x0+1.0, low-0.45, z+0.2), (x1+0.25, low-0.45, z+0.2)), ((x0+1.75, low-1.2, z+0.4), (x1+0.6, low-1.2, z+0.4))])
  return objs

def cut(o, at):
  """Splits every panel where it crosses x = at."""
  out = []
  for fl, m, refs in o['s']:
    halves = ([], [])
    for r, n in zip(refs, refs[1:]+refs[:1]):
      p, q = o['v'][r[0]], o['v'][n[0]]; here, there = p[0]-at, q[0]-at
      if here <= 0: halves[0].append(r)
      if here >= 0: halves[1].append(r)
      if here*there < 0:
        k = here/(here-there); o['v'].append(tuple(a+(b-a)*k for a, b in zip(p, q))); v = (len(o['v'])-1, r[1]+(n[1]-r[1])*k, r[2]+(n[2]-r[2])*k); halves[0].append(v); halves[1].append(v)
    out += [(fl, m, h) for h in halves if len(h) > 2]
  o['s'] = out

def short(objs):
  """The 737-700 is the 737-800 with 2.9 m less body ahead of the wing and 2.9 m less behind it."""
  a, b, n = -10.2, 3.5, 2.92
  for o in objs:
    slim = lambda f: all(abs(o['v'][q[0]][2]) < 2.05 for q in f[2]); wing = [f for f in o['s'] if not slim(f) and max(o['v'][q[0]][0] for q in f[2]) < 9]; o['s'] = [f for f in o['s'] if f not in wing]
    for x in (a, a+n, b, b+n): cut(o, x)
    keep, v = [], []
    for fl, m, refs in o['s']:
      x = sum(o['v'][q[0]][0] for q in refs)/len(refs)
      if a < x < a+n or b < x < b+n: continue
      d = n if x < a else -n if x > b else 0; k = len(v); v += [(o['v'][q[0]][0]+d, *o['v'][q[0]][1:]) for q in refs]; keep.append((fl, m, [(k+i, q[1], q[2]) for i, q in enumerate(refs)]))
    k = len(v); o['v'] = v+o['v']; o['s'] = keep+[(fl, m, [(q[0]+k, q[1], q[2]) for q in refs]) for fl, m, refs in wing]
  return objs

def tidy(objs):
  """Beacons are little red boxes along the middle of the body. They float above it at this size, so they go."""
  for o in objs:
    up = list(range(len(o['v'])))
    def root(i):
      while up[i] != i: up[i] = up[up[i]]; i = up[i]
      return i
    for _, _, r in o['s']:
      for q in r[1:]: up[root(r[0][0])] = root(q[0])
    parts = {}
    for f in o['s']: parts.setdefault(root(f[2][0][0]), []).append(f)
    def beacon(fs): p = [o['v'][q[0]] for f in fs for q in f[2]]; return 5 <= len(fs) <= 8 and max(abs(a[2]) for a in p) < 0.3 and all(max(a[c] for a in p)-min(a[c] for a in p) < 0.45 for c in range(3))
    o['s'] = [f for fs in parts.values() if not beacon(fs) for f in fs]
  return objs

def longer(radius, nose, a, b, tail, front, back):
  """A longer body: what's added ahead of the wing is spread from `nose` to `a`, and what's added behind it from `b` to `tail`."""
  def change(objs):
    for o in objs:
      for x in (nose, a, b, tail): cut(o, x)
      o['v'] = [(x+(back*min(1, max(0, (x-b)/(tail-b)))-front*min(1, max(0, (a-x)/(a-nose))) if abs(z) < radius or x > tail else 0), y, z) for x, y, z in o['v']]
    return objs
  return change
def e2(objs): bigger(objs, 4.5, -2.2, 2.6, 1.28); return objs
def a330(objs): bigger(objs, 9.37, -6.0, 4.3, 1.13, wide=2.2); return objs
HOW = {'a330': a330, 'neo': neo, 'max': newmax, 'short': short, 'e2': e2, 'x': longer(3.05, -27, -10.5, 5, 21.5, 3.05, 2.44), 'k': longer(3.1, -29, -13, 4, 23.5, 4.0, 3.0), '4': longer(2.8, -23, -9.5, 4, 19, 3.36, 3.07), '8': longer(3.6, -29, -14, 8, 24.5, 4.1, 1.6)}

# Folder names -> airline codes. Freight airlines, defunct ones nobody would log and special editions are left out.
NAMES = dict(x.split(':') for x in '''Default:blank ANA:ANA ANAWings:AKX Adria:ADR Aegean:AEE AerLingus:EIN AeroMexico:AMX Aeromexico:AMX AeroMexicoConnect:SLI Aeroflot:AFL AerolineasArgentinas:ARG Aeromar:TAO
AirAlgerie:DAH AirAsia:AXM AirAsiaIndia:IAD AirAsiaX:XAX AirAstana:KZR AirBaltic:BTI AirBerlin:BER AirCaledonie:TPC AirCalin:ACI AirCanada:ACA AirCanadaExpress:JZA AirCanadaRouge:ROU AirCaraibes:FWI AirChina:CCA AirCorsica:CCM
AirDolomiti:DLA AirEuropa:AEA AirEuropaExpress:OVA AirFrance:AFR AirIndia:AIC AirMadagascar:MDG AirMalta:AMC AirMauritius:MAU AirMoldova:MLD AirNauru:RON AirNewZealand:ANZ AirNiugini:ANG AirSerbia:ASL AirTahiti:VTA AirTahitiNui:THT
AirTransat:TSC AirVanuatu:AVN AlaskaAirlines:ASA Alitalia:AZA American:AAL AmericanAirlines:AAL AmericanEagle:ENY AnadoluJet:AJA Arik:ARA Arkefly:TFL ArkiaIsraeliAirlines:AIZ Asiana:AAR AstraAirlines:AZI Austrian:AUA AustrianAirlines:AUA
Avianca:AVA Azerbaijan:AHY AzoresAirlines:RZO AzulBrazilianAirlines:AZU Belavia:BRU BinterCaboVerde:NTB BinterCanarias:IBB BlueAir:BLA BlueIslands:BCI BraathensRegional:BRX BritishAirways:BAW Brussels:BEL BulgariaAir:LZB CSA:CSA CanaryFly:CNF
CathayPacific:CPA Cathay:CPA Cebu:CEB ChinaAirlines:CAL ChinaEastern:CES ChinaExpress:HXA ChinaSouthern:CSN Comair:CAW Condor:CFG CopaAirlines:CMP Corendon:CAI Corsair:CRL Croatia:CTN Cyprus:CYP Delta:DAL DeltaConnection:EDV Dragonair:HDA
ELAL:ELY EasternAirways:EZE EasyJet:EZY Edelweiss:EDW EgyptAir:MSR Egyptair:MSR Ellinair:ELB Emirates:UAE Ethiopian:ETH Etihad:ETD EtihadAirways:ETD EuroAtlantic:MMZ Eurowings:EWG EvaAir:EVA FijiAirways:FJI Finnair:FIN FlyBe:BEE Flybe:BEE
FlyDubai:FDB Frenchbee:FBU GOL:GLO Garuda:GIA GarudaIndonesia:GIA GulfAir:GFA Hainan:CHH Hawaiian:HAL Helvetic:OAW Hop:HOP Hop!:HOP Iberia:IBE IberiaExpress:IBS IberiaRegional:ANE IbexAirlines:IBX IcelandAir:ICE Icelandair:ICE IranAir:IRA
IraqiAirways:IAW IsrairAirlines:ISR JAL:JAL Jambojet:JMA Jet2:EXS JetAirways:JAI JetBlue:JBU JetStar:JST Jetstar:JST KLM:KLM KenyaAirways:KQA Korean:KAL KoreanAir:KAL Kuwait:KAC KuwaitAirways:KAC LATAM:LAN LOT:LOT LionAir:LNI LoganAir:LOG
Lufthansa:DLH LufthansaCityline:CLH Luxair:LGL MEA:MEA Malaysia:MAS MalaysiaAirlines:MAS MandarinAirlines:MDA Monarch:MON Montenegro:MGX NoRRA:FCM NordStar:TYA Nordica:EST Norwegian:NOZ Olympic:OAL OmanAir:OMA PIA:PIA Peach:APJ Pegasus:PGT
Peoples:PEV Philippines:PAL Pobeda:PBD Qantas:QFA QantasLink:QLK Qatar:QTR QatarAirways:QTR Rossiya:SDM RoyalAirMaroc:RAM RoyalBrunei:RBA RoyalJordanian:RJA Rwandair:RWD Ryanair:RYR SAS:SAS SATA:SAT Saudia:SVA Scandinavian:SAS
ScandinavianAirlines:SAS Scoot:TGW Siberian:SBI SilkAir:SLK Singapore:SIA SingaporeAirlines:SIA SkyUp:SQP SmartWings:TVS SolaseedAir:SNJ SouthAfrican:SAA SouthAfricanAirways:SAA SouthWestAirlines:SWA Srilankan:ALK SunExpress:SXS Swiss:SWR
SwissAir:SWR TAP:TAP Tap:TAP Tarom:ROT Thai:THA ThomasCook:TCX TigerAirways:TGW Transavia:TRA TravelService:TVS Tuifly:TUI TunisAir:TAR Tunisair:TAR TunisAirExpress:TUX Turkish:THY TurkishAirlines:THY Turkmenistan:TUA UNIAir:UIA
USAirways:AWE UsAirways:AWE UTair:UTA Ukraine:AUI UkraineIntl:AUI United:UAL UnitedAirlines:UAL UralAirlines:SVR UzbekistanAirways:UZB VietnamAirlines:HVN VirginAtlantic:VIR VirginAustralia:VOZ Volotea:VOE Vueling:VLG WestJet:WJA Westjet:WJA
Wideroe:WIF Wizz:WZZ WizzAir:WZZ WowAir:WOW Yemenia:IYE YukonAirNorth:ANT'''.split())

# Sheets that say "plain" but wear the maker's own colors, and one special edition.
SKIP = {('223', 'blank'), ('339', 'blank'), ('E95', 'blank'), ('333', 'EVA')}
def paints(root):
  """Every (type, airline, picture) in the folder."""
  out = {}
  for t, (model, tex) in TYPES.items():
    folder = os.path.join(root, model.split('/')[0])
    for d, _, files in sorted(os.walk(folder)):
      a = NAMES.get(os.path.basename(d))
      if a and tex + '.png' in files and (t, a) not in out and (t, a) not in SKIP: out[t, a] = os.path.join(d, tex + '.png')
  return [(t, a, p) for (t, a), p in out.items()]

def add(root, only, convert, out, size_of):
  """Converts the models and their paint. Returns the entries for liveries.json."""
  got = []
  for t, (base, how) in [(t, (t, None)) for t in TYPES] + list(KITS.items()):
    model, tex = TYPES[base]
    if not only or t in only: convert(t, [os.path.join(root, model)], r'(?i)(^|_)gear|wheel|prop.?disc|^light|strobe|beacon', {tex + '.png': 'body', tex + '.rgb': 'body'}, (lambda o, h=HOW.get(how): h(tidy(o)) if h else tidy(o)))
  for t, a, p in paints(root):
    if only and t not in only: continue
    subprocess.run(['sips', '-s', 'format', 'heic', '-s', 'formatOptions', '82', '-Z', str(min(2048, max(size_of(p)))), p, '--out', f'{out}/{t}-{a}.heic'], check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    got.append({'model': t, 'airline': a, 'body': f'{t}-{a}', 'engine': None})
  for t, (base, how) in KITS.items():
    if how != 'short' and (not only or t in only): got += [{'model': t, 'airline': a, 'body': f'{t}-{a}', 'skin': f'{base}-{a}', 'engine': None} for b, a, _ in paints(root) if b == base and (t not in FLOWN or a in FLOWN[t].split() + ['blank'])]
    elif not only or t in only: got.append({'model': t, 'airline': 'blank', 'body': f'{t}-blank', 'skin': f'{base}-blank', 'engine': None})
  return got
