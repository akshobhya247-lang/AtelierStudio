import hashlib
import os
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
APP_DIR = ROOT / "Application"
TESTS_DIR = ROOT / "Tests"
XCODEPROJ_DIR = ROOT / "AtelierStudio.xcodeproj"

MODULE_DIRS = [
    "App", "Navigation", "Gallery", "Canvas", "Rendering", "Metal",
    "Brushes", "BrushStudio", "Layers", "Selection", "Transform",
    "Colour", "Adjustments", "Filters", "DrawingGuides", "Text",
    "Animation", "Pages", "Timelapse", "References", "ThreeD",
    "ImportExport", "Documents", "Persistence", "Gestures",
    "Accessibility", "Settings", "Shared", "Resources"
]


def uid(key: str) -> str:
    return hashlib.sha1(key.encode("utf-8")).hexdigest()[:24].upper()


def ensure_module_dirs():
    for mod in MODULE_DIRS:
        (APP_DIR / mod).mkdir(parents=True, exist_ok=True)
    TESTS_DIR.mkdir(parents=True, exist_ok=True)
    XCODEPROJ_DIR.mkdir(parents=True, exist_ok=True)


def collect_sources():
    app_sources = []
    for p in sorted(APP_DIR.rglob("*")):
        if p.is_file() and p.suffix in {".swift", ".metal"}:
            app_sources.append(p.relative_to(ROOT).as_posix())

    test_sources = []
    for p in sorted(TESTS_DIR.rglob("*.swift")):
        if p.is_file():
            test_sources.append(p.relative_to(ROOT).as_posix())

    return app_sources, test_sources


