# Windows GUI 版 — Gtk.jl デスクトップアプリ

> **特徴**: GTK+ を使ったクロスプラットフォーム GUI アプリ。Windows / macOS / Linux すべてで動作。

---

## Julia 単体で Windows アプリを作る場合の選択肢

Julia には複数の GUI 手段があります。それぞれのトレードオフを理解した上で Gtk.jl を採用しています。

| ライブラリ | 特徴 | 向いている場面 |
|---|---|---|
| **Gtk.jl** ✅ 今回採用 | クロスプラットフォーム・安定 | デスクトップアプリ全般 |
| QML.jl | モダンな見た目 | Qt が使える環境 |
| Electron + Julia | Web 技術で UI | モダンな見た目が必要な場合 |
| PackageCompiler.jl | 配布可能な .exe 生成 | エンドユーザーへの配布 |
| Dash.jl | ブラウザベース | データ分析ダッシュボード |

---

## 必要な環境

### Windows

1. Julia 1.9 以上をインストール
2. Gtk.jl インストール時に GTK+ ランタイムが自動でインストールされます

```bash
julia --project=. -e 'using Pkg; Pkg.add("Gtk"); Pkg.instantiate()'
```

### macOS

```bash
brew install gtk+3
julia --project=. -e 'using Pkg; Pkg.instantiate()'
```

### Linux (Ubuntu/Debian)

```bash
sudo apt-get install libgtk-3-dev
julia --project=. -e 'using Pkg; Pkg.instantiate()'
```

---

## 起動手順

### 1. 依存パッケージのインストール

```bash
cd app/windows
julia --project=. -e 'using Pkg; Pkg.instantiate()'
```

### 2. アプリ起動

```bash
julia --project=. app.jl
```

---

## 実行画面（テキストベース UI）

```
┌─────────────────────────────────────────────────────────┐
│ ⚡ Julia 統計シミュレーター                              │
│ Julia の高速数値計算を体験しよう                         │
├──────────────────────────────────────────────────────────┤
│ [🎲 ダイス] [📊 正規分布] [🔵 π 推定]                   │
├──────────────────────────────────────────────────────────┤
│ ダイスシミュレーション設定                               │
│                                                          │
│ 面数:       [  6 ▲▼]                                    │
│ 試行回数:   [ 100000 ▲▼]                                │
│                                                          │
│ [▶  ダイスシミュレーション実行]                          │
├──────────────────────────────────────────────────────────┤
│ シミュレーション結果                                     │
│ ════════════════════════════════════════                 │
│   6面ダイス（100000回）                                  │
│ ════════════════════════════════════════                 │
│   サンプル数   : 100000                                  │
│   平均         : 3.4983                                  │
│   標準偏差     : 1.7076                                  │
│   ...                                                    │
├──────────────────────────────────────────────────────────┤
│ ✓ 完了 (2.3 ms | 100000 回)                             │
└──────────────────────────────────────────────────────────┘
```

---

## ファイル構成

```
app/windows/
├── app.jl          ← エントリーポイント（このファイルを実行）
├── Project.toml    ← Gtk.jl への依存定義
└── README.md       ← このファイル

（依存）
app/core/
├── Simulation.jl
└── Statistics.jl
```

---

## 代替案: Julia が使えない/難しい場合

### 代替案 1: Web 版を Windows に配布

`app/web/` の Web アプリを使い、以下のいずれかで Windows アプリ風にする：

- **Electron** + Julia バックエンド（HTTP でつなぐ）
- **NW.js** で index.html を直接開く
- **WebView2** コントロールを使った C# ラッパー

### 代替案 2: PackageCompiler.jl で実行ファイル化

```julia
using PackageCompiler

# 実行ファイル（.exe）を生成
create_app("app/vanilla", "output_dir";
    executables = ["main" => "main"],
    precompile_execution_file = "app/vanilla/main.jl"
)
```

生成された `output_dir/bin/main.exe` をそのまま配布できます。
（Julia ランタイムごとバンドルされるため、受け取る側に Julia は不要）

### 代替案 3: Julia → WebAssembly（将来の選択肢）

Julia の WebAssembly 対応（`julia-wasm`）が進んでいます。
ブラウザ上で Julia を直接実行できるようになる見込みです。

---

## GTK が使えない環境での実行確認方法

```bash
# ヘッドレス環境（サーバーなど）では仮想ディスプレイを使う
sudo apt-get install xvfb
Xvfb :99 -screen 0 1024x768x24 &
export DISPLAY=:99
julia --project=. app.jl
```
