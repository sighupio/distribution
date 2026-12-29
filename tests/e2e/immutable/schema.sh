#!/usr/bin/env bats
# Copyright (c) 2017-present SIGHUP s.r.l All rights reserved.
# Use of this source code is governed by a BSD-style
# license that can be found in the LICENSE file.

load ./helper

expect_ok() {
    [ "${1}" -eq 0 ]
}

expect_no() {
    [ "${1}" -eq 1 ]
}

# Helper function to check if error output contains both path and message
# This makes tests resilient to jv version format changes
assert_error_contains() {
    local path="$1"
    local message="$2"

    # Check for path (flexible to different formats: "at '/path'" or "[I#/path]")
    if [[ "${output}" != *"${path}"* ]]; then
        echo "Expected path '${path}' not found in output" >&3
        return 2
    fi

    # Check for error message
    if [[ "${output}" != *"${message}"* ]]; then
        echo "Expected message '${message}' not found in output" >&3
        return 3
    fi
}

# Preflight check: verify jv version and error format
preflight_check() {
    echo "Running preflight checks..." >&3

    # Check if jv is available
    if ! command -v jv >/dev/null 2>&1; then
        echo "ERROR: jv command not found" >&3
        echo "Make sure mise tools are installed and activated" >&3
        return 1
    fi

    # Show which jv is being used
    local JV_PATH
    JV_PATH=$(command -v jv)
    echo "Using jv from: ${JV_PATH}" >&3

    # Create a test to verify error format
    local TMPDIR_TEST
    TMPDIR_TEST=$(mktemp -d -t "fury-jv-preflight-XXXXXXXXXX")

    # Create minimal invalid JSON to test error format
    echo '{"type": "string"}' > "${TMPDIR_TEST}/test-schema.json"
    echo '123' > "${TMPDIR_TEST}/test-instance.json"

    local TEST_OUTPUT
    TEST_OUTPUT=$(jv "${TMPDIR_TEST}/test-schema.json" "${TMPDIR_TEST}/test-instance.json" 2>&1 || true)

    rm -rf "${TMPDIR_TEST}"

    # Check if error format matches v0.7.0 expectations
    if [[ "${TEST_OUTPUT}" == *"got"*"want"* ]]; then
        echo "✓ jv error format verified (v0.7.0)" >&3
        return 0
    elif [[ "${TEST_OUTPUT}" == *"expected"*"but got"* ]]; then
        echo "ERROR: jv is using different error format (older v0.4.0)" >&3
        echo "Expected: 'got X, want Y' (v0.7.0 format)" >&3
        echo "Got: 'expected X, but got Y' (v0.4.0 format)" >&3
        echo "Remove old jv binary and use mise-installed version" >&3
        return 1
    else
        echo "WARNING: Could not verify jv error format" >&3
        echo "Test output: ${TEST_OUTPUT}" >&3
        return 0  # Don't fail, let tests proceed
    fi
}

# Setup function called by bats before all tests
setup_file() {
    # Run preflight check once before all tests
    if ! preflight_check; then
        exit 1
    fi
}

test_schema() {
    local KIND=${1}
    local APIVER=${2}
    local EXAMPLE=${3}
    local verify_expectation=${4}
    local validate_status=""
    local validate_output=""
    local verify_expectation_status=""

    TMPDIR=$(mktemp -d -t "fury-distribution-test-XXXXXXXXXX")

    mkdir -p "${TMPDIR}/tests/schemas/${KIND}/${APIVER}"

    yq "tests/schemas/${KIND}/${APIVER}/${EXAMPLE}.yaml" -o json  > "${TMPDIR}/tests/schemas/${KIND}/${APIVER}/${EXAMPLE}.json"

    validate() {
        jv "schemas/${KIND}/${APIVER}.json" "${TMPDIR}/tests/schemas/${KIND}/${APIVER}/${EXAMPLE}.json" 2>&1
    }

    run validate
    validate_status="${status}"
    validate_output="${output}"

    run "${verify_expectation}" "${validate_status}"
    verify_expectation_status="${status}"

    rm -rf "${TMPDIR}"

    if [ "${verify_expectation_status}" -ne 0 ]; then
        echo "${validate_output}" >&3

        return 1
    fi

    return 0
}

@test "001 - ok" {
    info

    test_schema "public" "immutable-kfd-v1alpha2" "001-ok" expect_ok
}

