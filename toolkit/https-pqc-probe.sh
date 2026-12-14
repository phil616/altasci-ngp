#!/usr/bin/env bash
# AltasCI NGP - active HTTPS/TLS post-quantum capability probe.
set -u
export LC_ALL=C
umask 077

usage() {
    cat <<'EOF'
Usage: https-pqc-probe.sh [--ca-file FILE] [--timeout SECONDS] HTTPS_URL
       OPENSSL_BIN=/path/to/openssl https-pqc-probe.sh https://host:443/
Requires Bash, GNU timeout and OpenSSL 3.5+ with TLS group listing.
Exit: 0 = at least one completed TLS handshake; 1 = none; 2 = input/local error.
EOF
}
die() { printf 'Error: %s\n' "$*" >&2; exit 2; }

ossl=${OPENSSL_BIN:-openssl}
seconds=8
ca=''
url=''
while (($#)); do
    case "$1" in
        -h|--help) usage; exit 0 ;;
        --ca-file) (($# >= 2)) || die 'missing CA file'; ca=$2; shift 2 ;;
        --timeout) (($# >= 2)) || die 'missing timeout'; seconds=$2; shift 2 ;;
        https://*) [[ -z $url ]] || die 'only one URL is supported'; url=$1; shift ;;
        *) die "unexpected argument: $1" ;;
    esac
done
[[ -n $url ]] || { usage >&2; exit 2; }
[[ $seconds =~ ^[1-9][0-9]{0,2}$ ]] && ((seconds <= 120)) || die 'timeout must be 1..120 seconds'
[[ -z $ca || -r $ca ]] || die 'CA file is not readable'
for cmd in "$ossl" timeout awk grep tr mktemp rm mkdir; do
    command -v "$cmd" >/dev/null 2>&1 || die "missing dependency: $cmd"
done

authority=${url#https://}
authority=${authority%%[/?#]*}
port=443
ip=0
if [[ $authority =~ ^\[([0-9A-Fa-f:.]+)\](:([0-9]+))?$ ]]; then
    host=${BASH_REMATCH[1]}
    port=${BASH_REMATCH[3]:-443}
    [[ $host == *:* ]] || die 'invalid IPv6 literal'
    ip=1
    connect="[$host]:$port"
elif [[ $authority =~ ^([A-Za-z0-9][A-Za-z0-9.-]*)(:([0-9]+))?$ ]]; then
    host=${BASH_REMATCH[1]}
    port=${BASH_REMATCH[3]:-443}
    [[ $host =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]] && ip=1
    connect="$host:$port"
else
    die 'expected https://hostname[:port] or https://[IPv6][:port]; no userinfo'
fi
[[ $port =~ ^[0-9]{1,5}$ ]] && ((10#$port >= 1 && 10#$port <= 65535)) || die 'invalid port'

version=$("$ossl" version 2>&1) || die "$version"
groups=$("$ossl" list -tls1_3 -tls-groups 2>&1) ||
    die 'TLS group listing unavailable; use OpenSSL 3.5 or newer (OPENSSL_BIN)'
siglist=$("$ossl" list -tls-signature-algorithms 2>&1) ||
    die 'TLS signature listing unavailable'
# Match complete advertised names, not substrings (e.g. MLKEM768 vs X25519MLKEM768).
has_name() { printf '%s\n' "$1" | tr ': \t\r' '\n' | grep -Fxiq -- "$2"; }
tmp=$(mktemp -d) || die 'cannot create temporary directory'
trap 'rm -rf -- "$tmp"' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

base=(-connect "$connect" -showcerts -no_ign_eof -no_ticket -alpn h2,http/1.1)
if ((ip)); then
    base+=(-noservername -verify_ip "$host")
else
    base+=(-servername "$host" -verify_hostname "$host")
fi
[[ -z $ca ]] || base+=(-CAfile "$ca")

# Keep unknown and experimental algorithms distinct; do not infer PQ from "AES".
normalize() { printf '%s' "$1" | tr '[:upper:]' '[:lower:]' | tr -d '_-'; }
kex_class() {
    case "$(normalize "$1")" in
        mlkem512|mlkem768|mlkem1024) echo pure-pqc ;;
        x25519mlkem768|secp256r1mlkem768|secp384r1mlkem1024|mlkem512x25519|secp256r1mlkem512|mlkem1024x448|x448mlkem1024|x25519kyber768draft00) echo hybrid-pqc ;;
        x25519|x448|ecdh*|dh*|p256|p384|p521|secp*|prime256v1|ffdhe*|brainpool*) echo classical ;;
        *) echo unknown ;;
    esac
}
sig_class() {
    case "$(normalize "$1")" in
        mldsa44|mldsa65|mldsa87|idmldsa44|idmldsa65|idmldsa87|slhdsa*|idslhdsa*) echo pure-pqc ;;
        rsa*|sha*withrsaencryption|ecdsa*|ecpublickey|idecpublickey|ec|ed25519|ed448|dsa*) echo classical ;;
        *) echo unknown ;;
    esac
}

