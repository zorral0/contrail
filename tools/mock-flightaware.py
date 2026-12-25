# Stand-in for FlightAware on this computer, shaped like its published format, and for the free sources: radar, FAA and weather stations.
# Listens on 127.0.0.1 only.
import json,math,sys
from datetime import datetime,timedelta,timezone
from http.server import BaseHTTPRequestHandler,HTTPServer
from urllib.parse import urlparse,parse_qs
now=datetime.now(timezone.utc).replace(second=0,microsecond=0)
z=lambda d:d and d.strftime('%Y-%m-%dT%H:%M:%SZ')
P={'ORD':'KORD','YYZ':'CYYZ','YVR':'CYVR','YUL':'CYUL','SFO':'KSFO','LHR':'EGLL'}
def F(id,op,code,n,o,d,out,mins,late,tail,typ,inb=None,air=False,**k):
    t=timedelta(minutes=1); s=now+timedelta(minutes=out); l=late*t
    r=dict(ident=op+n,ident_icao=op+n,ident_iata=code+n,fa_flight_id=id,operator_iata=code,flight_number=n,registration=tail,inbound_fa_flight_id=inb,aircraft_type=typ,status='Scheduled',cancelled=False,diverted=False,
     origin=dict(code=P[o],code_iata=o),destination=dict(code=P[d],code_iata=d),gate_origin=None,gate_destination=None,terminal_origin=None,terminal_destination=None,baggage_claim=None,
     scheduled_out=z(s),estimated_out=z(s+l),actual_out=z(s+l) if air else None,scheduled_off=z(s+14*t),estimated_off=z(s+l+16*t),actual_off=z(s+l+16*t) if air else None,
     scheduled_on=z(s+(mins-8)*t),estimated_on=z(s+l+(mins-9)*t),actual_on=None,scheduled_in=z(s+mins*t),estimated_in=z(s+l+mins*t),actual_in=None)
    r.update(k); return r
ALL=[F('ACA121-1','ACA','AC','121','YYZ','YVR',100,305,35,'C-FGDT','B38M','ACA418-1',gate_origin='D41',terminal_origin='1',gate_destination='C48',terminal_destination='M'),
 F('ACA418-1','ACA','AC','418','YUL','YYZ',-20,85,28,'C-FGDT','B38M',None,True),
 F('ACA850-1','ACA','AC','850','LHR','YYZ',-300,480,12,'C-FRSI','B789',None,True,gate_destination='E77',terminal_destination='1',baggage_claim='9')]
LOG=[]
# Radar: two planes on their way, one of them a friend's. Each has a full path with a gap where nobody could see it.
C={'YYZ':(43.677,-79.631),'YVR':(49.194,-123.184),'LHR':(51.471,-0.462),'YUL':(45.470,-73.741),'SFO':(37.619,-122.375),'HND':(35.552,139.780)}
SKY=[('c01850','ACA850','C-FRSI','B789','LHR','YYZ',-284,464),('c01418','ACA418','C-FGDT','B38M','YUL','YYZ',-6,62),('a83711','UAL837','N26909','B789','SFO','HND',-190,650)]
def arc(a,b,f):
    r=math.radians; (p,q),(u,v)=[(r(x),r(y)) for x,y in (C[a],C[b])]
    d=2*math.asin(math.sqrt(math.sin((u-p)/2)**2+math.cos(p)*math.cos(u)*math.sin((v-q)/2)**2)); A=math.sin((1-f)*d)/math.sin(d); B=math.sin(f*d)/math.sin(d)
    x=A*math.cos(p)*math.cos(q)+B*math.cos(u)*math.cos(v); y=A*math.cos(p)*math.sin(q)+B*math.cos(u)*math.sin(v); w=A*math.sin(p)+B*math.sin(u)
    return math.degrees(math.atan2(w,math.hypot(x,y))),math.degrees(math.atan2(y,x))
def at(s,m):
    n=s[7]; f=min(1,max(0,m/n)); la,lo=arc(s[4],s[5],f); e=min(f,1-f)*n
    return round(la+1.6*math.sin(f*math.pi),4),round(lo,4),int(min(38000,1200+e*1750)),round(min(488,190+e*14)+9*math.sin(m/9),1)
