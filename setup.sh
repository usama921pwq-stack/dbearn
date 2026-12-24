#!/bin/sh
# Creates the Android project (app/) and puts this code into it. Run from this folder:  sh setup.sh
set -e
flutter create --org com.dbrewards --project-name db_earn_usd app
cp -r lib/. app/lib/
cp pubspec.yaml app/pubspec.yaml
rm -f app/test/widget_test.dart
(cd app && flutter pub get && dart ../tools/patch_android.dart .)
(cd functions && npm install)
echo "DONE. Now continue with SETUP.md step 3."
