from pathlib import Path
import os
import re
import zipfile

root = Path(__file__).resolve().parents[1]
version = re.search(r'^version:\s*([^+\s]+)', (root / 'pubspec.yaml').read_text(encoding='utf-8'), re.M).group(1)
output = root / f'dist/AstraNCM-{version}-Source.zip'
output.parent.mkdir(exist_ok=True)
excluded = {'.git', '.gradle', '.dart_tool', '.local', 'build', 'ephemeral', 'vendor', '__pycache__', '.plugin_symlinks'}
files = [root / n for n in ['README.md', 'LICENSE', 'THIRD_PARTY_NOTICES.md', 'pubspec.yaml', 'pubspec.lock', 'analysis_options.yaml', '.gitignore', '.metadata']]
for folder in ['lib', 'android', 'windows', 'assets', 'licenses', 'test', 'integration_test', 'tools', 'docs']:
    for directory, subdirs, names in os.walk(root / folder, followlinks=False):
        subdirs[:] = [d for d in subdirs if d not in excluded]
        for name in names:
            if name in {'local.properties', 'key.properties'} or name.endswith(('.jks','.keystore','.log','.pyc')):
                continue
            files.append(Path(directory) / name)
with zipfile.ZipFile(output, 'w', zipfile.ZIP_DEFLATED, compresslevel=6) as archive:
    for file in files:
        if file.is_file():
            archive.write(file, Path('AstraNCM-Source') / file.relative_to(root))
    evidence = ['v1.1-final-ui-tests.log','v1.1-independent-audio.log','v1.1-independent-export-check.json','v1.1-original-packet-check.json','v1.1-android-native-report.json','v1.1-android-native.png','v1.1-all-tests.log','v1.1-layout.log','v1.1-cover-studio.log','v1.1-analyze.log','v1.1-windows-native.log','v1.1-android-native-final.log','claude-cover-design.png','claude-final-review.png','unit-layout.log','tag-regression.log','publish-test.log','windows-integration.log','android-integration.log','analyze.log','network-report.json','independent-export-check.json','original-packet-check.json','apk-signature.log','apk-elf-alignment.json','android-native-report.json','android-native.png','native-windows/report.json','native-windows/running-app.png','claude-collaboration.png']
    for name in evidence:
        file = root/'artifacts'/name
        if file.is_file(): archive.write(file, 'AstraNCM-Source/artifacts/'+name)
    for file in (root/'artifacts/design-after').glob('*.png'):
        archive.write(file, 'AstraNCM-Source/artifacts/design-after/'+file.name)
    for name in ['v1.1-batch-final.log', 'v1.1-apk-signature.log', 'v1.1-apk-alignment.log', 'v1.1-apk-metadata.txt', 'v1.1-android-release.png']:
        file = root/'artifacts'/name
        if file.is_file(): archive.write(file, 'AstraNCM-Source/artifacts/'+name)
    for file in (root/'artifacts').glob('v1.2*'):
        if file.is_file() and file.suffix in {'.log', '.json', '.txt', '.png'}:
            archive.write(file, 'AstraNCM-Source/artifacts/'+file.name)
    for folder in ['design-v1.2', 'design-v1.2.1', 'native-v12-windows']:
        for file in (root/'artifacts'/folder).glob('*'):
            if file.is_file() and file.suffix in {'.png', '.json'}:
                archive.write(file, 'AstraNCM-Source/artifacts/'+folder+'/'+file.name)
    for file in (root/'artifacts').glob('claude-v1.2-*.png'):
        archive.write(file, 'AstraNCM-Source/artifacts/'+file.name)
    for file in (root/'artifacts').glob('claude-copy-*.png'):
        archive.write(file, 'AstraNCM-Source/artifacts/'+file.name)
    assert not any('/.local/' in n or n.endswith(('.jks','.keystore')) for n in archive.namelist())
print(f'{output.name}: {output.stat().st_size} bytes, {len(files)} files; signing secrets excluded')


