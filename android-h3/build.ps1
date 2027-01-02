param(
    [Parameter(Mandatory=$true)][string]$Go,
    [Parameter(Mandatory=$true)][string]$Java,
    [Parameter(Mandatory=$true)][string]$AndroidJar,
    [Parameter(Mandatory=$true)][string]$BuildTools,
    [Parameter(Mandatory=$true)][string]$Aapt2,
    [Parameter(Mandatory=$true)][string]$Keystore,
    [string]$Alias = "readrss-h3",
    [string]$Javac,
    [string]$EcjJar,
    [string]$Output = (Join-Path $PSScriptRoot "out")
)
$ErrorActionPreference="Stop"
if(-not $env:READRSS_ANDROID_SIGN_PASS){throw "Set READRSS_ANDROID_SIGN_PASS securely before signing."}
if(-not $Javac -and -not $EcjJar){throw "Specify Javac or EcjJar."}
function Check([string]$step){if($LASTEXITCODE -ne 0){throw "$step failed"}}
$Output=[IO.Path]::GetFullPath($Output)
$classes=Join-Path $Output "classes"
$lib=Join-Path $Output "lib\arm64-v8a"
New-Item -ItemType Directory -Force $classes,$lib|Out-Null
$oldGOOS=$env:GOOS;$oldGOARCH=$env:GOARCH;$oldCGO=$env:CGO_ENABLED
Push-Location (Join-Path $PSScriptRoot "native")
try {
    $env:GOOS="linux";$env:GOARCH="arm64";$env:CGO_ENABLED="0"
    & $Go build -trimpath -ldflags "-s -w" -o (Join-Path $lib "libreadrss_h3.so") .
    Check "Go build"
} finally {
    Pop-Location
    $env:GOOS=$oldGOOS;$env:GOARCH=$oldGOARCH;$env:CGO_ENABLED=$oldCGO
}
$app=Join-Path $PSScriptRoot "app"
$sources=Get-ChildItem -LiteralPath (Join-Path $app "java") -Filter "*.java" | ForEach-Object {$_.FullName}
if($Javac){& $Javac -source 8 -target 8 -bootclasspath $AndroidJar -d $classes @sources}
else{& $Java -jar $EcjJar -source 1.8 -target 1.8 -bootclasspath $AndroidJar -d $classes @sources}
Check "Java compilation"
$classesFiles=Get-ChildItem -LiteralPath $classes -Recurse -File -Filter "*.class"|ForEach-Object {$_.FullName}
& $Java -cp (Join-Path $BuildTools "lib\d8.jar") com.android.tools.r8.D8 --lib $AndroidJar --min-api 29 --output $Output @classesFiles
Check "D8"
$unsigned=Join-Path $Output "unsigned.apk"
& $Aapt2 link -I $AndroidJar --manifest (Join-Path $app "AndroidManifest.xml") -o $unsigned
Check "AAPT2"
Add-Type -AssemblyName System.IO.Compression.FileSystem
$zip=[IO.Compression.ZipFile]::Open($unsigned,[IO.Compression.ZipArchiveMode]::Update)
try{
    [IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip,(Join-Path $Output "classes.dex"),"classes.dex",[IO.Compression.CompressionLevel]::Optimal)|Out-Null
    [IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip,(Join-Path $lib "libreadrss_h3.so"),"lib/arm64-v8a/libreadrss_h3.so",[IO.Compression.CompressionLevel]::Optimal)|Out-Null
    foreach($f in Get-ChildItem -LiteralPath (Join-Path $PSScriptRoot "licenses") -File){
        [IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip,$f.FullName,("assets/licenses/"+$f.Name),[IO.Compression.CompressionLevel]::Optimal)|Out-Null
    }
}finally{$zip.Dispose()}
$aligned=Join-Path $Output "aligned.apk"
& (Join-Path $BuildTools "zipalign.exe") -f 4 $unsigned $aligned
Check "zipalign"
$apk=Join-Path $Output "readrss-http3-arm64.apk"
& $Java -jar (Join-Path $BuildTools "lib\apksigner.jar") sign --ks $Keystore --ks-pass env:READRSS_ANDROID_SIGN_PASS --key-pass env:READRSS_ANDROID_SIGN_PASS --ks-key-alias $Alias --out $apk $aligned
Check "APK signing"
& $Java -jar (Join-Path $BuildTools "lib\apksigner.jar") verify --verbose $apk
Check "APK signature"
Get-FileHash -Algorithm SHA256 -LiteralPath $apk
