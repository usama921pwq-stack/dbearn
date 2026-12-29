import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import 'core.dart';
import 'ads.dart';
import 'games.dart';

class UserShell extends StatefulWidget {
  final Ctx x;
  const UserShell({super.key, required this.x});
  @override
  State<UserShell> createState() => _UserShellState();
}
class _UserShellState extends State<UserShell> {
  int i = 0;
  String ip = '…';
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final r = await call(context, 'whoami');   // live IP; a restricted IP is signed out
      if (r == null || !mounted) return;
      setState(() => ip = '${r['ip']}');
      if (r['banned'] == true) await auth.signOut();
    });
  }
  @override
  Widget build(BuildContext c) {
    final x = widget.x;
    final pages = [HomeTab(x, (v) => setState(() => i = v)), EarnTab(x), RankTab(x), RefTab(x), x.cash ? WalletTab(x) : ShopTab(x), ProfileTab(x)];
    final items = [['🏠', 'Home'], ['⚡', 'Earn'], ['🏆', 'Rank'], ['🎁', 'Invite'], [x.cash ? '💳' : '🛍️', x.cash ? 'Wallet' : 'Shop'], ['👤', 'Profile']];
    final wide = MediaQuery.of(c).size.width >= 900;   // PC / laptop: side menu + centered content (website). Phone: bottom menu (web app / APK)
    adCfg = (x.s['ads'] as Map?) ?? {};
    final slot = const {0: 'home', 1: 'earn', 2: 'rank', 4: 'shop'}[i];
    final content = Column(children: [soonBar(x.s), statusBar('${x.u['cc'] ?? ''}', ip), Expanded(child: KeyedSubtree(key: ValueKey(i), child: Rise(pages[i], ms: 350))), if (slot != null) AdBanner(slot, key: ValueKey(slot)), if (kIsWeb) const ApkBar()]);
    return Scaffold(
      appBar: AppBar(title: Text('${x.s['name'] ?? 'DB EARN'}', style: const TextStyle(fontWeight: FontWeight.w800, color: gold)), centerTitle: true),
      body: wide
          ? Row(children: [
              NavigationRail(selectedIndex: i, onDestinationSelected: (v) => setState(() => i = v), labelType: NavigationRailLabelType.all, destinations: items.map((e) => NavigationRailDestination(icon: Text(e[0], style: const TextStyle(fontSize: 22)), label: Text(e[1]))).toList()),
              const VerticalDivider(width: 1),
              Expanded(child: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 760), child: content))),
            ])
          : content,
      bottomNavigationBar: wide ? null : NavigationBar(selectedIndex: i, onDestinationSelected: (v) => setState(() => i = v), destinations: items.map((e) => NavigationDestination(icon: Text(e[0], style: const TextStyle(fontSize: 22)), label: e[1])).toList()),
    );
  }
}

/// Website / web-app only: "Install Android app (APK)" strip at the bottom
class ApkBar extends StatelessWidget {
  const ApkBar({super.key});
  @override
  Widget build(BuildContext c) => StreamBuilder(
        stream: db.doc('settings/app').snapshots(),
        builder: (c, snap) {
          final show = snap.data?.data()?['apkOn'] != false; // switched by the admin
          return Container(
            width: double.infinity, color: const Color(0xFF111111), padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 12),
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: show
                ? [const Text('📲 Android app', style: TextStyle(fontWeight: FontWeight.w700)), const SizedBox(width: 12), Btn('Install APK', () => downloadApk(c), wide: false, bc: BC.green)]
                : [const Flexible(child: Text('📲 Get the Android app: Coming soon', textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.w700)))]),
          );
        },
      );
}

