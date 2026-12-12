#!/usr/bin/env python3
"""Regenerate the dependency-free Xcode project from the checked-in Swift sources."""
from pathlib import Path
import hashlib

root = Path(__file__).resolve().parent.parent
proj = root / 'MiniRegnskap.xcodeproj'
proj.mkdir(exist_ok=True)
(proj / 'xcshareddata/xcschemes').mkdir(parents=True, exist_ok=True)

def ident(key):
    return hashlib.sha1(key.encode()).hexdigest()[:24].upper()

def quote(value):
    return '"' + value.replace('\\', '\\\\').replace('"', '\\"') + '"'

objects = []
def add(key, body):
    objects.append(f'\t\t{ident(key)} = {{ {body} }};')
    return ident(key)

def ref(key): return ident(key)

def arr(vals): return '(' + ', '.join(vals) + (',' if vals else '') + ')'

core = sorted((root / 'Sources/MiniRegnskapCore').rglob('*.swift'))
app = sorted((root / 'Sources/MiniRegnskapApp').rglob('*.swift'))
locales = ['nb', 'en', 'vi']
assert core and app, 'Create sources before generating the project'
for target, paths in [('core', core), ('app', app)]:
    children = []
    build_files = []
    base_dir = root / ('Sources/MiniRegnskapCore' if target == 'core' else 'Sources/MiniRegnskapApp')
    for p in paths:
        key = 'file:' + p.relative_to(root).as_posix()
        add(key, f'isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = {quote(p.relative_to(base_dir).as_posix())}; sourceTree = "<group>";')
        add('build:'+key, f'isa = PBXBuildFile; fileRef = {ref(key)};')
        children.append(ref(key)); build_files.append(ref('build:'+key))
    add('group:'+target, f'isa = PBXGroup; children = {arr(children)}; path = Sources/{"MiniRegnskapCore" if target == "core" else "MiniRegnskapApp"}; sourceTree = "<group>";')
    add('sources:'+target, f'isa = PBXSourcesBuildPhase; buildActionMask = 2147483647; files = {arr(build_files)}; runOnlyForDeploymentPostprocessing = 0;')

locale_children = []
for locale in locales:
    key = f'file:Sources/MiniRegnskapApp/Resources/{locale}.lproj/Localizable.strings'
    add(key, f'isa = PBXFileReference; lastKnownFileType = text.plist.strings; name = {locale}; path = Sources/MiniRegnskapApp/Resources/{locale}.lproj/Localizable.strings; sourceTree = "<group>";')
    locale_children.append(ref(key))
add('variant:localizations', f'isa = PBXVariantGroup; children = {arr(locale_children)}; name = Localizable.strings; sourceTree = "<group>";')
add('build:localizations', f'isa = PBXBuildFile; fileRef = {ref("variant:localizations")};')
assets = root / 'Sources/MiniRegnskapApp/Assets.xcassets'
add('file:assets', f'isa = PBXFileReference; lastKnownFileType = folder.assetcatalog; path = {quote(assets.relative_to(root).as_posix())}; sourceTree = "<group>";')
add('build:assets', f'isa = PBXBuildFile; fileRef = {ref("file:assets")};')
add('file:webui', 'isa = PBXFileReference; lastKnownFileType = folder; path = Sources/MiniRegnskapApp/WebUI; sourceTree = "<group>";')
add('build:webui', f'isa = PBXBuildFile; fileRef = {ref("file:webui")};')
add('resources:app', f'isa = PBXResourcesBuildPhase; buildActionMask = 2147483647; files = ({ref("build:localizations")}, {ref("build:assets")}, {ref("build:webui")}); runOnlyForDeploymentPostprocessing = 0;')

