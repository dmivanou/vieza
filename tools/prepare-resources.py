"""Prepare the local review catalogue and a geographic mesh from reviewed OSM geometry."""
import argparse
import hashlib,json,math,shutil
from pathlib import Path
ROOT=Path(__file__).resolve().parent.parent
OUT=ROOT/'App/Resources'
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('--with-city', action='store_true', help='include the verified simulator preview')
parser.add_argument('--city-expansion', type=Path, help='include the expanded city from a verified export folder')
parser.add_argument('--city-art', type=Path, help='include the artistic USDZ as a separate simulator resource')
parser.add_argument('--city-night', type=Path, help='include the verified nighttime overlay and lights')
args = parser.parse_args()

def install_export(folder, filename, destination=None):
    export = json.loads((folder / 'verification.json').read_text())
    if filename is None:
        filename = export['package']
    asset = Path(filename)
    if asset.name != filename or asset.suffix != '.usdz' or export['package'] != filename:
        raise ValueError(f'The verification report does not identify a USDZ named {filename}')
    expected = export['sha256']
    payload = (folder / asset).read_bytes()
    actual = hashlib.sha256(payload).hexdigest()
    if actual != expected:
        raise ValueError(f'{filename} differs from the verified export')
    installed = OUT / (destination or filename)
    installed.write_bytes(payload)
    installed.with_suffix('.sha256').write_text(expected + '\n')

install_export(ROOT / 'blender/iteration-3/mobile-masonry', 'Mir-masonry-mobile.usdz')
if args.with_city:
    install_export(ROOT / 'blender/iteration-3/mobile-city', 'Mir-city-mobile.usdz')
if args.city_expansion:
    install_export(args.city_expansion, None, 'Mir-city-expanded-mobile.usdz')
if args.city_art:
    install_export(args.city_art, None, 'Mir-city-art-mobile.usdz')
if args.city_night:
    for filename in ('Mir-night-overlay.usdz', 'Mir-night-lights.json'):
        asset = args.city_night / filename
        checksum = asset.with_name(asset.name + '.sha256')
        expected = checksum.read_text().split()[0]
        payload = asset.read_bytes()
        if hashlib.sha256(payload).hexdigest() != expected:
            raise ValueError(f'{filename} differs from its verified hash')
        (OUT / filename).write_bytes(payload)
        (OUT / asset.with_suffix('.sha256').name).write_text(expected + '\n')
if args.with_city or args.city_expansion or args.city_art:
    shutil.copyfile(ROOT / 'architecture/iteration-4/mir.review.json', OUT / 'mir.pilot.json')

for name in ('mir.review.json','mir.candidates.json','alignment.json'):
 shutil.copyfile(ROOT/'architecture/iteration-1'/name,OUT/name)
source=ROOT/'design/figma-views/source-geometry.json'
origin=(53.451083,26.472722)
def xyz(lat,lon):
 p,l=map(math.radians,(lat,lon));e2=6.6943799901413165e-3;n=6378137/math.sqrt(1-e2*math.sin(p)**2)
 return n*math.cos(p)*math.cos(l),n*math.cos(p)*math.sin(l),n*(1-e2)*math.sin(p)
def local(e,n):
 lat=origin[0]+math.degrees(n/6378137)
 lon=origin[1]+math.degrees(e/(6378137*math.cos(math.radians(origin[0]))))
 x,y,z=[a-b for a,b in zip(xyz(lat,lon),xyz(*origin))];p,l=map(math.radians,origin)
 return [-math.sin(l)*x+math.cos(l)*y,-(-math.sin(p)*math.cos(l)*x-math.sin(p)*math.sin(l)*y+math.cos(p)*z)]
def cross(a,b,c):return (b[0]-a[0])*(c[1]-a[1])-(b[1]-a[1])*(c[0]-a[0])
def triangulate(p):
 indices=list(range(len(p)));result=[]
 if sum(p[i][0]*p[(i+1)%len(p)][1]-p[(i+1)%len(p)][0]*p[i][1] for i in indices)<0:indices.reverse()
 while len(indices)>3:
  found=False
  for j,b in enumerate(indices):
   a,c=indices[j-1],indices[(j+1)%len(indices)]
   if cross(p[a],p[b],p[c])<=1e-8:continue
   if any(cross(p[a],p[b],p[k])>=0 and cross(p[b],p[c],p[k])>=0 and cross(p[c],p[a],p[k])>=0 for k in indices if k not in (a,b,c)):continue
   result.append([a,b,c]);indices.pop(j);found=True;break
  if not found:return []
 if len(indices)==3:result.append(indices)
 return result
def join_rings(parts):
 pending=[list(p) for p in parts];rings=[]
 while pending:
  ring=pending.pop(0)
  while ring[0]!=ring[-1]:
   found=False
   for i,part in enumerate(pending):
    if part[0]==ring[-1]:ring.extend(part[1:]);pending.pop(i);found=True;break
    if part[-1]==ring[-1]:ring.extend(list(reversed(part))[1:]);pending.pop(i);found=True;break
   if not found:raise ValueError('Unclosed relation ring')
  rings.append(ring)
 return rings

