// All coin / timer / payout logic lives HERE (server side) so users cannot cheat from the app.
const { onCall, onRequest, HttpsError } = require('firebase-functions/v2/https');
const { setGlobalOptions } = require('firebase-functions/v2');
const admin = require('firebase-admin');
const crypto = require('crypto');
admin.initializeApp();
setGlobalOptions({ region: 'asia-south1' });   // Mumbai: same region as the Firestore database (change both together)
const db = admin.firestore(), FV = admin.firestore.FieldValue;
const DAY = 864e5, rnd = (a, b) => Math.floor(a + Math.random() * (b - a + 1));
const NOPASS = ['mining', 'ad'];
const on = (v) => v === true || v === 1;
const ipKey = (ip) => String(ip || 'unknown').replace(/[^0-9a-zA-Z]/g, '_');
const reqIp = (req) => (req.rawRequest && req.rawRequest.ip) || '';

// ADS-ONLY BUILD: cash-out is locked OFF here. Later, set CASH_ENABLED = true (and then remove ALL ads: Google forbids both together).
const CASH_ENABLED = false;
const cfgOf = async () => { const d = (await db.doc('settings/app').get()).data() || {}; if (!CASH_ENABLED) d.mode = 'rewards'; return d; };
const isAdmin = (r) => !!(r.auth && r.auth.token.admin === true);
const tierMul = (cf, refs) => { const t = [...(cf.tiers || [])].sort((a, b) => a.r - b.r).filter(x => refs >= x.r).pop(); return t ? +t.m || 1 : 1; };
const cdLeft = (u, k) => Math.max(0, DAY - (Date.now() - ((u.cdt || {})[k] || 0)));
const day = (off = 0) => new Date(Date.now() - off * DAY).toISOString().slice(0, 10);

// run fn(t, ref, u, cf, patch) inside a transaction for the signed-in user
async function run(req, fn) {
  if (!req.auth) throw new HttpsError('unauthenticated', 'Login required');
  const cf = await cfgOf();
  if (cf.maint && !isAdmin(req)) throw new HttpsError('unavailable', 'App in Maintenance');
  const ref = db.doc('users/' + req.auth.uid);
  return db.runTransaction(async (t) => {
    const s = await t.get(ref);
    if (!s.exists) throw new HttpsError('not-found', 'No profile');
    const u = s.data();
    if (u.susp) throw new HttpsError('permission-denied', 'Account suspended');
    const rsnap = u.refBy && !u.refOk ? await t.get(db.doc('users/' + u.refBy)) : null;   // all reads first
    const patch = {};
    const out = await fn(t, ref, u, cf, patch);
    const src = patch._src; delete patch._src;
    if (src) trackDay(t, ref, u, cf, patch, src, rsnap);
    if (Object.keys(patch).length) t.update(ref, patch);
    return out || { ok: true };
  });
}
// A referral counts only after the invited friend completes ALL daily tasks on N different days (not necessarily in a row).
const required = (cf) => ['mining'].concat((cf.tiles || []).filter((x) => on(x.on) && !x.custom && x.k !== 'Ad').map((x) => String(x.k).toLowerCase()));
function trackDay(t, ref, u, cf, patch, src, rsnap) {
  const td = day(); let dl = u.dl && u.dl.d === td ? u.dl : { d: td, s: [] };
  if (!dl.s.includes(src)) dl = { d: td, s: [...dl.s, src] };
  patch.dl = dl;
  if (u.lastAct === td || !required(cf).every((k) => dl.s.includes(k))) return;
  const n = (u.actDays || 0) + 1; patch.lastAct = td; patch.actDays = n;
  if (!u.refBy || u.refOk) return;
  const fr = db.doc('referrals/' + u.refBy + '/friends/' + ref.id), need = +cf.refDays || 3;
  if (n >= need && rsnap && rsnap.exists) {
    patch.refOk = true; t.set(fr, { name: u.name, days: n, ok: true }, { merge: true });
    const r = rsnap.data(), refs = (r.refs || 0) + 1, ms = r.ms || []; let add = +cf.refBonus || 0;
    (cf.mile || []).forEach((m) => { if (refs >= m.r && !ms.includes(m.r)) { ms.push(m.r); add += +m.d || 0; } });
    const cdt = { ...(r.cdt || {}) }; ['spin', 'scratch', 'chest', 'catcher'].forEach((k) => delete cdt[k]);
    t.update(rsnap.ref, { refs, ms, cdt, bal: FV.increment(add), 'earn.referral': FV.increment(add) });
    t.set(rsnap.ref.collection('activity').doc(), { s: 'referral', n: add, t: Date.now() });
    t.update(db.doc('leaderboard/' + rsnap.id), { refs });
  } else t.set(fr, { name: u.name, days: n, ok: false }, { merge: true });
}
const credit = (t, ref, patch, src, n) => {
  patch._src = src; patch.bal = FV.increment(n); patch['earn.' + src] = FV.increment(n);
  t.set(ref.collection('activity').doc(), { s: src, n, t: Date.now() });
};
// one play per 24h per key; an Extra Play pass lets the user play once more
const useCd = (u, patch, k) => {
  if (cdLeft(u, k) > 0) {
    if ((u.pass || 0) > 0 && !NOPASS.includes(k)) patch.pass = FV.increment(-1);
    else throw new HttpsError('failed-precondition', 'Opens in ' + Math.ceil(cdLeft(u, k) / 36e5) + 'h');
  }
  patch['cdt.' + k] = Date.now();
};

