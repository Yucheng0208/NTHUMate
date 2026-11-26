#!/usr/bin/env python3
"""Generates NTHUMate.xcodeproj (macOS app + WidgetKit extension).

Uses Xcode 16+ folder-synchronised groups, so any file added under App/, Shared/
or Widgets/ is picked up automatically — rerun this only to change build settings.

    python3 scripts/generate_xcodeproj.py
"""
import hashlib
import os

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
BUNDLE_ID = "app.nthumate.desktop"
MACOS_TARGET = "14.0"


def oid(name: str) -> str:
    return hashlib.md5(name.encode()).hexdigest()[:24].upper()


I = {k: oid(k) for k in [
    "project", "main_group", "products_group", "config_group",
    "g_app", "g_shared", "g_widgets",
    "f_app_product", "f_widget_product",
    "f_app_plist", "f_widget_plist", "f_app_ent", "f_widget_ent",
    "t_app", "t_widget",
    "app_sources", "app_frameworks", "app_resources", "app_embed",
    "w_sources", "w_frameworks", "w_resources",
    "bf_embed", "proxy", "dep",
    "cl_project", "cl_app", "cl_widget",
    "bc_project_debug", "bc_project_release",
    "bc_app_debug", "bc_app_release", "bc_widget_debug", "bc_widget_release",
]}


def settings(d: dict) -> str:
    lines = []
    for k in sorted(d):
        v = d[k]
        if isinstance(v, list):
            inner = "".join(f'\t\t\t\t\t"{x}",\n' for x in v)
            lines.append(f'\t\t\t\t{q(k)} = (\n{inner}\t\t\t\t);')
        else:
            lines.append(f"\t\t\t\t{q(k)} = {q(str(v))};")
    return "\n".join(lines)


def q(s: str) -> str:
    import re
    if s and re.fullmatch(r"[A-Za-z0-9_./]+", s):
        return s
    return '"' + s.replace("\\", "\\\\").replace('"', '\\"') + '"'


project_common = {
    "ALWAYS_SEARCH_USER_PATHS": "NO",
    "ASSETCATALOG_COMPILER_GENERATE_SWIFT_ASSET_SYMBOL_EXTENSIONS": "YES",
    "CLANG_ENABLE_MODULES": "YES",
    "CLANG_ENABLE_OBJC_ARC": "YES",
    "COPY_PHASE_STRIP": "NO",
    "ENABLE_STRICT_OBJC_MSGSEND": "YES",
    "ENABLE_USER_SCRIPT_SANDBOXING": "YES",
    "GCC_C_LANGUAGE_STANDARD": "gnu17",
    "LOCALIZATION_PREFERS_STRING_CATALOGS": "YES",
    "MACOSX_DEPLOYMENT_TARGET": MACOS_TARGET,
    "SDKROOT": "macosx",
    "SWIFT_VERSION": "5.0",
}
project_debug = {**project_common,
    "DEBUG_INFORMATION_FORMAT": "dwarf",
    "ENABLE_TESTABILITY": "YES",
    "GCC_OPTIMIZATION_LEVEL": "0",
    "ONLY_ACTIVE_ARCH": "YES",
    "SWIFT_ACTIVE_COMPILATION_CONDITIONS": "DEBUG $(inherited)",
    "SWIFT_OPTIMIZATION_LEVEL": "-Onone",
}
project_release = {**project_common,
    "DEBUG_INFORMATION_FORMAT": "dwarf-with-dsym",
    "ENABLE_NS_ASSERTIONS": "NO",
    "SWIFT_COMPILATION_MODE": "wholemodule",
}

