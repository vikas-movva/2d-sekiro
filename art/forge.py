"""Run in Blender background mode from the project root."""
import bpy as b, math, os, sys
from mathutils import Vector
import numpy as np
enemy='warden' in sys.argv
name='warden' if enemy else 'heron'
b.ops.wm.read_factory_settings(use_empty=True)
scene=b.context.scene
scene.render.fps=60
# Paint repeated panels in a 4 x 4 atlas. Each strip has an ink hem and occlusion wash.
palette=['161729','373054','fff1be','f6aa37','bb2536','ff5228','107788','40ebda',
         'e9fffe','8facc7','59203a','975335','f5a56c','482437','a397d4','ffe260']
img=b.data.images.new('Lacquer',1024,1024)
pixels=np.ones((1024,1024,4),np.float32)
y,x=np.mgrid[:256,:256]
for i,h in enumerate(palette):
 panel=pixels[i//4*256:i//4*256+256,i%4*256:i%4*256+256,:3]
 color=np.array(list(bytes.fromhex(h)))/255
 light=np.where(y<45+x*.14,.62,np.where(y>194-x*.23,.83,1.))
 light=np.where((x<21+y*.15)&(y>75),.72,light)
 panel[:]=light[:,:,None]*color
 panel[(y<10)|(y>245)|(abs(y-29-x*.04)<4)|(abs(x-41-y*.19)<3)&(y>98)]=[.061,.046,.112]
 panel[(y>34)&(y<40)]=color*1.1
 if i in (4,6,10,1):
  panel[abs(abs(x-128)+abs(y-132)*.68-52)<6]=[.97,.65,.2]
  panel[abs(x-128)+abs(y-132)*.68<24]=[1,.83,.44]
img.pixels.foreach_set(pixels.ravel())
img.filepath_raw=os.path.abspath('assets/textures/lacquer.png')
img.file_format='PNG'
img.save()
rig=b.data.armatures.new('Rig')
arm=b.data.objects.new('Rig',rig)
scene.collection.objects.link(arm)
b.context.view_layer.objects.active=arm
b.ops.object.mode_set(mode='EDIT')
for key,parent,pos in [('Root',None,(0,0,0)),('Body','Root',(0,0,.91)),('Head','Body',(0,0,1.58)),('Sword','Body',(.38,0,1.4)),('Off','Body',(-.38,0,1.4)),('L','Root',(-.18,0,.87)),('R','Root',(.18,0,.87))]:
 bone=rig.edit_bones.new(key)
 bone.head=pos
 bone.tail=Vector(pos)+Vector((0,0,.3))
 if parent:bone.parent=rig.edit_bones[parent]
b.ops.object.mode_set(mode='OBJECT')
verts=[];faces=[];uv=[];weights={}
def face(indices,c):
 faces.append(indices)
 uv.extend([((c%4+u)/4,(c//4+v)/4) for u,v in [(.015,.015),(.985,.015),(.985,.985),(.015,.985)]])
def tube(key,start,end,radii,c,n=8):
 a=Vector(start);d=Vector(end)-a
 u=d.normalized().cross(Vector((0,1,0)) if abs(d.normalized().y)<.9 else Vector((0,0,1))).normalized()
 v=d.normalized().cross(u)
 first=len(verts)
 for k,r in enumerate([.001]+radii+[.001]):
  t=min(1,max(0,(k-1)/(len(radii)-1)))
  base=len(verts)
  for j in range(n):
   theta=(j+.5)*math.tau/n
   weights.setdefault(key,[]).append(len(verts))
   verts.append(a+d*t+r*(math.cos(theta)*u+math.sin(theta)*v))
  if k:
   for j in range(n):
    f=base+j;g=base+(j+1)%n
    face([f-n,g-n,g,f],c)
coat=10 if enemy else 6
trim=4 if enemy else 2
for s,key,hand in [(-1,'L','Off'),(1,'R','Sword')]:
 X=.19*s
 tube(key,(X,0,.93),(X*1.48,0,.29),[.14,.21,.15,.09],1)
 tube(key,(X*1.48,0,.43),(X*1.56,0,.09),[.13,.09,.1],0)
 tube(key,(X*1.56,.07,.1),(X*1.56,-.24,.09),[.09,.115,.07],11)
 tube(key,(X*1.5,0,.39),(X*1.5,0,.34),[.136,.136],3)
 tube(hand,(s*.34,0,1.43),(s*.55,-.12,1.05),[.15,.21,.16],coat)
 tube(hand,(s*.54,-.1,1.08),(s*.49,-.46,1.12),[.125,.08,.105],0)
 tube(hand,(s*.51,-.31,1.10),(s*.51,-.39,1.11),[.118,.122],3)
 tube(hand,(s*.33,0,1.56),(s*.47,-.04,1.32),[.14,.225,.21],trim)
 if enemy:tube('Head',(s*.22,-.09,1.94),(s*.51,-.22,2.42),[.09,.075,.005],3)
tube('Body',(0,0,.55),(0,0,1.04),[.51,.44,.28],coat,12)
tube('Body',(0,0,.56),(0,0,.63),[.527,.49],3,12)
tube('Body',(0,0,.95),(0,0,1.53),[.27,.32,.405,.29],trim,10)
tube('Body',(0,0,.92),(0,0,1.11),[.327,.317],0,10)
tube('Body',(0,0,1),(0,0,1.07),[.34,.33],3,10)
tube('Head',(0,0,1.52),(0,0,2.03),[.18,.284,.298,.22,.05],0,12)
tube('Head',(0,-.21,1.61),(0,-.205,1.94),[.117,.186,.16],4 if enemy else 2)
for s in (-1,1):
 tube('Head',(s*.02,-.386,1.79),(s*.158,-.326,1.84),[.023,.035,.008],15 if enemy else 0,5)
tube('Body',(0,0,1.48),(0,0,1.64),[.34,.31],4 if not enemy else 1,10)
tube('Body',(-.1,.12,1.59),(-.43,1.05,1.07),[.115,.136,.09,.01],4 if not enemy else 1,5)
if not enemy:
 tube('Head',(0,0,1.93),(0,0,2.17),[.55,.34,.075],2,14)
 tube('Head',(0,0,1.91),(0,0,1.96),[.561,.541],0,14)
 tube('Head',(0,0,2.12),(0,0,2.21),[.17,.05],4)
else:
 tube('Head',(0,.06,1.94),(0,.52,2.23),[.19,.235,.115,.01],5)
tube('Sword',(.49,-.24,1.12),(.49,-.66,1.12),[.044,.046],0)
tube('Sword',(.49,-.61,1.12),(.49,-.68,1.12),[.147,.147],3)
tube('Sword',(.49,-.66,1.12),(.49,-2.22,1.38),[.087,.08,.072,.006],8,5)
mesh=b.data.meshes.new(name)
mesh.from_pydata(verts,[],faces)
mesh.uv_layers.new().data.foreach_set('uv',np.array(uv,dtype='f').ravel())
obj=b.data.objects.new(name,mesh)
scene.collection.objects.link(obj)
obj.parent=arm
for key,inds in weights.items():obj.vertex_groups.new(name=key).add(inds,1,'REPLACE')
obj.modifiers.new('Skin','ARMATURE').object=arm
mat=b.data.materials.new('Ink')
mat.use_nodes=True
tex=mat.node_tree.nodes.new('ShaderNodeTexImage');tex.image=img
mat.node_tree.links.new(tex.outputs[0],mat.node_tree.nodes['Principled BSDF'].inputs[0])
mesh.materials.append(mat)
b.context.view_layer.objects.active=obj
obj.select_set(True)
b.ops.object.mode_set(mode='TEXTURE_PAINT')
img.update()
img.save()
b.ops.object.mode_set(mode='OBJECT')
def clip(label,keys):
 arm.animation_data_create()
 action=b.data.actions.new(label)
 arm.animation_data.action=action
 for frame,lean,twist,swing,lift,stride,off,drop,travel in keys:
  for bone in arm.pose.bones:
   bone.rotation_mode='XYZ'
   angles={'Body':(lean,twist,0),'Head':(-lean*.35,-twist*.45,0),'Sword':(lift,swing,0),'Off':(off,-15,0),'L':(stride,0,0),'R':(-stride,0,0)}
   bone.rotation_euler=[math.radians(t) for t in angles.get(bone.name,(0,0,0))]
   bone.location=(0,0,travel) if bone.name=='Root' else (0,drop,0) if bone.name=='Body' else (0,0,0)
   for prop in ['rotation_euler','location']:bone.keyframe_insert(prop,frame=frame)
 arm.animation_data.action=None
idle=(4,-12,29,-16,0,6,0,0)
guard=(13,-24,-70,-43,8,-25,-.09,0)
low=(48,0,12,17,27,20,-.4,0)
clip('idle',[(0,*idle),(35,7,-9,32,-12,0,9,-.04,0),(70,*idle)])
clip('walk' if enemy else 'run',[(f,16,10*k,26,12*k,34*k,-28*k,-.07*abs(k),0) for f,k in [(0,1),(6,0),(12,-1),(18,0),(24,1)]])
clip('broken',[(0,*low),(24,54,2,8,16,27,20,-.42,0),(48,*low)])
clip('hurt',[(0,*idle),(4,-24,19,55,25,14,30,-.13,0),(14,*idle)])
clip('death',[(0,*low),(30,93,12,60,-10,64,16,-.68,0)])
for i,label in enumerate(['combo','heavy','thrust'] if enemy else ['attack1','attack2','attack3']):
 s=-1 if i==1 else 1
 wind=(-12,39*s,58*s,-76 if i==1 else -36,14,-25,-.08,0)
 strike=(26,-32*s,-49*s,-8,28,46,-.16,0)
 if enemy and i==2:wind=(16,46,0,-4,16,0,-.16,0);strike=(39,-21,10,-48,32,57,-.24,0)
 clip(label,[(0,*idle),(22,*wind),(29,*wind),(36,*strike),(44,*strike),(60,*idle)])
if not enemy:
 clip('guard',[(0,*guard),(36,15,-24,-68,-41,8,-25,-.12,0),(72,*guard)])
 for label,s in [('deflect',1),('block',-1)]:
  clip(label,[(0,*guard),(4,-12,17*s,45*s,-58,14,-25,-.13,0),(12,*guard)])
 clip('dash',[(0,*idle),(7,54,14,67,31,43,42,-.25,.7),(15,*idle[:-1],1)])
 clip('mortal',[(0,0,39,15,-72,0,-31,-.08,0),(9,32,-19,0,-36,32,44,-.17,1),(21,*idle[:-1],1)])
print(name,len(faces)*2,'triangles')
b.ops.export_scene.gltf(filepath=os.path.abspath('assets/models/'+name+'.glb'),export_animation_mode='ACTIONS',export_force_sampling=True,export_frame_range=False)
