#!/usr/bin/env bash
# Live proof that the module's write policy is enough to write to an encrypted log group, that its read
# policy is enough to read and query it, and that neither lets through anything else. The self-test runs
# it once the examples are applied, signed in as the identity that applied them. It needs terraform, aws
# and jq.
#
#   log_access_live.sh <the minimal example's directory> <the complete one's>
#
# As the identity that applied the examples:
#
#   1. the complete example's log group is encrypted with a key of your own. The policy of that key has
#      only the module's statement for CloudWatch Logs.
#
# As a role that holds the complete example's write_policy_json and nothing else:
#
#   2. it makes a log stream and writes a log event to it;
#   3. it is refused the minimal example's log group, and refused the log event that it wrote.
#
# As a role that holds the complete example's read_policy_json and nothing else:
#
#   4. it reads the log event, with the email address in it masked, and finds it with a filter and with a
#      CloudWatch Logs Insights query;
#   5. it is refused the address without the mask, the minimal example's log group, and a write.
#
# It makes both roles itself, trusted by the identity that runs it only, and deletes them and the log
# stream at the end. It deletes them before it starts as well, in case an earlier run was cut short. The
# identity has to be allowed to do so.
#
# Exit: 0 when all of it holds, 1 when something does not. No account id, identity or credential is
# printed.
set -euo pipefail

minimal="$(cd "${1:?Give the directory of the minimal example.}" && pwd)"
complete="$(cd "${2:?Give the directory of the complete example.}" && pwd)"

for tool in aws jq terraform; do
  command -v "$tool" >/dev/null || {
    echo "$tool is not installed." >&2
    exit 1
  }
done

: "${AWS_REGION:?Set AWS_REGION to the Region of the examples.}"
export AWS_PAGER=""

# How often, and how many seconds apart, it asks again for what takes a moment to be true everywhere.
tries="${PROOF_TRIES:-24}"
pause="${PROOF_PAUSE:-5}"

failed=0
# An ARN has the account id in it.
redact() { sed -E 's/[0-9]{12}/<account id>/g' | tr '\n' ' ' | cut -c1-400; }
proved() { printf 'PROVED: %s\n' "$*"; }
wrong() {
  printf 'WRONG:  %s\n' "$*" >&2
  failed=$((failed + 1))
}

output() { terraform -chdir="$1" output -json "$2"; }

other_group="$(output "$minimal" names | jq -r '.[]')"
log_group="$(output "$complete" names | jq -r '.[]')"
write_policy="$(output "$complete" write_policy_json | jq -r .)"
read_policy="$(output "$complete" read_policy_json | jq -r .)"
for value in "$other_group" "$log_group" "$write_policy" "$read_policy"; do
  [[ -n "$value" && "$value" != null ]] || {
    echo "The examples' outputs do not name everything that this proof looks at." >&2
    exit 1
  }
done

# --- As the identity that applied the examples ---------------------------------------------------------

key="$(aws logs describe-log-groups --log-group-name-prefix "$log_group" --output json |
  jq -r --arg name "$log_group" '.logGroups[] | select(.logGroupName == $name) | .kmsKeyId // ""')"
if [[ "$key" == arn:*:kms:* ]]; then
  proved "$log_group is encrypted with a key of your own."
else
  wrong "$log_group should be encrypted with a key of your own, and has ${key:-none}."
fi

# --- The roles ------------------------------------------------------------------------------------------

