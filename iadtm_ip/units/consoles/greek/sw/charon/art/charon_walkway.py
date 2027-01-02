#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""The walkway between the two buildings of Charon's hospital: charon_walkway.py [<sheet.png>] writes its pictures into pictures/walkway.

It is L by 480 dots. Glass and roof are whole where he comes out, and mostly gone where he goes in. Behind it and below it is the
city. All of it is made with the means of charon_street.py, and has one set of 256 colours; glass has an alpha of its own."""
import json, os, sys
os.environ.setdefault("HI", "2")
import numpy as np
from PIL import Image, ImageDraw
import charon_street as s
from charon_works import box, fill, glow
AGAIN = "AGAIN" in os.environ                     # How it is when he comes back over it: more has broken off. Only what is different gets a picture of its own
HERE = os.path.dirname(os.path.abspath(__file__)) + "/pictures/walkway"
X,Y=s.X,s.Y; L=1600; s.RUIN[:]=.2+.8*s.step(X,500,1500); BACK,DECK,EDGE,END=284,338,434,458
ab=np.zeros((s.H,s.W))
# deck: steel plates with rubber tiles on them, wet
d=(Y>=DECK)&(Y<EDGE)&(X<L); c=np.array((84,88,90))+(s.big*6+s.fine*3+s.mid*3)[...,None]; s.col[d]=c[d]; s.hgt[d]=(s.fine*.35+s.big*.3)[d]; j=d&((X%100<1.6)|(np.abs((Y-DECK)%32)<1.1)); s.mix(j,(30,31,35),.85); s.hgt[j]-=1.8
e,_=s.cells(420,5,(DECK-20,EDGE+20)); k=d*(1-s.step(e,.5,1.9))*s.step(s.noise(34)+s.RUIN*.9,.9,1.5); s.mix(k,(22,22,25),.9); s.hgt[:]-=k*2.5
p=d*s.step(s.big+s.noise(14)*.4,.25,.55); s.wet[:]=np.maximum(s.wet,p); s.mix(p,(30,33,42),.6); s.mix(d*s.step(s.noise(9)+s.noise(28),1.8,2.8),(30,28,30),.7); s.wet[d]=np.maximum(s.wet[d],.28)
for y in (DECK+13,EDGE-13): s.mix(d&(np.abs(Y-y)<2)&(s.fine*.5+s.mid*.6>-.6),(150,122,58),.6)
ab[d]=255
# railing behind: a handrail, wires, and a low kick plate; the city goes on behind it
q=(Y>=DECK-13)&(Y<DECK)&(X<L); fill(q,(92,98,98),0,3); s.mix(q*s.step(s.noise(7)+s.noise(20)+s.RUIN,1.9,2.9),(98,54,32),.85); s.mix(q*s.step(Y,DECK-7,DECK),(26,26,29),.7); ab[q]=255
r=(Y>=BACK-9)&(Y<BACK-1)&(X<L); fill(r,(116,122,124)); s.hgt[r]=(np.sqrt(np.clip(1-((Y-BACK+5)/4.2)**2,0,1))*3)[r]; s.mix(r*s.step(s.noise(6)+s.RUIN,1.5,2.4),(98,54,32),.8); ab[r]=255
sag=np.clip(s.RUIN-.45,0,1)*9*np.abs(np.sin((X-112)/200*np.pi))
for k in range(4): w=(np.abs(Y-BACK-9-k*11-sag*(.4+.3*k))<1)&(X<L)&(Y<DECK); fill(w,(104,110,114)); ab[w]=255
# edge in front: beam with rivets, and its shadowed underside
q=(Y>=EDGE)&(Y<END)&(X<L); fill(q,(72,78,80),0,3); s.hgt[q&(Y<EDGE+5)]=2; s.mix(q&(np.abs(Y-EDGE-6)<1),(22,23,26),.9); s.mix(q&((X%25-12)**2+(Y-EDGE-15)**2<4),(118,122,120),.9); s.mix(q*s.step(s.noise(8)+s.noise(24)+s.RUIN*.7,1.7,2.7),(94,52,30),.85); s.mix(q*s.step(Y,END-9,END),(14,14,17),.8); ab[q]=255
# what the bridge lost
for x0,w,dp in ((694,70,30),(1216,120,46))+(((430,90,38),(846,100,46)) if AGAIN else ()):
    n=s.mid*3+(s.noise(9)*5 if x0 in (694,1216) else 4*np.sin(X*.21+Y*.13)+3*np.sin(Y*.37-X*.09)); m=(np.abs(X-x0-w/2)+np.maximum(0,EDGE-Y)*.9*w/dp/2+n<w/2)&(Y>EDGE-dp)&(Y<END+1); rim=(np.abs(X-x0-w/2)+np.maximum(0,EDGE-Y)*.9*w/dp/2+n<w/2+4)&(Y>EDGE-dp-4)&(Y<END)&~m; s.mix(rim,(24,23,25),.9); ab[m]=0
    for i in range(5): x=x0+w*(.2+.15*i); b=(np.abs(X-x-3*np.sin(Y*.12+i))<1.3)&(Y>EDGE-dp-2)&(Y<EDGE-6+i*5%17)&m; fill(b,(104,64,42)); ab[b]=255
for x0,x1 in ((1010,1078),):                                                       # A piece of the parapet is gone
    m=(X>x0+s.mid*2+s.noise(7)*3)&(X<x1+s.mid*2+s.noise(7)*3)&(Y<DECK+1)&(Y>BACK-12)&(Y<DECK-4+s.mid*2); ab[m]=0; h=(np.abs(Y-BACK+4-(X-x0)*.55)<3.4)&(X>=x0-2)&(X<x0+44); fill(h,(110,104,98)); s.hgt[h]=1; ab[h]=255
if AGAIN:
    for x0,x1 in ((236,352),(676,760)):                                         # Without noise(): all the rest has to stay as it was
        j=4*np.sin(Y*.35)+3*np.sin(Y*.9+1); m=(X>x0+j)&(X<x1-j)&(Y<DECK-4+s.mid*2)&(Y>BACK-12); ab[m]=0; h=(np.abs(Y-BACK+4-(X-x0)*.7)<3.4)&(X>=x0-2)&(X<x0+40); fill(h,(110,104,98)); s.hgt[h]=1; ab[h]=255
# ribs, and the panes between them
POST=(200,400,600,800,1000,1200,1400); g=np.zeros_like(ab)
for i,x in enumerate((112,*POST)):
    x1=(112,*POST,1490)[i+1]; a=(X>x+6)&(X<x1-6)&(Y>=44)&(Y<BACK-9); how=((1,3,3,3,3,3,3,3) if AGAIN else (0,1,2,3,2,3,3,3))[i]
    if how<3:
        gl=np.full_like(ab,9.); gl+=24*((np.abs((X-x)+(Y-44)*.6-90)<14)|(np.abs((X-x)+(Y-44)*.6-122)<4))
        if how:
            rr=np.random.default_rng(i+3); cx,cy=x+rr.uniform(70,130),rr.uniform(110,170); t=np.arctan2(Y-cy,X-cx); D=np.hypot(X-cx,Y-cy); ang=np.sort(np.linspace(-3.14,3.14,15)[:-1]+rr.normal(0,.13,14)); reach=rr.uniform(70,230,14); m=np.zeros_like(ab); turn=lambda v:(v+np.pi)%(2*np.pi)-np.pi
            for w,R in zip(ang,reach): m=np.maximum(m,(np.abs(turn(t-w)*D)<.62)*(np.abs(turn(t-w))<.5)*(D<R)*(1-.6*D/R))
            A2=np.r_[ang[-1]-2*np.pi,ang,ang[0]+2*np.pi]
            for R in (18,44,84): v=R*rr.uniform(.7,1.3,14); q=np.interp(t,A2,np.r_[v[-1],v,v[0]]); m=np.maximum(m,(np.abs(D-q)<.6)*.6*(rr.random(15)[np.clip(np.searchsorted(ang,t),0,14)]<.6))
            gl=np.maximum(gl,m*105)
            if how==2:
                v=rr.uniform(38,104,14); v[::3]*=.7; pts=[(cx+R*np.cos(w),cy+R*np.sin(w)) for w,R in zip(ang,v)]; im=Image.new("L",(s.W,s.H)); ImageDraw.Draw(im).polygon(pts,fill=1); hole=np.asarray(im)>0; im=Image.new("L",(s.W,s.H)); ImageDraw.Draw(im).line(pts+pts[:1],fill=1,width=1); gl=np.where(hole,0,gl); gl=np.where(np.asarray(im)>0,120,gl)
        g=np.where(a,gl,g)
    else:
        rr=np.random.default_rng(i*20); im=Image.new("L",(s.W,s.H)); dr=ImageDraw.Draw(im); bx=x+6
        while bx<x1-14:                                 # What is left in the frame: low, slanted pieces
            w=rr.uniform(14,40); h=rr.uniform(4,15) if rr.random()<.8 else rr.uniform(20,34); tip=bx+w*rr.uniform(-.1,1.1); dr.polygon([(bx,BACK-9),(tip,BACK-9-h),(tip+rr.uniform(3,9),BACK-9-h*rr.uniform(.5,.8)),(bx+w,BACK-9)],fill=1); bx+=w+rr.uniform(6,46)
        for c0 in ((x+6,44,1,1),(x1-6,44,-1,1)):
            if rr.random()<.7: u,v=rr.uniform(14,40),rr.uniform(16,60); dr.polygon([(c0[0],44),(c0[0]+c0[2]*u,44),(c0[0]+c0[2]*u*.35,44+v*.4),(c0[0],44+v)],fill=1)
        sh=(np.asarray(im)>0)&a; rim=sh&~np.roll(sh,1,0); g=np.where(sh,34,g); g=np.where(rim,120,g)
glass=(g>0)&(ab==0); s.own[glass]=(168,190,204); ab=np.where(glass,g,ab)
def bar(m,h=0): fill(m,(86,92,94),None,3); s.hgt[m]=h; ab[m]=255
bar((np.abs(Y-38)<6)&(X>100)&(X<1210)|(np.abs(Y-38-np.maximum(0,X-1210)*.22-s.noise(40)*1)<5)&(X>=1210)&(X<1290),2); bar((np.abs(Y-29)<2)&(X>100)&(X<1210),0); bar((np.abs(Y-38)<6)&(X>1392)&(X<1500),2)
for i,x in enumerate((112,*POST,1488)):
    b=(np.abs(X-x)<6)&(Y>=(0 if x!=1200 else 30))&(Y<DECK-2); bar(b); s.hgt[b]=(np.sqrt(np.clip(1-((X-x)/6.5)**2,0,1))*5)[b]; s.mix(b*s.step(s.noise(8)+s.noise(22)+s.RUIN*.6,1.5,2.6),(98,54,32),.85); f=(np.abs(X-x)<11)&(Y>=DECK-8)&(Y<DECK+2); bar(f,2)
# the two buildings
for x0,x1,ruin in ((0,106,0),(1494,1600,1)):
    m=(X>=x0)&(X<x1)&(Y<DECK); w=s.wall(x0,x1,"stone",np.zeros(s.W),(104,104,98) if not ruin else (84,80,76)); m=(X>=x0)&(X<x1)&(Y<DECK); ab[m]=255; cx=(x0+x1)/2; T=DECK-98; q=box(cx-36,T-6,cx+36,DECK); fill(q,(58,64,68)); s.hgt[q]=2; q=box(cx-31,T,cx+31,DECK); fill(q,(16,17,20)); s.hgt[q]=0        # 98 dots: he is 65
    for side in (-1,1):                             # Two leaves of painted steel, each with a window, a bar to push and a plate for feet and beds
        a,b=(cx-30.5,cx-.8) if side<0 else (cx+.8,cx+30.5)
        if ruin and side>0: glow(box(cx,T,cx+31,DECK-1),(10,10,13)); continue                 # This one is gone
        q=box(a,T+1,b,DECK-1); fill(q,(70,92,92) if not ruin else (62,76,76)); s.hgt[q]=1.6; s.mix(q&((X<a+1.5)|(X>b-1.5)|(Y<T+2.5)),(38,50,52),.7)
        w=box(a+7,T+12,b-7,T+44); fill(box(a+5,T+10,b-5,T+46),(44,54,56)); s.hgt[box(a+5,T+10,b-5,T+46)]=2.4
        if ruin: glow(w,(18,20,26)); s.mix(w&(np.abs((X-a-7)*1.7-(Y-T-12))<1.2)|w&(np.abs((b-7-X)*.9-(Y-T-20))<1),(120,136,144),.6)
        else: glow(w,(172,182,158)); glow(w&((np.abs((X-np.floor(a))%6-3)<.5)|(np.abs((Y-T)%6-3)<.5)),(132,142,126)); glow(w&(Y>T+36-(X-a-7)*.3),(122,134,122))      # Wired glass, and a corridor behind it
        q=box(a+4,T+55,b-4,T+60); fill(q,(128,132,128)); s.hgt[q]=4; s.mix(q&(Y>T+58),(40,44,46),.7); q=box(a+2,DECK-20,b-2,DECK-3); fill(q,(96,102,104)); s.hgt[q]=2; s.mix(q*s.step(s.big+s.fine*.4,.2,.9),(50,46,42),.6)
    if not ruin: s.lamps.append((cx,344,90,.5,(1.1,1.12,.95)))
    fill(box(cx-26,T-25,cx+26,T-10),(30,58,46) if not ruin else (30,38,36)); s.hgt[box(cx-26,T-25,cx+26,T-10)]=3; G=T-17.5
    if not ruin: glow(box(cx-18,G-2,cx+8,G+2),(150,220,170)); glow((np.abs(Y-G)<7-(X-cx-8)*.7)&(X>=cx+8)&(X<cx+18)&(np.abs(Y-G)<7),(150,220,170))
    bm=(Y>=DECK)&(Y<480)&(X>=x0)&(X<x1)&(Y>=END); fill(bm,(58,58,58)); ab[bm]=255
for x,y,r,k in ((320,430,190,.20),(700,460,190,.34),(1040,300,200,.34),(1260,440,190,.5),(1400,300,170,.34)): s.lamps.append((x,y,r,k,(1.7,.86,.42)))
for x,y,w in ((430,350,7),(470,372,5),(820,344,6),(880,392,5),(1090,362,8),(1130,340,5),(1330,380,6)):   # Glass on the floor
    for i in range(9): rr=np.random.default_rng(int(x+i)); gx,gy=x+rr.normal()*26,y+rr.normal()*9; t=(np.abs(X-gx)+np.abs(Y-gy)*1.8<w*rr.uniform(.3,.9))&d; s.mix(t,(150,172,184),.55)
o=s.light(); up=np.zeros_like(o); n=EDGE-DECK; o[ab<255]=(70,60,62); up[DECK:EDGE]=o[DECK-n:DECK][::-1]; gloss=(np.clip(s.wet*.5,0,.5)*d)[...,None]; o=o*(1-gloss*.3)+up*gloss*.6

o[glass]=(168,190,204); sheet=np.dstack([np.clip(o,0,255),ab])[:480,:L]

def pieces():
    """{name: (picture, x, y)}: what is solid in strips, each pane of glass by itself, and the city at half its size"""
    solid=sheet.copy(); solid[...,3]=(sheet[...,3]>250)*255.0; pane=sheet.copy(); pane[...,3]=np.where(sheet[...,3]>250,0,np.round(sheet[...,3]/17)*17); pane[pane[...,3]<17]=0; out={}
    def cut(n,a,x0,y0,x1,y1):
        q=a[y0:y1,x0:x1]; on=np.argwhere(q[...,3]>0)
        if len(on): (u,v),(p,r)=on.min(0),on.max(0)+1; out[n]=(q[u:p,v:r].copy(),x0+v,y0+u)
    cut("left",solid,0,0,106,480); cut("right",solid,1494,0,1600,480)
    for k in range(5): cut(f"deck{k}",solid,max(106,320*k),326,min(1494,320*k+320),480)
    for k in range(5): x0,x1=max(106,320*k),min(1494,320*k+320); cut(f"rail{k}",solid,x0,270,x1,326); cut(f"roof{k}",solid,x0,24,x1,60)
    for i,x in enumerate((112,*POST,1488)): cut(f"post{i}",solid,max(106,x-12),0,min(1494,x+12),326)
    for i,x in enumerate((112,*POST)): cut(f"pane{i}",pane,x+6,40,(*POST,1490)[i]-4,276)
    return out
def main():
    if AGAIN: np.save(sys.argv[1],np.array([pieces()],object),allow_pickle=True); return
    import subprocess; q=subprocess.Popen([sys.executable,__file__,HERE+"/../again.npy"],env=dict(os.environ,AGAIN="1")); P=pieces(); assert not q.wait(); B=np.load(HERE+"/../again.npy",allow_pickle=True)[0]; os.remove(HERE+"/../again.npy")
    same=lambda n:n in P and P[n][0].shape==B[n][0].shape and np.abs(P[n][0]-B[n][0]).max()<1.5 and P[n][1:]==B[n][1:]; gone=[n for n in P if n not in B]; print("again:",", ".join(n for n in B if not same(n)),"; gone:",gone)
    os.makedirs(HERE,exist_ok=True); [os.remove(f"{HERE}/{f}") for f in os.listdir(HERE)]
    one=np.concatenate([a[...,:3][a[...,3]>250] for n,(a,*_) in P.items() if not n.startswith("pane")]); one=one[:len(one)//600*600]
    pal=Image.fromarray(one.reshape(-1,600,3).astype(np.uint8),"RGB").quantize(236,method=2,kmeans=1,dither=0); at={}; size=0
    for n,(a,x,y) in [*P.items(),*(("again_"+n,v) for n,v in B.items() if not same(n))]:
        if "pane" in n: q=a.astype(np.uint8); q[q[...,3]>0,:3]=(168,190,204); q[...,3]=np.where(q[...,3]>0,np.clip(np.round(q[...,3]/34)*34,34,136),0)
        else: q=np.dstack([np.asarray(Image.fromarray(a[...,:3].astype(np.uint8),"RGB").quantize(palette=pal,dither=0).convert("RGB")),a[...,3].astype(np.uint8)])
        q=q.copy(); q[q[...,3]==0]=0; Image.fromarray(q,"RGBA").save(f"{HERE}/{n}.png",optimize=True); at[n]=(int(x),int(y)); size+=q.shape[0]*q.shape[1]
    json.dump(at,open(f"{HERE}/where.json","w"),indent=0); print(len(P),"pictures,",size,"bytes")
    json.dump([("again_" if not same(n) else "")+n for n in B],open(f"{HERE}/again.json","w"))
    if len(sys.argv)>1:
        def whole(names): w=Image.new("RGBA",(L,480),(40,36,44,255)); [w.alpha_composite(Image.open(f"{HERE}/{n}.png"),at[n]) for n in names]; return w.convert("RGB")
        z=Image.new("RGB",(L,960)); z.paste(whole([n for n in at if not n.startswith("again_")]),(0,0)); z.paste(whole(json.load(open(f"{HERE}/again.json"))),(0,480)); z.save(sys.argv[1])
if __name__=="__main__": main()
