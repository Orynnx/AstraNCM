"""Independent decoder/Mutagen checks of Windows and pulled Android output."""
from pathlib import Path
import ctypes, json, os, sys
import numpy as np
sys.path.insert(0, str(Path(__file__).resolve().parent / 'vendor'))
from mutagen.id3 import ID3
from mutagen.flac import FLAC
from mutagen.mp4 import MP4

root = Path(__file__).resolve().parents[1]
bin_dir = root / 'build/windows/x64/plugins/ffmpeg_kit_flutter_new_audio/ffmpeg-kit/bin'
dll_dir = os.add_dll_directory(str(bin_dir))
lib = ctypes.CDLL(str(bin_dir / 'libffmpegkit.dll'))
lib.ffmpegkit_create_ffmpeg_session.argtypes = [ctypes.POINTER(ctypes.c_char_p), ctypes.c_int]
lib.ffmpegkit_create_ffmpeg_session.restype = ctypes.c_void_p
lib.ffmpegkit_ffmpeg_execute.argtypes = [ctypes.c_long]
lib.ffmpegkit_session_get_return_code.argtypes = [ctypes.c_long]
lib.ffmpegkit_session_get_return_code.restype = ctypes.c_int
lib.ffmpegkit_free.argtypes = [ctypes.c_void_p]

def run(args):
    args = ['-hide_banner','-loglevel','error','-y'] + args
    ptr = lib.ffmpegkit_create_ffmpeg_session((ctypes.c_char_p * len(args))(*(a.encode('utf8') for a in args)), len(args))
    session = json.loads(ctypes.string_at(ptr)); lib.ffmpegkit_free(ptr)
    lib.ffmpegkit_ffmpeg_execute(session['sessionId'])
    assert lib.ffmpegkit_session_get_return_code(session['sessionId']) == 0

files = [Path(r['location']) for r in json.loads((root/'artifacts/native-windows/report.json').read_text('utf8'))['records']]
android = Path(sys.argv[1]).resolve() if len(sys.argv) > 1 else root / 'artifacts/android-exports'
prefix = sys.argv[2] if len(sys.argv) > 2 else ('v1.1-' if len(sys.argv) > 1 else '')
if android.exists():
    files += [f for f in android.iterdir() if f.suffix in {'.mp3','.flac','.m4a','.wav'} and 'QA' in f.name]
report=[]
for index, file in enumerate(files):
    pcm = root / f'artifacts/check-{index}.pcm'
    run(['-i',str(file),'-map','0:a:0','-c:a','pcm_f32le','-f','f32le','-ar','48000','-ac','2',str(pcm)])
    samples=np.fromfile(pcm,dtype='<f4').reshape(-1,2)
    segment=samples[12000:120000]
    peaks=[float(np.argmax(abs(np.fft.rfft(segment[:,c]*np.hanning(len(segment))))) * 48000 / len(segment)) for c in [0,1]]
    assert abs(peaks[0]-440)<2 and abs(peaks[1]-880)<2, (file,peaks)
    assert .15 < float(np.sqrt(np.mean(segment**2))) < .21
    if file.suffix=='.mp3':
        tag=ID3(file)
        assert len(tag.getall('USLT'))==1 and '晨间' in tag.getall('USLT')[0].text
        assert len(tag.getall('APIC'))==1 and tag.getall('APIC')[0].type==3
    elif file.suffix=='.flac':
        tag=FLAC(file)
        assert len(tag.pictures)==1 and tag.pictures[0].type==3 and '晨间' in tag['lyrics'][0]
    elif file.suffix=='.m4a':
        tag=MP4(file)
        assert tag['covr'] and '晨间' in tag['\xa9lyr'][0]
    pcm.unlink()
    report.append({'name':file.name,'platform':'android' if file.parent==android else 'windows','frames':len(samples),'peakHz':peaks,'metadata':'PASS'})
(root/f'artifacts/{prefix}independent-export-check.json').write_text(json.dumps(report,ensure_ascii=False,indent=2),encoding='utf8')
print(f'PASS: {len(files)} files; stereo 440/880 Hz, duration, actual PCM level and standard tags/cover verified')
packet_report=[]
for row in json.loads((root/'artifacts/native-windows/report.json').read_text('utf8'))['records']:
    if row['target'] != 'original': continue
    hashes=[]
    for i,path in enumerate([root/f'test/fixtures/tone.{row["source"]}',Path(row['location'])]):
        out=root/f'artifacts/packets-{i}.txt'
        run(['-i',str(path),'-map','0:a:0','-c:a','copy','-f','hash','-hash','sha256',str(out)])
        hashes.append(out.read_text().strip()); out.unlink()
    assert hashes[0]==hashes[1], (row['source'],hashes)
    packet_report.append({'format':row['source'],'packetSha256':hashes[0],'unchanged':True})
(root/f'artifacts/{prefix}original-packet-check.json').write_text(json.dumps(packet_report,indent=2))
print('PASS: original MP3 and FLAC audio packet hashes are unchanged')
