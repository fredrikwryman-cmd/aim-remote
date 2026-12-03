"""Reproject the user's unretouched RGB original onto a depth-derived shell."""
import base64, json, struct, sys
from pathlib import Path
import numpy as np
from PIL import Image
from scipy import ndimage as nd
from contourpy import contour_generator
import triangle

root=Path(__file__).resolve().parents[1]
src=Image.open(sys.argv[1]).convert('RGB')
d=Image.open(sys.argv[2]).convert('L').resize(src.size,Image.Resampling.BICUBIC)
rgb=np.array(src); deep=np.array(d,dtype=np.float32)
# The supplied depth image is slightly wider than the color original.
candidate=deep>7
lab,count=nd.label(candidate); totals=np.bincount(lab.ravel());totals[0]=0
mask=nd.binary_fill_holes(lab==np.argmax(totals))
rows,cols=np.where(mask); box=(cols.min()-8,rows.min()-8,cols.max()+9,rows.max()+9)
x0,y0,x1,y1=box
mask=mask[y0:y1,x0:x1];deep=deep[y0:y1,x0:x1];rgb=rgb[y0:y1,x0:x1]
h,w=mask.shape
spread=nd.distance_transform_edt(mask);outside=nd.distance_transform_edt(~mask)
signed=spread-outside
alpha=(np.clip((signed+1.6)/3.2,0,1)*255).astype(np.uint8)
img=Image.fromarray(np.dstack((rgb,alpha)))
png=root/'Modell'/'Ljus-UV.png';img.save(png,optimize=True)
# Mesh boundary is slightly outward of the soft, photographic alpha edge.
contour=max(contour_generator(z=nd.gaussian_filter(signed,.72)).lines(-2.1),key=len)[:-1]
dist=np.r_[0,np.cumsum(np.linalg.norm(np.diff(contour,axis=0),axis=1))]
edges=np.arange(0,dist[-1],4.5)
loop=np.c_[np.interp(edges,dist,contour[:,0]),np.interp(edges,dist,contour[:,1])]
m=triangle.triangulate({'vertices':loop,'segments':np.c_[np.arange(len(loop)),np.roll(np.arange(len(loop)),-1)]},'pq27a105')
v=np.asarray(m['vertices']); t=np.asarray(m['triangles'])
X,Y=v[:,0],v[:,1]; coord=np.stack((Y,X)); s=3.79/(rows.max()-rows.min())
nearest=nd.distance_transform_edt(~mask,return_distances=False,return_indices=True)
depth_inside=deep[tuple(nearest)]
blur=nd.gaussian_filter(depth_inside,7.0)
dval=nd.map_coordinates(blur,coord,order=1)/255.
rad=np.maximum(0,nd.map_coordinates(spread,coord,order=1))
# Bring out the nose, face and hinge relief without making the frontal projection budge.
height=-(Y-(h-1)*.5)*s + .80
width=(X-(w-1)*.5)*s
earzone=np.clip((height-.58)/1.12,0,1)
boundary_depth=(-.23+.20*np.clip((.65-height)/1.68,0,1))*(1-earzone)+(-.51-.05*earzone)*earzone
relief=1.19*dval-.62 + .06*np.tanh(rad/155)
fade=np.clip(rad/(109-70*earzone),0,1)
fade=fade*fade*(3-2*fade)
z_front=boundary_depth + (relief-boundary_depth)*fade
p=np.c_[width,height,z_front]
# Infer only the unseen return surface. Weld it to the measured outline.
earzone=np.clip((height-.58)/1.12,0,1)
thickness=(.90-.53*earzone)*np.sqrt(np.clip(rad/(140-83*earzone),0,1))
boundary=np.unique(m['segments']);thickness[boundary]=0
back=p.copy(); back[:,2]-=thickness
pos=np.vstack((p,back))
uv=np.tile(np.c_[(X+.5)/w,(Y+.5)/h],(2,1))
# Triangle CCW in image plane. Convert from down to up.
flip=(v[t[:,1],0]-v[t[:,0],0])*(v[t[:,2],1]-v[t[:,0],1])-(v[t[:,1],1]-v[t[:,0],1])*(v[t[:,2],0]-v[t[:,0],0])
t[flip<0]=t[flip<0][:,[0,2,1]]
tf=t[:,[0,2,1]];tr=t+len(p)
normal=np.zeros_like(pos)
for face in (tf,tr):
 p0,p1,p2=(pos[face[:,i]] for i in range(3)); n=np.cross(p1-p0,p2-p0)
 for i in range(3):np.add.at(normal,face[:,i],n)
