import 'dart:async';
import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart' show kIsWeb, debugPrint;
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

final db = FirebaseFirestore.instance;
final auth = FirebaseAuth.instance;
const gold = Color(0xFFF5C542), green = Color(0xFF22C55E);
const dayMs = 86400000;
const kApi = String.fromEnvironment('API_URL'); // Cloudflare Worker URL, e.g. https://dbearn-api.NAME.workers.dev
const appLink = 'https://dbearn.com/app/'; // referral links: $appLink?ref=CODE
const srcNames = {'shop': 'Shop purchase', 'mining': 'Mining', 'spin': 'Spin Wheel', 'scratch': 'Scratch Card', 'chest': 'Mystery Chest', 'catcher': 'Coin Catcher', 'checkin': 'Daily Check-in', 'bonus': 'Daily Bonus', 'promo': 'Promo', 'referral': 'Referral Bonuses', 'custom': 'Tasks'};

List<Map<String, dynamic>> lst(dynamic v) => ((v as List?) ?? []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
int n0(dynamic v) => v is num ? v.toInt() : 0;
bool on(dynamic v) => v == true || v == 1;
void snack(BuildContext c, String m) {
  if (!c.mounted) return;
  final won = RegExp(r'\+\s*\d').hasMatch(m) || m.contains('Bought');
  if (won) coinBurst(c);
  ScaffoldMessenger.of(c)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      behavior: SnackBarBehavior.floating, backgroundColor: Colors.transparent, elevation: 0, duration: const Duration(seconds: 3),
      content: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1), duration: const Duration(milliseconds: 450), curve: Curves.easeOutBack,
        builder: (_, v, w) => Transform.translate(offset: Offset(0, 40 * (1 - v)), child: Transform.scale(scale: .85 + .15 * v, child: w)),
        child: Center(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
            decoration: BoxDecoration(color: const Color(0xFFF4F4F5), borderRadius: BorderRadius.circular(30), boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 18, offset: Offset(0, 8))]),
            child: Text('${won ? '🪙 ' : ''}$m', textAlign: TextAlign.center, style: const TextStyle(color: Color(0xFF111111), fontWeight: FontWeight.w700)),
          ),
        ),
      ),
    ));
}

/// coins fly up from the lower middle of the screen
void coinBurst(BuildContext c) {
  final overlay = Overlay.maybeOf(c, rootOverlay: true);
  if (overlay == null) return;
  late OverlayEntry e;
  e = OverlayEntry(
    builder: (ctx) => IgnorePointer(
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1), duration: const Duration(milliseconds: 1100), curve: Curves.easeOut,
        onEnd: () => e.remove(),
        builder: (ctx, t, _) {
          final size = MediaQuery.of(ctx).size;
          return Stack(children: [
            for (var i = 0; i < 18; i++)
              Positioned(
                left: size.width / 2 - 14 + (i - 8.5) * 18 * t,
                top: size.height * .72 - (220 + (i * 53) % 190) * t + 160 * t * t,
                child: Opacity(
                  opacity: (1 - t * t).clamp(0.0, 1.0).toDouble(),
                  child: Transform.rotate(angle: t * 6 + i, child: const Text('🪙', style: TextStyle(fontSize: 26, decoration: TextDecoration.none))),
                ),
              ),
          ]);
        },
      ),
    ),
  );
  overlay.insert(e);
}

/// balance that counts up to the new value
class CountUp extends StatelessWidget {
  const CountUp(this.value, {super.key, this.style, this.suffix = ' DB'});
  final num value;
  final TextStyle? style;
  final String suffix;
  @override
  Widget build(BuildContext c) => TweenAnimationBuilder<double>(
        tween: Tween(end: value.toDouble()), duration: const Duration(milliseconds: 900), curve: Curves.easeOutCubic,
        builder: (_, v, __) => Text('${v.round()}$suffix', style: style),
      );
}
String fmt(int ms) { final s = (ms / 1000).ceil(); return '${s ~/ 3600}h ${(s % 3600) ~/ 60}m ${s % 60}s'; }