// ---- sign-up bonus, referral code, referral rewards ----
async function banIp(ip, k) {
  await db.doc('ipbans/' + k).set({ ip, at: Date.now() });
  const q = await db.collection('users').where('ip', '==', ip).get(), b = db.batch();
  q.docs.forEach((x) => b.update(x.ref, { susp: true })); await b.commit();
}
exports.onboard = onCall(async (req) => {
  if (!req.auth) throw new HttpsError('unauthenticated', 'Login required');
  const cf = await cfgOf(); if (cf.maint) throw new HttpsError('unavailable', 'App in Maintenance');
  const uid = req.auth.uid, ref = db.doc('users/' + uid);
  if ((await ref.get()).exists) return { ok: true };
  const d = req.data || {}, ip = reqIp(req), k = ipKey(ip);
  // automatic IP restriction: max N accounts per IP; every extra attempt = 1 warning; M warnings = IP banned + all its accounts suspended
  if ((await db.doc('ipbans/' + k).get()).exists) throw new HttpsError('permission-denied', 'This device/IP is restricted. Contact support.');
  const max = +cf.ipMax || 2, limit = +cf.ipStrikes || 10;
  if (ip && (await db.collection('users').where('ip', '==', ip).count().get()).data().count >= max) {
    const sr = db.doc('ipstrikes/' + k); await sr.set({ ip, n: FV.increment(1), at: Date.now() }, { merge: true });
    const n = (await sr.get()).data().n;
    if (n >= limit) { await banIp(ip, k); throw new HttpsError('permission-denied', 'IP restricted: too many accounts. All accounts from this device are suspended.'); }
    throw new HttpsError('resource-exhausted', 'Too many accounts from this device (warning ' + n + '/' + limit + ')');
  }
  let code; for (let i = 0; i < 8; i++) { const c = 'DB' + rnd(1000, 99999); if (!(await db.doc('codes/' + c).get()).exists) { code = c; break; } }
  if (!code) throw new HttpsError('internal', 'Try again');
  const name = String(d.name || '').slice(0, 60);
  await db.runTransaction(async (t) => {
    const rc = d.ref ? await t.get(db.doc('codes/' + String(d.ref).trim().toUpperCase())) : null;
    const rid = rc && rc.exists && rc.data().uid !== uid ? rc.data().uid : null;
    t.set(ref, { name, email: String(d.email || ''), phone: String(d.cc || '') + String(d.phone || ''), cc: String(d.cc || ''), bal: +cf.bonus || 0, refs: 0, code, susp: false, cdt: {}, earn: {}, stk: 0, pass: 0, adN: 0, bought: 0, actDays: 0, refBy: rid, refOk: false, ip, createdAt: Date.now(), prefs: { al1: true, al2: true, tfa: false } });
    t.set(db.doc('codes/' + code), { uid }); t.set(db.doc('leaderboard/' + uid), { name, refs: 0 });
    if (rid) t.set(db.doc('referrals/' + rid + '/friends/' + uid), { name, days: 0, ok: false });   // bonus is paid later, after the friend is active N days
  });
  return { ok: true };
});
exports.whoami = onCall(async (req) => {
  const ip = reqIp(req), banned = (await db.doc('ipbans/' + ipKey(ip)).get()).exists;
  if (banned && req.auth && !isAdmin(req)) await db.doc('users/' + req.auth.uid).update({ susp: true }).catch(() => {});
  return { ip, banned };
});

