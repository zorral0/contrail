import sys,shlex
def parse(path):
    L=open(path,encoding='latin-1').read().split('\n'); i=1; mats=[]; objs=[]
    while i<len(L) and L[i].startswith('MATERIAL'):
        t=shlex.split(L[i]); mats.append({'name':t[1],'rgb':tuple(map(float,t[3:6])),'trans':float(t[-1])}); i+=1
    def rd(i,off):
        o={'name':'','kids':[],'tex':None,'v':[],'s':[],'rep':(1,1),'off':(0,0),'crease':45}
        o['type']=L[i].split()[1]; i+=1; loc=(0,0,0); rot=None; n=0
        while True:
            t=L[i].split(None,1); k=t[0] if t else ''; a=t[1].strip() if len(t)>1 else ''
            if k=='name': o['name']=a.strip('"')
            elif k=='texture': o['tex']=a.strip('"')
            elif k=='texrep': o['rep']=tuple(map(float,a.split()))
            elif k=='texoff': o['off']=tuple(map(float,a.split()))
            elif k=='crease': o['crease']=float(a)
            elif k=='loc': loc=tuple(map(float,a.split()))
            elif k=='rot': rot=list(map(float,a.split()))
            elif k=='data':
                i+=1
            elif k=='numvert':
                m=int(a)
                for j in range(m):
                    p=tuple(map(float,L[i+1+j].split()[:3])); o['v'].append(p)
                i+=m
            elif k=='numsurf':
                for _ in range(int(a)):
                    i+=1; fl=int(L[i].split()[1],16); mat=0; i+=1
                    while not L[i].startswith('refs'):
                        if L[i].startswith('mat'): mat=int(L[i].split()[1])
                        i+=1
                    m=int(L[i].split()[1]); r=[]
                    for j in range(m):
                        q=L[i+1+j].split(); r.append((int(q[0]),float(q[1]),float(q[2])))
                    i+=m; o['s'].append((fl,mat,r))
            elif k=='kids':
                i+=1
                T=(off[0]+loc[0],off[1]+loc[1],off[2]+loc[2])
                if rot and rot!=[1,0,0,0,1,0,0,0,1]: o['rot']=rot
                if rot: o['v']=[(p[0]*rot[0]+p[1]*rot[3]+p[2]*rot[6],p[0]*rot[1]+p[1]*rot[4]+p[2]*rot[7],p[0]*rot[2]+p[1]*rot[5]+p[2]*rot[8]) for p in o['v']]
                o['v']=[(p[0]+T[0],p[1]+T[1],p[2]+T[2]) for p in o['v']]
                if o['v'] or o['name']: objs.append(o)
                for _ in range(int(a)):
                    while i<len(L) and not L[i].startswith('OBJECT'): i+=1
                    if i<len(L): i=rd(i,T)  # some files count more parts than they hold
                return i
            i+=1
    while i<len(L) and not L[i].startswith('OBJECT'): i+=1
    rd(i,(0,0,0)); return mats,objs
def box(v): return [tuple(round(f(p[k] for p in v),1) for k in range(3)) for f in (min,max)] if v else None
if __name__=='__main__':
    for f in sys.argv[1:]:
        m,o=parse(f); print('\n##',f.split('/')[-1],'objs',len(o),'tris',sum(len(s[2])-2 for x in o for s in x['s'] if s[0]&15==0),'textures',{x['tex'] for x in o})
        allv=[p for x in o for p in x['v']]; print(box(allv), 'rot', sum('rot' in x for x in o))
        for x in o: print('  ',x['name'][:34],len(x['s']),x['tex'],box(x['v']))
