import json
import plistlib
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


def main() -> int:
    errors = []

    # 1. Validate XML plists
    for plist_path in [
        ROOT / "Application/Resources/Info.plist",
        ROOT / "Application/Resources/AtelierStudio.entitlements",
    ]:
        try:
            with plist_path.open("rb") as f:
                plistlib.load(f)
        except Exception as exc:
            errors.append(f"Invalid plist {plist_path}: {exc}")

    # 2. Validate Asset Catalog JSONs
    for json_path in (ROOT / "Application/Resources/Assets.xcassets").rglob("*.json"):
        try:
            json.loads(json_path.read_text(encoding="utf-8"))
        except Exception as exc:
            errors.append(f"Invalid JSON {json_path}: {exc}")

    # 3. Validate project.pbxproj integrity
    pbxproj_path = ROOT / "AtelierStudio.xcodeproj/project.pbxproj"
    paths = []
    if not pbxproj_path.exists():
        errors.append("Missing AtelierStudio.xcodeproj/project.pbxproj")
    else:
        content = pbxproj_path.read_text(encoding="utf-8")
        paths = re.findall(r'path = "([^"]+)"; sourceTree = SOURCE_ROOT;', content)
        for rel in paths:
            if not (ROOT / rel).exists():
                errors.append(f"pbxproj references missing file: {rel}")

        on_disk = {
            p.relative_to(ROOT).as_posix()
            for p in list((ROOT / "Application").rglob("*.swift"))
            + list((ROOT / "Application").rglob("*.metal"))
            + list((ROOT / "Tests").rglob("*.swift"))
        }
        missing_in_proj = sorted(on_disk - set(paths))
        for m in missing_in_proj:
            errors.append(f"Source file not in pbxproj: {m}")

        defs = re.findall(r'^\t\t([A-F0-9]{24}) (?:/\*.*?\*/ )?= \{', content, re.MULTILINE)
        if len(defs) != len(set(defs)):
            errors.append("Duplicate object UUIDs detected in project.pbxproj")

    # 4. Validate Metal shader entry points referenced by MetalContext.swift
    metal_src = (ROOT / "Application/Metal/StudioShaders.metal").read_text(encoding="utf-8")
    metal_ctx = (ROOT / "Application/Metal/MetalContext.swift").read_text(encoding="utf-8")
    for fn in ["brushStampCompute", "smudgeStampCompute", "liquifyCompute", "blendLayerTileCompute", "canvasQuadVertex", "canvasQuadFragment"]:
        if fn not in metal_src:
            errors.append(f"Missing Metal shader function in StudioShaders.metal: {fn}")
        if f'"{fn}"' not in metal_ctx:
            errors.append(f"MetalContext.swift does not reference shader function: {fn}")

    # 5. Check brace balance & required framework imports
    import_checks = {
        "UIKit": ["UIImage", "UIColor", "UITouch", "UIView", "UIActivityViewController", "UIGraphicsImageRenderer", "UIGraphicsPDFRenderer", "UIPencilInteraction", "UIFont", "NSAttributedString"],
        "ImageIO": ["CGImageDestination", "CGImageSource", "kCGImageProperty"],
        "CoreText": ["CTFramesetter", "CTFrameDraw", "CTFontManager"],
        "CoreImage": ["CIContext", "CIImage", "CIFilter", "CIVector", "CIColor"],
        "AVFoundation": ["AVAssetWriter", "AVVideoCodec"],
        "SceneKit": ["SCNScene", "SCNView", "SCNNode", "SCNMaterial"],
        "ModelIO": ["MDLAsset"],
        "Metal": ["MTLDevice", "MTLTexture", "MTLCommandBuffer"],
        "MetalKit": ["MTKView"],
        "Compression": ["compression_encode_buffer", "compression_decode_buffer"],
        "Combine": ["ObservableObject", "@Published", "PassthroughSubject"],
    }

    for src in list((ROOT / "Application").rglob("*.swift")) + list((ROOT / "Application").rglob("*.metal")) + list((ROOT / "Tests").rglob("*.swift")):
        text = src.read_text(encoding="utf-8")
        if text.count("{") != text.count("}"):
            errors.append(f"Unbalanced braces in {src.relative_to(ROOT)}")
        if src.suffix == ".swift" and src.parent.name != "Tests":
            for mod, syms in import_checks.items():
                if any(s in text for s in syms) and f"import {mod}" not in text:
                    errors.append(f"Missing import {mod} in {src.relative_to(ROOT)}")

    if errors:
        print("VALIDATION FAILED:")
        for err in errors:
            print(" -", err)
        return 1

    print("VALIDATION PASSED:")
    print(" - Verified Info.plist, entitlements, Assets.xcassets JSONs")
    print(f" - Verified project.pbxproj references ({len(paths)} files, unique UUIDs)")
    print(" - Verified all 6 Metal shader kernels, framework imports, and brace balance")
    return 0


if __name__ == "__main__":
    sys.exit(main())
