"""Generate original stereo tones and NCM fixtures with Claude's independent writer.
Uses the already-bundled FFmpeg runtime only to make test audio; no music downloads.
"""
import ctypes
import hashlib
import json
import os
from pathlib import Path
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[1]
reference = ROOT / 'tools/ncm_ref.py'
reference.write_text(reference.read_text(encoding='utf8').replace('\u00a0', ' '), encoding='utf8')
import ncm_ref

BIN = ROOT / 'build/windows/x64/plugins/ffmpeg_kit_flutter_new_audio/ffmpeg-kit/bin'
DLL_CONTEXT = os.add_dll_directory(str(BIN))
lib = ctypes.CDLL(str(BIN / 'libffmpegkit.dll'))
lib.ffmpegkit_create_ffmpeg_session.argtypes = [ctypes.POINTER(ctypes.c_char_p), ctypes.c_int]
lib.ffmpegkit_create_ffmpeg_session.restype = ctypes.c_void_p
lib.ffmpegkit_ffmpeg_execute.argtypes = [ctypes.c_long]
lib.ffmpegkit_ffmpeg_execute.restype = None
lib.ffmpegkit_session_get_return_code.argtypes = [ctypes.c_long]
lib.ffmpegkit_session_get_return_code.restype = ctypes.c_int
lib.ffmpegkit_free.argtypes = [ctypes.c_void_p]

def ffmpeg(args):
    arguments = ['-hide_banner', '-loglevel', 'error', '-nostdin', '-y'] + args
    array = (ctypes.c_char_p * len(arguments))(*(s.encode('utf8') for s in arguments))
    ptr = lib.ffmpegkit_create_ffmpeg_session(array, len(arguments))
    result = json.loads(ctypes.string_at(ptr))
    lib.ffmpegkit_free(ptr)
    sid = result['sessionId']
    lib.ffmpegkit_ffmpeg_execute(sid)
    code = lib.ffmpegkit_session_get_return_code(sid)
    if code != 0:
        raise RuntimeError(f'FFmpeg fixture generation failed: {code}')

fixtures = ROOT / 'test/fixtures'
fixtures.mkdir(parents=True, exist_ok=True)
demo = ROOT / 'assets/demo'
demo.mkdir(parents=True, exist_ok=True)
cover = Image.new('RGB', (240, 240), '#284f48')
draw = ImageDraw.Draw(cover)
for r in range(20, 175, 12):
    draw.ellipse((130-r, 135-r, 130+r, 135+r), outline='#729486', width=2)
draw.ellipse((24, 24, 55, 55), fill='#ecc29b')
cover.save(fixtures / 'cover.png')
image = (fixtures / 'cover.png').read_bytes()
manifest = {}
for fmt in ['flac', 'mp3']:
    audio = fixtures / f'tone.{fmt}'
    ffmpeg(['-f', 'lavfi', '-i', 'aevalsrc=0.25*sin(2*PI*440*t)|0.25*sin(2*PI*880*t):s=48000:d=3',
            '-c:a', 'flac' if fmt == 'flac' else 'libmp3lame', *([] if fmt == 'flac' else ['-b:a', '320k']), str(audio)])
    payload = audio.read_bytes()
    for variant in ['normal', 'no-meta', 'no-cover', 'cover-pad', 'dj', 'lying-format', 'bad-meta', 'bad-magic', 'bad-key']:
        name = f'{fmt}-{variant}.ncm'
        blob = ncm_ref.make(payload, image, variant=variant, pad=4099, meta={'duration': 3000})
        (fixtures / name).write_bytes(blob)
        manifest[name] = {'audioSha256': hashlib.sha256(payload).hexdigest(), 'format': fmt}
    demo_meta = {'musicName': '晨间频率' if fmt == 'flac' else '夜航信号', 'artist': [['Astra Lab', 1]],
                 'album': '示例音轨 · 合成音', 'duration': 3000, 'format': fmt}
    (demo / f'{fmt}.ncm').write_bytes(ncm_ref.make(payload, image, meta=demo_meta))

# An independent multi-chunk fixture verifies absolute stream position across reads.
payload = b'fLaC' + bytes(range(256)) * 4100 + b'tail'
(fixtures / 'large.ncm').write_bytes(ncm_ref.make(payload, image, variant='cover-pad', pad=261))
manifest['large.ncm'] = {'audioSha256': hashlib.sha256(payload).hexdigest(), 'format': 'flac'}
# Non-standard but encountered ID3-prefixed FLAC.
payload = b'ID3\x03\x00\x00\x00\x00\x00\x00' + (fixtures / 'tone.flac').read_bytes()
(fixtures / 'id3-flac.ncm').write_bytes(ncm_ref.make(payload, image))
manifest['id3-flac.ncm'] = {'audioSha256': hashlib.sha256(payload).hexdigest(), 'format': 'flac'}
(fixtures / 'manifest.json').write_text(json.dumps(manifest, indent=2), encoding='utf8')
print(json.dumps({'fixtures': len(manifest), 'goldenKeySha256': hashlib.sha256(ncm_ref.keystream(ncm_ref.DEFAULT_SEED)).hexdigest()}, indent=2))
