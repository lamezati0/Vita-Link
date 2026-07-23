# VitaLink — Product & Technical Build Plan

> Continuous glucose/vitals monitoring across Apple Watch, Wear OS, and Dexcom CGM, with
> automated emergency escalation and a future AI-powered emergency co-pilot for caregivers.

**Implementation status:** the Flutter phone-app codebase has been started at
`App\vitalink\` (Dart package name `vitalink`, Android/iOS bundle identifier `com.vitalink.app`).
See §10 below for exactly what's been built so far and what's next.

Decisions locked in for this plan:
- **Both iOS and Android native apps** ship from v1 (not web-only).
- **Live location tracking is a first-class, always-on subsystem** during any active critical
  alert — not an afterthought bolted onto a text message. It starts the instant a dangerous
  reading fires, tracks continuously (preferring the watch's own GPS, since the watch is more
  likely to stay on the body than the phone), and is shared via an auto-updating link so a
  contact/responder can find the patient even if they are incapacitated and moving/wandering
  (see §4).
- **Before any call is placed, the watch and phone sound a maximum-attention alarm** (bypassing
  silent/Do Not Disturb where the OS allows it) and present the *conscious* user with an explicit
  choice — call the emergency contact, call 911, or dismiss — so the user stays in control
  whenever they're able to be. Automatic escalation only proceeds on its own if the user fails to
  respond, since an inability to respond to a maximum-volume critical alert during a dangerous
  reading is itself the strongest possible signal that the person is incapacitated and safety must
  take priority (see §5).
- **911 carries a real cost the user should know about in advance**: the call itself is free, but
  an ambulance dispatch/transport is often separately billed (commonly $940–$1,800+ in the US,
  partially insurance-covered). This is disclosed both at setup time and in the in-the-moment
  choice UI (see §5).
- **Glucose data source**: read via **Apple HealthKit** (Dexcom's own app writes near-real-time
  data there) rather than Dexcom's public REST API, which has a mandatory 1–3 hour delay. Android
  path needs a fallback (see §3.3).
- **Meal/insulin/exercise (`Event`) logging ships in v1 (Phase 1), not Phase 4.** It must be a
  routine, everyday habit for the patient and/or caregiver — logged proactively before/after each
  meal or dose — not something anyone is attempting for the first time during an emergency when
  the patient may be unconscious or unable to speak. The Phase 4 AI's "let me ask what he ate"
  follow-up (§8) is explicitly a **fallback for gaps in an already-existing log**, never the
  primary way this data gets captured.
- **Framework: Flutter for the iPhone app, Android phone app, and (optionally) the Wear OS watch
  app — but the Apple Watch app must be built natively in Swift/SwiftUI**, since Flutter has no
  watchOS support at all. Even on Flutter-supported platforms, the safety-critical background
  health/location/alerting code still needs native Swift/Kotlin plugin work underneath (see §3.4
  and §1.1 for the full app-count breakdown).
- **Compliance posture**: launch as a "wellness monitoring" tool with conservative, non-diagnostic
  language; ratchet up HIPAA/FDA rigor as the AI/medical-advice features mature (see §7).

---

## 1. System Architecture

```
┌────────────────────┐     ┌────────────────────┐
│  iOS App (Swift)     │     │ Android App (Kotlin)│
│  - HealthKit reader   │     │ - Health Connect     │
│  - Background delivery│     │ - Health Services    │
│    observers          │     │   PassiveListener    │
│  - Local rules engine │     │ - Local rules engine │
│    (fires alerts even │     │   (fires alerts even │
│    if backend is down)│     │   if backend is down)│
│  - Emergency UI/flow   │     │ - Emergency UI/flow  │
└──────────┬───────────┘     └──────────┬──────────┘
           │  HTTPS + OAuth2 (device-bound tokens)  │
           ▼                                         ▼
   ┌──────────────────────────────────────────────────────┐
   │                  Backend API (HIPAA-hosted)             │
   │  ─ Ingest service: normalize + dedupe readings           │
   │  ─ Rules/alerting engine: thresholds, rate-of-change,     │
   │    trend prediction ("projected to hit 300 in 15 min")   │
   │  ─ Escalation state machine (see §5)                      │
   │  ─ Live location tracking service (see §4)                 │
   │  ─ Dexcom OAuth token exchange (server-side, for the       │
   │    dashboard-only historical view / non-emergency data)   │
   │  ─ Encrypted document store (medical records, PDFs)         │
   │  ─ Immutable audit log (HIPAA, 6yr retention)               │
   │  ─ User/contact/consent management                          │
   └───────┬──────────────┬───────────────┬───────────────┬────┘
           │              │               │               │
           ▼              ▼               ▼               ▼
   ┌───────────────┐ ┌───────────┐ ┌───────────────┐ ┌───────────────────┐
   │ Web Dashboard  │ │ Live map   │ │ Notification/  │ │ AI/RAG layer        │
   │ (React/Next.js)│ │ share page │ │ Calling service │ │ (Phase 4)           │
   │ - trend history│ │ (tokenized,│ │ (Twilio Voice/  │ │ HIPAA-eligible LLM  │
   │ - contacts cfg │ │  short-    │ │ SMS)            │ │ + vector DB over    │
   │ - doc uploads  │ │  lived URL,│ │ + push (FCM/APNs)│ │ uploaded documents  │
   │                │ │  no login) │ │                │ │                    │
   └───────────────┘ └───────────┘ └───────────────┘ └───────────────────┘