app_settings = {
    "ASSETCATALOG_COMPILER_APPICON_NAME": "AppIcon",
    "ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME": "AccentColor",
    "CODE_SIGN_ENTITLEMENTS": "Config/App.entitlements",
    "CODE_SIGN_STYLE": "Automatic",
    "COMBINE_HIDPI_IMAGES": "YES",
    "CURRENT_PROJECT_VERSION": "2",
    "DEVELOPMENT_TEAM": "",
    "ENABLE_APP_SANDBOX": "YES",
    "ENABLE_HARDENED_RUNTIME": "YES",
    "ENABLE_OUTGOING_NETWORK_CONNECTIONS": "YES",
    "ENABLE_PREVIEWS": "YES",
    "GENERATE_INFOPLIST_FILE": "YES",
    "INFOPLIST_FILE": "Config/App-Info.plist",
    "INFOPLIST_KEY_CFBundleDisplayName": "NTHUMate",
    "INFOPLIST_KEY_LSApplicationCategoryType": "public.app-category.education",
    "INFOPLIST_KEY_NSHumanReadableCopyright": "GPL-3.0 · github.com/Yucheng0208/NTHUMate · Based on NTHUMods",
    "LD_RUNPATH_SEARCH_PATHS": ["$(inherited)", "@executable_path/../Frameworks"],
    "MARKETING_VERSION": "1.1.0",
    "PRODUCT_BUNDLE_IDENTIFIER": BUNDLE_ID,
    "PRODUCT_NAME": "$(TARGET_NAME)",
    "SWIFT_EMIT_LOC_STRINGS": "YES",
}
widget_settings = {
    "CODE_SIGN_ENTITLEMENTS": "Config/Widgets.entitlements",
    "CODE_SIGN_STYLE": "Automatic",
    "CURRENT_PROJECT_VERSION": "2",
    "DEVELOPMENT_TEAM": "",
    "ENABLE_APP_SANDBOX": "YES",
    "ENABLE_HARDENED_RUNTIME": "YES",
    "ENABLE_OUTGOING_NETWORK_CONNECTIONS": "YES",
    "GENERATE_INFOPLIST_FILE": "YES",
    "INFOPLIST_FILE": "Config/Widgets-Info.plist",
    "INFOPLIST_KEY_CFBundleDisplayName": "NTHUMate Widgets",
    "INFOPLIST_KEY_NSHumanReadableCopyright": "GPL-3.0 · github.com/Yucheng0208/NTHUMate · Based on NTHUMods",
    "LD_RUNPATH_SEARCH_PATHS": ["$(inherited)", "@executable_path/../Frameworks", "@executable_path/../../../../Frameworks"],
    "MARKETING_VERSION": "1.1.0",
    "PRODUCT_BUNDLE_IDENTIFIER": BUNDLE_ID + ".widgets",
    "PRODUCT_NAME": "$(TARGET_NAME)",
    "SKIP_INSTALL": "YES",
    "SWIFT_EMIT_LOC_STRINGS": "YES",
}


def bc(key, name, d):
    return f"""\t\t{I[key]} /* {name} */ = {{
\t\t\tisa = XCBuildConfiguration;
\t\t\tbuildSettings = {{
{settings(d)}
\t\t\t}};
\t\t\tname = {name};
\t\t}};
"""


def cl(key, debug, release, comment):
    return f"""\t\t{I[key]} /* {comment} */ = {{
\t\t\tisa = XCConfigurationList;
\t\t\tbuildConfigurations = (
\t\t\t\t{I[debug]} /* Debug */,
\t\t\t\t{I[release]} /* Release */,
\t\t\t);
\t\t\tdefaultConfigurationIsVisible = 0;
\t\t\tdefaultConfigurationName = Release;
\t\t}};
"""


def phase(key, isa, files=""):
    return f"""\t\t{I[key]} = {{
\t\t\tisa = {isa};
\t\t\tbuildActionMask = 2147483647;
\t\t\tfiles = ({files}
\t\t\t);
\t\t\trunOnlyForDeploymentPostprocessing = 0;
\t\t}};
"""


def fileref(key, path, ftype):
    return f'\t\t{I[key]} /* {path} */ = {{isa = PBXFileReference; lastKnownFileType = {ftype}; path = {q(path)}; sourceTree = "<group>"; }};\n'


