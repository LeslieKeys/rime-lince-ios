#!/usr/bin/env python3
"""Generates LinceIME.xcodeproj for LinceApp + LinceKeyboard (iOS 17+, Swift 5.9, local LinceCore package)."""
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PROJ = ROOT / "LinceIME.xcodeproj"

# Deterministic 24-hex Xcode object IDs
IDS = {
    "project": "A10000000000000000000001",
    "mainGroup": "A10000000000000000000002",
    "productsGroup": "A10000000000000000000003",
    "appGroup": "A10000000000000000000004",
    "kbdGroup": "A10000000000000000000005",
    "projConfigList": "A10000000000000000000006",
    "projDebug": "A10000000000000000000007",
    "projRelease": "A10000000000000000000008",
    # Local Swift Package
    "localPkgRef": "A10000000000000000000010",
    "pkgProdApp": "A10000000000000000000011",
    "pkgProdKbd": "A10000000000000000000012",
    "pkgBuildFileApp": "A10000000000000000000013",
    "pkgBuildFileKbd": "A10000000000000000000014",
    # App Target
    "appTarget": "A20000000000000000000001",
    "appProduct": "A20000000000000000000002",
    "appConfigList": "A20000000000000000000003",
    "appDebug": "A20000000000000000000004",
    "appRelease": "A20000000000000000000005",
    "appSourcesPhase": "A20000000000000000000006",
    "appFrameworksPhase": "A20000000000000000000007",
    "appResourcesPhase": "A20000000000000000000008",
    "appEmbedExtPhase": "A20000000000000000000009",
    "appTargetDep": "A2000000000000000000000A",
    "appDepProxy": "A2000000000000000000000B",
    "appEmbedKbdBuildFile": "A2000000000000000000000C",
    # Keyboard Extension Target
    "kbdTarget": "A30000000000000000000001",
    "kbdProduct": "A30000000000000000000002",
    "kbdConfigList": "A30000000000000000000003",
    "kbdDebug": "A30000000000000000000004",
    "kbdRelease": "A30000000000000000000005",
    "kbdSourcesPhase": "A30000000000000000000006",
    "kbdFrameworksPhase": "A30000000000000000000007",
    "kbdResourcesPhase": "A30000000000000000000008",
    # Files - App
    "fAppSwift": "B10000000000000000000001",
    "bAppSwift": "B20000000000000000000001",
    "fAppVM": "B10000000000000000000002",
    "bAppVM": "B20000000000000000000002",
    "fHomeView": "B10000000000000000000003",
    "bHomeView": "B20000000000000000000003",
    "fSettingsViews": "B10000000000000000000004",
    "bSettingsViews": "B20000000000000000000004",
    "fAppInfo": "B10000000000000000000005",
    "fAppEnt": "B10000000000000000000006",
    "fRimeBundle": "B10000000000000000000007",
    "bRimeBundle": "B20000000000000000000007",
    "fWelcomeView": "B10000000000000000000008",
    "bWelcomeView": "B20000000000000000000008",
    "fAssets": "B10000000000000000000009",
    "bAssets": "B20000000000000000000009",
    "fDesignSystem": "B1000000000000000000000A",
    "bDesignSystem": "B2000000000000000000000A",
    # Files - Keyboard
    "fKbdVC": "C10000000000000000000001",
    "bKbdVC": "C20000000000000000000001",
    "fKbdVM": "C10000000000000000000002",
    "bKbdVM": "C20000000000000000000002",
    "fKbdRoot": "C10000000000000000000003",
    "bKbdRoot": "C20000000000000000000003",
    "fKbdPalette": "C10000000000000000000004",
    "bKbdPalette": "C20000000000000000000004",
    "fKbdInfo": "C10000000000000000000005",
    "fKbdEnt": "C10000000000000000000006",
}

