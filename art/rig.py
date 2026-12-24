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
# Dimensions in metres, measured from the palm along the sword axis.
# Keep the grip centred in the fist when changing the blade length.
grip_length=.23
blade_length=.90
guard_at=grip_length/2
box(0,(.04,.04,grip_length))
box(guard_at,(.20,.05,.035))
box(guard_at+blade_length/2,(.056,.032,blade_length))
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

# A continuous three-cut phrase, keyed at half-tick resolution. At each
# handoff the shoulder, wrist, blade and stance already match the next cut.
# Blade yaw is measured from -Y. The wrist follows the torso with a delay.
def radians(degrees):
    return math.radians(degrees)

def blade_basis(yaw,elevation):
    return Q((0,0,1),radians(yaw)) @ Q((1,0,0),-radians(elevation))

def frame(name):
    return bones[name].matrix.to_quaternion()

base(ready)
initial_yaw=math.degrees(math.atan2(ready[2][0],-ready[2][1]))
initial_pitch=math.degrees(math.asin(V(ready[2]).normalized().z))
grasp=blade_basis(initial_yaw,initial_pitch).inverted() @ frame('hand_r')

def plant(leg,anchor,rot,pole):
    # Analytical two-link IK. Move the pelvis over the lead leg without
    # dragging the contact foot with it. Preserve each foot's orientation.
    femur,shin,ankle=[name+'_'+leg for name in ('thigh','calf','foot')]
    hip=bones[femur].head.copy()
    a=(bones[shin].head-hip).length
    b=(bones[ankle].head-bones[shin].head).length
    offset=anchor-hip
    ray=offset.normalized()
    reach=min(a+b-.0001,offset.length)
    along=(a*a-b*b+reach*reach)/(2*reach)
    bend=(pole-ray*pole.dot(ray)).normalized()
    aim(femur,shin,ray*along+bend*math.sqrt(max(0,a*a-along*along)))
    aim(shin,ankle,anchor-bones[shin].head)
    turn(ankle,rot @ frame(ankle).inverted())

def curve(keys,t):
    # Shape-preserving cubic interpolation. Do not overshoot an extremum
    # or stop mid-cut when crossing the contact key.
    def slope(i,k):
        if i==0 or i==len(keys)-1: return 0
        left,here,right=keys[i-1:i+2]
        a=(here[k]-left[k])/(here[0]-left[0])
        b=(right[k]-here[k])/(right[0]-here[0])
        return 2*a*b/(a+b) if a*b>0 else 0
    i=next(i for i in range(len(keys)-1) if keys[i+1][0]>=t)
    l,r=keys[i:i+2]
    span=r[0]-l[0]
    u=(t-l[0])/span
    return [l[k]+(r[k]-l[k])*u*u*(3-2*u)+span*u*(1-u)*(
        (1-u)*slope(i,k)-u*slope(i+1,k)) for k in range(1,len(l))]