@test "001 - no" {
    info

    expect() {
        expect_no "${1}"

        assert_error_contains "at '':" "missing property 'metadata'" || return $?
    }

    test_schema "public" "immutable-kfd-v1alpha2" "001-no" expect
}

@test "002 - ok" {
    info

    test_schema "public" "immutable-kfd-v1alpha2" "002-ok" expect_ok
}

@test "003 - no" {
    info

    expect() {
        expect_no "${1}"

        assert_error_contains "/spec/infrastructure/nodes/0" "missing property" || return $?
        assert_error_contains "/spec/infrastructure/nodes/0" "'network'" || return $?
    }

    test_schema "public" "immutable-kfd-v1alpha2" "003-no" expect
}

@test "004 - no" {
    info

    expect() {
        expect_no "${1}"

        assert_error_contains "/spec/infrastructure/nodes/0/macAddress" "does not match pattern" || return $?
    }

    test_schema "public" "immutable-kfd-v1alpha2" "004-no" expect
}

@test "005 - no" {
    info

    expect() {
        expect_no "${1}"

        # When dhcp4 is false (or not set), addresses field is required
        assert_error_contains "/spec/infrastructure/nodes/0/network/ethernets/eth0" "missing property" || return $?
        assert_error_contains "/spec/infrastructure/nodes/0/network/ethernets/eth0" "'addresses'" || return $?
    }

    test_schema "public" "immutable-kfd-v1alpha2" "005-no" expect
}

# Root and Metadata Tests (006-010)

@test "006 - ok" {
    info

    test_schema "public" "immutable-kfd-v1alpha2" "006-ok" expect_ok
}

@test "006 - no" {
    info

    expect() {
        expect_no "${1}"

        assert_error_contains "/apiVersion" "does not match pattern" || return $?
    }

    test_schema "public" "immutable-kfd-v1alpha2" "006-no" expect
}

@test "007 - no" {
    info

    expect() {
        expect_no "${1}"

        assert_error_contains "/kind" "value must be 'Immutable'" || return $?
    }

    test_schema "public" "immutable-kfd-v1alpha2" "007-no" expect
}

@test "008 - no" {
    info

    expect() {
        expect_no "${1}"

        assert_error_contains "/metadata/name" "minLength" || return $?
        assert_error_contains "/metadata/name" "got 0, want 1" || return $?
    }

    test_schema "public" "immutable-kfd-v1alpha2" "008-no" expect
}

@test "009 - no" {
    info

    expect() {
        expect_no "${1}"

        assert_error_contains "/metadata/name" "maxLength" || return $?
        assert_error_contains "/metadata/name" "got 57, want 56" || return $?
    }

    test_schema "public" "immutable-kfd-v1alpha2" "009-no" expect
}

@test "010 - no" {
    info

    expect() {
        expect_no "${1}"

        assert_error_contains "/spec/distributionVersion" "minLength" || return $?
        assert_error_contains "/spec/distributionVersion" "got 0, want 1" || return $?
    }

    test_schema "public" "immutable-kfd-v1alpha2" "010-no" expect
}

# Infrastructure Core Tests (011-012)

@test "011 - ok" {
    info

    test_schema "public" "immutable-kfd-v1alpha2" "011-ok" expect_ok
}

@test "011 - no" {
    info

    expect() {
        expect_no "${1}"

        assert_error_contains "/spec/infrastructure" "missing property 'ssh'" || return $?
    }

    test_schema "public" "immutable-kfd-v1alpha2" "011-no" expect
}

@test "012 - no" {
    info

    expect() {
        expect_no "${1}"

        assert_error_contains "/spec/infrastructure/nodes" "minItems" || return $?
        assert_error_contains "/spec/infrastructure/nodes" "got 0, want 1" || return $?
    }

    test_schema "public" "immutable-kfd-v1alpha2" "012-no" expect
}

# Networking Tests (027)

@test "027 - no" {
    info

    expect() {
        expect_no "${1}"

        assert_error_contains "/spec/infrastructure/nodes/0/network/ethernets/eth0/addresses/0" "does not match pattern" || return $?
    }

    test_schema "public" "immutable-kfd-v1alpha2" "027-no" expect
}

# Kubernetes Tests (042-043)

