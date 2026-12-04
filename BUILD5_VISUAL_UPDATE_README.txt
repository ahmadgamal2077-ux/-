Athar Build 5 visual update (1.4.2 / versionCode 6)

This branch contains the signed Release build workflow for the exact Athar 1.4.0 Build 5 base.
To start it, upload the single file:
  build-input/athar-1.4.0-user-artwork-source.tar.gz

The archive contains the prepared Build 5 Android source with the four requested 1440x3120 backgrounds, all thirteen requested icon images, and the matching UI wiring. The workflow refuses to compile unless every required image is present and valid.

After the file is committed to this branch, GitHub Actions will build:
  com.ahmad.athar
  versionName = 1.4.2
  versionCode = 6
and verify the permanent release certificate, zipalign, unit tests, lint and offline permission state.