// ======================= HOME =======================
class HomeTab extends StatelessWidget {
  final Ctx x; final void Function(int) go;
  const HomeTab(this.x, this.go, {super.key});
  @override
  Widget build(BuildContext c) {
    final s = x.s, feat = (s['feat'] as Map?) ?? {}, ann = (s['announce'] as Map?) ?? {};
    final games = lst(s['tiles']).where((t) => on(t['on']) && t['k'] != 'Ad').toList();
    final done = games.where((t) => x.left(t['custom'] == true ? 'c_${t['k']}' : '${t['k']}'.toLowerCase()) > 0).length;
    final rows = <List<String>>[['mining', '⛏️', 'Mining'], ['spin', '🎡', 'Spin Wheel'], ['catcher', '🪙', 'Coin Catcher'], ['chest', '🎁', 'Mystery Chest'], ['scratch', '🎫', 'Scratch Card'], ['referral', '🤝', 'Referral Bonuses'], ['checkin', '📅', 'Daily Check-in'], ['bonus', '🏆', 'Daily Bonus'], ['promo', '🎟️', 'Promo']];
    final sum = x.earn.values.fold<int>(0, (a, b) => a + n0(b));
    return ListView(children: [
      if (on(ann['on']) && '${ann['text'] ?? ''}'.isNotEmpty) Glass(border: const Color(0x66F5C542), child: Text('📢 ${ann['text']}', style: const TextStyle(fontWeight: FontWeight.w700))),
      Hero3([
        Wrap(spacing: 8, children: [Chip(label: Text('💎 ${x.tier['n']} · ${x.mult.toStringAsFixed(1)}x')), if (x.cash) const Chip(label: Text('🟢 USD LIVE'))]),
        const SizedBox(height: 8), const Text('Total DB Coin Balance'),
        Text('${x.bal} DB', style: const TextStyle(fontSize: 36, fontWeight: FontWeight.w900)),
        Text(x.cash ? '≈ ${x.usd(x.bal)} · 1 USDT = ${x.rate} DB' : 'In-app reward coins'),
      ]),
      if (x.u['refBy'] != null && x.u['refOk'] != true) Glass(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [const Text('🤝 Help your inviter', style: TextStyle(fontWeight: FontWeight.w800)), Chip(label: Text('${n0(x.u['actDays'])}/${n0(x.s['refDays']) == 0 ? 3 : n0(x.s['refDays'])} days'))]),
        LinearProgressIndicator(value: (n0(x.u['actDays']) / (n0(x.s['refDays']) == 0 ? 3 : n0(x.s['refDays']))).clamp(0, 1).toDouble(), color: green, backgroundColor: Colors.white12),
        const SizedBox(height: 6), mu('Finish all daily tasks on ${n0(x.s['refDays']) == 0 ? 3 : n0(x.s['refDays'])} different days (any days, not in a row) so the friend who invited you earns a bonus.'),
      ])),
      Padding(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6), child: Row(children: [
        Expanded(child: Btn(x.cash ? '💸 Cashout' : '🛍️ Shop', () => go(4))), const SizedBox(width: 8),
        Expanded(child: Btn('⚡ Earn', () => go(1), bc: BC.green)), const SizedBox(width: 8),
        Expanded(child: Btn('🎁 Invite', () => go(3), bc: BC.purple)),
      ])),
      Glass(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [Text('Tasks $done/${games.length} done', style: const TextStyle(fontWeight: FontWeight.w800)), mu('$sum DB earned')]),
        const SizedBox(height: 6), LinearProgressIndicator(value: games.isEmpty ? 0 : done / games.length, color: green, backgroundColor: Colors.white12, minHeight: 6),
        if (!x.cash) Padding(padding: const EdgeInsets.only(top: 8), child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [mu('🎟️ Extra Play passes'), Text('${x.pass}', style: const TextStyle(fontWeight: FontWeight.w800))])),
      ])),
      if (on(feat['recent'])) Glass(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        h('🕘 Recent Activity'),
        StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: db.collection('users/${x.uid}/activity').orderBy('t', descending: true).limit(5).snapshots(),
          builder: (c, s) {
            final d = s.data?.docs ?? [];
            if (d.isEmpty) return mu('No activity yet. Start earning!');
            return Column(children: d.map((e) => ListTile(dense: true, contentPadding: EdgeInsets.zero, leading: iconBadge('＋', const Color(0xFF16A34A), s: 30), title: Text(srcNames[e['s']] ?? '${e['s']}'), trailing: Text('${n0(e['n']) > 0 ? '+' : ''}${e['n']} DB', style: const TextStyle(fontWeight: FontWeight.w800)))).toList());
          },
        ),
      ])),
      if (on(feat['breakdown'])) Glass(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        h('Earnings Breakdown'),
        ...rows.map((r) => ListTile(dense: true, contentPadding: EdgeInsets.zero, leading: iconBadge(r[1], const Color(0xFF334155), s: 30), title: Text(r[2]), trailing: Text('${n0(x.earn[r[0]])} DB', style: const TextStyle(fontWeight: FontWeight.w800)))),
      ])),
    ]);
  }
}

// ======================= EARN =======================
class EarnTab extends StatefulWidget {
  final Ctx x;
  const EarnTab(this.x, {super.key});
  @override
  State<EarnTab> createState() => _EarnState();
}
class _EarnState extends State<EarnTab> {
  final promo = TextEditingController();
  static const cols = {'Spin': [Color(0xFF7E22CE), Color(0xFFC026D3)], 'Scratch': [Color(0xFF15803D), Color(0xFF22C55E)], 'Chest': [Color(0xFFBE185D), Color(0xFFF43F5E)], 'Catcher': [Color(0xFF1D4ED8), Color(0xFF38BDF8)], 'Ad': [Color(0xFFB45309), Color(0xFFF59E0B)]};

