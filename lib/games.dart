import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'ads.dart';
import 'core.dart';

// Prizes are decided by the Cloud Function ("play"); the app only animates / shows them.
void openGame(BuildContext c, String k, Ctx x) {
  final w = {'Spin': SpinGame(x), 'Scratch': ScratchGame(), 'Chest': ChestGame(), 'Catcher': CatcherGame()}[k];
  if (w != null) showDialog(context: c, barrierDismissible: false, builder: (_) => Dialog(backgroundColor: const Color(0xFF151515), child: Padding(padding: const EdgeInsets.all(16), child: w)));
}

Widget closeBtn(BuildContext c) => Padding(padding: const EdgeInsets.only(top: 12), child: Btn('Close', () { Navigator.pop(c); showInterstitial(); }, bc: BC.grey));

// ---------------- Spin wheel ----------------
class SpinGame extends StatefulWidget {
  final Ctx x;
  const SpinGame(this.x, {super.key});
  @override
  State<SpinGame> createState() => _SpinState();
}
class _SpinState extends State<SpinGame> {
  double turns = 0; bool busy = false; String? result;
  List<int> get prizes { final a = n0(widget.x.s['spinMin']), b = n0(widget.x.s['spinMax']); return List.generate(8, (i) => (a + (b - a) * i / 7).round()); }

  Future<void> spin() async {
    setState(() => busy = true);
    final r = await call(context, 'play', {'game': 'spin'});
    if (r == null) return setState(() => busy = false);
    final idx = r['idx'] as int, angle = idx * 45 + 22.5;
    var t = turns.floorToDouble() + 6 - angle / 360;
    if (t <= turns) t += 1;
    setState(() => turns = t);
    await Future.delayed(const Duration(seconds: 4));
    if (mounted) setState(() { busy = false; result = '🎉 +${r['prize']} DB'; });
  }

  @override
  Widget build(BuildContext c) => Column(mainAxisSize: MainAxisSize.min, children: [
        h('🎡 Fortune Spin Wheel'),
        const Text('▼', style: TextStyle(fontSize: 28, color: gold)),
        AnimatedRotation(turns: turns, duration: const Duration(seconds: 4), curve: Curves.easeOutCubic, child: CustomPaint(size: const Size(240, 240), painter: WheelPainter(prizes))),
        const SizedBox(height: 12),
        if (result != null) WinPop(result!),
        Btn(result ?? (busy ? 'Spinning…' : 'SPIN'), busy ? null : spin, bc: BC.purple),
        closeBtn(c),
      ]);
}
class WheelPainter extends CustomPainter {
  final List<int> p;
  WheelPainter(this.p);
  static const cols = [Color(0xFFF5C542), Color(0xFF22C55E), Color(0xFFE11D48), Color(0xFF3B82F6), Color(0xFFA855F7), Color(0xFFF97316), Color(0xFF14B8A6), Color(0xFFEAB308)];
  @override
  void paint(Canvas cv, Size s) {
    final r = s.width / 2, ctr = Offset(r, r);
    for (var i = 0; i < 8; i++) {
      cv.drawArc(Rect.fromCircle(center: ctr, radius: r), -pi / 2 + i * pi / 4, pi / 4, true, Paint()..color = cols[i]);
      final a = -pi / 2 + i * pi / 4 + pi / 8, tp = TextPainter(text: TextSpan(text: '${p[i]}', style: const TextStyle(color: Colors.black, fontWeight: FontWeight.w800)), textDirection: TextDirection.ltr)..layout();
      tp.paint(cv, ctr + Offset(cos(a), sin(a)) * (r * .72) - Offset(tp.width / 2, tp.height / 2));
    }
    cv.drawCircle(ctr, r, Paint()..style = PaintingStyle.stroke..strokeWidth = 6..color = gold);
  }
  @override
  bool shouldRepaint(_) => false;
}

