import 'dart:async';
import 'package:flutter/material.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'core.dart';

Future<void> adsInit() async { await askConsent().then((_) => MobileAds.instance.initialize()); }
bool get adsSupported => true;

/// Rewarded ad (AdMob). The server counts it after Google confirms it (SSV).
void showAd(BuildContext c, Ctx x) {
  final id = '${(x.s['ads'] as Map?)?['reward'] ?? ''}'.isNotEmpty ? '${(x.s['ads'] as Map)['reward']}' : 'ca-app-pub-3940256099942544/5224354917'; // Google TEST unit until you add yours in Admin
  RewardedAd.load(
    adUnitId: id, request: const AdRequest(),
    rewardedAdLoadCallback: RewardedAdLoadCallback(
      onAdLoaded: (ad) { ad.setServerSideOptions(ServerSideVerificationOptions(userId: x.uid)); ad.show(onUserEarnedReward: (_, __) {}); },
      onAdFailedToLoad: (e) => snack(c, 'No ad available right now, try again later'),
    ),
  );
}

/// Banner for a slot (home, earn, rank, shop); shown only when the admin switches it on.
class AdBanner extends StatefulWidget {
  const AdBanner(this.slot, {super.key});
  final String slot;
  @override
  State<AdBanner> createState() => _AdBannerState();
}
class _AdBannerState extends State<AdBanner> {
  BannerAd? ad;
  bool ready = false;
  @override
  void initState() {
    super.initState();
    final s = adCfg[widget.slot];
    if (s is! Map || s['on'] != true) return;
    final id = '${s['id'] ?? ''}';
    ad = BannerAd(
      adUnitId: id.isNotEmpty ? id : 'ca-app-pub-3940256099942544/6300978111', size: AdSize.banner, request: const AdRequest(),
      listener: BannerAdListener(onAdLoaded: (_) { if (mounted) setState(() => ready = true); }, onAdFailedToLoad: (a, _) => a.dispose()),
    )..load();
  }
  @override
  void dispose() { if (ready) ad?.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext c) => ready ? SizedBox(width: 320, height: 50, child: AdWidget(ad: ad!)) : const SizedBox.shrink();
}

void showInterstitial() {
  final s = adCfg['inter'];
  if (s is! Map || s['on'] != true) return;
  final id = '${s['id'] ?? ''}';
  InterstitialAd.load(
    adUnitId: id.isNotEmpty ? id : 'ca-app-pub-3940256099942544/1033173712', request: const AdRequest(),
    adLoadCallback: InterstitialAdLoadCallback(onAdLoaded: (ad) => ad.show(), onAdFailedToLoad: (_) {}),
  );
}

/// Google's consent message (required for EEA/UK users). Never blocks the app.
Future<void> askConsent() {
  final done = Completer<void>();
  void end() { if (!done.isCompleted) done.complete(); }
  ConsentInformation.instance.requestConsentInfoUpdate(ConsentRequestParameters(),
      () => ConsentForm.loadAndShowConsentFormIfRequired((_) => end()), (_) => end());
  return done.future.timeout(const Duration(seconds: 15), onTimeout: () {});
}
