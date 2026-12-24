"""Bake the CC0 Quaternius mannequin into one shared 60 Hz combat rig.
Run from the project root with Blender 5.3 -b -noaudio --python art/rig.py.
"""
import os, math
import bpy as b
from mathutils import Vector as V, Matrix as M, Quaternion as Q

b.ops.wm.read_factory_settings(use_empty=True)
scene=b.context.scene
scene.render.fps=60
b.ops.import_scene.gltf(filepath=os.path.abspath('art/source/UAL1_Standard.glb'))
arm=b.data.objects['Armature']
arm.name='Rig'
body=b.data.objects['Mannequin']
body.data.materials.clear()
bones=arm.pose.bones
source=dict(b.data.actions.items())
arm.animation_data_clear()
anim=arm.animation_data_create()
update=b.context.view_layer.update
def load_pose(clip,t):
    action=source[clip]
    anim.action=action
    anim.action_slot=action.slots[0]
    scene.frame_set(int(t),subframe=t-int(t))
    anim.action=None

# Weight a simple practice blade to the gripping hand. Store its axis in hand space.
load_pose('Sword_Idle',0)
hand=bones['hand_r']
grip=(bones['middle_01_r'].head+hand.head)*.5
axis=(bones['index_01_r'].head-bones['pinky_01_r'].head).normalized()
local_axis=hand.matrix.to_quaternion().inverted() @ axis
bind=hand.bone.matrix_local @ hand.matrix.inverted()
verts=[]; faces=[]
def box(center,dims):
    first=len(verts)
    orient=axis.to_track_quat('Z','Y')
    for x,y,z in [(-1,-1,-1),(1,-1,-1),(1,1,-1),(-1,1,-1),(-1,-1,1),(1,-1,1),(1,1,1),(-1,1,1)]:
        v=V((x*dims[0],y*dims[1],z*dims[2]))*.5
        verts.append(bind @ (grip+axis*center+orient @ v))
    for face in [(3,2,1,0),(4,5,6,7),(0,1,5,4),(1,2,6,5),(2,3,7,6),(3,0,4,7)]:
        faces.append([first+i for i in face])
box(0,(.05,.05,.36))
box(.145,(.29,.065,.05))
box(.85,(.085,.052,1.38))
mesh=b.data.meshes.new('Blade')
mesh.from_pydata(verts,[],faces)
blade=b.data.objects.new('Blade',mesh)
scene.collection.objects.link(blade)
blade.parent=arm
blade.vertex_groups.new(name='hand_r').add(list(range(len(verts))),1,'REPLACE')
blade.modifiers.new('Grip','ARMATURE').object=arm
fist={p.name:p.rotation_quaternion.copy() for p in bones if p.name.endswith('_r') and p.name.split('_')[0] in ('thumb','middle','index','ring','pinky')}

def turn(name,rotation):
    p=bones[name]
    p.matrix=M.Translation(p.head) @ (rotation @ p.matrix.to_quaternion()).to_matrix().to_4x4()
    update()

def aim(name,child,direction):
    delta=bones[child].head-bones[name].head
    turn(name,delta.rotation_difference(V(direction)))

# World directions for shoulder, elbow and blade, in Blender (-Y forward).
ready=((-0.48,-.39,-1),(.12,-1,.25),(-.24,-1,.62))
guard=((-.27,-.7,-1),(.78,-.72,.57),(.54,-.16,1))
parry=((-1,-.44,-.28),(.2,-1,.48),(-.6,-.49,.84))
recoil=((-1,-.28,-.56),(.9,-.55,.62),(.76,.1,.9))
right=((-1,-.25,-.41),(-.21,-.9,.54),(-1,.08,.23))
left=((.5,-1,-.2),(.56,-.9,.2),(1,0,.22))
high=((-0.38,-1,.46),(.23,.09,1),(-.12,.55,1))
down=((-0.38,-.76,-.83),(.76,-.66,-.68),(.74,-.94,-.29))
impact=((-.06,-1,-.37),(.23,-1,.09),(.06,-1,0))
pull=((-1,.69,-.63),(.4,-1,.36),(.17,-1,0))
point=((.26,-1,-.22),(.34,-1,.03),(.06,-1,0))
trail=((-0.63,.52,-1),(-.66,-.94,-.33),(-1,-.53,.19))
low=((-0.54,.26,-1),(-.28,-.41,-1),(-.65,-.61,-.12))
poses={}
def pose(src,t,stance=None,twist=0,lean=0,travel=0):
    load_pose(src,t)
    if lean or twist:
        for joint in ('spine_01','spine_02','spine_03'):
            turn(joint,Q((0,0,1),math.radians(twist/3)) @ Q((1,0,0),math.radians(lean/3)))
    if stance:
        if src=='Sword_Idle':
            # Draw the off hand clear of the cutting arc and counterbalance.
            aim("upperarm_l","lowerarm_l",(.74,.43+twist*.01,-1))
            aim("lowerarm_l","hand_l",(.25,-1,.08))
        upper,fore,tip=stance
        aim('upperarm_r','lowerarm_r',upper)
        aim('lowerarm_r','hand_r',fore)
        turn('hand_r',(hand.matrix.to_quaternion() @ local_axis).rotation_difference(V(tip)))
        for key,value in fist.items(): bones[key].rotation_quaternion=value
    root=bones['root']
    root.matrix=M.Translation((0,-travel,0)) @ root.matrix
    update()
    return {p.name:(p.location.copy(),p.rotation_quaternion.copy()) for p in bones}