PBXPROJ = f"""// !$*UTF8*$!
{{
	archiveVersion = 1;
	classes = {{
	}};
	objectVersion = 56;
	objects = {{

/* Begin PBXBuildFile section */
		{IDS['bAppSwift']} /* LinceApp.swift in Sources */ = {{isa = PBXBuildFile; fileRef = {IDS['fAppSwift']} /* LinceApp.swift */; }};
		{IDS['bAppVM']} /* LinceAppViewModel.swift in Sources */ = {{isa = PBXBuildFile; fileRef = {IDS['fAppVM']} /* LinceAppViewModel.swift */; }};
		{IDS['bHomeView']} /* HomeView.swift in Sources */ = {{isa = PBXBuildFile; fileRef = {IDS['fHomeView']} /* HomeView.swift */; }};
		{IDS['bSettingsViews']} /* SettingsViews.swift in Sources */ = {{isa = PBXBuildFile; fileRef = {IDS['fSettingsViews']} /* SettingsViews.swift */; }};
		{IDS['bWelcomeView']} /* WelcomeView.swift in Sources */ = {{isa = PBXBuildFile; fileRef = {IDS['fWelcomeView']} /* WelcomeView.swift */; }};
		{IDS['bDesignSystem']} /* DesignSystem.swift in Sources */ = {{isa = PBXBuildFile; fileRef = {IDS['fDesignSystem']} /* DesignSystem.swift */; }};
		{IDS['bRimeBundle']} /* RimeBundle in Resources */ = {{isa = PBXBuildFile; fileRef = {IDS['fRimeBundle']} /* RimeBundle */; }};
		{IDS['bAssets']} /* Assets.xcassets in Resources */ = {{isa = PBXBuildFile; fileRef = {IDS['fAssets']} /* Assets.xcassets */; }};
		{IDS['pkgBuildFileApp']} /* LinceCore in Frameworks */ = {{isa = PBXBuildFile; productRef = {IDS['pkgProdApp']} /* LinceCore */; }};
		{IDS['appEmbedKbdBuildFile']} /* LinceKeyboard.appex in Embed Foundation Extensions */ = {{isa = PBXBuildFile; fileRef = {IDS['kbdProduct']} /* LinceKeyboard.appex */; settings = {{ATTRIBUTES = (RemoveHeadersOnCopy, ); }}; }};
		{IDS['bKbdVC']} /* KeyboardViewController.swift in Sources */ = {{isa = PBXBuildFile; fileRef = {IDS['fKbdVC']} /* KeyboardViewController.swift */; }};
		{IDS['bKbdVM']} /* KeyboardViewModel.swift in Sources */ = {{isa = PBXBuildFile; fileRef = {IDS['fKbdVM']} /* KeyboardViewModel.swift */; }};
		{IDS['bKbdRoot']} /* KeyboardRootView.swift in Sources */ = {{isa = PBXBuildFile; fileRef = {IDS['fKbdRoot']} /* KeyboardRootView.swift */; }};
		{IDS['bKbdPalette']} /* KeyboardThemePalette.swift in Sources */ = {{isa = PBXBuildFile; fileRef = {IDS['fKbdPalette']} /* KeyboardThemePalette.swift */; }};
		{IDS['pkgBuildFileKbd']} /* LinceCore in Frameworks */ = {{isa = PBXBuildFile; productRef = {IDS['pkgProdKbd']} /* LinceCore */; }};
/* End PBXBuildFile section */

/* Begin PBXContainerItemProxy section */
		{IDS['appDepProxy']} /* PBXContainerItemProxy */ = {{
			isa = PBXContainerItemProxy;
			containerPortal = {IDS['project']} /* Project object */;
			proxyType = 1;
			remoteGlobalIDString = {IDS['kbdTarget']};
			remoteInfo = LinceKeyboard;
		}};
/* End PBXContainerItemProxy section */

/* Begin PBXCopyFilesBuildPhase section */
		{IDS['appEmbedExtPhase']} /* Embed Foundation Extensions */ = {{
			isa = PBXCopyFilesBuildPhase;
			buildActionMask = 2147483647;
			dstPath = "";
			dstSubfolderSpec = 13;
			files = (
				{IDS['appEmbedKbdBuildFile']} /* LinceKeyboard.appex in Embed Foundation Extensions */,
			);
			name = "Embed Foundation Extensions";
			runOnlyForDeploymentPostprocessing = 0;
		}};
/* End PBXCopyFilesBuildPhase section */

/* Begin PBXFileReference section */
		{IDS['appProduct']} /* LinceApp.app */ = {{isa = PBXFileReference; explicitFileType = wrapper.application; includeInIndex = 0; path = LinceApp.app; sourceTree = BUILT_PRODUCTS_DIR; }};
		{IDS['kbdProduct']} /* LinceKeyboard.appex */ = {{isa = PBXFileReference; explicitFileType = "wrapper.app-extension"; includeInIndex = 0; path = LinceKeyboard.appex; sourceTree = BUILT_PRODUCTS_DIR; }};
		{IDS['fAppSwift']} /* LinceApp.swift */ = {{isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = LinceApp.swift; sourceTree = "<group>"; }};
		{IDS['fAppVM']} /* LinceAppViewModel.swift */ = {{isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = LinceAppViewModel.swift; sourceTree = "<group>"; }};
		{IDS['fHomeView']} /* HomeView.swift */ = {{isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = HomeView.swift; sourceTree = "<group>"; }};
		{IDS['fSettingsViews']} /* SettingsViews.swift */ = {{isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = SettingsViews.swift; sourceTree = "<group>"; }};
		{IDS['fWelcomeView']} /* WelcomeView.swift */ = {{isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = WelcomeView.swift; sourceTree = "<group>"; }};
		{IDS['fDesignSystem']} /* DesignSystem.swift */ = {{isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = DesignSystem.swift; sourceTree = "<group>"; }};
		{IDS['fAppInfo']} /* Info.plist */ = {{isa = PBXFileReference; lastKnownFileType = text.plist.xml; path = Info.plist; sourceTree = "<group>"; }};
		{IDS['fAppEnt']} /* LinceApp.entitlements */ = {{isa = PBXFileReference; lastKnownFileType = text.plist.entitlements; path = LinceApp.entitlements; sourceTree = "<group>"; }};
		{IDS['fRimeBundle']} /* RimeBundle */ = {{isa = PBXFileReference; lastKnownFileType = folder; path = Resources/RimeBundle; sourceTree = "<group>"; }};
		{IDS['fAssets']} /* Assets.xcassets */ = {{isa = PBXFileReference; lastKnownFileType = folder.assetcatalog; path = Assets.xcassets; sourceTree = "<group>"; }};
		{IDS['fKbdVC']} /* KeyboardViewController.swift */ = {{isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = KeyboardViewController.swift; sourceTree = "<group>"; }};
		{IDS['fKbdVM']} /* KeyboardViewModel.swift */ = {{isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = KeyboardViewModel.swift; sourceTree = "<group>"; }};
		{IDS['fKbdRoot']} /* KeyboardRootView.swift */ = {{isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = KeyboardRootView.swift; sourceTree = "<group>"; }};
		{IDS['fKbdPalette']} /* KeyboardThemePalette.swift */ = {{isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = KeyboardThemePalette.swift; sourceTree = "<group>"; }};
		{IDS['fKbdInfo']} /* Info.plist */ = {{isa = PBXFileReference; lastKnownFileType = text.plist.xml; path = Info.plist; sourceTree = "<group>"; }};
		{IDS['fKbdEnt']} /* LinceKeyboard.entitlements */ = {{isa = PBXFileReference; lastKnownFileType = text.plist.entitlements; path = LinceKeyboard.entitlements; sourceTree = "<group>"; }};
/* End PBXFileReference section */

/* Begin PBXFrameworksBuildPhase section */
		{IDS['appFrameworksPhase']} /* Frameworks */ = {{
			isa = PBXFrameworksBuildPhase;
			buildActionMask = 2147483647;
			files = (
				{IDS['pkgBuildFileApp']} /* LinceCore in Frameworks */,
			);
			runOnlyForDeploymentPostprocessing = 0;
		}};
		{IDS['kbdFrameworksPhase']} /* Frameworks */ = {{
			isa = PBXFrameworksBuildPhase;
			buildActionMask = 2147483647;
			files = (
				{IDS['pkgBuildFileKbd']} /* LinceCore in Frameworks */,
			);
			runOnlyForDeploymentPostprocessing = 0;
		}};
/* End PBXFrameworksBuildPhase section */

/* Begin PBXGroup section */
		{IDS['mainGroup']} = {{
			isa = PBXGroup;
			children = (
				{IDS['appGroup']} /* LinceApp */,
				{IDS['kbdGroup']} /* LinceKeyboard */,
				{IDS['productsGroup']} /* Products */,
			);
			sourceTree = "<group>";
		}};
		{IDS['productsGroup']} /* Products */ = {{
			isa = PBXGroup;
			children = (
				{IDS['appProduct']} /* LinceApp.app */,
				{IDS['kbdProduct']} /* LinceKeyboard.appex */,
			);
			name = Products;
			sourceTree = "<group>";
		}};
		{IDS['appGroup']} /* LinceApp */ = {{
			isa = PBXGroup;
			children = (
				{IDS['fAppSwift']} /* LinceApp.swift */,
				{IDS['fAppVM']} /* LinceAppViewModel.swift */,
				{IDS['fHomeView']} /* HomeView.swift */,
				{IDS['fSettingsViews']} /* SettingsViews.swift */,
				{IDS['fWelcomeView']} /* WelcomeView.swift */,
				{IDS['fDesignSystem']} /* DesignSystem.swift */,
				{IDS['fAppInfo']} /* Info.plist */,
				{IDS['fAppEnt']} /* LinceApp.entitlements */,
				{IDS['fAssets']} /* Assets.xcassets */,
				{IDS['fRimeBundle']} /* RimeBundle */,
			);
			path = LinceApp;
			sourceTree = "<group>";
		}};
		{IDS['kbdGroup']} /* LinceKeyboard */ = {{
			isa = PBXGroup;
			children = (
				{IDS['fKbdVC']} /* KeyboardViewController.swift */,
				{IDS['fKbdVM']} /* KeyboardViewModel.swift */,
				{IDS['fKbdRoot']} /* KeyboardRootView.swift */,
				{IDS['fKbdPalette']} /* KeyboardThemePalette.swift */,
				{IDS['fKbdInfo']} /* Info.plist */,
				{IDS['fKbdEnt']} /* LinceKeyboard.entitlements */,
			);
			path = LinceKeyboard;
			sourceTree = "<group>";
		}};
/* End PBXGroup section */

/* Begin PBXNativeTarget section */
		{IDS['appTarget']} /* LinceApp */ = {{
			isa = PBXNativeTarget;
			buildConfigurationList = {IDS['appConfigList']} /* Build configuration list for PBXNativeTarget "LinceApp" */;
			buildPhases = (
				{IDS['appSourcesPhase']} /* Sources */,
				{IDS['appFrameworksPhase']} /* Frameworks */,
				{IDS['appResourcesPhase']} /* Resources */,
				{IDS['appEmbedExtPhase']} /* Embed Foundation Extensions */,
			);
			buildRules = (
			);
			dependencies = (
				{IDS['appTargetDep']} /* PBXTargetDependency */,
			);
			name = LinceApp;
			packageProductDependencies = (
				{IDS['pkgProdApp']} /* LinceCore */,
			);
			productName = LinceApp;
			productReference = {IDS['appProduct']} /* LinceApp.app */;
			productType = "com.apple.product-type.application";
		}};
		{IDS['kbdTarget']} /* LinceKeyboard */ = {{
			isa = PBXNativeTarget;
			buildConfigurationList = {IDS['kbdConfigList']} /* Build configuration list for PBXNativeTarget "LinceKeyboard" */;
			buildPhases = (
				{IDS['kbdSourcesPhase']} /* Sources */,
				{IDS['kbdFrameworksPhase']} /* Frameworks */,
				{IDS['kbdResourcesPhase']} /* Resources */,
			);
			buildRules = (
			);
			dependencies = (
			);
			name = LinceKeyboard;
			packageProductDependencies = (
				{IDS['pkgProdKbd']} /* LinceCore */,
			);
			productName = LinceKeyboard;
			productReference = {IDS['kbdProduct']} /* LinceKeyboard.appex */;
			productType = "com.apple.product-type.app-extension";
		}};
/* End PBXNativeTarget section */

/* Begin PBXProject section */
		{IDS['project']} /* Project object */ = {{
			isa = PBXProject;
			attributes = {{
				BuildIndependentTargetsInParallel = 1;
				LastSwiftUpdateCheck = 1600;
				LastUpgradeCheck = 1600;
			}};
			buildConfigurationList = {IDS['projConfigList']} /* Build configuration list for PBXProject "LinceIME" */;
			compatibilityVersion = "Xcode 14.0";
			developmentRegion = zh_CN;
			hasScannedForEncodings = 0;
			knownRegions = (
				en,
				zh-Hans,
				Base,
			);
			mainGroup = {IDS['mainGroup']};
			packageReferences = (
				{IDS['localPkgRef']} /* XCLocalSwiftPackageReference "Packages/LinceCore" */,
			);
			productRefGroup = {IDS['productsGroup']} /* Products */;
			projectDirPath = "";
			projectRoot = "";
			targets = (
				{IDS['appTarget']} /* LinceApp */,
				{IDS['kbdTarget']} /* LinceKeyboard */,
			);
		}};
/* End PBXProject section */

/* Begin PBXResourcesBuildPhase section */
		{IDS['appResourcesPhase']} /* Resources */ = {{
			isa = PBXResourcesBuildPhase;
			buildActionMask = 2147483647;
			files = (
				{IDS['bRimeBundle']} /* RimeBundle in Resources */,
				{IDS['bAssets']} /* Assets.xcassets in Resources */,
			);
			runOnlyForDeploymentPostprocessing = 0;
		}};
		{IDS['kbdResourcesPhase']} /* Resources */ = {{
			isa = PBXResourcesBuildPhase;
			buildActionMask = 2147483647;
			files = (
			);
			runOnlyForDeploymentPostprocessing = 0;
		}};
/* End PBXResourcesBuildPhase section */

/* Begin PBXSourcesBuildPhase section */
		{IDS['appSourcesPhase']} /* Sources */ = {{
			isa = PBXSourcesBuildPhase;
			buildActionMask = 2147483647;
			files = (
				{IDS['bAppSwift']} /* LinceApp.swift in Sources */,
				{IDS['bAppVM']} /* LinceAppViewModel.swift in Sources */,
				{IDS['bHomeView']} /* HomeView.swift in Sources */,
				{IDS['bSettingsViews']} /* SettingsViews.swift in Sources */,
				{IDS['bWelcomeView']} /* WelcomeView.swift in Sources */,
				{IDS['bDesignSystem']} /* DesignSystem.swift in Sources */,
			);
			runOnlyForDeploymentPostprocessing = 0;
		}};
		{IDS['kbdSourcesPhase']} /* Sources */ = {{
			isa = PBXSourcesBuildPhase;
			buildActionMask = 2147483647;
			files = (
				{IDS['bKbdVC']} /* KeyboardViewController.swift in Sources */,
				{IDS['bKbdVM']} /* KeyboardViewModel.swift in Sources */,
				{IDS['bKbdRoot']} /* KeyboardRootView.swift in Sources */,
				{IDS['bKbdPalette']} /* KeyboardThemePalette.swift in Sources */,
			);
			runOnlyForDeploymentPostprocessing = 0;
		}};
/* End PBXSourcesBuildPhase section */

/* Begin PBXTargetDependency section */
		{IDS['appTargetDep']} /* PBXTargetDependency */ = {{
			isa = PBXTargetDependency;
			target = {IDS['kbdTarget']} /* LinceKeyboard */;
			targetProxy = {IDS['appDepProxy']} /* PBXContainerItemProxy */;
		}};
/* End PBXTargetDependency section */

/* Begin XCBuildConfiguration section */
		{IDS['projDebug']} /* Debug */ = {{
			isa = XCBuildConfiguration;
			buildSettings = {{
				ALWAYS_SEARCH_USER_PATHS = NO;
				CLANG_CXX_LANGUAGE_STANDARD = "gnu++17";
				CLANG_ENABLE_MODULES = YES;
				CLANG_ENABLE_OBJC_ARC = YES;
				COPY_PHASE_STRIP = NO;
				DEBUG_INFORMATION_FORMAT = dwarf;
				ENABLE_STRICT_OBJC_MSGSEND = YES;
				GCC_OPTIMIZATION_LEVEL = 0;
				"EXCLUDED_ARCHS[sdk=iphonesimulator*]" = x86_64;
				IPHONEOS_DEPLOYMENT_TARGET = 17.0;
				MTL_ENABLE_DEBUG_INFO = INCLUDE_SOURCE;
				ONLY_ACTIVE_ARCH = YES;
				SDKROOT = iphoneos;
				SWIFT_ACTIVE_COMPILATION_CONDITIONS = DEBUG;
				SWIFT_OPTIMIZATION_LEVEL = "-Onone";
				SWIFT_VERSION = 5.0;
			}};
			name = Debug;
		}};
		{IDS['projRelease']} /* Release */ = {{
			isa = XCBuildConfiguration;
			buildSettings = {{
				ALWAYS_SEARCH_USER_PATHS = NO;
				CLANG_CXX_LANGUAGE_STANDARD = "gnu++17";
				CLANG_ENABLE_MODULES = YES;
				CLANG_ENABLE_OBJC_ARC = YES;
				COPY_PHASE_STRIP = NO;
				DEBUG_INFORMATION_FORMAT = "dwarf-with-dsym";
				ENABLE_NS_ASSERTIONS = NO;
				ENABLE_STRICT_OBJC_MSGSEND = YES;
				"EXCLUDED_ARCHS[sdk=iphonesimulator*]" = x86_64;
				IPHONEOS_DEPLOYMENT_TARGET = 17.0;
				SDKROOT = iphoneos;
				SWIFT_COMPILATION_MODE = wholemodule;
				SWIFT_OPTIMIZATION_LEVEL = "-O";
				SWIFT_VERSION = 5.0;
			}};
			name = Release;
		}};
		{IDS['appDebug']} /* Debug */ = {{
			isa = XCBuildConfiguration;
			buildSettings = {{
				ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon;
				CODE_SIGN_ENTITLEMENTS = LinceApp/LinceApp.entitlements;
				CODE_SIGN_STYLE = Automatic;
				CURRENT_PROJECT_VERSION = 1;
				DEVELOPMENT_TEAM = 49W8MQ8P8S;
				GENERATE_INFOPLIST_FILE = NO;
				INFOPLIST_FILE = LinceApp/Info.plist;
				LD_RUNPATH_SEARCH_PATHS = (
					"$(inherited)",
					"@executable_path/Frameworks",
				);
				MARKETING_VERSION = 0.1.0;
				PRODUCT_BUNDLE_IDENTIFIER = cn.llkeys.keys.rimelince;
				PRODUCT_NAME = "$(TARGET_NAME)";
				SUPPORTED_PLATFORMS = "iphoneos iphonesimulator";
				TARGETED_DEVICE_FAMILY = "1,2";
			}};
			name = Debug;
		}};
		{IDS['appRelease']} /* Release */ = {{
			isa = XCBuildConfiguration;
			buildSettings = {{
				ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon;
				CODE_SIGN_ENTITLEMENTS = LinceApp/LinceApp.entitlements;
				CODE_SIGN_STYLE = Automatic;
				CURRENT_PROJECT_VERSION = 1;
				DEVELOPMENT_TEAM = 49W8MQ8P8S;
				GENERATE_INFOPLIST_FILE = NO;
				INFOPLIST_FILE = LinceApp/Info.plist;
				LD_RUNPATH_SEARCH_PATHS = (
					"$(inherited)",
					"@executable_path/Frameworks",
				);
				MARKETING_VERSION = 0.1.0;
				PRODUCT_BUNDLE_IDENTIFIER = cn.llkeys.keys.rimelince;
				PRODUCT_NAME = "$(TARGET_NAME)";
				SUPPORTED_PLATFORMS = "iphoneos iphonesimulator";
				TARGETED_DEVICE_FAMILY = "1,2";
			}};
			name = Release;
		}};
		{IDS['kbdDebug']} /* Debug */ = {{
			isa = XCBuildConfiguration;
			buildSettings = {{
				APPLICATION_EXTENSION_API_ONLY = YES;
				CODE_SIGN_ENTITLEMENTS = LinceKeyboard/LinceKeyboard.entitlements;
				CODE_SIGN_STYLE = Automatic;
				CURRENT_PROJECT_VERSION = 1;
				DEVELOPMENT_TEAM = 49W8MQ8P8S;
				GENERATE_INFOPLIST_FILE = NO;
				INFOPLIST_FILE = LinceKeyboard/Info.plist;
				LD_RUNPATH_SEARCH_PATHS = (
					"$(inherited)",
					"@executable_path/Frameworks",
					"@executable_path/../../Frameworks",
				);
				MARKETING_VERSION = 0.1.0;
				PRODUCT_BUNDLE_IDENTIFIER = cn.llkeys.keys.rimelince.keyboard;
				PRODUCT_NAME = "$(TARGET_NAME)";
				SKIP_INSTALL = YES;
				SUPPORTED_PLATFORMS = "iphoneos iphonesimulator";
				TARGETED_DEVICE_FAMILY = "1,2";
			}};
			name = Debug;
		}};
		{IDS['kbdRelease']} /* Release */ = {{
			isa = XCBuildConfiguration;
			buildSettings = {{
				APPLICATION_EXTENSION_API_ONLY = YES;
				CODE_SIGN_ENTITLEMENTS = LinceKeyboard/LinceKeyboard.entitlements;
				CODE_SIGN_STYLE = Automatic;
				CURRENT_PROJECT_VERSION = 1;
				DEVELOPMENT_TEAM = 49W8MQ8P8S;
				GENERATE_INFOPLIST_FILE = NO;
				INFOPLIST_FILE = LinceKeyboard/Info.plist;
				LD_RUNPATH_SEARCH_PATHS = (
					"$(inherited)",
					"@executable_path/Frameworks",
					"@executable_path/../../Frameworks",
				);
				MARKETING_VERSION = 0.1.0;
				PRODUCT_BUNDLE_IDENTIFIER = cn.llkeys.keys.rimelince.keyboard;
				PRODUCT_NAME = "$(TARGET_NAME)";
				SKIP_INSTALL = YES;
				SUPPORTED_PLATFORMS = "iphoneos iphonesimulator";
				TARGETED_DEVICE_FAMILY = "1,2";
			}};
			name = Release;
		}};
/* End XCBuildConfiguration section */

/* Begin XCConfigurationList section */
		{IDS['projConfigList']} /* Build configuration list for PBXProject "LinceIME" */ = {{
			isa = XCConfigurationList;
			buildConfigurations = (
				{IDS['projDebug']} /* Debug */,
				{IDS['projRelease']} /* Release */,
			);
			defaultConfigurationIsVisible = 0;
			defaultConfigurationName = Release;
		}};
		{IDS['appConfigList']} /* Build configuration list for PBXNativeTarget "LinceApp" */ = {{
			isa = XCConfigurationList;
			buildConfigurations = (
				{IDS['appDebug']} /* Debug */,
				{IDS['appRelease']} /* Release */,
			);
			defaultConfigurationIsVisible = 0;
			defaultConfigurationName = Release;
		}};
		{IDS['kbdConfigList']} /* Build configuration list for PBXNativeTarget "LinceKeyboard" */ = {{
			isa = XCConfigurationList;
			buildConfigurations = (
				{IDS['kbdDebug']} /* Debug */,
				{IDS['kbdRelease']} /* Release */,
			);
			defaultConfigurationIsVisible = 0;
			defaultConfigurationName = Release;
		}};
/* End XCConfigurationList section */

/* Begin XCLocalSwiftPackageReference section */
		{IDS['localPkgRef']} /* XCLocalSwiftPackageReference "Packages/LinceCore" */ = {{
			isa = XCLocalSwiftPackageReference;
			relativePath = Packages/LinceCore;
		}};
/* End XCLocalSwiftPackageReference section */

/* Begin XCSwiftPackageProductDependency section */
		{IDS['pkgProdApp']} /* LinceCore */ = {{
			isa = XCSwiftPackageProductDependency;
			package = {IDS['localPkgRef']} /* XCLocalSwiftPackageReference "Packages/LinceCore" */;
			productName = LinceCore;
		}};
		{IDS['pkgProdKbd']} /* LinceCore */ = {{
			isa = XCSwiftPackageProductDependency;
			package = {IDS['localPkgRef']} /* XCLocalSwiftPackageReference "Packages/LinceCore" */;
			productName = LinceCore;
		}};
/* End XCSwiftPackageProductDependency section */
	}};
	rootObject = {IDS['project']} /* Project object */;
}}
"""