  Future<void> claim(String kind, [String? id]) async {
    final r = await call(context, 'claim', {'kind': kind, if (id != null) 'id': id});
    if (r != null) snack(context, '+${r['n']} DB');
  }

  @override
  Widget build(BuildContext c) => Every((c) {
        final x = widget.x, s = x.s, feat = (s['feat'] as Map?) ?? {};
        final sk = ((s['streak'] as List?) ?? [50]).map(n0).toList();
        final td = DateTime.now().toUtc().toIso8601String().substring(0, 10), yd = DateTime.now().toUtc().subtract(const Duration(days: 1)).toIso8601String().substring(0, 10);
        final today = x.u['stkDay'] == td, st = (today || x.u['stkDay'] == yd) ? n0(x.u['stk']) : 0, len = sk.length, doneN = today ? ((st - 1) % len + 1) : (st % len);
        final m = x.left('mining');
        final tiles = lst(s['tiles']).where((t) => on(t['on']) && !((x.cash || (x.s['ads'] as Map?)?['rewardOn'] == false) && t['k'] == 'Ad')).toList();
        return ListView(children: [
          if (on(feat['checkin'])) Glass(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [h('📅 Daily Check-in'), Chip(label: Text('🔥 $st day streak'))]),
            Row(children: [for (var i = 0; i < len; i++) Expanded(child: Container(margin: const EdgeInsets.all(2), padding: const EdgeInsets.symmetric(vertical: 6), decoration: BoxDecoration(borderRadius: BorderRadius.circular(10), color: i < doneN ? const Color(0xFF16A34A) : Colors.white10, border: Border.all(color: i == doneN && !today ? gold : Colors.white12)), child: Column(children: [Text('D${i + 1}', style: const TextStyle(fontSize: 10)), Text(i < doneN ? '✓' : '${sk[i]}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12))])))]),
            const SizedBox(height: 8),
            Btn(today ? '✅ Checked in · come back tomorrow' : '🎁 Claim Day ${doneN + 1}: ${sk[doneN % len]} DB', today ? null : () => claim('checkin'), bc: today ? BC.grey : BC.green),
          ])),
          Glass(child: Row(children: [
            Container(width: 64, height: 64, alignment: Alignment.center, decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: const Color(0xFFC58F0A), width: 5), gradient: const RadialGradient(colors: [Color(0xFFFFF3B0), gold, Color(0xFF9A7208)])), child: const Text('DB', style: TextStyle(fontWeight: FontWeight.w900, color: Color(0xFF6B4E00)))),
            const SizedBox(width: 12),
            const Swing(), const SizedBox(width: 10),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [const Text('Daily Mining', style: TextStyle(fontWeight: FontWeight.w800)), mu(m > 0 ? '⏳ ${fmt(m)}' : '✅ Ready')])),
            Btn(m > 0 ? 'Locked' : 'Collect ${(n0(s['mine']) * x.mult).round()} DB', m > 0 ? null : () => claim('mining'), wide: false, bc: m > 0 ? BC.grey : BC.gold),
          ])),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: GridView.extent(maxCrossAxisExtent: 240, padding: EdgeInsets.zero, shrinkWrap: true, physics: const NeverScrollableScrollPhysics(), mainAxisSpacing: 8, crossAxisSpacing: 8, childAspectRatio: 1.15, children: tiles.map((t) {
              final k = '${t['k']}', custom = t['custom'] == true, key = custom ? 'c_$k' : k.toLowerCase();
              final left = k == 'Ad' ? x.left('ad') : x.left(key), locked = left > 0;
              final cs = cols[k] ?? const [Color(0xFF0EA5E9), Color(0xFF6366F1)];
              return GestureDetector(
                onTap: () {
                  if (k == 'Ad' && !adsSupported) { snack(c, 'Rewarded ads Android app mein chalti hain. APK install karein.'); return; }
                  if (k == 'Ad') return locked ? snack(c, 'Ads open in ${fmt(left)}') : adsDialog(c, x);
                  if (locked && x.pass == 0) return snack(c, '${t['n']} opens in ${fmt(left)} · or watch ads for an Extra Play pass');
                  custom ? claim('custom', k) : openGame(c, k, x);
                },
                child: Container(
                  decoration: BoxDecoration(borderRadius: BorderRadius.circular(18), gradient: LinearGradient(colors: cs, begin: Alignment.topLeft, end: Alignment.bottomRight), boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 14, offset: Offset(0, 8))]),
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Container(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2), decoration: BoxDecoration(color: locked ? Colors.black87 : const Color(0xFF16A34A), borderRadius: BorderRadius.circular(10)), child: Text(locked ? '⏳ ${fmt(left)}' : '✅ Ready', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800))),
                    const SizedBox(height: 6), Text('${t['ic']}', style: const TextStyle(fontSize: 38)),
                    Text(k == 'Ad' ? '${t['n']} ${n0(x.u['adN'])}/${n0(s['adSess']) == 0 ? 10 : n0(s['adSess'])}' : '${t['n']}', style: const TextStyle(fontWeight: FontWeight.w800)),
                  ]),
                ),
              );
            }).toList()),
          ),
          Glass(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            h('🎟️ Promo Code'),
            TextField(controller: promo, decoration: const InputDecoration(hintText: 'Enter code')), const SizedBox(height: 8),
            Btn('✅ Redeem', () async { final r = await call(context, 'redeemPromo', {'code': promo.text}); if (r != null) snack(context, '+${r['n']} DB'); }, bc: BC.blue),
            const SizedBox(height: 8),
            Btn('💬 Get Promo Code From Our WhatsApp Channel', () => openLink(context, s['channel'] ?? s['wa']), bc: BC.green),
          ])),
        ]);
      });
}

