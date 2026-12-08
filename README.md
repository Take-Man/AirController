# AirController

設計は [SPEC.md](SPEC.md)、現状の要約は [STATUS.md](STATUS.md)。段階7（総合評価）まで実施し、設定画面、左手・両手、アプリ（.app・.dmg）、チュートリアル（練習・完走の記録）、アプリのアイコンまで進んだ。実装中の仕様変更は SPEC.md 第13節（13.1〜13.66。2026-10-25 の改善は 13.24〜、パッケージ化は 13.53〜）。

## 構成
- `aircontroller/types.py` 層の間のデータ（`LandmarkFrame`, `Event`）
- `aircontroller/input.py` 入力層（取得スレッド＋推論スレッド。最新フレームのみ処理）
- `aircontroller/gesture.py` ジェスチャー層（フレーム時刻と active だけで動く状態機械）
- `aircontroller/filters.py` One Euro Filter
- `aircontroller/peace.py` ピースモード（スクロール、戻る・進む）といいねモード（デスクトップ移動など）
- `aircontroller/zoom.py` ズームモード（指先の前後の測り方の候補と、ズームの段の送出）
- `aircontroller/calibration.py` 校正・学習の計算と、測定ユニット（U1〜U6）の段階・候補・統計・警告
- `aircontroller/features.py` 手の形の特徴量（候補のジェスチャーを比べる）
- `aircontroller/output/` 出力層: `mouse.py`（CGEvent）、`activation.py`（CGEventTap による有効化キー・緊急停止）、`overlay.py`、`permissions.py`
- `aircontroller/recording.py` ランドマークの記録・再生（JSON Lines。有効化の状態も記録）
- `aircontroller/eventlog.py` 常時のイベントログと、¥ の印の前後の記録。`report.py` その集計
- `aircontroller/power.py` 手の不在による自動オフ、オフの間の 1Hz、パーでのオン
- `aircontroller/cpustat.py` スレッド別の CPU 時間（負荷の計測用）
- `aircontroller/latency.py` フレーム時刻ログ（CSV）と集計
- `aircontroller/params.py` パラメータ台帳（config.toml の全項目の日本語名・区分 A/B/C/D・範囲・刻み・書く経路）
- `aircontroller/settings.py` 設定の層・原子的な保存・履歴（`settings-history/`）
- `aircontroller/thresholds.py` 位置によって変えうる閾値の入口（ピンチ・親指の畳み・ピースの条件。今は位置を無視する）
- `aircontroller/live.py` run に内蔵する、設定画面のライブのプレビュー用のサーバー（設定モード、今の値、変更中の値の差し替え）
- `aircontroller/settings_server.py` 設定画面のサーバー（標準ライブラリ）。画面は `aircontroller/web/`（素の HTML/CSS/JS）
- `aircontroller/app.py` アプリ（WKWebView のウィンドウ。ホーム〔起動〕から各画面へ。子プロセスの run の開始・停止）。画面は `web/launch.html`・`tutorial.html`（チュートリアルと練習。画像と説明は `web/tutorial/manifest.json`、画像は `web/tutorial/img/`。SPEC 13.60, 13.63。練習の一言は 13.64、合格の記録はデータの場所の `tutorial-progress.json`〔13.65〕）、「ホームに戻る」は `web/nav.js`
- `aircontroller/envcheck.py` 環境のチェックの項目（画面は `web/check.html`）。`keyboard.py` キーボード配列の読み取り（Carbon を ctypes で）
- `aircontroller/settings_launch.py` オーバーレイのギアのボタンから設定画面を開く（動いているサーバーがあればそのページを開き、なければ別プロセスで起動する。`settings-server.json`）
- `aircontroller/settings_eval.py` 効果の見積もり（基準記録を 2 つの設定で流して差を出す）。基準記録の一覧は `eval-manifest.toml`
- 設定の層: `config.toml`（既定値と説明）< `calibration.toml`（利用者と測定が書く）< `auto.toml`（run の操作範囲の自動補正。calibrate で測り直すと使われなくなる）。オーバーレイを畳んだかは `ui_state.json`
- `tools/` 計測・分析の道具（各ファイルの先頭に使い方）

## 準備
```bash
uv venv --python 3.12 .venv && uv pip install --python .venv -r requirements.txt
```
モデルの取得方法は requirements.txt の末尾。

