#!/usr/bin/env bash

set -Eeuo pipefail

TEST_ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
TMP_DIR=$(mktemp -d)
trap 'rm -rf -- "$TMP_DIR"' EXIT

TEST_SYSCTL_DIR="${TMP_DIR}/sysctl.d"
TEST_SYSCTL_MAIN="${TMP_DIR}/sysctl.conf"
TEST_BACKUP_ROOT="${TMP_DIR}/backups"
TEST_STATE_FILE="${TMP_DIR}/vps-init-opt"
MOCK_BIN="${TMP_DIR}/bin"
MOCK_SYSCTL_MAP="${TMP_DIR}/sysctl_live.tsv"

mkdir -p "$TEST_SYSCTL_DIR" "$TEST_BACKUP_ROOT" "$MOCK_BIN"

cat <<'EOF' > "${MOCK_BIN}/sysctl"
#!/usr/bin/env bash
if [[ "${1:-}" == "-n" ]]; then
  key="${2:-}"
  awk -F'\t' -v k="$key" '$1 == k { print $2; found=1; exit } END { exit(found ? 0 : 1) }' "${MOCK_SYSCTL_MAP}"
  exit $?
fi
exit 0
EOF
chmod +x "${MOCK_BIN}/sysctl"

export PATH="${MOCK_BIN}:${PATH}"
export VPS_INIT_SOURCE_ONLY=1
export VPS_SYSCTL_DIR="$TEST_SYSCTL_DIR"
export VPS_SYSCTL_CONF="$TEST_SYSCTL_MAIN"
export VPS_SYSCTL_BACKUP_ROOT="$TEST_BACKUP_ROOT"
export VPS_STATE_FILE="$TEST_STATE_FILE"
export VPS_SYSCTL_SCAN_SYSTEM_DIRS=0
export MOCK_SYSCTL_MAP

# shellcheck disable=SC1091
source "$TEST_ROOT/init.sh"

assert_eq() {
  local expected="$1" actual="$2" msg="${3:-}"
  if [[ "$actual" != "$expected" ]]; then
    printf 'ASSERT FAILED %s: expected=[%s] actual=[%s]\n' "$msg" "$expected" "$actual" >&2
    exit 1
  fi
}

# 1. Verify single source path & backup isolation constants
assert_eq "${TEST_SYSCTL_DIR}/99-vps-init-suite.conf" "$SYSCTL_TARGET" "SYSCTL_TARGET"
assert_eq "$TEST_BACKUP_ROOT" "$SYSCTL_BACKUP_ROOT" "SYSCTL_BACKUP_ROOT"

# 2. Keepalive profile normalization
normalize_keepalive_profile standard
assert_eq "standard" "$KEEPALIVE_PROFILE" "ka standard"
assert_eq "90/10/3" "${TCP_KA_TIME}/${TCP_KA_INTVL}/${TCP_KA_PROBES}" "ka standard values"

normalize_keepalive_profile kakao
assert_eq "social" "$KEEPALIVE_PROFILE" "ka kakao alias"
assert_eq "30/10/3" "${TCP_KA_TIME}/${TCP_KA_INTVL}/${TCP_KA_PROBES}" "ka social values"

normalize_keepalive_profile fast
assert_eq "fast" "$KEEPALIVE_PROFILE" "ka fast"
assert_eq "20/5/3" "${TCP_KA_TIME}/${TCP_KA_INTVL}/${TCP_KA_PROBES}" "ka fast values"