/// Calls the Worker server. Returns null (and shows the message) on error.
Future<Map<String, dynamic>?> call(BuildContext c, String name, [Map<String, dynamic>? data]) async {
  for (var attempt = 0; ; attempt++) {
    try {
      final token = await auth.currentUser?.getIdToken();
      final res = await http.post(
        Uri.parse('$kApi/$name'),
        headers: {'Content-Type': 'application/json', if (token != null) 'Authorization': 'Bearer $token'},
        body: jsonEncode({'data': data ?? {}}),
      ).timeout(const Duration(seconds: 25));
      final body = jsonDecode(utf8.decode(res.bodyBytes)) as Map;
      if (body['error'] != null) {
        if (c.mounted) snack(c, '${(body['error'] as Map)['message']}');
        return null;
      }
      return Map<String, dynamic>.from((body['result'] ?? {}) as Map);
    } catch (e) {
      debugPrint('call $name failed: $e');
      if (attempt == 0 && kRetry.contains(name)) {
        await Future.delayed(const Duration(seconds: 1));
        continue;
      }
      // the background IP check stays silent
      if (name != 'whoami' && c.mounted) snack(c, 'Network error ($name). Check internet and try again.');
      return null;
    }
  }
}

/// 26/12/2026 3:05 PM (viewer's local time)
String fmtTime(Object? ms) {
  if (ms is! num) return '';
  final d = DateTime.fromMillisecondsSinceEpoch(ms.toInt());
  return '${d.day}/${d.month}/${d.year} ${d.hour % 12 == 0 ? 12 : d.hour % 12}:${'${d.minute}'.padLeft(2, '0')} ${d.hour < 12 ? 'AM' : 'PM'}';
}

/// Safe to send twice: a dropped connection is retried once.
const kRetry = {'whoami', 'emailForPhone', 'requestReset', 'adminResets'};

/// ADS-ONLY BUILD: cash-out is locked OFF. Later set kCashEnabled = true (and remove ALL ads: Google forbids both together).
const kCashEnabled = false;

/// User + settings snapshot passed to every screen.
class Ctx {
  final Map<String, dynamic> u, s;
  Ctx(this.u, this.s);
  String get uid => auth.currentUser!.uid;
  int get bal => n0(u['bal']);
  int get refs => n0(u['refs']);
  int get pass => n0(u['pass']);
  int get rate => n0(s['rate']) == 0 ? 500 : n0(s['rate']);
  int get minPay => n0(s['minPayout']);
  bool get cash => kCashEnabled && s['mode'] == 'cash';   // 'cash' = cash-out ON + NO ads | 'rewards' = ads ON + NO cash-out
  String prize(int n) => cash ? '\$$n' : '$n DB';
  Map get earn => (u['earn'] as Map?) ?? {};
  int left(String k) {
    final t = n0((u['cdt'] as Map?)?[k]);
    return (dayMs - (DateTime.now().millisecondsSinceEpoch - t)).clamp(0, dayMs).toInt();
  }
  Map<String, dynamic> get tier {
    final l = lst(s['tiers'])..sort((a, b) => n0(a['r']).compareTo(n0(b['r'])));
    Map<String, dynamic> t = l.isEmpty ? {'n': 'Bronze', 'm': 1} : l.first;
    for (final x in l) { if (refs >= n0(x['r'])) t = x; }
    return t;
  }
  double get mult => ((tier['m'] ?? 1) as num).toDouble();
  String usd(int db) => '\$${(db / rate).toStringAsFixed(2)}';
}

class BC {
  final List<Color> c; final Color s, fg;
  const BC(this.c, this.s, this.fg);
  static const gold = BC([Color(0xFFFDE047), Color(0xFFEAB308)], Color(0xFF8A6D12), Color(0xFF3A2A00));
  static const green = BC([Color(0xFF4ADE80), Color(0xFF16A34A)], Color(0xFF0F6B2E), Colors.white);
  static const blue = BC([Color(0xFF60A5FA), Color(0xFF2563EB)], Color(0xFF1E3F93), Colors.white);
  static const purple = BC([Color(0xFFC084FC), Color(0xFF7E22CE)], Color(0xFF4C1578), Colors.white);
  static const orange = BC([Color(0xFFFDBA74), Color(0xFFEA580C)], Color(0xFF8A3207), Colors.white);
  static const red = BC([Color(0xFFFB7185), Color(0xFFE11D48)], Color(0xFF7A0F26), Colors.white);
  static const grey = BC([Color(0xFF3A3A3A), Color(0xFF262626)], Colors.black, Colors.white70);
}