```

**Key design principle:** the *phone* apps must be able to detect a critical event and act
(local push, call contact) **even if the backend is briefly unreachable**. Don't make the
emergency path depend on a round trip to your servers being fast — evaluate thresholds
on-device first, sync to backend for logging/AI/dashboard second.

### 1.1 App Inventory — how many separate apps are we actually building?

Counting distinct installable binaries/codebases (not counting the backend, which isn't
something a user installs):

| # | App | Platform | Framework | Notes |
|---|---|---|---|---|
| 1 | iPhone app | iOS | **Flutter** | Hosts HealthKit reads, alarms, escalation UI, dashboard |
| 2 | Apple Watch app | watchOS | **Native Swift/SwiftUI — no way around this** | Bundled inside the iOS app's Xcode project; auto-installs on the paired Watch when a user installs app #1. Talks to app #1 via `WatchConnectivity`. |
| 3 | Android phone app | Android | **Flutter** (same Dart codebase as #1) | Hosts Health Connect reads, alarms, escalation UI, dashboard |
| 4 | Wear OS app | Wear OS | **Flutter is actually viable here** (see §3.4) | A separate build target/module; auto-pushed to the watch via Play Store when app #3 is installed, similar packaging pattern to Apple Watch |
| 5 | Web dashboard | Browser | React/Next.js (or Flutter Web, see §3.4) | Not "installed" — accessed via URL |

So from a **user's perspective**, it's effectively **2 apps** ("the iPhone+Watch app" and "the
Android+Wear OS app") plus a website. From a **codebase-you-maintain perspective**, it's **4
client binaries**, of which Flutter can genuinely unify 3 of them (iPhone, Android phone, and
optionally the Wear OS watch face) into a single Dart codebase — but **the Apple Watch app
itself cannot be Flutter, full stop** (see §3.4 for why). Plus the backend/API service, which is
its own (6th) codebase.

---

## 2. Data Model (core entities)

- **User** — profile, DOB, emergency thresholds (customizable per doctor's guidance), timezone.
- **Device** — type (Apple Watch / Wear OS / Dexcom G6 / G7 / Dexcom ONE), external device ID,
  last-seen timestamp, connection status.
- **Reading** — `{ userId, deviceId, type: glucose|heartRate|hrv|spo2, value, unit, trend,
  recordedAt (device time), receivedAt (server time), source }`. Always store both timestamps —
  the gap between them tells you your real latency per source.
- **Alert** — `{ userId, ruleId, severity, triggeredAt, readingsSnapshot, status:
  active|acknowledged|escalated|resolved, acknowledgedAt, acknowledgedBy }`.
- **EmergencyContact** — name, phone, relationship, priority order, verified (via confirmation
  SMS/call at setup time — critical, don't let users add a wrong number that fails silently
  during a real emergency).
- **EscalationEvent** — full audit trail of an emergency: who/what was called, when, outcome
  (answered/no-answer/declined), for legal + product-improvement purposes.
- **LocationPing** — `{ userId, alertId, sourceDevice: watch|phone, lat, lon, accuracyMeters,
  recordedAt }`. A time series scoped to a single active `Alert`, powering the live-tracking
  share page (§4). Retained only for the duration of the alert plus a short audit window, then
  purged/archived per the data-retention policy — this is precise, continuous movement data and
  should not be kept indefinitely by default.
- **LocationShareLink** — tokenized, single-purpose, auto-expiring URL generated per escalation
  recipient (`{ alertId, recipientType: contact|bystander|dispatch, token, createdAt, expiresAt,
  lastOpenedAt }`), so every share is individually revocable and auditable.
- **UserConsentPreferences** — captured during onboarding, **while the user is lucid**, because
  the whole point of the auto-escalation path is that it must work even when the user *can't* be
  asked in the moment: `{ autoEscalateToBystander911Prompt: bool, acknowledgedAmbulanceBillingRisk:
  bool + timestamp, alarmResponseWindowSeconds, shareLiveLocationWithContacts: bool }`.
- **CaregiverAccess** — `{ patientUserId, caregiverUserId, relationship, permissions: [
  logEvents, viewLiveData, viewHistory, manageEmergencySettings ], invitedAt, acceptedAt }`. This
  is deliberately **separate from `EmergencyContact`** — being someone's emergency contact (a
  phone number to call in a crisis) and being a caregiver who logs meals/insulin on the patient's
  behalf day-to-day (§8) are different relationships with different permissions, and the same
  person is very often both. A caregiver with `logEvents` permission can open their own phone,
  select which patient they're logging for, and create an `Event` exactly as the patient would.
- **Event** — `{ userId, type: meal|insulinDose|exercise|symptom|note, value/description,
  carbsGrams?, insulinUnits?, loggedAt, loggedBy: patient|caregiver|aiConversation, source:
  manualEntry|dexcomEvents|aiFollowUp }`. This is the context layer raw `Reading`s can't provide
  on their own — without it, nothing (human or AI) can answer "why did glucose spike at 10am."
  **This is a v1/Phase 1 feature, not a Phase-4-only concern** (see the top-level decision above)
  — it's genuinely useful on its own for everyday diabetes management (a normal meal/dose diary),
  independent of whether the AI feature ever ships. Populate it via low-friction manual logging
  (quick-add UI, ideally a one-tap phone widget and/or watch complication — see §8) plus Dexcom's
  `/events` endpoint (carbs, insulin, exercise) as a secondary source. Critically, this table is
  also where an AI conversation's follow-up answers get written back to later (§8) — a caregiver
  telling the AI "he had pizza around 9:45" becomes a permanent, structured `Event`, not a
  one-off chat message that evaporates — but that AI path is the exception-handling fallback, not
  how this data is meant to be captured day-to-day.
- **MedicalDocument** — encrypted blob ref, type (allergy list, insulin regimen, endocrinologist
  notes, emergency care plan), OCR/parsed text (for AI retrieval later), uploadedAt.
- **ConsentRecord** — HIPAA authorization, Dexcom OAuth consent, HealthKit/Health Connect
  permission grants, each with timestamp + scope, since these can be revoked and you must respect
  that immediately.

---

## 3. Device Integration Details

### 3.1 iOS / Apple Watch
- Native Swift app requesting HealthKit read access to: blood glucose, heart rate, HRV,
  workout sessions.
- Register `HKObserverQuery` + `enableBackgroundDelivery(.immediate)` for each type at app
  launch (`didFinishLaunchingWithOptions`). Expect **1–60 min batching latency** from iOS itself
  — this is an OS limitation, not a bug in your code.
- For the tightest latency during an active/at-risk period (e.g., user just got a high alert),
  start a **watchOS workout session** in the background — this keeps sensors sampling
  continuously instead of relying on batched delivery.
- Glucose specifically: the Dexcom G6/G7 iPhone app writes EGVs into HealthKit directly (user
  must enable this in the Dexcom app's settings) — read from there instead of Dexcom's REST API.

### 3.2 Android / Wear OS
- Native Kotlin app using **Health Connect** (phone-side aggregated store) and **Health Services
  `PassiveMonitoringClient`** (watch-side, for heart rate) via a `PassiveListenerService`.
- Data is delivered in **batches, not a continuous stream** — design your rules engine to be
  robust to bursty, out-of-order-by-arrival-but-timestamped data (always sort/evaluate by the
  reading's own timestamp, not receipt time).
- Requires `READ_HEALTH_DATA_IN_BACKGROUND` (and legacy `BODY_SENSORS_BACKGROUND` for older Wear
  OS versions) permission — Android will show the user an explicit permission prompt; plan your
  onboarding UX around this.

### 3.3 Dexcom (the hard one)
- **Does Dexcom write glucose into Android's Health Connect the way it writes into Apple
  HealthKit?** This needs verification during technical spike #1 (see roadmap) — Dexcom's
  Android app support for Health Connect glucose export has historically been inconsistent by
  region/app version. **Do not assume parity with iOS; verify with a real G6/G7 + test Android
  device before committing to the architecture.**
- If Android Health Connect glucose write-through isn't reliably available, fallback options in
  priority order:
  1. Use Dexcom's **Share/Follow** feed if there's an unofficial-but-stable pattern other health
     apps use (verify ToS compliance — don't build on reverse-engineered private APIs for a
     medical product; this is a liability and reliability risk).
  2. Use the official **Dexcom REST API** for Android users, clearly disclosing the 1-3hr delay
     in that platform's UI, while iOS gets the faster HealthKit path. Not ideal (feature parity
     gap) but honest and compliant.
  3. Pursue the **Dexcom commercial/Real-Time partnership** (apply via Dexcom's Partnership
     Interest Questionnaire) — gives lower latency access but requires a signed Data Licensing
     Agreement and Dexcom review (budget weeks-to-months, not a v1 dependency).
- Either way: **all Dexcom API calls happen server-side**, never from the client, and tokens are
  encrypted at rest. Dexcom's OAuth flow requires the user to explicitly grant a HIPAA
  authorization during connect — build this into onboarding, not as an afterthought.

### 3.4 Framework Choice: Flutter vs. Native

**Short answer: yes for the phone apps (and even the Wear OS watch app), no for the Apple Watch
app.** Details:

- **iPhone + Android phone apps → Flutter works well.** A single Dart codebase can share ~70-85%
  of the UI and business logic (dashboard, contact management, document upload, the alarm/choice
  screens, settings) across both platforms. This is the layer where Flutter gives you the most
  real leverage — a smaller team can build and maintain both phone apps together instead of two
  fully separate native codebases.
- **But the safety-critical, deeply OS-specific pieces still require native plugin code
  (platform channels), not pure Dart:**
  - HealthKit background observers + Critical Alerts entitlement wiring (iOS side)
  - Health Connect / Health Services background reads + Do-Not-Disturb-bypass/full-screen-intent
    notifications (Android side)
  - Continuous background location during an active alert (both platforms)

  Off-the-shelf Flutter packages exist for all of these (`health`, `awesome_notifications`,
  `flutter_background_geolocation`/similar), but given how safety-critical this exact
  functionality is, **plan to budget native engineering time to write or heavily vet these
  plugins** rather than trusting a community package at face value — this is precisely the part
  of the app where "close enough" background delivery behavior isn't acceptable, and there are
  documented real-world inconsistencies with some existing HealthKit-in-Flutter packages
  (missing background delivery support, unreliable heart-rate observer callbacks). This means
  Flutter reduces *how much* native code you write, but does not reduce it to zero — you'll still
  want a Swift and a Kotlin developer on the team, not just Dart developers.
- **Apple Watch app → cannot be Flutter, no exceptions.** Flutter's engine has never compiled to
  watchOS and there is no announced plan for it to (confirmed as of Fluttercon EU 2025 talks on
  the topic). The standard, only pattern is: build the watch app natively in Swift/SwiftUI as its
  own target inside the same Xcode project, and bridge data between it and the Flutter iPhone app
  using Apple's `WatchConnectivity` framework (community Dart packages exist to wrap this bridge
  from the Flutter side, e.g. `flutter_watch_os_connectivity`).
- **Wear OS app → Flutter is genuinely viable**, because a Wear OS app is architecturally "just
  an Android app" under the hood. Packages like `wear_plus` (round/square screen shape,
  always-on/ambient mode) and `wearable_rotary` (crown/bezel input) let you build the actual watch
  face UI in Flutter. The passive background heart-rate listening service still needs a small
  native Kotlin `PassiveListenerService` behind a platform channel, same caveat as above.
- **Web dashboard → could technically be Flutter Web too** (same Dart codebase, "write once, ship
  everywhere" story), but for a data/chart-heavy, HIPAA-conscious dashboard, a dedicated
  React/Next.js stack is still the more common and better-supported choice (smaller bundle sizes,
  more mature accessibility/SEO tooling, broader hiring pool). Worth revisiting once the core
  mobile apps are stable if unifying further becomes a priority.

**Net effect on team/codebase count:** instead of 4 fully separate native codebases (Swift phone
+ Swift watch, Kotlin phone + Kotlin watch), Flutter lets you collapse this to **2 codebases**: one
Flutter codebase covering the iPhone app, Android phone app, and (optionally) the Wear OS watch
UI, plus one native Swift codebase for the unavoidable Apple Watch app — still backed by
native Swift/Kotlin plugin work underneath the Flutter layer for the health-data and
alarm/location primitives specifically.

---

## 4. Live Location Tracking Subsystem

This is a first-class subsystem, not a feature of the text message — it exists precisely for the
scenario you flagged: **the patient may be unconscious, disoriented, or wandering outside, and
may not have their phone on them even if they have their watch.** The design goal is that by the
time anyone (a contact, a bystander, or eventually a dispatcher) is looking at a map, that map is
already live and has been updating since the moment the danger was first detected — nobody should
ever be starting from a cold, "where do I even begin looking" position.

**When it starts:** the instant an `Alert` enters the `active` state (i.e., the moment a critical
rule fires) — not when a message is sent, not when a contact is called. Tracking and alerting are
decoupled: location capture begins immediately and unconditionally; who ends up seeing that
location is a separate, later decision made by the escalation flow (§5).

**Which device provides location — this matters a lot for your specific scenario:**
- A phone left at home while the patient wanders outside is a real, common failure mode. **Prefer
  the watch's own GPS when the watch model has independent connectivity** (cellular Apple Watch /
  cellular or Wi-Fi-capable Wear OS) so location keeps flowing even if the phone is out of
  Bluetooth range or left behind entirely.
- If the watch is Bluetooth-only (no independent cellular/Wi-Fi), it can still record GPS pings
  locally, but they can only reach your backend once the watch is back in range of the paired
  phone — flag this as a real gap during onboarding ("for the most reliable location tracking
  during an emergency, we recommend a cellular watch model") rather than silently overpromising.
- Use the phone's GPS as the second source whenever the phone is present; store both streams and
  let the live-tracking page simply show the most recent, most accurate ping regardless of source.

**Update cadence:** normal background monitoring uses the platform's standard efficient/batched
location APIs, but **the moment an `Alert` goes active, the app switches to a high-frequency
continuous tracking mode** (e.g., every 5–15 seconds) for the duration of the emergency:
- **iOS**: `CLLocationManager` with `allowsBackgroundLocationUpdates = true`,
  `pausesLocationUpdatesAutomatically = false`, and the `location` background mode declared —
  this keeps GPS active and shows the (expected, transparent-to-the-user) blue "location in use"
  status pill.
- **Android**: a **foreground service** with `foregroundServiceType="location"`, requiring
  `ACCESS_BACKGROUND_LOCATION` (Android 10+) — this surfaces a persistent "sharing your location"
  notification, which is a good thing here: it's honest about what's happening during a real
  emergency, not something to hide.
- Both platforms' visible indicators are a feature, not a bug, for this use case — if the alarm
  turns out to be a false alarm, the user immediately sees that location sharing is active and can
  cancel it along with the rest of the alert.

**How it's shared:** every outbound emergency communication (contact SMS, bystander 911 text, web
dashboard) includes a **`LocationShareLink`** — a tokenized, no-login-required URL to a page your
backend serves that keeps polling/streaming new `LocationPing`s and re-renders the map live (the
same UX pattern as Apple Find My / Life360 "share live location" links). Because the patient may
be actively moving (wandering, being moved by a bystander, in transit), this live-refresh
behavior — not a single static pin — is the whole point.

**Lifecycle & privacy:** each `LocationShareLink` is single-purpose (one per alert per recipient),
auto-expires a short, configurable time after the alert is marked `resolved`, and every open/view
is logged. Retain raw `LocationPing` history only long enough for audit/quality purposes, then
purge — continuous precise movement history is unusually sensitive data and shouldn't be kept
indefinitely by default.

---

## 5. Emergency Escalation State Machine

The key change from a naive design: **before anyone is called, the watch and phone try hard to
get the user's own attention first**, because a person experiencing early hyper/hypoglycemia
symptoms is very often still conscious but distracted, drowsy, or hasn't noticed a normal
notification — and if they *are* conscious, they should be the one deciding whether this
escalates to a phone call to their sibling or to 911, including being reminded that a 911
response can carry a real ambulance bill. Automation only takes over unilaterally when the
person demonstrably can't respond — which is itself the clearest possible signal of a true
emergency.

```
[Rule fires: e.g. glucose > 300 rising, or < 55 falling]
        │
        ▼