# 3. Stray .bak archiving leaves zero .bak/.old files in sysctl.d/
printf 'net.ipv4.tcp_keepalive_time = 600\n' > "${SYSCTL_DIR}/99-vps-init-suite.conf.bak"
printf 'net.ipv4.tcp_fastopen = 3\n' > "${SYSCTL_DIR}/99-old.conf.old"
printf 'net.ipv4.tcp_fastopen = 3\n' > "${SYSCTL_DIR}/99-save.conf.bak.20261201"
archive_stray_sysctl_baks >/dev/null
stray_left=$(list_stray_sysctl_baks | wc -l | tr -d '[:space:]')
assert_eq "0" "$stray_left" "stray bak left"
bak_archived=$(find "$TEST_BACKUP_ROOT" -type f \( -name '*bak*' -o -name '*.old' \) | wc -l | tr -d '[:space:]')
[[ "$bak_archived" -eq 3 ]] || { printf 'Expected 3 archived baks, got %s\n' "$bak_archived" >&2; exit 1; }

# 4. Legacy suite-managed 99-zzz-vps-init.conf is migrated; manual 99-z-user.conf is NOT auto-deleted
cat <<'EOF' > "${SYSCTL_DIR}/99-zzz-vps-init.conf"
# Managed by vps-init-suite init.sh v1.19.9
net.ipv4.tcp_keepalive_time = 90
EOF
cat <<'EOF' > "${SYSCTL_DIR}/99-z-user.conf"
# User custom override
net.ipv4.tcp_keepalive_time = 600
net.ipv4.tcp_fastopen = 3
vm.dirty_ratio = 15
EOF
cat <<'EOF' > "$TEST_SYSCTL_MAIN"
net.ipv4.ip_local_port_range = 32768	60999
net.netfilter.nf_conntrack_tcp_timeout_established = 7200
net.core.printk = 4 4 1 7
EOF
ln -sf ../sysctl.conf "${SYSCTL_DIR}/99-sysctl.conf" 2>/dev/null || cp "$TEST_SYSCTL_MAIN" "${SYSCTL_DIR}/99-sysctl.conf"

migrate_legacy_managed_sysctl >/dev/null
[[ ! -e "${SYSCTL_DIR}/99-zzz-vps-init.conf" ]] || { echo "99-zzz-vps-init.conf should be migrated" >&2; exit 1; }
[[ -f "${SYSCTL_DIR}/99-z-user.conf" ]] || { echo "manual 99-z-user.conf must not be deleted by legacy migration" >&2; exit 1; }

# 5. Render single source with social profile & verify BBR + fq baseline + no dup keys
normalize_keepalive_profile social
BW_MBPS=500; RTT_MS=160; CONN_TIER=1; FQ_MAXRATE_MBIT=450; INIT_CWND=20
TCP_MAX_BUF=25165824; TCP_DEF_BUF=65536; TCP_MEM_PAGES="31456 62912 125824"; TCP_NOTSENT_LOWAT=65536
TCP_ADV_WIN_SCALE=2; BACKLOG_LIMIT=16384; CONNTRACK_MAX=262144; NOFILE_LIMIT=1048576; CC_ALGO="bbr"; IPV6_ENABLED=0
disable_ipv6_block=$'net.ipv6.conf.all.disable_ipv6 = 1\nnet.ipv6.conf.default.disable_ipv6 = 1\nnet.ipv6.conf.lo.disable_ipv6 = 1'
conntrack_block=""
content=$(render_sysctl_content "$disable_ipv6_block" "$conntrack_block")
managed_keys=$(printf '%s\n' "$content" | awk '{l=$0; sub(/\r$/,"",l); if(l~/^[[:space:]]*$/||l~/^[[:space:]]*[#;]/) next; eq=index(l,"="); if(eq>0){k=substr(l,1,eq-1); gsub(/^[[:space:]]+|[[:space:]]+$/,"",k); print k}}')

