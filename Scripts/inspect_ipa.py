"""Independent check on the downloaded artifact. Run in directory with SHA256SUMS and BEYOND.ipa."""
import hashlib, zipfile, plistlib, json, struct, pathlib
ipa=pathlib.Path("BEYOND.ipa")
sha=hashlib.sha256(ipa.read_bytes()).hexdigest()
assert sha==pathlib.Path("SHA256SUMS").read_text().split()[0]
prefix="Payload/BEYOND.app/"
with zipfile.ZipFile(ipa) as archive:
    assert archive.testzip() is None
    for n in archive.namelist():
        assert (n.startswith(prefix) or n=="Payload/") and ".." not in n and "embedded.mobileprovision" not in n and "_CodeSignature" not in n
    def read(name): return archive.read(prefix+name)
    pl=plistlib.loads(read("Info.plist"))
    assert pl["MinimumOSVersion"]=="17.0" and pl["CFBundleIdentifier"]=="studio.beyond.window"
    assert pl["DTPlatformName"]=="iphoneos" and pl["CFBundleExecutable"]=="BEYOND"
    assert pl["NSCameraUsageDescription"] and pl["NSMotionUsageDescription"]
    assert read("default.metallib").startswith(b"MTLB") and len(read("Assets.car"))>10000
    binary=read("BEYOND")
    magic,cpu,sub,ft,ncmds,total,flags,_=struct.unpack_from("<8I",binary)
    assert magic==0xfeedfacf and cpu==0x100000c and ft==2
    cmds=[]; libs=[]; pos=32; platform=None
    for _ in range(ncmds):
        cmd,size=struct.unpack_from("<II",binary,pos)
        assert size>=8 and pos+size<=32+total
        cmds.append(cmd)
        if cmd in (0xc,0x80000018,0x8000001f,0x80000023):
            offset=struct.unpack_from("<I",binary,pos+8)[0]
            lib=binary[pos+offset:pos+size].split(b"\0")[0].decode()
            assert lib.startswith(("/System/Library/","/usr/lib/","@rpath/libswift"))
            libs.append(lib)
        if cmd==0x32: platform,minos,sdk=struct.unpack_from("<III",binary,pos+8)
        pos+=size
    assert pos==32+total and platform==2 and minos==17<<16 and 0x1d not in cmds
    assert any("ARKit.framework" in l for l in libs)
    print(json.dumps(dict(commit=pathlib.Path("audit.txt").read_text().split()[0],sha256=sha,
        compressedBytes=ipa.stat().st_size,arm64=True,platform="iPhoneOS",sdk=pl["DTSDKName"],
        minOS=pl["MinimumOSVersion"],name=pl["CFBundleIdentifier"],version=pl["CFBundleShortVersionString"],
        build=pl["CFBundleVersion"],libraryCount=len(libs),signature=None,profile=None,
        metalBytes=len(read("default.metallib")),checks="PASS"),indent=2))