def generate_pbxproj():
    ensure_module_dirs()
    app_sources, test_sources = collect_sources()

    # Fixed IDs
    root_project_id = uid("project:root")
    main_group_id = uid("group:main")
    app_group_id = uid("group:Application")
    tests_group_id = uid("group:Tests")
    products_group_id = uid("group:Products")

    app_target_id = uid("target:AtelierStudio")
    test_target_id = uid("target:AtelierStudioTests")

    app_product_ref_id = uid("product:AtelierStudio.app")
    test_product_ref_id = uid("product:AtelierStudioTests.xctest")

    app_sources_phase_id = uid("phase:app:sources")
    app_resources_phase_id = uid("phase:app:resources")
    app_frameworks_phase_id = uid("phase:app:frameworks")

    test_sources_phase_id = uid("phase:test:sources")
    test_frameworks_phase_id = uid("phase:test:frameworks")

    proj_cfg_list_id = uid("cfglist:project")
    proj_debug_id = uid("cfg:project:Debug")
    proj_release_id = uid("cfg:project:Release")

    app_cfg_list_id = uid("cfglist:app")
    app_debug_id = uid("cfg:app:Debug")
    app_release_id = uid("cfg:app:Release")

    test_cfg_list_id = uid("cfglist:test")
    test_debug_id = uid("cfg:test:Debug")
    test_release_id = uid("cfg:test:Release")

    target_dep_id = uid("dep:test->app")
    container_proxy_id = uid("proxy:test->app")

    assets_ref_id = uid("fileref:Application/Resources/Assets.xcassets")
    assets_build_id = uid("buildfile:Application/Resources/Assets.xcassets")
    info_plist_ref_id = uid("fileref:Application/Resources/Info.plist")
    entitlements_ref_id = uid("fileref:Application/Resources/AtelierStudio.entitlements")

    file_refs = []
    build_files = []

    def add_fileref(rel_path: str, file_type: str):
        fid = uid(f"fileref:{rel_path}")
        name = Path(rel_path).name
        file_refs.append(
            f'\t\t{fid} /* {name} */ = {{isa = PBXFileReference; lastKnownFileType = {file_type}; name = "{name}"; path = "{rel_path}"; sourceTree = SOURCE_ROOT; }};'
        )
        return fid

    app_build_ids = []
    app_group_children_by_mod = {m: [] for m in MODULE_DIRS}

    for rel in app_sources:
        ftype = "sourcecode.metal" if rel.endswith(".metal") else "sourcecode.swift"
        fid = add_fileref(rel, ftype)
        bid = uid(f"buildfile:{rel}")
        build_files.append(f'\t\t{bid} /* {Path(rel).name} in Sources */ = {{isa = PBXBuildFile; fileRef = {fid} /* {Path(rel).name} */; }};')
        app_build_ids.append((bid, Path(rel).name))
        parts = Path(rel).parts
        if len(parts) >= 2 and parts[1] in app_group_children_by_mod:
            app_group_children_by_mod[parts[1]].append((fid, Path(rel).name))

    # Special resource file refs
    file_refs.append(f'\t\t{assets_ref_id} /* Assets.xcassets */ = {{isa = PBXFileReference; lastKnownFileType = folder.assetcatalog; name = "Assets.xcassets"; path = "Application/Resources/Assets.xcassets"; sourceTree = SOURCE_ROOT; }};')
    file_refs.append(f'\t\t{info_plist_ref_id} /* Info.plist */ = {{isa = PBXFileReference; lastKnownFileType = text.plist.xml; name = "Info.plist"; path = "Application/Resources/Info.plist"; sourceTree = SOURCE_ROOT; }};')
    file_refs.append(f'\t\t{entitlements_ref_id} /* AtelierStudio.entitlements */ = {{isa = PBXFileReference; lastKnownFileType = text.plist.entitlements; name = "AtelierStudio.entitlements"; path = "Application/Resources/AtelierStudio.entitlements"; sourceTree = SOURCE_ROOT; }};')
    build_files.append(f'\t\t{assets_build_id} /* Assets.xcassets in Resources */ = {{isa = PBXBuildFile; fileRef = {assets_ref_id} /* Assets.xcassets */; }};')
    app_group_children_by_mod["Resources"].extend([
        (assets_ref_id, "Assets.xcassets"),
        (info_plist_ref_id, "Info.plist"),
        (entitlements_ref_id, "AtelierStudio.entitlements"),
    ])

    test_build_ids = []
    test_children = []
    for rel in test_sources:
        fid = add_fileref(rel, "sourcecode.swift")
        bid = uid(f"buildfile:{rel}")
        build_files.append(f'\t\t{bid} /* {Path(rel).name} in Sources */ = {{isa = PBXBuildFile; fileRef = {fid} /* {Path(rel).name} */; }};')
        test_build_ids.append((bid, Path(rel).name))
        test_children.append((fid, Path(rel).name))

    # Product refs
    file_refs.append(f'\t\t{app_product_ref_id} /* AtelierStudio.app */ = {{isa = PBXFileReference; explicitFileType = wrapper.application; includeInIndex = 0; path = AtelierStudio.app; sourceTree = BUILT_PRODUCTS_DIR; }};')
    file_refs.append(f'\t\t{test_product_ref_id} /* AtelierStudioTests.xctest */ = {{isa = PBXFileReference; explicitFileType = wrapper.cfbundle; includeInIndex = 0; path = AtelierStudioTests.xctest; sourceTree = BUILT_PRODUCTS_DIR; }};')

    # Groups
    groups_section = []
    module_group_ids = []
    for mod in MODULE_DIRS:
        gid = uid(f"group:Application/{mod}")
        module_group_ids.append((gid, mod))
        children_lines = "\n".join(f"\t\t\t\t{fid} /* {name} */," for fid, name in app_group_children_by_mod[mod])
        groups_section.append(
            f"""\t\t{gid} /* {mod} */ = {{
\t\t\tisa = PBXGroup;
\t\t\tchildren = (
{children_lines}
\t\t\t);
\t\t\tname = "{mod}";
\t\t\tsourceTree = "<group>";
\t\t}};"""
        )

    app_children_lines = "\n".join(f"\t\t\t\t{gid} /* {name} */," for gid, name in module_group_ids)
    tests_children_lines = "\n".join(f"\t\t\t\t{fid} /* {name} */," for fid, name in test_children)

    pbxproj = f"""// !$*UTF8*$!
{{
\tarchiveVersion = 1;
\tclasses = {{
\t}};
\tobjectVersion = 56;
\tobjects = {{

/* Begin PBXBuildFile section */
{chr(10).join(build_files)}
/* End PBXBuildFile section */

/* Begin PBXContainerItemProxy section */
\t\t{container_proxy_id} /* PBXContainerItemProxy */ = {{
\t\t\tisa = PBXContainerItemProxy;
\t\t\tcontainerPortal = {root_project_id} /* Project object */;
\t\t\tproxyType = 1;
\t\t\tremoteGlobalIDString = {app_target_id};
\t\t\tremoteInfo = AtelierStudio;
\t\t}};
/* End PBXContainerItemProxy section */

/* Begin PBXFileReference section */
{chr(10).join(file_refs)}
/* End PBXFileReference section */

/* Begin PBXFrameworksBuildPhase section */
\t\t{app_frameworks_phase_id} /* Frameworks */ = {{
\t\t\tisa = PBXFrameworksBuildPhase;
\t\t\tbuildActionMask = 2147483647;
\t\t\tfiles = (
\t\t\t);
\t\t\trunOnlyForDeploymentPostprocessing = 0;
\t\t}};
\t\t{test_frameworks_phase_id} /* Frameworks */ = {{
\t\t\tisa = PBXFrameworksBuildPhase;
\t\t\tbuildActionMask = 2147483647;
\t\t\tfiles = (
\t\t\t);
\t\t\trunOnlyForDeploymentPostprocessing = 0;
\t\t}};
/* End PBXFrameworksBuildPhase section */

/* Begin PBXGroup section */
\t\t{main_group_id} = {{
\t\t\tisa = PBXGroup;
\t\t\tchildren = (
\t\t\t\t{app_group_id} /* Application */,
\t\t\t\t{tests_group_id} /* Tests */,
\t\t\t\t{products_group_id} /* Products */,
\t\t\t);
\t\t\tsourceTree = "<group>";
\t\t}};
\t\t{app_group_id} /* Application */ = {{
\t\t\tisa = PBXGroup;
\t\t\tchildren = (
{app_children_lines}
\t\t\t);
\t\t\tname = Application;
\t\t\tsourceTree = "<group>";
\t\t}};
{chr(10).join(groups_section)}
\t\t{tests_group_id} /* Tests */ = {{
\t\t\tisa = PBXGroup;
\t\t\tchildren = (
{tests_children_lines}
\t\t\t);
\t\t\tname = Tests;
\t\t\tsourceTree = "<group>";
\t\t}};
\t\t{products_group_id} /* Products */ = {{
\t\t\tisa = PBXGroup;
\t\t\tchildren = (
\t\t\t\t{app_product_ref_id} /* AtelierStudio.app */,
\t\t\t\t{test_product_ref_id} /* AtelierStudioTests.xctest */,
\t\t\t);
\t\t\tname = Products;
\t\t\tsourceTree = "<group>";
\t\t}};
/* End PBXGroup section */

/* Begin PBXNativeTarget section */
\t\t{app_target_id} /* AtelierStudio */ = {{
\t\t\tisa = PBXNativeTarget;
\t\t\tbuildConfigurationList = {app_cfg_list_id} /* Build configuration list for PBXNativeTarget "AtelierStudio" */;
\t\t\tbuildPhases = (
\t\t\t\t{app_sources_phase_id} /* Sources */,
\t\t\t\t{app_frameworks_phase_id} /* Frameworks */,
\t\t\t\t{app_resources_phase_id} /* Resources */,
\t\t\t);
\t\t\tbuildRules = (
\t\t\t);
\t\t\tdependencies = (
\t\t\t);
\t\t\tname = AtelierStudio;
\t\t\tproductName = AtelierStudio;
\t\t\tproductReference = {app_product_ref_id} /* AtelierStudio.app */;
\t\t\tproductType = "com.apple.product-type.application";
\t\t}};
\t\t{test_target_id} /* AtelierStudioTests */ = {{
\t\t\tisa = PBXNativeTarget;
\t\t\tbuildConfigurationList = {test_cfg_list_id} /* Build configuration list for PBXNativeTarget "AtelierStudioTests" */;
\t\t\tbuildPhases = (
\t\t\t\t{test_sources_phase_id} /* Sources */,
\t\t\t\t{test_frameworks_phase_id} /* Frameworks */,
\t\t\t);
\t\t\tbuildRules = (
\t\t\t);
\t\t\tdependencies = (
\t\t\t\t{target_dep_id} /* PBXTargetDependency */,
\t\t\t);
\t\t\tname = AtelierStudioTests;
\t\t\tproductName = AtelierStudioTests;
\t\t\tproductReference = {test_product_ref_id} /* AtelierStudioTests.xctest */;
\t\t\tproductType = "com.apple.product-type.bundle.unit-test";
\t\t}};
/* End PBXNativeTarget section */

/* Begin PBXProject section */
\t\t{root_project_id} /* Project object */ = {{
\t\t\tisa = PBXProject;
\t\t\tattributes = {{
\t\t\t\tBuildIndependentTargetsInParallel = 1;
\t\t\t\tLastSwiftUpdateCheck = 1540;
\t\t\t\tLastUpgradeCheck = 1540;
\t\t\t}};
\t\t\tbuildConfigurationList = {proj_cfg_list_id} /* Build configuration list for PBXProject "AtelierStudio" */;
\t\t\tcompatibilityVersion = "Xcode 14.0";
\t\t\tdevelopmentRegion = en;
\t\t\thasScannedForEncodings = 0;
\t\t\tknownRegions = (
\t\t\t\ten,
\t\t\t\tBase,
\t\t\t);
\t\t\tmainGroup = {main_group_id};
\t\t\tproductRefGroup = {products_group_id} /* Products */;
\t\t\tprojectDirPath = "";
\t\t\tprojectRoot = "";
\t\t\ttargets = (
\t\t\t\t{app_target_id} /* AtelierStudio */,
\t\t\t\t{test_target_id} /* AtelierStudioTests */,
\t\t\t);
\t\t}};
/* End PBXProject section */

/* Begin PBXResourcesBuildPhase section */
\t\t{app_resources_phase_id} /* Resources */ = {{
\t\t\tisa = PBXResourcesBuildPhase;
\t\t\tbuildActionMask = 2147483647;
\t\t\tfiles = (
\t\t\t\t{assets_build_id} /* Assets.xcassets in Resources */,
\t\t\t);
\t\t\trunOnlyForDeploymentPostprocessing = 0;
\t\t}};
/* End PBXResourcesBuildPhase section */

/* Begin PBXSourcesBuildPhase section */
\t\t{app_sources_phase_id} /* Sources */ = {{
\t\t\tisa = PBXSourcesBuildPhase;
\t\t\tbuildActionMask = 2147483647;
\t\t\tfiles = (
{chr(10).join(f'\t\t\t\t{bid} /* {name} in Sources */,' for bid, name in app_build_ids)}
\t\t\t);
\t\t\trunOnlyForDeploymentPostprocessing = 0;
\t\t}};
\t\t{test_sources_phase_id} /* Sources */ = {{
\t\t\tisa = PBXSourcesBuildPhase;
\t\t\tbuildActionMask = 2147483647;
\t\t\tfiles = (
{chr(10).join(f'\t\t\t\t{bid} /* {name} in Sources */,' for bid, name in test_build_ids)}
\t\t\t);
\t\t\trunOnlyForDeploymentPostprocessing = 0;
\t\t}};
/* End PBXSourcesBuildPhase section */

/* Begin PBXTargetDependency section */
\t\t{target_dep_id} /* PBXTargetDependency */ = {{
\t\t\tisa = PBXTargetDependency;
\t\t\ttarget = {app_target_id} /* AtelierStudio */;
\t\t\ttargetProxy = {container_proxy_id} /* PBXContainerItemProxy */;
\t\t}};
/* End PBXTargetDependency section */

/* Begin XCBuildConfiguration section */
\t\t{proj_debug_id} /* Debug */ = {{
\t\t\tisa = XCBuildConfiguration;
\t\t\tbuildSettings = {{
\t\t\t\tALWAYS_SEARCH_USER_PATHS = NO;
\t\t\t\tCLANG_ENABLE_MODULES = YES;
\t\t\t\tCLANG_ENABLE_OBJC_ARC = YES;
\t\t\t\tIPHONEOS_DEPLOYMENT_TARGET = 17.0;
\t\t\t\tMETAL_LANGUAGE_REVISION = Metal31;
\t\t\t\tSDKROOT = iphoneos;
\t\t\t\tSUPPORTS_MACCATALYST = NO;
\t\t\t\tSWIFT_OPTIMIZATION_LEVEL = "-Onone";
\t\t\t\tSWIFT_VERSION = 5.9;
\t\t\t\tTARGETED_DEVICE_FAMILY = 2;
\t\t\t}};
\t\t\tname = Debug;
\t\t}};
\t\t{proj_release_id} /* Release */ = {{
\t\t\tisa = XCBuildConfiguration;
\t\t\tbuildSettings = {{
\t\t\t\tALWAYS_SEARCH_USER_PATHS = NO;
\t\t\t\tCLANG_ENABLE_MODULES = YES;
\t\t\t\tCLANG_ENABLE_OBJC_ARC = YES;
\t\t\t\tIPHONEOS_DEPLOYMENT_TARGET = 17.0;
\t\t\t\tMETAL_LANGUAGE_REVISION = Metal31;
\t\t\t\tSDKROOT = iphoneos;
\t\t\t\tSUPPORTS_MACCATALYST = NO;
\t\t\t\tSWIFT_COMPILATION_MODE = wholemodule;
\t\t\t\tSWIFT_VERSION = 5.9;
\t\t\t\tTARGETED_DEVICE_FAMILY = 2;
\t\t\t}};
\t\t\tname = Release;
\t\t}};
\t\t{app_debug_id} /* Debug */ = {{
\t\t\tisa = XCBuildConfiguration;
\t\t\tbuildSettings = {{
\t\t\t\tASSETCATALOG_COMPILER_APPICON_NAME = AppIcon;
\t\t\t\tASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME = AccentColor;
\t\t\t\tCODE_SIGN_ENTITLEMENTS = Application/Resources/AtelierStudio.entitlements;
\t\t\t\tENABLE_PREVIEWS = YES;
\t\t\t\tINFOPLIST_FILE = Application/Resources/Info.plist;
\t\t\t\tPRODUCT_BUNDLE_IDENTIFIER = com.atelierstudio.ipad;
\t\t\t\tPRODUCT_NAME = AtelierStudio;
\t\t\t}};
\t\t\tname = Debug;
\t\t}};
\t\t{app_release_id} /* Release */ = {{
\t\t\tisa = XCBuildConfiguration;
\t\t\tbuildSettings = {{
\t\t\t\tASSETCATALOG_COMPILER_APPICON_NAME = AppIcon;
\t\t\t\tASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME = AccentColor;
\t\t\t\tCODE_SIGN_ENTITLEMENTS = Application/Resources/AtelierStudio.entitlements;
\t\t\t\tENABLE_PREVIEWS = YES;
\t\t\t\tINFOPLIST_FILE = Application/Resources/Info.plist;
\t\t\t\tPRODUCT_BUNDLE_IDENTIFIER = com.atelierstudio.ipad;
\t\t\t\tPRODUCT_NAME = AtelierStudio;
\t\t\t}};
\t\t\tname = Release;
\t\t}};
\t\t{test_debug_id} /* Debug */ = {{
\t\t\tisa = XCBuildConfiguration;
\t\t\tbuildSettings = {{
\t\t\t\tBUNDLE_LOADER = "$(TEST_HOST)";
\t\t\t\tPRODUCT_BUNDLE_IDENTIFIER = com.atelierstudio.ipad.tests;
\t\t\t\tPRODUCT_NAME = "$(TARGET_NAME)";
\t\t\t\tTEST_HOST = "$(BUILT_PRODUCTS_DIR)/AtelierStudio.app/$(BUNDLE_EXECUTABLE_FOLDER_PATH)/AtelierStudio";
\t\t\t}};
\t\t\tname = Debug;
\t\t}};
\t\t{test_release_id} /* Release */ = {{
\t\t\tisa = XCBuildConfiguration;
\t\t\tbuildSettings = {{
\t\t\t\tBUNDLE_LOADER = "$(TEST_HOST)";
\t\t\t\tPRODUCT_BUNDLE_IDENTIFIER = com.atelierstudio.ipad.tests;
\t\t\t\tPRODUCT_NAME = "$(TARGET_NAME)";
\t\t\t\tTEST_HOST = "$(BUILT_PRODUCTS_DIR)/AtelierStudio.app/$(BUNDLE_EXECUTABLE_FOLDER_PATH)/AtelierStudio";
\t\t\t}};
\t\t\tname = Release;
\t\t}};
/* End XCBuildConfiguration section */

/* Begin XCConfigurationList section */
\t\t{proj_cfg_list_id} /* Build configuration list for PBXProject "AtelierStudio" */ = {{
\t\t\tisa = XCConfigurationList;
\t\t\tbuildConfigurations = (
\t\t\t\t{proj_debug_id} /* Debug */,
\t\t\t\t{proj_release_id} /* Release */,
\t\t\t);
\t\t\tdefaultConfigurationIsVisible = 0;
\t\t\tdefaultConfigurationName = Release;
\t\t}};
\t\t{app_cfg_list_id} /* Build configuration list for PBXNativeTarget "AtelierStudio" */ = {{
\t\t\tisa = XCConfigurationList;
\t\t\tbuildConfigurations = (
\t\t\t\t{app_debug_id} /* Debug */,
\t\t\t\t{app_release_id} /* Release */,
\t\t\t);
\t\t\tdefaultConfigurationIsVisible = 0;
\t\t\tdefaultConfigurationName = Release;
\t\t}};
\t\t{test_cfg_list_id} /* Build configuration list for PBXNativeTarget "AtelierStudioTests" */ = {{
\t\t\tisa = XCConfigurationList;
\t\t\tbuildConfigurations = (
\t\t\t\t{test_debug_id} /* Debug */,
\t\t\t\t{test_release_id} /* Release */,
\t\t\t);
\t\t\tdefaultConfigurationIsVisible = 0;
\t\t\tdefaultConfigurationName = Release;
\t\t}};
/* End XCConfigurationList section */

\t}};
\trootObject = {root_project_id} /* Project object */;
}}
"""

    pbxproj_path = XCODEPROJ_DIR / "project.pbxproj"
    pbxproj_path.write_text(pbxproj, encoding="utf-8")
    print(f"Generated {pbxproj_path} with {len(app_sources)} app source files and {len(test_sources)} test files.")


if __name__ == "__main__":
    generate_pbxproj()