// ---- mining / daily check-in / all-games bonus / custom tasks ----
exports.claim = onCall((req) => run(req, async (t, ref, u, cf, p) => {
  const kind = (req.data || {}).kind;
  if (kind === 'mining') { useCd(u, p, 'mining'); const n = Math.round((+cf.mine || 0) * tierMul(cf, u.refs || 0)); credit(t, ref, p, 'mining', n); return { n }; }
  if (kind === 'checkin') {
    if (u.stkDay === day()) throw new HttpsError('failed-precondition', 'Already checked in today');
    const st = (u.stkDay === day(1) ? (u.stk || 0) : 0) + 1, sk = cf.streak || [50];
    const n = +sk[(st - 1) % sk.length] || 0; p.stk = st; p.stkDay = day(); credit(t, ref, p, 'checkin', n); return { n };
  }
  if (kind === 'allbonus') {
    const games = (cf.tiles || []).filter((x) => x.on && x.k !== 'Ad' && !x.custom);
    if (u.abDay === day() || !games.length || !games.every((g) => cdLeft(u, g.k.toLowerCase()) > 0)) throw new HttpsError('failed-precondition', 'Play all games first');
    p.abDay = day(); credit(t, ref, p, 'bonus', +cf.allBonus || 0); return { n: +cf.allBonus || 0 };
  }
  if (kind === 'custom') {
    const tile = (cf.tiles || []).find((x) => x.custom && x.on && x.k === req.data.id);
    if (!tile) throw new HttpsError('not-found', 'Task not found');
    useCd(u, p, 'c_' + tile.k); credit(t, ref, p, 'custom', +tile.rw || 0); return { n: +tile.rw || 0 };
  }
  throw new HttpsError('invalid-argument', 'Unknown claim');
}));

// ---- games: the PRIZE is decided here, never by the app ----
exports.play = onCall((req) => run(req, async (t, ref, u, cf, p) => {
  const g = (req.data || {}).game;
  if (g === 'spin') {
    const a = +cf.spinMin || 10, b = +cf.spinMax || 100, prizes = [0, 1, 2, 3, 4, 5, 6, 7].map((i) => Math.round(a + (b - a) * i / 7));
    const idx = rnd(0, 7); useCd(u, p, 'spin'); credit(t, ref, p, 'spin', prizes[idx]); return { idx, prize: prizes[idx] };
  }
  if (g === 'scratch') { const n = rnd(1, +cf.scratchMax || 80); useCd(u, p, 'scratch'); credit(t, ref, p, 'scratch', n); return { prize: n }; }
  if (g === 'chest') { const n = rnd(+cf.chestMin || 50, +cf.chestMax || 500); useCd(u, p, 'chest'); credit(t, ref, p, 'chest', n); return { prize: n }; }
  if (g === 'catcher') { const sc = Math.max(0, Math.min(60, Math.floor(+req.data.score || 0))), n = sc * (+cf.catchPer || 5); useCd(u, p, 'catcher'); credit(t, ref, p, 'catcher', n); return { prize: n }; }
  throw new HttpsError('invalid-argument', 'Unknown game');
}));

exports.redeemPromo = onCall((req) => run(req, async (t, ref, u, cf, p) => {
  const pr = (await t.get(db.doc('admin/promo'))).data() || {}, code = String((req.data || {}).code || '').trim();
  if (!pr.code || code !== pr.code) throw new HttpsError('not-found', 'Invalid code');
  if ((u.used || []).includes(code)) throw new HttpsError('already-exists', 'Already used');
  p.used = FV.arrayUnion(code); credit(t, ref, p, 'promo', +pr.coins || 0); return { n: +pr.coins || 0 };
}));

exports.buyItem = onCall((req) => run(req, async (t, ref, u, cf, p) => {
  if (cf.mode === 'cash') throw new HttpsError('failed-precondition', 'Shop is not available');
  const it = (cf.shop || [])[Math.floor(+(req.data || {}).i)]; if (!it) throw new HttpsError('not-found', 'No such item');
  const cost = Math.floor(+it.cost) || 0; if ((u.bal || 0) < cost) throw new HttpsError('failed-precondition', 'Not enough DB');
  p.bal = FV.increment(-cost); p.bought = FV.increment(1);
  if (it.type === 'pass') p.pass = FV.increment(Math.floor(+it.val) || 1); else p.title = String(it.val || it.n).slice(0, 30);
  t.set(ref.collection('activity').doc(), { s: 'shop', n: -cost, t: Date.now() });
}));

exports.requestWithdraw = onCall((req) => run(req, async (t, ref, u, cf, p) => {
  if (cf.mode !== 'cash') throw new HttpsError('failed-precondition', 'Cash-out is not available');
  const d = req.data || {}, amt = Math.floor(+d.amt || 0), min = +cf.minPayout || 0;
  if (!d.name || !d.acc || !d.method) throw new HttpsError('invalid-argument', 'Fill all fields');
  if (amt < min) throw new HttpsError('failed-precondition', 'Minimum payout is ' + min + ' DB');
  if (amt > (u.bal || 0)) throw new HttpsError('failed-precondition', 'Insufficient balance');
  p.bal = FV.increment(-amt);
  t.set(db.collection('withdrawals').doc(), { uid: req.auth.uid, name: String(d.name).slice(0, 80), acc: String(d.acc).slice(0, 60), method: String(d.method), bank: String(d.bank || ''), amt, status: 'Pending', at: Date.now() });
}));