# A role's name is 64 characters at most, and has no slash.
base="$(tr -c 'A-Za-z0-9' '-' <<<"${log_group#/}" | sed -E 's/-+$//' | cut -c1-50)"
writer="$base-writer"
reader="$base-reader"
stream="live-proof-$(date +%s)"

delete_role() {
  aws iam delete-role-policy --role-name "$1" --policy-name proof >/dev/null 2>&1 || true
  aws iam delete-role --role-name "$1" >/dev/null 2>&1 || true
}

# Whatever happened, the roles go, and the run fails when one does not.
finish() {
  local code=$? role answer
  aws logs delete-log-stream --log-group-name "$log_group" --log-stream-name "$stream" >/dev/null 2>&1 || true
  for role in "$writer" "$reader"; do
    delete_role "$role"
    answer="$(aws iam get-role --role-name "$role" 2>&1 >/dev/null || true)"
    if ! grep -q NoSuchEntity <<<"$answer"; then
      echo "The role $role may still be there. Delete it." >&2
      code=1
    fi
  done
  exit "$code"
}

# Who runs this. A session's ARN is not its role's, and a role can have a path, so it is looked up.
identity="$(aws sts get-caller-identity --query Arn --output text)"
if [[ "$identity" == *:assumed-role/* ]]; then
  session="${identity#*:assumed-role/}"
  identity="$(aws iam get-role --role-name "${session%%/*}" --query Role.Arn --output text)"
fi

delete_role "$writer"
delete_role "$reader"
trap finish EXIT

declare -A key_ids secrets tokens

# make_role <role> <policy>: makes the role with that policy alone, and signs in as it.
make_role() {
  local arn session=""
  arn="$(aws iam create-role --role-name "$1" --description "For the length of the live proof." \
    --assume-role-policy-document "$(jq -cn --arg arn "$identity" \
      '{Version: "2012-10-17", Statement: [{Effect: "Allow", Action: "sts:AssumeRole", Principal: {AWS: $arn}}]}')" \
    --query Role.Arn --output text)"
  aws iam put-role-policy --role-name "$1" --policy-name proof --policy-document "$2"

  for _ in $(seq "$tries"); do
    session="$(aws sts assume-role --role-arn "$arn" --role-session-name log-access-proof \
      --duration-seconds 3600 --query Credentials --output json 2>/dev/null)" && break
    session=""
    sleep "$pause"
  done
  [[ -n "$session" ]] || {
    echo "Could not assume the role $1." >&2
    exit 1
  }
  key_ids[$1]="$(jq -r .AccessKeyId <<<"$session")"
  secrets[$1]="$(jq -r .SecretAccessKey <<<"$session")"
  tokens[$1]="$(jq -r .SessionToken <<<"$session")"
  if [[ -n "${GITHUB_ACTIONS:-}" ]]; then
    printf '::add-mask::%s\n' "${key_ids[$1]}" "${secrets[$1]}" "${tokens[$1]}"
  fi
}

# as <role> <command>
as() {
  local role="$1"
  shift
  AWS_ACCESS_KEY_ID="${key_ids[$role]}" AWS_SECRET_ACCESS_KEY="${secrets[$role]}" AWS_SESSION_TOKEN="${tokens[$role]}" "$@"
}

# expect_refused <role> <what is proved> <command>. It is asked only after the same role got its answers,
# so a refusal is not a policy that has yet to arrive.
expect_refused() {
  local role="$1" claim="$2" answer=""
  shift 2
  answer="$(as "$role" "$@" 2>&1 || true)"
  if grep -q 'AccessDenied' <<<"$answer"; then
    proved "$role: $claim."
  else
    wrong "$role: $claim: got $(redact <<<"$answer")"
  fi
}

make_role "$writer" "$write_policy"
make_role "$reader" "$read_policy"

# --- The writer -----------------------------------------------------------------------------------------

marker="proof-$stream"
address="reader@example.com"
event="$(jq -cn --arg message "$marker wrote to $address" --argjson now "$(date +%s)000" '[{timestamp: $now, message: $message}]')"

# A new policy takes a moment to arrive.
answer=""
written=""
for _ in $(seq "$tries"); do
  answer="$(as "$writer" aws logs create-log-stream --log-group-name "$log_group" --log-stream-name "$stream" 2>&1)" ||
    grep -q ResourceAlreadyExists <<<"$answer" || {
    sleep "$pause"
    continue
  }
  if answer="$(as "$writer" aws logs put-log-events --log-group-name "$log_group" --log-stream-name "$stream" --log-events "$event" 2>&1)"; then
    written=yes
    break
  fi
  sleep "$pause"
done
if [[ -n "$written" ]]; then
  proved "$writer: it made a log stream in $log_group and wrote a log event to it."
  expect_refused "$writer" "it cannot make a log stream in $other_group" \
    aws logs create-log-stream --log-group-name "$other_group" --log-stream-name "$stream"
  expect_refused "$writer" "it cannot read what it wrote" \
    aws logs get-log-events --log-group-name "$log_group" --log-stream-name "$stream"
else
  wrong "$writer: it should write to $log_group, and the answer was $(redact <<<"$answer")"
  echo "What needs a log event to read was not tried." >&2
  exit 1
fi

# --- The reader -----------------------------------------------------------------------------------------

# expect_masked <what is proved> <command>: asks until the log event is there, and looks for the address.
expect_masked() {
  local claim="$1" answer=""
  shift
  for _ in $(seq "$tries"); do
    answer="$("$@" 2>&1 || true)"
    ! grep -q "$marker" <<<"$answer" || break
    sleep "$pause"
  done
  if ! grep -q "$marker" <<<"$answer"; then
    wrong "$reader: $claim: the log event was not there, and the answer was $(redact <<<"$answer")"
    return 1
  elif grep -q "$address" <<<"$answer"; then
    wrong "$reader: $claim: the email address is not masked."
  else
    proved "$reader: $claim, with the email address masked."
  fi
}

# query <query>: runs it over the last hour, and prints the results when it has ended.
query() {
  local id status="" results=""
  id="$(as "$reader" aws logs start-query --log-group-name "$log_group" --start-time "$(($(date +%s) - 3600))" \
    --end-time "$(($(date +%s) + 60))" --query-string "$1" --query queryId --output text)" || return 1
  for _ in $(seq 30); do
    results="$(as "$reader" aws logs get-query-results --query-id "$id" --output json)" || return 1
    status="$(jq -r .status <<<"$results")"
    [[ "$status" == Scheduled || "$status" == Running ]] || break
    sleep 2
  done
  printf '%s' "$results"
}

reads=yes
expect_masked "it read the log event" \
  as "$reader" aws logs get-log-events --log-group-name "$log_group" --log-stream-name "$stream" || reads=""
expect_masked "it found the log event with a filter" \
  as "$reader" aws logs filter-log-events --log-group-name "$log_group" --filter-pattern "\"$marker\"" || reads=""
expect_masked "it found the log event with a query" \
  query "fields @timestamp, @message | filter @logStream = '$stream'" || reads=""

if [[ -n "$reads" ]]; then
  expect_refused "$reader" "it cannot take the mask off" \
    aws logs get-log-events --log-group-name "$log_group" --log-stream-name "$stream" --unmask
  expect_refused "$reader" "it cannot read $other_group" \
    aws logs filter-log-events --log-group-name "$other_group"
  expect_refused "$reader" "it cannot query $other_group" \
    aws logs start-query --log-group-name "$other_group" --start-time "$(($(date +%s) - 3600))" --end-time "$(date +%s)" \
    --query-string "fields @message"
  expect_refused "$reader" "it cannot write to $log_group" \
    aws logs put-log-events --log-group-name "$log_group" --log-stream-name "$stream" --log-events "$event"
else
  wrong "$reader: what it is refused was not tried, because what it is allowed did not work."
fi

if [[ "$failed" -gt 0 ]]; then
  echo "$failed of the checks did not hold." >&2
  exit 1
fi
echo "All of it holds."
