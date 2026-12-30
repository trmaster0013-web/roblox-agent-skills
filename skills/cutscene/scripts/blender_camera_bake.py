"""Bake a Blender camera move into a Luau table for CutscenePlayer (the /cutscene skill).

Why: Roblox has no camera timeline. Animating the camera in Blender lets the camera and the R15 acting be
made together in one scene; this script samples the active camera every frame and writes Roblox CFrames
plus the vertical FOV, relative to an anchor, so the scene can be played anywhere in the game.

Conventions (use the same ones for the R15 rig):
  * 1 Blender unit = 1 stud.
  * Roblox (x, y, z), Y up  ->  Blender (-x, z, y), Z up.  A = [[-1,0,0],[0,0,1],[0,1,0]] (its own inverse, det +1).
  * Blender and Roblox cameras both look down their local -Z with +Y up, so a camera's world matrix converts
    with A on the LEFT only:  M_roblox = A @ (anchor^-1 @ M_blender).
  * Roblox Camera.FieldOfView is VERTICAL (FieldOfViewMode default). The vertical FOV is computed from the
    camera's lens, sensor and sensor fit and the scene's render aspect. Use sensor fit "Vertical" so the
    vertical FOV does not depend on the render size (players' screens vary; Roblox keeps vertical FOV).
  * Camera cuts: bind cameras to timeline markers (Ctrl+B in the timeline). When the active camera changes
    between two frames, that frame index goes in `cuts` and the player never interpolates across it.
  * The anchor is an Empty (or any object) standing where the Roblox anchor will be. Default: world origin.
    The Roblox anchor's LookVector (-Z) is the Empty's local -Y, so an R15 rig
    placed on the Empty facing -Y faces the anchor's LookVector in Roblox.

Use inside Blender (Blender MCP / Python console):
    exec(open(SKILL + '/scripts/blender_camera_bake.py').read())
    bake(out='/path/Intro_Camera.luau', scene='Cutscene', anchor='CS_Anchor', start=1, end=240)

Or in the background (no Blender window needed):
    /Applications/Blender.app/Contents/MacOS/Blender -b file.blend --python blender_camera_bake.py -- \
        --scene Cutscene --anchor CS_Anchor --start 1 --end 240 --out /path/Intro_Camera.luau [--json] [--step 1]

Then put the file's text in a ModuleScript (e.g. ReplicatedStorage.Cutscenes.Intro_Camera) and use it as a shot:
    { baked = require(ReplicatedStorage.Cutscenes.Intro_Camera) }
"""
import bpy
import json
import math
import sys
from mathutils import Matrix

A = Matrix(((-1, 0, 0, 0), (0, 0, 1, 0), (0, 1, 0, 0), (0, 0, 0, 1)))


def vertical_fov_deg(cam_obj, scene):
    d = cam_obj.data
    if d.type != 'PERSP':
        raise ValueError('only perspective cameras are supported (Roblox orthographic is a beta)')
    rx = scene.render.resolution_x * scene.render.pixel_aspect_x
    ry = scene.render.resolution_y * scene.render.pixel_aspect_y
    aspect = rx / ry
    fit = d.sensor_fit
    if fit == 'AUTO':
        # Blender applies sensor_width to the larger image dimension
        size = d.sensor_width
        fit = 'HORIZONTAL' if aspect >= 1 else 'VERTICAL'
    elif fit == 'HORIZONTAL':
        size = d.sensor_width
    else:
        size = d.sensor_height
    if fit == 'HORIZONTAL':
        fov_h = 2 * math.atan(size / 2 / d.lens)
        fov_v = 2 * math.atan(math.tan(fov_h / 2) / aspect)
    else:
        fov_v = 2 * math.atan(size / 2 / d.lens)
    return math.degrees(fov_v)


def to_roblox(m_world, anchor_inv, scale=1.0):
    m = A @ (anchor_inv @ m_world)
    r = m.to_3x3().normalized()  # strips any object scale
    p = m.translation * scale
    return [p.x, p.y, p.z, r[0][0], r[0][1], r[0][2], r[1][0], r[1][1], r[1][2], r[2][0], r[2][1], r[2][2]]


def bake(out=None, scene=None, camera=None, anchor=None, start=None, end=None, step=1, scale=1.0, as_json=False):
    sc = bpy.data.scenes[scene] if scene else bpy.context.scene
    anchor_obj = bpy.data.objects[anchor] if anchor else None
    start = sc.frame_start if start is None else start
    end = sc.frame_end if end is None else end
    fps = sc.render.fps / sc.render.fps_base / step
    frames, cuts, used = [], [], []
    prev_cam = None
    keep = sc.frame_current
    for f in range(start, end + 1, step):
        sc.frame_set(f)
        cam = bpy.data.objects[camera] if camera else sc.camera
        if cam is None:
            raise ValueError('scene has no active camera')
        if prev_cam is not None and cam != prev_cam:
            cuts.append(len(frames) + 1)  # 1-based index of the first frame after the cut (Luau arrays)
        prev_cam = cam
        if cam.name not in used:
            used.append(cam.name)
        anchor_inv = anchor_obj.matrix_world.inverted() if anchor_obj else Matrix.Identity(4)
        row = to_roblox(cam.matrix_world, anchor_inv, scale)
        row.append(vertical_fov_deg(cam, sc))
        frames.append(row)
    sc.frame_set(keep)
    data = {'fps': fps, 'fovMode': 'Vertical', 'cuts': cuts, 'frames': frames,
            'source': '%s / scene %s / frames %d-%d / cameras %s' % (bpy.path.basename(bpy.data.filepath) or 'unsaved', sc.name, start, end, ', '.join(used))}
    if as_json:
        text = json.dumps(data, separators=(',', ':'))
    else:
        rows = ',\n'.join('\t\t{' + ', '.join('%.4f' % v for v in row) + '}' for row in frames)
        text = ('-- Baked camera for CutscenePlayer (blender_camera_bake.py). Do not edit by hand: re-bake from Blender.\n'
                '-- %s\n'
                '-- Each frame: position x,y,z, rotation R00..R22 (Roblox, relative to the anchor), vertical FOV.\n'
                'return {\n\tfps = %s,\n\tfovMode = "Vertical",\n\tcuts = {%s},\n\tframes = {\n%s\n\t},\n}\n'
                % (data['source'], repr(fps), ', '.join(str(c) for c in cuts), rows))
    if out:
        with open(out, 'w') as fh:
            fh.write(text)
    print('baked %d frames at %s fps, cuts %s -> %s' % (len(frames), fps, cuts, out))
    return data


if __name__ == '__main__' and '--' in sys.argv:
    import argparse
    ap = argparse.ArgumentParser()
    ap.add_argument('--scene')
    ap.add_argument('--camera')
    ap.add_argument('--anchor')
    ap.add_argument('--start', type=int)
    ap.add_argument('--end', type=int)
    ap.add_argument('--step', type=int, default=1)
    ap.add_argument('--scale', type=float, default=1.0)
    ap.add_argument('--out', required=True)
    ap.add_argument('--json', action='store_true')
    a = ap.parse_args(sys.argv[sys.argv.index('--') + 1:])
    bake(out=a.out, scene=a.scene, camera=a.camera, anchor=a.anchor, start=a.start, end=a.end,
         step=a.step, scale=a.scale, as_json=a.json)
