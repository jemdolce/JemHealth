# Design decisions and the rose theme

How JemHealth changed as it was built, what was tried and rejected, and why. Public dashboards were used as visual inspiration only; no assets from them are reused.

## Strategic decisions

| Decision | Options considered | Chosen | Why |
|---|---|---|---|
| **Scope** | Analytics only; analytics plus an IT-operations component; one large platform | Analytics only | Kept the project finishable: one pipeline, fully tested, instead of a broader platform |
| **Reporting tool** | Power BI Service (paid licence, work or school account, data gateway); a hand-built web page | Power BI Desktop for the analytics | Power BI is a widely used business-intelligence platform suited to healthcare analytics, and it stores the report as version-controllable text |
| **Synthea** | Replace my generator; use alongside | Wrote my own generator, Synthea deferred | My generator plants known defects with an answer key and designed effects, which suits this project's validation goals |
| **Refreshing the warehouse** | Full rebuild; incremental load | Full rebuild (about 11 seconds) | Simpler and fully tested; incremental loading stays an optional upgrade |

## How the Patient access page evolved

| Version | What it was | What triggered the change | Why it changed |
|---|---|---|---|
| **Checks page** | Plain tables comparing every DAX measure with SQL | Numbers must be proven before any design | Validate first, then design |
| **First build** | Cream theme, six KPI tiles, monthly trend, lead-time and payer charts, clinic table | First draft | Established the story: no-shows fall after reminders, rise with the wait |
| **Layout fix** | The page ran out of room: the KPI row and trend chart were too tall | The bottom row did not fit | A layout grid on a 1920 × 1080 canvas, reused on every page |
| **Dark "tech" theme** | Midnight-navy page and panels | Inspiration from dark dashboards | **Rejected: far too dark.** The mood did not match the goal of a soft, professional look |
| **Rose theme** | Soft blush page, white rounded cards, navy text, navy-blue charts with rose accents, an insight banner | The look needed to be softer and more personal | Readable, on-brand, not loud |

![Patient access, first cream layout](screenshots/design-evolution/patient-access-cream.png)
![Patient access, rose theme](screenshots/design-evolution/patient-access-rose.png)

### The rose theme is a deliberate choice

Pink is my favorite color. I wanted a softer, more feminine visual identity that incorporated pink without compromising readability, not a generic corporate template. The result is a soft blush canvas with white cards, dark navy text, navy-blue as the main data color and rose as the accent. The name "JemHealth" and the palette are personal on purpose, but the personality never overrides the technical requirement: the colors, layout and typography stay readable and accessible.

## Design principles that emerged

1. **Three kinds of colour, never mixed.**
   - *Brand* colours decorate (navy, burgundy, dusty rose, forest green, sage, pale blush).
   - *Data* colours encode categories and were checked for colour-blind separation. The first idea, using the brand palette as chart colours, failed that check, so charts use a validated set and the brand palette is used for surfaces and accents only.
   - *Status* colours (critical, high, warning, ok) are reserved for live alerts, so severity always means severity.
2. **Honest charts:** axes start at zero for bar lengths, categories are ordered or sorted, labels appear only where there are few marks. Line charts use an appropriate, clearly labelled scale.
3. **One reading order:** what (KPIs), when (trend), why (breakdowns), where (clinics).
4. **One template:** every page reuses the same grid, fonts and spacing, so the report reads as one product.
5. **Wording matters:** association, not causation; synthetic data stated openly.

## Analytical and design refinements

| Change | Reason |
|---|---|
| **Reporting-year slicer** | Lets a viewer pick a year; the trend chart ignores it so the January 2025 step stays visible |
| **Year-over-year on no-show rate and new-patient wait** | A rate alone cannot be judged; "10.3%, down 4.5 points from 14.8%" can. Expressed in percentage *points* to avoid confusion with relative change |
| **Sample sizes in tooltips** | A rate without its sample size cannot be trusted |
| **Lead-time labels without digit prefixes**, using a calculated column that sorts by the original | Clean labels without changing the validated SQL view |
| **Friendly field names** | A manager should not see `department_name` |
| **Restrained table formatting** | Helps scanning; two columns only, to avoid clutter |
| **Banner relabelled "system-wide findings"** and **association wording** | The banner is static, and the data cannot prove cause |
| **"Synthetic data" label in the header** | The audience must not mistake it for real patients |
| **Dynamic banner, KPI sparklines, page navigator, 3D** | Deliberately deferred or skipped: low value for the time they cost |

## Corrections that made the work better

| What went wrong | How it was caught | What changed |
|---|---|---|
| The no-show rate used every appointment as the denominator (11.0% overall) | Compared with an independent test formula | Corrected to the defined rate: 12.5% overall; 14.8% and 10.3% by year |
| "14 of 28 rules fired" | Re-counting catalogue entries | Corrected to 19 of 28 entries (14 distinct rule names) |
| The trend chart sorted by value, hiding the January 2025 step | The axis order looked wrong | Sorted by month; the step is visible |
| A text replacement corrupted a model file so Power BI would not open it | Power BI's own error message | Restored from a backup and compared every file |
| Lead-time labels showed sort digits | Visual inspection | Calculated column with sort-by-column |

The pattern: every error was found by comparing against something independent, an SQL query, a test, a backup, or a second look. That habit is the point of the project.
