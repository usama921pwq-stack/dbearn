// Run from the generated app folder:  dart ../tools/patch_android.dart .
import 'dart:io';

void main(List<String> a) {
  final dir = a.isNotEmpty ? a[0] : '.';
  final mf = File('$dir/android/app/src/main/AndroidManifest.xml');
  var m = mf.readAsStringSync();
  final envId = Platform.environment['ADMOB_APP_ID'] ?? '';
  final adTestAppId = envId.isNotEmpty ? envId : 'ca-app-pub-3940256099942544~3347511713'; // Google TEST AdMob app id. Replace with yours before release.
  if (!m.contains('com.google.android.gms.ads.APPLICATION_ID')) {
    m = m.replaceFirst('</application>', '    <meta-data android:name="com.google.android.gms.ads.APPLICATION_ID" android:value="$adTestAppId"/>\n    </application>');
  }
  if (!m.contains('android.permission.INTERNET')) {
    m = m.replaceFirst('<application', '<uses-permission android:name="android.permission.INTERNET"/>\n    <application');
  }
  m = m.replaceAll(RegExp(r'android:label="[^"]*"'), 'android:label="DB EARN"');
  mf.writeAsStringSync(m);
  // Release builds use R8: keep WorkManager's database, or the app crashes on start (AdMob).
  File('$dir/android/app/proguard-rules.pro').writeAsStringSync('-keep class androidx.work.impl.WorkDatabase_Impl { <init>(); }\n', mode: FileMode.append);
  // Permanent signing key (upload.jks is written by the workflow from a secret).
  final gradle = File('$dir/android/app/build.gradle.kts');
  final jks = File('$dir/android/app/upload.jks');
  if (jks.existsSync() && jks.lengthSync() > 0) {
    var g = gradle.readAsStringSync();
    if (!g.contains('buildTypes {') || !g.contains('signingConfigs.getByName("debug")')) {
      stderr.writeln('Signing: build.gradle.kts has an unexpected layout');
      exit(1);
    }
    g = g.replaceFirst('buildTypes {', '''signingConfigs {
        create("release") {
            storeFile = file("upload.jks")
            storePassword = System.getenv("KEYSTORE_PASSWORD")
            keyAlias = "upload"
            keyPassword = System.getenv("KEYSTORE_PASSWORD")
        }
    }

    buildTypes {''').replaceFirst('signingConfigs.getByName("debug")', 'signingConfigs.getByName("release")');
    gradle.writeAsStringSync(g);
  }
  // DB EARN icon for the APK and the web app
  final icons = '${File.fromUri(Platform.script).parent.path}/icons';
  void icon(String name, String to) {
    if (File('$icons/$name.png').existsSync() && File(to).parent.existsSync()) File('$icons/$name.png').copySync(to);
  }
  for (final n in ['mdpi', 'hdpi', 'xhdpi', 'xxhdpi', 'xxxhdpi']) {
    icon(n, '$dir/android/app/src/main/res/mipmap-$n/ic_launcher.png');
  }
  for (final n in ['Icon-192', 'Icon-maskable-192']) { icon('web192', '$dir/web/icons/$n.png'); }
  for (final n in ['Icon-512', 'Icon-maskable-512']) { icon('web512', '$dir/web/icons/$n.png'); }
  icon('favicon', '$dir/web/favicon.png');
  // Firebase: google-services Gradle plugin (only if google-services.json was added)
  if (File('$dir/android/app/google-services.json').existsSync()) {
    void addPlugin(File f, bool kts, bool inSettings) {
      var g = f.readAsStringSync();
      if (g.contains('com.google.gms.google-services')) return;
      final line = RegExp(r'^([ \t]*)id\(?\s*"com\.android\.application"\s*\)?[^\n]*\n', multiLine: true);
      final plug = kts ? 'id("com.google.gms.google-services")' : 'id "com.google.gms.google-services"';
      final add = inSettings ? '$plug version "4.4.2" apply false' : plug;
      g = g.replaceFirstMapped(line, (m) => '${m[0]}${m[1]}$add\n');
      f.writeAsStringSync(g);
    }
    for (final n in ['settings.gradle.kts', 'settings.gradle']) {
      final f = File('$dir/android/$n');
      if (f.existsSync()) addPlugin(f, n.endsWith('.kts'), true);
    }
    for (final n in ['build.gradle.kts', 'build.gradle']) {
      final f = File('$dir/android/app/$n');
      if (f.existsSync()) addPlugin(f, n.endsWith('.kts'), false);
    }
  }
  print('Android patched OK');
}