# 6. conflict_action=report must NOT modify user files
before_user=$(cat "${SYSCTL_DIR}/99-z-user.conf")
before_main=$(cat "$TEST_SYSCTL_MAIN")
report_out=$(scan_and_handle_sysctl_conflicts report "$managed_keys")
assert_eq "$before_user" "$(cat "${SYSCTL_DIR}/99-z-user.conf")" "report must keep 99-z-user.conf untouched"
assert_eq "$before_main" "$(cat "$TEST_SYSCTL_MAIN")" "report must keep sysctl.conf untouched"
grep -q "会覆盖我方" <<<"$report_out" || { echo "Expected override warning in report output: $report_out" >&2; exit 1; }
grep -q "net.ipv4.tcp_keepalive_time" <<<"$report_out" || { echo "Expected keepalive conflict in report output" >&2; exit 1; }
grep -q "net.ipv4.ip_local_port_range" <<<"$report_out" || { echo "Expected ip_local_port_range conflict in report output" >&2; exit 1; }

# 7. Write single source twice -> idempotent, zero duplicate keys, zero redundant backups
write_sysctl_single_source "$content" >/dev/null
save_state
prev_cnt_1=$(find "$TEST_BACKUP_ROOT" -maxdepth 1 -name 'previous-*' | wc -l | tr -d '[:space:]')
write_sysctl_single_source "$content" >/dev/null
prev_cnt_2=$(find "$TEST_BACKUP_ROOT" -maxdepth 1 -name 'previous-*' | wc -l | tr -d '[:space:]')
assert_eq "$prev_cnt_1" "$prev_cnt_2" "idempotent write should not create extra previous backup"
dups=$(parse_sysctl_file_entries "$SYSCTL_TARGET" | cut -f1 | sort | uniq -d)
assert_eq "" "$dups" "99-vps-init-suite.conf must have zero duplicate keys"
grep -qx 'net.core.default_qdisc = fq' "$SYSCTL_TARGET"
grep -qx 'net.ipv4.tcp_congestion_control = bbr' "$SYSCTL_TARGET"
grep -qx 'net.ipv4.tcp_keepalive_time = 30' "$SYSCTL_TARGET"
grep -qx 'net.ipv4.tcp_keepalive_intvl = 10' "$SYSCTL_TARGET"
grep -qx 'net.ipv4.tcp_keepalive_probes = 3' "$SYSCTL_TARGET"

# Populate mock live sysctl map matching 99-vps-init-suite.conf EXCEPT overridden tcp_keepalive_time=600
parse_sysctl_file_entries "$SYSCTL_TARGET" | awk -F'\t' '{print $1 "\t" $2}' > "$MOCK_SYSCTL_MAP"
awk -F'\t' 'BEGIN{OFS="\t"} $1=="net.ipv4.tcp_keepalive_time"{$2="600"} {print}' "$MOCK_SYSCTL_MAP" > "${MOCK_SYSCTL_MAP}.tmp"
mv "${MOCK_SYSCTL_MAP}.tmp" "$MOCK_SYSCTL_MAP"

# 8. --check-sysctl should detect override from 99-z-user.conf and return 1
set +e
chk_out=$(check_sysctl_sources)
chk_rc=$?
set -e
assert_eq "1" "$chk_rc" "check_sysctl_sources should fail when overridden"
grep -q "99-z-user.conf:2" <<<"$chk_out" || { echo "Expected last writer 99-z-user.conf:2 in output: $chk_out" >&2; exit 1; }
grep -q "实际=600" <<<"$chk_out" || { echo "Expected live value 600 in output: $chk_out" >&2; exit 1; }
grep -q "预期=30" <<<"$chk_out" || { echo "Expected expected value 30 in output: $chk_out" >&2; exit 1; }

# 9. conflict_action=comment comments ONLY conflicting lines, preserves unrelated lines, and is idempotent
scan_and_handle_sysctl_conflicts comment "$managed_keys" >/dev/null
grep -q '^# \[disabled by vps-init-suite' "${SYSCTL_DIR}/99-z-user.conf" || { echo "Expected disabled comment in 99-z-user.conf" >&2; exit 1; }
grep -qx 'vm.dirty_ratio = 15' "${SYSCTL_DIR}/99-z-user.conf" || { echo "Unrelated vm.dirty_ratio must remain active" >&2; exit 1; }
grep -qx 'net.core.printk = 4 4 1 7' "$TEST_SYSCTL_MAIN" || { echo "Unrelated net.core.printk must remain active" >&2; exit 1; }
after_comment_1=$(cat "${SYSCTL_DIR}/99-z-user.conf")
scan_and_handle_sysctl_conflicts comment "$managed_keys" >/dev/null
assert_eq "$after_comment_1" "$(cat "${SYSCTL_DIR}/99-z-user.conf")" "comment action must be idempotent"

