#!/usr/bin/env bash
set -euo pipefail

: "${CENTRAL_USERNAME:?Set the Maven Central token username}"
: "${CENTRAL_PASSWORD:?Set the Maven Central token password}"
: "${CENTRAL_GPG_KEY:?Set the armored Maven signing private key}"

work=$(mktemp -d)
trap 'gpgconf --homedir "$work/gnupg" --kill gpg-agent || true; rm -rf -- "$work"' EXIT
export GNUPGHOME="$work/gnupg"
mkdir -m 700 "$GNUPGHOME"
printf '%s\n' "$CENTRAL_GPG_KEY" | gpg --batch --import
unset CENTRAL_GPG_KEY

mkdir "$work/repository"
unzip -q "$1" -d "$work/repository"
cd "$work/repository"

find io -type f \( -name '*.aar' -o -name '*.jar' -o -name '*.pom' -o -name '*.module' \) -print0 |
  while IFS= read -r -d '' artifact; do
    printf '%s\n' "${CENTRAL_GPG_PASSPHRASE:-}" | gpg --batch --yes --armor \
      --pinentry-mode loopback --passphrase-fd 0 --detach-sign "$artifact"
  done

find io -type f -name 'maven-metadata*' -delete
zip -q -r "$work/central-bundle.zip" io
credential=$(printf '%s:%s' "$CENTRAL_USERNAME" "$CENTRAL_PASSWORD" | base64 | tr -d '\n')
central() {
  printf 'header = "Authorization: Bearer %s"\n' "$credential" |
    curl --fail-with-body --silent --show-error --max-time 240 --config - "$@"
}

deployment=$(central --form "bundle=@$work/central-bundle.zip" \
  "https://central.sonatype.com/api/v1/publisher/upload?publishingType=AUTOMATIC")
echo "Maven Central deployment $deployment"

for attempt in {1..60}; do
  status=$(central --request POST \
    "https://central.sonatype.com/api/v1/publisher/status?id=$deployment")
  case "$(jq -r '.deploymentState' <<< "$status")" in
    PUBLISHED) exit 0 ;;
    FAILED) jq '.errors' <<< "$status" >&2; exit 1 ;;
  esac
  sleep 10
done

echo "Maven Central did not finish publishing deployment $deployment within 10 minutes." >&2
exit 1
