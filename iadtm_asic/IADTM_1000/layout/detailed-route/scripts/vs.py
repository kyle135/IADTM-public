# supply points at both ends of every met5 strap (4.3 mm die edge), 1.8 V / 0 V : x,y,size,voltage in um
import sys
W=4300.; w=8.; sp=1.7; pitch=76.59; off=16.65
for net,k,v in (('VPWR',0,1.8),('VGND',1,0.0)):
    with open(f'/root/asic/pl/r33/vsrc_{net}.csv','w') as f:
        y=20+off+k*(w+sp)
        while y<W-20:
            for x in (25.,W-25.): f.write(f'{x},{y:.3f},4,{v}\n')
            y+=pitch