// ---- rewarded ads: AdMob calls THIS url (server-side verification) after each fully watched ad ----
let keys = null;
const gkeys = async () => { if (!keys || Date.now() - keys.t > DAY) { const r = await fetch('https://www.gstatic.com/admob/reward/verifier-keys.json'); keys = { t: Date.now(), k: (await r.json()).keys }; } return keys.k; };
exports.admobSSV = onRequest(async (req, res) => {
  try {
    const qs = req.originalUrl.slice(req.originalUrl.indexOf('?') + 1), i = qs.indexOf('&signature=');
    const q = new URLSearchParams(qs), key = (await gkeys()).find((k) => String(k.keyId) === q.get('key_id'));
    if (i < 0 || !key || !crypto.verify('sha256', Buffer.from(qs.slice(0, i)), key.pem, Buffer.from(q.get('signature'), 'base64url'))) return res.status(400).send('bad signature');
    const uid = q.get('user_id'), tx = q.get('transaction_id');
    await db.runTransaction(async (t) => {
      const dup = db.doc('adtx/' + tx), ref = db.doc('users/' + uid);
      const [d, s, c] = await Promise.all([t.get(dup), t.get(ref), t.get(db.doc('settings/app'))]);
      if (d.exists || !s.exists || (CASH_ENABLED && (c.data() || {}).mode === 'cash')) return; const u = s.data(), sess = +(c.data() || {}).adSess || 10;
      t.set(dup, { at: Date.now() }); if (u.susp || cdLeft(u, 'ad') > 0) return;
      const n = (u.adN || 0) + 1;
      if (n >= sess) t.update(ref, { adN: 0, 'cdt.ad': Date.now(), pass: FV.increment(1) }); else t.update(ref, { adN: n });
    });
    res.send('ok');
  } catch (e) { res.status(500).send('error'); }
});

// ---- admin only ----
const needAdmin = (r) => { if (!isAdmin(r)) throw new HttpsError('permission-denied', 'Admin only'); };
exports.adminDecide = onCall(async (req) => {
  needAdmin(req); const { id, status } = req.data || {};
  await db.runTransaction(async (t) => {
    const wr = db.doc('withdrawals/' + id), w = (await t.get(wr)).data(); if (!w) throw new HttpsError('not-found', 'No request');
    const ur = db.doc('users/' + w.uid);
    if (status === 'Rejected' && w.status !== 'Rejected') t.update(ur, { bal: FV.increment(w.amt) });   // refund
    if (status === 'Approved') t.update(ur, { cashed: true });
    t.update(wr, { status });
  });
  return { ok: true };
});
exports.adminIp = onCall(async (req) => {
  needAdmin(req); const { ip, action } = req.data || {}, k = ipKey(ip);
  if (action === 'unban') { await db.doc('ipbans/' + k).delete(); await db.doc('ipstrikes/' + k).delete(); }
  if (action === 'ban') await banIp(ip, k);
  return { ok: true };
});
exports.adminUser = onCall(async (req) => {
  needAdmin(req); const { uid, action, delta } = req.data || {}, ref = db.doc('users/' + uid);
  if (action === 'coins') { const n = Math.floor(+delta || 0); await ref.update({ bal: FV.increment(n) }); await ref.collection('activity').add({ s: 'custom', n, t: Date.now() }); }
  if (action === 'suspend') { const u = (await ref.get()).data(); await ref.update({ susp: !u.susp }); }
  if (action === 'reset') await ref.update({ cdt: {}, adN: 0 });
  if (action === 'delete') { await ref.delete(); await db.doc('leaderboard/' + uid).delete(); await admin.auth().deleteUser(uid).catch(() => {}); }
  return { ok: true };
});

// ---- login by phone / password reset by phone OTP ----
exports.emailForPhone = onCall(async (req) => {
  const q = await db.collection('users').where('phone', '==', String((req.data || {}).phone || '')).limit(1).get();
  if (q.empty) throw new HttpsError('not-found', 'Wrong phone or password');
  return { email: (await admin.auth().getUser(q.docs[0].id)).email };
});
// caller signed in with Firebase Phone Auth (OTP) on a temporary app instance -> set new password for the profile with that phone
exports.phoneReset = onCall(async (req) => {
  const phone = req.auth && req.auth.token.phone_number, pw = String((req.data || {}).password || '');
  if (!phone) throw new HttpsError('unauthenticated', 'Verify your phone first'); if (pw.length < 6) throw new HttpsError('invalid-argument', 'Password too short');
  const q = await db.collection('users').where('phone', '==', phone).limit(1).get();
  if (!q.empty) await admin.auth().updateUser(q.docs[0].id, { password: pw });
  await admin.auth().deleteUser(req.auth.uid).catch(() => {});
  return { ok: true };
});
