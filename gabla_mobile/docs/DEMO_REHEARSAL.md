# Gabla customer Flutter rehearsal

This checklist is for the native customer app. Do not substitute the website or
use live customer accounts. Before rehearsing, record the source commit, APK
version and build number, test device, and the approved staging API. The app
defaults to the production API if the build-time override is omitted, so don't
perform a transaction on an unidentified build.

## Fast walkthrough

1. Open Services and verify Renting, Guest Houses, Professionals, Venues, and
   Education open their own screens. In one provider creation form, edit a field,
   go back a step, then return. Confirm input survives and that the bottom action
   stays visible with the keyboard open or larger text.
2. Book a ride using an approved test driver who is online in the **same** staging
   environment. Try manual pickup with location permission denied; then choose
   pickup and destination, see and verify the UGX estimate, and confirm the cash
   payment method. Request once. The rider reviews and confirms the match before
   the driver accepts. Inspect the driver photo, plate and vehicle. Then drive
   the test status from arrival to completion and confirm history.
3. Repeat the fare lookup while offline. Reconnect and use Retry. Drop signal
   after an active trip is confirmed and reopen the app: verify the same trip is
   shown and no second request is sent. Also test genuinely no available drivers.
4. Try Shop/Bus/Event checkout with a fake or approved staging gateway: exercise
   pending, explicit failure, and an interrupted request with unknown status. An
   uncertain result is not permission to pay again. Verify order, ticket or
   transaction state before retrying. Do not run a live gateway transaction.
5. At narrow width and large text, check a list, creation form, confirmation
   sheet and multiline error. Check Jobs/Events form drafts and a malformed app
   link. Save a rehearsal recording from the exact build as a fallback.

## Widget verification

Use the Flutter revision recorded in `.metadata`. Run `flutter pub get
--enforce-lockfile` then `flutter test --no-pub`. The mobility suite uses mocked
data and can render Flutter screenshots with
`flutter test --no-pub --dart-define=MOBILITY_PREVIEWS=true test/mobility_test.dart`.
These screenshots are UI evidence only: the tests do not prove device Maps/GPS,
driver dispatch, push, a real gateway, or store signing.
