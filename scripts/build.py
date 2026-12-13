import pathlib, plistlib, shutil, subprocess
root = pathlib.Path(__file__).resolve().parents[1]
out = root / 'src'
app = root / 'build/Suisser.app'
if app.exists():
    shutil.rmtree(app)
contents = app / 'Contents'
resources = contents / 'Resources'
binary = contents / 'MacOS'
resources.mkdir(parents=True, exist_ok=True)
binary.mkdir(parents=True, exist_ok=True)
for name in ('translations.json', 'app_worker.py', 'app_history.py', 'download_worker.py', 'swisstransfer.py', 'swiss_web.py'):
    shutil.copy2(out / name, resources / name)
shutil.copy2(out / 'browser_bridge.py', resources / 'browser_bridge.py')
shutil.copytree(root / 'extension', resources / 'Chrome Extension', dirs_exist_ok=True)
for source in (root / 'assets/SuisserTemplate.png', root / 'assets/Suisser.icns'):
    if source.exists(): shutil.copy2(source, resources / source.name)
shutil.copy2(root / 'assets/Suisser.png', resources / 'SuisserDock.png')
info = dict(CFBundleIdentifier='it.giulioschiavo.swisstransfer.app',
            CFBundleName='Suisser', CFBundleDisplayName='Suisser',
            CFBundleExecutable='Suisser', CFBundlePackageType='APPL',
            CFBundleShortVersionString='2.2.1', CFBundleVersion='23', CFBundleIconFile='Suisser.icns',
            CFBundleDevelopmentRegion='it', CFBundleLocalizations=['it', 'en'],
            NSHumanReadableCopyright='© 2026 Giulio Schiavo',
            LSMinimumSystemVersion='13.0', NSHighResolutionCapable=True,
            CFBundleURLTypes=[dict(CFBundleURLName='Suisser download', CFBundleURLSchemes=['gs-swisstransfer'])],
            CFBundleDocumentTypes=[dict(CFBundleTypeName='File e cartelle da inviare',
                CFBundleTypeRole='Viewer', LSHandlerRank='Alternate',
                LSItemContentTypes=['public.item'])])
(contents / 'Info.plist').write_bytes(plistlib.dumps(info))
for language, description in [('it', 'File e cartelle da inviare'), ('en', 'Files and folders to send')]:
    locale = resources / (language + '.lproj')
    locale.mkdir(exist_ok=True)
    (locale / 'InfoPlist.strings').write_bytes(plistlib.dumps({'CFBundleDisplayName': 'Suisser', 'CFBundleTypeName': description}))
main = root / 'build/main.swift'
shutil.copy2(out / 'SwissTransfer.swift', main)
import argparse
parser = argparse.ArgumentParser()
parser.add_argument('--arch', choices=['host', 'arm64', 'x86_64', 'universal'], default='host')
args = parser.parse_args()
architectures = ['arm64', 'x86_64'] if args.arch == 'universal' else [args.arch]
parts = []
for architecture in architectures:
    destination = binary / ('Suisser' if architecture == 'host' else 'Suisser-' + architecture)
    command = ['/usr/bin/xcrun', 'swiftc', '-swift-version', '5', '-O', '-module-cache-path', str(root / 'build/swift-cache')]
    if architecture != 'host': command += ['-target', architecture + '-apple-macosx13.0']
    command += [str(main), str(out / 'DownloadCenter.swift'), str(out / 'Localize.swift'), str(out / 'AppTools.swift'), str(out / 'Settings.swift'), '-o', str(destination)]
    subprocess.run(command, check=True)
    parts.append(destination)
if args.arch == 'universal':
    subprocess.run(['/usr/bin/lipo', '-create', *map(str, parts), '-output', str(binary / 'Suisser')], check=True)
    for part in parts: part.unlink()
elif args.arch != 'host':
    parts[0].rename(binary / 'Suisser')
subprocess.run(['/usr/bin/codesign', '--force', '--deep', '--sign', '-', str(app)], check=True)
print(app)