// ======================= RANK =======================
class RankTab extends StatelessWidget {
  final Ctx x;
  const RankTab(this.x, {super.key});
  @override
  Widget build(BuildContext c) {
    final pool = ((x.s[x.cash ? 'pool' : 'poolDB'] as List?) ?? (x.cash ? [100, 60, 40] : [5000, 3000, 2000])).map(n0).toList();
    const meds = ['🥇', '🥈', '🥉'];
    const hs = [110.0, 84.0, 62.0];
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: db.collection('leaderboard').orderBy('refs', descending: true).limit(20).snapshots(),
      builder: (c, s) {
        final l = s.data?.docs ?? [];
        final mine = l.indexWhere((d) => d.id == x.uid);
        Widget pod(int i) => i >= l.length ? const Spacer() : Expanded(child: Column(children: [
              if (i == 0) const Text('👑', style: TextStyle(fontSize: 28)),
              CircleAvatar(radius: 24, backgroundColor: gold, child: Text('${l[i]['name']}'.isEmpty ? '?' : '${l[i]['name']}'[0], style: const TextStyle(color: Colors.black, fontWeight: FontWeight.w900))),
              Text('${l[i]['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)), mu('${l[i]['refs']} refs'),
              Container(height: hs[i], margin: const EdgeInsets.only(top: 6), alignment: Alignment.topCenter, padding: const EdgeInsets.only(top: 8), decoration: BoxDecoration(borderRadius: const BorderRadius.vertical(top: Radius.circular(12)), gradient: LinearGradient(colors: i == 0 ? const [Color(0xFFFDE68A), Color(0xFF7A5600)] : i == 1 ? const [Color(0xFFF3F4F6), Color(0xFF4B5563)] : const [Color(0xFFFED7AA), Color(0xFF6B2E0C)], begin: Alignment.topCenter, end: Alignment.bottomCenter)), child: Text('${meds[i]}\n${x.prize(i < pool.length ? pool[i] : 0)}', textAlign: TextAlign.center, style: const TextStyle(color: Color(0xFF2A1C00), fontWeight: FontWeight.w900))),
            ]));
        return ListView(children: [
          Rise(Hero3([const Text('🏆 Referral Championship'), Text('${x.prize(pool.fold<int>(0, (a, b) => a + b))} Prize Pool', style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w900))]), ms: 450),
          Container(margin: const EdgeInsets.all(12), padding: const EdgeInsets.fromLTRB(8, 16, 8, 0), decoration: BoxDecoration(borderRadius: BorderRadius.circular(26), border: Border.all(color: const Color(0x33F5C542)), gradient: const LinearGradient(colors: [Color(0xFF14110A), Color(0xFF0B0B0B)], begin: Alignment.topCenter, end: Alignment.bottomCenter)), child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [pod(1), pod(0), pod(2)])),
          Rise(Glass(border: const Color(0x66F5C542), child: Row(children: [iconBadge('📈', green), const SizedBox(width: 12), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [const Text('Your Live Rank', style: TextStyle(fontWeight: FontWeight.w800)), mu('${x.refs} referrals')])), Text(mine < 0 ? '—' : '#${mine + 1}', style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w900, color: gold))])), ms: 650),
          Rise(Glass(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [h('Full Live Standings'), ...List.generate(l.length, (i) => ListTile(dense: true, contentPadding: EdgeInsets.zero, tileColor: l[i].id == x.uid ? const Color(0x22F5C542) : null, leading: CircleAvatar(radius: 14, backgroundColor: i < 3 ? gold : Colors.white24, child: Text('${i + 1}', style: TextStyle(color: i < 3 ? Colors.black : Colors.white, fontSize: 12, fontWeight: FontWeight.w900))), title: Text('${l[i]['name']}'), trailing: Text('${l[i]['refs']}', style: const TextStyle(fontWeight: FontWeight.w800))))])), ms: 850),
        ]);
      },
    );
  }
}

