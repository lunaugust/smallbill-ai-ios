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
    spanish = "SmallBillAI_SmallBillImport.bundle/es.lproj/Localizable.strings"
    require(root + spanish in names, "missing app Spanish strings")
    require(not any("_CodeSignature/" in n or n.endswith(".mobileprovision") for n in names), "signed or provisioned bundle")
    executable(archive, root + plist["CFBundleExecutable"])

    registrations = {
        "SmallBillShare": ("com.apple.share-services", "SmallBill AI"),
        "SmallBillAction": ("com.apple.ui-services", "Importar en SmallBill"),
    }
    expected_plugins = {root + f"PlugIns/{name}.appex/Info.plist" for name in registrations}
    require({n for n in names if n.startswith(root + "PlugIns/") and n.endswith(".appex/Info.plist")} == expected_plugins,
            "expected exactly the Share and Action extension bundles")
    activation = (
        'extensionItems.@count == 1 AND SUBQUERY(extensionItems, $item, $item.attachments.@count == 1 AND '
        'SUBQUERY($item.attachments, $attachment, ANY $attachment.registeredTypeIdentifiers UTI-CONFORMS-TO "com.adobe.pdf" '
        'OR ANY $attachment.registeredTypeIdentifiers UTI-CONFORMS-TO "public.image").@count == 1).@count == 1'
    )
    for name, (point, title) in registrations.items():
        plugin = root + f"PlugIns/{name}.appex/"
        extension = plistlib.loads(archive.read(plugin + "Info.plist"))
        require(extension.get("CFBundleIdentifier") == plist["CFBundleIdentifier"] + "." + name, f"{name} bundle ID")
        require(extension.get("CFBundlePackageType") == "XPC!", f"{name} bundle type")
        require(extension.get("CFBundleDisplayName") == title, f"{name} display name")
        require(extension.get("CFBundleDevelopmentRegion") == "es", f"{name} development language")
        require(all(extension.get(key) == plist[key] for key in ("CFBundleShortVersionString", "CFBundleVersion", "MinimumOSVersion")),
                f"{name} app and extension versions differ")
        registration = extension["NSExtension"]
        controller = name + "ViewController"
        require(registration.get("NSExtensionPointIdentifier") == point, f"{name} extension point")
        require(registration.get("NSExtensionPrincipalClass") == controller, f"{name} principal class")
        predicate = registration["NSExtensionAttributes"]["NSExtensionActivationRule"]
        require(predicate == activation, f"{name} activation rule must accept one image or PDF")
        require(plugin + spanish in names, f"missing {name} Spanish strings")
        require(archive.read(plugin + spanish) == archive.read(root + spanish), f"{name} Spanish strings differ from app")
        binary = executable(archive, plugin + extension["CFBundleExecutable"])
        require(b"__objc_classlist" in binary and controller.encode() + b"\0" in binary,
                f"{name} controller was stripped by the linker")
        if name == "SmallBillAction":
            require(extension.get("CFBundleSymbolName") == "doc.badge.plus", "unexpected Action extension symbol")
print("Verified unsigned arm64 iOS 17 IPA with Spanish resources and embedded image/PDF Share and Action extensions.")
PY
