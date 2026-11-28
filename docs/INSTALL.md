# Install PATH Stat on your iPhone

PATH Stat is signed with your free Personal Team, "Yesh Chandiramani (Personal Team)"
(`63L4D2UQLD`). Use only that team.

## Install

1. Plug the iPhone into the Mac, unlock it, and tap **Trust** on "Trust This Computer?".
2. If Xcode or the iPhone asks for Developer Mode, turn it on in
   **Settings → Privacy & Security → Developer Mode**. The iPhone restarts; confirm **Turn On**.
3. Open `PATHStat.xcodeproj` in Xcode. Choose the **PATHStat** scheme and select your iPhone as the
   run destination.
4. In the project, open the **PATHStat** target → **Signing & Capabilities**. Check that
   "Automatically manage signing" is on and Team is **Yesh Chandiramani (Personal Team)**. Check
   the **PATHStatWidget** target too.
5. Press **Run** (⌘R).
6. The first time only: on the iPhone, go to **Settings → General → VPN & Device Management**,
   tap your Apple ID under Developer App, and tap **Trust**. Then run again from Xcode.

Builds from a free Personal Team expire after **7 days**. When the app stops opening, plug in the
iPhone and press Run again. Your settings and widgets are kept.

## Set up

1. Open PATH Stat and tap **Allow While Using App** when it asks for your location.
2. Add the widgets. Long-press the Home Screen → **Edit** → **Add Widget** → **PATH Stat**:
   - Home Screen: **small** and **medium** "Next PATH train".
   - Lock Screen (long-press the Lock Screen → **Customize** → **Lock Screen**): **inline**,
     **rectangular** and **circular**.
3. Edit each widget (long-press → **Edit Widget**) and set the trip to
   **Smart (based on location)**. This is the default.
4. Allow location for the widget: if iOS asks, allow it. Otherwise go to
   **Settings → Privacy & Security → Location Services → PATH Stat** and pick
   **While Using the App or Widgets**.
5. Feedback: shake the phone (or tap the speech-bubble button) → **Feedback settings**. If no
   GitHub token is saved, paste it there, tap **Save**, then **Test**.

## Check on the phone

Automation can't check these. Try them first:

- **Lock Screen widget ticks each minute.** Lock the phone and watch the rectangular widget:
  "in N min" should count down a minute at a time, and the arrival time should stay put.
- **Live Activity.** In the app, tap **Follow on Lock Screen**. Lock the phone: the trip should
  show on the Lock Screen. Unlock and go home: it should show in the Dynamic Island (long-press
  it for the expanded view).
- **Lock Screen Refresh button.** On the Lock Screen Live Activity, tap the refresh (circular arrow) button. The times
  should update without opening the app.
- **Smart widget.** Near Grove St it should show Grove St → 33rd St; elsewhere it should show
  the trip home to Grove St.

If something looks wrong, shake the phone and send feedback. It becomes a GitHub issue with a
screenshot.
