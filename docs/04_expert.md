# Julia ガイド — エキスパート向け

> **前提**: 複数言語の実務経験あり。設計判断・アーキテクチャ・トレードオフの議論ができる。
> **目標**: Julia を選ぶ/選ばない理由、設計の妥当性、拡張性、落とし穴を理解する。

---

## Julia を選ぶべき場面と選ばない場面

### 選ぶべき場面

```
✅ 数値計算・科学技術計算が中心
✅ Python で書いたが遅すぎて C/Fortran に書き直したくない
✅ 数式をほぼそのままコードにしたい（論文実装など）
✅ 並列・分散計算が必要
✅ 型安全性と柔軟性を両立したい
✅ GPU 計算（CUDA.jl）を活用したい
✅ 自動微分が必要（機械学習・最適化）
```

### 選ばない場面

```
❌ Web フルスタック開発（エコシステムが Django/Rails/Next.js に劣る）
❌ モバイルアプリ（iOS/Android ネイティブ SDK なし）
❌ 起動時間が重要（JIT コンパイルによる初回遅延）
❌ 大きなチームで採用（Python/JS より人材プールが小さい）
❌ 本番 Web サービスの高トラフィック処理（Node.js/Go が現実的）
```

---

## 型システムの設計

### 型階層（Type Hierarchy）

Julia の型システムは **抽象型 → 具体型** の階層構造です：

```julia
# 抽象型の定義
abstract type AbstractSimulation end

# 具体型（leaf node）
struct DiceSimulation <: AbstractSimulation
    faces::Int
    trials::Int
end

struct NormalSimulation <: AbstractSimulation
    mean::Float64
    std::Float64
    trials::Int
end
```

**設計判断**: Julia では `struct` はデフォルトで **immutable**。
- メリット: スタック割り当て可能、スレッドセーフ、推論しやすい
- ミュータブルが必要な場合のみ `mutable struct` を使う

```julia
# mutable は本当に必要な場合のみ
mutable struct SimulationState
    count::Int
    last_result::Vector{Float64}
end
```

### パラメトリック型

```julia
# 型パラメータで汎用化
struct SimulationResult{T<:Real}
    data::Vector{T}
    mean::T
    std::T
end

# T が Float64 の特殊化
result = SimulationResult{Float64}([1.0, 2.0, 3.0], 2.0, 0.816...)
```

これにより、`Float32`（メモリ節約）と `Float64`（高精度）を同一の型で扱える。

---

## 多重ディスパッチの設計パターン

### パターン 1: 振る舞いの分離

```julia
# インターフェース的な役割を抽象型で定義
abstract type AbstractSimulation end

# 「何をシミュレートするか」と「どう統計を取るか」を分離
function simulate(s::AbstractSimulation)::Vector{Float64}
    error("simulate を実装してください: $(typeof(s))")
end

function summarize(data::Vector{Float64})
    # どの SimulationResult でも使える共通処理
    return (
        n      = length(data),
        mean   = Statistics.mean(data),
        std    = Statistics.std(data),
        min    = minimum(data),
        max    = maximum(data),
        p25    = quantile(data, 0.25),
        median = median(data),
        p75    = quantile(data, 0.75),
    )
end
```

### パターン 2: 型に基づく最適化

```julia
# Float32 版（メモリ節約・GPU 向け）
function simulate(s::DiceSimulation, ::Type{Float32})
    return Float32.(rand(1:s.faces, s.trials))
end

# Float64 版（デフォルト・高精度）
function simulate(s::DiceSimulation, ::Type{Float64} = Float64)
    return Float64.(rand(1:s.faces, s.trials))
end
```

### パターン 3: 合成（Composition over Inheritance）

Julia には クラス継承がない。代わりに合成と多重ディスパッチで表現：

```julia
struct PipelineSimulation{S<:AbstractSimulation, T<:AbstractTransform}
    simulation::S
    transform::T
end

function simulate(p::PipelineSimulation)
    raw = simulate(p.simulation)
    return apply(p.transform, raw)
end
```

---

## パフォーマンス最適化

### 1. 型安定性（Type Stability）

Julia のパフォーマンス最大の原則：**型が推論できると速い**。

```julia
# 型不安定（遅い）
function bad_sum(arr)
    total = 0       # Int 型で始まる
    for x in arr
        total += x  # arr が Float64 なら型が変わる
    end
    return total
end

# 型安定（速い）
function good_sum(arr::Vector{Float64})
    total = 0.0     # Float64 で統一
    @inbounds for x in arr   # 境界チェックをスキップ
        total += x
    end
    return total
end
```

`@code_warntype` で型推論の結果を確認できる：

```julia
@code_warntype bad_sum([1.0, 2.0, 3.0])   # 赤い部分が型不安定
@code_warntype good_sum([1.0, 2.0, 3.0])  # 全部青（理想）
```

### 2. メモリ割り当ての回避