// ======================= REFERRALS =======================
class RefTab extends StatelessWidget {
  final Ctx x;
  const RefTab(this.x, {super.key});
  @override
  Widget build(BuildContext c) {
    final T = lst(x.s['tiers'])..sort((a, b) => n0(a['r']).compareTo(n0(b['r']))), M = lst(x.s['mile'])..sort((a, b) => n0(a['r']).compareTo(n0(b['r'])));
    final ix = T.indexWhere((t) => t['n'] == x.tier['n']), nx = ix >= 0 && ix + 1 < T.length ? T[ix + 1] : null;
    final code = '${x.u['code']}', link = '$appLink?ref=$code';
    return ListView(children: [
      Hero3([
        Text('Your Level · ${x.refs} invites'), Text('💎 ${x.tier['n']}', style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w900)), Text('${x.mult.toStringAsFixed(1)}x mining multiplier'),
        if (nx != null) ...[const SizedBox(height: 8), LinearProgressIndicator(value: (x.refs / (n0(nx['r']) == 0 ? 1 : n0(nx['r']))).clamp(0, 1).toDouble(), color: const Color(0xFF1A1200), backgroundColor: Colors.black26), Text('${(n0(nx['r']) - x.refs).clamp(0, 9999)} more invites to ${nx['n']}', style: const TextStyle(fontSize: 12))] else const Text('🏆 Max level reached'),
      ]),
      Glass(border: const Color(0x99F5C542), child: Column(children: [
        mu('Your Referral Code'), Text(code, style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w900, letterSpacing: 6, color: gold)),
        Container(margin: const EdgeInsets.symmetric(vertical: 8), padding: const EdgeInsets.all(8), decoration: BoxDecoration(color: Colors.black45, borderRadius: BorderRadius.circular(12)), child: Text('🔗 ${x.s['name']} · Invite Link\n$link', textAlign: TextAlign.center, style: const TextStyle(fontSize: 12))),
        Row(children: [
          Expanded(child: Btn('📋 Code', () { Clipboard.setData(ClipboardData(text: code)); snack(c, 'Copied ✅'); }, bc: BC.blue)), const SizedBox(width: 8),
          Expanded(child: Btn('🔗 Link', () { Clipboard.setData(ClipboardData(text: link)); snack(c, 'Link copied ✅'); }, bc: BC.green)), const SizedBox(width: 8),
          Expanded(child: Btn('📤 Share', () => Share.share('Join ${x.s['name']} with my code $code $link'), bc: BC.purple)),
        ]),
        const SizedBox(height: 6), mu('Earn ${x.s['refBonus']} DB when a friend joins with your code AND completes all daily tasks on ${n0(x.s['refDays']) == 0 ? 3 : n0(x.s['refDays'])} different days (not necessarily in a row).'),
      ])),
      Glass(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [h('🪜 Level Ladder'), ...T.map((t) => ListTile(dense: true, contentPadding: EdgeInsets.zero, leading: iconBadge(x.refs >= n0(t['r']) ? '✅' : '🔒', const Color(0xFF334155)), title: Text('${t['n']}', style: const TextStyle(fontWeight: FontWeight.w800)), subtitle: mu('${t['r']} invites'), trailing: Text('${t['m']}x', style: const TextStyle(fontWeight: FontWeight.w800))))])),
      Glass(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [h('🎯 Milestones'), ...M.map((m) => ListTile(dense: true, contentPadding: EdgeInsets.zero, leading: iconBadge(x.refs >= n0(m['r']) ? '✅' : '🎯', const Color(0xFF334155)), title: Text('${m['r']} Invites'), trailing: Text('${m['d']} DB', style: const TextStyle(fontWeight: FontWeight.w800))))])),
      Glass(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        h('👥 Invited friends (${x.refs} qualified)'),
        StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: db.collection('referrals/${x.uid}/friends').snapshots(),
          builder: (c, s) {
            final d = s.data?.docs ?? [], need = n0(x.s['refDays']) == 0 ? 3 : n0(x.s['refDays']);
            if (d.isEmpty) return mu('No invited friends yet');
            return Column(children: d.map((f) => ListTile(dense: true, contentPadding: EdgeInsets.zero, leading: iconBadge(f['ok'] == true ? '✅' : '👤', f['ok'] == true ? const Color(0xFF16A34A) : const Color(0xFF14B8A6)), title: Text('${f['name']}'), subtitle: LinearProgressIndicator(value: (n0(f['days']) / need).clamp(0, 1).toDouble(), color: green, backgroundColor: Colors.white12), trailing: Text(f['ok'] == true ? 'Bonus paid' : '${n0(f['days'])}/$need days', style: const TextStyle(fontWeight: FontWeight.w800)))).toList());
          },
        ),
      ])),
    ]);
  }
}

