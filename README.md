> Quick start (Urdu): see SETUP.md. Builds a website + web app (PC/Android browser) + APK from one codebase via GitHub Actions; the web build has no AdMob ads. This build is ADS-ONLY (cash-out locked off by `kCashEnabled` / `CASH_ENABLED`).

# DB EARN / DB EARN USD — Flutter + Firebase (Android)  · v3

What is inside
- `lib/` Flutter app: Login/Sign Up/Forgot password (email link or phone OTP), Home, Earn (check-in, mining, Spin, Scratch, Chest, Coin Catcher, rewarded ads, promo), Rank, Invite, Wallet (min payout, Pakistani banks), Profile (badges, support, FAQ, policies) and the **Admin panel** (opens automatically for admin accounts).
- `functions/index.js` Cloud Functions. **All coin, timer, prize and payout logic runs here**, so users cannot cheat from the app.
- `firestore.rules` clients cannot write coins/timers; they only read their own data.
- `scripts/seed.js` default settings (same as the web demo), `scripts/set-admin.js` makes an admin.

## Policy-safe design: two modes (setting `mode` in settings/app, editable in Admin → Config)
Google AdMob does not allow cash/gift-card/crypto rewards, and does not allow rewarded ads in flows that pay money. So the app can be in ONE of two modes — never both:
- `rewards` (default): AdMob rewarded ads ON (reward = Extra Play pass, an in-app item), **no cash-out**. Wallet is replaced by a Shop (`buyItem`); coins have no cash value; leaderboard prizes are DB coins (`poolDB`). Withdraw tab hidden.
- `cash`: cash-out ON (min payout, banks, withdraw), **all ads OFF** (no ad tile, `admobSSV` ignores callbacks).
The server enforces it (`requestWithdraw` only in cash mode, ad passes only in rewards mode), so the admin cannot run both together.
To ship BOTH products: publish two apps (two package names + two Firebase projects) from this same code, one seeded with `mode: rewards`, the other with `mode: cash` and no AdMob. A cash app could use survey/offerwall providers instead of AdMob — check those providers' terms and Google Play policy first.
The seed name is "DB EARN": a name with "USD"/"cash" in rewards mode can be rejected by Google Play as misleading (Admin → Config warns about it).

## Rules built into the server (functions/index.js)
- Referral bonus is paid only after the invited friend completes ALL daily tasks (mining + every enabled game, ads excluded) on `refDays` (default 3) different days — not necessarily in a row. Qualified referrals alone count for level/leaderboard. Friends' progress: `referrals/{uid}/friends`.
- Automatic IP restriction: max `ipMax` (2) accounts per IP; each extra sign-up attempt = 1 warning (`ipstrikes`); at `ipStrikes` (10) the IP is banned (`ipbans`) and all its accounts are suspended. Admin → IPs tab shows/unblocks. `whoami` shows the live IP in the app and signs out restricted IPs.
- Top bar: live clock of the user's country (from phone code) + IP; "cash-out coming soon" bar text/on-off = `soon` in Config.

## One-time setup
1. Install Flutter + Android Studio, Node 20, Firebase CLI (`npm i -g firebase-tools`), then `firebase login`.
2. Create a Firebase project. **Upgrade to the Blaze plan** (Cloud Functions + Phone Auth need it). Enable: Authentication (Email/Password **and** Phone), Firestore.
3. In an empty folder run `flutter create db_earn_usd`, copy `lib/`, `pubspec.yaml` from this zip over it, then copy `functions/`, `scripts/`, `firestore.rules` next to it. Run `flutter pub get`.
4. `dart pub global activate flutterfire_cli` then `flutterfire configure` (adds google-services.json; add your SHA-1/SHA-256 in Firebase console → needed for Phone OTP).
5. `cd functions && npm install && cd ..` then `firebase init` (choose Functions + Firestore, keep existing files) and `firebase deploy --only functions,firestore:rules`.
6. Seed defaults: `export GOOGLE_APPLICATION_CREDENTIALS=<service-account.json>` then `node scripts/seed.js`.
7. Sign up once in the app with your admin e-mail, then `node scripts/set-admin.js you@example.com`, logout/login → the Admin panel opens.
8. Android: in `android/app/src/main/AndroidManifest.xml` add inside `<application>`: `<meta-data android:name="com.google.android.gms.ads.APPLICATION_ID" android:value="ca-app-pub-3940256099942544~3347511713"/>` (Google TEST id; replace with yours later). Set `minSdkVersion 23`.
9. `flutter run` to test, `flutter build apk --release` for the APK.

## AdMob (read this)
- Until your AdMob account is approved, the app uses Google's **test** ad unit. Put your real Rewarded unit id in Admin → Config → `ads` → `{"reward":"ca-app-pub-..."}`.
- In AdMob console → your rewarded unit → **Server-side verification** → callback URL = the URL of the `admobSSV` function (shown after deploy). Google calls it after every fully watched ad; the server then counts the ads and grants the Extra Play pass. Without it no pass is granted.
- Policy: ads only give an **Extra Play pass** (non-cash item) and are optional. Cashing out coins earned from games is still a policy risk with AdMob/Google Play "payment for tasks" rules — check the current AdMob and Google Play policies (and a lawyer) before launch.

## Not finished / known limits
- Not compiled or run in this environment: expect small fixes on first `flutter run` / deploy.
deploy retry
- Phone accounts log in through a hidden e-mail (`<digits>@phone.dbearn.app`); phone login needs the number in +CC format, e.g. `+923001234567`.
- Screenshot upload in Support, deep-link referral (`?ref=` is shown in the link but the app does not open from it yet), push notifications and 2FA are placeholders. Set `appLink` in `lib/core.dart` to your website / Play link.
- Daily rewards/check-in use UTC days. The IP is the one Firebase sees; behind a shared mobile-data/NAT IP many real users share one address — raise `ipMax` if that causes false blocks.
- Clock timezones are fixed offsets (no daylight-saving); supported codes: +92 +91 +971 +966 +44 +1.
