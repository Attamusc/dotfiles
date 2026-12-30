check_documentation_contract() {
  local readme="$PUBLIC_SOURCE/README.md"
  local overlays="$PUBLIC_SOURCE/docs/private-overlays.md"
  local smoke="$PUBLIC_SOURCE/docs/fedora-smoke-checks.html"
  local instructions="$PUBLIC_SOURCE/.github/copilot-instructions.md"
  local workflows="$PUBLIC_SOURCE/docs/pi-workflows.md"

  [[ -f "$readme" && -f "$overlays" && -f "$smoke" && -f "$instructions" && -f "$workflows" ]] || \
    fail "supported-platform documentation is incomplete"
  for required in \
    '## Supported platforms' \
    '## Before bootstrap' \
    '## Bootstrap' \
    '### Package authority' \
    '## Machine-local configuration' \
    '## Preview and apply' \
    '## Focused smoke checks' \
    '## Rollback' \
    'macOS on Apple silicon or Intel' \
    'Fedora 44 on x86_64' \
    'Attamusc/pi-lsp' \
    'gh auth status --hostname github.com' \
    'scripts/check-portability.sh' \
    'chezmoi diff' \
    'chezmoi apply' \
    'docs/adr/0009-rex-primary-pi-terminal-on-macos.md' \
    'docs/adr/0011-rex-only-workstation.md' \
    'docs/private-overlays.md'; do
    grep -Fq "$required" "$readme" || fail "README is missing required documentation anchor: $required"
  done
  grep -Fq 'Private `packages` and `extensions` append to public arrays' "$overlays" || \
    fail "private overlay array semantics are undocumented"
  grep -Fq '.data-private/pi/agent/model-providers.json' "$overlays" || \
    fail "private Pi model-provider routing is undocumented"
  grep -Fq 'MCP maps merge by server key' "$overlays" || \
    fail "private MCP merge semantics are undocumented"
  grep -Fq 'Authenticate Git and `gh`' "$instructions" || \
    fail "agent bootstrap guidance omits private package authentication"
  if grep -Eiq '(Ubuntu|Codespaces|Linuxbrew).*(is|are)[[:space:]]+supported([[:space:].,]|$)' "$readme"; then
    fail "README advertises a retired platform or mux fallback"
  fi
  if grep -Fq 'zsh -lic' "$readme" "$smoke"; then
    fail "smoke guidance starts a nested login shell that Fedora clears on exit"
  fi
  for required in \
    'git:github.com/Attamusc/pi-workflows@193c9edf7f2104704877588cf40c4460b45c7e48' \
    'trusted in-process' \
    'Dynamic source alone' \
    'Node 24' \
    'is the original tool-free automatic validator:' \
    '`atta-investigate` is additionally automatic-eligible only after native exact-source' \
    'Eleven saved workflows are managed' \
    'Pi-only workflow guard' \
    'never emitted into discovery' \
    '`diagnose-and-fix` | deferred' \
    '`portability-phase` | deferred' \
    'audit and reconstruction' \
    'fresh terminal'; do
    grep -Fq "$required" "$workflows" || fail "pi-workflows documentation is missing: $required"
  done
  ! grep -Eiq 'saved workflows? (is|are) sandboxed|resume execution' "$workflows" || \
    fail "pi-workflows documentation overclaims sandboxing or execution resume"

  printf 'ok: supported-platform and local-ownership documentation\n'
}

ci_contract_matches() {
  local workflow=$1

  jq -e '
    (keys | sort) == ["concurrency", "jobs", "name", "on", "permissions"] and
    .name == "Portability contracts" and
    (.on | keys | sort) == ["pull_request", "push", "workflow_dispatch"] and
    .on.pull_request == {} and
    .on.push == {"branches": ["main"]} and
    .on.workflow_dispatch == {} and
    .permissions == {"contents": "read"} and
    .concurrency == {
      "group": "portability-${{ github.ref }}",
      "cancel-in-progress": true
    } and
    (.jobs | keys) == ["check"] and
    (.jobs.check | keys | sort) == ["name", "runs-on", "steps", "timeout-minutes"] and
    .jobs.check.name == "Check repository contracts" and
    .jobs.check["runs-on"] == "ubuntu-24.04" and
    .jobs.check["timeout-minutes"] == 10 and
    (.jobs.check.steps | length) == 3 and
    .jobs.check.steps[0] == {
      "name": "Check out repository",
      "uses": "actions/checkout@11d5960a326750d5838078e36cf38b85af677262"
    } and
    .jobs.check.steps[1].name == "Install checker dependencies" and
    (.jobs.check.steps[1].run | split("\n")) == [
      "sudo apt-get update",
      "sudo apt-get install --yes zsh",
      "bash .github/scripts/install-chezmoi.sh"
    ] and
    .jobs.check.steps[2] == {
      "name": "Check portability contracts",
      "run": "scripts/check-portability.sh"
    }
  ' "$workflow" >/dev/null
}

check_ci_contract() {
  local workflow="$PUBLIC_SOURCE/.github/workflows/portability.yml"
  local probe="$WORK/portability-ci-probe.json"

  [[ -f "$workflow" ]] || fail "missing focused portability CI workflow"
  ci_contract_matches "$workflow" || fail "focused portability CI structure violates its exact contract"

  jq '.on.pull_request_target = {}' "$workflow" >"$probe"
  ! ci_contract_matches "$probe" || fail "CI contract permits pull_request_target"
  jq '.permissions.issues = "write"' "$workflow" >"$probe"
  ! ci_contract_matches "$probe" || fail "CI contract permits write permissions"
  jq 'del(.jobs.check["timeout-minutes"])' "$workflow" >"$probe"
  ! ci_contract_matches "$probe" || fail "CI contract permits a missing timeout"
  jq '.concurrency["cancel-in-progress"] = false' "$workflow" >"$probe"
  ! ci_contract_matches "$probe" || fail "CI contract permits disabled cancellation"
  jq '.jobs.check.steps[2].run = "# scripts/check-portability.sh"' "$workflow" >"$probe"
  ! ci_contract_matches "$probe" || fail "CI contract accepts a commented-out checker"
  jq '.jobs.check.steps[2].run = "bash ./install.sh"' "$workflow" >"$probe"
  ! ci_contract_matches "$probe" || fail "CI contract permits bootstrap execution"
  jq '.jobs.check.steps[2].run = "chezmoi --source . apply"' "$workflow" >"$probe"
  ! ci_contract_matches "$probe" || fail "CI contract permits alternate apply syntax"

  jq -e '
    .jobs.check["runs-on"] == "ubuntu-24.04" and
    (.jobs.check.steps[2].run | split("\n")[1]) == "bash .github/scripts/install-chezmoi.sh"
  ' "$PUBLIC_SOURCE/.github/workflows/claude-config.yml" >/dev/null || fail "Claude CI bootstrap drift"
  bash "$PUBLIC_SOURCE/tests/portability/test-ci-bootstrap.sh"
  printf 'ok: focused portability CI contract\n'
}

check_documentation_contract
check_ci_contract
