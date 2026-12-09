import hashlib, pathlib, plistlib, struct, subprocess, sys, xml.etree.ElementTree as ET
app, expanded, icon_file = map(pathlib.Path, sys.argv[1:4]); version=sys.argv[4]
p=plistlib.loads((app/'Contents/Info.plist').read_bytes())
assert p['CFBundleShortVersionString']==p['CFBundleVersion']==version
assert p['CFBundleIdentifier']=='org.mucus.utility'
assert p['CFBundleExecutable']=='muCus' and p['LSMinimumSystemVersion']=='13.0'
assert p['CFBundleIconFile']=='muCus.icns'
assert p.get('NSRemovableVolumesUsageDescription')
assert (app/'Contents/Resources/LICENSE').read_text().startswith('MIT License')
revision=p['MuCusBuildRevision']
assert len(revision)==12 and all(c in '0123456789abcdef' for c in revision)
assert revision in (app/'Contents/Resources/Credits.rtf').read_text()
source_root=pathlib.Path(__file__).resolve().parents[1]/'Sources'
source=b''.join(path.read_bytes() for path in sorted(source_root.glob('*.swift')))
assert hashlib.sha256(source).hexdigest()[:12] == revision, 'Bundle does not match current source'
build_info=subprocess.check_output(['/usr/bin/xcrun','vtool','-show-build',str(app/'Contents/MacOS/muCus')],text=True)
assert build_info.count('minos 13.0')==2, build_info
icns=icon_file.read_bytes()
assert icns[:4] == b'icns' and struct.unpack('>I', icns[4:8])[0] == len(icns)
expected={'icp4':16,'icp5':32,'icp6':64,'ic07':128,'ic08':256,'ic09':512,'ic10':1024}
slots={}
offset=8
while offset < len(icns):
    kind=icns[offset:offset+4].decode('ascii')
    length=struct.unpack('>I',icns[offset+4:offset+8])[0]
    assert length >= 24 and offset+length <= len(icns)
    data=icns[offset+8:offset+length]
    assert data[:8] == b'\x89PNG\r\n\x1a\n'
    size=struct.unpack('>II',data[16:24])
    if kind in expected:
        assert size == (expected[kind],expected[kind])
        slots[kind]=size[0]
    offset+=length
assert slots == expected, slots
payloads=list(expanded.glob('**/Payload/Applications/muCus.app'))
assert len(payloads)==1, payloads
subprocess.run(['/usr/bin/codesign','--verify','--strict',str(payloads[0])],check=True)
for relative in ['Contents/MacOS/muCus','Contents/Resources/muCus.icns','Contents/Resources/muCus.png','Contents/Info.plist']:
    assert (app/relative).read_bytes()==(payloads[0]/relative).read_bytes()
package=ET.parse(next(expanded.glob('**/PackageInfo'))).getroot()
assert package.attrib['identifier']=='org.mucus.utility.pkg'
assert package.attrib['version']==version and package.attrib['install-location']=='/'
assert package.find('scripts') is None
bundle=package.find('bundle')
assert bundle is not None and bundle.attrib['path']=='./Applications/muCus.app'
assert package.find('.//upgrade-bundle') is not None
assert package.attrib['relocatable']=='false'
assert not list(package.find('relocate'))
assert not list(expanded.glob('**/Scripts/*'))
dist=ET.parse(expanded/'Distribution').getroot()
assert dist.find('options').attrib['require-scripts']=='false'
assert dist.find('domains').attrib['enable_currentUserHome']=='false'
assert dist.find('.//os-version').attrib['min']=='13.0'
print('Verified app metadata, ICNS PNG resolutions from 16–1024 px, identical ZIP/PKG payloads, no installer scripts, fixed install path, and upgrade metadata.')

assert dist.find('welcome').attrib == {'file': 'welcome.rtfd', 'uti': 'com.apple.flat-rtfd'}
welcomes=list(expanded.glob('**/welcome.rtfd'))
assert len(welcomes)==1 and welcomes[0].is_file(), welcomes
root=pathlib.Path(__file__).resolve().parents[1]
tool=expanded.parent/'verify-installer-welcome'
subprocess.run(['/usr/bin/xcrun','clang','-fobjc-arc','-fno-modules',str(root/'scripts/create-installer-welcome.m'),'-framework','AppKit','-framework','Foundation','-o',str(tool)],check=True)
subprocess.run([str(tool),str(root/'Resources/muCus.png'),str(welcomes[0]),'--verify'],check=True)
assert (app/'Contents/Resources/muCus.png').read_bytes()==(root/'Resources/muCus.png').read_bytes()
print('Verified native installer icon display size and unchanged packaged original PNG.')