## 使い方
```bash
.venv/bin/python -m aircontroller app                            # アプリ（ホームから 環境のチェック・チュートリアル・設定 へ。run は「開始」で子プロセスとして起動。SPEC 13.58）
.venv/bin/python -m aircontroller run                            # 右 Command（単独で押して離す）で開始・終了、¥ で印
.venv/bin/python -m aircontroller report logs/events-*.jsonl     # イベントログの集計（印、取り消し、誤ドラッグの候補など）
.venv/bin/python -m aircontroller report --from-recording recordings/xxx.jsonl  # 記録から集計
.venv/bin/python -m aircontroller run --record --no-output --activation hold --name pinch01   # ラベル付き記録（¥ 押下中 = ラベル）
.venv/bin/python -m aircontroller calibrate                      # 操作範囲・ピンチ・右クリック・ピース → 候補を calibration-history/ に出す
.venv/bin/python -m aircontroller calibrate --unit pinch         # ユニットだけ（range, pinch, right, peace, thumbsup, zoom, all。カンマ区切り）
.venv/bin/python -m aircontroller calibrate --unit pinch --write # 候補を calibration.toml に書く（既定は書かない）
.venv/bin/python -m aircontroller calibrate --unit pinch --repeat  # 続けて 2 回測り、差を見る（書かない）
.venv/bin/python -m aircontroller calibrate --from recordings/calib-....jsonl  # 測らずに記録から計算し直す
.venv/bin/python -m aircontroller calibrate --pinch-only         # ピンチ・右クリック・ピースだけ（--unit pinch,right,peace と同じ）
.venv/bin/python -m aircontroller learn-thumbsup                 # いいねモードを上下左右 1回分の記録から学習 → calibration.toml
.venv/bin/python -m aircontroller learn-zoom                     # ズームモードを手招きの記録から学習 → calibration.toml
.venv/bin/python -m aircontroller settings                     # 設定画面（127.0.0.1。項目・分布・測定・見積もり・保存・履歴）
.venv/bin/python -m aircontroller settings --check             # 環境のチェック（権限・カメラ・キーボード配列・印のキー。SPEC 13.56）
.venv/bin/python -m aircontroller settings-eval --candidate calibration-history/....json  # 効果の見積もり（基準記録は eval-manifest.toml）
.venv/bin/python -m aircontroller settings-eval --set click.pinch_off=0.26                 # 値を 1 つ変えたときの差
.venv/bin/python -m aircontroller settings-history               # 設定の履歴の一覧（undo: 前の保存に戻す、name 快適 / restore 快適）
.venv/bin/python -m aircontroller lab --name lab01                # ジェスチャーの候補を試してラベル付きで記録
.venv/bin/python -m aircontroller lab-position                   # 位置ごとに カーソル・クリック・ピース を記録（集計は tools/position_report.py）
.venv/bin/python -m aircontroller lab-position --suite edge      # 右端・右下・下端への往復・静止・ピースで、意図しないピンチが出るかを記録
.venv/bin/python -m aircontroller lab-report recordings/lab01.jsonl  # 候補ごとの区別のしやすさ
open tools/targets.html                                          # クリック精度テスト（ブラウザで開く。手順は docs/archive/CHECKLIST-targets.md）
.venv/bin/python -m aircontroller modkeys --old --new             # 修飾キーが押されたままと扱われていないか確認
.venv/bin/python -m aircontroller keytest                        # キーコードと CGEventTap の確認
.venv/bin/python -m aircontroller camlatency                     # カメラ側の遅延
.venv/bin/python -m aircontroller view --record --name hand02    # 段階0の描画
.venv/bin/python -m aircontroller analyze recordings/pinch01.jsonl
.venv/bin/python -m aircontroller replay recordings/xxx.jsonl
.venv/bin/python -m aircontroller stats logs/latency-YYYYmmdd-HHMMSS.csv
.venv/bin/python -m pytest -q
```

