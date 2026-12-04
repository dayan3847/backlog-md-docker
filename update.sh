#!/usr/bin/env bash
# Brings the image up to the latest Backlog.md release: bumps the pinned version, builds and publishes the
# image to GHCR, then commits and pushes the bump. Run from the clone.

cd "$(dirname "$(readlink -f "$0")")" || exit 1

latest="$(gh release view -R MrLesk/Backlog.md --json tagName -q .tagName)" || exit 1
latest="${latest#v}"
current="$(sed -n 's/^ARG BACKLOG_VERSION=//p' Dockerfile)"
image="ghcr.io/dayan3847/backlog-md-docker:$latest"

if [ "$latest" = "$current" ] && docker manifest inspect "$image" >/dev/null 2>&1; then
    echo "Backlog.md $current is the latest release and its image is published: up to date."
    exit 0
fi

# The bump is committed and pushed to master, so it has to start from exactly what origin has.
[ "$(git branch --show-current)" = master ] || { echo "update.sh: switch to master first." >&2; exit 1; }
[ -z "$(git status --porcelain)" ] || { echo "update.sh: commit or stash your changes first." >&2; exit 1; }
git fetch -q origin master || exit 1
[ "$(git rev-parse HEAD)" = "$(git rev-parse origin/master)" ] \
    || { echo "update.sh: master is not in sync with origin/master." >&2; exit 1; }

echo "Updating Backlog.md from $current to $latest."
sed -i "s/^ARG BACKLOG_VERSION=.*/ARG BACKLOG_VERSION=$latest/" Dockerfile || exit 1
sed -i "s|^image=\"ghcr.io/dayan3847/backlog-md-docker:.*\"|image=\"$image\"|" backlog-md-docker || exit 1
git --no-pager diff

# Once the image is published the bump is meant to land, so the one question comes before any of it.
read -rp "Publish the $latest image and push this bump to master? [y/N] " answer
if [ "$answer" != y ]; then
    git checkout Dockerfile backlog-md-docker
    echo "Nothing published; the bump was undone."
    exit 0
fi

# The same platforms the publish workflow builds: publishing amd64 alone would break arm64 machines.
docker buildx build --platform linux/amd64,linux/arm64 -t "$image" --push . \
    || { echo "update.sh: the build failed; undo the bump with: git checkout Dockerfile backlog-md-docker" >&2; exit 1; }
docker pull "$image" || exit 1

git commit -qm "build: bump backlog.md to $latest" Dockerfile backlog-md-docker || exit 1
git push origin master || exit 1
echo "Backlog.md $latest is published and pinned."