# 10. Re-enable a line in 99-z-user.conf & verify conflict_action=archive moves regular file and comments sysctl.conf
printf 'net.ipv4.tcp_fastopen = 3\nvm.dirty_ratio = 20\n' > "${SYSCTL_DIR}/99-z-archive-me.conf"
printf 'net.ipv4.tcp_keepalive_time = 7200\nnet.core.printk = 4 4 1 7\n' > "$TEST_SYSCTL_MAIN"
scan_and_handle_sysctl_conflicts archive "$managed_keys" >/dev/null
[[ ! -e "${SYSCTL_DIR}/99-z-archive-me.conf" ]] || { echo "archive should move 99-z-archive-me.conf" >&2; exit 1; }
[[ -f "$TEST_SYSCTL_MAIN" ]] || { echo "archive must NOT move sysctl.conf" >&2; exit 1; }
grep -q '^# \[disabled by vps-init-suite' "$TEST_SYSCTL_MAIN" || { echo "archive should comment conflicting line in sysctl.conf" >&2; exit 1; }
grep -qx 'net.core.printk = 4 4 1 7' "$TEST_SYSCTL_MAIN" || { echo "archive must preserve unrelated line in sysctl.conf" >&2; exit 1; }

# 11. Now restore live tcp_keepalive_time=30 and confirm check_sysctl_sources returns 0 cleanly!
# Also remove non-conflicting commented-only 99-z-user.conf? Wait: commented lines aren't active, so it shouldn't conflict!
# Remove unrelated 99-sysctl.conf copy if symlink failed (Windows Git Bash might copy instead of symlink)
rm -f "${SYSCTL_DIR}/99-sysctl.conf"
ln -sf ../sysctl.conf "${SYSCTL_DIR}/99-sysctl.conf" 2>/dev/null || true
parse_sysctl_file_entries "$SYSCTL_TARGET" | awk -F'\t' '{print $1 "\t" $2}' > "$MOCK_SYSCTL_MAP"
set +e
chk_clean_out=$(check_sysctl_sources)
chk_clean_rc=$?
set -e
if [[ "$chk_clean_rc" -ne 0 ]]; then
  printf 'Expected clean check_sysctl_sources rc=0, got %s\n%s\n' "$chk_clean_rc" "$chk_clean_out" >&2
  exit 1
fi
grep -q "99-vps-init-suite.conf:" <<<"$chk_clean_out" || { echo "Expected 99-vps-init-suite.conf as last writer" >&2; exit 1; }

# 12. Verify Xray sockopt.tcpUserTimeout stacking warning
MOCK_DB="${TMP_DIR}/x-ui.db"
find_xui_db() { printf '%s\n' "$MOCK_DB"; }
if ! python3 -c "import sqlite3" >/dev/null 2>&1; then
  real_py=$(command -v python || true)
  if [[ -n "$real_py" ]] && "$real_py" -c "import sqlite3" >/dev/null 2>&1; then
    printf '#!/usr/bin/env bash\nexec "%s" "$@"\n' "$real_py" > "${MOCK_BIN}/python3"
    chmod +x "${MOCK_BIN}/python3"
  fi
fi
if python3 -c "import sqlite3" >/dev/null 2>&1; then
  python3 - "$MOCK_DB" <<'PY'