[Live location tracking subsystem activates immediately, unconditionally] (§4)
        │
        ▼
[Maximum-attention alarm fires simultaneously on watch + phone:
   iOS   → Critical Alert (bypasses mute switch, silent mode, and Focus/DND — requires Apple's
           Critical Alerts entitlement, a manually-reviewed request explicitly for life/safety/
           health apps) + strong watch haptic (Taptic Engine) pulses + watch speaker sound
   Android → alarm-category, high-priority notification requesting Do-Not-Disturb bypass +
           full-screen intent where the OS/Play Console policy allows it (restricted to
           alarm/calling-style apps — request this classification explicitly) + Wear OS
           vibration/sound, with a heads-up notification as the guaranteed fallback if full-screen
           intent isn't granted]
        │
   ┌────┴─────────────────────────────────┐
   │                                       │
[User responds within the                 [No response within the
 confirmation window, e.g. 60–90s]         confirmation window]
   │                                       │
   ▼                                       ▼
[Full-screen, plain-language choice        [Treated as an incapacitation signal — the
 screen — the user stays in control:        automated ladder below proceeds on its own,
                                             because someone unable to respond to a
  "Your glucose is critically high           maximum-volume/haptic critical alert during
   (312 mg/dL and rising)."                  a dangerous reading cannot meaningfully
                                              "stay in control" anyway, and the earlier
  [ Call Sarah (sister) ]                    onboarding-time consent (§2,
  [ Call 911 — note: this may result          UserConsentPreferences) is what authorizes
    in a separate ambulance bill, even        the app to act on their behalf here]
    though the 911 call itself is free ]
  [ I'm okay — dismiss this alert ]
                                                        │
   │                                                    ▼
   ▼                                       [Auto-call + SMS Emergency Contact #1 via
[User's explicit choice executed            Twilio — message includes current glucose,
 immediately, logged to EscalationEvent]    trend, and the live LocationShareLink from §4]
                                                        │
                                                        ▼
                                            [No answer within M seconds] → try Contact #2,
                                             #3... in configured priority order
                                                        │
                                                        ▼
                                            [All contacts exhausted/unreachable] → surface
                                             the bystander screen: "Call 911" (primary) and
                                             "Text 911" (secondary, see below) side by side,
                                             with the live LocationShareLink already active
                                             and included in the pre-filled 911 text
                                                        │
                                                        ▼
                                            [Optional, Phase 3+: RapidSOS-style emergency
                                             data push so a placed 911 call/text is paired
                                             with rich location + condition context automatically]
```

### Call vs. Text to 911 — which to surface, and how

Both are offered, but they are **not equivalent**, and the UI copy should reflect that:

- **Voice call is the default/primary button.** It's universally supported, and every modern
  iPhone/Android automatically transmits precise GPS location (via **AML — Advanced Mobile
  Location**, accurate to 5-50m) the instant an emergency call connects. This location handoff
  is a system-level feature — your app doesn't need to (and can't) do anything extra to enable it.
- **Text-to-911 is a secondary/fallback button**, framed per its actual intended use (FCC
  guidance: "call if you can, text if you can't" — for when speaking is unsafe or impossible).
  Reasons it's secondary, not primary:
  - **Coverage isn't universal** — only PSAPs that have opted in support it (check the [FCC
    Text-to-911 Registry](https://www.fcc.gov/general/psap-text-911-readiness-and-certification-form)).
    Unsupported areas trigger an automatic carrier "bounce-back" reply telling the user to call
    instead — the app should detect a bounce-back-style auto-reply and immediately re-surface the
    Call button.
  - **AML does NOT activate for text-to-911** — only for voice calls. So texting does not give
    the dispatcher better/faster automatic location; if anything it's worse unless the PSAP has
    its own separate location solution. **We must manually embed location as plain text/coordinates
    in the message body** — don't rely on any automatic mechanism.
  - Follow FCC best practice for the pre-filled message: plain language, no emojis/abbreviations,
    put the emergency type + address/GPS coordinates in the very first message (some PSAP
    terminals can't render links, attachments, or handle multi-part follow-ups well). Include a
    live-tracking link as a bonus, not a load-bearing element.
  - **Automation differs by OS**: Android *can* technically send an SMS without the user tapping
    Send (`SmsManager` + the standard, user-grantable `SEND_SMS` permission — no special
    privileged permission required, unlike calling). **iOS cannot send any SMS without the user
    tapping "Send" in the native compose sheet** — this is a hard, undocumented-rationale Apple
    restriction with no workaround. So on iOS, "Text 911" always opens a pre-filled compose sheet
    for a human to tap Send; on Android it *could* be sent automatically, but given the risk of a
    silently-failed/bounced text with no way to know a human never saw it, **recommend requiring
    a human tap on both platforms for v1** — treat full automation as a later hardening decision,
    not a v1 default.

### Real-time location sharing — where it actually shines: the emergency contact, not 911

Since a single SMS can't "live update," and 911's own location channel (AML) only fires on calls,
the place a **live-updating location link** adds the most real value is the message sent to the
**human emergency contact** (Phase 2), not the 911 text — see §4 for the full subsystem design.
The Twilio SMS to the contact includes the `LocationShareLink` alongside the glucose reading and
situation summary, and it keeps updating live as long as the alert stays active, which is exactly
what matters if the patient is moving/wandering while incapacitated.

### On the ambulance-billing disclosure

The "Call 911" option in the choice screen explicitly says a 911 call is free but a **dispatched
ambulance/transport is often separately billed** (commonly $940–$1,800+ in the US; insurance may
cover part, and ground ambulance rides are frequently out-of-network even for insured patients).
This keeps the conscious user genuinely informed, not just nudged toward the highest-friction
option. Two important nuances:
- This disclosure **must also be shown and explicitly acknowledged during onboarding**
  (`UserConsentPreferences.acknowledgedAmbulanceBillingRisk`), because the automated,
  no-response fallback path (right side of the diagram above) cannot ask the user in the moment —
  their informed consent for "yes, still escalate all the way to a bystander 911 prompt if I'm
  unresponsive, even knowing there might be a bill" has to be captured in advance, while they're
  lucid.
- Never let cost framing slow down the *automated* incapacitation path — the billing note is a
  courtesy for the conscious, choosing user, not a deterrent gate for the unconscious-fallback
  case, where safety must unambiguously win.

Every transition (alarm fired, user choice, each call/text attempt, each outcome) is logged to
`EscalationEvent` — this is both a safety audit trail and your best defense in the (inevitable,
for this category of product) liability conversations.

**Important UX safety note:** always give the *user* a fast, obvious way to cancel a false
alarm (e.g. sensor glitch) right from the alarm/choice screen itself — but the confirmation
window should be short. Getting this balance right (not annoying, not dangerously slow) is
genuinely one of the hardest UX problems in this product and deserves real user testing with
actual T1D/T2D patients, not just internal guessing.

---

## 6. Tech Stack Recommendation

| Layer | Recommendation | Why |
|---|---|---|
| iPhone app | **Flutter** (Dart) + native Swift plugins for HealthKit/Critical Alerts/background location | Shares codebase with Android phone app; native plugins for the safety-critical bits (§3.4) |
| Apple Watch app | **Native Swift/SwiftUI** (no Flutter option exists) + `WatchConnectivity` bridge to the Flutter iPhone app | Flutter has no watchOS engine support (§3.4) |
| Android phone app | **Flutter** (same Dart codebase as iPhone app) + native Kotlin plugins for Health Connect/DND-bypass/background location | Shares codebase with iPhone app (§3.4) |
| Wear OS app | **Flutter** (`wear_plus`, `wearable_rotary`) + a small native Kotlin `PassiveListenerService` plugin for background heart rate | Wear OS is architecturally "just Android," so Flutter works here unlike watchOS (§3.4) |
| Critical alerting (iOS) | `com.apple.developer.usernotifications.critical-alerts` entitlement (apply early — manual Apple review, budget days-to-weeks) | Only way to bypass mute/Focus/DND on iOS |
| Critical alerting (Android) | Alarm-category notification channel + `bypassDnd` (after `requestNotificationPolicyAccess`) + full-screen intent (declare alarm/calling use case in Play Console) | Needed to reliably wake/alert the user |
| Background location | iOS `CLLocationManager` (`allowsBackgroundLocationUpdates`) / Android foreground service (`ACCESS_BACKGROUND_LOCATION`, `foregroundServiceType=location`) | Powers the live-tracking subsystem (§4) |
| Backend | Node.js/TypeScript or Python (FastAPI) on AWS/Azure/GCP with a signed BAA | All three offer HIPAA BAAs |
| Database | Postgres (RDS/Cloud SQL with encryption at rest) | Relational fits the audit/consent model well |
| Realtime/push | FCM (Android) + APNs (iOS) for alerts; WebSocket or SSE for the live dashboard and the live-tracking share page | Standard, reliable |
| Calling/SMS | Twilio Voice + Programmable SMS (Twilio offers a BAA) | Mature, well-documented, HIPAA-eligible |
| Emergency routing (Phase 3+) | RapidSOS Emergency Data or similar PSAP-integration partner | Only realistic way to get rich data to 911 |
| Document storage | S3/Blob with SSE-KMS encryption, separate bucket/account from app data | HIPAA data segregation best practice |
| AI (Phase 4) | Azure OpenAI (BAA available) or AWS Bedrock (BAA available) + a vector DB (pgvector/Pinecone with BAA) | Must be HIPAA-eligible tier, not consumer API |
| Audit logging | Append-only log table or dedicated service (e.g., AWS CloudTrail + app-level log) | 6-year retention requirement |

---

## 7. Compliance Roadmap ("wellness-first" posture)

**v1 (wellness monitoring, not diagnostic):**
- Clear in-app disclaimers: "This app supports awareness of your glucose trends. It does not
  replace medical advice, diagnosis, or treatment. Always follow your doctor's guidance and call
  911 in an emergency."
- Still encrypt PHI at rest/in transit and keep an audit log from day one — retrofitting this
  later is far more expensive than building it in from the start.
- Sign BAAs with your cloud host and Twilio before any real user data flows through them.
- Get a qualified health-tech/privacy lawyer to review your onboarding consent flow and Terms
  before public launch — this is not optional for a product in this category, budget for it
  early rather than late.

**As features grow (AI recommendations, automated escalation decisions):**
- Re-evaluate FDA SaMD classification — the more the AI moves from "showing data" to
  "recommending clinical action," the more scrutiny applies. A regulatory consultant should
  review the Phase 4 AI feature set specifically before it ships. **Note: because the Phase 4 AI
  is caregiver-facing, not clinician-facing, it does not qualify for FDA's "non-device CDS"
  exemption at all** (that exemption is restricted to software used by a healthcare
  professional) — plan for a real FDA SaMD pathway, not a lighter-touch review (see Phase 4 in §8
  for detail).
- Full HIPAA technical safeguard checklist: MFA, RBAC, session timeouts, encrypted backups,
  breach-notification runbook (≤60 days).
- Any LLM provider must have a signed BAA and an explicit no-training-on-PHI clause.

---

## 8. Phased Roadmap

**Phase 0 — Foundations & spikes (2-4 weeks)**
- Technical spike: confirm Dexcom → HealthKit write-through behavior on a real device; confirm
  (or rule out) Dexcom → Health Connect on Android.
- Stand up backend skeleton, auth, encrypted Postgres, BAA paperwork started with cloud host.
- Set up Dexcom developer sandbox account + OAuth flow.
- **File Apple's Critical Alerts entitlement request immediately** — it's manually reviewed and
  can take days to weeks; you want the answer long before you need it in Phase 2.

**Phase 1 — Core monitoring + everyday event logging (7-11 weeks)**

Event logging is pulled to the **front** of this phase, ahead of dashboard polish — a habit that
doesn't exist yet by the time it's "nice to have" never gets built. Priority order within Phase 1:

1. **`Event` quick-log UI first** (see full interaction design below) — meals, insulin doses,
   exercise, symptoms, loggable by the patient or by a caregiver on the patient's behalf
   (`CaregiverAccess`, §2).
2. iOS app: HealthKit auth, background observers, local rules engine, basic push alerts.
3. Android app: Health Connect/Health Services auth, passive listener, same rules engine parity.
4. Backend ingest + storage; Dexcom `/events` sync as a secondary, automatic source alongside
   manual entries.
5. Basic web dashboard (history charts, device connection status) — deliberately last, since it's
   the least time-sensitive piece for actually building the logging habit.
- No emergency calling yet — just reliable data, event logging, and alerting.

#### Quick-log interaction design — ranked by friction, fastest first

The core design principle: **the realistic ceiling for a habit someone maintains multiple times a
day, forever, is a few seconds.** If logging a meal takes as long as texting a friend, it will
stop happening within a week. So offer several entry points, ordered from lowest to highest
friction, and let the in-app detailed form be the exception, not the default:

```
1. Voice (near-zero friction, no screen needed)
   "Hey Siri, log 45 carbs"  /  "Hey Google, log lunch, about 40 carbs"
   → iOS: App Intents (Siri Shortcuts)   → Android: App Actions
   Parses a number + optional description, creates an Event immediately, confirms with a single
   spoken/haptic acknowledgment. No app needs to open at all.

2. Watch complication / tile (~2 taps, <10 seconds)
   Tap complication → radial quick-menu: [ Meal | Insulin | Exercise | Symptom ]
   → tap one → scroll the crown/bezel to a carb/unit value (large preset chips: 15g / 30g / 45g /
     60g, or a scroll wheel for exact values) → tap to confirm → strong haptic tick as feedback.
   Designed to be doable one-handed, e.g. mid-meal, without breaking conversation/eating.

3. Phone home-screen widget (~2-3 taps)
   Widget shows the day's last few Events + big [+Meal] [+Insulin] [+Exercise] buttons.
   Tapping one opens a minimal bottom-sheet (not a full screen/form) with the same preset-chip
   pattern as the watch, plus an optional photo-of-the-meal attach (useful context for later
   review — by the patient, a doctor, or eventually the AI — without requiring precise carb math
   in the moment).

4. Notification inline quick-action (contextual, ~1 tap)
   E.g., a gentle scheduled nudge around usual mealtimes ("Just ate? Log it in one tap") with
   inline preset buttons directly on the notification/lock screen — no app launch required.

5. In-app detailed entry (full friction, fully optional)
   The only path that opens a real screen/form: exact grams, meal description/photo, insulin
   type + units + injection site, exercise duration/intensity, free-text notes. This is for
   people who *want* to log thoroughly (useful for their own tracking or their endocrinologist),
   not the default expectation for daily compliance.

6. Caregiver-side logging (any of the above, on behalf of the patient)
   A caregiver with `CaregiverAccess.logEvents` permission sees a patient-picker at the top of
   their own app/widget ("Logging for: Dad") and otherwise uses the exact same fast flows above —
   this directly supports logging before or after the patient eats, by whichever of them is in a
   better position to do it in the moment.
```

Every entry point writes the same underlying `Event` record — the multiple front-ends exist
purely to remove friction, not to create different data shapes. Defaults matter here: assume
"now" as the timestamp but make it trivially adjustable (a simple +/- time stepper) for the very
common case of logging a few minutes after the fact.

**Phase 2 — Alarm, live location & emergency contact escalation (6-9 weeks)**
- Build the maximum-attention alarm on both platforms (Critical Alerts on iOS, alarm-category/
  full-screen-intent on Android), watch haptics/sound, and the confirmation-window choice UI.
- Build the live location tracking subsystem end-to-end (§4): high-frequency tracking mode,
  `LocationPing` ingestion, tokenized `LocationShareLink` pages with live map refresh.
- Emergency contact CRUD + verification flow; onboarding flow that captures
  `UserConsentPreferences` (including the ambulance-billing acknowledgment) while the user is
  lucid, *before* it's ever needed.
- Twilio Voice/SMS integration, full escalation state machine, full audit logging.
- Extensive QA on: the alarm actually waking a drowsy/distracted user, the cancel/false-alarm
  flow, and the no-response → automatic escalation path — with real patient input, not just
  internal testing.

**Phase 3 — 911-adjacent integration (4-8 weeks, partner-dependent)**
- Evaluate/contract with RapidSOS or equivalent.
- One-tap pre-filled "Call 911" / "Text 911" bystander UI wired to the already-live
  `LocationShareLink`, condition summary hand-off.

**Phase 4 — AI emergency co-pilot (8-12+ weeks, highest regulatory scrutiny)**
- Document upload + OCR/parsing pipeline.
- HIPAA-eligible LLM + RAG over medical documents + live vitals.
- Guided-input flow ("ask the bystander to take blood pressure") with conservative, clearly
  sourced guidance — this feature specifically should go through legal/regulatory review before
  launch given it approaches clinical decision support.

**What this AI actually needs to be, technically:** not a static report generator or a plain
document-Q&A bot, but a **conversational, tool-using agent**:
- **Function/tool-calling access** to your backend — glucose/vitals history (`Reading`), the
  event log (`Event`), uploaded `MedicalDocument`s, and current live data — so it can query
  structured data directly instead of only retrieving pre-chunked text.
- **An anomaly → clarify → log loop**: notice something like a 10am glucose spike, check whether
  an `Event` already explains it (a logged meal, missed insulin dose), and if not, **ask the
  caregiver directly** ("what did he eat around then?") rather than guessing — then write the
  caregiver's answer back as a new structured `Event`, not just a transient chat message. This
  means every real conversation makes the patient's record richer for next time and for their
  actual doctor, not just for that one moment.
- **Multi-turn session state scoped to a specific incident/`Alert`**, so the AI remembers what
  it already asked and answered within that conversation instead of re-asking or losing context.
- The same "ask the bystander to take blood pressure, then reason from that + live glucose"
  pattern described in your original vision is this exact loop, generalized: gather what's
  missing, reason over the full picture, respond.

**Regulatory note specific to this feature (sharper than the general §7 guidance):** the FDA's
Clinical Decision Support software guidance (finalized January 2026) draws a hard line: the
"non-device CDS" exemption that lets some decision-support software skip FDA medical device
regulation **only applies to software intended for a healthcare professional** who can
independently review the reasoning. FDA's own guidance explicitly states that **patient- and
caregiver-facing symptom checkers and AI health assistants "have always been considered
devices,"** regardless of that exemption. Since this feature is explicitly aimed at a family
caregiver (not a clinician), it does not get to attempt the lighter-touch exemption argument at
all — treat this as a real FDA Software-as-a-Medical-Device pathway from the start of Phase 4
planning, not a "maybe we're exempt, let's ask a lawyer" open question.

---

## 9. Open Items / Next Decisions

1. **Verify Dexcom-to-Health-Connect behavior on Android** — this determines whether Android
   gets full latency parity with iOS or needs a disclosed-delay fallback (§3.3).
2. **Decide how hard to push for a cellular watch requirement/recommendation** — since a
   Bluetooth-only watch can't relay live location without the phone nearby, decide whether v1
   requires, strongly recommends, or just gracefully degrades for non-cellular watch models (§4).
3. **Decide on RapidSOS (or equivalent) timing** — evaluate cost/contract lead time early even
   though it's a Phase 3 feature, since partner onboarding can take a while.
4. **Line up health-tech legal counsel** for BAA templates, consent flow (including the
   ambulance-billing acknowledgment and the auto-escalation-when-unresponsive consent), and Terms
   of Service before any real (non-test) user PHI is collected.
5. **Recruit a few real T1D/T2D patients (or a diabetes educator/endocrinologist) for early UX
   feedback** on the alarm intensity, confirmation window length, and escalation flow — this is a
   domain where a "correct-on-paper" UX can still be dangerously wrong in practice (alert fatigue,
   panic during a real low, an alarm too easy — or too hard — to dismiss while symptomatic, etc.).
6. **Confirm the Flutter decision with a hiring/skills lens** — Flutter still requires a real
   Swift developer (for the Apple Watch app + iOS native plugins) and a real Kotlin developer (for
   Android native plugins, and Wear OS's background service). Make sure "we're using Flutter"
   doesn't get misread internally as "we don't need native mobile engineers" — you still do, just
   for a narrower, more concentrated set of problems (§3.4).

---

## 10. Implementation Status

**Project:** `App\vitalink\` — Flutter, package name `vitalink`, bundle identifier
`com.vitalink.app` (Android namespace/applicationId and iOS `PRODUCT_BUNDLE_IDENTIFIER` both set;
display name "VitaLink" on both platforms).

**Built so far (first vertical slice of Phase 1's #1 priority — event quick-logging):**
- `lib/models/event.dart` — the `Event` model from §2 (meal / insulinDose / exercise / symptom /
  note, `loggedBy` patient-or-caregiver, `source` reserved for the future Dexcom-sync and
  AI-follow-up paths).
- `lib/data/app_database.dart` + `event_repository.dart` — local-first SQLite storage (via
  `sqflite`), matching the plan's principle that logging/alerting must work with no backend at
  all yet, not just "when the backend is briefly unreachable."
- `lib/features/quick_log/quick_log_sheet.dart` — the low-friction quick-add flow from §8's
  quick-log interaction design: type selector, preset chips (carbs/units/duration/symptoms)
  instead of a form, an optional description field, a patient-vs-caregiver toggle, and a time
  stepper for logging a few minutes after the fact.
- `lib/features/home/home_screen.dart` — today's log timeline + the four quick-add buttons
  (Meal/Insulin/Exercise/Symptom), i.e. the in-app equivalent of the "phone widget" tier of the
  friction ladder in §8.
- `lib/theme/app_theme.dart` — calm, clinical-but-approachable Material 3 theme.
- A widget test (`test/widget_test.dart`) using `sqflite_common_ffi` (needed because plain
  `sqflite` only works via a real Android/iOS platform channel, not in the host test runner).
  `flutter analyze` is clean and the test passes.

**Explicitly not built yet (intentionally, to keep this slice small and verifiable):**
- HealthKit / Health Connect integration (§3) — the actual glucose/vitals ingestion.
- The alarm + escalation state machine (§5), live location subsystem (§4), Twilio integration,
  and the backend/API entirely — none of this exists yet; today's app is 100% local/offline.
- The three higher-friction/lower-friction quick-log entry points from §8 that need native
  platform work: Siri/App-Intents voice logging, an actual OS home-screen widget (as opposed to
  the in-app quick-add buttons built so far), and a Wear OS/watch complication.
- The Apple Watch native Swift target and the Wear OS Flutter module (§3.4) — this repo currently
  only contains the phone-side Flutter app.

**Known environment note:** `flutter` was installed to `C:\Users\koofy\dev\flutter\bin`, which is
on PATH for interactive PowerShell sessions but not yet for the system/user environment variable
picked up by every process — worth permanently adding it to your User `PATH` if you're running
`flutter` commands directly outside of this chat.

**Verification status:** `flutter analyze` → no issues. `flutter test` → passing. Not yet run on
a real device/emulator in this session — no Android emulator is configured on this machine yet
(`flutter emulators` reports none available), and `sqflite` doesn't run on the Windows-desktop or
web targets since it's a mobile-only plugin by design (matching the plan's "must be a native
phone app" conclusion from §1.1). Next concrete step: set up an Android emulator (or plug in a
physical device) to actually see the UI running.

---

## Appendix A — Why apps can't silently auto-dial 911

- **Android**: silent emergency dialing requires the `CALL_PRIVILEGED` permission, which is
  restricted to apps signed with the device's system firmware key or preloaded as a system app —
  not obtainable for a normal Play Store app.
- **iOS**: there is no public API to place a phone call programmatically at all.
- **NENA (911 standards body)** guidance explicitly warns against automated calls without a live
  human on the line, since dispatchers need real-time information, and some jurisdictions
  restrict/penalize automated PSAP-trunk calls.
- The realistic, still very strong pattern used by Apple/Google's own Fall Detection and by
  medical-alert (PERS) companies: escalate to a human contact automatically, and make the 911
  call as close to one-tap/impossible-to-miss as possible for a human to complete, optionally
  paired with a data-only backend integration (RapidSOS) that hands dispatchers context the
  instant the call connects.

## Appendix B — Why we still prefer "Call 911" over "Text 911" as the primary path

- **Text-to-911 is opt-in per PSAP** and not available everywhere; unsupported areas silently
  bounce back a "please call instead" auto-reply from the carrier, not from your app — your app
  must watch for this and re-prompt calling immediately.
- **AML (Advanced Mobile Location)** — the system feature that gives 911 dispatchers precise,
  automatic GPS location — **only activates on voice emergency calls, never on text-to-911**.
  This is the opposite of the intuition that "text = easier to attach location data."
- Because of this, our design uses **voice call as the primary emergency button** and **text as a
  secondary/parallel option**, styled after the FCC's own "call if you can, text if you can't"
  guidance, with location manually embedded as plain coordinates in the text body (not relied
  upon via any automatic OS mechanism).
- A **live-updating location link** is a genuinely strong feature — just aim it at the **human
  emergency contact**, where modern smartphones and app-based map rendering make it reliable,
  rather than at the 911 text, where PSAP terminal capabilities vary widely and cannot be assumed.
