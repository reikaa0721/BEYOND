"""Linux EGL visual studies only. No iOS, Metal, camera, ARKit or app UI is run.

Install with python -m pip install moderngl==5.13.0 Pillow==13.0.0 numpy==2.3.5
Run from checkout with python Scripts/study.py [output directory].
The mechanical GLSL substitutions target World.metal and are not a compiler.
"""
from pathlib import Path
import re
import sys

import moderngl
import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
SOURCE = (ROOT / "App/World.metal").read_text()
OUTPUT = Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT / "evidence/glsl"
OUTPUT.mkdir(exist_ok=True, parents=True)


def fragment():
    worlds = SOURCE[SOURCE.index("float hash21"):SOURCE.index("float3 cameraRGB")]
    camera = SOURCE[SOURCE.index("float3 cameraRGB"):SOURCE.index("fragment float4 fragmentMain")]
    composite = SOURCE[SOURCE.index("    float2 uv = in.ndc"):]
    src = worlds + camera + "vec4 composite(){\n" + composite
    src = re.sub(r"constexpr sampler s\([^;]+;", "", src)
    src = src.replace("in.ndc", "ndc").replace("in.position", "gl_FragCoord")
    src = re.sub(r"(y|cbcr|depthTex)\.sample\(s,", r"texture(\1,", src)
    src = src.replace("texture2d<float>", "sampler2D").replace("atan2", "atan")
    src = re.sub(r"float([234])", r"vec\1", src)
    src = re.sub(r"\b(map|sample|point|filter|half|smooth|packed|active)\b", r"s_\1", src)
    return """#version 330 core
#define saturate(x) clamp(x,0.,1.)
in vec2 ndc; out vec4 pixel;
struct Universe {mat4 rays, uvTransform; vec4 eyeTime, settings, effects;};
uniform Universe u;
uniform sampler2D y, cbcr, depthTex;
""" + src + "\nvoid main(){pixel=composite();}\n"


ctx = moderngl.create_standalone_context(backend="egl")
print("GLSL study only,", ctx.info["GL_RENDERER"])
program = ctx.program(vertex_shader="""#version 330 core
out vec2 ndc;
void main(){
    ndc=vec2(gl_VertexID==1?3:-1, gl_VertexID==2?3:-1);
    gl_Position=vec4(ndc,0,1);
}
""", fragment_shader=fragment())
triangle = ctx.vertex_array(program, [])
w, h = 350, 760
target = ctx.simple_framebuffer((w, h))
target.use()
program["u.uvTransform"].value = tuple(np.eye(4).ravel().tolist())
iy, ix = np.indices((h, w))
base = ((ix // 24 + iy // 24) % 2) * 0.05 + 0.34
depth = np.where((abs(ix - w*0.35) < 10) & (iy > h*0.37), 1, 2.1)
textures = []
layers = [("y", 1, base), ("cbcr", 2, np.full((h, w, 2), 0.5)), ("depthTex", 1, depth)]
for slot, (name, channels, data) in enumerate(layers):
    tex = ctx.texture((w, h), channels, data.astype("f4").tobytes(), dtype="f4")
    tex.filter = (moderngl.NEAREST,)*2 if slot == 2 else (moderngl.LINEAR,)*2
    tex.repeat_x = tex.repeat_y = False
    tex.use(slot)
    textures.append(tex)
    program[name].value = slot


def render(mode, world, effect=0, occlude=0, opening=1):
    program["u.settings"].value = (world, mode, effect, 1)
    program["u.effects"].value = (occlude, 0.52, opening, w)
    triangle.render(vertices=3)
    return np.frombuffer(target.read(), dtype="uint8").reshape(h, w, 3)[::-1]


def save(images, name):
    Image.fromarray(np.concatenate(images, axis=1)).save(OUTPUT / name)


def inward(x):
    program["u.eyeTime"].value = (x, 0, 9, 5)
    program["u.rays"].value = (1, 0, 0, 0, 0, h/w, 0, 0, -x, 0, -9, 0, 0, 0, 0, 1)
    return [render(0, i) for i in range(3)]


views = inward(0)
shifted = inward(1)
save(views, "glsl-worlds.png")
save(shifted, "glsl-side.png")
for index, (center, side, again) in enumerate(zip(views, shifted, inward(0))):
    assert np.array_equal(center, again)
    assert center.std() > 12
    change = np.mean(abs(center.astype(float) - side))
    assert change > 1
    print(f"world {index}: repeatable, spread {center.std():.2f}, mean view delta {change:.2f}")

program["u.eyeTime"].value = (0, 0, 4, 5)
program["u.rays"].value = tuple(np.diag([0.39, 0.39*h/w, -1, 1]).ravel().tolist())
original = render(1, 0)
covered = depth < 2
apertures = []
for i in range(4):
    test = render(2, i % 3, i)
    sample = render(2, i % 3, i, 1)
    closed = render(2, i % 3, i, 1, 0)
    assert np.array_equal(closed, original)
    assert np.array_equal(sample[covered], original[covered])
    assert np.array_equal(sample[~covered], test[~covered])
    assert np.any(test[covered] != sample[covered])
    assert np.array_equal(sample[[0, -1]], original[[0, -1]])
    print(f"effect {i}: synthetic occlusion OK, {np.count_nonzero(np.any(sample != original, axis=2))} changed pixels")
    apertures.append(sample)
save(apertures, "glsl-apertures.png")
