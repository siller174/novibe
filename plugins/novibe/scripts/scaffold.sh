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
  if git check-ignore -q "$1"; then
    echo "ignored $1: git ignores it, so it would never be committed; \`git check-ignore -v $1\` names the rule, and !$1 in .gitignore unignores it"
  fi
}

echo "release v$version${installed:+, installed v$installed}"
for file in $(cd "$release" && find .githooks -type f | sort); do
  place "$file"
done
place .gherkin-lintrc
place .madrlintrc.json
place .github/workflows/security-audit.yml
place .github/workflows/architecture-diff.yml
place .claude/settings.json
place .novibe.yml
git config core.hooksPath .githooks