/// 3D glossy button
/// Button: reacts to the finger at once and shows a spinner while the server works.
class Btn extends StatefulWidget {
  final String t; final VoidCallback? onTap; final BC bc; final bool wide;
  const Btn(this.t, this.onTap, {super.key, this.bc = BC.gold, this.wide = true});
  @override
  State<Btn> createState() => _BtnState();
}

class _BtnState extends State<Btn> {
  bool busy = false, down = false;

  Future<void> tap() async {
    if (busy) return;
    final dynamic r = (widget.onTap as dynamic)();
    if (r is! Future) return;
    setState(() => busy = true);
    try { await r; } finally { if (mounted) setState(() => busy = false); }
  }

  @override
  Widget build(BuildContext c) {
    final off = widget.onTap == null, bc = widget.bc;
    final label = Text(widget.t, textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.w800, color: bc.fg, fontSize: 15));
    return Opacity(
      opacity: off ? .5 : 1,
      child: GestureDetector(
        onTap: off ? null : tap,
        onTapDown: (_) => setState(() => down = true),
        onTapUp: (_) => setState(() => down = false),
        onTapCancel: () => setState(() => down = false),
        child: AnimatedScale(
          scale: down ? .94 : 1,
          duration: const Duration(milliseconds: 80),
          child: Container(
            width: widget.wide ? double.infinity : null,
            padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 16),
            alignment: widget.wide ? Alignment.center : null,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Colors.white24),
              gradient: LinearGradient(colors: bc.c, begin: Alignment.topCenter, end: Alignment.bottomCenter),
              boxShadow: [BoxShadow(color: bc.s, offset: const Offset(0, 4)), const BoxShadow(color: Colors.black54, blurRadius: 12, offset: Offset(0, 8))],
            ),
            // Stack keeps the button size the same while the spinner shows
            child: Stack(alignment: Alignment.center, children: [
              Opacity(opacity: busy ? 0 : 1, child: label),
              if (busy) const CoinSpin(size: 20),
            ]),
          ),
        ),
      ),
    );
  }
}

class Glass extends StatelessWidget {
  final Widget child; final EdgeInsets pad; final Color? border;
  const Glass({super.key, required this.child, this.pad = const EdgeInsets.all(14), this.border});
  @override
  Widget build(BuildContext c) => Container(
        margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        padding: pad,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: border ?? Colors.white12),
          gradient: const LinearGradient(colors: [Color(0x14FFFFFF), Color(0x05FFFFFF)], begin: Alignment.topLeft, end: Alignment.bottomRight),
          boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 16, offset: Offset(0, 8))],
        ),
        child: child,
      );
}

/// Gold/green hero card
class Hero3 extends StatefulWidget {
  final List<Widget> kids;
  const Hero3(this.kids, {super.key});
  @override
  State<Hero3> createState() => _Hero3State();
}

