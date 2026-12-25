"""Turns a few days of flight history into the timetable and airport figures Contrail carries.

    python3 -I tools/make_timetable.py <folder> <day.csv …>

The days come from read_history.py (adsb.lol, ODbL). The folder holds airlines.csv and routes/<ICAO>.csv from vradarserver/standing-data (CC0) and ourairports.csv (public domain).
Writes Data/Timetable.z (raw deflate) and Sources/FlightCore/AirlineData.swift.

Timetable lines: "# first last days whole-days" (a day with hours missing counts for less), "@ code taxi-out taxi-in departures arrivals" per airport, "* CODE ICAO" per airline, then its flights:
"number from to departs arrives type days", with local times in minutes after midnight. "-" stands for a flight whose number isn't known.
Data/Routes.z holds the routes of flights that didn't show up on those days, without times: "* CODE", then "number from to".
"""
import csv, os, re, sys, zlib
from collections import Counter, defaultdict
from datetime import datetime, timezone
from zoneinfo import ZoneInfo
ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..')

# Flights sold by another airline under its own numbers. SkyWest, Republic and a few more fly for several, so they keep their own name here.
SOLD = dict(x.split(':') for x in '''JZA:AC ROU:AC QXE:AS EDV:DL ENY:AA JIA:AA PDT:AA GJS:UA ASH:UA UCA:UA AWI:AA WEN:WS KLC:KL CFE:BA HOP:AF CLH:LH QLK:QF NWK:QF JTE:QF EJU:U2 EZS:U2 NOZ:DY NAX:DY NSZ:DY ANE:IB
  TAM:LA LPE:LA ARE:LA LNE:LA LXP:LA DSM:LA LAN:LA SLI:AM GAP:PR SRQ:5J SKX:H2 TAI:AV GLG:AV LRC:AV AVR:AV AXB:IX TVF:TO RUK:FR LDM:FR EWE:EW SWG:WG JTA:NU AKX:NH TOM:BY OAL:OA SAT:S4 RZO:S4 TUX:TU'''.split())
SHARED = {'SKW': 'OO', 'RPA': 'YX'}
# Cargo, private and training operators.
OUT = set('''UPS FDX EJA GTI ATN CJT BCS ABX CKS BOX CSS CLX RCH CAO DHK DHX AMF AIP CFS BRG CKK GEC AHK CSG AJT KII VJH VJA VJT AZG SRR LAE LCO DAE BDA NCA RMY YZR HLF BTZ FPO TAY LHA TMN CTJ FYC LYC WCM ICV MSA AER CSB JUS
  TCF SNC NCR SWT TPA HKC UBQ GPD OAE LBQ QQE KFS CYZ ESF WAF MFX KMI JDL ABD AAE KHX LTG VDA WGN RCR KRE CAV_ WIN LSI PHA ASVX CWA BMJ KAL_ MNB ICL SQC MAL NJE EJM LXJ JRE CNS WUP TWY'''.split())
NAMES = {'JZA': 'Air Canada Jazz', 'ABY': 'Air Arabia', 'LNI': 'Lion Air', 'PVL': 'PAL Airlines', 'ANT': 'Air North', 'WUK': 'Wizz Air UK', 'WMT': 'Wizz Air Malta', 'NSZ': 'Norwegian Air Sweden', 'EOK': 'Aero K', 'JES': 'JetSMART Argentina', 'JAT': 'JetSMART', 'TKJ': 'AJet', 'BRU': 'Belavia',
  'KMM': 'KM Malta Airlines', 'DAH': 'Air Algérie', 'NOS': 'Neos', 'VLG': 'Vueling', 'BBC': 'Biman Bangladesh', 'IBS': 'Iberia Express', 'SXS': 'SunExpress', 'TBA': 'Tibet Airlines', 'HKE': 'HK Express', 'JJA': 'Jeju Air', 'TWB': "T'way Air", 'KNE': 'flynas', 'GPD': None, 'JSX': 'JSX', 'GXA': 'GlobalX', 'BIN': None}

zone, big = {}, {}
for l in open(f'{ROOT}/Sources/FlightCore/AirportData.swift', encoding='utf-8'):
  p = l.rstrip('\n').split('|')
  if len(p) == 8 and re.fullmatch('[A-Z0-9]{3}', p[0]): zone[p[0]] = ZoneInfo(p[6])
