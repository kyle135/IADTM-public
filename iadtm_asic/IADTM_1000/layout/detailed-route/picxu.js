const fs=require('fs'),{chromium}=require('playwright');
(async()=>{const d=fs.readFileSync('/root/asic/pl/xu/cells.txt','utf8');
const b=await chromium.launch(),p=await b.newPage({viewport:{width:1000,height:1070},deviceScaleFactor:2});
await p.setContent(`<body style="margin:0;background:#fff;font:15px sans-serif;color:#222"><div style="padding:12px 20px 6px"><b style="font-size:19px">IADTM_1000 trial placement, 4.3 × 4.3 mm</b><div id=l style="margin-top:6px"></div></div><canvas id=c width=1920 height=1920 style="width:960px;height:960px;margin:0 20px;border:1px solid #999;box-sizing:border-box"></canvas>`);
await p.evaluate(d=>{const C=['#2a78d6','#d9822b','#1f9e6e','#8a4fc7'],g=c.getContext('2d'),s=1920/4300000;
g.fillStyle='#fafafa';g.fillRect(0,0,1920,1920);
const R=d.trim().split('\n').map(x=>x.split(' '));
const dr=(r,col,m)=>{g.fillStyle=col;const w=Math.max((r[2]-r[0])*s,m),h=Math.max((r[3]-r[1])*s,m);g.fillRect(r[0]*s,1920-r[3]*s,w,h)};
for(const r of R)if(r[4]=='-')dr(r,'#c9ccd1',1);
for(const r of R)if(r[4]=='soc')dr(r,'#111',3);
for(const r of R)if(/^\d$/.test(r[4]))dr(r,C[r[4]],2);
for(const r of R)if(r[4]=='clk')dr(r,'#e0218a',4);
for(const r of R)if(r[4]=='buf')dr(r,'#d40000',7);
g.font='30px sans-serif';g.textAlign='center';
for(const r of R)if(r[4][0]=='M'){const k=+r[4][1];g.globalAlpha=.25;dr(r,C[k],1);g.globalAlpha=1;g.strokeStyle=C[k];g.lineWidth=3;g.strokeRect(r[0]*s,1920-r[3]*s,(r[2]-r[0])*s,(r[3]-r[1])*s);g.fillStyle='#222';g.fillText('core '+k,(+r[0]+ +r[2])/2*s,1930-(+r[1]+ +r[3])/2*s)}
l.innerHTML='Outlined boxes are cache memories. Dots are registers: '+C.map((c,i)=>'<span style="color:'+c+'">■</span> core '+i).join('&ensp;')+'&ensp;<span style="color:#111">■</span> rest of the chip&ensp;<span style="color:#e0218a">■</span> clock tree&ensp;<span style="color:#d40000">■</span> memory output buffers&ensp;<span style="color:#aaaeb5">■</span> other logic';},d);
await p.screenshot({path:'/root/asic/pl/xu/placement.png'});await b.close()})()
