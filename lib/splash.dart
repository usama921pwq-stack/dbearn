import 'dart:async';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'core.dart';

/// Intro animation when the app opens, and again right after login or sign up.
class SplashGate extends StatefulWidget {
  const SplashGate(this.child, {super.key});
  final Widget child;
  @override
  State<SplashGate> createState() => _SplashState();
}

class _SplashState extends State<SplashGate> with SingleTickerProviderStateMixin {
  late final AnimationController a = AnimationController(vsync: this, duration: const Duration(milliseconds: 1800));
  StreamSubscription<User?>? sub;
  bool show = true, first = true, wasIn = false;
  String line = 'Daily rewards';

  @override
  void initState() {
    super.initState();
    a.addStatusListener((s) { if (s == AnimationStatus.completed && mounted) setState(() => show = false); });
    a.forward();
    sub = auth.authStateChanges().listen((u) {
      final now = u != null;
      if (!first && now && !wasIn && mounted) {
        setState(() { line = 'Welcome! 🎉'; show = true; });
        a.forward(from: 0);
      }
      first = false;
      wasIn = now;
    });
  }

  @override
  void dispose() { sub?.cancel(); a.dispose(); super.dispose(); }

  double part(double from, double to, Curve c) => c.transform(((a.value - from) / (to - from)).clamp(0.0, 1.0).toDouble());

  @override
  Widget build(BuildContext c) => Stack(children: [
        widget.child,
        if (show)
          Positioned.fill(
            child: AnimatedBuilder(
              animation: a,
              builder: (c, _) => Opacity(
                opacity: 1 - part(.85, 1, Curves.easeIn),
                child: Material(
                  color: const Color(0xFF0A0A0A),
                  child: Stack(alignment: Alignment.center, children: [
                    // coins falling behind the logo
                    for (var i = 0; i < 12; i++)
                      Align(
                        alignment: Alignment(-0.95 + (i % 6) * 0.38, -1.3 + part(i * .03, .65 + i * .02, Curves.easeIn) * 2.7),
                        child: const Text('🪙', style: TextStyle(fontSize: 22)),
                      ),
                    Column(mainAxisSize: MainAxisSize.min, children: [
                      Transform.scale(
                        scale: part(0, .45, Curves.elasticOut),
                        child: Container(
                          width: 130, height: 130, alignment: Alignment.center,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle, color: const Color(0xFF0873E4),
                            border: Border.all(color: const Color(0xFF33AEFC), width: 6),
                            boxShadow: const [BoxShadow(color: Color(0x880873E4), blurRadius: 40)],
                          ),
                          child: const Text('DB', style: TextStyle(color: Colors.white, fontSize: 48, fontWeight: FontWeight.w900)),
                        ),
                      ),
                      const SizedBox(height: 22),
                      Opacity(
                        opacity: part(.3, .6, Curves.easeOut),
                        child: Transform.translate(
                          offset: Offset(0, 24 * (1 - part(.3, .6, Curves.easeOut))),
                          child: Column(children: [
                            const Text('DB EARN', style: TextStyle(color: gold, fontSize: 34, fontWeight: FontWeight.w900, letterSpacing: 2)),
                            const SizedBox(height: 6),
                            Text(line, style: const TextStyle(color: Colors.white70, fontSize: 15)),
                          ]),
                        ),
                      ),
                    ]),
                  ]),
                ),
              ),
            ),
          ),
      ]);
}
