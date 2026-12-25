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
# Grip through the curled fingers, with room for the pommel hand.
palm={'r':V((-.028,.100,-.004)), 'l':V((.028,.100,-.004))}
grip=hand.matrix @ palm['r']
axis=hand.matrix.to_quaternion() @ V((0,.27,.963)).normalized()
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
grip_length=.26
blade_length=.87
guard_at=.065
box(guard_at-grip_length/2,(.034,.034,grip_length))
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

# The mirrored skeleton has opposite local X axes on the fingers.
for name,q in list(fist.items()):
    fist[name[:-1]+'l']=Q((q.w,q.x,-q.y,-q.z))
poses={}
def snapshot():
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

def radians(degrees):
    return math.radians(degrees)

def blade_basis(yaw,elevation):
    return Q((0,0,1),radians(yaw)) @ Q((1,0,0),-radians(elevation))

def frame(name):
    return bones[name].matrix.to_quaternion()

def solve(chain,anchor,rot,pole):
    # Analytical two-link IK with separate poles for knees and elbows.
    femur,shin,ankle=chain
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

# Each pose defines one sword, never two independent arm animations.
# Blade yaw/pitch/roll, front palm X/forward/height, torso turn, lean,
# hip drive and knee compression. Coordinates are metres from the stance.
ready=(0,21,0, 0,.375,1.075, 0,4,0,0)
guard=(12,42,10, -.045,.365,1.175, -7,5,-.008,.026)
parry=(-34,56,-20, .055,.435,1.34, 8,3,-.022,.043)
block=(23,57,17, -.085,.31,1.28, -11,-3,-.065,.068)
low=(30,-31,19, .14,.32,.91, 14,30,.02,.12)
pull=(-5,7,-28, -.19,.26,1.18, -16,2,-.047,.037)
point=(0,0,0, 0,.69,1.25, 9,15,.129,.065)
crossed=(46,4,22, .19,.32,1.085, 24,6,.058,.02)
loaded=(-25,56,-14, -.16,.33,1.395, -16,0,-.035,.012)

def wield(values):
    yaw,pitch,roll,x,forward,height=values[:6]
    blade=blade_basis(yaw,pitch) @ Q((0,-1,0),radians(roll))
    direction=blade @ V((0,-1,0))
    center=V((x,-forward,height))
    hands=[]
    for side,sign in [('r',-1),('l',1)]:
        # Tilt the knuckle line into the grip. The right thumb sits at the
        # guard, and the left hand drives the bottom of the handle.
        axes=M(((-1,0,0),(0,0,-1),(0,-1,0))).transposed().to_quaternion()
        orientation=blade @ Q((0,-1,0),radians(-sign*52)) @ axes @ Q((1,0,0),radians(15.66))
        offset=orientation @ palm[side]+direction*(.134 if side=='l' else 0)
        chain=[part+'_'+side for part in ('upperarm','lowerarm','hand')]
        hands.append((chain,orientation,offset,V((sign*.55,.22,-1))))
    # Limit the whole hilt to the reach of both arms, preserving hand spacing.
    for _ in range(3):
        for chain,rot,offset,pole in hands:
            shoulder=bones[chain[0]].head
            delta=center-offset-shoulder
            if delta.length>.537: center-=delta.normalized()*(delta.length-.537)
    for chain,rot,offset,pole in hands:
        solve(chain,center-offset,rot,pole)
    for name,q in fist.items(): bones[name].rotation_quaternion=q
    update()

def stance(values,travel=0,steps=None):
    for p in bones: p.matrix_basis=M.Identity(4)
    update()
    twist,lean,drive,sink=values[6:]
    root=bones['pelvis']
    root.matrix=M.Translation((-.12*drive,-drive,-.078-sink)) @ root.matrix
    update()
    turn('pelvis',Q((0,0,1),radians(twist*.36)))
    for joint in ('spine_01','spine_02','spine_03'):
        turn(joint,Q((0,0,1),radians(twist*.64/3)) @ Q((1,0,0),radians(lean/3)))
    turn('neck_01',Q((0,0,1),radians(-twist*.85)) @ Q((1,0,0),radians(-lean*.88)))
    for side,sign in [('r',-1),('l',1)]:
        foot='foot_'+side
        anchor=V((sign*.125,.035+sign*.195,.104))
        rot=bones[foot].bone.matrix_local.to_quaternion()
        if side=='l':
            # Rear heel rolls up as the lead foot receives the weight.
            pivot=V((0,-.149,-.0885))
            lift=Q((1,0,0),.09+max(0,drive)*1.8)
            anchor+=pivot-lift @ pivot
            rot=lift @ rot
        if steps: anchor+=steps[side]
        solve(['thigh_'+side,'calf_'+side,foot],anchor,rot,V((sign*.12,-1,0)))
    wield(values)
    if travel:
        bones['root'].matrix=M.Translation((0,-travel,0)) @ bones['root'].matrix
        update()
    return snapshot()

def phrase(name,keys,root=None):
    clip(name,[(t,stance(curve(keys,t),root(t) if root else 0)) for t in range(keys[-1][0]+1)])

def breathe(name,values):
    keys=[]
    for n in range(0,101,10):
        phase=math.sin(math.tau*n/100)
        pose=list(values)
        pose[1]+=1.3*phase
        pose[5]+=.009*phase
        pose[9]+=.005*phase
        keys.append((n,stance(pose)))
    clip(name,keys)
