# Hand Off — iOS app (SwiftUI)

A native iPhone/iPad version of your Figma Make prototype, with real two-step sign-in and a real database.

## What's inside

```
HandOff.xcodeproj         ← double-click to open in Xcode
HandOff/
  App/                    app entry, sign-in state, Face ID lock
  Auth/                   sign in / create account, two-step setup and verify
  Substitute/             Today, Schedule, Reports, lesson detail, end-of-day report
  Teacher/                Sub plans, the "nothing missing" checklist editor, reports received
  Shared/                 account sheet, files preview, report view
  Models/                 data types and the readiness checklist rules
  Services/               SupabaseBackend (real), DemoBackend (sample data)
  UI/Theme.swift          colors and small components
  Config.swift            ← paste your Supabase URL and key here
supabase/schema.sql       ← run once in Supabase to create the database
```

## 1. Try it right away (demo mode, no setup)

1. Install **Xcode 16 or newer** from the Mac App Store.
2. Double-click `HandOff.xcodeproj`. Xcode downloads the Supabase package automatically (first time takes a minute).
3. Pick an iPhone simulator at the top and press **▶ Run**.
4. Tap one of the demo accounts on the sign-in screen:
   - **Substitute**: alex.johnson@school.edu / Handoff2025
   - **Teacher**: victoria.chen@school.edu / Classroom2025
5. For the two-step code, use **123456**, or scan the QR code with a real authenticator app and use its code (both work in demo mode).

Demo data lives in memory and resets when you quit the app.

## 2. Connect the real database (Supabase, free tier is fine)

1. Create a project at <https://supabase.com> → **New project**.
2. Open **SQL Editor → New query**, paste all of `supabase/schema.sql`, and press **Run**.
   It creates the tables, the security rules, and a private file bucket.
3. Go to **Project Settings → API** and copy the **Project URL** and the **anon public** key into `HandOff/Config.swift`.
4. *(Optional, for faster testing)* **Authentication → Sign In / Providers → Email**: turn off "Confirm email" so new accounts can sign in immediately.
5. Run the app, choose **Create an account**, and pick Teacher or Substitute. On first sign-in you'll set up an authenticator app (Apple Passwords, Google Authenticator, 1Password…).
6. As a teacher, tap **+ → Start from example** to get a full sample plan, then assign your substitute account by email and share.

Two-step sign-in (TOTP) is on by default in every Supabase project, so no setting is needed for it.

### How the data is protected
- Every table requires the session to have passed two-step sign-in (`aal2`). A stolen password alone can't read anything.
- Teachers see only their own plans. Substitutes see only plans shared with them.
- Substitutes can update lesson progress, add notes and write their report. They can't change the plan, see other classrooms, or edit a report after it's sent.
- Files are in a private bucket and opened through links that expire after 10 minutes.
- Optional Face ID lock (Account → Lock with Face ID).

## 3. Put it on your iPhone

1. Plug in your iPhone (or use the same Wi-Fi with "Connect via network").
2. In Xcode, click the **HandOff** project → **Signing & Capabilities** → choose your **Team** (a free Apple ID works) and change the **Bundle Identifier** to something unique, e.g. `com.yourname.handoff`.
3. Select your iPhone at the top and press **▶ Run**. The first time, on the phone open **Settings → General → VPN & Device Management** and trust your developer certificate.

With a free Apple ID the app works for 7 days before you need to run it again from Xcode. To share with other teachers through TestFlight or the App Store you need the Apple Developer Program ($99/year).

## Before real students' data goes in
- Have your school or district review it for FERPA / student-privacy rules. Supabase offers a signed DPA and can host in the US.
- Decide who creates accounts. Right now anyone can sign up and choose their role. For a district rollout you'd invite accounts instead (Supabase → Authentication → Invite user) and turn off public sign-ups.