@test "042 - ok" {
    info

    test_schema "public" "immutable-kfd-v1alpha2" "042-ok" expect_ok
}

@test "042 - no" {
    info

    expect() {
        expect_no "${1}"

        assert_error_contains "/spec/kubernetes/controlPlane/address" "does not match pattern" || return $?
    }

    test_schema "public" "immutable-kfd-v1alpha2" "042-no" expect
}

@test "043 - no" {
    info

    expect() {
        expect_no "${1}"

        assert_error_contains "/spec/kubernetes/networking/podCIDR" "does not match pattern" || return $?
    }

    test_schema "public" "immutable-kfd-v1alpha2" "043-no" expect
}

# Distribution Modules Tests (063-064)

@test "063 - ok" {
    info

    test_schema "public" "immutable-kfd-v1alpha2" "063-ok" expect_ok
}

@test "063 - no" {
    info

    expect() {
        expect_no "${1}"

        assert_error_contains "/spec/distribution/modules/networking/type" "value must be one of" || return $?
    }

    test_schema "public" "immutable-kfd-v1alpha2" "063-no" expect
}

# Edge Cases Tests (093-095)

@test "093 - ok" {
    info

    test_schema "public" "immutable-kfd-v1alpha2" "093-ok" expect_ok
}

@test "094 - ok" {
    info

    test_schema "public" "immutable-kfd-v1alpha2" "094-ok" expect_ok
}

@test "095 - no" {
    info

    expect() {
        expect_no "${1}"

        assert_error_contains "/metadata" "additional properties" || return $?
        assert_error_contains "/metadata" "'extraField'" || return $?
    }

    test_schema "public" "immutable-kfd-v1alpha2" "095-no" expect
}

# Storage Directories Tests (100-110)

@test "100 - ok" {
    info

    test_schema "public" "immutable-kfd-v1alpha2" "100-ok" expect_ok
}

@test "101 - ok" {
    info

    test_schema "public" "immutable-kfd-v1alpha2" "101-ok" expect_ok
}

@test "102 - ok" {
    info

    test_schema "public" "immutable-kfd-v1alpha2" "102-ok" expect_ok
}

@test "103 - no" {
    info

    test_schema "public" "immutable-kfd-v1alpha2" "103-no" expect_no
}

@test "104 - no" {
    info

    test_schema "public" "immutable-kfd-v1alpha2" "104-no" expect_no
}

@test "105 - no" {
    info

    test_schema "public" "immutable-kfd-v1alpha2" "105-no" expect_no
}

@test "106 - no" {
    info

    test_schema "public" "immutable-kfd-v1alpha2" "106-no" expect_no
}

@test "107 - no" {
    info

    test_schema "public" "immutable-kfd-v1alpha2" "107-no" expect_no
}

@test "108 - no" {
    info

    test_schema "public" "immutable-kfd-v1alpha2" "108-no" expect_no
}

@test "109 - no" {
    info

    test_schema "public" "immutable-kfd-v1alpha2" "109-no" expect_no
}

@test "110 - no" {
    info

    test_schema "public" "immutable-kfd-v1alpha2" "110-no" expect_no
}

@test "111 - ok" {
    info

    test_schema "public" "immutable-kfd-v1alpha2" "111-ok" expect_ok
}

@test "112 - ok" {
    info

    test_schema "public" "immutable-kfd-v1alpha2" "112-ok" expect_ok
}

@test "113 - no" {
    info

    test_schema "public" "immutable-kfd-v1alpha2" "113-no" expect_no
}

@test "114 - no" {
    info

    test_schema "public" "immutable-kfd-v1alpha2" "114-no" expect_no
}

# Node storage disks and filesystems (115-120)

@test "115 - ok" {
    info

    test_schema "public" "immutable-kfd-v1alpha2" "115-ok" expect_ok
}

@test "116 - no" {
    info

    test_schema "public" "immutable-kfd-v1alpha2" "116-no" expect_no
}

@test "117 - no" {
    info

    test_schema "public" "immutable-kfd-v1alpha2" "117-no" expect_no
}

@test "118 - no" {
    info

    test_schema "public" "immutable-kfd-v1alpha2" "118-no" expect_no
}

@test "119 - no" {
    info

    test_schema "public" "immutable-kfd-v1alpha2" "119-no" expect_no
}