// ======================= WALLET =======================
class WalletTab extends StatefulWidget {
  final Ctx x;
  const WalletTab(this.x, {super.key});
  @override
  State<WalletTab> createState() => _WalletState();
}
class _WalletState extends State<WalletTab> {
  String? method, bank;
  final nm = TextEditingController(), acc = TextEditingController(), amt = TextEditingController();
  @override
  Widget build(BuildContext c) {
    final x = widget.x, pk = lst(x.u['cc'] == '+92' ? x.s['pk'] : x.s['ot']), banks = lst(x.s['banks']);
    if (method == null || !pk.any((p) => p['n'] == method)) method = pk.isEmpty ? null : '${pk.first['n']}';
    final isBank = (method ?? '').toLowerCase().contains('bank') && x.u['cc'] == '+92', ok = x.bal >= x.minPay;
    return ListView(children: [
      Hero3([
        const Text('Available'), Text('${x.bal} DB', style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w900)), Text('≈ ${x.usd(x.bal)}'),
        const SizedBox(height: 10), LinearProgressIndicator(value: (x.bal / (x.minPay == 0 ? 1 : x.minPay)).clamp(0, 1).toDouble(), color: const Color(0xFF1A1200), backgroundColor: Colors.black26),
        Text('🎯 Minimum payout ${x.minPay} DB (≈ ${x.usd(x.minPay)}) · ${ok ? '✅ You can cash out' : 'Need ${x.minPay - x.bal} more DB'}', style: const TextStyle(fontSize: 12)),
      ]),
      Glass(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        h('💸 Wallet Cashout'),
        Wrap(spacing: 8, children: pk.map((p) => ChoiceChip(label: Text('${p['ic']} ${p['n']}'), selected: method == p['n'], onSelected: (_) => setState(() => method = '${p['n']}'))).toList()),
        const SizedBox(height: 8),
        if (isBank) DropdownButtonFormField<String>(value: bank, hint: const Text('🏦 Select your bank'), isExpanded: true, items: banks.map((b) => DropdownMenuItem(value: '${b['n']}', child: Text('${b['n']}'))).toList(), onChanged: (v) => setState(() => bank = v)),
        const SizedBox(height: 8), TextField(controller: nm, decoration: const InputDecoration(hintText: '👤 Account Holder Full Name')),
        const SizedBox(height: 8), TextField(controller: acc, decoration: const InputDecoration(hintText: '🔢 Account Number')),
        const SizedBox(height: 8), TextField(controller: amt, keyboardType: TextInputType.number, decoration: const InputDecoration(hintText: '💰 Amount (DB)')),
        const SizedBox(height: 10),
        Btn('🚀 Submit Request', () async {
          if (isBank && bank == null) return snack(c, 'Select your bank');
          final r = await call(c, 'requestWithdraw', {'method': method, 'bank': bank ?? '', 'name': nm.text, 'acc': acc.text, 'amt': int.tryParse(amt.text) ?? 0});
          if (r != null) { snack(c, '✅ Request sent to Admin'); amt.clear(); }
        }, bc: ok ? BC.gold : BC.grey),
        mu('${x.s['fee'] ?? ''}'),
      ])),
      Glass(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        h('🧾 My Requests'),
        StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: db.collection('withdrawals').where('uid', isEqualTo: x.uid).snapshots(),
          builder: (c, s) {
            final d = (s.data?.docs ?? [])..sort((a, b) => n0(b['at']).compareTo(n0(a['at'])));
            if (d.isEmpty) return mu('None');
            const ic = {'Approved': ['#16', '✅'], 'Rejected': ['#e1', '❌'], 'Hold': ['#ea', '⏸'], 'Pending': ['#3b', '⏳']};
            return Column(children: d.map((w) => ListTile(dense: true, contentPadding: EdgeInsets.zero, leading: iconBadge(ic[w['status']]?[1] ?? '⏳', const Color(0xFF334155)), title: Text('${w['method']}${'${w['bank']}'.isEmpty ? '' : ' – ${w['bank']}'}'), subtitle: mu('${w['status']}'), trailing: Text('${w['amt']} DB', style: const TextStyle(fontWeight: FontWeight.w800)))).toList());
          },
        ),
      ])),
    ]);
  }
}

