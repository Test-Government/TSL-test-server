#!/bin/sh
# Runs an image of the server as a cluster with the "restricted" Pod Security Standard would
# (the image's own user, no capability, a read-only root file system with /tmp as the only
# writable place) on an example configuration, and asks it for what that configuration serves.
#
#   sh scripts/smoke.sh <image>
#
# Needs Docker and nothing else: every request is made inside the container, so no port is
# published and the Docker daemon may be a remote one.
set -eu

image="${1:?usage: smoke.sh <image>}"
name="tsl-test-server-smoke-$$"
base_url=http://tsl.smoke.test:8080

fail() {
    printf 'smoke: %s\n' "$*" >&2
    docker logs "$name" 2>&1 | tail -n 40 >&2 || true
    exit 1
}
ok() {
    printf '  ok: %s\n' "$*"
}
# The body of an address of the server, or nothing with a non-zero status.
get() {
    docker exec "$name" wget -qO- "http://127.0.0.1:8080/$1"
}
# The status line and headers of an address of the server; wget's own status is not used.
headers() {
    docker exec "$name" wget -qSO /dev/null "http://127.0.0.1:8080/$1" 2>&1 || true
}

trap 'docker rm -f "$name" >/dev/null 2>&1 || true' EXIT

user=$(docker image inspect --format '{{.Config.User}}' "$image")
[ "$user" = "65532:65532" ] || fail "the image's user is '$user', not 65532:65532"
ok "the image's user is $user"

# The exposure list is one a configuration written before the server had metrics would carry,
# as a list of two entries (what a YAML sequence in the file is): the metrics address has to be
# served all the same.
docker run -d --name "$name" \
    --read-only --tmpfs /tmp --cap-drop ALL --security-opt no-new-privileges \
    -e SPRING_CONFIG_ADDITIONAL_LOCATION=file:examples/v5-vs-v6.yml \
    -e MANAGEMENT_ENDPOINTS_WEB_EXPOSURE_INCLUDE_0_=health \
    -e MANAGEMENT_ENDPOINTS_WEB_EXPOSURE_INCLUDE_1_=info \
    -e TSL_BASE_URL="$base_url" \
    "$image" >/dev/null

ready=0
for _ in $(seq 1 60); do
    if get actuator/health/readiness 2>/dev/null | grep -q '"status":"UP"'; then
        ready=1
        break
    fi
    [ "$(docker inspect --format '{{.State.Running}}' "$name")" = "true" ] || fail "the container stopped"
    sleep 1
done
[ "$ready" = 1 ] || fail "the server did not become ready in 60 s"
ok "ready (actuator/health/readiness)"

uids=$(docker exec "$name" sh -c 'awk "/^Uid:/ { print \$2 }" /proc/[0-9]*/status' | sort -u | xargs)
[ "$uids" = "65532" ] || fail "the container's processes run as '$uids', not 65532"
ok "every process runs as $uids"

# A signed list carries an enveloped signature; a list without a signer carries none.
for list in EE_T-v5-ec.xml EE_T-v5-rsa.xml EE_T-v6-ec.xml EE_T-v6-rsa.xml lotl-v5-ec.xml lotl-v6-rsa.xml; do
    get "$list" | grep -q '<ds:Signature' || fail "$list is not signed"
    ok "$list is signed"
done
for list in EE_T-v5-unsigned.xml EE_T-v6-unsigned.xml; do
    body=$(get "$list") || fail "$list is not served"
    if printf '%s' "$body" | grep -q '<ds:Signature'; then
        fail "$list has a signature and no signer"
    fi
    ok "$list is served unsigned"
done

# Placeholders are replaced: the version of the list, and where a list of lists points.
get EE_T-v5-ec.xml | grep -q '<TSLVersionIdentifier>5</TSLVersionIdentifier>' || fail "EE_T-v5-ec.xml is not a version 5 list"
get EE_T-v6-ec.xml | grep -q '<TSLVersionIdentifier>6</TSLVersionIdentifier>' || fail "EE_T-v6-ec.xml is not a version 6 list"
ok "the version placeholder is replaced (5, 6)"
get lotl-v6-ec.xml | grep -q "<TSLLocation>$base_url/EE_T-v6-ec.xml</TSLLocation>" \
    || fail "lotl-v6-ec.xml does not point at $base_url/EE_T-v6-ec.xml"
ok "the list of lists points at TSL_BASE_URL"
if get lotl-v6-ec.xml | grep -q '{[A-Z0-9_]*}'; then
    fail "lotl-v6-ec.xml still has a placeholder"
fi
ok "no placeholder is left in lotl-v6-ec.xml"

headers EE_T-v6-ec.xml | grep -iq 'content-type: application/xml' || fail "EE_T-v6-ec.xml is not application/xml"
ok "the media type is application/xml"
headers no-such-list.xml | grep -q ' 404' || fail "an unknown list is not answered with 404"
ok "an unknown list is 404"

# Metrics, in the Prometheus text format: the names the Test-Government mocks share, and a
# request for a list counted under its method, address pattern and status.
headers actuator/prometheus | grep -iq 'content-type: text/plain' || fail "actuator/prometheus is not text/plain"
ok "actuator/prometheus is served as text/plain although the exposure list does not name it"
# The number of answered requests for a list with status 200, as the server counts them.
served() {
    get actuator/prometheus | awk '/^http_server_requests_seconds_count\{/ && /method="GET"/ && /status="200"/ && /uri="\/\{tslEntity\}"/ { print int($NF); found = 1 } END { if (!found) print 0 }'
}
before=$(served)
get EE_T-v6-ec.xml >/dev/null || fail "EE_T-v6-ec.xml is not served"
after=$(served)
[ "$after" -eq $((before + 1)) ] || fail "a request for a list moved its counter from $before to $after, not by one"
ok "a request for a list moves http_server_requests_seconds_count{method=GET,status=200,uri=/{tslEntity}} ($before -> $after)"
metrics=$(get actuator/prometheus)
for series in \
    'http_server_requests_seconds_bucket{.*le="0.005"' \
    'http_server_requests_seconds_bucket{.*le="60.0"' \
    'http_server_requests_seconds_bucket{.*le="+Inf"' \
    'http_server_requests_seconds_sum{' \
    'process_cpu_seconds_total ' \
    'process_resident_memory_bytes ' \
    'jvm_memory_used_bytes{' \
    'jvm_gc_memory_allocated_bytes_total ' \
    'jvm_threads_live_threads '; do
    printf '%s\n' "$metrics" | grep -q "^$series" || fail "the metrics have no series $series"
    ok "metrics: $series"
done
buckets=$(printf '%s\n' "$metrics" | grep '^http_server_requests_seconds_bucket{' | grep 'status="200"' | grep -F 'uri="/{tslEntity}"' | sed 's/.*le="\([^"]*\)".*/\1/' | xargs)
[ "$buckets" = "0.005 0.01 0.025 0.05 0.1 0.25 0.5 1.0 2.5 5.0 10.0 30.0 60.0 +Inf" ] \
    || fail "the histogram's buckets are '$buckets'"
ok "the histogram's buckets are $buckets"

# The stop signal reaches the JVM, which is process 1: it ends itself, with 143.
docker stop --time 20 "$name" >/dev/null
code=$(docker inspect --format '{{.State.ExitCode}}' "$name")
[ "$code" = 143 ] || fail "the container ended with $code on the stop signal, not 143"
ok "stops on the stop signal (143)"

printf 'smoke: all checks passed\n'