計測・分析（`tools/`、各ファイルの先頭に詳しい使い方）:
```bash
.venv/bin/python tools/monitor.py                                # run の負荷・メモリ・電池を記録（別のターミナルで）
.venv/bin/python tools/load_report.py logs/events-....jsonl logs/monitor-....csv --out logs/load-YYYYmmdd.md
.venv/bin/python tools/cpu_states.py                             # 30Hz / 1Hz / 取得だけ の CPU
.venv/bin/python tools/latency_ab.py                             # 記録の有無・手の数による遅延の差
.venv/bin/python tools/golden_diff.py --golden-config --set key=value   # 期待値との差（--write で書き直す）
.venv/bin/python tools/cursor_smoothing.py                       # カーソルの平滑化の係数の比較
.venv/bin/python tools/handedness_report.py                      # 左右ラベルの反転率
.venv/bin/python tools/position_report.py recordings/labpos-....jsonl  # 位置ごとの判定と指の特徴量（lab-position の記録）
.venv/bin/python tools/live_load.py                            # 設定画面をつないだ間とつながない間の run の CPU・遅延（run の起動中に）
.venv/bin/python tools/targets_report.py logs/targets/targets-*.json  # 的のテストの結果（JSON）を logs/targets-YYYYmmdd.md にまとめる
.venv/bin/python tools/pinch_gate_eval.py                        # ピンチを止める案の効果測定（SPEC 13.42、実装はしていない）
```

- 緊急停止: Control+Option+Command+ピリオド（ボタンを離して終了）
- 使う手は `[gesture] hand`（`right` / `left` / `both`。既定値は `both`、同梱の config.toml は `right`）。`right` / `left` では、もう一方の手が映っていても、設定の手を出せば操作できる。設定は右手の形で持ち、左手で操作しているときは左右に依存する値を内部で反転する（方向は利用者から見た絶対方向のまま。SPEC 13.53、実機の確認項目は [CHECKLIST-left-hand.md](CHECKLIST-left-hand.md)）。オーバーレイに手のラベル（R / L、使わない手は ✕）を出す
- 操作中に設定の手が 5 秒見えないと自動でオフ。オフの間は推論を 1Hz に間引き、手のひらをカメラに向けてパーを 0.5 秒保つとオン（`[power]`）
- ¥ で印を付けると、前 6 秒・後 3 秒のランドマークを `recordings/mark-*.jsonl` に残し、イベントログにも書く
- イベントログ `logs/events-*.jsonl` は常に書く（20MB で次のファイル、30 本を超えたら古いものを消す。`--no-eventlog` で書かない）
- オフのまま 5 分経つとカメラを止める（止めている間はパーでオンにできない）。オーバーレイのカメラのボタンでも止められる（No signal）。ボタンか右 Command で再開。待機中に出る ▲ のボタンでオーバーレイを畳む（次回に引き継ぐ）
- 待機中（オフ）とカメラの停止中（No signal）に出るギアのボタンで、設定画面をブラウザで開く（`settings` と同じ。run を終えても設定画面は残る。止めるには設定画面のヘッダの「終了」。出力は `logs/settings-server.log`）
- 無効化すると、押下中のボタンとモードを解除する。Ctrl+C・終了時・例外時も解除する。

記録を再現テストに加える: `recordings/` から `tests/fixtures/` にコピーし、`python -m tests.make_golden tests/fixtures/xxx.jsonl` で期待値を作る。

今の設定でのゴールデンテスト（`tests/test_golden_current.py`、SPEC 13.50）: tests/fixtures/ と recordings/ の記録を今の設定
（config.toml + calibration.toml。auto.toml は含めない）で流し、`tests/golden-current/` の要約と比べる。記録がなければスキップ。
設定画面で設定を確定すると、このテストは「設定が違う」で失敗する。作り直すのは、挙動の変化を作者が意図したものと確かめたときだけ:
```bash
.venv/bin/python tools/golden_diff.py --current                  # 今の設定での差を記録ごとに（種類別の件数、消えた・増えたイベント）
.venv/bin/python tools/golden_diff.py --current --golden-config  # 要約を作ったときの設定で流す（コードの変更だけの影響）
.venv/bin/python tools/golden_diff.py --current --write          # 確かめた後で、要約を作り直す（git diff でも件数の差が見える）
.venv/bin/python tools/golden_diff.py --current recordings/xxx.jsonl --write   # 新しい記録を加える
```

