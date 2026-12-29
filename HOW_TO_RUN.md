# How to run Usama Book Depot

The system has two parts. Start the **backend** first, then the **app**.

| Part | Folder | What it is |
|---|---|---|
| Backend | `backend/` | API server and database connection, on port 4000 |
| App | `app/` | Flutter app: the shop's POS (desktop, Android) and the customer store (web) |

## Quick start (after the first-time setup)

Run each block in its own terminal, from the project folder.

```bash
# Terminal 1: backend
cd backend
npm run dev
```

```bash
# Terminal 2: app
cd app
flutter run -d linux      # POS for the shop
# or
flutter run -d chrome     # customer store in the browser
```

Check the backend at any time: <http://localhost:4000/health> should show `"status":"ok"`.

## First-time setup

You need Node.js (22 is used here), Flutter 3.44 or newer, and a MongoDB database (local, Atlas, or
the Docker option below). Building the Linux app also needs:

```bash
sudo apt install clang cmake ninja-build pkg-config libgtk-3-dev libsecret-1-dev
```

### 1. Backend

```bash
cd backend
npm install
cp -n .env.example .env     # -n keeps an existing .env
```

Open `backend/.env` and set at least:

| Setting | What to enter |
|---|---|
| `MONGODB_URI` | Your database address |
| `JWT_ACCESS_SECRET`, `JWT_REFRESH_SECRET` | Two different long random texts |
| `SUPERADMIN_EMAIL`, `SUPERADMIN_PASSWORD` | The owner's sign-in |

Never share `.env` or commit it. Then create the owner account:

```bash
npm run seed     # run once; also adds 6 sample products
npm run dev
```

### 2. App

```bash
cd app
flutter pub get
dart run build_runner build --delete-conflicting-outputs
flutter run -d linux
```

Sign in as **Super Admin** with the email and password from `backend/.env`. Create the other
accounts in **Staff & roles**. Customers register themselves in the web store.

## Backend with Docker instead

This runs the API with its own MongoDB. It ignores `MONGODB_URI` in `.env`, so it starts with an
empty database, but it still needs the other settings. Stop `npm run dev` first, since both use
port 4000.

```bash
cd backend
docker compose up -d --build
docker compose run --rm api node src/utils/seed.js   # first time only
docker compose logs -f api                           # watch the log
docker compose down                                  # stop; data is kept
```

> `docker compose down -v` also **deletes the database and uploaded files**.

## Phone or another computer

Connect both devices to the same Wi-Fi and find the backend computer's address:

```bash
hostname -I
```

Use the first address in place of `192.168.1.10` below. If the device can't connect, allow the port
with `sudo ufw allow 4000/tcp`.

```bash
cd app
flutter devices     # shows the device id
flutter run -d <device-id> --dart-define=API_BASE_URL=http://192.168.1.10:4000/api
```

The address is built into the app, so rebuild it if the address changes. The main
[README](README.md#testing-on-several-devices-same-wi-fi--lan) has more on using several devices.

## Build for real use

Run these from `app/`. Leave out `--dart-define` only if the app runs on the same computer as the
backend.

| For | Command | Result, inside `app/` |
|---|---|---|
| Linux POS | `flutter build linux --release --dart-define=API_BASE_URL=http://192.168.1.10:4000/api` | `build/linux/x64/release/bundle/` (copy the whole folder) |
| Windows POS (build on Windows) | `flutter build windows --release --dart-define=API_BASE_URL=http://192.168.1.10:4000/api` | `build/windows/x64/runner/Release/` (copy the whole folder) |
| Android | `flutter build apk --release --dart-define=API_BASE_URL=http://192.168.1.10:4000/api` | `build/app/outputs/flutter-apk/app-release.apk` |
| Customer website | `flutter build web --release --dart-define=API_BASE_URL=https://your-api-address/api` | `build/web/` |

For a hosted website, also set `CLIENT_ORIGIN` in `backend/.env` to the website's address.

**Update the server and all apps together.** Older apps don't show counter deals, while the server
applies them.

## Tests

```bash
cd backend && npm test
```

```bash
cd app && flutter test
```

These don't touch your real database.

## Stop

- App: press `q` in its terminal, or close the window.
- Backend: press `Ctrl+C` in its terminal, or run `docker compose down` in `backend/`.

## Common problems

| Problem | Fix |
|---|---|
| `EADDRINUSE` or "port 4000 already in use" | The backend is already running. Use that one, or stop it before starting another. |
| App says "You are offline" | Open <http://localhost:4000/health>. If it doesn't load, start the backend. On a phone, check the `API_BASE_URL` address. |
| Backend can't connect to MongoDB | Check `MONGODB_URI` and that MongoDB is running. For Atlas, allow your IP address under Network Access. |
| "Invalid email or password" for the owner | Check that the database name in `MONGODB_URI` is `usama_book_depot` (the word before `?`), then restart the backend. On a new database, run `npm run seed` in `backend/`. Changing `SUPERADMIN_PASSWORD` later does not change an existing account's password. |
| `CMakeCache.txt directory ... is different` | The project folder was moved. In `app/`, run `flutter clean`, then `flutter pub get`, and try again. |
| Missing `app_database.g.dart` | Run the `build_runner` command from the app setup. |
| Card payment gives an error | Add your Stripe keys to `backend/.env`. Cash on delivery and receipt upload work without them. |
