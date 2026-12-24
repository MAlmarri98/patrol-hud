#!/usr/bin/env bash
# Adds everything that is not kept in the repository: the Android project template, the files
# shared with the iPhone app, the fonts and a debug signing key. Run by android.yml.
set -euo pipefail
cd "$(dirname "$0")/.."

scaffold="${RUNNER_TEMP:-$(mktemp -d)}/scaffold"

# 1. Android project from the template. Our own files win.
flutter create --platforms=android --org com.patrolhud --project-name app "$scaffold"
rsync -a --ignore-existing "$scaffold/android/" android/
# permission_handler needs compileSdk 37; the template has 36. minSdk and targetSdk stay as they are.
gradle=android/app/build.gradle.kts
sed -i 's/compileSdk = flutter\.compileSdkVersion/compileSdk = 37/' "$gradle"
grep -q 'compileSdk = 37' "$gradle"

# 2. Files shared with the iPhone app.
mkdir -p assets/fonts test/fixtures
cp ../App/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png assets/
cp ../App/Resources/SpeedLimits/uae-speedlimits.bin assets/
cp ../PatrolCore/Tests/VehicleStateTests/Fixtures/jumeirah-fixture.bin test/fixtures/

# 3. Fonts at a fixed version, checked before use.
fonts="https://raw.githubusercontent.com/google/fonts/dbfdcd6cf817c18d0ea706577a40d9c490f2d821/ofl"

fetch() { # path, target
  curl --fail --silent --show-error --location --retry 3 --output "$2" "$fonts/$1"
}

check() { # file, git blob hash
  local actual
  actual="$(git hash-object --no-filters "$1")"
  if [ "$actual" != "$2" ]; then
    echo "Wrong checksum for $1: $actual" >&2
    exit 1
  fi
}

fetch "inter/Inter%5Bopsz%2Cwght%5D.ttf" assets/fonts/Inter.ttf
check assets/fonts/Inter.ttf 047c92f6e2212473dc436020afed689527076d44
fetch "robotoflex/RobotoFlex%5BGRAD%2CXOPQ%2CXTRA%2CYOPQ%2CYTAS%2CYTDE%2CYTFI%2CYTLC%2CYTUC%2Copsz%2Cslnt%2Cwdth%2Cwght%5D.ttf" assets/fonts/RobotoFlex.ttf
check assets/fonts/RobotoFlex.ttf 2a11e4cd5588a89e0047140b09c912059d1a150f
fetch "inter/OFL.txt" assets/fonts/Inter-OFL.txt
check assets/fonts/Inter-OFL.txt 21f6aff961064c2e429f570995e446bcdd555422
fetch "robotoflex/OFL.txt" assets/fonts/RobotoFlex-OFL.txt
check assets/fonts/RobotoFlex-OFL.txt f6ebd5a74b229728026776434c68deff3bec5eb0

# 4. Debug signing key. Kept in the CI cache, never in the repository.
key="$HOME/.android/debug.keystore"
if [ ! -f "$key" ]; then
  mkdir -p "$(dirname "$key")"
  keytool -genkeypair -keystore "$key" -storepass android -keypass android \
    -alias androiddebugkey -keyalg RSA -keysize 2048 -validity 10000 \
    -dname "CN=Android Debug,O=Android,C=US"
fi
