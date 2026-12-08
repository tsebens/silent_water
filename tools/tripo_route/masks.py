"""Split a baked base-colour atlas into role masks: shell (remainder), rubber, orange, band, marking, visor, lamp.
That is the standard class order (MaskedRoleMaterial.Class: base, soft, accent, identity, marking, glass, lamp); keep it for
any other model, leaving a channel empty where the model has no such class."""
import sys,json,struct,numpy as np
from PIL import Image,ImageDraw
from scipy import ndimage as ndi
glb,src,out,size=sys.argv[1],sys.argv[2],sys.argv[3],int(sys.argv[4])
CFG=json.load(open(sys.argv[5]))["masks"]  # which parts may carry which class, and the band's hue range
# --- part index per texel, from the GLB's UVs
f=open(glb,'rb');f.read(12);n,_=struct.unpack('<I4s',f.read(8));j=json.loads(f.read(n));bl,_=struct.unpack('<I4s',f.read(8));buf=f.read(bl)
def acc(i):
    a=j['accessors'][i];bv=j['bufferViews'][a['bufferView']];k={'VEC3':3,'VEC2':2,'SCALAR':1,'VEC4':4}[a['type']]
    dt=np.dtype({5126:'<f4',5125:'<u4',5123:'<u2',5121:'u1'}[a['componentType']]);off=bv.get('byteOffset',0)+a.get('byteOffset',0)
    assert not bv.get('byteStride') or bv['byteStride']==dt.itemsize*k
    return np.frombuffer(buf,dt,a['count']*k,off).reshape(a['count'],k)
im=Image.open(src).convert('RGB');W=im.width
pm=Image.new('L',(W,W),255);d=ImageDraw.Draw(pm)
for nd in j['nodes']:
    if 'mesh' not in nd or 'tripo_part' not in nd.get('name',''): continue
    pi=int(nd['name'].split('_')[-1])
    for p in j['meshes'][nd['mesh']]['primitives']:
        uv=acc(p['attributes']['TEXCOORD_0'])*W;idx=acc(p['indices']).reshape(-1,3)
        for t in idx: d.polygon([tuple(uv[t[0]]),tuple(uv[t[1]]),tuple(uv[t[2]])],fill=pi,outline=pi)
part=np.asarray(pm);cov=part<255
rgb=np.asarray(im).astype('f4')/255
mx=rgb.max(2);mn=rgb.min(2);V=mx;Sat=np.where(mx>0,(mx-mn)/np.maximum(mx,1e-6),0);r,g,b=rgb[...,0],rgb[...,1],rgb[...,2];dd=np.maximum(mx-mn,1e-6)
H=np.where(mx==r,((g-b)/dd)%6,np.where(mx==g,(b-r)/dd+2,(r-g)/dd+4))*60
inp=lambda ps: np.isin(part,ps)
SHELL,RUBBER,ORANGE,BAND,MARK,VISOR,LAMP=range(7);names=['shell','rubber','orange','band','marking','visor','lamp']
cls=np.zeros(V.shape,'u1')
cls[V<CFG.get("soft_below",0.30)]=RUBBER  # how dark counts as rubber: lower for a suit painted dark all over
cls[(Sat>0.38)&(H>8)&(H<48)&(V>0.3)]=ORANGE
cls[(Sat>0.38)&(H>CFG["band_hue"][0])&(H<CFG["band_hue"][1])&(V>0.25)&inp(CFG["band_parts"])]=BAND
# markings: pale, unsaturated, clearly brighter than the shell around them (the shell's local brightness from a wide blur)
shell0=(cls==SHELL)&cov;s=W/4096*30
loc=ndi.gaussian_filter(np.where(shell0,V,0),s)/np.maximum(ndi.gaussian_filter(shell0.astype('f4'),s),1e-3)
bright=shell0&(Sat<0.16)&(V>0.56)&(V>1.22*loc)
cls[bright&inp(CFG["marking_parts"])]=MARK
cls[shell0&(V>0.72)&(Sat<0.14)&inp(CFG["lamp_parts"])]=LAMP
def small_out(k,min_px,to):   # drop components of class k under min_px
    lab,nl=ndi.label(cls==k);
    if nl==0:return
    sz=ndi.sum(np.ones_like(lab),lab,np.arange(1,nl+1));bad=np.isin(lab,np.where(sz<min_px)[0]+1);cls[bad]=to
px=(W/4096)**2
small_out(MARK,int(350*px),SHELL);small_out(LAMP,int(250*px),SHELL)
# visor: the big dark regions of the helmet part
dark=(V<CFG.get("visor_below",0.30))&(cls!=ORANGE);lab,nl=ndi.label(dark&inp(CFG["visor_parts"]));sz=ndi.sum(np.ones_like(lab),lab,np.arange(1,nl+1))
cls[np.isin(lab,np.where(sz>int(6000*px))[0]+1)]=VISOR
cls[inp(CFG.get("soft_parts",[]))]=RUBBER  # parts that are rubber whatever their paint (hoses)
# speckle: majority vote in a small window, over covered texels only
votes=np.stack([ndi.uniform_filter(((cls==k)&cov).astype('f4'),5) for k in range(7)]);clean=votes.argmax(0).astype('u1');cls=np.where(cov&(votes.max(0)>0),clean,cls)
# pad islands outward so filtering and mips never read an uncovered texel
idx=ndi.distance_transform_edt(~cov,return_distances=False,return_indices=True);cls=cls[idx[0],idx[1]]
tot=cov.sum()
for k,nm in enumerate(names): print(f'{nm:8s} {100*((cls==k)&cov).sum()/tot:6.2f}%')
dbg=np.array([(150,150,150),(30,30,30),(235,120,20),(20,90,230),(255,255,255),(90,0,120),(255,240,60)],'u1')
Image.fromarray(dbg[cls]).save(out+'/debug_classes.png')
def pack(ks):
    a=np.stack([(cls==k).astype('u1')*255 for k in ks],2);return Image.fromarray(a).resize((size,size),Image.BOX)
pack([RUBBER,ORANGE,BAND]).save(out+'/mask_a.png');pack([MARK,VISOR,LAMP]).save(out+'/mask_b.png')