class _Hero3State extends State<Hero3> with SingleTickerProviderStateMixin {
  late final AnimationController a = AnimationController(vsync: this, duration: const Duration(seconds: 3))..repeat();
  @override
  void dispose() { a.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext c) => Stack(children: [
        SizedBox(width: double.infinity, child: Container(
        margin: const EdgeInsets.fromLTRB(12, 10, 12, 6), padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(26),
          gradient: const LinearGradient(colors: [Color(0xFFF9D776), Color(0xFFE0A516), Color(0xFF6FCF6A)], begin: Alignment.topLeft, end: Alignment.bottomRight),
          boxShadow: const [BoxShadow(color: Color(0x33F5C542), blurRadius: 30, offset: Offset(0, 14))],
        ),
        child: DefaultTextStyle(style: const TextStyle(color: Color(0xFF1A1200), fontWeight: FontWeight.w700), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: widget.kids)),
      )),
        Positioned.fill(
          child: IgnorePointer(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(26),
                child: AnimatedBuilder(
                  animation: a,
                  builder: (_, __) => FractionalTranslation(
                    translation: Offset(a.value * 3 - 1.5, 0),
                    child: const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(colors: [Color(0x00FFFFFF), Color(0x55FFFFFF), Color(0x00FFFFFF)], stops: [.35, .5, .65]))),
                  ),
                ),
              ),
            ),
          ),
        ),
      ]);
}

Widget iconBadge(String e, Color c, {double s = 38}) => Container(
      width: s, height: s, alignment: Alignment.center,
      decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(12), boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 6, offset: Offset(0, 3))]),
      child: Text(e, style: TextStyle(fontSize: s * .5)),
    );

Widget h(String t) => Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(t, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)));
Widget mu(String t) => Text(t, style: const TextStyle(color: Colors.white54, fontSize: 12.5));

/// Rebuilds every second (cooldown timers)
class Every extends StatefulWidget {
  final Widget Function(BuildContext) b;
  const Every(this.b, {super.key});
  @override
  State<Every> createState() => _EveryState();
}
class _EveryState extends State<Every> {
  Timer? t;
  @override
  void initState() { super.initState(); t = Timer.periodic(const Duration(seconds: 1), (_) { if (mounted) setState(() {}); }); }
  @override
  void dispose() { t?.cancel(); super.dispose(); }
  @override
  Widget build(BuildContext c) => widget.b(c);
}

const _polCash = '''No ads
• This app shows no advertising, so no ad is ever tied to a reward.

Cash-out
• A minimum payout applies. Fees and processing times are shown before you submit.
• Payouts can be delayed, limited or refused for fraud checks or where the law requires.
• Earnings are not guaranteed.''';
const _polRewards = '''Rewards, not money
• DB coins are in-app reward points. They cannot be exchanged for cash, gift cards, cryptocurrency or goods.
• Spend DB coins only inside the app (Rewards Shop). Leaderboard prizes are in-app DB coins.

Rewarded ads (Google AdMob)
• Ads are optional. Each rewarded ad starts only after you tap "Yes, watch ad".
• Before every ad we tell you what to do and what you get (e.g. "Watch 10 ads to receive 1 Extra Play pass") and show your progress (3/10).
• You can close any ad. Clicking ads is never required and never rewarded.
• Ad rewards are in-app items only and are verified by the server.''';
const _polCommon = '''Accounts & data
• 18+ only. Not directed to children under 13 (COPPA).
• Fake accounts, bots, emulators and repeated accounts from one device are banned (automatic IP restriction).
• We collect only the data needed to run the app and prevent fraud; we do not sell it.
• You may request access to or deletion of your account and data by contacting support (California and other US residents included).

Not affiliated with or endorsed by Google. This summary is not legal advice.''';
const kSite = 'https://dbearn.com';
const _polAds = 'Ads: this app shows Google AdMob ads. Rewarded ads are optional. Never click ads to earn and never ask others to. AdMob may use your device advertising ID.\n\n'
    'Data and deletion: see $kSite/privacy.html. You can delete your account in Profile > Delete my account.';
String policyFor(bool cash) => '${cash ? _polCash : _polRewards}\n\n$_polCommon\n\n$_polAds';

/// "Cash-out coming soon" bar (text + on/off are edited by the admin in settings/app -> soon)
Widget soonBar(Map<String, dynamic> s) {
  final o = (s['soon'] as Map?) ?? {};
  if (!on(o['on']) || '${o['text'] ?? ''}'.isEmpty) return const SizedBox.shrink();
  return Container(
    width: double.infinity, padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 12),
    decoration: const BoxDecoration(gradient: LinearGradient(colors: [Color(0xFFFDE047), Color(0xFFF59E0B), Color(0xFF22C55E)])),
    child: Text('${o['text']}', textAlign: TextAlign.center, style: const TextStyle(color: Color(0xFF1A1200), fontWeight: FontWeight.w800, fontSize: 13)),
  );
}

