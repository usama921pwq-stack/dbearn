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
  // Web app: show an animated logo while a slow connection is still loading it
  final page = File('$dir/web/index.html');
  if (page.existsSync() && !page.readAsStringSync().contains('id="boot"')) {
    var html = page.readAsStringSync();
    html = html.replaceFirst('</head>', '''<style>html,body{background:#0a0a0a}#boot{position:fixed;inset:0;display:flex;flex-direction:column;align-items:center;justify-content:center;gap:16px;background:#0a0a0a;color:#f5c542;font:800 26px system-ui,sans-serif;z-index:10;overflow:hidden}#boot img{width:110px;height:110px;border-radius:50%;animation:bp .8s ease-in-out infinite}#bar{width:240px;height:18px;border-radius:20px;background:#1c1c1c;overflow:hidden;position:relative}#fill{height:100%;width:1%;border-radius:20px;background:linear-gradient(90deg,#064ca8,#33aefc);transition:width .15s}#bar u{position:absolute;bottom:-8px;width:8px;height:8px;border-radius:50%;background:#ffffffaa;animation:up .6s ease-in infinite}#boot b{position:absolute;bottom:-40px;border-radius:50%;background:#33aefc33;border:1px solid #33aefc88;animation:fl 2.2s linear infinite}#pc{font-size:22px;color:#fff}@keyframes bp{50%{transform:scale(1.1)}}@keyframes up{to{transform:translateY(-30px);opacity:0}}@keyframes fl{to{transform:translateY(-110vh)}}</style>
</head>''');
    html = html.replaceFirst('<body>', '''<body>
<div id="boot"><img src="icons/Icon-192.png" alt="DB EARN"><div>DB EARN</div><div id="bar"><div id="fill"></div></div><div id="pc">1%</div></div>
<script>(function () {
  var box = document.getElementById('boot'), bar = document.getElementById('bar'), p = 1;
  for (var i = 0; i < 14; i++) {
    var b = document.createElement('b'), size = 10 + (i * 7) % 26;
    b.style.cssText = 'left:' + ((i * 71) % 100) + '%;width:' + size + 'px;height:' + size + 'px;animation-delay:' + (-(i % 7) * 0.33) + 's';
    box.appendChild(b);
  }
  for (var k = 0; k < 7; k++) {
    var u = document.createElement('u');
    u.style.cssText = 'left:' + (8 + k * 13) + '%;animation-delay:' + (k * 0.09) + 's';
    bar.appendChild(u);
  }
  function show(n) { document.getElementById('fill').style.width = n + '%'; document.getElementById('pc').textContent = Math.floor(n) + '%'; }
  // the real size is unknown, so climb towards 95% and finish when the app draws its first frame
  var timer = setInterval(function () { p = Math.min(95, p + Math.max(0.4, (95 - p) * 0.08)); show(p); }, 80);
  window.addEventListener('flutter-first-frame', function () {
    clearInterval(timer); show(100);
    setTimeout(function () { box.remove(); }, 120);
  });
})();</script>''');
    page.writeAsStringSync(html);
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
