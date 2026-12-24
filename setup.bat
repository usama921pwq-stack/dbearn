@echo off
REM Creates the Android project (app\) and puts this code into it. Double-click or run: setup.bat
call flutter create --org com.dbrewards --project-name db_earn_usd app
xcopy /E /I /Y lib app\lib
copy /Y pubspec.yaml app\pubspec.yaml
del app\test\widget_test.dart
cd app
call flutter pub get
call dart ..\tools\patch_android.dart .
cd ..
cd functions
call npm install
cd ..
echo DONE. Now continue with SETUP.md step 3.
