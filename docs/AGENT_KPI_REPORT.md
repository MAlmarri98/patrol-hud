# PATROL HUD: agent KPI and ROI report

Owner: Performance & ROI Analyst. Client: personal project, PATROL HUD iOS app (2009 Nissan Patrol, OBD-II over BLE).
Status of the build: **nothing has been compiled, run or tested.** The host is Windows with no Swift toolchain. All QA results are static review only. The first macOS or CI build must confirm the code compiles and the unit tests pass.

## 1. Summary

- **Date range covered:** 2026-12-19 to 2026-12-20 (one session, 24 subagent runs with logs: 23 measured, 1 in progress).
- **Total tokens (measured from logs):** about 17.8 M across 23 measured agent runs (input, cache write, cache read and output). Cache reads make up about 80% of the total. Output tokens total about 0.90 M. The coordinator session itself (about 0.40 M) is not attributed to an agent and is excluded from the table.
- **Rework cost:** six Opus developer runs (WP1+2, WP3, WP4, WP5, WP6, WP8+9) were cut off by the weekly usage limit. Their logs total about 3.18 M tokens. Each was re-run on the default model, which added about 8.0 M more tokens. This rework is the largest single cost in the build.
- **Best ROI:** ui-ux-designer (High). One run, about 36 k tokens, produced the HUD spec that drove the phone screens and the CarPlay tab design.
- **Worst ROI:** qa-reviewer (Low). About 0.84 M tokens across two static-only reviews. Nothing was compiled or run, so the reviews could not check behaviour.
- **Architect (High for value, Medium for cost):** about 1.68 M tokens. The design run set the module plan and the conformance review caught the peak-hold and CarPlay refresh deviations. One fix followed, and the conformance verdict is CONFORMS.

**Recommendations**
1. **Stop the Opus developer runs and keep briefs small.** Six Opus runs hit the weekly limit and needed full re-runs. Use the default model for WP-sized work, and split each WP into runs of about one module each. Long resume runs carry large cache reads (the WP1+2 resume alone reads about 2.3 M cache tokens).
2. **Add a compile and test step before paying for more QA.** Static QA cost about 0.84 M tokens and could not verify anything. Run `swift build` and `swift test` on a cloud macOS runner (GitHub Actions), then have QA review the failures only. Until then, keep QA to a short checklist on a cheaper model.
3. **Tighten the developer prompt and reduce deviations.** Two problems came up repeatedly: the CarPlay tab choice and the peak-hold timing differed from PLAN, and the DESIGN doc still contradicts the architect's 10 s refresh rule. Tell the designer and developer to cite PLAN section numbers and to flag any change to PLAN in DECISIONS before coding.

## 2. KPI table

Tokens are from the session logs. "Total" is input + cache write + cache read + output. Averages are total tokens per run. "Not measured" means the value is not in the logs.

| Agent (model) | Runs | Input | Cache write | Cache read | Output | Total tokens | Avg per run | Output delivered (measured) | QA first-pass | Fix loops | Defects traced to this agent | Plan deviations (DECISIONS) | ROI | Reason |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| architect (Opus) | 2 | 80 | 229,128 | 1,373,170 | 76,098 | 1,678,476 | 839,238 | Design: PLAN.md and related docs (3 files via Write/Edit). Conformance: 1 edit | Not applicable (design) | 1 (conformance fix, see developer) | 0 | 0 counted (decisions recorded by architect) | High | Set the module plan and caught the peak-hold and CarPlay refresh gaps. Cost is high because of the long Opus review. |
| ui-ux-designer (Sonnet) | 1 | 4 | 19,404 | 8,578 | 8,183 | 36,169 | 36,169 | DESIGN.md (1 file) | Not applicable | 0 | 1 (DESIGN section 14 contradicts the 10 s refresh rule) | 1 (CarPlay tabs taken from DESIGN, not PLAN; see developer) | High | Cheapest run with the biggest downstream effect on phone screens and CarPlay. |
| developer (mixed: Opus, Sonnet) | 16 | 674 | 1,925,321 | 11,806,107 | 756,171 | 14,488,273 | 905,517 | About 33 file writes or edits recorded (Bash-written files not counted). Covers WP0 to WP9 and the fix run | Not applicable | 1 (peak-hold fix) | 1 (peak-hold timing 5 s vs PLAN 3 s) | 3 (xcconfig and contract additions in WP0; CarPlay tabs in WP8; peak-hold in WP5/WP7) | Medium | All stages built but unverified. Six Opus runs were cut off and re-run (about 3.2 M wasted). Resume runs carry very large cache reads. |
| qa-reviewer (Sonnet) | 2 | 48 | 218,050 | 600,827 | 24,599 | 843,524 | 421,762 | None (review only) | 1 of 1 final verdicts PASS on first run (static) | 0 | Not measured (no runtime defects possible) | 0 | Low | Two static-only reviews. Nothing compiled, so the reviews cannot verify behaviour. |
| documenter (Haiku) | 1 | 24 | 91,550 | 378,433 | 23,801 | 493,808 | 493,808 | 7 files (12 Write, 3 Edit calls) incl. INDEX, INSTALL, TESTING_LIMITS, FIRST_DRIVE, queue | Not applicable | 0 | 0 | 0 | Medium | Cheap model, useful handoff docs. Total is high because of cache reads from a long context. |
| project-manager (Sonnet) | 1 | 18 | 168,092 | 109,927 | 13,427 | 291,464 | 291,464 | None (no file edits in logs) | Not applicable | 0 | 0 | 0 | Medium | Coordinated the runs. Its value is real but not measured as a deliverable. |
| kpi-analyst (Haiku) | 1 (this run, in progress) | Not measured | Not measured | Not measured | Not measured | Not measured | Not measured | This report (not yet complete when logs were read) | Not applicable | Not applicable | Not applicable | Not applicable | Not rated | Not rated until the run ends. A prior kpi-analyst run was cut off by the weekly limit and produced no file. |