import json, sqlite3, sys
conn = sqlite3.connect(sys.argv[1])
conn.execute("CREATE TABLE settings (id INTEGER PRIMARY KEY, key TEXT, value TEXT)")
tpl = {"outbounds": [{"tag": "direct", "streamSettings": {"sockopt": {"tcpUserTimeout": 15000, "tcpKeepAliveIdle": 20, "tcpKeepAliveInterval": 5}}}]}
conn.execute("INSERT INTO settings (key, value) VALUES (?, ?)", ("xrayTemplateConfig", json.dumps(tpl)))
conn.commit()
conn.close()
PY
  so_out=$(check_xray_sockopt_stacking 30 10 3)
  grep -q "风险:" <<<"$so_out" || { echo "Expected tcpUserTimeout stacking risk warning: $so_out" >&2; exit 1; }
  so_clean=$(check_xray_sockopt_stacking 90 10 3)
  # 15000ms <= 30000ms probe window, should still warn on standard too
  grep -q "风险:" <<<"$so_clean" || { echo "Expected tcpUserTimeout < probe window warning: $so_clean" >&2; exit 1; }
fi

# 13. Verify stale fq maxrate removal (mq and single-queue) + verify_optimization reverse warning
TC_LOG="${TMP_DIR}/tc.log"
TC_STATE="${TMP_DIR}/tc_state"
FQ_SNIPPET="${TMP_DIR}/fq_snippet.sh"
sed -n '/^# 4\. 强制即时生效 fq 队列/,/^# 5\. 多核单队列网卡/p' "${TEST_ROOT}/init.sh" | sed '$d' > "$FQ_SNIPPET"
grep -q 'HAS_ACTIVE_MAXRATE' "$FQ_SNIPPET" || { echo "Failed to extract fq snippet" >&2; exit 1; }

cat > "${MOCK_BIN}/tc" <<EOF
#!/usr/bin/env bash
printf '%s\n' "\$*" >> "${TC_LOG}"
case "\$1 \$2" in
  "qdisc show")
    cat "${TC_STATE}"
    ;;
  "class show")
    if grep -q '^qdisc mq 1:' "${TC_STATE}"; then
      printf 'class mq 1:1 root\nclass mq 1:2 root\n'
    fi
    ;;
esac
exit 0
EOF
chmod +x "${MOCK_BIN}/tc"

# 13a. mq 1: with stale maxrate 450Mbit must del + replace both child queues when FQ_MAXRATE_MBIT=0
: > "$TC_LOG"
cat > "$TC_STATE" <<'EOF'
qdisc mq 1: root
qdisc fq 8001: parent 1:1 limit 10000p maxrate 450Mbit refill_delay 40ms
qdisc fq 8002: parent 1:2 limit 10000p maxrate 450Mbit refill_delay 40ms
EOF
DEF_DEV="eth7" FQ_MAXRATE_MBIT=0 bash "$FQ_SNIPPET"
grep -qx 'qdisc del dev eth7 parent 1:1' "$TC_LOG" || { echo "Expected mq del parent 1:1"; cat "$TC_LOG"; exit 1; }
grep -qx 'qdisc replace dev eth7 parent 1:1 fq' "$TC_LOG" || { echo "Expected mq replace parent 1:1 fq"; cat "$TC_LOG"; exit 1; }
grep -qx 'qdisc del dev eth7 parent 1:2' "$TC_LOG" || { echo "Expected mq del parent 1:2"; cat "$TC_LOG"; exit 1; }
grep -qx 'qdisc replace dev eth7 parent 1:2 fq' "$TC_LOG" || { echo "Expected mq replace parent 1:2 fq"; cat "$TC_LOG"; exit 1; }

