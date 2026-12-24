// node scripts/set-admin.js admin@example.com   (the account must already exist: sign it up once in the app)
const admin = require('../functions/node_modules/firebase-admin'); admin.initializeApp();
(async () => { const u = await admin.auth().getUserByEmail(process.argv[2]); await admin.auth().setCustomUserClaims(u.uid, { admin: true }); console.log('admin set for', u.uid); })();