// ---------------- Scratch card ----------------
class ScratchGame extends StatefulWidget {
  const ScratchGame({super.key});
  @override
  State<ScratchGame> createState() => _ScratchState();
}
class _ScratchState extends State<ScratchGame> {
  int? prize; final pts = <Offset?>[]; final cells = <int>{}; bool shown = false, loading = true;
  @override
  void initState() { super.initState(); load(); }
  Future<void> load() async {
    final r = await call(context, 'play', {'game': 'scratch'});
    if (r == null) { if (mounted) Navigator.pop(context); return; }
    if (mounted) setState(() { prize = r['prize'] as int; loading = false; });
  }
  @override
  Widget build(BuildContext c) => Column(mainAxisSize: MainAxisSize.min, children: [
        h('🎫 Lucky Scratch Card'),
        if (loading) const Padding(padding: EdgeInsets.all(30), child: CoinSpin(size: 60)) else SizedBox(width: 260, height: 130, child: ClipRRect(borderRadius: BorderRadius.circular(14), child: Stack(children: [
          Container(color: const Color(0xFF0F0F0F), alignment: Alignment.center, child: Text('🪙 $prize DB', style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w900, color: gold))),
          if (!shown) GestureDetector(
            onPanUpdate: (d) { setState(() { pts.add(d.localPosition); cells.add((d.localPosition.dx ~/ 26) * 10 + d.localPosition.dy ~/ 26); if (cells.length > 22) shown = true; }); },
            onPanEnd: (_) => pts.add(null),
            child: CustomPaint(size: const Size(260, 130), painter: CoverPainter(pts)),
          ),
        ]))),
        if (shown) WinPop('🎉 +$prize DB') else mu('Scratch with your finger'),
        closeBtn(c),
      ]);
}
class CoverPainter extends CustomPainter {
  final List<Offset?> pts;
  CoverPainter(this.pts);
  @override
  void paint(Canvas cv, Size s) {
    cv.saveLayer(Offset.zero & s, Paint());
    cv.drawRect(Offset.zero & s, Paint()..shader = const LinearGradient(colors: [gold, green]).createShader(Offset.zero & s));
    final tp = TextPainter(text: const TextSpan(text: 'SCRATCH HERE', style: TextStyle(color: Colors.black, fontWeight: FontWeight.w800, fontSize: 20)), textDirection: TextDirection.ltr)..layout();
    tp.paint(cv, Offset((s.width - tp.width) / 2, (s.height - tp.height) / 2));
    final p = Paint()..blendMode = BlendMode.clear..strokeWidth = 36..strokeCap = StrokeCap.round..style = PaintingStyle.stroke;
    for (var i = 0; i < pts.length - 1; i++) { if (pts[i] != null && pts[i + 1] != null) cv.drawLine(pts[i]!, pts[i + 1]!, p); }
    cv.restore();
  }
  @override
  bool shouldRepaint(_) => true;
}

// ---------------- Mystery chest ----------------
class ChestGame extends StatefulWidget {
  const ChestGame({super.key});
  @override
  State<ChestGame> createState() => _ChestState();
}
class _ChestState extends State<ChestGame> {
  int? opened, prize; bool busy = false;
  Future<void> pick(int i) async {
    if (busy || opened != null) return;
    setState(() => busy = true);
    final r = await call(context, 'play', {'game': 'chest'});
    if (r == null) return setState(() => busy = false);
    setState(() { opened = i; prize = r['prize'] as int; });
  }
  @override
  Widget build(BuildContext c) => Column(mainAxisSize: MainAxisSize.min, children: [
        h('🎁 Mystery Chest'), mu('Pick one chest'), const SizedBox(height: 12),
        Row(children: List.generate(3, (i) => Expanded(child: GestureDetector(onTap: () => pick(i), child: Container(margin: const EdgeInsets.all(4), padding: const EdgeInsets.symmetric(vertical: 18), alignment: Alignment.center, decoration: BoxDecoration(color: opened == i ? const Color(0xFF2A2208) : const Color(0xFF222222), borderRadius: BorderRadius.circular(16), boxShadow: const [BoxShadow(color: Colors.black, blurRadius: 10, offset: Offset(0, 6))]), child: Text(opened == i ? '💎\n$prize' : '🎁', textAlign: TextAlign.center, style: TextStyle(fontSize: opened == i ? 18 : 44, fontWeight: FontWeight.w800)))))),
        ),
        if (prize != null) WinPop('🎉 +$prize DB') else if (busy) const CoinSpin(),
        closeBtn(c),
      ]);
}