def main():
    PROJ.mkdir(parents=True, exist_ok=True)
    (PROJ / "project.pbxproj").write_text(PBXPROJ, encoding="utf-8")
    schemes_dir = PROJ / "xcshareddata/xcschemes"
    schemes_dir.mkdir(parents=True, exist_ok=True)
    scheme_xml = f"""<?xml version="1.0" encoding="UTF-8"?>
<Scheme LastUpgradeVersion = "1600" version = "1.7">
   <BuildAction parallelizeBuildables = "YES" buildImplicitDependencies = "YES">
      <BuildActionEntries>
         <BuildActionEntry buildForTesting = "YES" buildForRunning = "YES" buildForProfiling = "YES" buildForArchiving = "YES" buildForAnalyzing = "YES">
            <BuildableReference BuildableIdentifier = "primary" BlueprintIdentifier = "{IDS['appTarget']}" BuildableName = "LinceApp.app" BlueprintName = "LinceApp" ReferencedContainer = "container:LinceIME.xcodeproj"/>
         </BuildActionEntry>
      </BuildActionEntries>
   </BuildAction>
   <LaunchAction buildConfiguration = "Debug" selectedDebuggerIdentifier = "Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier = "Xcode.DebuggerFoundation.Launcher.LLDB" launchStyle = "0" useCustomWorkingDirectory = "NO" ignoresPersistentStateOnLaunch = "NO" debugDocumentVersioning = "YES" debugServiceExtension = "internal" allowLocationSimulation = "YES">
      <BuildableProductRunnable runnableDebuggingMode = "0">
         <BuildableReference BuildableIdentifier = "primary" BlueprintIdentifier = "{IDS['appTarget']}" BuildableName = "LinceApp.app" BlueprintName = "LinceApp" ReferencedContainer = "container:LinceIME.xcodeproj"/>
      </BuildableProductRunnable>
   </LaunchAction>
</Scheme>
"""
    (schemes_dir / "LinceApp.xcscheme").write_text(scheme_xml, encoding="utf-8")
    print(f"Generated {PROJ}")

if __name__ == "__main__":
    main()