# 13b. single-queue with stale maxrate 450Mbit must del + replace root when FQ_MAXRATE_MBIT=0
: > "$TC_LOG"
printf 'qdisc fq 8001: root limit 10000p maxrate 450Mbit refill_delay 40ms\n' > "$TC_STATE"
DEF_DEV="eth0" FQ_MAXRATE_MBIT=0 bash "$FQ_SNIPPET"
grep -qx 'qdisc del dev eth0 root' "$TC_LOG" || { echo "Expected single-queue del root"; cat "$TC_LOG"; exit 1; }
grep -qx 'qdisc replace dev eth0 root fq' "$TC_LOG" || { echo "Expected single-queue replace root fq"; cat "$TC_LOG"; exit 1; }

# 13c. maxrate unlimited must NOT trigger del
: > "$TC_LOG"
printf 'qdisc fq 8001: root limit 10000p maxrate unlimited refill_delay 40ms\n' > "$TC_STATE"
DEF_DEV="eth0" FQ_MAXRATE_MBIT=0 bash "$FQ_SNIPPET"
if grep -q 'qdisc del' "$TC_LOG"; then
  echo "Unexpected del when maxrate is unlimited" >&2
  cat "$TC_LOG" >&2
  exit 1
fi

# 13d. verify_optimization must warn when FQ_MAXRATE_MBIT=0 but maxrate 450Mbit remains, and pass when cleared
cat > "${MOCK_BIN}/ip" <<'EOF'
#!/usr/bin/env bash
if [[ "$*" == "-4 route show default" ]]; then
  printf 'default via 192.0.2.1 dev eth7 initcwnd 32 initrwnd 32\n'
fi
exit 0
EOF
cat > "${MOCK_BIN}/curl" <<'EOF'
#!/usr/bin/env bash
printf 'HTTP/2 204\r\n'
exit 0
EOF
chmod +x "${MOCK_BIN}/ip" "${MOCK_BIN}/curl"
cat > "${MOCK_BIN}/sysctl" <<'EOF'
#!/usr/bin/env bash
if [[ "$1" == "-n" ]]; then
  case "$2" in
    net.ipv4.tcp_congestion_control) echo "bbr" ;;
    net.ipv4.tcp_slow_start_after_idle) echo "0" ;;
    net.ipv4.tcp_no_metrics_save) echo "1" ;;
    net.ipv4.tcp_frto) echo "2" ;;
    net.ipv4.tcp_rmem) echo "4096 65536 33554432" ;;
    net.core.wmem_default) echo "262144" ;;
    net.ipv4.tcp_mem) echo "62656 125312 250624" ;;
    net.ipv4.tcp_notsent_lowat) echo "131072" ;;
    net.ipv4.tcp_syn_retries) echo "3" ;;
    net.ipv4.tcp_retries2) echo "10" ;;
    net.ipv4.tcp_keepalive_time) echo "90" ;;
    net.ipv4.tcp_keepalive_intvl) echo "10" ;;
    net.ipv4.tcp_keepalive_probes) echo "3" ;;
    *) echo "0" ;;
  esac
fi
exit 0
EOF
chmod +x "${MOCK_BIN}/sysctl"
ensure_curl() { return 0; }
save_state
FQ_MAXRATE_MBIT=0
FQ_MAXRATE_ARG="off"
save_state
printf 'qdisc mq 1: root\nqdisc fq 8001: parent 1:1 limit 10000p maxrate 450Mbit\n' > "$TC_STATE"
vo_stale=$(verify_optimization 2>&1 || true)
grep -q '残留软封顶=450Mbit' <<<"$vo_stale" || { echo "Expected stale maxrate WARN in verify_optimization: $vo_stale" >&2; exit 1; }
printf 'qdisc mq 1: root\nqdisc fq 8003: parent 1:1 limit 10000p refill_delay 40ms\n' > "$TC_STATE"
vo_clean=$(verify_optimization 2>&1 || true)
grep -q '\[PASS\] cc=bbr, dev=eth7(fq/无单流限速' <<<"$vo_clean" || { echo "Expected clean fq PASS in verify_optimization: $vo_clean" >&2; exit 1; }

printf '%s\n' "init sysctl tests passed"