@test "120 - no" {
    info

    test_schema "public" "immutable-kfd-v1alpha2" "120-no" expect_no
}

# PKI folder (121-122)

@test "121 - no" {
    info

    expect() {
        expect_no "${1}"

        assert_error_contains "/spec/kubernetes" "missing property" || return $?
        assert_error_contains "/spec/kubernetes" "'pkiPath'" || return $?
    }

    test_schema "public" "immutable-kfd-v1alpha2" "121-no" expect
}

@test "122 - no" {
    info

    expect() {
        expect_no "${1}"

        assert_error_contains "/spec/kubernetes/pkiPath" "minLength" || return $?
    }

    test_schema "public" "immutable-kfd-v1alpha2" "122-no" expect
}

# Node storage installDisk device paths (123-128)

@test "123 - ok" {
    info

    test_schema "public" "immutable-kfd-v1alpha2" "123-ok" expect_ok
}

@test "124 - ok" {
    info

    test_schema "public" "immutable-kfd-v1alpha2" "124-ok" expect_ok
}

@test "125 - no" {
    info

    expect() {
        expect_no "${1}"

        # relative path
        assert_error_contains "/spec/infrastructure/nodes/0/storage/installDisk" "does not match pattern" || return $?
    }

    test_schema "public" "immutable-kfd-v1alpha2" "125-no" expect
}

@test "126 - no" {
    info

    expect() {
        expect_no "${1}"

        # trailing slash, not a clean path
        assert_error_contains "/spec/infrastructure/nodes/0/storage/installDisk" "does not match pattern" || return $?
    }

    test_schema "public" "immutable-kfd-v1alpha2" "126-no" expect
}

@test "127 - no" {
    info

    expect() {
        expect_no "${1}"

        # empty path segment, not a clean path
        assert_error_contains "/spec/infrastructure/nodes/0/storage/installDisk" "does not match pattern" || return $?
    }

    test_schema "public" "immutable-kfd-v1alpha2" "127-no" expect
}

@test "128 - no" {
    info

    expect() {
        expect_no "${1}"

        # '..' path segment, not a clean path
        assert_error_contains "/spec/infrastructure/nodes/0/storage/installDisk" "does not match pattern" || return $?
    }

    test_schema "public" "immutable-kfd-v1alpha2" "128-no" expect
}

@test "129 - no" {
    info

    expect() {
        expect_no "${1}"

        assert_error_contains "/spec/infrastructure/nodes/0" "missing property" || return $?
        assert_error_contains "/spec/infrastructure/nodes/0" "'arch'" || return $?
    }

    test_schema "public" "immutable-kfd-v1alpha2" "129-no" expect
}

@test "130 - no" {
    info

    expect() {
        expect_no "${1}"

        assert_error_contains "/spec/kubernetes" "missing property" || return $?
        assert_error_contains "/spec/kubernetes" "'nodeGroups'" || return $?
    }

    test_schema "public" "immutable-kfd-v1alpha2" "130-no" expect
}

@test "131 - ok" {
    info

    test_schema "public" "immutable-kfd-v1alpha2" "131-ok" expect_ok
}

@test "131 - no" {
    info

    expect() {
        expect_no "${1}"

        assert_error_contains "/spec/distribution/modules/monitoring/prometheus/storageSize" "does not match pattern" || return $?
    }

    test_schema "public" "immutable-kfd-v1alpha2" "131-no" expect
}

@test "132 - no" {
    info

    expect() {
        expect_no "${1}"

        assert_error_contains "/spec/kubernetes" "additional properties" || return $?
        assert_error_contains "/spec/kubernetes" "'version'" || return $?
    }

    test_schema "public" "immutable-kfd-v1alpha2" "132-no" expect
}

@test "133 - ok" {
    info

    test_schema "public" "immutable-kfd-v1alpha2" "133-ok" expect_ok
}

@test "133 - no" {
    info

    expect() {
        expect_no "${1}"

        assert_error_contains "/spec/kubernetes" "missing property" || return $?
        assert_error_contains "/spec/kubernetes" "'advanced'" || return $?
    }

    test_schema "public" "immutable-kfd-v1alpha2" "133-no" expect
}