/// Live clock of the user's country (from the phone country code) + live IP
const tzMap = <String, List<dynamic>>{'+92': ['PK', 'PKT', 5.0], '+91': ['IN', 'IST', 5.5], '+971': ['AE', 'GST', 4.0], '+966': ['SA', 'AST', 3.0], '+44': ['GB', 'UK', 0.0], '+1': ['US', 'ET', -5.0]};
Widget statusBar(String cc, String ip) => Every((c) {
      final z = tzMap[cc] ?? ['', 'UTC', 0.0];
      final t = DateTime.now().toUtc().add(Duration(minutes: ((z[2] as double) * 60).round()));
      String two(int v) => v.toString().padLeft(2, '0');
      final flag = (z[0] as String).isEmpty ? '🌍' : String.fromCharCodes((z[0] as String).codeUnits.map((x) => x + 127397));
      return Padding(padding: const EdgeInsets.fromLTRB(12, 6, 12, 0), child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        Chip(label: Text('$flag ${z[1]} ${two(t.hour)}:${two(t.minute)}:${two(t.second)}', style: const TextStyle(color: gold, fontWeight: FontWeight.w700))),
        Chip(label: Text('🌐 IP $ip', style: const TextStyle(color: gold, fontWeight: FontWeight.w700))),
      ]));
    });

/// Firebase config for the WEB build (values come from --dart-define in the GitHub workflow). Android uses google-services.json instead.
FirebaseOptions? get webOptions => kIsWeb
    ? const FirebaseOptions(
        apiKey: String.fromEnvironment('FB_API_KEY'), appId: String.fromEnvironment('FB_APP_ID'),
        messagingSenderId: String.fromEnvironment('FB_SENDER_ID'), projectId: String.fromEnvironment('FB_PROJECT_ID'),
        authDomain: String.fromEnvironment('FB_AUTH_DOMAIN'), storageBucket: String.fromEnvironment('FB_STORAGE_BUCKET'))
    : null;

/// Keeps pages phone-width / readable on big PC screens
class NarrowBox extends StatelessWidget {
  final Widget child; final double w;
  const NarrowBox(this.child, {super.key, this.w = 480});
  @override
  Widget build(BuildContext c) => ColoredBox(color: const Color(0xFF0A0A0A), child: Center(child: ConstrainedBox(constraints: BoxConstraints(maxWidth: w), child: child)));
}

/// flag, name, dial code
const kCountries = <List<String>>[
  ['🇵🇰', 'Pakistan', '+92'],
  ['🇮🇳', 'India', '+91'],
  ['🇧🇩', 'Bangladesh', '+880'],
  ['🇦🇫', 'Afghanistan', '+93'],
  ['🇱🇰', 'Sri Lanka', '+94'],
  ['🇳🇵', 'Nepal', '+977'],
  ['🇦🇪', 'UAE', '+971'],
  ['🇸🇦', 'Saudi Arabia', '+966'],
  ['🇶🇦', 'Qatar', '+974'],
  ['🇴🇲', 'Oman', '+968'],
  ['🇰🇼', 'Kuwait', '+965'],
  ['🇹🇷', 'Turkey', '+90'],
  ['🇲🇾', 'Malaysia', '+60'],
  ['🇮🇩', 'Indonesia', '+62'],
  ['🇬🇧', 'United Kingdom', '+44'],
  ['🇺🇸', 'United States', '+1'],
  ['🇨🇦', 'Canada', '+1'],
  ['🇦🇺', 'Australia', '+61'],
  ['🇩🇪', 'Germany', '+49'],
  ['🇿🇦', 'South Africa', '+27'],
];

