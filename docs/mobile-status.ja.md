# スマホ・タブレット版（iPhone/iPad・Android）の作業状況

最終更新: 2026-12-08

iPhone/iPad と Android への対応は、ストアでの公開に費用がかかるため **中断** している。このブランチ（`claude/mobile`）に、中断した時点までの作業を残してある。main（PC 版）には取り込んでいない。

## 中断した時点の状態

| 工程 | 内容 | コミット | 確認 |
|---|---|---|---|
| 0 | Android の開発環境（Android Studio・SDK・エミュレータ） | ― | ― |
| 1 | スマホの幅に合わせた画面の配置（編集画面のアプリバー、ノートの見出し行、OS のバーの余白） | `7513194` | Android・iPhone |
| 2 | 表紙をカメラ・写真から選ぶ、インポートで SQLite を選べない不具合の修正 | `10ec3d4` | Android・iPhone |
| 3 | バーコードで ISBN を読み取り、書籍情報を自動で取得（一覧と ISBN 欄の横から） | `93eb6fd` | Android（画像で読み取り）・iPhone（カメラなしの案内） |
| 4 | Google ドライブ同期（Android）、裏に回ったとき・戻ったときの同期、同期の文言を「端末」に統一 | `0e26c3c` | Android と PC の間で双方向 |
| ― | スマホ用のアイコン（iOS・Android のアダプティブアイコン）、絵の位置の調整 | `799c955` | Android |
| 5（途中） | iPhone/iPad 用の設定（Google ログインの URL スキーム、利用目的の文の 7 言語訳） | `7af5dcf` | iPhone シミュレータで起動・画面・写真・エクスポートまで |

テストはこの時点で 335 件、すべて成功している。

## 残っている作業

1. **iPhone シミュレータでの同期の確認**（中断した箇所）。ログインの途中で、Google のログイン確認が「試験用アカウントでログインしている別の端末」（Android エミュレータ）に届くので、それを開いた状態でやり直す。
2. 工程 5 のレビューと、確認で見つかった点の修正。
3. 工程 6: 文書の更新（README・BUILDING に Android/iOS のビルド手順と iOS のクライアント ID の設定、設計書、使い方の説明、アイコンの書き出し先の表）。
4. 配布用の署名の作成と、その SHA-1 の Google Cloud への登録（Android）。
5. 版上げと main への取り込み。
6. 配布の方法の決定（下記「公開にかかる費用」）。

### 確認しきれていないこと

- 実機でのカメラによるバーコードの読み取り（エミュレータでは、端末の読み取り機能に画像を読ませる確認 `integration_test/barcode_decode_test.dart` で代わりに確かめた）
- 端末に Google アカウントが複数ある状態での同期（ログインしたアカウントを指定する対策は入れてある）

### 後で検討する提案

- 読み取った ISBN の本がすでに本棚にあるとき、「登録済みです」と知らせる
- Android 13 以降のテーマアイコン（単色）用の絵（今は前景の形から自動で作られ、帯が消える）

## 公開にかかる費用（中断した理由）

| 配布先 | 費用・条件 |
|---|---|
| App Store（iPhone/iPad） | Apple Developer Program が年 99 米ドル。個人で登録すると販売者として本名が表示される。同じ名前のアプリ（別の「Colophon」）があるため、表示名を変える必要がある |
| Google Play（Android） | 登録料 25 米ドル（1 回）。新しく作った個人アカウントは、12 人以上が 14 日間試すテストを済ませないと公開できない |
| GitHub で APK を配る（Android） | 費用なし。ただし Google は、ストア外の配布でも開発者の登録を必須にする予定を発表している |

## 再開するとき

### コードの準備

PC 版の改善は main に入るので、まず main をこのブランチに取り込む。

```
git checkout claude/mobile
git pull
git merge main
```

### 外部の設定（作成済み）

- **Google Cloud（プロジェクト colophon-511705）**: Android 用クライアント「Colophon Android (debug)」（パッケージ名 `io.github.colophonbooks.colophon` と、開発用の署名の SHA-1）、iOS 用クライアント「Colophon iOS」（バンドル ID 同上）。
- **iOS のクライアント ID**: リポジトリには入れず、Mac の `~/.colophon/dart-defines.json` の `COLOPHON_GOOGLE_IOS_CLIENT_ID` に書いてある。ログインから戻るための URL スキームは、Mac で `sh tool/ios/write-google-signin-config.sh` を実行すると、Git に入らない `ios/Flutter/GoogleSignIn.xcconfig` に書き出される。

### 開発環境の注意

- **Android（Windows）**: Android Studio・SDK（platform 37、NDK 28.2.13676358、CMake 3.22.1）・エミュレータ 2 台（スマホ・タブレット）。Gradle が NDK を自動で入れられないときは、`cmdline-tools\latest\bin\android.exe --no-metrics sdk install ndk/<版>` で入れる（新しい Android の道具では、部品名を `ndk/<版>` と書く）。
- **iPhone/iPad（Mac）**: Xcode 27 には Simulator アプリがない。`xcrun simctl boot <端末の ID>` で起動し、Xcode の中の `DeviceHub.app` で画面を表示する。`flutter run -d <端末の ID> --dart-define-from-file=$HOME/.colophon/dart-defines.json` で起動する。
- **端末での確認テスト**（`flutter test integration_test/... -d <端末>`）を動かすと、アプリが入れ直され、端末の中の本棚と設定が消える。
- 試験は、普段とは別の **試験用 Google アカウント** で行った。そのドライブには試験用の本が残っている。
