# Identity migration risk register

Ratings are qualitative estimates of impact, not measured probabilities. The lab operator owns the checks and stop decisions. Status describes this run only.

| Risk | Impact | Control and response | Status |
| --- | --- | --- | --- |
| Writes go to the wrong tenant | High | Confirm tenant ID and initial domain against the plan and journal before any write. Stop on a mismatch. | Target checks passed. |
| A proposed UPN, employee ID, group name or alias collides | High | Check identifiers before creation. Require the recorded target ID before reusing a pilot object. Do not overwrite an unexpected match. | No conflicts reported. A deliberate collision was not tested. |
| An old dynamic group extends access beyond the lab | High | Limit the migration to the three assigned groups. Review the original MAM scope separately before changing processing again. | Dynamic membership processing intentionally left paused. The legacy MAM group remains outside migration scope. |
| Group counts hide a wrong member or a user is omitted | High | Compare exact pairs, enumerate all users and check the account with no planned groups. | 11 pairs verified. The [negative test](execution-record.md#follow-up-tests) also caught a substitution with no change in group size. |
| A partial run leaves unrecorded objects | High | Preserve journals. Compare live object IDs with the last completed action. Stop before retrying an ambiguous write. | Offline rollback scope verified. Recovery from a partial write and live rollback remain untested. |
| A target account becomes usable prematurely | High | Create users disabled and validate account state separately from copied attributes. | All 10 disabled at validation. |
| Identifiers or credentials reach GitHub | High | Use a separate private folder and review staged diffs. If a password is exposed, reset it before addressing the repository history. | Ongoing control. No repository-wide secret audit claimed. |
| Source changes after export or the trial expires | Medium | Preserve dated evidence and note the assessment boundary. Repeat discovery before a new migration wave; review expiry before any future lab activity. | Snapshot comparison only. |
