#!/usr/bin/env bash
# Teste sans Mac ce que l'app et l'extension iPhone partagent : le
# déchiffrement, les comptes abonnés, la lecture du message. Le message vient du
# vrai code du serveur (server/webpush).
#
#   bash packages/onyx_push/tool/test_ios_core.sh
#
# Il faut Docker, et Go ou l'image nommée par GO_IMAGE.
set -euo pipefail
export MSYS_NO_PATHCONV=1

cd "$(dirname "$0")/../../.."
ROOT="$(pwd -W 2>/dev/null || pwd)"
SOURCES=packages/onyx_push/ios/onyx_push/Sources/onyx_push

docker run --rm -v "$ROOT:/repo:ro" -v onyx-push-core:/bench "${GO_IMAGE:-golang:1.27}" bash -c "
  set -e
  mkdir -p /bench/Sources/PushCore /bench/Tests/PushCoreTests
  cp /repo/$SOURCES/{PushKeys,PushStore,PushNotice,PushAnnouncement,PushLiveCard,LiveShelf}.swift /bench/Sources/PushCore/
  cp /repo/packages/onyx_push/tool/ios_core/Package.swift /bench/
  cp /repo/packages/onyx_push/tool/ios_core/PushCoreTests.swift /bench/Tests/PushCoreTests/
  mkdir /work && cp -r /repo/server/webpush /work/webpush
  cp /repo/packages/onyx_push/tool/ios_core/seal_test.go.txt /work/webpush/seal_test.go
  cd /work && printf 'module webpush\n\ngo 1.27\n' > go.mod
  SEALED=/bench/sealed.json go test ./webpush -run TestSealForTheBench
"
docker run --rm -v onyx-push-core:/bench -w /bench "${SWIFT_IMAGE:-swift:6.2}" swift test 2>&1
