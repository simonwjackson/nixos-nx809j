#!/usr/bin/env bash
# Put every locked GitHub input in the store through git, before Nix asks
# for it as a tarball from api.github.com.
#
# On GitHub's runners those tarball downloads answer HTTP 429 more and more
# often, mostly for the two kernel trees (check runs of 2026-12-18 failed
# on it). A shallow git fetch of the same revision
# gives the same contents, so the same narHash and store path, and Nix then
# finds the input in the store. An input whose git checkout differs from its
# tarball (export-ignore, submodules) only costs a fetch: Nix still
# downloads the tarball for it.
set -euo pipefail

jq -r '.nodes[] | .locked? // empty | select(.type == "github")
  | "\(.owner)/\(.repo) \(.rev)"' flake.lock | sort -u |
	while read -r repo rev; do
		for try in 1 2 3; do
			if nix flake prefetch "git+https://github.com/$repo?rev=$rev&shallow=1" >/dev/null 2>&1; then
				break
			fi
			[ "$try" = 3 ] && echo "prefetch-inputs: $repo $rev failed; Nix will download the tarball" >&2
			sleep $((try * 20))
		done
	done
