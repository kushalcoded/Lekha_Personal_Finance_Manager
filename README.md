<div align="center">

<img src="assets/icon/app_icon.png" width="88" alt="Lekha app icon">

# Lekha

**Know what's left to spend.**
A money and debt tracker for the web, iPhone and Android.

[![Deploy](https://github.com/kushalcoded/Lekha_Personal_Finance_Manager/actions/workflows/deploy-web.yml/badge.svg)](https://github.com/kushalcoded/Lekha_Personal_Finance_Manager/actions/workflows/deploy-web.yml)
[![Flutter](https://img.shields.io/badge/Flutter-3.50-027DFD?logo=flutter&logoColor=white)](https://flutter.dev)
[![License: MIT](https://img.shields.io/badge/License-MIT-5CC995)](LICENSE)

[**Open the app**](https://lekhamoney.app/) · [Features](#features) · [Run it yourself](#run-it-yourself)

</div>

![Lekha's front page](docs/screenshots/front-page.png)

Lekha (लेखा, "ledger") tracks what you spend, what is left until payday, and who
owes whom. Payments arrive on their own from your bank's alerts, so there is
little to type, and everything works offline.

| Home | To review | Insights |
|:---:|:---:|:---:|
| ![What is left to spend](docs/screenshots/home.png) | ![Payments waiting for a category](docs/screenshots/review.png) | ![Where the money went](docs/screenshots/insights.png) |

<sub>Sample data.</sub>

## Features

- **Payments find their own way in.** Connect Gmail, and Lekha reads your bank's
  payment alerts, from any bank and in any currency. You confirm each one with a
  tap. On Android it can read bank SMS instead.
- **Budgets that follow your salary.** A cycle starts when you are paid, not on
  the 1st, and past cycles are kept as they were.
- **One balance per person.** Split a bill, settle part of it, and share a page
  that friends can open without an account.
- **Answers about your own money.** Charts, short summaries, and a chat you can
  ask in plain words.
- **52 currencies**, recurring bills, credit cards, voice entry, and export to
  CSV, PDF or a full backup file.
- **Offline first.** Everything is read and written on the device, then synced.

## Install

| | |
|---|---|
| **iPhone** | Open [lekhamoney.app](https://lekhamoney.app/) in Safari, then **Share → Add to Home Screen** |
| **Computer** | Open [lekhamoney.app](https://lekhamoney.app/) in any browser |
| **Android** | Download the `.apk` from the [latest release](https://github.com/kushalcoded/Lekha_Personal_Finance_Manager/releases/latest) and open it. Versions before 2.2.0 no longer connect |

## How it is built

| Part | What it uses |
|---|---|
| App | Flutter, Riverpod |
| On the device | Hive |
| Server | Supabase: sign-in, Postgres with row-level security, Edge Functions |
| AI | Google Gemini, behind an Edge Function so the key never ships in the app |
| Delivery | GitHub Actions and GitHub Pages; every push to `main` is tested, then deployed |

```
lib/
  models/       what is stored
  providers/    state: sign-in, storage, sync, detected payments, AI
  screens/      one folder per screen
  services/     storage, sync, sign-in, export
  widgets/      pieces shared between screens
android/        SMS receiver and home-screen widget (Kotlin)
supabase/       database setup, Edge Functions, emails
web/s/          the page friends open from a shared link
test/           logic tests, and pictures of every main screen
```

## Run it yourself

You need the [Flutter SDK](https://docs.flutter.dev/get-started/install) and a
free [Supabase](https://supabase.com) project.

```bash
git clone https://github.com/kushalcoded/Lekha_Personal_Finance_Manager.git
cd Lekha_Personal_Finance_Manager
cp .env.example .env    # then add your Supabase address and public key
flutter pub get
flutter run -d chrome
```

Run [`supabase/setup.sql`](supabase/setup.sql) in your project to create the
tables. The rest is in the guides:

- [Sign-in, sync and AI](docs/setup-auth.md)
- [Shared pages](docs/setup-sharing.md)
- [Database backups](docs/setup-backups.md)

### Tests

```bash
flutter analyze
flutter test --exclude-tags design
```

## Contributing

Issues and pull requests are welcome. Please run both commands above first, and
open an issue before starting anything large.

## Credits

Made by [Kushal Girdhar](https://github.com/kushalcoded), with assistance from
Claude, Anthropic's AI model.

## License

[MIT](LICENSE)
