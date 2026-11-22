# IH-4 — Noise (NRA) & CHRA Report Generators

Two new modules sit alongside the CEM, with the same look and workflow. They are linked from the dashboard (`index.html`).

| Module | Page | Files |
|---|---|---|
| Noise Risk Assessment | `noise.html` | `noise-app.js`, `noise-sample.js` |
| Chemical Health Risk Assessment | `chra.html` | `chra-app.js`, `chra-sample.js` |
| Shared | – | `ih-common.js`, `ih-modules.css` |

Keep all files in the same folder as `index.html`. Data is saved in the browser (localStorage). Use **Backup JSON / Restore JSON** to move a report between devices.

## Noise (NRA) — OSH (Noise Exposure) Regulations 2019 / ICOP 2019
1. **📂 Load previous project** loads the PCM Klang Motor (Toyota Sg. Rasah) Review NRA, July 2026.
2. **Import "Datasheet & Calculation" Excel** (one file per day) reads the *Summary* and *Personal Form* sheets.
3. Calculated automatically:
   - LEX,8h = LeqTe + 10·log(Te/8)
   - Dose = 100·(Te/8)·10^((LeqTe−85)/10)
   - Exceedances: 82 / 85 dB(A), Max 115 dB(A), Peak 140 dB(C)
   - Colour zones
   - PHP attenuation: (NRR−7)/2, and NRR/2 for peak
   - Daily exposure duration limit: T = 8/2^((L−85)/3)
   - HCP triggers: training, audiometric testing, Hearing Protection Zone
4. The **QA panel** flags: calibration expired before the monitoring date, dosimeter missing from Table 3, SEG sample-count mismatch, short sampling duration, and insufficient PHP.
5. **Download Word** produces the full report (Executive Summary, 1.0–11.0, Tables 1–14) in the ESTV final-report structure.

## CHRA — USECHH Regulations 2000 / DOSH CHRA Manual 3rd Ed. (2018)
1. **📂 Load previous project** loads the PCM Klang Motor (Toyota Body & Paint Kapar) CHRA, 8 Sept 2026.
   - Panel Beating, Polisher and Car Wash are loaded in full from their Forms A–D.
   - Paint Mixer, Spray Painter, Reassembly and General Service Mechanic carry summary counts only. Import their *FORMS A TO D* Excel (Drive: CHRA REPORT / Forms A to D) to add the detail.
2. **Import "Forms A to D" Excel** (one workbook per work unit) reads Form A, B1, B2, C1, C2 and D1–D5.
3. Calculated automatically:
   - FDR = ⌈(FR+DR)/2⌉
   - ER = ⌈(FDR+MR)/2⌉
   - RR = HR×ER: Low 1–4, Moderate 5–12, High 15–25
   - Dermal level of risk (H1/H2/M1/M2/L) is taken from Form C2 as entered.
   - Action Priority (Table 18), plus all summary tables (4.1–4.10, 5.1–5.9)
4. The **QA panel** flags: RR on the form ≠ recalculated HR×ER, HR = NA, Form B "dermal = Y" with no C2 row, SDS older than 5 years, and high risk without a monitoring or surveillance decision.
5. **Download Word** produces Cover, Form A notification, Executive Summary, 1.0–6.0 and the Appendix list, in the ESM final-report structure.

Always review the generated text and tables before signing. The assessor remains responsible for professional judgement.

The original `index.html` (before the Noise/CHRA links were added) is kept in `_backup_before_Noise_CHRA_2026-11-01/`.

## Update (2 Nov 2026) — aligned with CEM
- **Section 1:** company details and logo (shared with CEM), then Client & monitoring.
- **Noise instruments (Table 3):** each instrument is a card with photos. "📋 Copy equipment from previous report" copies instruments, calibration dates and photos from any earlier report.
- **Noise Table 7:** Min, Max and L(average). Avg dB(A) is automatic: Avg = 10 log[(10^(Lmin/10) + 10^(Lmax/10) + 10^(Lavg/10)) / 3].
- **Appendices section:** upload PDF or images per appendix. They're inserted after each appendix title page in Word and the PDF preview.
  - Noise: A–I.
  - CHRA: 1A–1G Forms A–D per work unit, plus 2, 3 and 4.
