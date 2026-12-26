// Part 2: onboard, whoami, claim, play
import { HttpsError } from './auth.js';
import { FV } from './db.js';

const DAY = 864e5, GAMES = ['spin', 'scratch', 'chest', 'catcher'];
const CASH_ENABLED = false; // ads-only build
const rnd = (a, b) => Math.floor(a + Math.random() * (b - a + 1));
const on = (v) => v === true || v === 1;
export const ipKey = (ip) => String(ip || 'unknown').replace(/[^0-9a-zA-Z]/g, '_');
export const isAdmin = (auth) => !!(auth && auth.token.admin === true);
export const cfgOf = async (db) => {
  const d = (await db.doc('settings/app').get()).data() || {};
  if (!CASH_ENABLED) d.mode = 'rewards';
  return d;
};
const tierMul = (cf, refs) => {
  const t = [...(cf.tiers || [])].sort((a, b) => a.r - b.r).filter((x) => refs >= x.r).pop();
  return t ? +t.m || 1 : 1;
};
export const cdLeft = (u, k) => Math.max(0, DAY - (Date.now() - ((u.cdt || {})[k] || 0)));
const day = (off = 0) => new Date(Date.now() - off * DAY).toISOString().slice(0, 10);

export async function run({ auth, db }, fn) {
  if (!auth) throw new HttpsError('unauthenticated', 'Login required');
  const cf = await cfgOf(db);
  if (cf.maint && !isAdmin(auth)) throw new HttpsError('unavailable', 'App in Maintenance');
  const ref = db.doc('users/' + auth.uid);
  return db.runTransaction(async (t) => {
    const s = await t.get(ref);
    if (!s.exists) throw new HttpsError('not-found', 'No profile');
    const u = s.data();
    if (u.susp) throw new HttpsError('permission-denied', 'Account suspended');
    const rsnap = u.refBy && !u.refOk ? await t.get(db.doc('users/' + u.refBy)) : null; // reads first
    const patch = {};
    const out = await fn(t, ref, u, cf, patch);
    const src = patch._src; delete patch._src;
    if (src) trackDay(db, t, ref, u, cf, patch, src, rsnap);
    if (Object.keys(patch).length) t.update(ref, patch);
    return out || { ok: true };
  });
}

const required = (cf) => ['mining'].concat((cf.tiles || []).filter((x) => on(x.on) && !x.custom && x.k !== 'Ad').map((x) => String(x.k).toLowerCase()));

function trackDay(db, t, ref, u, cf, patch, src, rsnap) {
  const td = day();
  let dl = u.dl && u.dl.d === td ? u.dl : { d: td, s: [] };
  if (!dl.s.includes(src)) dl = { d: td, s: [...dl.s, src] };
  patch.dl = dl;
  if (u.lastAct === td || !required(cf).every((k) => dl.s.includes(k))) return;
  const n = (u.actDays || 0) + 1;
  patch.lastAct = td; patch.actDays = n;
  if (!u.refBy || u.refOk) return;
  const fr = db.doc('referrals/' + u.refBy + '/friends/' + ref.id), need = +cf.refDays || 3;
  if (n >= need && rsnap && rsnap.exists) {
    patch.refOk = true;
    t.set(fr, { name: u.name, days: n, ok: true }, { merge: true });
    const r = rsnap.data(), refs = (r.refs || 0) + 1, ms = r.ms || [];
    let add = +cf.refBonus || 0;
    (cf.mile || []).forEach((m) => { if (refs >= m.r && !ms.includes(m.r)) { ms.push(m.r); add += +m.d || 0; } });
    const cdt = { ...(r.cdt || {}) };
    GAMES.forEach((k) => delete cdt[k]); // verified referral skips game timers
    t.update(rsnap.ref, { refs, ms, cdt, bal: FV.increment(add), 'earn.referral': FV.increment(add) });
    t.set(rsnap.ref.collection('activity').doc(), { s: 'referral', n: add, t: Date.now() });
    t.update(db.doc('leaderboard/' + rsnap.id), { refs });
  } else t.set(fr, { name: u.name, days: n, ok: false }, { merge: true });
}

export const credit = (t, ref, patch, src, n) => {
  patch._src = src; patch.bal = FV.increment(n); patch['earn.' + src] = FV.increment(n);
  t.set(ref.collection('activity').doc(), { s: src, n, t: Date.now() });
};

const useCd = (u, patch, k) => {
  if (cdLeft(u, k) > 0) {
    if ((u.pass || 0) > 0 && k !== 'mining' && k !== 'ad') patch.pass = FV.increment(-1);
    else throw new HttpsError('failed-precondition', 'Opens in ' + Math.ceil(cdLeft(u, k) / 36e5) + 'h');
  }
  patch['cdt.' + k] = Date.now();
};

export async function banIp(db, ip) {
  await db.doc('ipbans/' + ipKey(ip)).set({ ip, at: Date.now() });
  const q = await db.collection('users').where('ip', '==', ip).get(), b = db.batch();
  q.docs.forEach((x) => b.update(x.ref, { susp: true }));
  await b.commit();
}

