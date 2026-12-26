import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'core.dart';

/// Build number of this app (the GitHub run number).
const kBuild = int.fromEnvironment('BUILD');
const _play = String.fromEnvironment('STORE') == 'play';

/// Blocks an old Android app until it is updated. The admin sets settings/app -> minBuild (APK) / minBuildPlay (Play Store).
class UpdateGate extends StatefulWidget {
  const UpdateGate(this.child, {super.key});
  final Widget child;
  @override
  State<UpdateGate> createState() => _UpdateGateState();
}

class _UpdateGateState extends State<UpdateGate> {
  late final settings = db.doc('settings/app').snapshots();

  Future<void> update(Map<String, dynamic> s) async {
    // Play Store builds may only update through the Play Store.
    final custom = '${s['apk'] ?? ''}';
    final link = _play
        ? 'https://play.google.com/store/apps/details?id=com.dbearn.app'
        : (custom.startsWith('https://') ? custom : '$kSite/downloads/db-rewards.apk');
    await launchUrl(Uri.parse(link), mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext c) {
    if (kIsWeb || kBuild == 0) return widget.child;
    return StreamBuilder(
      stream: settings,
      builder: (c, snap) {
        final s = snap.data?.data() ?? {};
        final min = num.tryParse('${s[_play ? 'minBuildPlay' : 'minBuild'] ?? 0}') ?? 0;
        if (kBuild >= min) return widget.child;
        return Scaffold(
          body: Center(
            child: Padding(
              padding: const EdgeInsets.all(28),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const Text('🚀', style: TextStyle(fontSize: 64)),
                const SizedBox(height: 12),
                h('Update required'),
                mu('A new version of DB EARN is available. Please update to continue.'),
                const SizedBox(height: 20),
                Btn('⬇️ Update Now', () => update(s), bc: BC.green),
              ]),
            ),
          ),
        );
      },
    );
  }
}