- **Download section:** "Download full report…" asks PDF or Word, plus Download Excel and Print this page.
- **Complete & save to dashboard:** same login and `ih_jobs` table as CEM.
  - Noise: one job per SEG (highest LEX,8h vs 85 dB(A)).
  - CHRA: one job per report (priority from AP1/AP2).
- **🗑 Clear data:** clears the current report and its appendix files. Company details and logo are kept.
- Scripts load with a version tag (`?v=…`), so the browser always picks up new files after an update. If a page still looks old, press Ctrl+F5.

## Report text (same behaviour as CEM section 6)
Each section is written from your data and results in a senior hygiene technician / assessor voice. Each has its own **Rewrite** button, which rebuilds the section from the latest data with new wording. **Rewrite all sections from results** resets every section. Text you edit is kept; untouched sections follow the data automatically.
- **Noise:** Executive summary, 1.1 Background, 5.3.2 SEG selection, 7.1 Area noise, 7.2 Personal noise (per SEG, linked to the measured source levels), 7.3.5 Adequacy of existing controls, 8.0 Recommendations overview, 9.0 Conclusion.
- **CHRA:** Executive summary, 4.1 Hazard, 4.2 Exposure, 4.3 Risk, 4.4.1 Technical controls, 4.4.2 Organisational controls, 4.4.3 Emergency response, 5.4 Exposure monitoring, 5.5 Medical surveillance, 6.0 Conclusion.

## Update — dashboard & recommendation pictures
- The dashboard is renamed **Industrial Hygiene System Monitoring**.
- **Total jobs, Active and Completed** count unique report numbers. A Noise report saves one job per SEG but counts as one report. The register shows "x of y jobs · n reports".
- The **📄 Report** button opens the right module: CEM → `cem.html`, Noise jobs → `noise.html`, CHRA jobs → `chra.html`. "📝 Start CEM" remains only for jobs with no report yet.
- **+ Add picture** under the recommendations: CEM 7.1 Action to Be Taken, Noise 8.0 Recommendations, CHRA 5.0 Recommendations (new text section). Pictures print below the text in Word and PDF.

## CEM — client presentation (.pptx)
Section 8 (Download) has a new **📊 Download presentation (.pptx)** button. It builds an editable 16:9 PowerPoint from the report loaded in CEM (file `cem-slides.js`, library PptxGenJS). The slides:
1. **Cover:** logo, company, client, site, date, report no., presenter.
2. **Agenda.**
3. **Introduction:** purpose, USECHH Reg. 26–27, objective, scope.
4. **Legal requirement & exposure limits:** PEL table, method, media, the 50% rule and the MEL note.
5. **Methodology & equipment used:** equipment cards with photos.
6. **Monitoring results:** table with status colours.
7. **Results compared with the limit:** chart, red / amber / green.
8. **Key findings:** counts per band and the highest result per chemical.
9. **Existing control measures:** engineering, administrative, PPE/RPE.
10. **Recommendations:** from 7.1, with your recommendation pictures.
11. **Summary:** compliance per chemical and the next monitoring.
12. **Thank you / Q&A:** contact details.

## Noise & CHRA — client presentation (.pptx)
The Download section has **📊 Download presentation (.pptx)** (file `ih-slides.js`), in the same style as the CEM deck.
- **Noise (14 slides):** Cover, Agenda, Introduction, Noise exposure limits & colour zones, Methodology & instruments (photos), Area noise results (chart by zone), Personal exposure results (table), LEX,8h chart, Key findings, Existing controls & PHP adequacy, Recommendations (pictures), Hearing Conservation Programme, Summary, Q&A.
- **CHRA (14 slides):** Cover, Agenda, Introduction, CHRA methodology, Work units, Hazard identification, Risk results (table), Risk profile chart, Key findings, Adequacy of controls, Recommendations & action priority (pictures), Exposure monitoring & medical surveillance, Summary, Q&A.

## Self sign-up with admin approval (update)
- Login page: **New user? Create an account** (name, company, email, password).
- New accounts appear in the dashboard under **Authorised users → Pending sign-ups**; approve as Viewer / Editor / Admin or reject. Emails pre-added to the authorised list get access straight away.
- Admin is notified of each sign-up: an automatic email (via formsubmit.co) to `ADMIN_EMAIL`, and a **Notify the administrator on WhatsApp** button (wa.me) to `ADMIN_WHATSAPP`. Both are set in `config.js`.
- One-time setup: run `signup.sql` in Supabase → SQL Editor; Authentication → Sign In / Providers → Email: allow new users to sign up.