breathe('idle',ready)
breathe('guard',guard)
breathe('broken',low)
for name,reaction in [('deflect',parry),('block',block)]:
    phrase(name,[(0,*guard),(3,*reaction),(8,*guard)])
phrase('hurt',[(0,*ready),(4, 36,11,16, .15,.25,1.18, 23,-15,-.105,.076),
               (8, 39,-12,17, .18,.265,.96, 18,-8,-.085,.09),(18,*ready)])

for name,src,span,length in [('dummy','Idle_Loop',60,60),('death','Death01',144,72)]:
    keys=[]
    for i in range(0,length+1,2):
        load_pose(src,i*span/length)
        keys.append((i,snapshot()))
    clip(name,keys)

# Retain the source gait below the hips. Keep the torso and hands in the
# same moving middle guard for all four directions, including strafing.
for name,src,length in [('run','Sprint_Loop',31),('walk','Jog_Fwd_Loop',39)]:
    for suffix,angle,rev in [('',0,False),('_back',0,True),('_left',76,False),('_right',-76,False)]:
        keys=[]
        for i in sorted(set(range(0,length,2))|{length}):
            phase=(1-i/length if rev else i/length)
            load_pose(src,phase*source[src].frame_range[1])
            old=bones['pelvis'].matrix.copy()
            legs={key:bones[key].matrix.copy() for key in ['thigh_l','thigh_r']}
            data=snapshot()
            pose=list(ready)
            pose[1]=14+3*math.cos(phase*math.tau)
            pose[7]=11 if name=='run' else 6
            pose[5]+=.025*math.sin(phase*math.tau)
            top=stance(pose)
            # Only copy the stride's legs and vertical bob.
            for side in ('l','r'):
                joint='thigh_'+side
                correction=Q((0,0,1),radians(angle))
                turn(joint,correction @ legs[joint].to_quaternion() @ frame(joint).inverted())
                top[joint]=(bones[joint].location.copy(),bones[joint].rotation_quaternion.copy())
                for segment in ('calf','foot','ball'):
                    key=segment+'_'+side
                    top[key]=data[key]
            offset=old.translation-bones['pelvis'].head
            top['pelvis']=(top['pelvis'][0]+bones['pelvis'].bone.matrix_local.to_quaternion().inverted() @ V((0,0,offset.z)),top['pelvis'][1])
            keys.append((i,top))
        clip(name+suffix,keys)

# Half-tick cut keys share their endpoints. The hips initiate the cut,
# then the hands extend through the target and settle into the next guard.
phrase('attack1',[(0,*ready),(5,-47,48,-24,-.23,.28,1.39,-24,0,-.04,.02),
    (12,2,2,6,0,.66,1.24,12,12,.123,.049),
    (20,67,-16,38,.305,.39,1.04,32,13,.148,.072),
    (28,72,-10,34,.285,.33,1.01,33,10,.108,.048),(44,*crossed)])
phrase('attack2',[(0,*crossed),(5,59,-14,34,.24,.33,.985,25,10,.063,.061),
    (12,2,1,0,0,.66,1.23,4,11,.138,.045),
    (20,-58,29,-32,-.29,.36,1.38,-28,3,.034,.024),
    (29,-60,43,-28,-.225,.325,1.45,-25,0,-.025,.007),(44,*loaded)])
phrase('attack3',[(0,*loaded),(4,-9,81,0,-.045,.29,1.625,-4,-3,-.023,.012),
    (8,-3,46,0,-.03,.52,1.53,2,6,.067,.032),
    (12,0,0,0,0,.70,1.28,5,15,.155,.064),
    (19,5,-29,2,.045,.59,1.0,9,19,.166,.084),
    (27,9,-21,2,.067,.47,.965,7,13,.126,.053),(44,*ready)])
phrase('thrust',[(0,*ready),(6,*pull),(9,*pull),(12,*point),(20,*point),(44,*ready)])
phrase('mortal',[(0,*ready),(4,*pull),(9,*point),(13,*point),(21,*ready)],
       lambda t:curve([(0,0),(4,.23),(9,1),(21,1)],t)[0])

# A low push, passing step and catch. Spread the displacement over the
# whole action, preserving physical collisions and the exact start tick.
for suffix,direction,lead in [('',(0,-1,0),'r'),('_back',(0,1,0),'l'),
                              ('_left',(1,0,0),'l'),('_right',(-1,0,0),'r')]:
    keys=[]
    for i in range(23):
        path=curve([(0,0),(4,.11),(10,.49),(16,.856),(22,1)],i)[0]
        sink,lean=curve([(0,0,4),(3,.11,12),(10,.036,14),(16,.087,9),(22,0,4)],i)
        stride=curve([(0,0,0,0,0),(4,.11,.10,-.19,.015),(8,.22,.05,-.22,.078),
                      (13,-.085,.016,.07,.135),(17,-.16,.076,.13,.032),(22,0,0,0,0)],i)
        steps={}
        for side in ['r','l']:
            k=0 if side==lead else 2
            steps[side]=V(direction)*stride[k]+V((0,0,stride[k+1]))
        pose=list(ready)
        pose[9]=sink
        pose[7]=lean if not suffix else 5
        pose[5]-=sink
        pose[1]-=sink*90
        keys.append((i,stance(pose,path,steps)))
    clip('dash'+suffix,keys)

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
