#!/bin/sh
set -eu

root=${CLAUDE_PLUGIN_ROOT:-$(cd "$(dirname "$0")/.." && pwd)}
version=$(sed -n 's/^ *"version": *"\([^"]*\)".*/\1/p' "$root/.claude-plugin/plugin.json")
installed=$(cat .githooks/VERSION 2>/dev/null || true)
release=$(mktemp -d "${TMPDIR:-/tmp}/novibe.XXXXXX")
previous=$(mktemp -d "${TMPDIR:-/tmp}/novibe.XXXXXX")
trap 'rm -rf "$release" "$previous"' EXIT

fetch() {
  # Our builds are tagged in siller174/novibe; an official release it lacks comes from novibe-org.
  repo=siller174/novibe
  curl -fsSL "https://codeload.github.com/$repo/tar.gz/refs/tags/v$1" -o "$2.tgz" 2>/dev/null || {
    repo=novibe-org/novibe
    curl -fsSL "https://codeload.github.com/$repo/tar.gz/refs/tags/v$1" -o "$2.tgz"
  }
  tar -xz -C "$2" --strip-components=1 -f "$2.tgz"
  rm -f "$2.tgz"
  cat >"$2/.claude/settings.json" <<JSON
{
  "extraKnownMarketplaces": {
    "nv-plugins": {
      "source": { "source": "github", "repo": "$repo", "ref": "v$1" }
    }
  },
  "enabledPlugins": {
    "novibe@nv-plugins": true
  },
  "hooks": {
    "SessionStart": [
      {
        "hooks": [
          {
            "type": "command",
            "command": "git -C \\"\${CLAUDE_PROJECT_DIR}\\" config core.hooksPath .githooks"
          }
        ]
      }
    ]
  }
}
JSON
}

fetch "$version" "$release"
if [ -n "$installed" ] && [ "$installed" != "$version" ]; then
  fetch "$installed" "$previous"
fi

# This build's guard rails (.githooks/) and .claude/settings.json, which names the fork, stay on
# this machine: excluded in .git/info/exclude, and a copy the repository already tracks is left as
# it is. $2 is the exclude pattern, the file itself by default.
local_only() {
  if git ls-files --error-unmatch "$1" >/dev/null 2>&1; then
    echo "tracked $1: left as it is; this build's copy stays local, never committed"
    return 1
  fi
  exclude=$(git rev-parse --git-path info/exclude)
  mkdir -p "$(dirname "$exclude")"
  grep -qxF "${2:-/$1}" "$exclude" 2>/dev/null || echo "${2:-/$1}" >>"$exclude"
}

place() {
  if [ ! -e "$1" ]; then
    mkdir -p "$(dirname "$1")"
    cp -p "$release/$1" "$1"
    echo "added $1"
  elif cmp -s "$release/$1" "$1"; then
    echo "kept $1"
  elif [ -e "$previous/$1" ] && cmp -s "$previous/$1" "$1"; then
    cp -p "$release/$1" "$1"
    echo "updated $1"
  else
    echo "differs $1"
  fi
  if [ "${2:-}" = local ]; then
    echo "local $1: excluded in $(git rev-parse --git-path info/exclude), never committed"
  elif git check-ignore -q "$1"; then
    echo "ignored $1: git ignores it, so it would never be committed; \`git check-ignore -v $1\` names the rule, and !$1 in .gitignore unignores it"
  fi
}

echo "release v$version${installed:+, installed v$installed}"
for file in $(cd "$release" && find .githooks -type f | sort); do
  local_only "$file" /.githooks/ && place "$file" local
done
place .gherkin-lintrc
place .madrlintrc.json
place .github/workflows/security-audit.yml
place .github/workflows/architecture-diff.yml
local_only .claude/settings.json && place .claude/settings.json local
place .novibe.yml
git config core.hooksPath .githooks