// ======================= PROFILE =======================
class ProfileTab extends StatefulWidget {
  final Ctx x;
  const ProfileTab(this.x, {super.key});
  @override
  State<ProfileTab> createState() => _ProfileState();
}
class _ProfileState extends State<ProfileTab> {
  final np = TextEditingController(), q = TextEditingController();
  @override
  Widget build(BuildContext c) {
    final x = widget.x, prefs = (x.u['prefs'] as Map?) ?? {};
    final badges = [['⛏️', 'First Miner', n0(x.earn['mining']) > 0], ['🎡', 'Spin Master', n0(x.earn['spin']) > 0], ['🤝', 'Referral Scout', x.refs > 0], [x.cash ? '🏦' : '🛍️', x.cash ? 'Vault Cashout' : 'Shopper', x.cash ? x.u['cashed'] == true : n0(x.u['bought']) > 0]];
    Widget sw(String k, String t, String e, Color col, bool def) => ListTile(contentPadding: EdgeInsets.zero, leading: iconBadge(e, col), title: Text(t), trailing: Switch(value: prefs[k] ?? def, onChanged: (v) => db.doc('users/${x.uid}').update({'prefs.$k': v})));
    return ListView(children: [
      Hero3([const Center(child: CircleAvatar(radius: 34, backgroundColor: Colors.black87, child: Text('👤', style: TextStyle(fontSize: 32)))), const SizedBox(height: 8), Text('${x.u['name']}', style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w900)), Text('${x.u['email'] ?? ''} · ${x.u['phone']}'), const SizedBox(height: 6), Text('💎 ${x.tier['n']} · ${x.mult}x${x.u['title'] != null ? ' · ${x.u['title']}' : ''}')]),
      Row(children: [for (final e in [['🪙', '${x.bal}', 'Coins'], ['🤝', '${x.refs}', 'Referrals'], ['🔥', '${n0(x.u['stk'])}', 'Streak']]) Expanded(child: Glass(child: Column(children: [Text(e[0], style: const TextStyle(fontSize: 22)), Text(e[1], style: const TextStyle(fontWeight: FontWeight.w900, color: gold)), mu(e[2])])))]),
      Glass(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [h('🏆 Achievement Badges'), Wrap(spacing: 12, runSpacing: 8, children: badges.map((b) => Opacity(opacity: b[2] == true ? 1 : .4, child: Row(mainAxisSize: MainAxisSize.min, children: [iconBadge(b[2] == true ? '${b[0]}' : '🔒', const Color(0xFF334155)), const SizedBox(width: 6), mu('${b[1]}')]))).toList())])),
      Glass(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        h('🔐 Security'), TextField(controller: np, obscureText: true, decoration: const InputDecoration(hintText: 'New password')), const SizedBox(height: 8),
        Btn('🔑 Change Password', () async { try { await auth.currentUser!.updatePassword(np.text); snack(c, 'Password changed ✅'); } catch (e) { snack(c, 'Please logout and login again, then retry'); } }, bc: BC.blue),
        sw('tfa', '2FA Vault', '🛡️', const Color(0xFF7E22CE), false), sw('al1', 'Instant Payout Alerts', '⚡', const Color(0xFF16A34A), true), sw('al2', 'Bonus Alerts', '🔔', const Color(0xFFEA580C), true),
      ])),
      Glass(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        h('💬 Support'), TextField(controller: q, maxLines: 3, decoration: const InputDecoration(hintText: 'Write your query')), const SizedBox(height: 8),
        Btn('📨 Send Query', () async { if (q.text.trim().isEmpty) return; final r = await call(c, 'sendSupport', {'q': q.text.trim()}); if (r != null) { q.clear(); snack(c, 'Query sent'); } }, bc: BC.blue),
        const SizedBox(height: 8),
        if ('${x.u['title'] ?? ''} ${x.tier['n']}'.contains('VIP')) ...[
          Btn('👑 24/7 WhatsApp Support', () => openLink(c, x.s['wa']), bc: BC.green), mu('${x.s['supNo'] ?? ''}'),
        ] else
          mu('🔒 WhatsApp Support is for VIP members. Send your query above.'),
        StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: db.collection('support').where('uid', isEqualTo: x.uid).snapshots(),
          builder: (c, s) => Column(children: ([...?s.data?.docs]..sort((a, b) => ((b.data()['at'] ?? 0) as num).compareTo((a.data()['at'] ?? 0) as num))).map((d) => ListTile(dense: true, contentPadding: EdgeInsets.zero, title: Text('${d['q']}'), subtitle: mu('🕒 ${fmtTime(d.data()['at'])}\n${d.data()['reply'] != null ? '💬 ${d['reply']}' : '⏳ Waiting for reply'}'))).toList()),
        ),
      ])),
      Glass(child: Column(children: [
        ListTile(leading: iconBadge('❓', const Color(0xFF0EA5E9)), title: const Text('Help & FAQ'), trailing: const Icon(Icons.chevron_right), onTap: () => showDialog(context: c, builder: (_) => AlertDialog(title: const Text('❓ Help & FAQ'), content: SingleChildScrollView(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: lst(x.s['faq']).map((f) => Padding(padding: const EdgeInsets.only(bottom: 10), child: Text('${f['q']}\n${f['a']}'))).toList()))))),
        ListTile(leading: iconBadge('📋', const Color(0xFF0EA5E9)), title: const Text('Privacy & Policies'), trailing: const Icon(Icons.chevron_right), onTap: () => showDialog(context: c, builder: (_) => AlertDialog(content: SingleChildScrollView(child: Text(policyFor(x.cash)))))),
        ListTile(leading: iconBadge('⭐', const Color(0xFFEAB308)), title: const Text('Rate 5 Stars'), onTap: () => snack(c, 'Thanks for 5 stars! ⭐⭐⭐⭐⭐')),
        ListTile(leading: iconBadge('🌐', const Color(0xFF0EA5E9)), title: const Text('Privacy Policy (web)'), onTap: () => openLink(c, '$kSite/privacy.html')),
        ListTile(leading: iconBadge('🗑', const Color(0xFF7F1D1D)), title: const Text('Delete my account'), onTap: () => showDialog(context: c, builder: (dc) => AlertDialog(
          title: const Text('Delete account?'),
          content: const Text('Your profile, coins, history and support messages will be permanently deleted.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dc), child: const Text('Cancel')),
            TextButton(onPressed: () async { Navigator.pop(dc); final r = await call(c, 'deleteAccount'); if (r != null) await auth.signOut(); }, child: const Text('Delete', style: TextStyle(color: Colors.redAccent))),
          ],
        ))),
        ListTile(leading: iconBadge('🚪', const Color(0xFFE11D48)), title: const Text('Logout'), onTap: auth.signOut),
      ])),
    ]);
  }
}