/// Swinging pickaxe (mining animation)
class Swing extends StatefulWidget {
  const Swing({super.key, this.emoji = '⛏️', this.size = 34});
  final String emoji;
  final double size;
  @override
  State<Swing> createState() => _SwingState();
}
class _SwingState extends State<Swing> with SingleTickerProviderStateMixin {
  late final AnimationController a = AnimationController(vsync: this, duration: const Duration(milliseconds: 550))..repeat(reverse: true);
  @override
  void dispose() { a.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext c) => RotationTransition(
        turns: Tween(begin: .07, end: -.15).animate(CurvedAnimation(parent: a, curve: Curves.easeInOut)),
        alignment: Alignment.bottomRight,
        child: Text(widget.emoji, style: TextStyle(fontSize: widget.size)),
      );
}

/// admin ads settings, refreshed by the home screen
Map adCfg = {};

/// entrance animation
class Rise extends StatelessWidget {
  const Rise(this.child, {super.key, this.ms = 500});
  final Widget child;
  final int ms;
  @override
  Widget build(BuildContext c) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1), duration: Duration(milliseconds: ms), curve: Curves.easeOutBack,
        child: child,
        builder: (_, v, w) => Opacity(opacity: v.clamp(0, 1).toDouble(), child: Transform.translate(offset: Offset(0, 30 * (1 - v)), child: w)),
      );
}

/// DB EARN logo: blue DB coin (drawn, no asset needed).
class LogoMark extends StatelessWidget {
  const LogoMark({super.key, this.size = 90});
  final double size;
  @override
  Widget build(BuildContext c) => Container(
        width: size, height: size, padding: EdgeInsets.all(size * .053),
        decoration: const BoxDecoration(color: Color(0xFF064CA8), shape: BoxShape.circle, boxShadow: [BoxShadow(color: Color(0x660873E4), blurRadius: 24)]),
        child: Container(
          padding: EdgeInsets.all(size * .064),
          decoration: const BoxDecoration(color: Color(0xFF0873E4), shape: BoxShape.circle),
          child: Container(
            alignment: Alignment.center,
            decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: const Color(0xFF33AEFC), width: size * .032)),
            child: Text('DB', textScaler: TextScaler.noScaling, style: TextStyle(color: Colors.white, fontSize: size * .38, height: 1, fontWeight: FontWeight.w900, decoration: TextDecoration.none)),
          ),
        ),
      );
}

/// flipping coin used while the server works
class CoinSpin extends StatefulWidget {
  const CoinSpin({super.key, this.size = 40});
  final double size;
  @override
  State<CoinSpin> createState() => _CoinSpinState();
}

class _CoinSpinState extends State<CoinSpin> with SingleTickerProviderStateMixin {
  late final AnimationController a = AnimationController(vsync: this, duration: const Duration(milliseconds: 800))..repeat();
  @override
  void dispose() { a.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext c) => SizedBox(
        width: widget.size, height: widget.size,
        child: AnimatedBuilder(
          animation: a,
          builder: (_, child) => Transform(alignment: Alignment.center, transform: Matrix4.identity()..setEntry(3, 2, .002)..rotateY(a.value * 6.2832), child: child),
          child: FittedBox(child: const Text('🪙')),
        ),
      );
}

/// win banner: pops in and throws coins
class WinPop extends StatefulWidget {
  const WinPop(this.text, {super.key});
  final String text;
  @override
  State<WinPop> createState() => _WinPopState();
}

class _WinPopState extends State<WinPop> {
  @override
  void initState() {
    super.initState();
    if (widget.text.contains('+')) {
      WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted) coinBurst(context); });
    }
  }
  @override
  Widget build(BuildContext c) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1), duration: const Duration(milliseconds: 900), curve: Curves.elasticOut,
        builder: (_, v, child) => Transform.scale(scale: v, child: child),
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 10), padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 12),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(30), gradient: const LinearGradient(colors: [Color(0xFFFDE047), Color(0xFF22C55E)]), boxShadow: const [BoxShadow(color: Color(0x99F5C542), blurRadius: 28)]),
          child: Text(widget.text, style: const TextStyle(color: Color(0xFF1A1200), fontSize: 24, fontWeight: FontWeight.w900)),
        ),
      );
}
