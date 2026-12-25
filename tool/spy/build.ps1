param(
    [Parameter(Mandatory)][ValidateSet('Windows','Android','iOS')][string]$Platform,
    [string]$SourceRoot = (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)),
    [string]$CacheRoot,
    [string]$SdkRoot,
    [string]$OutputRoot,
    [string]$ProxyUrl,
    [switch]$AcceptanceBuild,
    [switch]$AndroidRollbackExperiment,
    [ValidateSet('release','debug','profile')][string]$AndroidBuildMode = 'release',
    [ValidateSet('skia','impeller')][string]$AndroidRenderer = 'skia',
    [switch]$ValidateOnly,
    [switch]$Offline
)
. (Join-Path $PSScriptRoot 'support.ps1')
# PowerShell's location can differ from the process working directory used by
# System.IO. Resolve user paths before passing them to either API.
if ($OutputRoot) { $OutputRoot = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputRoot) }
if ($Platform -eq 'iOS' -and -not $IsMacOS) { throw 'Build iPad IPA on a GitHub macOS runner' }
$context = Get-SpyContext $SourceRoot $CacheRoot
if ($AndroidRollbackExperiment -and ($Platform -ne 'Android' -or $AcceptanceBuild -or $ValidateOnly -or $context.branch -ne 'spy/dev' -or -not $OutputRoot -or $AndroidBuildMode -ne 'release')) { throw 'Rollback experiments require Android Release on spy/dev, a separate explicit OutputRoot, and no AcceptanceBuild/ValidateOnly' }
if ($AndroidRollbackExperiment -and ($context.release.androidPackageVersionCode -ne 565512 -or $context.release.androidApplicationId -cne 'com.ngbyspy.piliplus.spy' -or $context.release.androidCertificateSha256 -cne 'b9b273a5fb00a430b4d0a7722f666db916ba1788fca6b913d989a859e335acbc')) { throw 'Rollback experiments must retain the accepted r13 installation code, package and signing certificate' }
if ($AcceptanceBuild -and ($ValidateOnly -or $context.branch -ne 'spy/dev' -or -not $OutputRoot)) { throw 'Acceptance packages require spy/dev and an explicit OutputRoot' }
if (-not $ValidateOnly -and -not $AcceptanceBuild -and -not $AndroidRollbackExperiment -and $context.branch -ne 'spy/main') { throw 'Release packages must come from spy/main' }
$status = Get-SpyGit $context.source @('status','--porcelain','--untracked-files=all')
if (-not $ValidateOnly -and $status) { throw 'Release checkout has source changes; validate and commit them before packaging' }
if ($Platform -eq 'Android' -and -not $ValidateOnly -and -not $AcceptanceBuild -and -not $context.release.androidReleaseEnabled) { throw 'Android SPY packaging is disabled by the release policy' }
if ($AndroidBuildMode -ne 'release' -and ($Platform -ne 'Android' -or -not $AcceptanceBuild)) { throw 'Debug/Profile are explicit Android acceptance diagnostics only' }
if ($Platform -eq 'Android' -and -not $PSBoundParameters.ContainsKey('AndroidRenderer') -and $context.release.PSObject.Properties['androidRenderer']) { $AndroidRenderer = $context.release.androidRenderer }
if ($AndroidRenderer -ne 'skia' -and $Platform -ne 'Android') { throw 'Android renderer selection applies only to Android' }
if ($Platform -eq 'Android' -and -not $AcceptanceBuild -and $context.release.PSObject.Properties['androidRenderer'] -and $AndroidRenderer -cne $context.release.androidRenderer) { throw 'Formal Android renderer must match the accepted release policy' }
$packageProfile = Get-SpyPackageProfile $context.release $Platform ([bool]$AcceptanceBuild) $AndroidBuildMode
$registerLocalRelease = -not $OutputRoot -and -not $ValidateOnly -and -not $AcceptanceBuild
$packageBuildId = $context.release.displayVersion
if ($AcceptanceBuild) {
    $suffix = "acceptance-$($context.commit.Substring(0,8))"
    $context.release.tag += "-$suffix"
    $packageBuildId += "-$suffix"
}
if ($AndroidRollbackExperiment) {
    # Keep native identity/code while giving experimental artifacts distinct names.
    $suffix = "experiment-$($context.commit.Substring(0,8))"
    $context.release.tag += "-$suffix"
    $packageBuildId += "-$suffix"
    $stableDirectory = [IO.Path]::GetFullPath((Join-Path (Split-Path -Parent $context.source) 'Releases/spy-v2.2.1.1-r13')).TrimEnd([IO.Path]::DirectorySeparatorChar)
    $experimentDirectory = [IO.Path]::GetFullPath($OutputRoot).TrimEnd([IO.Path]::DirectorySeparatorChar)
    if ($experimentDirectory.Equals($stableDirectory, [StringComparison]::OrdinalIgnoreCase) -or $experimentDirectory.StartsWith($stableDirectory + [IO.Path]::DirectorySeparatorChar, [StringComparison]::OrdinalIgnoreCase)) { throw 'Preserve the accepted r13 release directory; choose a separate experiment OutputRoot' }
}
if (-not $OutputRoot) {
    $OutputRoot = if ($ValidateOnly) { Join-Path $context.source ".spy-build/validation/$Platform" } else { Join-Path (Split-Path -Parent $context.source) ".build/release-staging/$($context.release.tag)/$Platform" }
}
New-Item -ItemType Directory -Path $OutputRoot -Force | Out-Null
$reportPath = Join-Path $OutputRoot ("build-$($Platform.ToLowerInvariant()).json")
$report = @{product='PiliPlus-SPY';platform=$Platform;sourceCommit=$context.commit;sourceDirty=[bool]$status;upstreamCommit=$context.release.upstreamCommit;release=$context.release;startedOn=[DateTimeOffset]::UtcNow.ToString('o');nativeAcceptance='upstream-compatible identity restored; overwrite/data-retention acceptance pending';networkRecovery='deferred by user'}
$report.sourceBranch = $context.branch
$report.buildKind = if ($AcceptanceBuild) { 'acceptance' } else { 'release' }
if ($AndroidRollbackExperiment) { $report.buildKind = 'rollback-experiment'; $report.rollbackBaseline = 'spy-r13-accepted'; $report.installVersionFrozen = 565512 }
$report.packageProfile = $packageProfile
if ($Platform -eq 'Android') { $report.androidRenderer = $AndroidRenderer }
if ($AcceptanceBuild) { $report.nativeAcceptance = 'development feature acceptance pending' }
if ($Platform -eq 'Android' -and -not $AcceptanceBuild) { $report.nativeAcceptance = 'installation over the preceding SPY package and mixed-playback acceptance pending' }
if ($ProxyUrl) {
    $proxy = [uri]$ProxyUrl
    if ($proxy.Scheme -ne 'http' -or $proxy.UserInfo) { throw 'Use an HTTP proxy without credentials' }
    $env:HTTP_PROXY=$ProxyUrl; $env:HTTPS_PROXY=$ProxyUrl
    $env:GIT_CONFIG_COUNT='1';$env:GIT_CONFIG_KEY_0='http.proxy';$env:GIT_CONFIG_VALUE_0=$ProxyUrl
    $env:JAVA_TOOL_OPTIONS="-Dhttp.proxyHost=$($proxy.Host) -Dhttp.proxyPort=$($proxy.Port) -Dhttps.proxyHost=$($proxy.Host) -Dhttps.proxyPort=$($proxy.Port) -Dhttp.nonProxyHosts=localhost|*.aliyun.com -Dhttps.nonProxyHosts=localhost|*.aliyun.com"
}
$originalLock = [IO.File]::ReadAllBytes((Join-Path $context.source 'pubspec.lock'))
$originalIosProject = $null
try {
    if ($Platform -eq 'Android' -and -not $ValidateOnly) {
        $androidTools = Get-SpyAndroidTools
    }
    if ($Platform -eq 'Android' -and -not $ValidateOnly -and -not $AcceptanceBuild) {
        $baseline = $context.release.androidUpdateFrom
        $baselinePath = Join-Path (Join-Path (Split-Path -Parent $context.source) 'Releases') $baseline.file
        $previousApk = Get-SpyAndroidApkIdentity $baselinePath $androidTools
        foreach ($key in @('applicationId','versionCode','certificateSha256','sha256')) {
            if ($previousApk[$key] -cne $baseline.$key) { throw "Preceding Android SPY package differs from its recorded $key" }
        }
        $report.androidUpdateFrom = $previousApk
    }
    $sdk = Prepare-SpySdk $context $Platform $SdkRoot
    $report.sdk = $sdk
    if ($Platform -eq 'iOS') {
        $report.nativeSourcePatches = Prepare-SpyIosSource $context
        if ($AcceptanceBuild) {
            $iosProjectPath = Join-Path $context.source 'ios/Runner.xcodeproj/project.pbxproj'
            $originalIosProject = [IO.File]::ReadAllBytes($iosProjectPath)
            $project = Get-SpyIosAcceptanceProject ([IO.File]::ReadAllText($iosProjectPath)) $context.release
            [IO.File]::WriteAllText($iosProjectPath,$project,[Text.UTF8Encoding]::new($false))
        }
    }
    $lock = Join-Path $context.source $(if ($Platform -eq 'iOS') { 'tool/spy/dependencies/ios.lock' } else { 'tool/spy/dependencies/base.lock' })
    Copy-Item -LiteralPath $lock -Destination (Join-Path $context.source 'pubspec.lock') -Force
    Set-SpyDependencyOverrides $context
    $arguments = @('pub','get','--enforce-lockfile');if ($Offline) { $arguments += '--offline' }
    Invoke-SpyNative $sdk.executable $arguments $context.source
    $report.uiDependencies = @(Prepare-SpyDependencies $context $Platform)
    Invoke-SpyNative $sdk.executable @('pub','get','--offline') $context.source
    $pathPackages = @('material_ui','cupertino_ui');if ($Platform -eq 'Android') { $pathPackages += 'flutter_inappwebview_android' }
    Assert-SpyDependencyLock $lock (Join-Path $context.source 'pubspec.lock') $pathPackages
    $report.resolvedLockSha256 = Get-SpyHash (Join-Path $context.source 'pubspec.lock')
    $paths = @('lib/features/watchroom','test/watchroom','test/release_identity_test.dart','lib/utils/runtime_identity.dart','lib/common/constants.dart','lib/main.dart','lib/utils/cache_manager.dart','lib/utils/desktop/window_controller.dart','lib/pages/mine/view.dart','lib/utils/app_scheme.dart','lib/pages/video/controller.dart','lib/pages/video/view.dart','lib/pages/video/introduction/pgc/view.dart','lib/pages/video/introduction/pgc/controller.dart','lib/models_new/pgc/pgc_info_model/result.dart','lib/plugin/pl_player/controller.dart','lib/pages/video/widgets/header_control.dart','lib/pages/video/widgets/player_focus.dart','lib/pages/history/view.dart','lib/pages/history/widgets/item.dart')
    $paths += @('lib/services/audio_session.dart','lib/services/playback_audio_session.dart','lib/services/mobile_playback_volume.dart','lib/services/service_locator.dart','lib/models/common/audio_normalization.dart','lib/pages/audio/base_controller.dart','lib/pages/audio/online_controller.dart','lib/pages/audio/offline_controller.dart','lib/pages/audio/view.dart','lib/pages/live_room/widgets/header_control.dart','lib/pages/setting/models/model.dart','lib/pages/setting/models/play_settings.dart','lib/pages/setting/view.dart','lib/pages/setting/widgets/mixed_playback_volume_dialog.dart','lib/utils/player_volume.dart','lib/utils/storage.dart','lib/utils/storage_pref.dart','lib/plugin/pl_player/view/view.dart','test/services','test/pages/setting')
    $paths += @('lib/common/widgets/android_liquid_glass_navigation.dart','lib/common/widgets/advanced_materials.dart','lib/common/widgets/g2_shape_border.dart','lib/common/widgets/floating_navigation_bar.dart','lib/common/widgets/scroll_under_toolbar.dart','lib/common/widgets/sliver/sliver_floating_header.dart','lib/common/widgets/refresh_layout.dart','lib/common/widgets/flutter/refresh_indicator.dart','lib/pages/home/view.dart','lib/pages/hot/view.dart','lib/pages/pgc/view.dart','lib/pages/rcmd/view.dart','lib/pages/search_panel/view.dart','lib/pages/search_panel/video/view.dart','lib/pages/search_result/view.dart','lib/pages/setting/pages/color_select.dart','lib/utils/soft_dynamic_colors.dart','lib/utils/theme_utils.dart','lib/utils/extension/core_palettes_ext.dart','lib/utils/share_utils.dart','test/utils')
    $paths += @('lib/pages/common','lib/pages/article/view.dart','lib/pages/dynamics/view.dart','lib/pages/dynamics_detail/view.dart','lib/pages/dynamics_topic/view.dart','lib/pages/fav/video','lib/pages/fav_detail/controller.dart','lib/pages/history/controller.dart','lib/pages/history/base_controller.dart','lib/pages/history_search/controller.dart','lib/pages/follow/view.dart','lib/pages/later/controller.dart','lib/pages/main/controller.dart','lib/pages/main/view.dart','lib/pages/main_reply/view.dart','lib/pages/match_info/view.dart','lib/pages/member_opus/view.dart','lib/pages/member_video/view.dart','lib/pages/music/view.dart','lib/pages/rcmd/controller.dart','lib/pages/search_panel/controller.dart','lib/pages/search_panel/all/controller.dart','lib/pages/video/reply/view.dart','lib/common/widgets/dialog/export_import.dart','lib/common/widgets/loading_widget','lib/services/account_service.dart','lib/utils/accounts.dart','lib/utils/video_utils.dart','test/common/widgets','test/pages/common','test/plugin/pl_player')
    $paths += @('lib/common/widgets/native_kyant_navigation.dart','lib/utils/android/glass_appearance.dart','lib/pages/setting/widgets/glass_clarity_setting.dart')
    $paths += @('lib/common/widgets/refresh_layout.dart','lib/pages/setting/widgets/glass_bar_width_setting.dart','lib/models/common/main_navigation_mode.dart','lib/common/widgets/ipad_glass_hold.dart','lib/common/widgets/ipad_glass_tab_bar.dart','lib/pages/setting/widgets/ipad_glass_settings.dart','lib/pages/contact/view.dart','lib/pages/fav/view.dart','lib/pages/fav/pgc/view.dart','lib/pages/fav/note/view.dart','lib/pages/member/view.dart','lib/pages/member_contribute/view.dart','lib/pages/later/view.dart')
    $paths += @('lib/services/adskip','lib/http/sponsor_block.dart','lib/pages/sponsor_block/block_mixin.dart','test/adskip')
    $paths += @('lib/features/friend_room','test/friend_room','lib/pages/whisper_detail/widget/chat_item.dart')
    Invoke-SpyNative $sdk.executable (@('analyze','--no-pub','--no-fatal-infos') + ($paths | Select-Object -Unique)) $context.source
    Invoke-SpyNative $sdk.executable @('test','--no-pub','test/watchroom','test/friend_room','test/services','test/pages/setting','test/common/widgets','test/pages/common','test/plugin/pl_player','test/adskip','test/utils/dynamic_share_test.dart','test/utils/soft_dynamic_colors_test.dart','test/utils/advanced_materials_test.dart','test/utils/cdn_url_test.dart','test/utils/video_quality_select_test.dart','test/utils/main_navigation_mode_test.dart','test/release_identity_test.dart') $context.source
    $report.validation = @{analysis=$true;tests=$true}
    if ($ValidateOnly) { $report.configuration='validation-only'; Write-SpyJson $report $reportPath; return }
    $defines = Join-Path $context.source '.spy-build/release-defines.json'
    Write-SpyJson @{'pili.name'=$context.release.displayVersion;'pili.code'=$context.release.androidVersionCode;'pili.hash'=$context.commit;'pili.time'=[DateTimeOffset]::Now.ToUnixTimeSeconds()} $defines
    $common = @("--$($packageProfile.mode)",'--no-pub',"--build-name=$($context.release.version)","--dart-define-from-file=$defines")
    switch ($Platform) {
        'Windows' {
            $tools = Get-Content -LiteralPath (Join-Path $PSScriptRoot 'config/windows-tools.json') -Raw | ConvertFrom-Json
            $nugetRoot = Join-Path $context.cache 'windows-build-tools'
            $nuget = Join-Path $nugetRoot 'nuget.exe'
            if ((Get-SpyHash $nuget) -cne $tools.nugetSha256 -or (Get-AuthenticodeSignature -LiteralPath $nuget).Status -ne 'Valid') { throw 'Prepare the verified Microsoft NuGet build tool' }
            $env:PATH=$nugetRoot+[IO.Path]::PathSeparator+$env:PATH
            if (-not (Get-Command unzip.exe -ErrorAction SilentlyContinue)) {
                $gitRoot = Split-Path -Parent (Split-Path -Parent (Get-Command git.exe).Source)
                $unzip = Join-Path $gitRoot 'usr/bin/unzip.exe'
                if (-not (Test-Path -LiteralPath $unzip)) { throw 'Windows dependencies require unzip.exe' }
                $env:PATH += [IO.Path]::PathSeparator + (Split-Path -Parent $unzip)
            }
            $env:NO_PROXY=(@($env:NO_PROXY,'.nuget.org','nuget.azure.cn','.azure.cn')|Where-Object {$_}) -join ','
            Invoke-SpyNative $sdk.executable (@('build','windows') + $common + @('--build-number',"$($context.release.androidVersionCode)")) $context.source
            $bundle = Join-Path $context.source 'build/windows/x64/runner/Release'
            if (-not (Test-Path -LiteralPath (Join-Path $bundle $context.release.windowsExecutable))) { throw 'Windows executable is missing' }
            $nativeIdentity = (Get-Item -LiteralPath (Join-Path $bundle $context.release.windowsExecutable)).VersionInfo
            if ($nativeIdentity.CompanyName -cne 'com.example' -or $nativeIdentity.ProductName -cne 'piliplus' -or $nativeIdentity.OriginalFilename -cne 'piliplus.exe') { throw 'Windows metadata would open a different upstream data directory' }
            if ($nativeIdentity.ProductVersion -cne "$($context.release.version)+$($context.release.androidVersionCode)") { throw 'Windows native build version differs from the upstream baseline' }
            $report.windowsProfile = @{company=$nativeIdentity.CompanyName;product=$nativeIdentity.ProductName;supportDirectory='%APPDATA%/com.example/piliplus';developmentSubdirectory='spy-dev'}
            $artifact = Join-Path $OutputRoot "PiliPlus-SPY-$packageBuildId-windows-x64-portable.zip"
            if (Test-Path -LiteralPath $artifact) { throw 'Preserve the existing package; use a new release revision' }
            $files = @(Get-ChildItem -LiteralPath $bundle | Where-Object { $_.Extension -ne '.exe' -or $_.Name -ceq $context.release.windowsExecutable } | ForEach-Object FullName)
            Compress-Archive -LiteralPath $files -DestinationPath $artifact
        }
        'Android' {
            $report.nativeLibraries = @(Prepare-SpyAndroidNativeLibraries $context)
            $report.flutterArtifacts = @(Prepare-SpyAndroidFlutterArtifacts $context $sdk -BuildMode $packageProfile.mode)
            if (-not $AcceptanceBuild) {
            $secrets = Join-Path (Split-Path -Parent $context.source) '.secrets'
            $identity = Get-Content -LiteralPath (Join-Path $secrets 'android-signing.json') -Raw | ConvertFrom-Json
            $key = Join-Path $secrets $identity.storeFile
            if ((Get-SpyHash $key) -cne $identity.keystoreSha256) { throw 'Android signing key changed' }
            $certificate = [Security.Cryptography.X509Certificates.X509Certificate2]::new($key,$identity.password,[Security.Cryptography.X509Certificates.X509KeyStorageFlags]::EphemeralKeySet)
            try {
                if ($certificate.GetCertHashString([Security.Cryptography.HashAlgorithmName]::SHA256).ToLowerInvariant() -cne $context.release.androidCertificateSha256) { throw 'Signing certificate differs from the preceding user-selected SPY package' }
            } finally { $certificate.Dispose() }
            $properties = Join-Path $secrets 'android-key.properties'
            [IO.File]::WriteAllText($properties,"storeFile=$($key.Replace('\','/'))`nstorePassword=$($identity.password)`nkeyAlias=$($identity.keyAlias)`nkeyPassword=$($identity.password)`n",[Text.UTF8Encoding]::new($false))
            $env:PILIPLUS_SPY_KEY_PROPERTIES=$properties
            }
            $env:GRADLE_USER_HOME=Join-Path $context.cache 'gradle'
            New-Item -ItemType Directory -Path (Join-Path $env:GRADLE_USER_HOME 'init.d') -Force | Out-Null
            Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'config/gradle.init.gradle') -Destination (Join-Path $env:GRADLE_USER_HOME 'init.d/spy-mirrors.gradle') -Force
            $androidArguments = @('build','apk','--target-platform','android-arm64','--android-project-arg=kotlin.incremental=false','--android-project-arg=disable-abi-filtering=true')
            if ($AcceptanceBuild) { $androidArguments += '--android-project-arg=spyAcceptance=true' }
            $impellerFlag = ($AndroidRenderer -eq 'impeller').ToString().ToLowerInvariant()
            $androidArguments += "--android-project-arg=spyImpeller=$impellerFlag"
            Invoke-SpyNative $sdk.executable ($androidArguments + $common + @('--build-number',"$($context.release.androidPackageVersionCode)")) $context.source
            $builtApk = Join-Path $context.source "build/app/outputs/flutter-apk/app-$($packageProfile.mode).apk"
            $apkIdentity = Get-SpyAndroidApkIdentity $builtApk $androidTools
            $apkIdentity['impellerEnabled'] = Get-SpyAndroidImpeller $builtApk $androidTools
            if ($apkIdentity.impellerEnabled -ne ($AndroidRenderer -eq 'impeller')) { throw 'APK renderer metadata differs from the selected renderer' }
            if ($AcceptanceBuild) {
                if ($apkIdentity.applicationId -cne $packageProfile.applicationId -or $apkIdentity.applicationId -in @($context.release.androidApplicationId,'com.example.piliplus') -or $apkIdentity.debuggable -ne ($packageProfile.mode -eq 'debug') -or $apkIdentity.displayName -cne $packageProfile.displayName -or $apkIdentity.certificateSha256 -ceq $context.release.androidCertificateSha256) { throw 'Acceptance APK identity, build mode or separate signing lineage is incorrect' }
                $apkIdentity['updatesPreviousSpy'] = $false
            } else {
                if ($apkIdentity.applicationId -cne $context.release.androidApplicationId -or $apkIdentity.certificateSha256 -cne $previousApk.certificateSha256 -or $apkIdentity.versionCode -ne $context.release.androidPackageVersionCode -or $apkIdentity.versionCode -lt $previousApk.versionCode -or $apkIdentity.displayName -cne $context.release.androidDisplayName -or $apkIdentity.debuggable) { throw 'Built APK cannot update the preceding SPY package with the requested identity' }
                $apkIdentity['updatesPreviousSpy'] = $true
                $apkIdentity['sameVersionReplacement'] = $apkIdentity.versionCode -eq $previousApk.versionCode
            }
            $report.androidVerification = $apkIdentity
            $archive = [IO.Compression.ZipFile]::OpenRead($builtApk)
            try {
                $abis = @($archive.Entries | Where-Object FullName -Like 'lib/*/*.so' | ForEach-Object { ($_.FullName -split '/')[1] } | Sort-Object -Unique)
                if ($abis.Count -ne 1 -or $abis[0] -cne 'arm64-v8a') { throw 'Release APK advertises unsupported native architectures' }
                $report.architectures = $abis
                $hasKernel = $null -ne $archive.GetEntry('assets/flutter_assets/kernel_blob.bin')
                $hasAot = $null -ne $archive.GetEntry('lib/arm64-v8a/libapp.so')
                if (($packageProfile.mode -eq 'debug' -and -not $hasKernel) -or ($packageProfile.mode -ne 'debug' -and ($hasKernel -or -not $hasAot))) { throw 'APK payload does not match the selected Debug versus AOT build mode' }
                $report.androidPayload = @{mode=$packageProfile.mode;hasDebugKernel=$hasKernel;hasAotApplication=$hasAot}
            } finally { $archive.Dispose() }
            $artifact = Join-Path $OutputRoot "PiliPlus-SPY-$packageBuildId-android-arm64-$($packageProfile.mode).apk"
            if (Test-Path -LiteralPath $artifact) { throw 'Preserve the existing package; use a new release revision' }
            Copy-Item -LiteralPath $builtApk -Destination $artifact
            if (-not $AcceptanceBuild) { $report.signingKeystoreSha256=$identity.keystoreSha256 }
        }
        'iOS' {
            Invoke-SpyNative $sdk.executable (@('build','ios','--no-codesign') + $common + @('--build-number',"$($context.release.iosBuildNumber)")) $context.source
            $directory = Join-Path $OutputRoot 'ipad'
            Invoke-SpyNative python3 @((Join-Path $PSScriptRoot 'package-ios.py'),'--app',(Join-Path $context.source 'build/ios/iphoneos/Runner.app'),'--output',$directory,'--build-id',$packageBuildId,'--expected-bundle-id',$packageProfile.applicationId,'--expected-display-name',$packageProfile.displayName)
            $native = Get-Content -LiteralPath (Join-Path $directory 'ipa-verification.json') -Raw | ConvertFrom-Json
            if ($native.bundleIdentifier -cne $packageProfile.applicationId -or $native.displayName -cne $packageProfile.displayName -or $native.version -cne $context.release.version -or $native.buildNumber -cne $context.release.iosBuildNumber) { throw 'IPA identity/name/build version differs from the selected package profile' }
            $artifact=$native.ipa;$report.ipaVerification=$native
        }
    }
    $report.artifact=@{path=$artifact;sha256=(Get-SpyHash $artifact);bytes=(Get-Item -LiteralPath $artifact).Length}
    $report.completedOn=[DateTimeOffset]::UtcNow.ToString('o')
    Write-SpyJson $report $reportPath
    if ($registerLocalRelease) { & (Join-Path $PSScriptRoot 'register-release.ps1') -ReportPath $reportPath }
    Write-Output "SPY package ready: $artifact"
} catch { $report.failure=$_.Exception.Message; Write-SpyJson $report $reportPath; throw }
finally {
    [IO.File]::WriteAllBytes((Join-Path $context.source 'pubspec.lock'),$originalLock)
    if ($null -ne $originalIosProject) { [IO.File]::WriteAllBytes($iosProjectPath,$originalIosProject) }
    $env:PILIPLUS_SPY_KEY_PROPERTIES=$null
    $env:PILIPLUS_SPY_FLUTTER_MAVEN=$null
}