own = {}
for l in open(f'{ROOT}/Sources/FlightCore/Airlines.swift', encoding='utf-8'):
  m = re.match(r'\s+([A-Z0-9]{2})\|([A-Z]{3})\|(.+)$', l)
  if m: own[m[2]] = (m[1], m[3])
std = {r['ICAO']: r for r in csv.DictReader(open(f'{sys.argv[1]}/airlines.csv', encoding='utf-8-sig')) if r['ICAO']}
files = sys.argv[2:]; rows = [r for f in files for r in csv.reader(open(f)) if r[1] and r[2] and r[3] and r[4] and r[7]]
seen = Counter(r[0][:3] for r in rows); used = {c for c, _ in own.values()} | {'QK', 'QX', 'OO', 'YX'}
more = []
for a, n in seen.most_common():
  s = std.get(a)
  if a in own or a in SOLD or a in SHARED or a in OUT or n < 4*len(files) or not s or not re.fullmatch('[A-Z0-9]{2}', s['IATA'] or '') or s['IATA'] in used or re.search(r'Cargo|Charter|Freight|Executive|Jet Management|Air Transport|Mail', s['Name']) and a not in NAMES: continue
  name = NAMES.get(a, re.sub(r'\s*\(.*\)| Airlines$| Airways$| Limited$| Aviation$', '', s['Name']) if len(s['Name']) > 18 else s['Name'])
  if name: more.append((s['IATA'], a, name)); used.add(s['IATA'])
with open(f'{ROOT}/Sources/FlightCore/AirlineData.swift', 'w', encoding='utf-8') as f:
  f.write("// Made by tools/make_timetable.py from vradarserver/standing-data (CC0). Don't edit by hand.\nenum AirlineData {\n    /// Smaller airlines, busiest first.\n    static let rows = \"\"\"\n" + ''.join(f'    {c}|{a}|{n}\n' for c, a, n in more) + '    """\n}\n')
code = {a: c for a, (c, _) in own.items()} | {a: c for c, a, _ in more} | SOLD | SHARED

