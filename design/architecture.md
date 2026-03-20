# 設計メモ — モンテカルロ統計シミュレーター

> このドキュメントは設計判断・アーキテクチャの意図・トレードオフを記録するものです。
> エキスパート向けの参照資料として、また将来の拡張者への引き継ぎメモとして機能します。

---

## システム全体像

```
┌─────────────────────────────────────────────────────────────┐
│                  Julia Monte Carlo Simulator                │
│                                                             │
│  ┌─────────────────────────────────────────────────────┐   │
│  │                  app/core/                           │   │
│  │                                                      │   │
│  │  Simulation.jl         Statistics.jl                │   │
│  │  ─────────────         ─────────────                │   │
│  │  AbstractSimulation    SummaryStats                 │   │
│  │  DiceSimulation        HistogramData                │   │
│  │  NormalSimulation      compute_stats()              │   │
│  │  MonteCarloPi          compute_histogram()          │   │
│  │  SimulationResult      format_stats()               │   │
│  │  simulate()            stats_to_dict()              │   │
│  │  describe()            histogram_to_dict()          │   │
│  │                        ascii_histogram()            │   │
│  └────────────────────────┬────────────────────────────┘   │
│                           │ include(...)                    │
│         ┌─────────────────┼─────────────────┐             │
│         ▼                 ▼                 ▼             │
│  ┌─────────────┐  ┌────────────┐  ┌──────────────────┐  │
│  │  vanilla/   │  │   web/     │  │    windows/      │  │
│  │  main.jl    │  │ server.jl  │  │    app.jl        │  │
│  │             │  │ index.html │  │                  │  │
│  │  CLI + ASCII│  │ JSON API   │  │  Gtk.jl GUI      │  │
│  │  ヒストグラム│  │+ Chart.js  │  │                  │  │
│  └─────────────┘  └────────────┘  └──────────────────┘  │
└─────────────────────────────────────────────────────────────┘
```

---

## 設計原則と判断

### 1. 共通コアの純粋関数化

**判断**: `app/core/` 内の関数はすべて純粋関数（副作用なし）にした。

**理由**:
- テストが容易（入力 → 出力のみで検証可能）
- UI（CLI / Web / GUI）との分離が自然になる
- 並列化しやすい（状態を持たないため）

**トレードオフ**:
- 「実行中の進捗を表示」のような途中経過の報告は難しくなる
- 解決策: コールバック関数を引数として渡す（今回は省略）

```julia
# 将来の拡張例: progress コールバック
function simulate(sim::MonteCarloPi; progress=nothing)
    for i in 1:sim.trials
        # ...
        isnothing(progress) || progress(i, sim.trials)  # 進捗通知
    end
end
```

---

### 2. `include` vs `Module` vs `Package`

**判断**: `include(...)` でコアを読み込む方式を採用。

**理由**:
- 学習用リポジトリとして、追跡しやすさを優先
- ファイルを開くと依存関係が明示的に見える
- 小規模なため Package 化のオーバーヘッドが不要

**本番化するなら**:
```
SimulatorCore/           ← 独立した Julia パッケージ
├── Project.toml
├── src/
│   ├── SimulatorCore.jl  (module SimulatorCore ... end)
│   ├── Simulation.jl
│   └── Statistics.jl
└── test/
    └── runtests.jl

# vanilla/Project.toml に追加:
# [deps]
# SimulatorCore = "..."
```

---

### 3. 型設計: struct の Immutability

**判断**: シミュレーション定義型はすべて `struct`（デフォルト immutable）にした。

**理由**:
- Julia コンパイラの最適化が効きやすい（型が変わらないと推論しやすい）
- スレッドセーフ（マルチスレッド化への準備）
- 誤った状態変更を防げる

```julia
# 良い例: 新しいシミュレーションは新しい struct を作る
sim1 = DiceSimulation(6, 100_000)
sim2 = DiceSimulation(20, 100_000)  # sim1 は変わらない

# mutable が必要な場面: アプリの UI 状態
mutable struct AppState  # Gtk GUI の状態管理のみ mutable
    current_tab::Symbol
    is_running::Bool
end
```

---

### 4. SimulationResult の設計

**判断**: `SimulationResult` は `data + label + metadata` の汎用構造にした。

**代替案**: 各シミュレーション専用の結果型を作る

```julia
# 代替案（より型安全だが重い）
struct DiceResult
    data::Vector{Float64}
    faces::Int
    trials::Int
    expected_mean::Float64
end

struct PiResult
    convergence::Vector{Float64}
    estimate::Float64
    error::Float64
end
```

**採用しなかった理由**:
- 汎用 `SimulationResult` の方が `describe()` や統計計算が書きやすい
- `metadata::Dict` は柔軟性があり、新しいシミュレーション追加時に既存コードを変えなくて済む
- 学習用として「同じ型で異なる結果を扱う」パターンを示したかった

