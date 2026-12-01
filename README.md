# KusinAI

An AI cooking companion for Filipino cuisine, built with Flutter. KusinAI talks you through 8 Filipino classics (Chicken Adobo, Sinigang na Baboy, Bulalo, Sisig, Pinakbet, La Paz Batchoy, Tinolang Manok and Laing) step by step, hands-free, in English. She answers questions like "what can I use instead of tamarind?", and runs cooking timers.

## Run it

Connect an Android phone with USB debugging on (or start an emulator), then:

```bash
flutter pub get
flutter run
```

## Run on Windows

KusinAI also runs as a Windows desktop app, in a phone-shaped window.

1. One-time setup: install Visual Studio with "Desktop development with C++", and NuGet. The text-to-speech plugin needs `nuget.exe`; on this PC it's in `C:\tools\nuget`, which is on the user PATH.
2. `flutter run -d windows`, or `flutter build windows --release` for `build\windows\x64\runner\Release\kusinai.exe`. Copy the whole `Release` folder to share it.

On Windows:
- Sign in with **email and password**. Google sign-in only works in the phone app.
- KusinAI listens through Windows speech recognition and speaks with Windows voices. Gemini Live's real-time voice is phone-only for now, because its audio player plugin doesn't support Windows.
- If a build fails with "cannot create directory: C:/Program Files/kusinai", delete `build\windows` and build again.

## Build the app

| What you want | Command | Output |
|---|---|---|
| APK to install or share | `flutter build apk --release` | `build/app/outputs/flutter-apk/app-release.apk` |
| Smaller APKs, one per phone type | `flutter build apk --release --split-per-abi` | `build/app/outputs/flutter-apk/` |
| Play Store bundle | `flutter build appbundle --release` | `build/app/outputs/bundle/release/app-release.aab` |
| iOS (needs a Mac with Xcode) | `flutter build ipa --release` | `build/ios/ipa/` |

Release builds are signed with the KusinAI release key. `android/key.properties` (never committed) holds its passwords and points to the keystore, `kusinai-upload.jks`. Keep backups of both files. Without the key, you can't publish an update that installs over the existing app. If `key.properties` is missing, release builds fall back to the debug key.

## Website and app updates

The download site is in `website/` and is published with GitHub Pages. The Android app checks the site's `version.json` at launch and offers a newer APK with an "Update available" prompt. Set `UPDATE_URL` in `env.json` to the site's address (for example `https://your-username.github.io/kusinai`). If it's empty, the app doesn't check.

To release an update:

1. Raise the version in `pubspec.yaml`, for example `version: 1.0.1+2`. The number after `+` must go up every time, because that's what the app compares.
2. Run `powershell -ExecutionPolicy Bypass -File tool\release.ps1 -Notes "What changed"`.

The script builds the APK, copies it into `website/downloads`, updates `version.json` and the size shown on the page, then commits and pushes the site.

An update only installs over the old app if both APKs were signed with the same key, so always release with the release key. The script refuses to run without `android/key.properties`.

## Sign-in (Firebase)

Users sign in with email and password or with their Google account, through Firebase Authentication. Registering sends a verification email, "Forgot password?" sends a reset link, and users stay signed in between launches. The Android build needs `android/app/google-services.json` (already added for project `kusinai-b7c14`); Firebase Analytics is switched on too. To set it up for a different Firebase project:

1. Create a project at https://console.firebase.google.com (the free Spark plan is enough).
2. **Authentication → Sign-in method:** turn on **Email/Password** and **Google**.
3. **Project settings → Add app → Android**, with package name `com.kusinai.app`. Add the SHA-1 fingerprint of the key that signs the app. Release builds use the debug key for now; get its SHA-1 with:

   ```bash
   keytool -list -v -keystore ~/.android/debug.keystore -alias androiddebugkey -storepass android
   ```

   If you later sign with your own release key (or publish through Play App Signing), add that SHA-1 too, or Google sign-in will fail in that build.
4. Download `google-services.json` and put it in `android/app/`. Then rebuild: `flutter build apk --release`.

**Google account and passwords.** An account made with "Continue with Google" has **no password**: Google proves who you are. So signing in with that email and a password fails ("Wrong email or password"). To use both, sign in with Google once, then **Profile → Set a password to also sign in with email**. That adds a password to the *same* account (same Firebase user id, same cloud data). "Forgot password?" on the login screen also works for a Google account and sets one by email.

The other way round: if someone registered with email + password on a Gmail address, then later taps "Continue with Google", Firebase links Google to that account. But if they never verified their email, Firebase trusts Google over the unverified password and **removes the password**. Verifying the email first keeps both.

