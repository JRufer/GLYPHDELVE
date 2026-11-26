"""Compile every pixel shader in the game as an Android phone would (GLSL ES 3.00).

Desktop OpenGL ignores precision qualifiers, so a shader that is fine on a PC can fail to
compile on a phone (the ending's sky once did: "overloaded functions must have the same
parameter precision qualifiers", because effect() must keep LOVE's default precision).
This wraps each shader in the source LOVE 11.5 itself puts around it for GLSL ES, read
as text from LOVE's wrap_GraphicsShader.lua, and runs glslangValidator on the result.

    python3 tools/check_shaders_es.py [path/to/wrap_GraphicsShader.lua]

Without a path it downloads that file for LOVE 11.5 into .cache/. Needs glslangValidator
(apt package glslang-tools). Exits 1 if any shader fails.
"""
import os, re, subprocess, sys, tempfile, urllib.request

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..')
URL = 'https://raw.githubusercontent.com/love2d/love/11.5/src/modules/graphics/wrap_GraphicsShader.lua'

def love_header():
    if len(sys.argv) > 1:
        path = sys.argv[1]
    else:
        path = os.path.join(ROOT, '.cache', 'love-11.5-wrap_GraphicsShader.lua')
        if not os.path.exists(path):
            os.makedirs(os.path.dirname(path), exist_ok=True)
            urllib.request.urlretrieve(URL, path)
    w = open(path, encoding='utf-8').read()   # read as text only, never run
    def lstr(name):
        return re.search(re.escape(name) + r'\s*=\s*\[\[(.*?)\]\]', w, re.S).group(1)
    pix = w[w.index('GLSL.PIXEL = {'):]
    pix = pix[:pix.index('\n}\n')]
    def field(k):
        return re.search(r'\b' + k + r'\s*=\s*\[\[(.*?)\]\]', pix, re.S).group(1)
    # the same order as createShaderStageCode("PIXEL", code, "glsl3", gles = true, ...)
    head = '\n'.join(['#version 300 es', '#define PIXEL PIXEL', '', '', '', lstr('GLSL.SYNTAX'),
                      field('HEADER'), lstr('GLSL.UNIFORMS'), lstr('GLSL.FUNCTIONS'),
                      field('FUNCTIONS'), field('MAIN'), '#line 1'])
    return head

def main():
    head = love_header()
    bad = n = 0
    with tempfile.TemporaryDirectory() as tmp:
        for fn in sorted(os.listdir(ROOT)):
            if not fn.endswith('.lua'):
                continue
            src = open(os.path.join(ROOT, fn), encoding='utf-8').read()
            for i, m in enumerate(re.finditer(r'\[(=*)\[(.*?)\]\1\]', src, re.S)):
                body = m.group(2)
                if not re.search(r'vec4\s+effect\s*\(', body):
                    continue
                line = src[:m.start()].count('\n') + 1
                p = os.path.join(tmp, '%s_%d.frag' % (fn[:-4], i))
                open(p, 'w').write(head + '\n' + body)
                r = subprocess.run(['glslangValidator', '-S', 'frag', p], capture_output=True, text=True)
                errs = [l for l in (r.stdout + r.stderr).splitlines() if 'ERROR' in l]
                n += 1
                if errs:
                    bad += 1
                    print('FAIL %s (shader at line %d):' % (fn, line))
                    for e in errs: print('   ', e)
                else:
                    print('ok   %s (shader at line %d)' % (fn, line))
    print('%d shaders, %d failed on GLSL ES' % (n, bad))
    sys.exit(1 if bad else 0)

if __name__ == '__main__':
    main()
