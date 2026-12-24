# DB EARN — ویب سائٹ (PC) + ویب ایپ (Android) + APK، سب ایک ہی پروجیکٹ سے

ایک ہی کوڈ سے GitHub کا مفت کلاؤڈ تین چیزیں بناتا ہے:
- **ویب سائٹ** (لینڈنگ پیج، گوگل کے لیے SEO سمیت): `https://آپکا-نام.github.io/ریپو-نام/`
- **ویب ایپ**: `.../app/` — PC/لیپ ٹاپ پر خود سائیڈ مینو والی ویب سائٹ کی شکل، موبائل پر خود ایپ جیسی شکل؛ Chrome سے "Add to Home screen" ہو سکتی ہے
- **APK**: `.../downloads/db-rewards.apk` — لینڈنگ پیج اور ویب ایپ، دونوں میں نیچے "Install APK" کا بٹن

## جو ابھی ممکن نہیں / ضروری سچ
- **ویب ورژن میں AdMob ایڈز نہیں** (AdMob صرف Android/iOS ایپ کے لیے ہے)۔ ایڈز صرف APK میں ہیں۔ ویب پر ایڈ والا ٹائل خود چھپ جاتا ہے۔
- فون OTP سے پاس ورڈ ری سیٹ صرف APK میں؛ ویب پر ای میل سے۔
- **گوگل پر لسٹنگ** کا مطلب ہے Google آپ کا لینڈنگ پیج index کرے۔ یہ دنوں/ہفتوں لیتا ہے اور رینک کی گارنٹی نہیں۔ اپنا ڈومین (مثلاً dbrewards.com) ہو تو بہت بہتر؛ بغیر ڈومین بھی چلے گا۔
- ویب سائٹ سے APK انسٹال کرتے وقت Android "unknown source" کی وارننگ دیتا ہے۔ عام لوگوں کے لیے اصل راستہ Google Play ہے؛ یہ ٹیسٹ/شروع کے یوزرز کے لیے ٹھیک ہے۔
- مفت GitHub Pages کے لیے repository **Public** ہونی چاہیے (آپ کا کوڈ نظر آئے گا، پاس ورڈ/کلیدیں نہیں؛ وہ Secrets میں چھپی رہتی ہیں)۔
- یہ پوری چین میں نے چلا کر نہیں دیکھی۔ پہلی بار فیل ہو تو Actions میں red ✗ والے run کی آخری لائنیں مجھے بھیجیں۔

## قدم 1 — Firebase پروجیکٹ (console.firebase.google.com)
1. نیا پروجیکٹ: نام **DB EARN**، Analytics بند۔
2. **Blaze پلان** لگائیں (Cloud Functions کے لیے لازمی؛ کارڈ مانگتا ہے)۔
3. Authentication → Sign-in method → **Email/Password** آن۔
4. Firestore Database → Create database (Production mode)، Location: **asia-south1 (Mumbai)** — کوڈ اسی ریجن پر سیٹ ہے۔ دوسرا ریجن چنیں تو `functions/index.js` (setGlobalOptions) اور `lib/core.dart` (kFnRegion) میں وہی لکھیں۔
5. Project settings → Add app → **Android**: package نام بالکل `com.dbearn.app` → `google-services.json` ڈاؤن لوڈ۔
6. Project settings → Add app → **Web (</>)**: نام کچھ بھی → Register → جو `firebaseConfig` کوڈ آئے اس کی 6 ویلیوز نوٹ کریں: apiKey, appId, messagingSenderId, projectId, authDomain, storageBucket۔
7. Project settings → Service accounts → **Generate new private key** → JSON فائل۔

## قدم 2 — بیک اینڈ ڈپلائے (Google Cloud Shell، براؤزر میں)
`shell.cloud.google.com` → Upload سے zip → 
```
unzip dbearn_flutter.zip && cd dbearn_flutter/functions && npm install && cd ..
firebase login --no-localhost
firebase deploy --only functions,firestore:rules --project YOUR_PROJECT_ID
```
آخر میں `admobSSV` کا URL نوٹ کر لیں (اصلی ایڈز کے لیے)۔

## قدم 3 — GitHub
1. github.com پر نئی **Public** repository بنائیں۔
2. zip کھول کر اندر کی ساری فائلیں اور فولڈر (`.github` سمیت) اپلوڈ کریں۔
3. Settings → Secrets and variables → Actions → **Secrets**:
   - `GOOGLE_SERVICES_JSON_B64` = google-services.json کا base64
   - `FIREBASE_SERVICE_ACCOUNT_B64` = service account JSON کا base64
   - `FB_API_KEY`, `FB_APP_ID`, `FB_SENDER_ID`, `FB_PROJECT_ID`, `FB_AUTH_DOMAIN`, `FB_STORAGE_BUCKET` = قدم 1 (6) کی چھ ویلیوز
4. Settings → **Pages** → Source: **GitHub Actions**۔

## قدم 4 — چلائیں
1. Actions → **Setup data** → Run workflow (ڈیفالٹ سیٹنگز)۔
2. Actions → **Build website + web app + APK** → Run workflow (تقریباً 10–15 منٹ)۔
3. ختم ہونے پر Settings → Pages میں آپ کی سائٹ کا لنک آ جائے گا۔
4. Firebase Console → Authentication → Settings → **Authorized domains** → Add domain: `آپکا-نام.github.io` (ورنہ ویب پر لاگ اِن نہیں چلے گا)۔

## قدم 5 — ایڈمن
ویب ایپ یا APK میں اپنی ایڈمن ای میل سے Sign Up → Actions → **Setup data** → Run workflow، admin_email میں وہی ای میل → Logout/Login → ایڈمن پینل خود کھلے گا (PC پر بڑی اسکرین میں بہت آرام دہ)۔

## گوگل پر لسٹ کرنا (اختیاری، سائٹ بننے کے بعد)
1. search.google.com/search-console → Add property → URL prefix → اپنی سائٹ کا لنک۔
2. Verification میں "HTML tag" چنیں → `content="..."` کے اندر کی ویلیو کاپی کریں۔
3. GitHub → Settings → Secrets and variables → Actions → **Variables** → New: `GSC_TOKEN` = وہ ویلیو → Build workflow دوبارہ چلائیں → Search Console میں Verify۔
4. Sitemaps میں `sitemap.xml` جمع کروائیں۔ پھر انتظار۔

## اصلی ایڈز (APK میں) اور بعد کی باتیں
- `tools/patch_android.dart` میں `adTestAppId` اپنے AdMob App ID سے بدلیں؛ ایڈمن Config → `ads` = `{"reward":"ca-app-pub-xxxx/yyyy"}`؛ AdMob میں Rewarded unit کی Server-side verification کا URL = `admobSSV` والا۔
- کیش آؤٹ `kCashEnabled` (lib/core.dart) اور `CASH_ENABLED` (functions/index.js) سے بند ہے۔ بعد میں آن کریں تو **تمام ایڈز ہٹانے ہوں گے** (Google دونوں اکٹھے نہیں مانتا)۔
- `lib/core.dart` میں `appLink` اپنی سائٹ کے لنک پر رکھیں (ریفرل لنک)۔
- APK ٹیسٹ کی debug key سے sign ہے؛ Play Store کے لیے اپنی key لگانی ہوگی۔