---

### 5. Web 版: HTTP.jl を選んだ理由

| フレームワーク | 特徴 | 今回選ばない理由 |
|---|---|---|
| **HTTP.jl** ✅ | 軽量・透明性高い | — |
| Genie.jl | Rails 的なフルスタック | 過剰（JSON API のみで十分） |
| Oxygen.jl | Flask 的なルーティング | 追加依存が増える |
| Mux.jl | 関数合成スタイル | 学習コストが高い |

**HTTP.jl の欠点と対策**:
- 手動ルーティングが冗長 → 本番では Oxygen.jl か Genie.jl に移行
- ミドルウェアが貧弱 → CORS 処理を手書きした

---

### 6. フロントエンド: サーバーサイドレンダリングをしない設計

**判断**: Julia は JSON API のみ、描画はすべてブラウザ側（Chart.js）。

**理由**:
- Julia で HTML を生成するとコードが複雑になる
- Chart.js は Chart.jl（Julia 版）より成熟している
- フロントエンドとバックエンドを独立させることで、将来 React/Vue への移行が容易

---

### 7. モンテカルロ π のアルゴリズム選択

**採用**: 単純モンテカルロ（面積比）

```
π ≈ 4 × (x² + y² ≤ 1 の点数) / (全点数)
```

**より収束が速い手法（今回は不採用）**:

| 手法 | 収束速度 | 複雑さ |
|---|---|---|
| 単純モンテカルロ | O(1/√n) | 低 |
| 重点サンプリング | O(1/n) | 中 |
| 準モンテカルロ（Halton 列） | O(log(n)/n) | 中 |
| MCMC（マルコフ連鎖） | 問題依存 | 高 |

**採用理由**: 概念の分かりやすさ > 収束速度。Julia の速さでカバー。

---

## パフォーマンス特性

| シミュレーション | 100万試行の目安 | ボトルネック |
|---|---|---|
| ダイス | ~5 ms | `rand(1:n, k)` の乱数生成 |
| 正規分布 | ~8 ms | `randn(k)` + ブロードキャスト |
| π 推定 | ~50 ms | 累積推定値の計算（ループ） |

**π 推定の最適化余地**:
```julia
# 現在: ループで累積計算（遅い）
for i in 1:sim.trials
    running_inside += inside[i] ? 1 : 0
    cumulative[i] = 4.0 * running_inside / i
end

# 改善案: cumsum を使う（ベクトル演算）
cumulative = 4.0 .* cumsum(inside) ./ (1:sim.trials)
# → 2〜5x 高速化が見込める
```

---

## 拡張ロードマップ

### 短期（Learning Repo として）

- [ ] `test/` にユニットテストを追加（`@testset`、`@test`）
- [ ] `Plots.jl` をバニラ版に追加してグラフを出力
- [ ] `DataFrames.jl` で統計結果を CSV 出力

### 中期（本番化）

- [ ] `app/core/` を独立した Julia パッケージ化
- [ ] `PackageCompiler.jl` でシステムイメージ生成（起動時間改善）
- [ ] Docker 化 + Fly.io へのデプロイ

### 長期（機能拡張）

- [ ] `CUDA.jl` で GPU 並列化（1000x 高速化）
- [ ] `Threads.@threads` でマルチスレッド化
- [ ] より多くのシミュレーション種別の追加
  - ブラウン運動
  - 株価モデル（幾何ブラウン運動）
  - 感染症シミュレーション（SIR モデル）

---

## コーディング規約

このリポジトリで採用したスタイル：

```julia
# 型名: UpperCamelCase
struct DiceSimulation; end

# 関数名: lower_snake_case
function compute_stats(data); end

# 定数: UPPER_SNAKE_CASE
const MAX_TRIALS = 10_000_000

# 内部関数（外部公開しない）: アンダースコア始まり
_skewness(data, mu, sigma) = ...

# ファイル内の内部的な型と関数: 適宜コメントで区切り
# ── セクション名 ──────────
```

---

## 参考文献・リソース

- [Julia Performance Tips](https://docs.julialang.org/en/v1/manual/performance-tips/) — 公式パフォーマンスガイド
- [HTTP.jl](https://github.com/JuliaWeb/HTTP.jl) — HTTP サーバー実装
- [Gtk.jl](https://github.com/JuliaGraphics/Gtk.jl) — GTK+ バインディング
- [Julia Style Guide](https://docs.julialang.org/en/v1/manual/style-guide/) — 公式スタイルガイド
- [Think Julia](https://benlauwens.github.io/ThinkJulia.jl/latest/book.html) — Julia 入門書（無料）
