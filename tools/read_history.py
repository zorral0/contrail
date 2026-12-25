"""Reads one day of adsb.lol's open flight history (ODbL) as a stream and notes every airline flight in it.

    python3 -I tools/read_history.py 2026.12.17 <AirportData.swift> <out.csv>

Nothing but the summary is kept: callsign, from, to, wheels up, wheels down, taxi out, taxi in, type, registration (times in UTC seconds, taxi in seconds).
"""
import sys, io, re, json, gzip, tarfile, urllib.request, multiprocessing as mp, threading, math
from collections import Counter

GRID = {}
def load(path):
  for l in open(path, encoding='utf-8'):
    p = l.rstrip('\n').split('|')
    if len(p) >= 7 and re.fullmatch('[A-Z0-9]{3}', p[0]):
      try: la, lo = float(p[4]), float(p[5])
      except ValueError: continue
      GRID.setdefault((math.floor(la), math.floor(lo)), []).append((p[0], la, lo, int(p[7]) if len(p) > 7 and p[7].isdigit() else 1))
def near(la, lo):
  """The airport within 9 km, the bigger one when two are close."""
  best = None
  for i in (-1, 0, 1):
    for j in (-1, 0, 1):
      for c, a, o, big in GRID.get((math.floor(la)+i, math.floor(lo)+j), ()):
        d = math.hypot((la-a)*111.2, (lo-o)*111.2*math.cos(math.radians(la)))
        if d < 9 and (best is None or d-big*1.5 < best[0]): best = (d-big*1.5, c)
  return best and best[1]

LINE = re.compile(r'[A-Z]{3}[0-9][0-9A-Z]{0,3}')
def flights(raw):
  try: d = json.loads(gzip.decompress(raw) if raw[:2] == b'\x1f\x8b' else raw)
  except Exception: return []
  t0, tr = d.get('timestamp'), d.get('trace') or []
  if not t0 or len(tr) < 20: return []
  # Cut into hops: a new one starts when readsb says so, after a long gap on the ground, or when the callsign changes on the ground.
  out, hop, name = [], [], None
  def close():
    air = [i for i, p in enumerate(hop) if isinstance(p[3], (int, float))]
    if len(air) < 10: return
    a, b = air[0], air[-1]
    names = Counter(p[8]['flight'].strip() for p in hop if len(p) > 8 and isinstance(p[8], dict) and p[8].get('flight'))
    call = next((n for n, _ in names.most_common() if LINE.fullmatch(n)), None)
    if not call: return
    first, last = hop[a], hop[b]
    if first[3] > 13000 or last[3] > 13000: 
      o = near(first[1], first[2]) if first[3] <= 13000 else None; e = near(last[1], last[2]) if last[3] <= 13000 else None
    else: o, e = near(first[1], first[2]), near(last[1], last[2])
    if not o and not e or o == e: return
    def moving(ps): return [p[0] for p in ps if p[3] == 'ground' and isinstance(p[4], (int, float)) and 2 < p[4] < 45]
    out_m = [x for x in moving(hop[:a]) if first[0]-x < 5400]; in_m = [x for x in moving(hop[b+1:]) if x-last[0] < 3600]
    out.append((call, o or '', e or '', int(t0+first[0]) if o else '', int(t0+last[0]) if e else '', int(first[0]-out_m[0]) if o and out_m else '', int(in_m[-1]-last[0]) if e and in_m else '', d.get('t') or '', d.get('r') or ''))
  prev = None
  for p in tr:
    if prev is not None and ((p[6] or 0) & 2 or (p[0]-prev[0] > 2700 and (prev[3] == 'ground' or isinstance(prev[3], (int, float)) and prev[3] < 9000))): close(); hop = []
    hop.append(p); prev = p
  close(); return out

class Parts(io.RawIOBase):
  """The release's pieces read end to end as one file."""
  def __init__(s, urls): s.urls, s.f = list(urls), None
  def readable(s): return True
  def readinto(s, b):
    while True:
      if s.f is None:
        if not s.urls: return 0
        s.f = urllib.request.urlopen(s.urls.pop(0), timeout=120)
      x = s.f.read(len(b))
      if x: b[:len(x)] = x; return len(x)
      s.f = None

if __name__ == '__main__':
  day, airports, dest = sys.argv[1:4]; load(airports); print(sum(map(len, GRID.values())), 'airports', flush=True)
  r = json.load(urllib.request.urlopen(f'https://api.github.com/repos/adsblol/globe_history_{day[:4]}/releases/tags/v{day}-planes-readsb-prod-0', timeout=60))
  urls = sorted(a['browser_download_url'] for a in r['assets']); room = threading.Semaphore(600); n = 0
  with mp.get_context('fork').Pool(max(2, mp.cpu_count()-3)) as pool, open(dest, 'w') as f, tarfile.open(fileobj=io.BufferedReader(Parts(urls), 1 << 20), mode='r|') as tar:
    lock = threading.Lock()
    def done(rows):
      room.release()
      with lock: f.writelines(','.join(map(str, x))+'\n' for x in rows)
    for m in tar:
      if m.isfile() and 'trace_full' in m.name:
        room.acquire(); pool.apply_async(flights, (tar.extractfile(m).read(),), callback=done, error_callback=lambda e: (room.release(), print('bad', e))); n += 1
        if n % 10000 == 0: print(n, flush=True)
    pool.close(); pool.join()
  print('done', n, 'aircraft', flush=True)
