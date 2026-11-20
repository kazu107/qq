#!/usr/bin/env bash
set -euo pipefail
umask 077

root=/opt/queuequest-deploy
origin=https://masterqueue.kazu107.xyz
r2=https://qq.kazu107.xyz
repo=https://github.com/kazu107/qq.git
image=queuequest-release
mode=${1:-poll}
[[ "$mode" == poll || "$mode" == bootstrap ]]
cd "$root"
exec 9>deploy.lock
flock -n 9 || exit 0
id=$(<service-id)
[[ "$id" =~ ^[a-z0-9]{20,30}$ ]]
name="web-$id"
project="/data/coolify/services/$id"
compose=(docker compose --project-directory "$project" -p "$id" -f "$project/docker-compose.yml")
local_web=http://127.0.0.1:23115

get() { curl -4 -fsS --proto '=https' --connect-timeout 5 --max-time 15 --retry 2 --retry-delay 1 --retry-all-errors "$@"; }
local_get() { curl -fsS --max-time 3 "$local_web/$1"; }
room_count() { local_get health | jq -er 'select(.ok==true and (.rooms|type)=="number") | .rooms'; }
valid_sha() { [[ "$1" =~ ^[0-9a-f]{40}$ ]]; }
revision() { docker inspect -f '{{ index .Config.Labels "org.opencontainers.image.revision" }}' "$1"; }
switch_image() {
  docker image tag "$1" "$image:production" &&
  "${compose[@]}" up -d --no-deps --no-build --pull never --force-recreate web
}
check_public() {
  local sha=$1 version=$2 marker
  for attempt in {1..15}; do
    if [[ "$(revision "$name" 2>/dev/null || true)" == "$sha" ]] &&
       local_get health | jq -e '.ok == true' >/dev/null &&
       local_get api/account | jq -e '.available and (.providers | length > 0 and all(.enabled))' >/dev/null; then
      if marker=$(get "$origin/contabo-release.json?commit=$sha") &&
         jq -e --arg s "$sha" --arg v "$version" '.commit==$s and .game_version==$v' <<<"$marker" >/dev/null; then
        return 0
      fi
    fi
    sleep 2
  done
  return 1
}

if [[ -f pending.json ]]; then
  previous=$(jq -er '.previousImage | select(test("^sha256:[a-f0-9]{64}$"))' pending.json)
  failed=$(jq -er '.candidate | select(test("^[a-f0-9]{40}$"))' pending.json)
  if [[ "$(room_count || echo unavailable)" =~ ^[1-9][0-9]*$ ]]; then
    echo 'Rollback deferred: an online room is in use.'; exit 0
  fi
  echo 'Recovering interrupted deployment; restoring previous image.'
  switch_image "$previous"
  printf '%s\n' "$failed" > failed-commit
  rm -f -- pending.json
fi

previous=$(docker inspect -f '{{.Image}}' "$name")
[[ "$previous" =~ ^sha256:[a-f0-9]{64}$ ]]
active=$(revision "$name")

release=$(get "$r2/releases/current.json")
sha=$(jq -er '.commit' <<<"$release")
valid_sha "$sha"
if [[ "$mode" == bootstrap ]]; then
  [[ ( -z "$active" || "$active" == '<no value>' ) && "$sha" == "${2:?baseline commit required}" ]]
  [[ "$(docker inspect -f '{{.Config.Image}}' "$name")" == "$image:$sha" ]]
else
  valid_sha "$active"
  [[ "$sha" != "$active" ]] || exit 0
  [[ ! -f failed-commit || "$sha" != "$(<failed-commit)" ]] || exit 0

  # A public job, another branch, or an in-progress run cannot promote an artifact.
  runs=$(get "https://api.github.com/repos/kazu107/qq/actions/runs?head_sha=$sha&branch=main&per_page=30")
  if ! jq -e --arg s "$sha" '
     [.workflow_runs[] | select(.head_sha==$s and .head_branch=="main" and .head_repository.full_name=="kazu107/qq" and (.event=="push" or .event=="workflow_dispatch"))]
     | group_by(.path) | map(max_by(.id))
     | (any(.path==".github/workflows/account-tests.yml" and .conclusion=="success") and any(.path==".github/workflows/publish-web-r2.yml" and .conclusion=="success"))' <<<"$runs" >/dev/null; then
    echo "Waiting for matching main-branch CI: $sha"; exit 0
  fi
fi

immutable=$(get "$r2/releases/$sha.json")
if ! jq -en --argjson current "$release" --argjson pinned "$immutable" --arg sha "$sha" --arg base "$r2" '
  $current == $pinned and ($pinned | .schema_version==1 and .commit==$sha and
    (.game_version|test("^QQ-[0-9]+\\.[0-9]+\\.[0-9]+$")) and
    (.ranking_ruleset|test("^infinite-[0-9]+$")) and
    (.pck.sha256|test("^[a-f0-9]{64}$")) and .pck.size > 0 and .pck.size <= 150000000 and
    .pck.key==("objects/"+.pck.sha256+".pck") and .pck.url==($base+"/"+.pck.key))' >/dev/null; then
  echo 'Release manifest validation failed; refusing to deploy.' >&2; exit 1
