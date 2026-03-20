# ============================================================
# app/core/Simulation.jl
# 共通ドメインロジック — シミュレーションの型定義と実行ロジック
#
# 【設計方針】
#   - 純粋関数のみ（副作用なし）→ テスト・再利用が容易
#   - 多重ディスパッチで各シミュレーション種別を実装
#   - UI（CLI / Web / GUI）からは切り離す
#   - このファイルは単独でも動作する（依存は標準ライブラリのみ）
# ============================================================

using Random
using Statistics

# ────────────────────────────────────────────────────────────
# 抽象型の定義
# Julia には クラス継承はないが、抽象型による型階層が使える
# ────────────────────────────────────────────────────────────

"""
    AbstractSimulation

すべてのシミュレーション種別の基底型。
この型を継承した具体型は `simulate` 関数を実装すること。
"""
abstract type AbstractSimulation end

# ────────────────────────────────────────────────────────────
# 具体的なシミュレーション型
# Julia の struct はデフォルトで immutable（イミュータブル）
# → スレッドセーフ、スタック割り当て可能、推論しやすい
# ────────────────────────────────────────────────────────────

"""
    DiceSimulation(faces, trials)

N 面ダイスを M 回振るシミュレーション。

# フィールド
- `faces::Int`   — ダイスの面数（例: 6, 20, 100）
- `trials::Int`  — 試行回数
"""
struct DiceSimulation <: AbstractSimulation
    faces::Int
    trials::Int

    # 内部コンストラクタで入力バリデーション
    function DiceSimulation(faces::Int, trials::Int)
        faces  < 2     && throw(ArgumentError("面数は 2 以上にしてください: $faces"))
        trials < 1     && throw(ArgumentError("試行回数は 1 以上にしてください: $trials"))
        trials > 10^8  && throw(ArgumentError("試行回数が大きすぎます（上限: 1億）: $trials"))
        new(faces, trials)
    end
end

"""
    NormalSimulation(mean, std, trials)

正規分布からサンプリングするシミュレーション。
身長・体重・測定誤差など、自然界の多くの現象に対応。

# フィールド
- `mean::Float64`  — 平均値
- `std::Float64`   — 標準偏差（ばらつきの大きさ）
- `trials::Int`    — サンプル数
"""
struct NormalSimulation <: AbstractSimulation
    mean::Float64
    std::Float64
    trials::Int

    function NormalSimulation(mean::Float64, std::Float64, trials::Int)
        std   <= 0     && throw(ArgumentError("標準偏差は正の値にしてください: $std"))
        trials < 1     && throw(ArgumentError("試行回数は 1 以上にしてください: $trials"))
        new(mean, std, trials)
    end
end

"""
    MonteCarloPi(trials)

モンテカルロ法で円周率 π を推定するシミュレーション。
単位正方形内にランダムな点を打ち、単位円内に入った割合から π を推定する。

  π ≈ 4 × (円内の点の数) / (全点の数)

# フィールド
- `trials::Int` — 使用する点の数（多いほど精度が上がる）
"""
struct MonteCarloPi <: AbstractSimulation
    trials::Int

    function MonteCarloPi(trials::Int)
        trials < 100 && throw(ArgumentError("点の数は 100 以上にしてください: $trials"))
        new(trials)
    end
end

# ────────────────────────────────────────────────────────────
# シミュレーション結果の型
# ────────────────────────────────────────────────────────────

"""
    SimulationResult

シミュレーション結果を保持する汎用構造体。

# フィールド
- `data::Vector{Float64}`   — 生データ
- `label::String`           — シミュレーション名
- `metadata::Dict`          — 追加情報（オプション）
"""
struct SimulationResult
    data::Vector{Float64}
    label::String
    metadata::Dict{String, Any}
end

# ────────────────────────────────────────────────────────────
# simulate 関数 — 多重ディスパッチで各型を処理
# ────────────────────────────────────────────────────────────

"""
    simulate(sim::DiceSimulation) -> SimulationResult

ダイスシミュレーションを実行する。

Julia の `rand(1:n, k)` は k 個の整数を一度に生成する。
これはループより大幅に速い（SIMD 最適化が効く）。
"""
function simulate(sim::DiceSimulation)
    # rand(1:faces, trials) で一括生成（内部は SIMD 最適化済み）
    raw = rand(1:sim.faces, sim.trials)
    data = Float64.(raw)  # 統計計算のため Float64 に変換

    return SimulationResult(
        data,
        "$(sim.faces)面ダイス（$(sim.trials)回）",
        Dict{String, Any}(
            "type"   => "dice",
            "faces"  => sim.faces,
            "trials" => sim.trials,
        )
    )