# Full output stays in private temporary files (s_client can print session secrets).
# Never dump full output to the terminal; print only selected public fields.
attempts=0
success=0
hybrid=0
pure=0
pq_auth=0
pq_both=0
skipped=0
probe() {
    local label=$1 forced=$2
    shift 2
    local dir out rc=0 proto cipher group sig verify kc sc cert info key csig
    local n=0
    attempts=$((attempts + 1))
    dir="$tmp/$attempts"
    mkdir "$dir" || die 'cannot create probe directory'
    out="$dir/handshake"
    printf '\n[%s]\n' "$label"
    timeout -k 2s "${seconds}s" "$ossl" s_client "${base[@]}" "$@" </dev/null >"$out" 2>&1 || rc=$?
    proto=$(awk '/^New, TLSv1\.[0-9]+, Cipher is / {gsub(/,/, "", $2); print $2; exit}' "$out")
    cipher=$(awk '/^New, TLSv1\.[0-9]+, Cipher is / {print $5; exit}' "$out")
    if ((rc != 0)) || [[ -z $proto || -z $cipher || $cipher == '(NONE)' || $cipher == NONE ]]; then
        if ((rc == 124 || rc == 137)); then
            printf '  TIMEOUT (inconclusive)\n'
        else
            printf '  NOT CONFIRMED (openssl exit=%s)\n' "$rc"
            awk 'tolower($0) ~ /alert|error:|connect:errno|connection refused|no shared|no suitable/ {print "  " $0; if (++n == 2) exit}' "$out"
        fi
        return 1
    fi
    group=$(awk '/^Negotiated TLS1\.3 group: / {print $NF; exit}' "$out")
    if [[ -z $group || $group == '<NULL>' ]]; then
        group=$(awk '/^(Peer|Server) Temp Key: / {sub(/^(Peer|Server) Temp Key: /,""); sub(/,.*/,""); print; exit}' "$out")
    fi
    # A completed TLS 1.3 handshake with precisely one offered group and no
    # PSK/session input proves support even if this build omits the group line.
    if [[ -n $forced && $proto == TLSv1.3 ]]; then
        printf '  Forced group: %s\n' "$forced"
        if [[ -z $group || $group == '<NULL>' ]]; then
            group=$forced
            printf '  Group evidence: single-group handshake\n'
        fi
    fi
    sig=$(awk '/^Peer signature type: / {sub(/^Peer signature type: /,""); print; exit}' "$out")
    verify=$(awk '/^[[:space:]]*Verify return code:/ {sub(/^[[:space:]]*Verify return code: /,""); print; exit}' "$out")
    kc=$(kex_class "$group")
    sc=$(sig_class "$sig")
    success=$((success + 1))
    case "$kc" in
        hybrid-pqc) hybrid=$((hybrid + 1)) ;;
        pure-pqc) pure=$((pure + 1)) ;;
    esac
    if [[ $sc == pure-pqc ]]; then
        pq_auth=$((pq_auth + 1))
        if [[ $kc == pure-pqc || $kc == hybrid-pqc ]]; then pq_both=$((pq_both + 1)); fi
    fi
    printf '  CONFIRMED | %s | %s\n' "$proto" "$cipher"
    printf '  Key exchange: %s [%s]\n' "${group:-unknown}" "$kc"
    printf '  TLS handshake signature: %s [%s]\n' "${sig:-unknown}" "$sc"
    printf '  Certificate verification: %s\n' "${verify:-unknown}"
    # Extract only the PEM certificates sent by the peer, in wire order.
    awk -v d="$dir" '
        /^-----BEGIN CERTIFICATE-----$/ {f=d "/cert-" ++n ".pem"; inside=1}
        inside {print > f}
        /^-----END CERTIFICATE-----$/ && inside {close(f); inside=0}
    ' "$out"
    n=0
    for cert in "$dir"/cert-*.pem; do
        [[ -f $cert ]] || continue
        # The filename order is immaterial to per-certificate evidence; index 1 is leaf.
        info=$("$ossl" x509 -in "$cert" -noout -text 2>/dev/null) || {
            printf '  %s: certificate parse failed\n' "${cert##*/}"; continue;
        }
        key=$(printf '%s\n' "$info" | awk '/Public Key Algorithm:/ {sub(/^.*Public Key Algorithm: /,""); print; exit}')
        csig=$(printf '%s\n' "$info" | awk '/Signature Algorithm:/ {sub(/^.*Signature Algorithm: /,""); print; exit}')
        n=$((n + 1))
        printf '  %s: key=%s [%s]; issuer signature=%s [%s]\n' "${cert##*/}" \
            "${key:-unknown}" "$(sig_class "$key")" "${csig:-unknown}" "$(sig_class "$csig")"
    done
    ((n > 0)) || printf '  No parseable server-sent certificate (authentication incomplete)\n'
    return 0
}
skip() { printf '\n[%s]\n  LOCAL UNAVAILABLE (not tested)\n' "$1"; skipped=$((skipped + 1)); }