norm=np.linalg.norm(normal,axis=1);normal/=np.maximum(norm[:,None],1e-10)
pos=pos.astype('<f4'); uv=uv.astype('<f4'); normal=normal.astype('<f4')
assert len(pos)<65536
ft=tf.astype('<u2');rt=tr.astype('<u2')
geom=np.concatenate((pos,normal,uv),axis=1).astype('<f4').tobytes()+ft.tobytes()+rt.tobytes()
meta=dict(vertices=len(pos),front=ft.size,back=rt.size,fOffset=pos.shape[0]*32,bOffset=pos.shape[0]*32+ft.nbytes,height=int(h),width=int(w))
# Common interchange: same UV and albedo, with lighting disabled on the photographic front.
buffers=[]; views=[]; acs=[]; total=0
def view(blob,target=None):
 global total
 i=len(views);v={'buffer':0,'byteOffset':total,'byteLength':len(blob)}
 if target:v['target']=target
 views.append(v);data=blob+b'\0'*((-len(blob))%4);buffers.append(data);total+=len(data);return i
def acc(a,ctype,typ,target):
 i=len(acs);v={'bufferView':view(a.tobytes(),target),'componentType':ctype,'count':int(len(a)),'type':typ}
 if typ=='VEC3' and i==0:v.update(min=a.min(0).tolist(),max=a.max(0).tolist())
 acs.append(v);return i
pa=acc(pos,5126,'VEC3',34962);na=acc(normal,5126,'VEC3',34962);ua=acc(uv,5126,'VEC2',34962)
fi=acc(ft.ravel(),5123,'SCALAR',34963);bi=acc(rt.ravel(),5123,'SCALAR',34963)
pi=view(png.read_bytes())
g={'asset':{'version':'2.0','generator':'TechRabbit original reconstruction'},'extensionsUsed':['KHR_materials_unlit'],'extensionsRequired':['KHR_materials_unlit'],
'scene':0,'scenes':[{'nodes':[0]}],'nodes':[{'mesh':0,'name':'TechRabbit Original'}],
'meshes':[{'primitives':[{'attributes':{'POSITION':pa,'NORMAL':na,'TEXCOORD_0':ua},'indices':idx,'material':i} for i,idx in enumerate((fi,bi))]}],
'materials':[{'name':'Original photographic front','pbrMetallicRoughness':{'baseColorTexture':{'index':0},'metallicFactor':0,'roughnessFactor':1},'extensions':{'KHR_materials_unlit':{}},'alphaMode':'MASK','alphaCutoff':0.35},
{'name':'Estimated graphite rear','pbrMetallicRoughness':{'baseColorFactor':[.024,.027,.031,1],'metallicFactor':.35,'roughnessFactor':.42}}],
'textures':[{'sampler':0,'source':0}],'samplers':[{'magFilter':9729,'minFilter':9729,'wrapS':33071,'wrapT':33071}],
'images':[{'mimeType':'image/png','bufferView':pi}],'accessors':acs,'bufferViews':views,'buffers':[{'byteLength':total}]}
j=json.dumps(g,separators=(',',':')).encode();j+=b' '*((-len(j))%4);bd=b''.join(buffers)
glb=struct.pack('<4sII',b'glTF',2,28+len(j)+len(bd))+struct.pack('<II',len(j),0x4e4f534a)+j+struct.pack('<II',len(bd),0x004e4942)+bd
(root/'Modell'/'TechRabbit-Ljus.glb').write_bytes(glb)
# A single-file offline renderer for the desktop and the in-app view.
def b64(x):return base64.b64encode(x).decode('ascii')
template=(root/'Kalla'/'preview-template.html').read_text()
page=template.replace('%%TEXTURE%%',b64(png.read_bytes())).replace('%%MESH%%',b64(geom)).replace('%%META%%',json.dumps(meta))
(root/'Preview'/'TechRabbit-Ljus.html').write_text(page)
print(box, 'source exact pixels', (alpha==255).sum(), 'vertices',len(pos),'triangles',len(t)*2,'height range',height.min(),height.max())