Totals (excluding the in-progress KPI run): 17,831,714 tokens across 23 runs. Input 848, cache write 2,651,545, cache read 14,277,042, output 902,279. Note: the cut-off Opus runs are included in these totals.

## 3. Per-delivery log

Dates are 2026-12-19 unless marked. Per-run dates are not reliably measured in the logs, so stages show the session dates. Totals are measured from the logs.

| Date | Delivery | Agent runs | Tokens (total) | QA loops |
|---|---|---|---|---|
| 2026-12-19 | Initial plan (PLAN.md, 2 review rounds) | architect (design) | 498,318 | 0 (design) |
| 2026-12-19 | UI/UX HUD spec (DESIGN.md) | ui-ux-designer | 36,169 | 0 (design) |
| 2026-12-19 | WP0 skeleton and contracts | developer (Opus) | 1,889,211 | Covered by final QA |
| 2026-12-19 | WP1 PIDDecoding and WP2 ELM327 | developer (Opus, cut off by weekly limit); developer (Sonnet resume) | 250,248 + 2,803,276 | Covered by final QA |
| 2026-12-19 to 12-20 | WP3 VehicleState | developer (Opus, cut off); developer (Sonnet resume) | 628,136 + 892,623 | Covered by final QA |
| 2026-12-19 to 12-20 | WP4 simulator and integration tests | developer (Opus, cut off); developer (Sonnet resume) | 289,844 + 728,820 | Covered by final QA |
| 2026-12-19 to 12-20 | WP5 HUDKit and phone screens | developer (Opus, cut off); developer (Sonnet re-run) | 757,505 + 2,024,433 | Covered by final QA |
| 2026-12-19 to 12-20 | WP6 app shell and BLE | developer (Opus, cut off); developer (Sonnet re-run) | 344,848 + 995,421 | Covered by final QA |
| 2026-12-19 | WP7 Live Activity, widget, intents | developer (Opus) | 1,319,345 | Covered by final QA |
| 2026-12-19 to 12-20 | WP8 CarPlay Phase B and WP9 CI and scene manifest | developer (Opus, cut off); developer (Sonnet, WP8 and WP9 re-runs) | 913,001 + 396,972 + 167,544 | Covered by final QA |
| 2026-12-20 | Static QA review, first pass | qa-reviewer | 312,380 | Verdict PASS (static only) |
| 2026-12-20 | Static QA review, second pass | qa-reviewer | 531,144 | Verdict PASS (static only) |
| 2026-12-20 | Architect conformance review | architect | 1,180,158 | 1 fix loop |
| 2026-12-20 | Peak-hold deviation fix | developer | 87,046 | Fix loop closed |
| 2026-12-20 | Documentation and queue | documenter | 493,808 | 0 |
| 2026-12-20 | Project coordination (PM) | project-manager | 291,464 | Not applicable |

Outcome: all stages WP0 to WP9 are marked built. Architect verdict CONFORMS after one fix. QA static PASS. **Not compiled, not run, no tests executed.**

Note: the first-pass and second-pass QA rows both report PASS. The fix loop count is one (architect-driven peak-hold fix). The Opus cut-off runs are counted in the delivery rows above.

## 4. Data notes

- **Sessions analysed:** one session, `05ead0b2-2958-4588-8ef6-a607985dd201`, in the PATROL HUD project folder. No earlier sessions were in the per-delivery log, so all runs were analysed.
- **Runs counted:** 23 measured subagent runs with logs, plus the in-progress KPI run (not counted in totals). The coordinator session (about 0.40 M tokens) is not attributed to any agent and is excluded.
- **Method:** tokens summed per run from every assistant `usage` object, deduplicated by message ID. Cut-off status is taken from weekly-limit error text inside the run logs.
- **Discrepancies with the brief:** the coordinator's stated per-stage numbers (for example WP0 at 32 k) do not match the logs (WP0 output is 88.6 k, total 1.89 M). The logs were used as the source of truth. The brief also counts about 14 developer runs; the logs show 16. Stated partial failed runs of about 380 k do not match the logs: the six cut-off Opus runs total 3.18 M (output 257 k).
- **Not measured:**
  - Per-run start and end dates (log timestamps repeat the inherited context on resume runs).
  - Files changed by runs that wrote through Bash (the WP1+2, WP3, WP6 and WP9 CI runs). File counts are only for Write and Edit calls.
  - Defect counts from runtime testing (none possible).
  - Whether the first QA pass found defects (logs show only the final PASS verdicts).
  - Repository file counts per agent (the repo has 123 files outside docs at report time, but attribution to each agent is not measured).
- **Could not measure without a car, adapter or macOS build:** build success, unit test results, BLE behaviour, CarPlay behaviour, and the real sample rate. These are the first items to check after the first CI run.