# Yaw, pitch, forearm roll, torso turn, forward lean, weight shift, sink,
# upper arm and forearm direction. The lead foot accepts the weight as the
# trailing heel lifts. The free arm draws back to counter the cutting arm.
start=(initial_yaw,initial_pitch,0,0,0,0,0,*ready[0],*ready[1])
crossed=(53,8,23,45,6,.058,.02, .53,-1,-.51, .48,-1,.26)
loaded=(-28,55,-9,-10,-3,-.035,.012, -.59,-.74,.04, -.07,-.44,.91)
cuts=[
 [(0,*start),
  (2,-43,36,-12,-16,-5,-.047,.024, -.78,-.27,-.69, -.08,-1,.61),
  (3,-52,31,-12,-9,-2,-.015,.036, -.85,-.54,-.49, -.1,-1,.47),
  (6,3,0,12,31,11,.124,.043, .01,-1,-.28, .26,-1,.01),
  (10,72,-15,36,60,15,.145,.07, .56,-1,-.52, .88,-1,-.27),
  (15,81,-9,34,52,10,.098,.042, .64,-1,-.6, .9,-1,-.09),
  (22,*crossed)],
 [(0,*crossed),
  (3,67,-18,34,42,13,.075,.068, .58,-1,-.86, .92,-1,-.32),
  (6,6,-1,4,23,10,.139,.046, .14,-1,-.42, .26,-1,.06),
  (10,-64,24,-26,-12,1,.043,.02, -1,-.71,.05, -.62,-1,.36),
  (14,-70,39,-25,-22,-5,-.021,.008, -1,-.6,.26, -.42,-.55,.66),
  (22,*loaded)],
 [(0,*loaded),
  (1.75,-16,73,-4,1,-7,-.02,.006, -.45,-1,.38, .15,-.17,1),
  (4,-5,46,-1,18,4,.074,.027, -.18,-1,.07, .19,-.76,.64),
  (6,3,0,0,33,17,.158,.066, .09,-1,-.27, .2,-1,.08),
  (9,19,-26,13,42,23,.169,.087, .06,-1,-.84, .37,-1,-.29),
  (13,29,-21,21,32,17,.12,.067, .13,-1,-1, .54,-1,-.23),
  (18,2,14,8,9,4,.022,.015, -.23,-.56,-1, .28,-1,.17),
  (22,*start)]]

def cut(values):
    yaw,pitch,roll,twist,lean,drive,sink,*arm_dirs=values
    base(ready)
    feet={}
    for side in ('r','l'):
        ankle='foot_'+side
        feet[side]=(bones[ankle].head.copy(),frame(ankle),
                    bones['calf_'+side].head-bones['thigh_'+side].head)
    # Lead with the hips. Spare the lumbar spine from taking all the turn.
    hip_yaw=twist*.46
    turn('pelvis',Q((0,0,1),radians(hip_yaw)))
    bones['pelvis'].matrix=M.Translation((drive*.32,-drive,-sink)) @ bones['pelvis'].matrix
    update()
    for side,(anchor,rot,pole) in feet.items():
        if side=='r':
            toe=bones['ball_r'].bone.head_local-bones['foot_r'].bone.head_local
            pivot=rot @ (bones['foot_r'].bone.matrix_local.to_quaternion().inverted() @ toe)
            lift=Q((1,0,0),max(0,drive)*1.7)
            anchor+=pivot-lift @ pivot
            rot=lift @ rot
        plant(side,anchor,rot,pole)
    for joint in ('spine_01','spine_02','spine_03'):
        turn(joint,Q((0,0,1),radians((twist-hip_yaw)/3)) @ Q((1,0,0),radians(lean/3)))
    turn('neck_01',Q((0,0,1),radians(-twist*.76)) @ Q((1,0,0),radians(-lean*.8)))
    balance=twist/55
    aim('upperarm_l','lowerarm_l',(.74,.43+balance*1.1,-1))
    aim('lowerarm_l','hand_l',(.25+balance*.68,-1+balance*.85,.08-balance*.22))
    aim('upperarm_r','lowerarm_r',arm_dirs[:3])
    aim('lowerarm_r','hand_r',arm_dirs[3:])
    # Fix the roll relative to the cutting plane. A shortest arc from a
    # changing forearm basis can otherwise flip the wrist around the grip.
    target=blade_basis(yaw,pitch) @ Q((0,-1,0),radians(roll)) @ grasp
    turn('hand_r',target @ frame('hand_r').inverted())
    return {p.name:(p.location.copy(),p.rotation_quaternion.copy()) for p in bones}

for i,keys in enumerate(cuts):
    clip('attack'+str(i+1),[(n,cut(curve(keys,n/2))) for n in range(45)])

# Thrust retains its long, straight telegraph on the same phase markers.
clip('thrust',[(0,rest),(5,base(pull,-17,-6)),(6,base(pull,-17,-8)),
               (9,base(pull,-3)),(12,base(point,24,21)),(20,base(point,32,25)),
               (30,base(point,23,21)),(44,rest)])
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