out = f"""// !$*UTF8*$!
{{
\tarchiveVersion = 1;
\tclasses = {{
\t}};
\tobjectVersion = 77;
\tobjects = {{

/* Begin PBXBuildFile section */
\t\t{I['bf_embed']} /* NTHUMateWidgets.appex in Embed Foundation Extensions */ = {{isa = PBXBuildFile; fileRef = {I['f_widget_product']} /* NTHUMateWidgets.appex */; settings = {{ATTRIBUTES = (RemoveHeadersOnCopy, ); }}; }};
/* End PBXBuildFile section */

/* Begin PBXContainerItemProxy section */
\t\t{I['proxy']} /* PBXContainerItemProxy */ = {{
\t\t\tisa = PBXContainerItemProxy;
\t\t\tcontainerPortal = {I['project']} /* Project object */;
\t\t\tproxyType = 1;
\t\t\tremoteGlobalIDString = {I['t_widget']};
\t\t\tremoteInfo = NTHUMateWidgets;
\t\t}};
/* End PBXContainerItemProxy section */

/* Begin PBXCopyFilesBuildPhase section */
\t\t{I['app_embed']} /* Embed Foundation Extensions */ = {{
\t\t\tisa = PBXCopyFilesBuildPhase;
\t\t\tbuildActionMask = 2147483647;
\t\t\tdstPath = "";
\t\t\tdstSubfolderSpec = 13;
\t\t\tfiles = (
\t\t\t\t{I['bf_embed']} /* NTHUMateWidgets.appex in Embed Foundation Extensions */,
\t\t\t);
\t\t\tname = "Embed Foundation Extensions";
\t\t\trunOnlyForDeploymentPostprocessing = 0;
\t\t}};
/* End PBXCopyFilesBuildPhase section */

/* Begin PBXFileReference section */
\t\t{I['f_app_product']} /* NTHUMate.app */ = {{isa = PBXFileReference; explicitFileType = wrapper.application; includeInIndex = 0; path = NTHUMate.app; sourceTree = BUILT_PRODUCTS_DIR; }};
\t\t{I['f_widget_product']} /* NTHUMateWidgets.appex */ = {{isa = PBXFileReference; explicitFileType = "wrapper.app-extension"; includeInIndex = 0; path = NTHUMateWidgets.appex; sourceTree = BUILT_PRODUCTS_DIR; }};
{fileref('f_app_plist', 'App-Info.plist', 'text.plist.xml')}{fileref('f_widget_plist', 'Widgets-Info.plist', 'text.plist.xml')}{fileref('f_app_ent', 'App.entitlements', 'text.plist.entitlements')}{fileref('f_widget_ent', 'Widgets.entitlements', 'text.plist.entitlements')}/* End PBXFileReference section */

/* Begin PBXFileSystemSynchronizedRootGroup section */
\t\t{I['g_app']} /* App */ = {{isa = PBXFileSystemSynchronizedRootGroup; path = App; sourceTree = "<group>"; }};
\t\t{I['g_shared']} /* Shared */ = {{isa = PBXFileSystemSynchronizedRootGroup; path = Shared; sourceTree = "<group>"; }};
\t\t{I['g_widgets']} /* Widgets */ = {{isa = PBXFileSystemSynchronizedRootGroup; path = Widgets; sourceTree = "<group>"; }};
/* End PBXFileSystemSynchronizedRootGroup section */

/* Begin PBXFrameworksBuildPhase section */
{phase('app_frameworks', 'PBXFrameworksBuildPhase')}{phase('w_frameworks', 'PBXFrameworksBuildPhase')}/* End PBXFrameworksBuildPhase section */

/* Begin PBXGroup section */
\t\t{I['main_group']} = {{
\t\t\tisa = PBXGroup;
\t\t\tchildren = (
\t\t\t\t{I['g_app']} /* App */,
\t\t\t\t{I['g_shared']} /* Shared */,
\t\t\t\t{I['g_widgets']} /* Widgets */,
\t\t\t\t{I['config_group']} /* Config */,
\t\t\t\t{I['products_group']} /* Products */,
\t\t\t);
\t\t\tsourceTree = "<group>";
\t\t}};
\t\t{I['config_group']} /* Config */ = {{
\t\t\tisa = PBXGroup;
\t\t\tchildren = (
\t\t\t\t{I['f_app_plist']},
\t\t\t\t{I['f_widget_plist']},
\t\t\t\t{I['f_app_ent']},
\t\t\t\t{I['f_widget_ent']},
\t\t\t);
\t\t\tpath = Config;
\t\t\tsourceTree = "<group>";
\t\t}};
\t\t{I['products_group']} /* Products */ = {{
\t\t\tisa = PBXGroup;
\t\t\tchildren = (
\t\t\t\t{I['f_app_product']} /* NTHUMate.app */,
\t\t\t\t{I['f_widget_product']} /* NTHUMateWidgets.appex */,
\t\t\t);
\t\t\tname = Products;
\t\t\tsourceTree = "<group>";
\t\t}};
/* End PBXGroup section */

/* Begin PBXNativeTarget section */
\t\t{I['t_app']} /* NTHUMate */ = {{
\t\t\tisa = PBXNativeTarget;
\t\t\tbuildConfigurationList = {I['cl_app']};
\t\t\tbuildPhases = (
\t\t\t\t{I['app_sources']},
\t\t\t\t{I['app_frameworks']},
\t\t\t\t{I['app_resources']},
\t\t\t\t{I['app_embed']} /* Embed Foundation Extensions */,
\t\t\t);
\t\t\tbuildRules = (
\t\t\t);
\t\t\tdependencies = (
\t\t\t\t{I['dep']},
\t\t\t);
\t\t\tfileSystemSynchronizedGroups = (
\t\t\t\t{I['g_app']} /* App */,
\t\t\t\t{I['g_shared']} /* Shared */,
\t\t\t);
\t\t\tname = NTHUMate;
\t\t\tpackageProductDependencies = (
\t\t\t);
\t\t\tproductName = NTHUMate;
\t\t\tproductReference = {I['f_app_product']} /* NTHUMate.app */;
\t\t\tproductType = "com.apple.product-type.application";
\t\t}};
\t\t{I['t_widget']} /* NTHUMateWidgets */ = {{
\t\t\tisa = PBXNativeTarget;
\t\t\tbuildConfigurationList = {I['cl_widget']};
\t\t\tbuildPhases = (
\t\t\t\t{I['w_sources']},
\t\t\t\t{I['w_frameworks']},
\t\t\t\t{I['w_resources']},
\t\t\t);
\t\t\tbuildRules = (
\t\t\t);
\t\t\tdependencies = (
\t\t\t);
\t\t\tfileSystemSynchronizedGroups = (
\t\t\t\t{I['g_widgets']} /* Widgets */,
\t\t\t\t{I['g_shared']} /* Shared */,
\t\t\t);
\t\t\tname = NTHUMateWidgets;
\t\t\tpackageProductDependencies = (
\t\t\t);
\t\t\tproductName = NTHUMateWidgets;
\t\t\tproductReference = {I['f_widget_product']} /* NTHUMateWidgets.appex */;
\t\t\tproductType = "com.apple.product-type.app-extension";
\t\t}};
/* End PBXNativeTarget section */

/* Begin PBXProject section */
\t\t{I['project']} /* Project object */ = {{
\t\t\tisa = PBXProject;
\t\t\tattributes = {{
\t\t\t\tBuildIndependentTargetsInParallel = 1;
\t\t\t\tLastSwiftUpdateCheck = 1600;
\t\t\t\tLastUpgradeCheck = 1600;
\t\t\t\tTargetAttributes = {{
\t\t\t\t\t{I['t_app']} = {{
\t\t\t\t\t\tCreatedOnToolsVersion = 16.0;
\t\t\t\t\t}};
\t\t\t\t\t{I['t_widget']} = {{
\t\t\t\t\t\tCreatedOnToolsVersion = 16.0;
\t\t\t\t\t}};
\t\t\t\t}};
\t\t\t}};
\t\t\tbuildConfigurationList = {I['cl_project']};
\t\t\tdevelopmentRegion = en;
\t\t\thasScannedForEncodings = 0;
\t\t\tknownRegions = (
\t\t\t\ten,
\t\t\t\tBase,
\t\t\t\t"zh-Hant",
\t\t\t);
\t\t\tmainGroup = {I['main_group']};
\t\t\tminimizedProjectReferenceProxies = 1;
\t\t\tpreferredProjectObjectVersion = 77;
\t\t\tproductRefGroup = {I['products_group']} /* Products */;
\t\t\tprojectDirPath = "";
\t\t\tprojectRoot = "";
\t\t\ttargets = (
\t\t\t\t{I['t_app']} /* NTHUMate */,
\t\t\t\t{I['t_widget']} /* NTHUMateWidgets */,
\t\t\t);
\t\t}};
/* End PBXProject section */

/* Begin PBXResourcesBuildPhase section */
{phase('app_resources', 'PBXResourcesBuildPhase')}{phase('w_resources', 'PBXResourcesBuildPhase')}/* End PBXResourcesBuildPhase section */

/* Begin PBXSourcesBuildPhase section */
{phase('app_sources', 'PBXSourcesBuildPhase')}{phase('w_sources', 'PBXSourcesBuildPhase')}/* End PBXSourcesBuildPhase section */

/* Begin PBXTargetDependency section */
\t\t{I['dep']} /* PBXTargetDependency */ = {{
\t\t\tisa = PBXTargetDependency;
\t\t\ttarget = {I['t_widget']} /* NTHUMateWidgets */;
\t\t\ttargetProxy = {I['proxy']} /* PBXContainerItemProxy */;
\t\t}};
/* End PBXTargetDependency section */

/* Begin XCBuildConfiguration section */
{bc('bc_project_debug', 'Debug', project_debug)}{bc('bc_project_release', 'Release', project_release)}{bc('bc_app_debug', 'Debug', app_settings)}{bc('bc_app_release', 'Release', app_settings)}{bc('bc_widget_debug', 'Debug', widget_settings)}{bc('bc_widget_release', 'Release', widget_settings)}/* End XCBuildConfiguration section */

/* Begin XCConfigurationList section */
{cl('cl_project', 'bc_project_debug', 'bc_project_release', 'Build configuration list for PBXProject "NTHUMate"')}{cl('cl_app', 'bc_app_debug', 'bc_app_release', 'Build configuration list for PBXNativeTarget "NTHUMate"')}{cl('cl_widget', 'bc_widget_debug', 'bc_widget_release', 'Build configuration list for PBXNativeTarget "NTHUMateWidgets"')}/* End XCConfigurationList section */
\t}};
\trootObject = {I['project']} /* Project object */;
}}
"""

proj = os.path.join(ROOT, "NTHUMate.xcodeproj")
os.makedirs(proj, exist_ok=True)
with open(os.path.join(proj, "project.pbxproj"), "w") as f:
    f.write(out)
print("Wrote", os.path.join(proj, "project.pbxproj"))