```julia
# 毎回アロケーションする（遅い）
function slow_mean(n)
    data = rand(n)      # ヒープ割り当て
    return mean(data)
end

# 事前割り当て（速い）
function fast_mean!(buffer::Vector{Float64}, n)
    rand!(buffer)       # 既存バッファに書き込み（割り当てなし）
    return mean(buffer)
end
```

### 3. SIMD・並列化

```julia
# マルチスレッド（Threads.@threads）
function parallel_simulate(sim::DiceSimulation)
    results = Vector{Int}(undef, sim.trials)
    Threads.@threads for i in 1:sim.trials
        results[i] = rand(1:sim.faces)
    end
    return results
end

# SIMD ヒント
using LoopVectorization
@avx for i in eachindex(data)
    data[i] = data[i]^2
end
```

---

## このサンプルアプリの設計判断

### 共通コアの分離（app/core/）

```
app/core/Simulation.jl  — 計算ロジック（純粋関数、副作用なし）
app/core/Statistics.jl  — 統計ユーティリティ（純粋関数）
```

**判断理由**:
- UI（CLI / Web / GUI）と計算ロジックを完全分離
- テストが容易（純粋関数なのでモックが不要）
- 各フロントエンドは `include("../core/Simulation.jl")` で取り込むだけ

**トレードオフ**:
- 大規模開発では `Module` + `Package` 化すべき
- 今回は教育目的で `include` ベースにしたが、本番では `using SimulatorCore` にする

### Web 版の設計（HTTP.jl）

```
JSON API サーバー → ブラウザ側で描画
```

**なぜ Genie.jl でなく HTTP.jl か**:
- Genie.jl は Rails 的なフルスタックフレームワーク（重い）
- このアプリは JSON API のみで十分
- HTTP.jl は低レイヤーだが透明性が高く、学習コストが低い

**Vercel へのデプロイについて**:

Vercel は Node.js/Python/Go/Ruby/Edge Runtime を公式サポートしているが、**Julia は未サポート**。
代替案：

| プラットフォーム | 方法 | 備考 |
|---|---|---|
| **Fly.io** | Docker コンテナ | `julia:1.9` イメージが使える |
| **Render.com** | Docker / Custom Runtime | 比較的簡単 |
| **Railway** | Docker コンテナ | Julia イメージサポート |
| AWS Lambda | カスタムランタイム | コールドスタートに注意 |

推奨は **Fly.io** + Docker。

### Windows GUI 版の設計（Gtk.jl）

**Julia で Windows アプリを作る選択肢**:

| 方法 | メリット | デメリット |
|---|---|---|
| **Gtk.jl** | クロスプラットフォーム | GTK が必要 |
| QML.jl | モダンな UI | Qt のインストールが必要 |
| Electron + Julia | Web 技術で UI | バイナリが大きい |
| PackageCompiler.jl | 実行ファイルを生成 | ビルド時間が長い |

今回は `Gtk.jl` を採用。理由：
- Julia エコシステムで最も成熟した GUI ライブラリ
- Windows / macOS / Linux すべてで動作
- ウィジェット API が安定している

---

## Julia のトレードオフまとめ

### Python との比較

| 観点 | Julia | Python |
|---|---|---|
| 実行速度 | C に近い | 10〜100x 遅い（NumPy 除く） |
| 起動時間 | 遅い（JIT） | 速い |
| エコシステム | 成長中 | 圧倒的に大きい |
| 型安全性 | 強い（オプション） | 弱い（型ヒントはあるが任意） |
| 多重ディスパッチ | ファーストクラス | 限定的 |
| 学習コスト | 中 | 低 |
| 本番実績 | 科学技術・金融 | 幅広い |

### Rust との比較

| 観点 | Julia | Rust |
|---|---|---|
| 実行速度 | ほぼ同等 | わずかに速い |
| メモリ安全性 | GC あり（管理不要） | 所有権モデル（手動に近い） |
| 開発速度 | 速い | 遅い（コンパイル・型制約） |
| 科学計算 | 非常に向いている | 向いているが冗長 |

---

## 拡張アイデア

### 本番化するなら

1. `app/core/` を `SimulatorCore.jl` パッケージ化（`Project.toml` + `src/`）
2. テストを `test/` に追加（`@testset`、`@test`）
3. CI/CD（GitHub Actions + `julia-runtest`）
4. `PackageCompiler.jl` でシステムイメージ作成（起動時間の改善）
5. `Documenter.jl` でドキュメント自動生成

### パフォーマンスをさらに追求するなら

1. `CUDA.jl` でモンテカルロを GPU 実行（100x 以上の高速化）
2. `Distributed.jl` で複数マシンに分散
3. `ThreadsX.jl` で並列統計計算
4. プロファイリング: `@profview`（VS Code 拡張）

### 機械学習との連携

```julia
# Flux.jl（Julia の主要 ML フレームワーク）
using Flux
# Julia のシミュレーションデータを直接学習に使える
# NumPy 変換不要、メモリコピーなし
```
