check_user_paths() {
  local actual="$WORK/user-paths.actual"
  local expected="$WORK/user-paths.expected"
  local unexpected="$WORK/user-paths.unexpected"
  local missing="$WORK/user-paths.missing"
  local pattern='/(Users|home)/[A-Za-z0-9][A-Za-z0-9._-]*(/[A-Za-z0-9._@%+=:,~-]+)*'
  local file relative_path matches user_path count

  : >"$actual"
  while IFS= read -r -d '' file; do
    relative_path=${file#"$PUBLIC_SOURCE/"}
    is_runtime_source "$relative_path" || continue

    if matches=$(LC_ALL=C grep -Eo "$pattern" "$file"); then
      while IFS= read -r user_path; do
        printf '%s\t%s\n' "$relative_path" "$user_path" >>"$actual"
      done <<<"$matches"
    fi
  done < <(find "$PUBLIC_SOURCE" -type f -print0)

  LC_ALL=C sort -u "$actual" -o "$actual"
  LC_ALL=C awk '!/^[[:space:]]*(#|$)/' "$BASELINE" | LC_ALL=C sort -u >"$expected"
  comm -13 "$expected" "$actual" >"$unexpected"
  comm -23 "$expected" "$actual" >"$missing"

  if [[ -s "$unexpected" || -s "$missing" ]]; then
    if [[ -s "$unexpected" ]]; then
      printf 'error: unexpected public user-specific absolute paths:\n' >&2
      while IFS= read -r user_path; do
        printf '  + %s\n' "$user_path" >&2
      done <"$unexpected"
    fi
    if [[ -s "$missing" ]]; then
      printf 'error: stale entries in %s:\n' "${BASELINE#"$ROOT/"}" >&2
      while IFS= read -r user_path; do
        printf '  - %s\n' "$user_path" >&2
      done <"$missing"
    fi
    return 1
  fi

  count=$(wc -l <"$actual")
  count=${count//[[:space:]]/}
  printf 'ok: public user-specific paths match migration baseline (%d entries)\n' "$count"
}

check_workstation_readiness_contract() {
  mkdir -p "$WORK/readiness-home" "$WORK/readiness-tmp"
  (
    cd "$PUBLIC_SOURCE"
    HOME="$WORK/readiness-home" TMPDIR="$WORK/readiness-tmp" \
      python3 -I -S -B -m unittest discover -s tests -p 'test_workstation_readiness.py'
  )
  printf 'ok: filesystem-only readiness contract fixtures\n'
}

check_json_files "$PUBLIC_SOURCE" 'public source'
check_workstation_readiness_contract
check_user_paths
"$ROOT/tests/portability/test-protected-local-state.sh" "$ROOT"
