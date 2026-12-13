# BloodBridge directory refresh: paired pilot report

- Base revision: __________
- Run identifier, Python version, machine/date: __________
- Cases and answer-key SHA-256: copy from `automated_results.json`.
- Data: 30 fictional institutional records; reserved .example URLs and fictional evidence dated 2026-12-01. No live directory, Firebase, personal data, or external service.
- Method: deterministic unique exact identity where available; local logistic regression on ambiguous identities, otherwise abstain. The prototype proposes **address updates only**, never pins, coordinate changes, or routing decisions.
- Reviewers: A __________; B __________. Do not share the answer key, automated results or other reviewer’s pack until both are finished. In addition to opaque case IDs, the order of cases is shuffled separately for each reviewer and arm.

## Reproduce

From the checkout root (Python 3.10+, standard library only):

    cd tools/directory_pilot
    python3 -m unittest -v
    python3 pilot.py run --out ../../directory-pilot-run-new

Run creates a fresh output directory; use a different name for another run. The fixed fixtures are checked into the local pilot folder; regenerate them only with `python3 make_fixtures.py`, and record new hashes before reviewing. Do not edit labels or tune the model on the evaluation cases.

1. Give A their own two packs and blank timing sheets; do the same for B. Each reviewer sees 15 cases manually and 15 assisted, each case once. Each case is reviewed independently in both arms. A starts manual; B starts assisted. Use the same instructions, evidence and timing method both times. Do not disclose the draft quality counts.
2. For each case, start timing when opened and stop when you record the decision. Use the supplied excerpts only (URLs are fictional). Decide whether an address change is justified, whether there is no change, or whether the evidence is inconclusive. In the sheet record positive seconds, `update` plus candidate ID or `no_change`/`abstain` with an empty candidate ID, and optional notes. Keep model generation time separate from human review time.
3. After both reviewers finish, run:

       python3 pilot.py score --out ../../directory-pilot-run-new

   The scorer rejects incomplete sheets. It writes `human_review_results.json`. No one should open or edit the bundled app directory as part of this experiment.

## Metrics

Use the frozen answer key. A correct change is the expected replacement on a change case. A missed change is any expected replacement not selected. An unsupported change is a selected candidate not supported by the label; a wrong replacement can be both missed and unsupported. Keep unsupported machine drafts separate from reviewer-accepted unsupported changes. Report exact-route/model/abstention counts, including no-change exact matches. Review time is active human time per case; report median and total separately.

| Metric | Manual human review | Assisted human review | Machine drafts only |
|---|---:|---:|---:|
| Cases scored | pending | pending | __________ |
| Median active review seconds | pending | pending | N/A |
| Total active review seconds | pending | pending | N/A |
| Correct changes | pending | pending | __________ |
| Missed changes | pending | pending | __________ |
| Unsupported changes accepted | pending | pending | N/A |
| Unsupported suggestions generated | N/A | see machine | __________ |
| API calls / input / cached input / output tokens | N/A | __________ | __________ |
| API cost (USD) | N/A | __________ | __________ |

- Machine generation seconds and environment: __________
- For a separate approved API evaluation, record the model/version, pricing URL/date, billed input (split uncached/cached), output, other fees and retries. Cost in USD = sum(tokens by class × USD per million for that class ÷ 1,000,000) plus other billed fees. The local runner makes no network requests; actual API cost for this configuration is zero. Never substitute a cost forecast for a bill.
- Report limitations: controlled synthetic fixtures, constructed scenario categories, only two reviewers if completed; no external adoption, real-directory accuracy, or actual navigation validation can be inferred. Do not use these results to assert a reduction in review time until both arms complete.
- Before a real-data version, verify reuse rights, curate official registry/branch identities, and independently check campus pins where addresses change. The app’s display address and directions pin are separate, so every proposed address change is flagged for manual directions review.
