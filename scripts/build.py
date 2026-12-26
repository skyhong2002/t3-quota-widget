#!/usr/bin/env python3
"""Build a locally signed native macOS WidgetKit app. Optional --install."""
import pathlib, plistlib, shutil, subprocess, sys, os
root = pathlib.Path(__file__).resolve().parents[1]
app = root / 'build/T3 帳號額度 Widget.app'
ext = app / 'Contents/PlugIns/T3Widget.appex'
for folder in (app/'Contents/MacOS', app/'Contents/Resources', ext/'Contents/MacOS'):
    folder.mkdir(parents=True, exist_ok=True)
def run(*args):
    subprocess.run(args, check=True)
run('swiftc', '-target', 'arm64-apple-macos14.0', '-parse-as-library', '-application-extension', str(root/'Sources/Widget.swift'), str(root/'Sources/LedgerWidgets.swift'), str(root/'Sources/Logos.swift'), '-o', str(ext/'Contents/MacOS/T3Widget'), '-framework', 'WidgetKit', '-framework', 'SwiftUI', '-Xlinker', '-e', '-Xlinker', '_NSExtensionMain')
run('swiftc', str(root/'Sources/Host.swift'), '-o', str(app/'Contents/MacOS/T3Host'), '-framework', 'WidgetKit', '-framework', 'AppKit')
shutil.copy2(root/'scripts/reader.py', app/'Contents/Resources/reader.py')
# Render the same artwork for Finder, Spotlight and the widget gallery.
iconset = root/'build/AppIcon.iconset'
iconset.mkdir(exist_ok=True)
for size in (16, 32, 128, 256, 512):
    for scale, suffix in ((1, ''), (2, '@2x')):
        png = iconset/f'icon_{size}x{size}{suffix}.png'
        subprocess.run(['sips', '-s', 'format', 'png', '-Z', str(size * scale),
                        root/'Assets/AppIcon.svg', '--out', png], check=True, stdout=subprocess.DEVNULL)
icon = app/'Contents/Resources/AppIcon.icns'
run('iconutil', '-c', 'icns', str(iconset), '-o', str(icon))
(ext/'Contents/Resources').mkdir(exist_ok=True)
shutil.copy2(icon, ext/'Contents/Resources'/icon.name)
base = dict(CFBundleIconFile=icon.name, CFBundleDevelopmentRegion='en', CFBundleVersion='29', CFBundleShortVersionString='1.19.2', LSMinimumSystemVersion='14.0', CFBundleSupportedPlatforms=['MacOSX'], DTPlatformName='macosx', DTSDKName='macosx27.0')
(app/'Contents/Info.plist').write_bytes(plistlib.dumps(dict(base, CFBundlePackageType='APPL', CFBundleIdentifier='tw.skyhong.t3usage', CFBundleExecutable='T3Host', CFBundleName='T3 帳號額度 Widget', CFBundleDisplayName='T3 帳號額度 Widget', LSHasLocalizedDisplayName=True, CFBundleURLTypes=[{'CFBundleURLName': 'tw.skyhong.t3usage', 'CFBundleURLSchemes': ['t3quota']}], LSUIElement=True)))
(ext/'Contents/Info.plist').write_bytes(plistlib.dumps(dict(base, CFBundlePackageType='XPC!', CFBundleIdentifier='tw.skyhong.t3usage.widget', CFBundleExecutable='T3Widget', CFBundleName='T3 帳號額度', CFBundleDisplayName='T3 帳號額度', NSExtension={'NSExtensionPointIdentifier':'com.apple.widgetkit-extension'})))
# Finder, Spotlight and the widget gallery show the name in the Mac's language.
for bundle, zh, en in ((app, 'T3 帳號額度 Widget', 'T3 Quota Widget'), (ext, 'T3 帳號額度', 'T3 Quota')):
    for language, name in (('zh-Hant', zh), ('en', en)):
        folder = bundle/'Contents/Resources'/(language + '.lproj'); folder.mkdir(parents=True, exist_ok=True)
        (folder/'InfoPlist.strings').write_text('CFBundleDisplayName = "%s";\nCFBundleName = "%s";\n' % (name, name))
def sign(bundle, ent):
    run('codesign', '--force', '--sign', '-', '--entitlements', str(root/ent), str(bundle))
sign(ext, 'widget.entitlements'); sign(app, 'host.entitlements')
if '--install' in sys.argv:
    home = pathlib.Path.home(); uid = os.getuid()
    subprocess.run(['launchctl','bootout',f'gui/{uid}/tw.skyhong.t3usage'],capture_output=True)
    subprocess.run(['pkill','-TERM','-x','T3Host'],capture_output=True)
    dest = pathlib.Path('/Applications') / app.name
    # Stop the old extension and unregister both copies before changing versions.
    subprocess.run(['pkill','-TERM','-x','T3Widget'],capture_output=True)
    lsregister = '/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister'
    for bundle in (app, dest):
        subprocess.run(['pluginkit','-r',str(bundle/'Contents/PlugIns/T3Widget.appex')],capture_output=True)
        subprocess.run([lsregister,'-u',str(bundle)],capture_output=True)
    # Clear this extension's cached Edit Widgets gallery snapshots so layout changes show up.
    snapshots = home/'Library/Containers/tw.skyhong.t3usage.widget/Data/SystemData/com.apple.chrono/snapshots'
    if snapshots.is_dir():
        for child in snapshots.iterdir():
            shutil.rmtree(child) if child.is_dir() else child.unlink()
    if dest.exists(): shutil.rmtree(dest)
    shutil.copytree(app,dest)
    shared = pathlib.Path('/Users/Shared/T3QuotaWidget'); shared.mkdir(exist_ok=True); shared.chmod(0o700)
    logs = home/'Library/Application Support/T3UsageDesktop'; logs.mkdir(parents=True,exist_ok=True)
    agents = home/'Library/LaunchAgents'; agents.mkdir(parents=True,exist_ok=True)
    agent = agents/'tw.skyhong.t3usage.plist'
    agent.write_bytes(plistlib.dumps({'Label':'tw.skyhong.t3usage','ProgramArguments':[str(dest/'Contents/MacOS/T3Host')],'RunAtLoad':True,'KeepAlive':True,'StandardOutPath':str(logs/'widget.log'),'StandardErrorPath':str(logs/'widget-error.log')}))
    run('/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister','-f',str(dest))
    run('pluginkit','-a',str(dest/'Contents/PlugIns/T3Widget.appex'))
    run('launchctl','bootstrap',f'gui/{uid}',str(agent))
print(app)