## Design: Option D (charcoal + safety yellow) (update)
- Dashboard: left sidebar menu (Dashboard, Job register, Register new job, OEL controls; Reports: CEM / Noise / CHRA; Admin: Users & approvals, Load sample data; Light/dark, Log out, user badge). On phones the sidebar becomes a ☰ menu.
- Login: split screen with brand panel and hazard stripe; the Create account form uses the same box.
- CEM / Noise / CHRA pages: `ih-theme.css` (loaded last) restyles them to match without changing layout or code.
- Presentation mode: click Presentation again or press Esc to exit.

## Registration by email or phone + subscription plans (update)
- Create an account / Log in accept **email or phone number** (012-345 6789, +60 12…). Phone IDs are stored as 60123456789@<USERNAME_DOMAIN>; no SMS needed.
- Every registration lands in **Pending sign-ups** automatically (database trigger in signup.sql), and the admin gets the email + WhatsApp alert.
- Admin approves with a **plan** (Viewer / Editor / Admin) and **subscription** (14-day trial, 1/3/6/12 months, no expiry).
- Users table: plan, valid-until date (editable), status (Active / days left / Expired), Renew…, Reset password, Remove. Summary of active / ending / expired and counts per plan.
- Expired users can't log in (enforced in the database via ih_role()) and get a WhatsApp "ask to renew" button. Users see "Valid until" under their name and a warning 14 days before expiry.
- Setup: run the latest `signup.sql` once. Registration goes through the database function ih_register (no confirmation e-mails, no e-mail limit; flood guard 30/hour), so the Supabase "Confirm email" setting no longer matters.

## Company separation (multi-company) (update)
- Run `company.sql` once (order: setup.sql → signup.sql → company.sql). Your existing data becomes the company "ES Techventure"; you are marked as the product **owner**.
- Every job, CEM report, setting (company details, site map) and file belongs to one company. Users only ever see their own company's data — enforced by the database (row-level security), not just the screen.
- Registration asks for the **company name**. The same name (capitals, punctuation and "Sdn Bhd / Bhd / PLT" ignored) puts the person in that company's Pending sign-ups; a new name is a new company. Access only after approval.
- Owner: sees all companies (Companies table, rename, move a user to another company), approves new companies, and sets all subscription dates. Owner does NOT see other companies' jobs/reports.
- Company admin: sees and approves only their own staff; staff get the same subscription end date as that admin.
- Log out reloads the page so nothing from the previous company stays on screen.

## Admin creates logins with a password (update)
- Run `adduser.sql` once (after company.sql).
- Users section → form: Email or phone, Name, **Password** (type or **Generate**), Plan → **Create login**. The login works immediately (already approved) in the admin's company; a box shows the login details with **Copy** and **Send on WhatsApp**.
- Company admins can only add / reset passwords for their own company (enforced in the database); the owner can do it for any company.

## Company packages & user limits (update)
- Run `packages.sql` once (after company.sql and adduser.sql).
- Packages: **Trial** (2 users, everything) · **Basic** (2 users; dashboard + CEM, Noise & CHRA reports, **PDF only**) · **Professional** (5 users; + Word, Excel, PowerPoint) · **Enterprise** (unlimited). New companies start on Trial; your company is Enterprise.
- Owner: Companies table → Package dropdown and "Extra seats" (custom user limit). Company admins cannot change their own package.
- User limit is enforced by the database (adding, approving, moving or renewing a user beyond the limit is refused). Only active subscriptions count.
- Company admin sees package, "x of y users used", Compare packages and a WhatsApp "Upgrade package" button; Create login is disabled when full.
- Noise and CHRA pages now require login (like CEM) and follow the package (Basic: PDF only).

## User guide & tutorial videos (update)
- `help.html` + folder `guide/` (6 MP4 videos with step captions, ~6.5 MB): account & login, IH jobs, CEM, Noise (NRA), CHRA, admin users. All data in the videos is fictional.
- Linked from the dashboard menu (Help → User guide), the login page and the CEM / NRA / CHRA top bars.
- Section 1 of every report now starts blank (no logo, no built-in defaults). "↺ Use my saved company details" fills company details + logo; "↺ Use my saved equipment" fills the last equipment list (CEM, with photos) / instruments (NRA).
