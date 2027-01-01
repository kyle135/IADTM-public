#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""A flat stand-in for the city round the walkway of Charon, until the triangle engine draws it: boxes, ray-traced.
charon_walkway.py stores what view() gives. Its camera: 88 m up, 430 dots of focal length, the horizon at row 190."""
import numpy as np
W,H,HOR,FO=640,480,190,430; CAMH=88.
r=np.random.default_rng(12); N=900; PX,PZ=46,50; hmap=np.zeros((N,N),np.float32); kind=np.zeros((N,N),np.int8); bid=np.zeros((N,N),np.int32)
n=0; fires=[]
for bz in range(0,N//PZ):
    for bx in range(0,N//PX):
        for sx in range(2):
            n+=1; x0=bx*PX+sx*18; w=int(r.integers(13,18)); z0=bz*PZ+int(r.integers(0,5)); d=int(r.integers(24,36)); far=bz/(N/PZ)
            h=r.uniform(14,46)+(r.random()<.28)*r.uniform(20,60)*(.4+far)
            if bz<2: h=min(h,40)
            elif bz<7 and r.random()<.42: h=r.uniform(85,150)
            k=int(r.choice((0,0,1,1,1,2,2)))                         # whole, broken, burning
            sl=(slice(z0,min(N,z0+d)),slice(x0,min(N,x0+w))); hh=np.full((d,w),h,np.float32)[:sl[0].stop-z0,:sl[1].stop-x0]
            if k==1:
                yy,xx=np.mgrid[:hh.shape[0],:hh.shape[1]]; t=xx/w+.5*yy/d; hh=h*np.clip(1.15-.75*np.abs(t-r.uniform(0,1.5))-.12*r.random((hh.shape[0]//3+1,hh.shape[1]//3+1)).repeat(3,0).repeat(3,1)[:hh.shape[0],:hh.shape[1]],.25,1)
            hmap[sl]=hh; kind[sl]=k; bid[sl]=n
            if k==2: fires.append((x0+w/2,h,z0,w))
def view(cx):
    X,Y=np.meshgrid(np.arange(W)+.5,np.arange(H)+.5); dx=(X-W/2)/FO; dy=(HOR-Y)/FO; cx=cx+N/2
    t=np.full((H,W),30.); hit=np.zeros((H,W),bool); face=np.zeros((H,W),np.int8); hx=np.zeros((H,W)); hy=hx.copy(); hz=hx.copy(); pi=np.zeros((H,W),int); pj=pi.copy(); ph=hx.copy()
    s=30.
    while s<860:
        ds=.35+s*.0016; s+=ds; x=cx+dx*s; y=CAMH+dy*s; i=np.clip(s,0,N-1).astype(int)*np.ones((H,W),int); j=np.clip(x,0,N-1).astype(int); h=hmap[i,j]; new=~hit&(y<=h)&((x>=0)&(x<N))
        if new.any():
            top=new&(ph>=y-.01)&(np.abs(ph-h)<6)&(ph>0)|new&(h<=0); side=new&~top&(pj!=j)&(pi==i); f=np.where(top,3,np.where(side,2,1)); face[new]=f[new]; hx[new]=x[new]; hy[new]=y[new]; hz[new]=s; hit|=new
        pi,pj,ph=i,j,h
    i=np.clip(hz,0,N-1).astype(int); j=np.clip(hx,0,N-1).astype(int); b=bid[i,j]; k=kind[i,j]; hh=hmap[i,j]; tone=r_tone[b]
    c=np.zeros((H,W,3)); base=np.stack([62+tone*16,60+tone*14,66+tone*12],-1)
    sh=np.select([face==1,face==2,face==3],[.62,.36,.95],1.)[...,None]; c=base*sh
    u=np.where(face==2,hz,hx); v=hh-hy; wu,wv=np.floor(u/2.6),np.floor(v/3.4); win=(face<3)&(hh>0)&((u/2.6)%1>.3)&((v/3.4)%1>.35)&((v/3.4)%1<.85)&(v>2); q=hash3(wu,wv,b)
    c[win]=(20,22,30); lit=win&(q<.045)&(k==0); c[lit]=(206,160,92); hot=win&(k==2)&(q<np.clip(1.0-v/34,0,1)*.8); c[hot]=np.stack([250-60*q,120+60*q-v*2,40+0*q],-1)[hot]; soot=(k==2)&(face<3)&~hot; c[soot]*=np.clip(.35+v/50,0,1)[soot][...,None]
    g=hit&(hh<=0); st=np.array((40,40,46.)); c[g]=st; lane=g&((hx%PX)>40)&(np.abs(hx%PX-43)<.3)&(hz%8<4); c[lane]=(96,92,80)
    car=g&(hash3(np.floor(hx/2.4),np.floor(hz/5),0*b)<.06); c[car]=(70,66,70)
    for fx,fh,fz,fw in fires: d2=((hx-fx)/22)**2+((hz-fz+4)/22)**2; c+=(np.exp(-d2)*hit*np.where(hh<=0,1,.5))[...,None]*np.array((130,56,16))
    fog=1-np.exp(-np.where(hit,hz,2000)/430.); t=np.clip(Y/HOR,0,1); sky=np.stack([40+66*t**2.2,42+40*t**2.4,56+22*t**2],-1); fc=np.array((100,74,70))*(.75+.25*np.clip((Y-60)/150,0,1))[...,None]
    c=np.where(hit[...,None],c*(1-fog[...,None])+fc*fog[...,None],sky)
    vis=[]
    for fx,fh,fz,fw in fires:
        if fz<40: continue
        sx=W/2+(fx-cx)*FO/fz; sy=HOR-(fh-CAMH)*FO/fz
        if fz>40 and -80<sx<W+80 and 0<=int(np.clip(sy,0,H-1))<H:
            p=int(np.clip(sy+6,0,H-1)),int(np.clip(sx,0,W-1)); vis.append((fz,sx,sy,fw*FO/fz,hit[p] and abs(hz[p]-fz)<18))
    yy,xx=Y,X; rr=np.random.default_rng(3); nz=blurn(rr)
    for fz,sx,sy,w,seen in sorted(vis,reverse=True):
        if fz<110: continue
        up=np.clip((sy-yy)/(150*200/fz+40),0,1.3); wd=w*(.34+1.5*up); m=np.clip(1.1-np.abs(xx-sx-up**1.3*210*200/fz-nz*w*.25)/wd,0,1)*(yy<sy+2)*np.clip(.8+nz*.35,0,1)*np.clip(1.25-up,0,1)*(.85*np.exp(-fz/700)); m=np.where(hit&(hz<fz-10),0,m)[...,None]
        c=c*(1-m)+np.array((34,28,30))*m+m*np.exp(-up*9)[...,None]*np.array((120,50,10))
        if seen: fl=np.clip(1-np.abs(xx-sx+nz*w*.12)/(w*.42),0,1)*np.clip(1-(sy-yy)/(w*.9)+nz*.3,0,1)*(yy<sy+2)*(yy>sy-w*1.2); c+=(np.clip(fl*2,0,1))[...,None]*np.array((220,120,36))+ (np.clip(fl*2-1,0,1))[...,None]*np.array((30,90,60))
    return c
def hash3(a,b,c): v=np.sin(a*12.9898+b*78.233+c*37.719)*43758.5453; return v-np.floor(v)
def blurn(rr):
    n=rr.normal(size=(H,W)); f=np.fft.rfft2(n); fy,fx=np.fft.fftfreq(H)[:,None],np.fft.rfftfreq(W)[None]; n=np.fft.irfft2(f*np.exp(-2*np.pi**2*((fy*9)**2+(fx*9)**2)),(H,W)); return n/n.std()
r_tone=np.r_[0,np.random.default_rng(4).normal(size=n+1)]