## アプリ（.app）にする
`.venv-pkg`（requirements.txt + PyInstaller）で作る（SPEC 13.59）。データは `~/Library/Application Support/AirController`。
```bash
uv venv --python 3.12 .venv-pkg && uv pip install --python .venv-pkg -r requirements.txt pyinstaller
uv pip uninstall --python .venv-pkg opencv-python opencv-contrib-python   # 配布版に OpenCV を入れない（SPEC 13.68）
pkg/build.sh app       # pkg/dist/AirController.app（ad hoc 署名。開発用）
pkg/build.sh dmg       # pkg/dist/AirController.dmg（ボリュームにもアイコンを付ける。開発用、署名なし）
pkg/build.sh release   # 配布版: Developer ID で署名 → 公証 → チケットを貼った .app と .dmg（SPEC 13.69）
.venv/bin/python tools/make_icon.py   # icon-source/AirController-icon-1024.png から pkg/AirController.icns を作る（元画像を替えたときだけ。SPEC 13.66）
```
`app`・`dmg` は ad hoc 署名で、開発用（ダウンロードした形で開くと「開いていません」の警告が出る。作り直すと権限を付け直す。SPEC 13.55）。
配る .dmg は `release` で作る。`release` の前提（作者の Mac に一度だけ用意する。値はリポジトリに書かない）:
- keychain に「Developer ID Application」の証明書（`security find-identity -v -p codesigning` に出る）。
- notarytool の keychain profile: `xcrun notarytool store-credentials <profile名>`（Apple ID・チームID・App 用パスワードを対話で入れ、keychain に保存する）。
- 環境変数 `AIRCONTROLLER_SIGN_IDENTITY`（証明書の名前 "Developer ID Application: ..."）と `AIRCONTROLLER_NOTARY_PROFILE`（profile 名）。
  無ければ `release` は何が無いかを出して止まる。
`release` は、.app を作り → 中のライブラリから順に署名（Hardened Runtime、`pkg/entitlements.plist`）→ `--selftest` → 公証 → チケットを貼る →
.dmg を作り → 署名 → 公証 → チケットを貼る → `stapler validate` と `spctl` で確かめる（1 回 数分〜十数分。公証の待ち時間による）。
`pkg/build.sh release-check` は、作った .app と .dmg の確認だけをやり直す。

## 配布・開き方・アンインストール（.dmg、SPEC 13.62・13.69）
- 配り方: `pkg/build.sh release` で作った `pkg/dist/AirController.dmg`（Developer ID の署名と Apple の公証つき。チケットを貼ってあるのでオフラインでも開ける）を配る。
- はじめて開くとき: .dmg を開き、AirController を Applications に入れて開く。「インターネットからダウンロードされたアプリケーションです」の確認が出たら「開く」。
  その後、アクセシビリティ・入力監視・カメラをオンにして開き直す（環境のチェックで確かめられる）。新しい版（同じ署名）に入れ替えても、権限は残る見込み（未確認。SPEC 13.69）。
- データの扱い: カメラの映像は保存も送信もしない。設定・ログ・手の点の記録・チュートリアルの合格の記録（`tutorial-progress.json`）は、この Mac の `~/Library/Application Support/AirController` にだけ保存する。
  画面と Controller のやり取りは 127.0.0.1 だけ。外に送るのは、同梱の MediaPipe（1.1.1）の利用状況の指標だけ（宛先 `play.googleapis.com`、HTTPS。
  run を始めて約 60 秒後に 1 回、送信 約 2.6KB・受信 約 8.8KB。アプリの画面だけでは送らない。2026-11-03 の通信監視、SPEC 13.68）。中身は暗号化されていて
  確かめていない。MediaPipe の NOTICE では「API の性能と使われ方の指標で、入力は送らない」。止める公式の設定はない。アプリの「このアプリについて」に同じ開示がある。
- アンインストール: ⌘Q で終了 → /Applications の AirController をゴミ箱へ → 残るデータを消す（要らなければ）:
  `~/Library/Application Support/AirController`、`~/Library/Preferences/com.takeman.aircontroller.plist`、`~/Library/WebKit/com.takeman.aircontroller`、
  `~/Library/Caches/com.takeman.aircontroller`、`~/Library/Saved Application State/com.takeman.aircontroller.savedState`（あれば）
  → システム設定 → プライバシーとセキュリティ の アクセシビリティ・入力監視・カメラ の一覧から AirController を「−」で外す。
- アプリの中では、ホームの「このアプリについて」（メニューの「AirController について」）に同じ案内がある。

## 権限（実行元のターミナルに付与）
システム設定 → プライバシーとセキュリティ で、次の3つをオンにする。
- カメラ
- 入力監視（キー監視）
- アクセシビリティ（イベント送出、キーの握りつぶし）