iPhone: add an iOS app in Firebase with bundle id `com.kusinai.kusinai` and add `GoogleService-Info.plist` to `ios/Runner` in Xcode. Then, in `ios/Runner/Info.plist`, add `GIDClientID` (the plist's `CLIENT_ID`) and a URL type whose scheme is the plist's `REVERSED_CLIENT_ID`.

## Cloud data (Supabase)

Each cook's data is stored in Supabase under their account, so it follows them to any phone: profile (name, email, photo), settings (language, appearance, timer notifications, weather), saved recipes, every dish cooked (which drives stats, streak, badges and level) and the dish in progress. The phone keeps its own copy and works offline. Changes are sent up as they happen. Signing in brings the account's data down: the account's settings and photo win, while saved recipes and dishes cooked are combined with what's on the phone. Phone voice choices stay on each phone, since every phone has different voices.

Sign-in stays on Firebase; Supabase trusts the Firebase token, and Row Level Security lets each cook reach only their own rows. To set it up:

1. Create a project at https://supabase.com (the free plan is enough).
2. **Authentication → Sign In / Providers → Third-party auth → Add provider → Firebase**, with project id `kusinai-b7c14`.
3. Create the tables, policies and the private `avatars` photo bucket: paste [supabase/migrations/20261013000000_user_data.sql](supabase/migrations/20261013000000_user_data.sql) into the **SQL Editor** and run it, then do the same with [supabase/migrations/20261027000000_recipes_admin.sql](supabase/migrations/20261027000000_recipes_admin.sql) (cloud recipes, admins and the `recipe-photos` bucket). Or run `supabase link` then `supabase db push`. If you use a different Firebase project, change `kusinai-b7c14` in the first file first.
4. Copy `env.example.json` to `env.json` and fill in the project's URL and anon (publishable) key from **Project Settings → API**. `env.json` is git-ignored. The VS Code (`.vscode/launch.json`) and Android Studio run configurations already pass it, so **Run** just works. From the terminal:

   ```bash
   flutter run --dart-define-from-file=env.json
   flutter build apk --release --dart-define-from-file=env.json
   ```

Without these two values the app keeps everything on the phone only and **nothing syncs**. The debug console then prints `Cloud sync is OFF`.

**Not syncing? Check, in order:**
1. The debug console doesn't say `Cloud sync is OFF` (that means the keys weren't passed in).
2. Supabase → Authentication → Third-party auth lists **Firebase** with project id `kusinai-b7c14`. Without it, every request is rejected and you'll see `Cloud sync failed: ... JWT` / `401` in the console.
3. Both migrations ran: Table Editor shows `profiles`, `user_settings`, `saved_recipes`, `cooked_dishes`, `cooking_sessions`, `recipes`, `admins`.
4. You're signed in (guests keep data on the phone only).

| Table | What's in it |
| --- | --- |
| `profiles` | email, display name, path of the photo in the `avatars` bucket |
| `user_settings` | language, theme, timer notifications, weather suggestions |
| `saved_recipes` | one row per saved recipe |
| `cooked_dishes` | one row per dish finished in AI Cooking Mode |
| `cooking_sessions` | the dish in progress: step, steps done, tip, running timer |
| `recipes` | admin-published recipes (new ones, and edits of built-in ones), removed built-in recipes, and each cook's own AI recipes |
| `admins` | the Firebase user ids allowed to manage recipes |

## Gemini Live (real-time voice in AI Cooking Mode)

For signed-in users, AI Cooking Mode is a live voice conversation with Gemini. You talk naturally, she answers right away in her own voice, and you can cut in while she's talking. It runs through **Firebase AI Logic** in the same Firebase project as sign-in. The app holds no Gemini key, and every session carries the user's Firebase Auth ID token.

**One-time setup** (Firebase console, project `kusinai-b7c14`):

1. Go to **AI Logic → Get started**, and choose the **Gemini Developer API**. This enables the APIs and keeps the Gemini key on Firebase's side.
2. **App Check:** Gemini only answers requests that carry an App Check token. Google Play Integrity only works for apps installed from the Play Store, so APKs shared as a file (like the capstone build) use App Check's debug provider with a fixed token instead (`lib/logic/auth.dart`). Register it once: Firebase console → **App Check → Apps →** the Android app **→ ⋮ → Manage debug tokens → Add**, value `3C23DE62-5772-428C-BDDF-041E8E7514C4`. For a Play Store release, build with `--dart-define=PLAY_STORE=true` to switch to Play Integrity (and add the app's SHA-256 in Firebase). Note: anyone who unpacks the APK can read the debug token, so remove it from Firebase after the defense. Under AI Logic settings, set **per-user rate limits**; signed-in users are counted by their Firebase Auth account.
3. Rebuild the app. No `--dart-define` key is needed.

