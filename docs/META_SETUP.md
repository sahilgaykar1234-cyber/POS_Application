# One-tap posting to Facebook & Instagram — setup guide

Until this is done, everything in Grow still works: **Post** opens the phone's
share sheet. After it, a cafe connects once and **Post** publishes to its
Facebook Page and Instagram in one tap.

Who does what: **you (BrandLift)** register one Meta app for the whole
platform (steps 1–6, once). **Each cafe** only taps *Grow › Connect Facebook &
Instagram* (step 8).

---

## 1. Accounts you need (once)
- A Facebook account that will own BrandLift's developer app.
- A **Meta Business portfolio** for BrandLift (business.facebook.com) — needed
  for business verification.
- Business documents for verification (GST certificate or shop licence,
  a utility bill / bank letter with the same name and address).

## 2. Create the app
1. Go to **developers.facebook.com → My Apps → Create app**.
2. Use case: **"Other" → app type "Business"**. Name: `BrandLift`.
   Link it to the BrandLift business portfolio.
3. Add products: **Facebook Login for Business** and **Instagram**
   (Instagram API with Facebook Login).

## 3. App settings (Settings › Basic)
| Field | Value |
|---|---|
| App domains | `suratpos.web.app` (and your custom domain later) |
| Privacy Policy URL | `https://suratpos.web.app/privacy.html` |
| Terms of Service URL | `https://suratpos.web.app/terms.html` |
| User data deletion | "Data deletion instructions URL": `https://suratpos.web.app/privacy.html#delete` (say there: *Grow › Facebook & Instagram › Disconnect removes the connection; contact us to delete everything*) |
| Category | Business and pages |
| App icon | BrandLift logo (1024×1024) |

Copy the **App ID** and **App Secret** (Show).

## 4. Facebook Login settings
Facebook Login for Business › Settings › **Valid OAuth Redirect URIs**:
```
https://suratpos.web.app/meta-callback.html
https://suratpos.firebaseapp.com/meta-callback.html
```
(Add your custom domain's `/meta-callback.html` when you have one.)

## 5. Put the keys in the project
```bash
cd ~/pos_app/functions
cp .env.example .env              # then set META_APP_ID=<your App ID>
firebase functions:secrets:set META_APP_SECRET    # paste the App Secret
```
In `lib/core/config/app_config.dart` set `metaAppId` to the same App ID.
Deploy:
```bash
cd ~/pos_app
firebase deploy --only functions
./tools/deploy_web.sh
```
Safety net for the temporary files (deletes anything left in `tmp-posts/`
after a day, normally nothing is):
```bash
gcloud storage buckets update gs://suratpos.firebasestorage.app --lifecycle-file=storage_lifecycle.json
```

## 6. Test, then App Review
While the app is in **Development mode** it works for people with a role
on the app: add yourself and the Flamy Wood owner under **App roles**, and
test connect + post with their real Page.

Then **App Review → Permissions and features**, request **Advanced access** for:
`pages_show_list`, `pages_read_engagement`, `pages_manage_posts`,
`business_management`, `instagram_basic`, `instagram_content_publish`.
For each, Meta wants a short screen recording: sign in → Grow → Connect →
pick the Page → Today → Post → the post appears on the Page / Instagram.
Also complete **Business verification**. Review usually takes 1–4 weeks.
When approved, switch the app to **Live**.

## 7. Each cafe needs
- A **Facebook Page** for the cafe, managed by the person who connects.
- For Instagram: an **Instagram Professional (Business or Creator) account
  linked to that Page** (Instagram app › Settings › Account type; then link
  it in the Page settings).

## 8. Connect (each cafe, once)
Manager view › **Grow › Facebook & Instagram › Connect** → log in with
Facebook → allow the Page (and its Instagram) → done. If they manage several
Pages, they pick the cafe's Page.

---

### What is stored
| Where | What | Kept |
|---|---|---|
| `cafes/{id}/private/social` | Page id/name, Page access token, Instagram id/username, posts-per-day counter | Until *Disconnect* (cafe staff can't read it; only Cloud Functions use it) |
| Storage `tmp-posts/…` | The image/video being posted | Seconds: deleted right after Meta fetched it (1-day lifecycle rule as a backstop) |
| `auditLogs` | "connected", "posted to facebook/instagram", "disconnected" | Like other audit entries |

### Limits / notes
- Instagram takes **JPEG photos** and **MP4 videos**. The app converts posters
  to JPEG in the browser; reels are MP4 on Safari and recent Chrome. If a
  browser can only make WebM, the reel goes to Facebook only (the app says so).
- Instagram allows 50 API posts per account per day; the app caps at 15/day.
- The Graph API version is `v23.0` (`functions/.env` and `app_config.dart`).
  Meta retires versions after about 2 years — bump both together.
- WhatsApp Status has no posting API: after posting, the app offers
  *WhatsApp Status* (share sheet).