add('product:core','isa = PBXFileReference; explicitFileType = wrapper.framework; includeInIndex = 0; path = MiniRegnskapCore.framework; sourceTree = BUILT_PRODUCTS_DIR;')
add('product:app','isa = PBXFileReference; explicitFileType = wrapper.application; includeInIndex = 0; path = "Mini Regnskap.app"; sourceTree = BUILT_PRODUCTS_DIR;')
add('framework:link',f'isa = PBXBuildFile; fileRef = {ref("product:core")};')
add('framework:embed',f'isa = PBXBuildFile; fileRef = {ref("product:core")}; settings = {{ ATTRIBUTES = (CodeSignOnCopy, RemoveHeadersOnCopy,); }};')
add('frameworks:core','isa = PBXFrameworksBuildPhase; buildActionMask = 2147483647; files = (); runOnlyForDeploymentPostprocessing = 0;')
add('frameworks:app',f'isa = PBXFrameworksBuildPhase; buildActionMask = 2147483647; files = ({ref("framework:link")},); runOnlyForDeploymentPostprocessing = 0;')
add('embed',f'isa = PBXCopyFilesBuildPhase; buildActionMask = 2147483647; dstPath = ""; dstSubfolderSpec = 10; files = ({ref("framework:embed")},); name = "Embed Frameworks"; runOnlyForDeploymentPostprocessing = 0;')
add('proxy',f'isa = PBXContainerItemProxy; containerPortal = {ref("project")}; proxyType = 1; remoteGlobalIDString = {ref("target:core")}; remoteInfo = MiniRegnskapCore;')
add('dependency',f'isa = PBXTargetDependency; target = {ref("target:core")}; targetProxy = {ref("proxy")};')
add('group:products',f'isa = PBXGroup; children = ({ref("product:app")}, {ref("product:core")},); name = Products; sourceTree = "<group>";')
add('group:root',f'isa = PBXGroup; children = ({ref("group:app")}, {ref("group:core")}, {ref("group:products")}, {ref("variant:localizations")}, {ref("file:assets")},); sourceTree = "<group>";')

for scope in ('project','app','core'):
    configs = []
    for config in ('Debug', 'Release'):
        settings = {
            'MACOSX_DEPLOYMENT_TARGET':'14.0', 'SWIFT_VERSION':'5.0',
            'CLANG_ENABLE_MODULES':'YES', 'SDKROOT':'macosx',
            'SWIFT_OPTIMIZATION_LEVEL':'-Onone' if config == 'Debug' else '-O',
            'SWIFT_COMPILATION_MODE':'singlefile' if config == 'Debug' else 'wholemodule',
        }
        if scope == 'project':
            settings.update({'CODE_SIGN_STYLE':'Automatic', 'ENABLE_TESTABILITY':'YES' if config == 'Debug' else 'NO'})
        else:
            settings.update({'PRODUCT_NAME':'Mini Regnskap' if scope == 'app' else 'MiniRegnskapCore', 'EXECUTABLE_NAME':'MiniRegnskap' if scope == 'app' else 'MiniRegnskapCore', 'PRODUCT_BUNDLE_IDENTIFIER':'no.local.miniregnskap.opensource' + ('.core' if scope == 'core' else ''), 'GENERATE_INFOPLIST_FILE':'YES', 'CURRENT_PROJECT_VERSION':'1', 'MARKETING_VERSION':'1.0', 'LD_RUNPATH_SEARCH_PATHS':'$(inherited) @executable_path/../Frameworks @loader_path/Frameworks', 'ENABLE_HARDENED_RUNTIME':'YES'})
            if scope == 'core':
                settings.update({'DEFINES_MODULE':'YES','SKIP_INSTALL':'YES', 'INSTALL_PATH':'$(LOCAL_LIBRARY_DIR)/Frameworks', 'LD_DYLIB_INSTALL_NAME':'@rpath/$(EXECUTABLE_PATH)'})
            else:
                settings.update({'INFOPLIST_KEY_LSApplicationCategoryType':'public.app-category.finance', 'INFOPLIST_KEY_CFBundleName':'Mini Regnskap', 'INFOPLIST_KEY_CFBundleDisplayName':'Mini Regnskap', 'INFOPLIST_KEY_NSPrincipalClass':'NSApplication', 'INFOPLIST_KEY_MINIREGNSKAP_DATA_DIR':'$(MINIREGNSKAP_DATA_DIR)', 'ASSETCATALOG_COMPILER_APPICON_NAME':'AppIcon', 'COMBINE_HIDPI_IMAGES':'YES'})
        b = ' '.join(f'{k} = {quote(v)};' for k,v in settings.items())
        add(f'config:{scope}:{config}',f'isa = XCBuildConfiguration; buildSettings = {{ {b} }}; name = {config};')
        configs.append(ref(f'config:{scope}:{config}'))
    add('configs:'+scope,f'isa = XCConfigurationList; buildConfigurations = {arr(configs)}; defaultConfigurationIsVisible = 0; defaultConfigurationName = Release;')