fi
version=$(jq -er '.game_version' <<<"$immutable")
pck=$(jq -er '.pck.url' <<<"$immutable")
pck_size=$(jq -er '.pck.size' <<<"$immutable")
headers=$(get -I -H "Origin: $origin" "$pck" | tr -d '\r')
grep -Fxiq "access-control-allow-origin: $origin" <<<"$headers"
grep -Fxiq "content-length: $pck_size" <<<"$headers"
if [[ "$(room_count)" != 0 ]]; then echo 'Deployment deferred: an online room is in use.'; exit 0; fi

if [[ ! -d source.git ]]; then
  git init --bare source.git
  git --git-dir=source.git remote add origin "$repo"
  git --git-dir=source.git config remote.origin.promisor true
  git --git-dir=source.git config remote.origin.partialclonefilter blob:none
fi
git_repo=(git --git-dir=source.git)
"${git_repo[@]}" fetch --quiet --no-tags --filter=blob:none origin +refs/heads/main:refs/remotes/origin/main
"${git_repo[@]}" merge-base --is-ancestor "$sha" refs/remotes/origin/main
if [[ "$mode" == poll ]]; then "${git_repo[@]}" merge-base --is-ancestor "$active" "$sha"; fi

if [[ "$(revision "$image:$sha" 2>/dev/null || true)" != "$sha" ]]; then
  staging=$(mktemp -d "$root/build.XXXXXX")
  cleanup() { rm -rf -- "${staging:?}"; }
  trap cleanup EXIT
  "${git_repo[@]}" archive "$sha" package.json package-lock.json server build/web | tar -x -C "$staging"
  mkdir -p "$staging/deploy/contabo"
  if [[ "$mode" == bootstrap ]]; then
    cp Dockerfile bundle.mjs "$staging/deploy/contabo/"
  else
    "${git_repo[@]}" archive "$sha" deploy/contabo/Dockerfile deploy/contabo/bundle.mjs | tar -x -C "$staging"
  fi
  jq -e --arg v "$version" '.game_version==$v' "$staging/server/ranking/build.json" >/dev/null
  jq -e --argjson m "$immutable" '.ruleset==$m.ranking_ruleset' "$staging/server/ranking/rules.json" >/dev/null
  dockerfile="$staging/deploy/contabo/Dockerfile"
  godot_version=$(sed -n 's/^ARG QQ_GODOT_VERSION=//p' "$dockerfile")
  [[ "$godot_version" =~ ^[0-9]+\.[0-9]+\.[0-9]+-stable$ ]]
  runtime="$root/runtime/$godot_version"
  ( cd "$runtime" && sha256sum --check godot.sha256 )
  docker build --build-context "qq-runtime=$runtime" --build-arg "QQ_RELEASE_COMMIT=$sha" -f "$dockerfile" -t "$image:$sha" "$staging"
fi
docker run --rm --network none --entrypoint node "$image:$sha" -e '
  const a=require("node:assert/strict"),fs=require("node:fs"),p=require("./build/web/contabo-release.json");
  a.equal(p.commit,process.argv[1]);a.equal(p.game_version,process.argv[2]);
  a(fs.readFileSync("build/web/index.html","utf8").includes(p.manifest_url));
  a(fs.readFileSync("server/ranking/worker.js","utf8").includes(p.manifest_url));
  const app=require("./server/server").createQqServer({env:{}});
  app.server.listen(0,"127.0.0.1",async()=>{try {
    const res=await fetch(`http://127.0.0.1:${app.server.address().port}/health`);a.equal((await res.json()).ok,true);
  } catch(e) {console.error(e);process.exitCode=1;} finally {app.server.close();}});' "$sha" "$version"

if [[ "$(room_count)" != 0 ]]; then echo 'Deployment deferred: an online room is in use.'; exit 0; fi
if [[ "$mode" == poll && "$(get "$r2/releases/current.json" | jq -er '.commit')" != "$sha" ]]; then
  echo 'A newer release arrived during the build; leaving the current app in place.'; exit 0
fi
[[ "$("${compose[@]}" config --format json | jq -er '.services.web.image')" == "$image:production" ]]
docker image tag "$previous" "$image:rollback"
if [[ "$mode" == poll ]] && ! "${git_repo[@]}" diff --quiet "$active" "$sha" -- server/accounts/schema.sql server/accounts/migrate.js; then
  # Schema migrations must remain additive to support a web-only rollback.
  docker image tag "$image:$sha" "$image:production"
  if ! "${compose[@]}" run --rm --no-deps web node server/accounts/migrate.js; then
    docker image tag "$previous" "$image:production"
    printf '%s\n' "$sha" > failed-commit; exit 1
  fi
fi
jq -n --arg p "$previous" --arg s "$sha" '{previousImage:$p,candidate:$s}' > pending.tmp
mv -f -- pending.tmp pending.json
if switch_image "$image:$sha" && check_public "$sha" "$version"; then
  rm -f -- pending.json failed-commit
  printf 'QUEUEQUEST_DEPLOYED %s %s\n' "$version" "$sha"
else
  echo 'Public verification failed; restoring previous web image.' >&2
  switch_image "$previous"
  printf '%s\n' "$sha" > failed-commit
  rm -f -- pending.json
  exit 1
fi
