# Julia まなぶ — 完全学習ガイド & サンプル実装集

> **対象**: Julia をまったく知らない非エンジニア〜エキスパートまで、3層で段階的に学べる資料と、実際に動かせるサンプルアプリを提供します。

---

## このリポジトリでできること

| やりたいこと | 参照先 |
|---|---|
| Julia がどんな言語か知りたい（非エンジニア） | [docs/02_non_engineer.md](docs/02_non_engineer.md) |
| Julia を学び始めたい（初学者） | [docs/03_beginner.md](docs/03_beginner.md) |
| 設計・アーキテクチャまで理解したい（エキスパート） | [docs/04_expert.md](docs/04_expert.md) |
| 全体像を把握したい | [docs/01_overview.md](docs/01_overview.md) |
| コードを動かしてみたい | 各 `app/*/README.md` を参照 |

---

## サンプルアプリ: モンテカルロ統計シミュレーター

Julia の強み（**高速数値計算・型システム・多重ディスパッチ**）を活かした統計シミュレーションアプリです。

```
同じドメインロジック (app/core/) を 3 つの形態で提供
           ┌─────────────────────┐
           │   app/core/         │
           │   Simulation.jl     │  ← 共通ドメインロジック
           │   Statistics.jl     │
           └──────┬──────┬───────┘
                  │      │      │
        ┌─────────┘  ┌───┘  ┌───┘
        ▼            ▼      ▼
  app/vanilla/  app/web/  app/windows/
  (CLI版)      (Web版)   (GUI版)
```

### 何ができるのか

- **ダイスロール統計**: N面ダイスを何万回も一瞬で振り、確率分布を可視化
- **正規分布サンプリング**: 任意の平均・標準偏差で乱数生成し統計量を確認
- **モンテカルロ推定**: π（円周率）の近似値を乱数で計算する古典的デモ
- **ベンチマーク比較**: 同じ計算を Julia で行う速さを体感

---

## ディレクトリ構成

```
Julia_manabu/
├── README.md                   # ← 今ここ
├── docs/
│   ├── 01_overview.md          # 全体像
│   ├── 02_non_engineer.md      # 非エンジニア向けガイド
│   ├── 03_beginner.md          # 初学者向けガイド
│   └── 04_expert.md            # エキスパート向けガイド
├── app/
│   ├── core/                   # 共通ドメインロジック（再利用部分）
│   │   ├── Simulation.jl       # シミュレーション本体
│   │   └── Statistics.jl       # 統計計算ユーティリティ
│   ├── vanilla/                # バニラ版（Julia 単体 CLI）
│   │   ├── main.jl
│   │   ├── Project.toml
│   │   └── README.md
│   ├── web/                    # Web アプリ版（HTTP.jl）
│   │   ├── server.jl
│   │   ├── Project.toml
│   │   ├── public/
│   │   │   └── index.html
│   │   └── README.md
│   └── windows/                # Windows アプリ版（Gtk.jl）
│       ├── app.jl
│       ├── Project.toml
│       └── README.md
└── design/
    └── architecture.md         # 設計メモ・判断記録
```

---

## クイックスタート

### 前提条件

- Julia 1.9 以上（[公式サイト](https://julialang.org/downloads/) からダウンロード）
- `julia --version` でバージョン確認

### バニラ版（最速で動かす）

```bash
cd app/vanilla
julia --project=. -e 'using Pkg; Pkg.instantiate()'
julia --project=. main.jl
```

### Web 版

```bash
cd app/web
julia --project=. -e 'using Pkg; Pkg.instantiate()'
julia --project=. server.jl
# ブラウザで http://localhost:8080 を開く
```

### Windows GUI 版

```bash
cd app/windows
julia --project=. -e 'using Pkg; Pkg.instantiate()'
julia --project=. app.jl
```

> **注意**: Windows GUI 版は Gtk.jl を使用します。Linux/macOS では GTK+ ライブラリが必要です。詳細は [app/windows/README.md](app/windows/README.md) を参照してください。

---

## Julia を選ぶ理由（一言で）

> **「Python のように書けて、C のように速い」**

科学技術計算・データ分析・シミュレーションで、開発速度と実行速度を両立する言語です。

詳細は [docs/01_overview.md](docs/01_overview.md) へ。