def clip(name,keys):
    # Keep quaternions on the same hemisphere, including over a combo reversal.
    ac=b.data.actions.new(name)
    poses[name]=ac
    anim.action=ac
    prev={}
    for frame,pose_data in keys:
        for key,(loc,rot) in pose_data.items():
            p=bones[key]
            p.rotation_mode='QUATERNION'
            if key in prev and rot.dot(prev[key])<0: rot=-rot
            prev[key]=rot
            p.rotation_quaternion=rot
            p.keyframe_insert('rotation_quaternion',frame=frame)
            if key in ('root','pelvis'):
                p.location=loc
                p.keyframe_insert('location',frame=frame)
    anim.action=None

def base(stance,twist=0,lean=0,travel=0,t=0):
    return pose('Sword_Idle',t,stance,twist,lean,travel)
rest=base(ready)
clip('idle',[(n,base(ready,t=n)) for n in range(0,101,10)])
clip('dummy',[(n,pose('Idle_Loop',0)) for n in [0,60]])
for label,src,span,length,stance in [
    ('hurt','Hit_Chest',20,14,low),('death','Death01',144,72,None)]:
    span=span or source[src].frame_range[1]
    clip(label,[(i,pose(src,i*span/length,stance)) for i in sorted(set(range(0,length,2))|{length})])

# Rotate the stride around the planted character. Counter the pelvis at
# the spine so the shoulders and weapon continue to point at the opponent.
for name,src,length,stance in [('run','Sprint_Loop',31,trail),('walk','Jog_Fwd_Loop',39,ready)]:
    for suffix,angle,rev in [('',0,False),('_back',0,True),('_left',76,False),('_right',-76,False)]:
        keys=[]
        for i in sorted(set(range(0,length,2))|{length}):
            phase=(1-i/length if rev else i/length)
            data=pose(src,phase*source[src].frame_range[1],stance)
            if angle:
                correction=Q((0,0,1),math.radians(angle))
                turn('pelvis',correction.slerp(Q(),.5))
                turn('spine_01',correction.inverted().slerp(Q(),.5))
                for leg in ('thigh_l','thigh_r'):
                    turn(leg,correction.slerp(Q(),.5))
                for part in ('pelvis','spine_01','thigh_l','thigh_r'):
                    data[part]=(bones[part].location.copy(),bones[part].rotation_quaternion.copy())
            keys.append((i,data))
        clip(name+suffix,keys)

# Lower body stays in the same planted stance for both cuts. Key 29 is the
# commitment, 36 the instant of contact, 44 the end of the follow-through.
for name,wind,side,end,tilt in [('attack1',right,-15,left,4),('attack2',left,35,right,2),
                              ('attack3',high,5,down,18),('thrust',pull,-17,point,21)]:
    thrust=name=='thrust'
    # Halfway through release the elbow leads. Keep the blade trailing
    # the wrist until the strike instead of flipping over the shoulder.
    release={'attack1':((-.51,-.99,-.23),(-.16,-1,.22),(-1,-.52,.35)),
             'attack2':((.38,-1,-.1),(.83,-1,.22),(.92,-.63,.23)),
             'attack3':((-.18,-1,.32),(.19,-.9,.7),(.02,-.5,1)),
             'thrust':pull}[name]
    clip(name,[(0,rest),(26,base(wind,side,-6)),(29,base(wind,side,-8)),
               (32,base(release,side*.6+7,0)),(36,base(point if thrust else impact,24,tilt)),
               (44,base(end,32 if thrust else -side+18,tilt+4)),
               (51,base(end,23 if thrust else -side+13,tilt)),(60,rest)])
clip('guard',[(0,base(guard,16,7)),(24,base(guard,18,8,t=26)),(48,base(guard,16,7))])
for label,stance,twist in [('block',recoil,27),('deflect',parry,-14)]:
    clip(label,[(0,base(guard,16,7)),(3,base(stance,twist,-9)),(8,base(guard,16,7))])
clip('broken',[(0,base(low,8,37)),(24,base(low,11,43,t=31)),(48,base(low,8,37))])
clip('dash',[(0,rest),(4,pose('Sprint_Loop',3,trail,0,23,.38)),
             (9,pose('Sprint_Loop',11,trail,0,17,.84)),(15,base(ready,travel=1))])
clip('mortal',[(0,base(pull,-16)),(4,base(pull,-23,-5,.27)),(9,base(point,25,24,1)),
               (13,base(point,31,27,1)),(21,base(ready,travel=1))])
for old in source.values(): b.data.actions.remove(old)
# Rest transforms must be exported without a leftover posed hip or hand.
for p in bones: p.matrix_basis=M.Identity(4)
update()
b.ops.object.select_all(action='DESELECT')
for obj in [body,arm,blade]: obj.select_set(True)
b.context.view_layer.objects.active=arm
print('Baked',list(poses),'bones',len(bones))
b.ops.export_scene.gltf(filepath=os.path.abspath('assets/models/mannequin.glb'),use_selection=True,
    export_animation_mode='ACTIONS',export_force_sampling=True,export_frame_range=False,
    export_materials='NONE',export_texcoords=False)
