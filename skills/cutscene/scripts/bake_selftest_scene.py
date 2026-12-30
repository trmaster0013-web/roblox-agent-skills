# Self-test scene for blender_camera_bake.py (used 2026-12-18): blue 4-stud cube, red and green markers, a rotated and moved anchor, two cameras with a marker cut at frame 31 and an animated lens. Renders frames 15 and 45 for comparison with Studio. Usage: Blender -b --python bake_selftest_scene.py -- /abs/path/bake_test.blend
import bpy, math, sys
from mathutils import Vector, Euler
bpy.ops.wm.read_factory_settings(use_empty=True)
sc = bpy.context.scene
sc.name = 'BakeTest'
sc.render.fps = 30
sc.frame_start, sc.frame_end = 1, 60
sc.render.resolution_x, sc.render.resolution_y = 1920, 794
sc.render.engine = 'BLENDER_EEVEE' if 'BLENDER_EEVEE' in [e.identifier for e in bpy.types.RenderSettings.bl_rna.properties['engine'].enum_items] else 'BLENDER_EEVEE_NEXT'
anchor = bpy.data.objects.new('CS_Anchor', None)
sc.collection.objects.link(anchor)
anchor.location = (10, 5, 0)
anchor.rotation_euler = (0, 0, math.radians(30))
def mat(name, col):
    m = bpy.data.materials.new(name); m.use_nodes = True
    m.node_tree.nodes['Principled BSDF'].inputs['Base Color'].default_value = col + (1,)
    m.node_tree.nodes['Principled BSDF'].inputs['Emission Color'].default_value = col + (1,)
    m.node_tree.nodes['Principled BSDF'].inputs['Emission Strength'].default_value = 1.0
    return m
def cube(name, loc, size, col):
    bpy.ops.mesh.primitive_cube_add(size=size, location=(0, 0, 0))
    o = bpy.context.active_object; o.name = name
    o.parent = anchor; o.location = loc
    o.data.materials.append(mat(name, col))
    return o
cube('Big', (0, 0, 2), 4, (0.2, 0.4, 1.0))        # Roblox anchor-space (0, 2, 0), size 4
cube('Red', (3, 0, 0.5), 1, (1.0, 0.1, 0.1))      # Roblox anchor-space (-3, 0.5, 0)
cube('Green', (0, -3, 0.5), 1, (0.1, 1.0, 0.2))   # Roblox anchor-space (0, 0.5, -3)  (in front of the anchor)
target = bpy.data.objects.new('Target', None); sc.collection.objects.link(target)
target.parent = anchor; target.location = (0, 0, 2)
def camera(name, lens):
    cd = bpy.data.cameras.new(name); cd.lens = lens; cd.sensor_fit = 'VERTICAL'; cd.sensor_height = 24
    co = bpy.data.objects.new(name, cd); sc.collection.objects.link(co)
    c = co.constraints.new('TRACK_TO'); c.target = target; c.track_axis = 'TRACK_NEGATIVE_Z'; c.up_axis = 'UP_Y'
    return co
c1 = camera('CamA', 35)
c2 = camera('CamB', 50)
# CamA moves in anchor space (we set world keys after parenting to the anchor)
c1.parent = anchor; c2.parent = anchor
c1.location = (8, -14, 4); c1.keyframe_insert('location', frame=1)
c1.location = (-8, -10, 2); c1.keyframe_insert('location', frame=30)
c2.location = (-6, 9, 6); c2.keyframe_insert('location', frame=31)
c2.location = (-2, 12, 3); c2.keyframe_insert('location', frame=60)
c2.data.lens = 50; c2.data.keyframe_insert('lens', frame=31); c2.data.lens = 70; c2.data.keyframe_insert('lens', frame=60)
m1 = sc.timeline_markers.new('A', frame=1); m1.camera = c1
m2 = sc.timeline_markers.new('B', frame=31); m2.camera = c2
sc.camera = c1
w = bpy.data.worlds.new('W'); w.color = (0.6, 0.75, 0.9); sc.world = w
light = bpy.data.lights.new('Sun', 'SUN'); lo = bpy.data.objects.new('Sun', light); sc.collection.objects.link(lo); lo.rotation_euler = (0.6, 0.2, 0.5)
out = sys.argv[sys.argv.index('--') + 1]
bpy.ops.wm.save_as_mainfile(filepath=out)
for f in (15, 45):
    sc.frame_set(f)
    sc.render.filepath = out.replace('.blend', '_f%d.png' % f)
    bpy.ops.render.render(write_still=True)
print('scene ok')