add('target:core',f'isa = PBXNativeTarget; buildConfigurationList = {ref("configs:core")}; buildPhases = ({ref("sources:core")}, {ref("frameworks:core")},); buildRules = (); dependencies = (); name = MiniRegnskapCore; productName = MiniRegnskapCore; productReference = {ref("product:core")}; productType = "com.apple.product-type.framework";')
add('target:app',f'isa = PBXNativeTarget; buildConfigurationList = {ref("configs:app")}; buildPhases = ({ref("sources:app")}, {ref("resources:app")}, {ref("frameworks:app")}, {ref("embed")},); buildRules = (); dependencies = ({ref("dependency")},); name = MiniRegnskap; productName = "Mini Regnskap"; productReference = {ref("product:app")}; productType = "com.apple.product-type.application";')
add('project',f'isa = PBXProject; attributes = {{ LastUpgradeCheck = 1600; BuildIndependentTargetsInParallel = YES; }}; buildConfigurationList = {ref("configs:project")}; compatibilityVersion = "Xcode 14.0"; developmentRegion = nb; hasScannedForEncodings = 0; knownRegions = (nb, en, vi, Base,); mainGroup = {ref("group:root")}; productRefGroup = {ref("group:products")}; projectDirPath = ""; projectRoot = ""; targets = ({ref("target:app")}, {ref("target:core")},);')
(proj / 'project.pbxproj').write_text('// !$*UTF8*$!\n{\n\tarchiveVersion = 1;\n\tclasses = {};\n\tobjectVersion = 56;\n\tobjects = {\n'+'\n'.join(objects)+'\n\t};\n\trootObject = '+ref('project')+';\n}\n')
(proj / 'xcshareddata/xcschemes/MiniRegnskap.xcscheme').write_text(f'''<?xml version="1.0" encoding="UTF-8"?>
<Scheme LastUpgradeVersion="1600" version="1.3">
 <BuildAction parallelizeBuildables="YES" buildImplicitDependencies="YES"><BuildActionEntries>
  <BuildActionEntry buildForTesting="YES" buildForRunning="YES" buildForProfiling="YES" buildForArchiving="YES" buildForAnalyzing="YES"><BuildableReference BuildableIdentifier="primary" BlueprintIdentifier="{ref('target:app')}" BuildableName="Mini Regnskap.app" BlueprintName="MiniRegnskap" ReferencedContainer="container:MiniRegnskap.xcodeproj"/></BuildActionEntry>
 </BuildActionEntries></BuildAction>
 <LaunchAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.IDEFoundation.Launcher.LLDB" launchStyle="0" useCustomWorkingDirectory="NO" ignoresPersistentStateOnLaunch="NO" debugDocumentVersioning="YES" debugServiceExtension="internal" allowLocationSimulation="NO"><BuildableProductRunnable runnableDebuggingMode="0"><BuildableReference BuildableIdentifier="primary" BlueprintIdentifier="{ref('target:app')}" BuildableName="Mini Regnskap.app" BlueprintName="MiniRegnskap" ReferencedContainer="container:MiniRegnskap.xcodeproj"/></BuildableProductRunnable></LaunchAction>
 <ProfileAction buildConfiguration="Release" shouldUseLaunchSchemeArgsEnv="YES" savedToolIdentifier="" useCustomWorkingDirectory="NO" debugDocumentVersioning="YES"><BuildableProductRunnable runnableDebuggingMode="0"><BuildableReference BuildableIdentifier="primary" BlueprintIdentifier="{ref('target:app')}" BuildableName="Mini Regnskap.app" BlueprintName="MiniRegnskap" ReferencedContainer="container:MiniRegnskap.xcodeproj"/></BuildableProductRunnable></ProfileAction>
 <AnalyzeAction buildConfiguration="Debug"/>
 <ArchiveAction buildConfiguration="Release" revealArchiveInOrganizer="YES"/>
</Scheme>
''')
print(f'Generated {proj.name}: {len(app)} app sources, {len(core)} core sources')