def free(p):
    t=datetime.now(timezone.utc)
    if p[0]=='radar':
        s=next((s for s in SKY if p[-1] in (s[0],s[1],s[2])),None); m=s and (t-now).total_seconds()/60-s[6]
        if 'trace' in p:
            if not s: return None
            rows=[[0,*C[s[4]],'ground',9.0,0,0,0,{'flight':s[1]+' '}]]+[[60+k*60,*at(s,k),260.0,0,0,{'flight':s[1]+' '} if k%9==0 else None] for k in range(0,int(m)+1) if not .34<k/s[7]<.52]
            return 'application/json',json.dumps({'icao':s[0],'r':s[2],'t':s[3],'timestamp':t.timestamp()-m*60-60,'trace':rows})
        if not s: return 'application/json',json.dumps({'ac':[],'now':t.timestamp()*1000})
        la,lo,h,g=at(s,m); return 'application/json',json.dumps({'now':t.timestamp()*1000,'ac':[{'hex':s[0],'flight':s[1]+'  ','r':s[2],'t':s[3],'alt_baro':h,'gs':g,'track':270.0,'lat':la,'lon':lo,'seen_pos':1.2}]})
    if p[0]=='metar':
        o=int(t.timestamp())-900; W=[('CYYZ',-4,'+SN BLSN',.4,24,38,500),('CYYC',-19,'-SN',1.2,9,None,1800),('EGLL',5,'FG',.1,3,None,100),('KSFO',12,'',10,14,None,900),('KEWR',21,'TSRA',2,18,36,1400),('KDEN',3,'','10+',31,49,None),('RJTT',9,'','6+',8,None,None),('VIDP',11,'FG',.2,2,None,None),('CYVR',7,'-RA',6,8,None,2200)]
        return 'application/json',json.dumps([dict(icaoId=a,obsTime=o,temp=c,wxString=x or None,visib=v,wspd=w,wgst=g,clouds=[dict(cover='OVC',base=b)] if b else []) for a,c,x,v,w,g,b in W])
    if p[-1]=='airport-events': return 'application/json',json.dumps([{'airportId':'SFO','airportConfig':{'arrivalRunwayConfig':'28L/28R','departureRunwayConfig':'01L/01R','arrivalRate':36},'deicing':None},{'airportId':'DEN','airportConfig':None,'deicing':{'eventTime':'x','expTime':'y'}}])
    return 'text/xml','<AIRPORT_STATUS_INFORMATION><Delay_type><Name>Ground Stop Programs</Name><Ground_Stop_List><Program><ARPT>EWR</ARPT><Reason>thunderstorms</Reason><End_Time>8:15 pm EST</End_Time></Program></Ground_Stop_List></Delay_type><Delay_type><Name>Ground Delay Programs</Name><Ground_Delay_List><Ground_Delay><ARPT>SFO</ARPT><Reason>low ceilings</Reason><Avg>47 minutes</Avg><Max>2 hours and 8 minutes</Max></Ground_Delay></Ground_Delay_List></Delay_type><Delay_type><Name>General Arrival/Departure Delay Info</Name><Arrival_Departure_Delay_List><Delay><ARPT>DCA</ARPT><Reason>TM Initiatives:MIT:VOL</Reason><Arrival_Departure Type="Departure"><Min>16 minutes</Min><Max>30 minutes</Max><Trend>Increasing</Trend></Arrival_Departure></Delay></Arrival_Departure_Delay_List></Delay_type></AIRPORT_STATUS_INFORMATION>'
class H(BaseHTTPRequestHandler):
    def log_message(s,*a): pass
    def do_GET(s):
        u=urlparse(s.path); p=[x for x in u.path.split('/') if x and x!='aeroapi']; q={k:v[0] for k,v in parse_qs(u.query).items()}
        print(s.path, s.headers.get('x-apikey'),flush=True)
        def out(c,b): b=json.dumps(b).encode(); s.send_response(c); s.send_header('Content-Type','application/json; charset=UTF-8'); s.send_header('Content-Length',str(len(b))); s.end_headers(); s.wfile.write(b)
        if p[0]=='free':
            r=free(p[1:])
            if not r: return out(404,{})
            b=r[1].encode(); s.send_response(200); s.send_header('Content-Type',r[0]); s.send_header('Content-Length',str(len(b))); s.end_headers(); return s.wfile.write(b)
        if s.headers.get('x-apikey')!='test': return out(401,{'title':'Unauthorized','status':401})
        if p[0]=='account': return out(200,{'total_calls':9,'total_cost':0.37})
        if p[0]=='airports' and p[-1].startswith('scheduled_'):
            dep=p[-1]=='scheduled_departures'; O=['YVR','SFO','LHR','YUL']
            L=[F('B%d'%i,c,d2,n,p[1] if dep else o,o if dep else p[1],20+i*17 if dep else 20+i*17-120,120,l,'C-X','B789',gate_origin=g,gate_destination=g,cancelled=l==99,status='Cancelled' if l==99 else 'Scheduled') for i,(c,d2,n,o,l,g) in enumerate([('ACA','AC','101',O[0],0,'D20'),('UAL','UA','512',O[1],25,'F61'),('BAW','BA','92',O[2],8,None),('ACA','AC','420',O[3],99,'D31'),('ACA','AC','856',O[2],0,'E73')])]
            return out(200,{p[-1]:L,'num_pages':1})
        if p[0]=='airports': return out(200,{'airport':'CYYZ','category':'weather','color':'yellow','delay_secs':1500,'reasons':[{'category':'weather','color':'yellow','delay_secs':1500,'reason':'low visibility'}]}) if p[1]=='YYZ' else out(200,{'airport':p[1],'category':'','color':'green','delay_secs':0,'reasons':[]})
        if p[0]=='flights' and p[-1]=='position': return out(200,{'last_position':{'latitude':58.2,'longitude':-42.0,'altitude':380,'groundspeed':462,'heading':268,'timestamp':z(now-timedelta(minutes=2))}})
        if p[0]=='flights':
            f=[x for x in ALL if p[1] in (x['fa_flight_id'],x['ident'])]; return out(200,{'links':None,'num_pages':1,'flights':f})
        if p[0]=='schedules':
            a=datetime.fromisoformat(p[1].replace('Z','+00:00')); o=q.get('origin','YYZ'); d=q.get('destination','YVR'); L=[]
            for i,(c,n,h,t) in enumerate([('AC','103',12.1,'B38M'),('WS','701',13.0,'B38M'),('AC','111',17.5,'B789'),('PD','301',19.2,'E295'),('AC','127',23.0,'B77W')]):
                if 'flight_number' in q and i: continue
                if 'flight_number' in q: n=q['flight_number']; h=30
                t0=a+timedelta(hours=h); L.append(dict(ident=c+n,ident_iata=c+n,ident_icao=c+n,aircraft_type=t,origin_iata=o,destination_iata=d,scheduled_out=z(t0),scheduled_in=z(t0+timedelta(minutes=302)),fa_flight_id=None))
            return out(200,{'links':None,'num_pages':1,'scheduled':L})
        out(404,{'title':'Not found','status':404})
HTTPServer(('127.0.0.1',8931),H).serve_forever()