async function onboard({ auth, data, ip, db }) {
  if (!auth) throw new HttpsError('unauthenticated', 'Login required');
  const cf = await cfgOf(db);
  if (cf.maint) throw new HttpsError('unavailable', 'App in Maintenance');
  const uid = auth.uid, ref = db.doc('users/' + uid);
  if ((await ref.get()).exists) return { ok: true };
  const k = ipKey(ip);
  if ((await db.doc('ipbans/' + k).get()).exists) throw new HttpsError('permission-denied', 'This device/IP is restricted. Contact support.');
  const max = +cf.ipMax || 2, limit = +cf.ipStrikes || 10;
  if (ip && (await db.collection('users').where('ip', '==', ip).count().get()).data().count >= max) {
    const sr = db.doc('ipstrikes/' + k);
    await sr.set({ ip, n: FV.increment(1), at: Date.now() }, { merge: true });
    const n = (await sr.get()).data().n;
    if (n >= limit) { await banIp(db, ip); throw new HttpsError('permission-denied', 'IP restricted: too many accounts. All accounts from this device are suspended.'); }
    throw new HttpsError('resource-exhausted', 'Too many accounts from this device (warning ' + n + '/' + limit + ')');
  }
  let code;
  for (let i = 0; i < 8 && !code; i++) {
    const c = 'DB' + rnd(1000, 99999);
    if (!(await db.doc('codes/' + c).get()).exists) code = c;
  }
  if (!code) throw new HttpsError('internal', 'Try again');
  const name = String(data.name || '').slice(0, 60);
  const given = String(data.ref || '').trim().toUpperCase();
  await db.runTransaction(async (t) => {
    const rc = /^DB\d{1,8}$/.test(given) ? await t.get(db.doc('codes/' + given)) : null;
    const rid = rc && rc.exists && rc.data().uid !== uid ? rc.data().uid : null;
    t.set(ref, {
      name, email: String(data.email || '').slice(0, 120), phone: (String(data.cc || '') + String(data.phone || '')).slice(0, 25),
      cc: String(data.cc || '').slice(0, 5), bal: +cf.bonus || 0, refs: 0, code, susp: false, cdt: {}, earn: {}, stk: 0, pass: 0,
      adN: 0, bought: 0, actDays: 0, refBy: rid, refOk: false, ip, createdAt: Date.now(), prefs: { al1: true, al2: true, tfa: false },
    });
    t.set(db.doc('codes/' + code), { uid });
    t.set(db.doc('leaderboard/' + uid), { name, refs: 0 });
    if (rid) t.set(db.doc('referrals/' + rid + '/friends/' + uid), { name, days: 0, ok: false });
  });
  return { ok: true };
}

async function whoami({ auth, ip, db }) {
  const banned = (await db.doc('ipbans/' + ipKey(ip)).get()).exists;
  if (banned && auth && !isAdmin(auth)) await db.doc('users/' + auth.uid).update({ susp: true }).catch(() => {});
  return { ip, banned };
}

const claim = (req) => run(req, async (t, ref, u, cf, p) => {
  const kind = req.data.kind;
  const give = (src, n) => { credit(t, ref, p, src, n); return { n }; };
  if (kind === 'mining') { useCd(u, p, 'mining'); return give('mining', Math.round((+cf.mine || 0) * tierMul(cf, u.refs || 0))); }
  if (kind === 'checkin') {
    if (u.stkDay === day()) throw new HttpsError('failed-precondition', 'Already checked in today');
    const st = (u.stkDay === day(1) ? u.stk || 0 : 0) + 1, sk = cf.streak || [50];
    p.stk = st; p.stkDay = day();
    return give('checkin', +sk[(st - 1) % sk.length] || 0);
  }
  if (kind === 'allbonus') {
    const games = (cf.tiles || []).filter((x) => on(x.on) && x.k !== 'Ad' && !x.custom);
    if (u.abDay === day() || !games.length || !games.every((g) => cdLeft(u, g.k.toLowerCase()) > 0)) throw new HttpsError('failed-precondition', 'Play all games first');
    p.abDay = day();
    return give('bonus', +cf.allBonus || 0);
  }
  if (kind === 'custom') {
    const tile = (cf.tiles || []).find((x) => x.custom && on(x.on) && x.k === req.data.id);
    if (!tile) throw new HttpsError('not-found', 'Task not found');
    useCd(u, p, 'c_' + tile.k);
    return give('custom', +tile.rw || 0);
  }
  throw new HttpsError('invalid-argument', 'Unknown claim');
});

const play = (req) => run(req, async (t, ref, u, cf, p) => {
  const g = req.data.game;
  if (!GAMES.includes(g)) throw new HttpsError('invalid-argument', 'Unknown game');
  let prize, idx;
  if (g === 'spin') {
    const a = +cf.spinMin || 10, b = +cf.spinMax || 100;
    idx = rnd(0, 7); prize = Math.round(a + (b - a) * idx / 7);
  } else if (g === 'scratch') prize = rnd(1, +cf.scratchMax || 80);
  else if (g === 'chest') prize = rnd(+cf.chestMin || 50, +cf.chestMax || 500);
  else prize = Math.max(0, Math.min(60, Math.floor(+req.data.score || 0))) * (+cf.catchPer || 5);
  useCd(u, p, g);
  credit(t, ref, p, g, prize);
  return g === 'spin' ? { idx, prize } : { prize };
});

export default { onboard, whoami, claim, play };
