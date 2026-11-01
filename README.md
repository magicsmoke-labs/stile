# Stile — NFC Event Access Control

A production-ready Flutter app for managing 600 reusable NFC wristbands at live events.  
Built on Firebase Firestore with hardware UID mapping — no data is written to wristbands.

## Features

| Mode | Description |
|------|-------------|
| **CSV Import** | Batch-register attendees from any CSV with fuzzy column detection |
| **Pairing Desk** | Link NFC wristband UIDs to attendees with collision detection |
| **Entry Gate** | Continuous NFC polling with anti-passback, 1.5s debounce, instant A/V feedback |
| **Exit Gate** | Reverse flow with status validation |
| **Dashboard** | Real-time counts and scan audit log |

## Setup

### Prerequisites
- Flutter 3.22+
- Firebase project with Firestore enabled
- Physical NFC-capable device (NFC cannot be emulated)

### Firebase Configuration

1. Create a Firebase project at [console.firebase.google.com](https://console.firebase.google.com)
2. Enable Cloud Firestore
3. Add Android and iOS apps to your Firebase project
4. Download and place:
   - `google-services.json` → `android/app/`
   - `GoogleService-Info.plist` → `ios/Runner/`
5. Deploy Firestore rules:
   ```bash
   firebase deploy --only firestore:rules
   ```

### iOS Additional Setup

1. Enable the **NFC Tag Reading** capability in Xcode → Signing & Capabilities
2. Add your Apple Team ID to the entitlements
3. NFC requires a physical device — simulators are not supported

### Android Additional Setup

No extra steps. NFC permissions are already declared in `AndroidManifest.xml`.

### Audio Assets

Place three sound files in `assets/sounds/`:
- `success.mp3` — high-pitch ding (entry pass)
- `error.mp3` — low buzz (denied/passback)
- `pairing.mp3` — medium ding (wristband paired)

The app gracefully degrades if sound files are missing.

### Running

```bash
flutter pub get
flutter run
```

## Architecture

```
lib/
├── core/           # Constants, theme, utils
├── models/         # Firestore data models
├── services/       # Firestore, NFC, Audio, CSV services
├── providers/      # Riverpod state providers
└── screens/        # UI screens
```

## Database Schema

```
events/{eventId}/
  attendees/{attendeeId}   # Attendee records
  uids/{nfcUid}            # O(1) UID → attendee mapping
  scan_logs/{logId}        # Immutable audit log
```

## Anti-Passback Logic

Entry scans are wrapped in `FirebaseFirestore.runTransaction()`:
1. Read `/uids/{uid}` → get attendeeId
2. Read `/attendees/{attendeeId}` → check status
3. If `status == INSIDE` → reject with `DENIED_PASSBACK`
4. If `status != INSIDE` → set `INSIDE`, log scan

This prevents race conditions when multiple gates scan simultaneously.

## Security

Firestore rules enforce:
- Only authenticated users can read/write
- Only event owners can delete events or attendees
- Scan logs are immutable (no update/delete allowed)
- Status transitions are validated server-side

## License

MIT