// ---------------- Coin catcher (tap coins, avoid bombs, 15 s) ----------------
class _Item { double x, y, v; bool bomb; _Item(this.x, this.y, this.v, this.bomb); }
class CatcherGame extends StatefulWidget {
  const CatcherGame({super.key});
  @override
  State<CatcherGame> createState() => _CatcherState();
}
class _CatcherState extends State<CatcherGame> {
  final items = <_Item>[]; final rnd = Random(); Timer? tm; int score = 0, left = 15000; bool done = false; String? result;
  double bx = 145;
  @override
  void initState() {
    super.initState();
    tm = Timer.periodic(const Duration(milliseconds: 40), (_) {
      if (!mounted) return;
      setState(() {
        left -= 40;
        if (left % 480 == 0) items.add(_Item(rnd.nextDouble() * 250, -20, 2 + rnd.nextDouble() * 3, rnd.nextDouble() < .2));
        for (final i in items) { i.y += i.v; }
        items.removeWhere((i) {
          if (i.y > 270 && i.y < 310 && (i.x + 15 - bx).abs() < 38) {
            score = i.bomb ? max(0, score - 3) : score + 1;
            return true;
          }
          return i.y > 340;
        });
        if (left <= 0) finish();
      });
    });
  }
  Future<void> finish() async {
    tm?.cancel(); done = true; items.clear();
    final r = await call(context, 'play', {'game': 'catcher', 'score': score});
    if (mounted) setState(() => result = r == null ? 'Could not claim' : '🎉 +${r['prize']} DB');
  }
  @override
  void dispose() { tm?.cancel(); super.dispose(); }
  @override
  Widget build(BuildContext c) => Column(mainAxisSize: MainAxisSize.min, children: [
        h('🪙 Coin Catcher'), mu(done ? (result ?? 'Claiming…') : 'Score $score · ${(left / 1000).ceil()}s · drag the basket, avoid 💣'),
        if (done && result != null) WinPop(result!) else if (done) const CoinSpin(size: 48),
        const SizedBox(height: 8),
        GestureDetector(
          onPanDown: (d) => setState(() => bx = d.localPosition.dx.clamp(28, 262).toDouble()),
          onPanUpdate: (d) => setState(() => bx = d.localPosition.dx.clamp(28, 262).toDouble()),
          child: Container(
            width: 290, height: 340, decoration: BoxDecoration(color: const Color(0xFF0F0F0F), borderRadius: BorderRadius.circular(14)),
            child: Stack(children: [
              ...items.map((i) => Positioned(left: i.x, top: i.y, child: Text(i.bomb ? '💣' : '🪙', style: const TextStyle(fontSize: 28)))),
              Positioned(left: bx - 28, bottom: 4, child: const Text('🧺', style: TextStyle(fontSize: 46))),
            ]),
          ),
        ),
        closeBtn(c),
      ]);
}

// ---------------- Rewarded ads (AdMob). Counting + the Extra Play pass are granted by the server after Google confirms each ad (SSV). ----------------
void adsDialog(BuildContext c, Ctx x) {
  final sess = n0(x.s['adSess']) == 0 ? 10 : n0(x.s['adSess']);
  showDialog(context: c, builder: (_) => AlertDialog(
        title: Text('📺 Rewarded Ads ${n0(x.u['adN']) + 1}/$sess'),
        content: Text('Watch $sess ads in this session to receive 1 Extra Play pass (one extra game play).\n\nOptional. You can close the ad any time. No reward for clicking ads.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('No thanks')),
          TextButton(onPressed: () { Navigator.pop(c); showAd(c, x); }, child: const Text('Yes, watch ad')),
        ],
      ));
}