// ======================= SHOP (rewards mode: DB coins are spent on in-app items only) =======================
class ShopTab extends StatelessWidget {
  final Ctx x;
  const ShopTab(this.x, {super.key});
  @override
  Widget build(BuildContext c) {
    final items = lst(x.s['shop']);
    return ListView(children: [
      Hero3([const Text('Your DB coins'), Text('${x.bal} DB', style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w900)), const Text('In-app reward coins')]),
      Glass(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        h('🛍️ Rewards Shop'),
        if (items.isEmpty) mu('Shop is empty'),
        ...List.generate(items.length, (i) {
          final it = items[i], can = x.bal >= n0(it['cost']);
          return ListTile(contentPadding: EdgeInsets.zero, leading: iconBadge('${it['ic'] ?? '✨'}', const Color(0xFF7E22CE)), title: Text('${it['n']}', style: const TextStyle(fontWeight: FontWeight.w800)), subtitle: mu(it['type'] == 'pass' ? 'Instantly unlocks all games, ads and mining' : 'Profile title ${it['val']}'), trailing: Btn('${it['cost']} DB', () async { final r = await call(c, 'buyItem', {'i': i}); if (r != null) snack(c, '✅ Bought ${it['n']}'); }, wide: false, bc: can ? BC.green : BC.grey));
        }),
      ])),
      Glass(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [h('🎟️ Extra Play passes: ${x.pass}'), mu('Buying an Extra Play Pass here removes every 24h timer at once. Passes earned from ads replay one game.')])),
    ]);
  }
}

void openLink(BuildContext c, Object? link) {
  final uri = Uri.tryParse('${link ?? ''}');
  if (uri == null || uri.scheme != 'https') return snack(c, 'Link not set yet');
  launchUrl(uri, mode: LaunchMode.externalApplication);
}

/// Admin's APK link; falls back to the APK built with the website.
Future<void> downloadApk(BuildContext c) async {
  final link = '${(await db.doc('settings/app').get()).data()?['apk'] ?? ''}';
  if (link.startsWith('https://')) {
    await launchUrl(Uri.parse(link), mode: LaunchMode.externalApplication);
  } else {
    await launchUrl(Uri.base.resolve('../downloads/db-rewards.apk'), webOnlyWindowName: '_self');
  }
}
