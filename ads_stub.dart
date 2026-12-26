import 'package:flutter/material.dart';
import 'core.dart';

// Web build: AdMob does not exist on the web, so no ads here (ads run only in the Android app).
Future<void> adsInit() async {}
bool get adsSupported => false;
void showAd(BuildContext c, Ctx x) => snack(c, 'Ads are available in the Android app only');

class AdBanner extends StatelessWidget {
  const AdBanner(this.slot, {super.key});
  final String slot;
  @override
  Widget build(BuildContext c) => const SizedBox.shrink();
}
void showInterstitial() {}
