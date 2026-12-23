# SIBC roster

A small website that replaces the SIBC master roster spreadsheet. Board members and project
leaders sign in with their Notre Dame Google account and work from
one shared, live copy of every project, team, travel day and bus.

It costs nothing to run: the page is hosted free on GitHub Pages and the data lives in a free
Supabase database. Neither needs a credit card.

## Who can see what

| Person | Sees | Can change |
|---|---|---|
| Exec board member (listed in the `board` table) | Everything | Everything, plus undo anyone's change |
| Advisor (listed in the `advisors` table) | Everything the exec board sees | Nothing, view only |
| Division director (listed in the `directors` table) | Their division's projects and teams, and bus days | Their division's lineup (add, remove, start the new season), leaders and teams |
| Project leader (listed as "Project Leader" on a team, with their ND email) | Only their own project, its team, and bus days | Their project's details and team, marks the roster final and confirms. Can't change the ND Central request or dues |
| Team member with a project's sign-up link | Only their own entry | Their own name, 900 number, cell and birthday |
| Anyone else | Nothing | Nothing |

Every change is recorded with who made it and when. Board members see it under
**Recent changes** on each project and can undo it.

## One-time setup (about 30 minutes)

### 1. Database (Supabase)
1. Sign up at supabase.com with GitHub (free plan, no card).
2. **New project**. Name it `sibc-roster`, pick a strong database password (save it), region US East.
3. **SQL Editor > New query**: paste all of `schema.sql`, press **Run**.
4. Same place, new query: paste `seed.sql` (kept separately, not in this repo), press **Run**. This loads the roster.
5. **Table Editor > board > Insert row**: add each board member's email, lowercase (start with yours).
6. **Project Settings > API**: copy the **Project URL** and the **anon public** key into `config.js`.

### 2. Google sign-in (no passwords)
1. Go to console.cloud.google.com with your ND account, create a project `SIBC roster`.
2. **APIs & Services > OAuth consent screen**: choose **Internal** if offered (ND accounts only),
   otherwise External; app name `SIBC roster`; add your email.
3. **Credentials > Create credentials > OAuth client ID > Web application**.
   Under **Authorized redirect URIs** add `https://<your-project>.supabase.co/auth/v1/callback`
   (Supabase shows this exact URL in the next step).
4. In Supabase: **Authentication > Sign In / Providers > Google**: turn on, paste the client ID and secret.
5. In Supabase: **Authentication > URL Configuration**: set **Site URL** to your GitHub Pages address
   (step 3 below) and add the same address under **Redirect URLs**.

Sign-in is Google only. In Supabase, **Authentication > Sign In / Providers > Email** can be turned off so nobody signs in another way.

### 3. Website (GitHub Pages)
1. Put these files in a GitHub repository (ideally one owned by a club GitHub organization so it
   passes to next year's board).
2. **Settings > Pages**: deploy from the `main` branch, root folder. The site appears at
   `https://<owner>.github.io/<repo>/`.
3. **Settings > Secrets and variables > Actions**: add `SUPABASE_URL` and `SUPABASE_ANON_KEY`.
   The **Keep database awake** workflow then stops the free database from pausing over breaks.

The anon key in `config.js` is meant to be public. The access rules in `schema.sql` are what
protect the data, so never put the Supabase **service_role** key in this repository.

## Everyday use
- **Add a board member:** Table Editor > `board` > insert their lowercase email.
- **Add a division director:** SQL Editor: `insert into directors(email, division) values ('name@nd.edu', 'Finance');` (division spelled exactly as in the roster; one row per division).
- **Give a project leader access:** add them to their project's team as **Project Leader** with
  their ND email. They can sign in right away and see only that project.
- **Add an advisor:** Table Editor > `advisors` > insert their lowercase email. Being on the chaperone list doesn't give anyone access.
- **New season:** the season is set once in `config.js` (`currentSeason`, now "Spring 2027"). Each semester, edit that one line on GitHub (e.g. to "Fall 2027"). Then on the Projects page, **Choose … projects**: tick the ones coming back and add any new companies. Projects already carried over are marked, so co-directors can safely add ones that were missed.
- **Sign up project leaders:** Projects > More tools > **Sign up project leaders**. Open sign-up, put the QR code on the screen at the training meeting, then approve people as they come in. Approving someone is what gives them access. Or use **Paste project leaders** with a Qualtrics export.
- **Teams:** on a project's Final roster step, **Share sign-up link** gives a link and QR code; members sign in with their school Google account and fill in only their own entry. **Paste a list** and **Add by hand** also work.
- **Final roster:** once everyone is in with complete details, a project leader presses **Roster is final**. The project then shows as ready for the COOs (Home > ND Central request) and the CFO (Home > Dues). If the roster changes later, both are told who changed, and the leaders mark it final again.
- **Due dates and the Monica form:** Projects > More tools > **Due dates and Monica form** (exec board). Blank means nothing shows as late. Once the form link is saved, every project's leaders see it on their Monica step.
- **Travel:** the Travel page groups teams by day, works out how many buses each Chicago day needs, and lets the board pick chaperones. The chaperone list is the exec board and directors, plus anyone added by name; untick people who shouldn't be offered.
- **Removing people:** open the project and press **Remove**; **Undo** shows for 10 seconds. Tick several people to remove them together. Later, board members and directors can undo a removal under **Recent changes**.
- **Contacts and locations from last year's master roster (exec board only):** Projects > More tools > **Import contacts and locations**, then pick the whole master roster Excel file. Only the Confirmed Projects and Travel Dates and Location tabs are read, in your browser; nothing about students is saved. It fills blank company contacts, cities and office addresses, never touches travel dates, and lists any differences so you can tick which to replace.
- **Excel backup (exec board and advisors):** pick the season at the top, then Projects > More tools > **Download Excel backup**. It reads the live database and saves a file with the same tabs and columns as the old master roster. It holds everyone's personal details, so keep it somewhere private. The layout is in `backup.js`; `exceljs.min.js` is the unmodified ExcelJS 4.4.0 library (MIT license, in `exceljs.LICENSE.txt`).

## Updating the database rules
`schema.sql` is safe to run again on the live database. The page works without the newest part (v3), but
due dates, leader sign-up, the chaperone list settings and advisors stay hidden until it has been run.

## Handing it over
Add next year's leaders as members of the Supabase organization and the GitHub repository (or
organization), and add them to the `board` table. Nothing else is tied to one person.
