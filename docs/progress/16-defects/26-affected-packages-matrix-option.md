## 16-defects:26-affected-packages-matrix-option — The script that picks the jobs has no option without a user

**Grounding** (at `2a76469`). No workflow passes `--matrix` to
`.github/scripts/affected_packages.py`; `ci.yml` and `full.yml` use
`--list NAME=a,b`. The option stays in the script's usage
(`affected_packages.py:4`), its arguments (`:82`) and `main` (`:111`),
and has a test of its own (`test_affected_packages.py:146`).

**Plan.** Remove `--matrix`, its test and the `json` import, keep the
`--list` half of the test of an unknown name, and read only `--list`
where the every-package-has-a-job test scans the workflow.

**Done when.**

- [x] `--matrix` is named nowhere but the audit's history
- [x] the every-package-has-a-job test still finds a package the
  workflow does not name

**Waits for** nothing.

**Spec.** None.

**Status.** Done. The script has one option, `--list`. The tests are 18
from 19: the test of `--matrix`'s JSON list is gone, and the test of a
name that is no package runs for `--list` alone. The fixture of the test
that finds a package without a job names two with `--list`, as `ci.yml`
does. `local_ci.py --all --list` still prints 20 `container` legs.
