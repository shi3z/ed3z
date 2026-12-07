# ed3z

A lightweight, native text editor for macOS. Swift + AppKit only, no dependencies, a few small source files.
Starts instantly and uses a fraction of the memory of Electron-based editors.

macOS ネイティブの軽量テキストエディタ。Swift + AppKit のみ、依存なし。

![Markdown preview with live update](docs/preview.png)

![Syntax highlighting](docs/highlight.png)

![LaTeX math in Markdown](docs/math.png)

![LaTeX editing with PDF preview](docs/latex.png)

## Install (one line)

```sh
curl -fsSL https://raw.githubusercontent.com/shi3z/ed3z/main/install.sh | bash
```

Builds from source and installs to `/Applications/ed3z.app` (or `~/Applications` if `/Applications` is not writable).
Requires macOS 12+ and Xcode Command Line Tools (`xcode-select --install`).

## Features

- Native tabs, recent files, autosave / versions (NSDocument)
- Auto-detects non-UTF-8 encodings and preserves them on save
- Find / replace (⌘F / ⌘⌥F), go to line (⌘L), auto-indent
- Line numbers, word wrap (⌘⌥W), font size (⌘= / ⌘- / ⌘0)
- Markdown preview (⌘⇧P; opens automatically for `.md`): live update, synced scrolling, tables, task lists, code blocks, local images
- Markdown images: paste (⌘V) or drag & drop image files / screenshots — saved to `images/` next to the document and inserted as `![](images/…)`
- LaTeX math in Markdown preview: `$…$`, `$$…$$`, `\(…\)`, `\[…\]` rendered offline with bundled [KaTeX](https://katex.org) (MIT)
- LaTeX documents (`.tex`): highlighting, and PDF preview via your installed TeX (MacTeX / BasicTeX) — ⌘B builds, auto-rebuilds as you type; `% !TEX program = xelatex` is honored, Japanese classes (`jsarticle`, `ltjsarticle`, …) pick platex / lualatex automatically
- Syntax highlighting: Python, Rust, Go, JSON / JSONL, Markdown, LaTeX — detected by extension, light/dark aware, only the visible region is colored so large files stay fast
- Light / dark mode

No highlighting for other languages and no plugins, by design (keep it light).

## Build manually

```sh
git clone https://github.com/shi3z/ed3z.git && cd ed3z && ./build.sh && open ed3z.app
```

## Uninstall

```sh
rm -rf /Applications/ed3z.app
```

---

# 日本語

## インストール（ワンライン）

```sh
curl -fsSL https://raw.githubusercontent.com/shi3z/ed3z/main/install.sh | bash
```

ソースからビルドして `/Applications/ed3z.app` に入れます（書き込めない場合は `~/Applications`）。
必要なもの: macOS 12 以降、Xcode Command Line Tools（`xcode-select --install`）。

## 機能

- タブ、最近使った項目、自動保存/バージョン（NSDocument）
- UTF-8 以外の文字コードを自動判別し、保存時は元の文字コードを維持
- 検索/置換（⌘F / ⌘⌥F）、行へ移動（⌘L）、自動インデント
- 行番号、行の折り返し（⌘⌥W）、文字サイズ変更（⌘= / ⌘- / ⌘0）
- Markdown プレビュー（⌘⇧P、`.md` は開くと自動表示）: 編集に追従して更新、スクロール同期、表/タスクリスト/コードブロック/ローカル画像対応
- Markdown の画像: ペースト（⌘V）やドラッグ&ドロップ（画像ファイル/スクリーンショット）で、文書の隣の `images/` に保存して `![](images/…)` を挿入
- Markdown プレビュー内の LaTeX 数式: `$…$` `$$…$$` `\(…\)` `\[…\]` を同梱の [KaTeX](https://katex.org)（MIT）でオフライン描画
- LaTeX 文書（`.tex`）: ハイライトと、インストール済みの TeX（MacTeX / BasicTeX）による PDF プレビュー — ⌘B でビルド、入力に追従して自動再ビルド。`% !TEX program = xelatex` に対応、日本語クラス（`jsarticle`、`ltjsarticle` など）は platex / lualatex を自動選択
- シンタックスハイライト: Python / Rust / Go / JSON・JSONL / Markdown / LaTeX（拡張子で判定、ライト/ダーク対応、表示範囲のみ着色するので大きなファイルでも軽い）
- ライト/ダーク自動対応

上記以外の言語のハイライトやプラグインはありません（軽さ優先）。

## 手動ビルド

```sh
git clone https://github.com/shi3z/ed3z.git && cd ed3z && ./build.sh && open ed3z.app
```

## アンインストール

```sh
rm -rf /Applications/ed3z.app
```
