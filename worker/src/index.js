import { HttpsError, verifyUser, account, accessToken } from './auth.js';
import { firestore } from './db.js';
import game from './game.js';
import money, { admobSSV } from './money.js';
import admin from './admin.js';

// Parts 2-4 register handlers here: name -> async ({ auth, data, ip, db, env }) => result
const handlers = {
  ...game,
  ...money,
  ...admin,
  ping: async ({ auth, db }) => ({ ok: true, uid: auth ? auth.uid : null, settings: (await db.doc('settings/app').get()).exists }),
};

const STATUS = {
  'invalid-argument': 400, 'failed-precondition': 400, unauthenticated: 401, 'permission-denied': 403,
  'not-found': 404, 'resource-exhausted': 429, internal: 500, unavailable: 503,
};
const cors = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'Authorization, Content-Type',
  'Access-Control-Allow-Methods': 'POST, GET, OPTIONS',
};
const reply = (body, status = 200) => Response.json(body, { status, headers: cors });

// GET /health : says which setup step is broken. Never returns any part of the key.
async function health(env) {
  const raw = env.FIREBASE_SERVICE_ACCOUNT;
  if (!raw) return { step: 'secret', problem: 'FIREBASE_SERVICE_ACCOUNT is missing' };
  let sa;
  try { sa = account(env); } catch { return { step: 'secret', problem: 'Value is not valid JSON. Paste the whole file, from { to }' }; }
  if (!sa.private_key || !sa.client_email || !sa.project_id) return { step: 'secret', problem: 'Wrong file. Use the service account key, not google-services.json' };
  try { await accessToken(env); } catch (e) { return { step: 'google login', problem: String(e.message).slice(0, 200) }; }
  try { await firestore(env).collection('users').limit(1).get(); } catch (e) { return { step: 'database', problem: String(e.message).slice(0, 300) }; }
  return { step: 'done', problem: null, project: sa.project_id };
}

export default {
  async fetch(request, env) {
    if (request.method === 'OPTIONS') return new Response(null, { headers: cors });
    if (request.method === 'GET' && new URL(request.url).pathname === '/health') return reply(await health(env));
    try {
      const url = new URL(request.url), name = url.pathname.slice(1);
      if (request.method === 'GET' && name === 'admobSSV') return await admobSSV(url, firestore(env));
      if (request.method !== 'POST' || !Object.hasOwn(handlers, name)) throw new HttpsError('not-found', 'Not found');
      const auth = await verifyUser(request, env);
      const body = await request.json().catch(() => ({}));
      const ip = request.headers.get('CF-Connecting-IP') || '';
      const result = await handlers[name]({ auth, data: (body && body.data) || {}, ip, db: firestore(env), env });
      return reply({ result });
    } catch (e) {
      const known = e instanceof HttpsError;
      if (!known) console.error(e);
      const code = known ? e.code : 'internal';
      return reply({ error: { code, message: known ? e.message : 'Server error' } }, STATUS[code] || 500);
    }
  },
};