@test "134 - no" {
    info

    expect() {
        expect_no "${1}"

        assert_error_contains "/spec/kubernetes/advanced/oidc" "missing properties" || return $?
        assert_error_contains "/spec/kubernetes/advanced/oidc" "'issuer_url', 'client_id'" || return $?
    }

    test_schema "public" "immutable-kfd-v1alpha2" "134-no" expect
}

@test "135 - ok" {
    info

    test_schema "public" "immutable-kfd-v1alpha2" "135-ok" expect_ok
}

@test "136 - ok" {
    info

    test_schema "public" "immutable-kfd-v1alpha2" "136-ok" expect_ok
}

@test "136 - no" {
    info

    expect() {
        expect_no "${1}"

        assert_error_contains "/spec/infrastructure/nodes/0/systemd/units/0" "additional properties" || return $?
        assert_error_contains "/spec/infrastructure/nodes/0/systemd/units/0" "'enbled'" || return $?
    }

    test_schema "public" "immutable-kfd-v1alpha2" "136-no" expect
}

@test "137 - no" {
    info

    expect() {
        expect_no "${1}"

        assert_error_contains "/spec/infrastructure/nodes/0/systemd/units/0/enabled" "got string, want boolean" || return $?
    }

    test_schema "public" "immutable-kfd-v1alpha2" "137-no" expect
}

@test "138 - no" {
    info

    expect() {
        expect_no "${1}"

        assert_error_contains "/spec/infrastructure/nodes/0/systemd/units/0" "got string, want object" || return $?
    }

    test_schema "public" "immutable-kfd-v1alpha2" "138-no" expect
}

@test "139 - no" {
    info

    expect() {
        expect_no "${1}"

        assert_error_contains "/spec/infrastructure/nodes/0/systemd/units/0/dropins/0" "additional properties" || return $?
        assert_error_contains "/spec/infrastructure/nodes/0/systemd/units/0/dropins/0" "'contnts'" || return $?
    }

    test_schema "public" "immutable-kfd-v1alpha2" "139-no" expect
}

@test "140 - ok" {
    info

    test_schema "public" "immutable-kfd-v1alpha2" "140-ok" expect_ok
}

@test "140 - no" {
    info

    expect() {
        expect_no "${1}"

        assert_error_contains "/spec/infrastructure/nodes/0/systemd" "got string, want object" || return $?
    }

    test_schema "public" "immutable-kfd-v1alpha2" "140-no" expect
}

@test "141 - ok (basicAuth block with the basicAuth type)" {
    info

    test_schema "public" "immutable-kfd-v1alpha2" "141-ok" expect_ok
}

@test "141 - no (basicAuth block with the none type)" {
    info

    expect() {
        expect_no "${1}"

        assert_error_contains "/spec/distribution/modules/auth/provider/basicAuth" "got object, want null" || return $?
    }

    test_schema "public" "immutable-kfd-v1alpha2" "141-no" expect
}

@test "142 - ok" {
    info

    test_schema "public" "immutable-kfd-v1alpha2" "142-ok" expect_ok
}

@test "142 - no" {
    info

    expect() {
        expect_no "${1}"

        assert_error_contains "/spec/infrastructure/upgradeFiles/source" "value must be one of" || return $?
    }

    test_schema "public" "immutable-kfd-v1alpha2" "142-no" expect
}

@test "143 - ok (OIDC with an HTTPS issuer_url and a client_id)" {
    info

    test_schema "public" "immutable-kfd-v1alpha2" "143-ok" expect_ok
}

@test "143 - no (OIDC with an empty issuer_url)" {
    info

    expect() {
        expect_no "${1}"

        assert_error_contains "/spec/kubernetes/advanced/oidc/issuer_url" "does not match pattern" || return $?
    }

    test_schema "public" "immutable-kfd-v1alpha2" "143-no" expect
}

@test "144 - no (OIDC with an HTTP issuer_url)" {
    info

    expect() {
        expect_no "${1}"

        assert_error_contains "/spec/kubernetes/advanced/oidc/issuer_url" "does not match pattern" || return $?
    }

    test_schema "public" "immutable-kfd-v1alpha2" "144-no" expect
}

@test "145 - no (OIDC with an empty client_id)" {
    info

    expect() {
        expect_no "${1}"

        assert_error_contains "/spec/kubernetes/advanced/oidc/client_id" "minLength: got 0, want 1" || return $?
    }

    test_schema "public" "immutable-kfd-v1alpha2" "145-no" expect
}
