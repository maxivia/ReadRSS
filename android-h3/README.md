# ReadRSS HTTP/3 companion (Android arm64)

This is an optional Android helper, not a VPN or general proxy. The APK bundles a small statically built ARM64 HTTP/3 client based on quic-go. The plugin requests an ephemeral single-host session via Binder from the parent process; only KOReader's background workers use the authenticated loopback endpoint. The native process sends the actual HTTPS request and validates the original hostname against Android system CA certificates. No access token is stored or written to logs. The helper has no external listener, and closes the local session after idle time.

Build prerequisites:
- Go 1.27.5 (see native/go.mod), Maven/Google SDK tools, Android platform 33.
- A Java 8 compiler (ECJ 3.18.0 was used for the verified package), D8 in Android build-tools 30.0.3, AAPT2 in build-tools 35.0.0, zipalign and apksigner.
- A private Android signing key. Keep this key and password outside the repository; never publish a private keystore.

Build the native executable with GOOS=linux GOARCH=arm64 CGO_ENABLED=0, using go build -trimpath -ldflags "-s -w" in native/ and output it as lib/arm64-v8a/libreadrss_h3.so inside the APK. Compile the app Java sources targeting Java 8 with the Android platform jar as boot classpath, turn the class files into classes.dex with D8 (min API 29), use AAPT2 to link AndroidManifest.xml, add classes.dex and the native executable as compressed entries, then zipalign and sign the APK (v2 or newer). Android extracts the executable from the signed APK into its native library directory. Never copy an executable into a writable plugin directory or bypass Android execution policy.

The APK will only serve a selected HTTPS hostname on port 443. Only install the helper when Android and the server support HTTP/3. See the repository root README for installation and fallback behavior.

On Windows, build.ps1 performs the same steps using the provided paths. Set READRSS_ANDROID_SIGN_PASS in the build process only; the script passes it through the environment to apksigner.
