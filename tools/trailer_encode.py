"""One trailer clip from Godot's Movie Maker frames: PNG frames + WAV -> MP4.

    blender -b --factory-startup -P tools/trailer_encode.py -- <frames dir> <first> <last> <out.mp4> [width height]

<frames dir> holds f00000000.png ... and f.wav (the sound of the whole run,
from frame 0). Frames <first>..<last> become the clip, with their sound.
H.264 at near-lossless quality, AAC 192 kbit/s. Used by tools/trailer_clips.ps1.
"""
import os
import sys

import bpy

args = sys.argv[sys.argv.index("--") + 1:]
src, first, last, out = args[0], int(args[1]), int(args[2]), args[3]
width, height = (int(args[4]), int(args[5])) if len(args) > 5 else (1920, 1080)
fps = 60

scene = bpy.context.scene
scene.render.fps = fps
scene.render.fps_base = 1.0
scene.render.resolution_x = width
scene.render.resolution_y = height
scene.render.resolution_percentage = 100
scene.frame_start = 1
scene.frame_end = last - first + 1
# The frames are finished pictures: no film look on top of them.
scene.view_settings.view_transform = "Standard"
scene.view_settings.look = "None"
scene.view_settings.exposure = 0.0
scene.view_settings.gamma = 1.0
scene.display_settings.display_device = "sRGB"

ed = scene.sequence_editor_create()
strips = ed.strips if hasattr(ed, "strips") else ed.sequences
names = ["f%08d.png" % n for n in range(first, last + 1)]
missing = [n for n in names if not os.path.exists(os.path.join(src, n))]
if missing:
    sys.exit("Missing frames: %s ..." % missing[:3])
img = strips.new_image("frames", os.path.join(src, names[0]), 1, 1)
for n in names[1:]:
    img.elements.append(n)
wav = os.path.join(src, "f.wav")
if os.path.exists(wav):
    # The sound runs from the run's frame 0: slide it so frame <first> is frame 1.
    strips.new_sound("sound", wav, 2, 1 - first)

im = scene.render.image_settings
if hasattr(im, "media_type"):
    im.media_type = "VIDEO"
im.file_format = "FFMPEG"
ff = scene.render.ffmpeg
ff.format = "MPEG4"
ff.codec = "H264"
ff.constant_rate_factor = "PERC_LOSSLESS"
ff.ffmpeg_preset = "GOOD"
ff.gopsize = 30
ff.audio_codec = "AAC"
ff.audio_bitrate = 192
ff.audio_mixrate = 48000
scene.render.use_sequencer = True
scene.render.use_file_extension = False
scene.render.filepath = out
bpy.ops.render.render(animation=True)
print("Wrote", out)
