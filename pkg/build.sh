#!/bin/sh
# AirController.app と .dmg を作る（SPEC 13.59・13.69）。.venv-pkg（requirements.txt + PyInstaller。OpenCV は外す）を使う。
# 使い方: pkg/build.sh app | dmg | release      出力: pkg/dist/AirController.app・AirController.dmg（ビルドの途中物は pkg/build/）
#   app: .app（ad hoc 署名。開発用）。dmg: pkg/dist の .app を .dmg にする（Applications へのリンクつき。署名しない）
#   release: 配布版。.app を作り、Developer ID で署名（Hardened Runtime、pkg/entitlements.plist）→ 公証 → チケットを貼る →
#            .dmg を作り、署名 → 公証 → チケットを貼る → 確かめる。環境変数が要る（README「アプリ（.app）にする」）:
#            AIRCONTROLLER_SIGN_IDENTITY（"Developer ID Application: ..."）、AIRCONTROLLER_NOTARY_PROFILE（notarytool の keychain profile 名）
set -e
cd "$(dirname "$0")/.."
PY=.venv-pkg/bin/python
APP=pkg/dist/AirController.app
DMG=pkg/dist/AirController.dmg
ENT=pkg/entitlements.plist

build_app() {
  pkg/licenses/collect.sh  # 同梱するライブラリのライセンス文（spec が .app に入れる）
  $PY -m PyInstaller --noconfirm --clean --workpath pkg/build/app --distpath pkg/dist pkg/AirController.spec
}

build_dmg() {
  rm -rf pkg/build/dmg && mkdir -p pkg/build/dmg/src pkg/build/dmg/mnt
  # ditto はシンボリックリンク・拡張属性（貼ったチケットを含む）をそのまま写す
  ditto "$APP" pkg/build/dmg/src/AirController.app
  ln -s /Applications pkg/build/dmg/src/Applications
  # ボリュームのアイコン（SPEC 13.66）: .VolumeIcon.icns を入れ、書き込める形で作ってから、ボリュームの「カスタムアイコン」の印を付けて圧縮する
  cp pkg/AirController.icns pkg/build/dmg/src/.VolumeIcon.icns
  hdiutil create -quiet -volname "AirController" -srcfolder pkg/build/dmg/src -fs APFS -format UDRW -ov pkg/build/dmg/rw.dmg
  hdiutil attach -quiet -nobrowse -noautoopen -mountpoint pkg/build/dmg/mnt pkg/build/dmg/rw.dmg
  SetFile -a C pkg/build/dmg/mnt || { hdiutil detach -quiet pkg/build/dmg/mnt; exit 1; }
  hdiutil detach -quiet pkg/build/dmg/mnt
  hdiutil convert -quiet pkg/build/dmg/rw.dmg -format UDZO -ov -o "$DMG"
  echo "$DMG"
}

need_env() {
  missing=""
  [ -n "$AIRCONTROLLER_SIGN_IDENTITY" ] || missing="$missing AIRCONTROLLER_SIGN_IDENTITY"
  [ -n "$AIRCONTROLLER_NOTARY_PROFILE" ] || missing="$missing AIRCONTROLLER_NOTARY_PROFILE"
  if [ -n "$missing" ]; then
    echo "release: 環境変数がありません:$missing（README「アプリ（.app）にする」）" >&2
    exit 1
  fi
  if ! security find-identity -v -p codesigning | grep -qF "\"$AIRCONTROLLER_SIGN_IDENTITY\""; then
    echo "release: AIRCONTROLLER_SIGN_IDENTITY の証明書が keychain にありません" >&2
    exit 1
  fi
}

# Developer ID で署名する。--timestamp と --options runtime（Hardened Runtime）は公証に要る
sign() { codesign --force --timestamp --options runtime --sign "$AIRCONTROLLER_SIGN_IDENTITY" "$@"; }

sign_app() {
  # --deep に頼らず、中から順に署名する: Mach-O（*.so・*.dylib・拡張子のない実行ファイル）→ Python.framework → .app（entitlements つき）
  # シンボリックリンクはたどらない（Resources の Python.framework などは Frameworks へのリンク）。深い順に並べる
  find "$APP/Contents/Frameworks" "$APP/Contents/Resources" -type f ! -path "*/_CodeSignature/*" \
    | awk -F/ '{ print NF "\t" $0 }' | sort -rn | cut -f2- > pkg/build/sign-list.txt
  n=0
  while IFS= read -r f; do
    if file -b "$f" | grep -q "Mach-O"; then sign "$f" 2>/dev/null; n=$((n + 1)); fi
  done < pkg/build/sign-list.txt
  echo "release: 中の Mach-O $n 個に署名した"
  sign "$APP/Contents/Frameworks/Python.framework"
  sign --entitlements "$ENT" "$APP"
  codesign --verify --deep --strict --verbose=2 "$APP"
}

# 公証に出して、通るまで待つ。通らなければ notarytool log で理由を出して止まる
notarize() {
  out=$(xcrun notarytool submit "$1" --keychain-profile "$AIRCONTROLLER_NOTARY_PROFILE" --wait --output-format json) || true
  id=$(printf '%s' "$out" | /usr/bin/python3 -c 'import json,sys; print(json.load(sys.stdin).get("id",""))' 2>/dev/null || true)
  status=$(printf '%s' "$out" | /usr/bin/python3 -c 'import json,sys; print(json.load(sys.stdin).get("status",""))' 2>/dev/null || true)
  echo "release: 公証 $(basename "$1") → ${status:-不明}（id ${id:-なし}）"
  if [ "$status" != "Accepted" ]; then
    echo "$out" >&2
    [ -n "$id" ] && xcrun notarytool log "$id" --keychain-profile "$AIRCONTROLLER_NOTARY_PROFILE" >&2
    exit 1
  fi
}

release() {
  need_env
  build_app
  mkdir -p pkg/build
  sign_app
  # 同梱のライブラリが Hardened Runtime で読み込めて、推論が動くか（権限は要らない。データの場所は一時の場所）
  AIRCONTROLLER_HOME="$(mktemp -d)" "$APP/Contents/MacOS/AirController" --selftest | grep "^selftest: \(mediapipe\|ok\)"
  rm -f pkg/build/AirController-app.zip
  ditto -c -k --keepParent "$APP" pkg/build/AirController-app.zip
  notarize pkg/build/AirController-app.zip
  xcrun stapler staple "$APP"
  build_dmg
  sign "$DMG"
  notarize "$DMG"
  xcrun stapler staple "$DMG"
  check
}

check() {
  xcrun stapler validate "$APP"
  xcrun stapler validate "$DMG"
  spctl -a -t exec -vv "$APP"
  spctl -a -t open --context context:primary-signature -vv "$DMG"
  ls -l "$DMG" && shasum -a 256 "$DMG"
}

case "$1" in
  app) build_app ;;
  dmg) build_dmg ;;
  release) release ;;
  release-check) check ;;  # 作った release を確かめ直す（ビルドしない）
  *) echo "使い方: $0 app | dmg | release | release-check"; exit 2 ;;
esac