- **Signed-in users only.** Gemini Live starts only when someone is signed in with Firebase Authentication. Otherwise (or if Gemini can't be reached) KusinAI uses the phone's speech recognition and voice, as before.
- **Filipino cooking only.** Her instructions limit her to Filipino dishes, ingredients, substitutes, techniques and food culture. She politely turns down anything else and suggests a Filipino dish instead.
- **She drives the app.** Gemini calls the app's tools to open a recipe, move between steps, show the ingredients, and set, check or cancel timers. The step list, cards and timer update just as they do with spoken commands. When a timer finishes, she tells you.
- **Mic button:** tap to mute or unmute while she's listening, and tap to stop her while she's talking. Typing and the suggestion chips also work.
- **Optional settings:** `--dart-define=GEMINI_LIVE_MODEL=...` picks the model (default `gemini-3.8-live`), and `--dart-define=GEMINI_VOICE=...` picks the voice (default `Aoede`; other female voices include `Kore`, `Leda` and `Zephyr`).

## Web answers in Cooking Mode (voice RAG pipeline)

For cooking questions the app's own recipes can't answer ("how long can cooked adobo stay in the fridge?", "is pink pork safe?"), KusinAI looks the answer up on the web. It uses only free tools already in the app:

| Step | What does it | Where |
|---|---|---|
| 1. Voice to text | Gemini Live (noise-suppressed), or the phone's own speech recognition | `logic/gemini_live.dart`, `logic/voice.dart` |
| 2. Route | Commands, dishes and substitutes stay on the phone; other cooking questions go to the web | `needsWebAnswer` in `logic/cooking_brain.dart`, the `search_web` tool for Gemini Live |
| 3. Guardrail | Cooking and food questions only; anything else is refused and not searched | `logic/web_answer.dart` |
| 4. Retrieve | Gemini searches Google live (Google Search grounding through Firebase AI Logic: free tier, no extra key) | `logic/web_answer.dart` |
| 5. Generate from sources only | The answer must come from the search results; no sources, or no clear answer, means "I couldn't find a reliable answer" instead of a guess | `interpretWebReply` |
| 6. Show sources | A "From the web" card lists the websites used | `widgets/assistant_cards.dart` |

Needs a signed-in cook and the App Check token above. Tested in `test/web_answer_test.dart`.

## Admin: managing recipes

Admins add, edit and remove recipes from inside the app (**Profile → Admin → Manage recipes**), without a new app release:

- **New recipe:** type the dish and tap **Draft with AI**. Gemini fills in everything (ingredients with amounts and substitutes, step-by-step directions with times and doneness cues, tips, nutrition, and the Filipino version). The admin checks and fixes it, adds a photo, and taps **Publish**. Every cook gets it the next time the app loads recipes.
- **Edit any recipe**, including the built-in ones: photo, details, ingredients, steps (reorder with the arrows) and tips. An admin also sees an **Edit** (pencil) button on every recipe page.
- **Remove** a recipe with the bin button. A removed built-in recipe can be put back from the **Removed** list.
- **Review:** AI recipes that cooks sent in. Open one to check it, fix it and publish it for everyone, or **Reject** it (it goes back to the cook, privately).

**Making someone an admin.** The server decides, not the app: the `recipes` table and `recipe-photos` bucket only accept changes from users listed in `admins` (Row Level Security). Find the person's **User UID** in Firebase console → Authentication → Users, then run this in the Supabase SQL Editor:

```sql
insert into public.admins (user_id, note) values ('<firebase user uid>', 'who this is');
```

They see the Admin section the next time they sign in. The Admin page needs the cloud (Supabase) set up; without it, it explains why it can't publish.

## AI recipes (any Filipino dish)

The app's recipes are a starting point. When a cook wants a Filipino dish the app doesn't have:

- **Search:** type it on Home. If nothing matches, tap **Write it with AI**. Gemini writes the full recipe in the app's own format, so the recipe page, servings scaling, AI Cooking Mode, step-by-step voice, timers and the Filipino version all work as usual.
- **By voice:** in AI Cooking Mode just ask ("Turuan mo ako mag-luto ng Chicken Inasal"). Gemini Live calls `create_recipe`, keeps talking while it's written (10 to 20 seconds), then opens it on screen.

AI recipes are clearly labeled (**AI** badge, and a notice on the recipe page that it hasn't been checked yet). They stay private to the cook who asked for them: kept on their phone and in their account once they save or cook them. The cook can **Send to the KusinAI team for review**, and an admin can approve it for everyone. Gemini only writes Filipino dishes. For anything else it suggests the closest Filipino dish. AI recipes don't appear in Top Charts or as Today's ulam.

Optional: `--dart-define=GEMINI_TEXT_MODEL=...` picks the model that writes recipes (default `gemini-flash-latest`).

## The camera: KusinAI can see

In AI Cooking Mode with Gemini Live (on a phone), tap **Show her** (camera button, bottom right). The back camera opens, and about once a second a small picture goes to Gemini with the conversation. Ask "Luto na ba 'to?", "Is my oil hot enough?" or "Tama ba ang hiwa ko?" and she answers from what she sees. She warns right away about danger she sees (smoke, an oil fire, a pot boiling over). She can't see the inside temperature of meat, so for chicken, pork and seafood she tells you how to check. Tap the button again to turn the camera off. Pictures are only sent while the camera is on, and nothing is saved.

## What can I cook with what I have?

- **Search:** type what you have, separated by commas (`manok, gata, sili`). Home switches to **You can cook** and ranks the recipes by how many of your ingredients they use. Kitchen staples (salt, oil, garlic, onion, soy sauce, vinegar…) are assumed.
- **By voice:** "May manok at gata ako, ano'ng puwede?" Gemini calls `find_by_ingredients`, shows the matches with what each one still needs, and offers to write a recipe if nothing fits.

## What to cook now (time + weather)

When you open AI Cooking Mode without a dish, KusinAI suggests three dishes that fit the time of day (breakfast, lunch, merienda, dinner, late night) and the weather where you are, each with a short reason. For example, rain or cool weather favors soups like Bulalo or Batchoy, and a hot day favors Kinilaw or Pinakbet. You can also ask her any time: "What should I cook?" or "Ano'ng masarap lutuin ngayon?"

- **Location:** approximate only (coarse location). The app asks once. Coordinates are rounded to about 1 km before being sent anywhere.
- **Weather:** from [Open-Meteo](https://open-meteo.com/) (free, no account or key). Only the rounded coordinates are sent. The city name comes from the phone's own geocoder (Android/iPhone).
- **Turn it off** in Profile → Weather Suggestions. Without location (or offline), suggestions use the time of day only.

## Continue cooking and timers

- **Leaving AI Cooking Mode** (the back arrow, or the phone's back button) goes to Home. If you've started a dish (moved past step 1, finished a step, or set a timer), Home shows a **Continue cooking** card with the dish, your step and the timer. Tap it to pick up where you left off; she welcomes you back at that step. The ✕ on the card stops cooking (with Undo). The session is saved, so it survives closing the app.
- **Timers** show hours:minutes:seconds. The ⏱ button in the assistant's header opens an hours/minutes/seconds picker, prefilled with how long the current step needs. Timers keep running when you leave AI Cooking Mode, and you get a notification and vibration when one finishes.

## Voice

- **Talking to KusinAI** uses the phone's speech recognition. Android phones use Google's speech service, and iPhones use Apple's. The app asks for microphone permission the first time you tap the mic. Without speech recognition, KusinAI falls back to typing.
- **Her voice** is the phone's text-to-speech (English). KusinAI picks a female voice automatically when she can tell which voices are female; if not, she raises the pitch. With Gemini Live (signed in, on a phone) she speaks with Gemini's own voice.
- **Timer notifications:** when a cooking timer finishes while the app is in the background, the phone shows a notification. Turn it on or off in Profile → Timer Notifications.
- **Optional native Filipino voice on any phone:** build with a Google Cloud Text-to-Speech API key (female voices are used): `flutter build apk --dart-define=GOOGLE_TTS_API_KEY=your-key`. The key ships inside the app, so restrict it to the Text-to-Speech API.

## Project layout

```
lib/
  main.dart               app shell: screens, transitions, tab bar, Android back button
  theme.dart              colours, gradients, shadows
  screens/                splash, login, home, recipe detail, AI cooking, saved, profile
  widgets/                bottom nav, voice assistant, KusinAI avatar (lip-synced), assistant cards & visuals,
                          ui.dart (shared pieces)
  logic/                  cooking_brain (her answers), intents (understanding English/Tagalog/Taglish),
                          voice (speech in/out, cloud voice), gemini_live (real-time Gemini voice session),
                          live_cooking (her Filipino-cooking-only instructions and app tools),
                          assistant_text, lang (saved settings), cloud (each account's data in Supabase)
  data/                   recipes, Tagalog recipe text, on-screen wording
supabase/migrations/      the cloud database: tables, Row Level Security, photo bucket
assets/recipes/           recipe and ingredient photos (credits in ATTRIBUTIONS.md)
test/                     language-logic tests checked against the original design's results, plus a
                          walkthrough of every screen at two phone sizes
```

Run the tests with `flutter test`.

The app icon is KusinAI's avatar. After changing the avatar, regenerate it with `flutter test tool/app_icon_test.dart` (which renders `assets/icon/`), then `dart run flutter_launcher_icons`.