end

"""
    simulate(sim::NormalSimulation) -> SimulationResult

正規分布シミュレーションを実行する。

`randn()` は標準正規分布 N(0,1) からサンプリング。
`mean + std * randn(n)` でスケール変換する。
"""
function simulate(sim::NormalSimulation)
    # ブロードキャストで全要素を一括変換（ループ不要・高速）
    data = sim.mean .+ sim.std .* randn(sim.trials)

    return SimulationResult(
        data,
        "正規分布（μ=$(sim.mean), σ=$(sim.std), n=$(sim.trials)）",
        Dict{String, Any}(
            "type"       => "normal",
            "true_mean"  => sim.mean,
            "true_std"   => sim.std,
            "trials"     => sim.trials,
        )
    )
end

"""
    simulate(sim::MonteCarloPi) -> SimulationResult

モンテカルロ法で π を推定する。

単位正方形 [0,1]×[0,1] に点を打ち、
x² + y² ≤ 1 を満たす点の割合 × 4 が π の推定値になる。
"""
function simulate(sim::MonteCarloPi)
    # rand(sim.trials, 2) で (x, y) 座標を一括生成（N×2 行列）
    points = rand(sim.trials, 2)
    xs = @view points[:, 1]  # コピーなしでスライス（@view がポイント）
    ys = @view points[:, 2]

    # ブロードキャスト: 要素ごとに x²+y² を計算
    inside = xs .^ 2 .+ ys .^ 2 .<= 1.0

    inside_count = count(inside)
    pi_estimate  = 4.0 * inside_count / sim.trials

    # 各試行時点での推定値の推移（累積）
    cumulative = zeros(Float64, sim.trials)
    running_inside = 0
    for i in 1:sim.trials
        running_inside += inside[i] ? 1 : 0
        cumulative[i] = 4.0 * running_inside / i
    end

    return SimulationResult(
        cumulative,  # 推定値の推移を data として格納
        "モンテカルロ π 推定（$(sim.trials)点）",
        Dict{String, Any}(
            "type"         => "pi",
            "trials"       => sim.trials,
            "inside_count" => inside_count,
            "pi_estimate"  => pi_estimate,
            "true_pi"      => π,
            "error"        => abs(pi_estimate - π),
        )
    )
end

# ────────────────────────────────────────────────────────────
# ユーティリティ関数
# ────────────────────────────────────────────────────────────

"""
    describe(result::SimulationResult) -> String

シミュレーション結果を人間が読める形式に変換する。
"""
function describe(result::SimulationResult)
    lines = String[]
    push!(lines, "=" ^ 50)
    push!(lines, "■ $(result.label)")
    push!(lines, "=" ^ 50)

    meta = result.metadata
    if meta["type"] == "pi"
        push!(lines, "  推定 π  = $(round(meta["pi_estimate"], digits=6))")
        push!(lines, "  真の π  = $(round(π, digits=6))")
        push!(lines, "  誤差    = $(round(meta["error"], digits=6))")
        push!(lines, "  使用点数 = $(meta["trials"]) 点")
    elseif meta["type"] == "dice"
        push!(lines, "  サンプル数 = $(length(result.data))")
        push!(lines, "  理論期待値 = $(round((meta["faces"]+1)/2.0, digits=4))")
        push!(lines, "  実測平均   = $(round(mean(result.data), digits=4))")
        push!(lines, "  実測標準偏差 = $(round(std(result.data), digits=4))")
    elseif meta["type"] == "normal"
        push!(lines, "  サンプル数 = $(length(result.data))")
        push!(lines, "  設定平均   = $(meta["true_mean"])")
        push!(lines, "  設定標準偏差 = $(meta["true_std"])")
        push!(lines, "  実測平均   = $(round(mean(result.data), digits=4))")
        push!(lines, "  実測標準偏差 = $(round(std(result.data), digits=4))")
    end

    push!(lines, "=" ^ 50)
    return join(lines, "\n")
end