printf 'AltasCI NGP HTTPS PQC probe\nTarget: %s\nOpenSSL: %s\n' "$connect" "$version"
printf 'Certificate validation is diagnostic; no HTTP request is sent.\n'
probe default '' || :
probe TLS-1.2 '' -tls1_2 || :

# Test each selected group in isolation: no classical fallback on PQ probes.
classical_groups=(X25519 secp256r1 secp384r1)
hybrid_groups=(X25519MLKEM768 SecP256r1MLKEM768 SecP384r1MLKEM1024 X25519Kyber768Draft00 MLKEM512X25519 SecP256r1MLKEM512 MLKEM1024X448)
pure_groups=(MLKEM512 MLKEM768 MLKEM1024)
pq_groups_ok=()
for g in "${classical_groups[@]}" "${hybrid_groups[@]}" "${pure_groups[@]}"; do
    if has_name "$groups" "$g"; then
        if probe "TLS-1.3 group $g" "$g" -tls1_3 -groups "$g"; then
            case "$(kex_class "$g")" in hybrid-pqc|pure-pqc) pq_groups_ok+=("$g");; esac
        fi
    else
        skip "TLS-1.3 group $g"
    fi
done

# Test ML-DSA authentication independently, then combine with each proven
# PQ group. A signature-only offer may also restrict certificate signatures.
pq_sigs=()
for bits in 44 65 87; do
    chosen=''
    for candidate in "mldsa$bits" "id-ml-dsa-$bits" "ML-DSA-$bits"; do
        if has_name "$siglist" "$candidate"; then chosen=$candidate; break; fi
    done
    if [[ -n $chosen ]]; then
        pq_sigs+=("$chosen")
        probe "TLS-1.3 signature $chosen" '' -tls1_3 -sigalgs "$chosen" || :
    else
        skip "TLS-1.3 signature ML-DSA-$bits"
    fi
done
if (("${#pq_sigs[@]}" > 0)); then
    sigoffer=$(IFS=:; echo "${pq_sigs[*]}")
    for g in "${pq_groups_ok[@]}"; do
        probe "TLS-1.3 group $g + ML-DSA" "$g" -tls1_3 -groups "$g" -sigalgs "$sigoffer" || :
    done
fi

printf '\n=== Observed capability summary (handshake counts, not unique algorithms) ===\n'
printf 'Completed: %d/%d | local unavailable: %d\n' "$success" "$attempts" "$skipped"
printf 'Hybrid PQ key exchange: %d\nPure PQ key exchange: %d\nPure PQ TLS handshake signature: %d\nPQ key exchange + pure PQ TLS signature in same handshake: %d\n' "$hybrid" "$pure" "$pq_auth" "$pq_both"
printf 'Zero means not confirmed, not proof of unsupported. A PQ signature does not establish a PQ trust chain.\n'
((success > 0)) && exit 0
exit 1
