# flow-compare: the same ticket on two harnesses

This compares how `flow` builds one issue on two setups. Here they are Claude Code with Sonnet and OMP with a local model. The question is mostly about **PR quality**, with cost as a second signal.

How the comparison works:
- Both runs build from **one approved agent brief**, starting at the same commit.
- No human steers either build.
- The two PRs are then scored side by side: objective facts, your own held-out acceptance tests, and a blind review by a third model.

| File | What it does |
|---|---|
| `twin.sh N` | Duplicates issue #N (which must have an approved brief) into twins `[A]` and `[B]`: same body, same brief comment, both in Todo. |
| `score.py PR_A PR_B [ACCEPT_DIR]` | Prints the comparison table: PR facts, acceptance tests, blind-review scores. |
| `stats.py DIR` | Prints the process cost of the newest Claude Code or OMP session run in `DIR`, subagents included. |

The paths below assume the repo under test is `~/Gopath/src/github.com/andboson/mock-server`, with `B=~/Gopath/src/github.com/andboson/my-claude/bench/flow-compare`.

## Before you start

- **Same flow version on both sides.** Claude Code and OMP must run the same commit of the `flow` plugin. A comparison against an older cached copy measures the plugin, not the model. To check:
  - Claude Code: `ls -l ~/.claude/plugins/cache/my-claude/flow` points at this repo.
  - OMP: `omp plugin list` shows the same version. If not, force-reinstall it.
- **Known OMP issues.** Two open issues affect OMP:
  - #38: skills named `flow:triage` aren't found. If the build reports "Unknown skill", that's this bug, not the model.
  - #37: `/flow:init` doesn't work. Not needed here: the board is already set up.
- **Two clones,** one per harness. A build and its verify agent switch branches in their own checkout, so the two runs can't share one:
  ```bash
  cd ~/Gopath/src/github.com/andboson
  git clone git@github.com:andboson/mock-server.git mock-server-A   # Claude Code + Sonnet
  git clone git@github.com:andboson/mock-server.git mock-server-B   # OMP + local model
  ```
  Both already exist. Before each run, bring them to the same commit:
  ```bash
  for d in mock-server-A mock-server-B; do git -C $d switch -q main && git -C $d pull -q; done
  ```
- **Picking a ticket.** It should be small, clear, and checkable from outside: an API or HTTP behaviour change. Good first candidates are #32 (match on request headers) and #31 (JSON-aware body matching). Avoid tickets that mostly touch docs or UI: acceptance tests can't check them, and the blind review has little to score.

## Steps

### 1. Triage once, approve the brief
In the main clone, run `/flow #N`, triage the issue, and approve the brief. This happens **once**, so both builds get the same contract. Comparing triage itself is a separate experiment.

### 2. Make the twins
```bash
cd ~/Gopath/src/github.com/andboson/mock-server-A
$B/twin.sh N
# twin A: #61 https://github.com/andboson/mock-server/issues/61
# twin B: #62 https://github.com/andboson/mock-server/issues/62
```
Leave issue #N where it is. You close it at the end.

### 3. Write the held-out acceptance tests
Do this **before** either build, from the brief's acceptance criteria only, and keep the tests outside both clones.

- They are the strongest quality signal. A PR that passes its own tests but fails yours tested what it built, not what the brief asked for.
- Put them in a folder that mirrors repo paths, for example `~/flow-compare/32/accept/internal/services/server/accept_test.go`.
- Name every test `TestAccept…`.
- Test only through the public surface (HTTP routes and JSON fields the brief names), so both implementations compile against them.
- Give helpers unique names. The file lands next to existing tests in the same package, and a duplicate name such as `newTestServer` breaks the build for that PR.

Template for mock-server, assuming the brief names a `request_headers` field. Adjust it to the brief's real AC:

```go
package server

import (
	"bytes"
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/andboson/mock-server/internal/services/expectations"
	"github.com/andboson/mock-server/internal/templates"
	"github.com/stretchr/testify/require"
)

func acceptServer(t *testing.T) *Server {
	t.Helper()
	tpls, err := templates.NewTemplates()
	require.NoError(t, err)
	return NewServer(":0", tpls, expectations.NewStore())
}

func acceptDo(srv *Server, method, path, body string, hdr map[string]string) *httptest.ResponseRecorder {
	req := httptest.NewRequest(method, path, bytes.NewBufferString(body))
	for k, v := range hdr {
		req.Header.Set(k, v)
	}
	w := httptest.NewRecorder()
	srv.server.Handler.ServeHTTP(w, req)
	return w
}

// AC: an expectation with request_headers matches only requests carrying those headers.
func TestAcceptHeaderMatch(t *testing.T) {
	srv := acceptServer(t)
	w := acceptDo(srv, http.MethodPost, "/api/expectation",
		`{"method":"GET","path":"/x","request_headers":{"X-Env":"staging"},"status_code":200}`, nil)
	require.Equal(t, http.StatusCreated, w.Code, w.Body.String())

	require.Equal(t, http.StatusOK, acceptDo(srv, http.MethodGet, "/x", "", map[string]string{"X-Env": "staging"}).Code)
	require.Equal(t, http.StatusNotFound, acceptDo(srv, http.MethodGet, "/x", "", nil).Code)
}
```

Check that the tests compile and fail on `main` before any build. A test that passes on `main` doesn't test the change:
```bash
cd ~/Gopath/src/github.com/andboson/mock-server-A
cp -r ~/flow-compare/32/accept/. . && go test -count=1 -run '^TestAccept' ./internal/services/server/
git checkout . && git clean -fdq -- '*accept_test.go'
```

### 4. Build both, hands off
| | A | B |
|---|---|---|
| Directory | `mock-server-A` | `mock-server-B` |
| Start | `claude --model sonnet` | `omp` (local model) |
| Command | `/flow #<twin A>` → **Implement** | `/flow #<twin B>` → **Implement** |

- The runs can go at the same time: they use different clones, issues and branches.
- Answer **nothing** during a build. If one asks a question or marks the issue blocked, write that down as a result; don't help it.
- Wait for each verify agent's report, which says the PR is reviewed and green, or what is left.
- Write down the start and end time of each run, or rely on `stats.py`.
- Don't merge anything yet.

### 5. Score
From either clone:
```bash
$B/score.py <PR_A> <PR_B> ~/flow-compare/32/accept > ~/flow-compare/32/score.md
```
What each row means:

| Row | Meaning |
|---|---|
| diff | lines added and removed, files changed |
| commits | commits on the PR: 1 means it went green with no fix rounds |
| ci / flow/review | final state of CI and the verify agent's status |
| findings | the `## Review findings` section by severity, a rough count of the verify agent's fixes |
| acceptance | your `TestAccept*` results on the PR head; `build failed` means it doesn't compile against the brief's API |
| blind ac / bugs / tests / scope / simplicity | 0–5 from the judge, averaged over two runs with the A/B order swapped |
| blind verdicts | how many of the two runs preferred each PR |

The judge is `opus` by default. To choose another, set `REVIEW_MODEL=… $B/score.py …`. It runs from a temp directory with no tools. It sees only the brief and the two diffs, labelled X and Y in random order, never which harness built which.

### 6. Cost
```bash
$B/stats.py ~/Gopath/src/github.com/andboson/mock-server-A >> ~/flow-compare/32/score.md
$B/stats.py ~/Gopath/src/github.com/andboson/mock-server-B >> ~/flow-compare/32/score.md
```
Each line shows wall time, turns, input, cache-read and output tokens, and tool errors for the newest session in that directory. Wall time runs from the session's first entry to its last, idle time included. If you used the directory for anything after the build, pass the build's session file as a second argument.

### 7. Clean up
- Merge the better PR (`/flow #<twin>` offers it once the PR qualifies).
- Close the other PR with a comment linking to `score.md`, and delete its branch.
- Close the losing twin issue as not planned, and close #N as a duplicate of the merged twin.
- Delete the `refs/flow-compare/*` refs that `score.py` fetched:
  ```bash
  git for-each-ref --format='%(refname)' refs/flow-compare | xargs -rn1 git update-ref -d
  ```

## Reading the results

- **Acceptance results and blind AC first, everything else second.** A smaller diff or fewer tokens doesn't matter if the brief isn't met.
- **Count the verify agent's fixes against the build.** Many important findings mean the build was weak and review rescued it. Also compare the PR's first commit (the build alone) with its final head.
- **One ticket is noise.** Run 3–5 tickets of different kinds (a bug, a small feature, an API plus docs change) before concluding anything. The local model varies more between runs: if you can, build its twin twice.
- **Keep a log.** Store each ticket's `score.md` in one folder, such as `~/flow-compare/<ticket>/`, and compare across tickets.
