#!/usr/bin/env bash
# 同梱の gdUnit4 でテストを headless 実行する。
#   run_gdunit.sh unit         tests/unit をまとめて 1 プロセスで実行
#   run_gdunit.sh integration  tests/integration を 1 スイート 1 プロセスで実行
#                              （まとめると前のスイートの状態が残って誤ってハングするため）
# 環境変数: GODOT_BIN（必須）、LOG_DIR（ログの出力先、既定は reports/logs）
set -uo pipefail

: "${GODOT_BIN:?GODOT_BIN に Godot の実行ファイルを指定してください}"
LOG_DIR="${LOG_DIR:-reports/logs}"
SUMMARY="${GITHUB_STEP_SUMMARY:-/dev/null}"
mkdir -p "$LOG_DIR"
failed=0

# run_suite <名前> <制限時間（秒）> <テストファイル>...
run_suite() {
  local name="$1" limit="$2"
  shift 2
  local log="$LOG_DIR/$name.log" reason="" code=0 start=$SECONDS file
  local targets=()
  for file in "$@"; do targets+=(-a "$file"); done

  "$GODOT_BIN" --headless --path . -s -d res://addons/gdUnit4/bin/GdUnitCmdTool.gd \
    --ignoreHeadlessMode -c -rd "res://reports/$name" "${targets[@]}" </dev/null >"$log" 2>&1 &
  local pid=$!

  # -d ではスクリプトエラーが起きるとデバッガーで止まり終了しなくなるため、検出したら打ち切る
  while kill -0 "$pid" 2>/dev/null; do
    if grep -q 'Debugger Break' "$log"; then
      reason="スクリプトエラーで停止"
    elif ((SECONDS - start > limit)); then
      reason="${limit} 秒でタイムアウト"
    fi
    if [[ -n "$reason" ]]; then
      kill -9 "$pid" 2>/dev/null
      break
    fi
    sleep 1
  done
  wait "$pid" 2>/dev/null || code=$?

  local plain="$LOG_DIR/$name.txt" summary
  sed 's/\x1b\[[0-9;]*m//g' "$log" >"$plain" && rm "$log"
  summary=$(grep -m 1 'Overall Summary:' "$plain" | sed 's/.*Overall Summary: *//; s/ *| *$//')

  # 終了コード 101 は orphan ノードなどの警告のみで、テスト自体は成功している
  if [[ -z "$reason" ]]; then
    if grep -q 'Debugger Break' "$plain"; then
      reason="スクリプトエラーで停止"
    elif [[ $code -ne 0 && $code -ne 101 ]]; then
      reason="終了コード $code"
    elif [[ ! "$summary" =~ ^[1-9] ]]; then
      reason="テストが実行されていない"
    fi
  fi

  local elapsed=$((SECONDS - start))
  if [[ -z "$reason" ]]; then
    echo "PASS $name (${elapsed}s) $summary"
    echo "| ✅ | $name | ${elapsed}s | ${summary//|/,} |" >>"$SUMMARY"
    return
  fi

  failed=1
  echo "::error title=$name::$reason"
  echo "FAIL $name (${elapsed}s) $reason / $summary"
  echo "| ❌ | $name | ${elapsed}s | $reason ${summary//|/,} |" >>"$SUMMARY"
  echo "::group::$name の失敗内容"
  grep -m 20 -A 8 -E '> test_\w+.* FAILED' "$plain" ||
    grep -m 1 -B 25 -A 2 'Debugger Break' "$plain" ||
    tail -n 40 "$plain"
  echo "::endgroup::"
}

# ファイルの列挙順は環境によって変わるため、常に名前順で実行する
list_suites() {
  grep -rl --include='*.gd' '^extends GdUnitTestSuite' "$1" | LC_ALL=C sort
}

printf '| | テスト | 時間 | 結果 |\n|---|---|---|---|\n' >>"$SUMMARY"

case "${1:-}" in
  unit)
    mapfile -t suites < <(list_suites tests/unit)
    run_suite unit 480 "${suites[@]}"
    ;;
  integration)
    while IFS= read -r file; do
      run_suite "$(basename "$file" .gd)" 120 "$file"
    done < <(list_suites tests/integration)
    ;;
  *)
    echo "usage: $0 unit|integration" >&2
    exit 2
    ;;
esac

exit "$failed"
