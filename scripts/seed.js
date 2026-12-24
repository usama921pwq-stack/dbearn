// node scripts/seed.js  -> creates settings/app and admin/promo with the same defaults as the web demo
const admin = require('../functions/node_modules/firebase-admin'); admin.initializeApp();
const banks = ['HBL (Habib Bank)','UBL (United Bank)','MCB Bank','Allied Bank','Bank Alfalah','Meezan Bank','Faysal Bank','Askari Bank','Bank Al Habib','Standard Chartered Pakistan','Habib Metropolitan Bank','National Bank of Pakistan','Soneri Bank','JS Bank','Summit Bank','Silkbank','Bank of Punjab','Bank of Khyber','Samba Bank','Sindh Bank','Dubai Islamic Bank Pakistan','Al Baraka Bank Pakistan','BankIslami','Zarai Taraqiati Bank (ZTBL)','U Microfinance Bank (U Bank)','Easypaisa Bank (Telenor Microfinance)','Mobilink Microfinance Bank (Jazz)','SadaPay','NayaPay'];
const s = { name: 'DB EARN', mode: 'rewards', refDays: 3, ipMax: 2, ipStrikes: 10, poolDB: [5000, 3000, 2000],
  soon: { on: 1, text: '💸 Cash-out systems are coming soon in your country! Cash-out will be available in your local currency. Please wait.' },
  shop: [{ic:'🎟️',n:'Extra Play Pass',cost:1500,type:'pass',val:'1'},{ic:'👑',n:'VIP Title',cost:3000,type:'title',val:'👑 VIP'},{ic:'🔥',n:'Pro Title',cost:5000,type:'title',val:'🔥 PRO'}],
  rate: 500, minPayout: 5000, bonus: 600, refBonus: 500, allBonus: 100, maint: false, mine: 250, spinMin: 10, spinMax: 100, scratchMax: 80, chestMin: 50, chestMax: 500, catchPer: 5, adSess: 10,
  streak: [50,75,100,150,200,300,500], pool: [100,60,40], fee: 'Fee will be deducted upon method. The fee will be charged.',
  announce: { on: 1, text: 'Welcome! Check in every day for bonus rewards.' }, feat: { checkin: 1, recent: 1, breakdown: 1 },
  wa: 'https://whatsapp.com/channel/example', supNo: '+92 300 0000000',
  tiers: [{n:'Bronze',m:1,r:0},{n:'Silver',m:1.2,r:5},{n:'Gold',m:1.5,r:10},{n:'Diamond VIP',m:2,r:20}], mile: [{r:5,d:1500},{r:10,d:3500},{r:20,d:8000}],
  tiles: [{k:'Spin',n:'Spin Wheel',ic:'🎡',on:1},{k:'Scratch',n:'Scratch Card',ic:'🎫',on:1},{k:'Chest',n:'Mystery Chest',ic:'🎁',on:1},{k:'Catcher',n:'Coin Catcher',ic:'🪙',on:1},{k:'Ad',n:'Rewarded Ads',ic:'📺',on:1}],
  pk: [{ic:'📱',n:'Easypaisa'},{ic:'🔴',n:'JazzCash'},{ic:'🏦',n:'Bank Transfer'}], ot: [{ic:'💲',n:'USDT'},{ic:'🅿️',n:'PayPal'},{ic:'🏦',n:'Bank Transfer'}],
  banks: banks.map((n) => ({ n })), ads: { reward: '' },
  faq: [{q:'How do I earn DB?',a:'Mine every 24 hours, play each game once a day, check in daily and invite friends.'},{q:'What can I do with DB coins?',a:'Spend them in the Shop (Extra Play passes, titles). DB coins have no cash value.'}] };
(async () => { const db = admin.firestore();
  if ((await db.doc('settings/app').get()).exists && !process.argv.includes('--force')) { console.log('settings already exist - not touching them (use --force to overwrite)'); return; }
  await db.doc('settings/app').set(s); await db.doc('admin/promo').set({ code: 'DB500', coins: 500 }); console.log('seeded'); })();
