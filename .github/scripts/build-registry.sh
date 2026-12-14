#!/usr/bin/env bash
set -euo pipefail

if [[ $# != 3 || ! $1 =~ ^(amd64|arm64)$ || $2 != /* || ! $3 =~ ^[0-9a-f]{40}$ ]]; then
    echo "Usage: bash $0 <amd64|arm64> <absolute-output-directory> <full-commit-sha>" >&2
    exit 2
fi
arch=$1
out=$2
sha=$3
if [[ $(git rev-parse HEAD) != "$sha" ]]; then
    echo "Check out the requested commit before building" >&2
    exit 1
fi

# Isolate the committed sources from local edits, untracked files and parent workspaces.
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$out" "$tmp/src"
git archive "$sha" | tar -xf - -C "$tmp/src"
(
    cd "$tmp/src"
    # Use the checked-in base version even in a shallow checkout without tags.
    base=$(sed -n 's/^var version = "v\([0-9.]*\)+unknown"$/\1/p' version/version.go)
    [[ -n "$base" ]] || { echo "Missing registry base version" >&2; exit 1; }
    pkg=github.com/distribution/distribution/v3
    export CGO_ENABLED=0 GOOS=linux GOARCH="$arch" GOWORK=off GOFLAGS= GOTOOLCHAIN=local
    go build -mod=vendor -buildvcs=false -tags grpcnotrace -trimpath \
        -ldflags="-s -w -X $pkg/version.version=$base+sealos.${sha:0:12} -X $pkg/version.revision=$sha -X $pkg/version.mainpkg=$pkg" \
        -o ../registry ./cmd/registry
)
archive="registry_${sha}_linux_${arch}.tar.gz"
COPYFILE_DISABLE=1 tar -czf "$out/$archive" -C "$tmp" registry
(cd "$out" && sha256sum "$archive" > "$archive.sha256")
