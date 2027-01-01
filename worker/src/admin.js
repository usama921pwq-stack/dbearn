// Part 4: admin controls, manual password reset, phone login, support with AI reply
import { HttpsError, account, accessToken } from './auth.js';
import { FV } from './db.js';
import { isAdmin, ipKey, banIp, cfgOf } from './game.js';

const need = (auth) => { if (!isAdmin(auth)) throw new HttpsError('permission-denied', 'Admin only'); };
const idOf = (v) => {
  const s = String(v || '');
  if (!/^[\w-]{1,128}$/.test(s)) throw new HttpsError('invalid-argument', 'Bad id');
  return s;
};
const randomText = (n, abc = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789') =>
  [...crypto.getRandomValues(new Uint8Array(n))].map((b) => abc[b % abc.length]).join('');

async function authApi(env, method, body) {
  const url = `https://identitytoolkit.googleapis.com/v1/projects/${account(env).project_id}/accounts:${method}`;
  const res = await fetch(url, {
    method: 'POST',
    headers: { Authorization: 'Bearer ' + (await accessToken(env)), 'Content-Type': 'application/json' },
    body: JSON.stringify(body),
  });
  if (!res.ok) throw new Error('auth ' + method + ' ' + res.status + ' ' + (await res.text()));
  return res.json();
}

const byPhone = async (db, phone) =>
  (await db.collection('users').where('phone', '==', String(phone || '').slice(0, 25)).limit(1).get()).docs[0];

async function adminUser({ auth, data, db, env }) {
  need(auth);
  const uid = idOf(data.uid), ref = db.doc('users/' + uid);
  const a = data.action;
  if (a === 'coins') {
    const n = Math.floor(+data.delta || 0);
    await ref.update({ bal: FV.increment(n) });
    await ref.collection('activity').add({ s: 'custom', n, t: Date.now() });
  } else if (a === 'suspend') {
    const u = (await ref.get()).data();
    if (!u) throw new HttpsError('not-found', 'No user');
    await ref.update({ susp: !u.susp });
  } else if (a === 'reset') await ref.update({ cdt: {}, adN: 0 });
  else if (a === 'vip') {
    const u = (await ref.get()).data();
    if (!u) throw new HttpsError('not-found', 'No user');
    await ref.update({ title: String(u.title || '').includes('VIP') ? '' : '👑 VIP' });
  } else if (a === 'delete') {
    await authApi(env, 'delete', { localId: uid });
    await ref.delete();
    await db.doc('leaderboard/' + uid).delete();
  } else throw new HttpsError('invalid-argument', 'Unknown action');
  return { ok: true };
}

async function adminConfig({ auth, data, db }) {
  need(auth);
  const { mode, ...patch } = data; // cash mode cannot be switched on from the app
  if (!Object.keys(patch).length) throw new HttpsError('invalid-argument', 'Nothing to save');
  for (const k of ['apk', 'wa', 'channel']) {
    if (patch[k] && !/^https:\/\//.test(patch[k])) throw new HttpsError('invalid-argument', k + ' link must start with https://');
  }
  await db.doc('settings/app').set(patch, { merge: true });
  return { ok: true };
}

async function adminPromo({ auth, data, db }) {
  need(auth);
  const ref = db.doc('admin/promo');
  if (data.generate) {
    const field = data.generate === 'vip' ? 'vipCode' : 'code';
    const counter = field === 'vipCode' ? 'vipUsedCount' : 'usedCount';
    await ref.set({ [field]: (field === 'vipCode' ? 'VIP' : 'DB') + randomText(6), [counter]: 0 }, { merge: true });
  } else {
    const p = {};
    for (const k of ['code', 'vipCode']) if (k in data) p[k] = String(data[k]).trim().toUpperCase().slice(0, 30);
    for (const k of ['coins', 'vipCoins', 'maxUses', 'vipMaxUses']) if (k in data) p[k] = Math.max(0, Math.floor(+data[k] || 0));
    const old = (await ref.get()).data() || {};
    if ('code' in p && p.code !== old.code) p.usedCount = 0; // a new code starts counting again
    if ('vipCode' in p && p.vipCode !== old.vipCode) p.vipUsedCount = 0;
    await ref.set(p, { merge: true });
  }
  return (await ref.get()).data() || {};
}

async function adminIp({ auth, data, db }) {
  need(auth);
  const k = ipKey(data.ip);
  if (data.action === 'unban') { await db.doc('ipbans/' + k).delete(); await db.doc('ipstrikes/' + k).delete(); }
  else if (data.action === 'ban' && data.ip) await banIp(db, String(data.ip));
  return { ok: true };
}

async function adminDecide({ auth, data, db }) {
  need(auth);
  const status = data.status, id = idOf(data.id);
  if (!['Approved', 'Rejected', 'Hold', 'Pending'].includes(status)) throw new HttpsError('invalid-argument', 'Bad status');
  await db.runTransaction(async (t) => {
    const wr = db.doc('withdrawals/' + id), w = (await t.get(wr)).data();
    if (!w) throw new HttpsError('not-found', 'No request');
    if (w.status === 'Rejected' || w.status === 'Approved') throw new HttpsError('failed-precondition', 'Already decided');
    if (status === 'Rejected') t.update(db.doc('users/' + w.uid), { bal: FV.increment(w.amt) });
    if (status === 'Approved') t.update(db.doc('users/' + w.uid), { cashed: true });
    t.update(wr, { status });
  });
  return { ok: true };
}

// ---- login by phone, manual password reset (no OTP, no cost) ----
async function emailForPhone({ data, db, env }) {
  const u = await byPhone(db, data.phone);
  const found = u && (await authApi(env, 'lookup', { localId: [u.id] })).users;
  if (!found) throw new HttpsError('not-found', 'Wrong phone or password');
  return { email: found[0].email };
}

async function requestReset({ data, db }) {
  const email = String(data.email || '').trim().slice(0, 120);
  let u = data.phone ? await byPhone(db, data.phone) : null;
  for (const e of email ? [email.toLowerCase(), email] : []) {
    u = u || (await db.collection('users').where('email', '==', e).limit(1).get()).docs[0];
  }
  // same answer either way, so nobody can test which numbers have accounts
  if (u) await db.doc('resets/' + u.id).set({ phone: u.data().phone || '', email: u.data().email || '', name: u.data().name, at: Date.now() });
  return { ok: true };
}

async function adminResets({ auth, db }) {
  need(auth);
  const q = await db.collection('resets').limit(50).get();
  return { list: q.docs.map((d) => ({ uid: d.id, ...d.data() })) };
}

async function adminSetPassword({ auth, data, db, env }) {
  need(auth);
  const uid = idOf(data.uid), password = 'Db' + randomText(8);
  await authApi(env, 'update', { localId: uid, password, validSince: String(Math.floor(Date.now() / 1000)) });
  const u = (await db.doc('users/' + uid).get()).data() || {};
  await db.doc('resets/' + uid).delete();
  return { password, phone: u.phone || '' }; // shown once, never stored
}

// ---- support ----
async function aiReply(env, cf, q) {
  if (cf.ai === false || !env.AI) return null;
  const system = 'You are the support assistant of the DB EARN rewards app. Reply briefly in the user\'s language. ' +
    'DB coins are in-app points with no cash-out. Never promise money, coins or account changes. ' +
    'If unsure or if it needs an admin, say the team will reply. FAQ: ' + JSON.stringify(cf.faq || []);
  try {
    const out = await env.AI.run(env.AI_MODEL, {
      messages: [{ role: 'system', content: system }, { role: 'user', content: q }], max_tokens: 200,
    });
    return String(out.response || '').trim() || null;
  } catch (e) {
    console.error('ai', e); // free daily limit reached or model retired: admin replies manually
    return null;
  }
}

async function sendSupport({ auth, data, db, env }) {
  if (!auth) throw new HttpsError('unauthenticated', 'Login required');
  const q = String(data.q || '').trim().slice(0, 500);
  if (!q) throw new HttpsError('invalid-argument', 'Write your query');
  const ref = db.doc('users/' + auth.uid), today = new Date().toISOString().slice(0, 10);
  const name = await db.runTransaction(async (t) => {
    const u = (await t.get(ref)).data();
    if (!u) throw new HttpsError('not-found', 'No profile');
    const n = u.sup && u.sup.d === today ? u.sup.n : 0;
    if (n >= 5) throw new HttpsError('resource-exhausted', 'Daily query limit reached');
    t.update(ref, { sup: { d: today, n: n + 1 } });
    return u.name;
  });
  const reply = await aiReply(env, await cfgOf(db), q);
  await db.collection('support').add({ uid: auth.uid, name, q, at: Date.now(), ...(reply && { reply, ai: true }) });
  return { reply };
}

async function adminSupport({ auth, data, db }) {
  need(auth);
  const ref = db.doc('support/' + idOf(data.id));
  if (data.action === 'delete') await ref.delete();
  else await ref.update({ reply: String(data.reply || '').slice(0, 1000), ai: false });
  return { ok: true };
}

async function deleteAccount({ auth, db, env }) {
  if (!auth) throw new HttpsError('unauthenticated', 'Login required');
  if (isAdmin(auth)) throw new HttpsError('failed-precondition', 'Admin account cannot be deleted here');
  const uid = auth.uid, ref = db.doc('users/' + uid), u = (await ref.get()).data() || {};
  const b = db.batch();
  for (const c of ['users/' + uid + '/activity', 'referrals/' + uid + '/friends']) (await db.collection(c).limit(2000).get()).docs.forEach((d) => b.delete(d.ref));
  (await db.collection('support').where('uid', '==', uid).get()).docs.forEach((d) => b.delete(d.ref));
  for (const p of ['users/' + uid, 'leaderboard/' + uid, 'resets/' + uid]) b.delete(db.doc(p));
  if (u.code) b.delete(db.doc('codes/' + u.code));
  if (u.refBy) b.delete(db.doc('referrals/' + u.refBy + '/friends/' + uid));
  await b.commit();
  await authApi(env, 'delete', { localId: uid });
  return { ok: true };
}

export default {
  deleteAccount,
  adminUser, adminConfig, adminPromo, adminIp, adminDecide, adminResets, adminSetPassword, adminSupport,
  emailForPhone, requestReset, sendSupport,
};