def inside(point,ring):
 x,z=point;result=False
 for a,b in zip(ring,ring[1:]):
  if (a[1]>z)!=(b[1]>z) and x<(b[0]-a[0])*(z-a[1])/(b[1]-a[1])+a[0]:result=not result
 return result

meshes=[]
def polygon(id,p,height,color,base=0):
 if p[0]==p[-1]:p=p[:-1]
 if len(p)<3:return
 faces=triangulate(p)
 if not faces:return
 vertices=[[e,height,z] for e,z in p]+[[e,base,z] for e,z in p]
 triangles=[[c,b,a] for a,b,c in faces]
 if height>base:
  for i in range(len(p)):
   j=(i+1)%len(p);k=len(p);triangles += [[i,j,j+k],[i,j+k,i+k]]
 meshes.append(dict(id=id,positions=vertices,triangles=[i for f in triangles for i in f],color=color))
geometry=json.loads(source.read_text())
castle_rings=join_rings([g['p'] for g in geometry if g['kind']=='castleOutline'])
assert len(castle_rings)==2
inner=next(r for r in castle_rings if any(inside(r[0],other) for other in castle_rings if other is not r))
polygon('castle.courtyard', [local(*p) for p in inner], .21, [.72,.68,.57])
relation_water={}
for g in geometry:
 if g['id'].startswith('relation/') and (g['tags'].get('natural')=='water' or g['tags'].get('water')):
  key='/'.join(g['id'].split('/')[:2]);relation_water.setdefault(key,[]).append(g['p'])
for key,parts in relation_water.items():
 for index,ring in enumerate(join_rings(parts)):
  polygon(key+'.'+str(index),[local(*q) for q in ring],.10,[.22,.43,.43])
for g in geometry:
 p=[local(*q) for q in g['p']];tags=g['tags'];kind=g['kind']
 if kind=='castleOutline':continue
 if not p or all(max(abs(e),abs(n))>700 for e,n in p):continue
 if kind in ('building','part') or 'building' in tags or 'building:part' in tags:
  try:h=float(tags.get('height',float(tags.get('building:levels',1))*3.3))
  except ValueError:h=6
  h=min(h,40)
  roof_height=min(float(tags.get('roof:height',0)),h)
  base=float(tags.get('min_height',0))
  color=[0.68,0.38,0.25] if 'building:part' in tags or tags.get('historic')=='castle' else [0.78,0.72,0.57]
  body_height=h-roof_height
  if p[0]!=p[-1]:raise ValueError('Open building polygon '+g['id'])
  polygon(g['id'],p,body_height,color,base)
  if roof_height>0:
   boundary=p[:-1];center=[sum(q[0] for q in boundary)/len(boundary),sum(q[1] for q in boundary)/len(boundary)]
   vertices=[[e,body_height,z] for e,z in boundary]+[[center[0],h,center[1]]]
   apex=len(boundary)
   # A simple pyramidal roof keeps the tagged eaves and total height explicit.
   faces=[]
   for i in range(apex):faces.extend([i,apex,(i+1)%apex])
   meshes.append(dict(id=g['id']+'.roof',positions=vertices,triangles=faces,color=[.48,.24,.15]))
 elif kind=='road':
  width=3 if tags.get('highway') in ('footway','path','steps') else 6
  for i,(a,b) in enumerate(zip(p,p[1:])):
   dx,dz=b[0]-a[0],b[1]-a[1];length=math.hypot(dx,dz)
   if length<.1:continue
   x,z=-dz/length*width/2,dx/length*width/2
   polygon(g['id']+'.'+str(i),[[a[0]+x,a[1]+z],[b[0]+x,b[1]+z],[b[0]-x,b[1]-z],[a[0]-x,a[1]-z]],.16,[.84,.80,.67])
 elif (tags.get('natural')=='water' or tags.get('water')) and not g['id'].startswith('relation/'):
  if p[0]!=p[-1]:raise ValueError('Open water polygon '+g['id'])
  polygon(g['id'],p,.10,[.22,.43,.43])
groups={}
for mesh in meshes:
 key=tuple(mesh['color'])
 group=groups.setdefault(key,dict(id='layer.'+str(len(groups)),positions=[],triangles=[],color=mesh['color']))
 offset=len(group['positions']);group['positions'].extend(mesh['positions']);group['triangles'].extend(i+offset for i in mesh['triangles'])
meshes=list(groups.values())
scene=dict(origin=dict(lat=origin[0],lon=origin[1]),sourceSha256=hashlib.sha256(source.read_bytes()).hexdigest(),meshes=meshes)
data=json.dumps(scene,separators=(',',':')).encode();(OUT/'mir.scene.json').write_bytes(data)
(OUT/'mir.scene.sha256').write_text(hashlib.sha256(data).hexdigest())
print(len(meshes),'meshes,',len(data),'bytes')
