# Ed

macOS ネイティブの軽量テキストエディタ。Swift + AppKit のみ、依存なし、ソースは `main.swift` 1ファイル。

## インストール（ワンライン）

```sh
curl -fsSL https://raw.githubusercontent.com/shi3z/Ed/main/install.sh | bash
```

ソースからビルドして `/Applications/Ed.app` に入れます（書き込めない場合は `~/Applications`）。
必要なもの: macOS 12 以降、Xcode Command Line Tools（`xcode-select --install`）。

## 機能

- タブ、最近使った項目、自動保存/バージョン（NSDocument）
- UTF-8 以外の文字コードを自動判別し、保存時は元の文字コードを維持
- 検索/置換（⌘F / ⌘⌥F）、行へ移動（⌘L）、自動インデント
- 行番号、行の折り返し（⌘⌥W）、文字サイズ変更（⌘= / ⌘- / ⌘0）
- ライト/ダーク自動対応

シンタックスハイライトやプラグインはありません（軽さ優先）。

## 手動ビルド

```sh
git clone https://github.com/shi3z/Ed.git && cd Ed && ./build.sh && open Ed.app
```

## アンインストール

```sh
rm -rf /Applications/Ed.app
```
