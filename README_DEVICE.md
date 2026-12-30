# Run undug on a physical iPhone

This project is set up for a personal Apple development team. Signing is automatic, and no team ID is stored in the project.

## Open and sign

1. Unzip the project and open `undug.xcodeproj` in Xcode.
2. Select the `undug` target, then **Signing & Capabilities**.
3. Leave **Automatically manage signing** on.
4. Choose your Personal Team. If Xcode asks you to sign in, use your Apple ID.
5. The bundle identifier is `com.yassineelshamy.undug`. If that ID is already taken on your team, change only the last part.

## Run on the phone

1. Connect the iPhone and unlock it.
2. In the Xcode toolbar, choose the `undug` scheme and your iPhone, not a simulator.
3. Press Run.
4. On the phone, open **Settings → General → VPN & Device Management**, select your developer profile, and tap **Trust**.
5. If iOS says the developer is not trusted, trust the profile and launch undug again.

The first launch uses the local sample catalog. No backend keys are required. Lock-screen Now Playing and the hardware play/pause controls work while a clip is playing.

## If the build fails

- Confirm the deployment target is iOS 17 or later and the phone is on iOS 17 or later.
- If signing fails, pick the Personal Team again and let Xcode refresh the provisioning profile.
- A free personal team can install the app for development. It is not an App Store build.
