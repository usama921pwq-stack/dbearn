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
  for (final n in ['build.gradle.kts', 'build.gradle']) {
    final f = File('$dir/android/app/$n');
    if (!f.existsSync()) continue;
    f.writeAsStringSync(f.readAsStringSync().replaceAll('flutter.minSdkVersion', '23'));   // Firebase needs minSdk 23
  }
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