mid = lambda v: sorted(v)[(len(v)-1)//2]
outs, ins = defaultdict(list), defaultdict(list)
for r in rows:
  if r[5] and 180 < int(r[5]) < 5400: outs[r[1]].append(int(r[5]))
  if r[6] and 60 < int(r[6]) < 3600: ins[r[2]].append(int(r[6]))
tout = {a: mid(v)/60 for a, v in outs.items() if len(v) > 5}; tin = {a: mid(v)/60 for a, v in ins.items() if len(v) > 5}
lettered = [f for f in files if any(re.search('[A-Z]', r[0][3:]) for r in csv.reader(open(f)))]; full = len(files)/max(1, len(lettered))
# New planes are sometimes filed under the plane that had their registration before. One lone airframe of a type in a big fleet, or a propeller plane
# keeping up with jets, is that mistake: the flight stays and its type goes.
fleet = defaultdict(set)
for r in rows: fleet[r[0][:3], r[7]].add(r[8])
size = Counter()
for (a, _), v in fleet.items(): size[a] += len(v)
PROP = {'DH8A', 'DH8B', 'DH8C', 'DH8D', 'AT43', 'AT45', 'AT46', 'AT72', 'AT75', 'AT76', 'SF34', 'JS41', 'B190', 'C208', 'SW4'}
def kind(r):
  if size[r[0][:3]] >= 15 and len(fleet[r[0][:3], r[7]]) < 2 or r[7] in PROP and int(r[4])-int(r[3]) > 3.6*3600: return ''
  return r[7]
group = defaultdict(list)
for r in rows:
  a = r[0][:3]; r[0] = a + (r[0][3:].lstrip('0') or '0')
  if a not in code or r[1] not in zone or r[2] not in zone: continue
  # From wheels to gates: the taxi seen that day, or the airport's usual one.
  off = int(r[3])-60*(int(r[5])/60 if r[5] and 180 < int(r[5]) < 5400 else tout.get(r[1], 14)); on = int(r[4])+60*(int(r[6])/60 if r[6] and 60 < int(r[6]) < 3600 else tin.get(r[2], 6))
  if not 900 < on-off < 72000: continue
  d = datetime.fromtimestamp(off, timezone.utc).astimezone(zone[r[1]]); group[a, r[0][3:], r[1], r[2]].append((d.hour*60+d.minute, on-off, kind(r), off))
lines, dep, arr = defaultdict(list), Counter(), Counter()
for (a, n, o, e), v in group.items():
  # Around midnight 23:55 and 00:05 are neighbours. Late runs are more common than early ones, so lean to the earlier side.
  base = v[0][0]; t = mid([(x[0]-base+720) % 1440-720 for x in v])+base; block = mid([x[1] for x in v]); t = round(t/5)*5 % 1440
  z = datetime.fromtimestamp(v[-1][3], timezone.utc); shift = (z.astimezone(zone[e]).utcoffset()-z.astimezone(zone[o]).utcoffset()).total_seconds()/60
  land = int(round((t+block/60+shift)/5)*5) % 1440; plain = n.isdigit(); days = min(len(files), len(v)*(1 if plain else full)); dep[o] += days; arr[e] += days
  lines[code[a], a].append((int(n) if plain else 99999, f"{int(n) if plain else '-'} {o} {e} {t} {land} {(Counter(x[2] for x in v if x[2]).most_common(1) or [('-', 0)])[0][0]} {round(days)}"))
D = len(files); names = sorted(os.path.basename(f)[:10] for f in files)
# How busy each airport is counts every flight number seen there, even when nobody saw the other end. Some days have hours missing, so it's the middle day.
daily = [(Counter(), Counter()) for _ in files]
for f, (do, di) in zip(files, daily):
  for r in csv.reader(open(f)):
    if re.match(r'[A-Z]{3}\d', r[0]): do[r[1]] += 1; di[r[2]] += 1
middle = lambda a, i: sorted(d[i][a] for d in daily)[D//2]
totals = [sum(d[0].values()) for d in daily]; whole = sum(totals)/max(totals)
text = f"# {names[0]} {names[-1]} {D} {whole:.2f}\n" + ''.join(f"@ {a} {round(tout.get(a, 0))} {round(tin.get(a, 0))} {max(round(dep[a]/D), middle(a, 0))} {max(round(arr[a]/D), middle(a, 1))}\n" for a in sorted(set(dep) | set(arr)) if dep[a]+arr[a] >= D)
for (c, a), l in sorted(lines.items()): text += f"* {c} {a}\n" + ''.join(x+'\n' for _, x in sorted(l))
# Numbers that weren't in the air on those days.
iata = {r['icao_code'] or r['gps_code'] or r['ident']: r['iata_code'] for r in csv.DictReader(open(f'{sys.argv[1]}/ourairports.csv', encoding='utf-8')) if r['iata_code'] in zone}
timed = {(code[a], n) for (a, n, _, _) in group if n.isdigit()}; extra = defaultdict(set)
for a, c in code.items():
  f = f'{sys.argv[1]}/routes/{a}.csv'
  if not os.path.exists(f): continue
  for r in csv.DictReader(open(f, encoding='utf-8-sig')):
    n = r['Number']; stops = [iata.get(x) for x in r['AirportCodes'].split('-')]
    if not n.isdigit() or not 0 < int(n) < 10000 or (c, str(int(n))) in timed or None in stops: continue
    for o, e in zip(stops, stops[1:]):
      if o != e: extra[c].add((int(n), o, e))
more_text = ''.join(f'* {c}\n' + ''.join(f'{n} {o} {e}\n' for n, o, e in sorted(v)) for c, v in sorted(extra.items()))
print(sum(map(len, extra.values())), 'more routes')
def pack(name, text):
  z = zlib.compressobj(9, zlib.DEFLATED, -15); raw = z.compress(text.encode())+z.flush(); open(f'{ROOT}/Data/{name}.z', 'wb').write(raw); print(name, len(text)//1024, 'KB as text', len(raw)//1024, 'KB packed')
pack('Timetable', text); pack('Routes', more_text)
print(len(rows), 'flights', sum(map(len, lines.values())), 'legs', len(more), 'more airlines'); print(dep.most_common(12))
