#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
python3 - "${1:-dist/SmallBillAI-unsigned.ipa}" <<'PY'
import plistlib
import stat
import struct
import sys
from zipfile import ZipFile


def require(condition, description):
    if not condition:
        raise SystemExit(f"IPA verification failed: {description}")


def executable(archive, name):
    require(archive.getinfo(name).external_attr >> 16 & stat.S_IXUSR, "missing executable mode: " + name)
    binary = archive.read(name)
    magic, cpu, _, filetype, commands, size = struct.unpack_from("<6I", binary)
    require(magic == 0xFEEDFACF and cpu == 0x0100000C and filetype == 2, "expected an arm64 Mach-O executable")
    offset = 32
    require(offset + size <= len(binary), "load commands extend beyond executable")
    platform = minimum = sdk = None
    entry = False
    for _ in range(commands):
        require(offset + 8 <= 32 + size, "missing Mach-O load command")
        command, length = struct.unpack_from("<2I", binary, offset)
        require(length >= 8 and offset + length <= 32 + size, "invalid Mach-O load command")
        require(command != 0x1D, "executable contains a code signature or signed entitlements")
        if command == 0x19:
            file_offset, file_size = struct.unpack_from("<2Q", binary, offset + 40)
            require(file_offset + file_size <= len(binary), "Mach-O segment extends beyond executable")
        if command == 0x32:
            platform, minimum, sdk = struct.unpack_from("<3I", binary, offset + 8)
        if command == 0x80000028:
            entry = True
        offset += length
    require(entry and platform == 2 and minimum == (17 << 16), "missing iOS 17 executable entry or platform metadata")
    require(sdk >= (26 << 16), "linked SDK must support native Liquid Glass")
    return binary


root = "Payload/SmallBillAI.app/"
with ZipFile(sys.argv[1]) as archive:
    require(archive.testzip() is None, "corrupt ZIP members")
    names = set(archive.namelist())
    require(all(n == "Payload/" or n.startswith(root) for n in names), "unexpected payload layout")
    plist = plistlib.loads(archive.read(root + "Info.plist"))
    require(plist.get("CFBundleIdentifier") == "com.smallbillai.ios", "unexpected bundle ID")
    require(plist.get("CFBundlePackageType") == "APPL", "missing app bundle type")
    require(plist.get("CFBundleSupportedPlatforms") == ["iPhoneOS"], "expected an iPhone device build")
    require(plist.get("UIDeviceFamily") == [1], "expected an iPhone-only device family")
    require(plist.get("MinimumOSVersion") == "17.0", "unexpected minimum OS")
    require(plist.get("NSCameraUsageDescription"), "missing camera permission description")
    require(root + "AppIcon.png" in names, "missing app icon")
    require(root + "SmallBillAI_SmallBillAI.bundle/es.lproj/Localizable.strings" in names, "missing Spanish strings")
    require(not any("_CodeSignature/" in n or n.endswith(".mobileprovision") for n in names), "signed or provisioned bundle")
    executable(archive, root + plist["CFBundleExecutable"])

    plugin = root + "PlugIns/SmallBillShare.appex/"
    require(plugin + "Info.plist" in names, "missing Share extension bundle")
    require(plugin + "SmallBillAI_SmallBillShare.bundle/es.lproj/Localizable.strings" in names, "missing Share extension Spanish strings")
    extension = plistlib.loads(archive.read(plugin + "Info.plist"))
    require(extension.get("CFBundleIdentifier") == plist["CFBundleIdentifier"] + ".SmallBillShare", "unexpected Share extension bundle ID")
    require(extension.get("CFBundlePackageType") == "XPC!", "missing Share extension bundle type")
    require(all(extension[key] == plist[key] for key in ("CFBundleShortVersionString", "CFBundleVersion", "MinimumOSVersion")), "app and Share extension versions differ")
    registration = extension["NSExtension"]
    require(registration.get("NSExtensionPointIdentifier") == "com.apple.share-services", "missing Share extension registration")
    require(registration.get("NSExtensionPrincipalClass") == "SmallBillShareViewController", "unexpected Share extension controller")
    predicate = registration["NSExtensionAttributes"]["NSExtensionActivationRule"]
    require(all(kind in predicate for kind in ('UTI-CONFORMS-TO "public.image"', 'UTI-CONFORMS-TO "com.adobe.pdf"')), "Share extension activation rule must accept images and PDFs")
    binary = executable(archive, plugin + extension["CFBundleExecutable"])
    require(b"__objc_classlist" in binary and b"SmallBillShareViewController\0" in binary, "Share extension controller was stripped by the linker")
print("Verified unsigned arm64 iOS 17 IPA with Spanish resources and an embedded image/PDF Share extension.")
PY
