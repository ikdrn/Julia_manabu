# ============================================================
# app/core/Statistics.jl
# 統計計算ユーティリティ
#
# 【設計方針】
#   - Julia 標準の Statistics モジュールを薄くラップ
#   - ヒストグラム生成・分位数・要約統計量をまとめて提供
#   - すべて純粋関数（引数 → 戻り値、副作用なし）
#   - Web/CLI/GUI の三形態すべてから利用される
# ============================================================

using Statistics

# ────────────────────────────────────────────────────────────
# 要約統計量
# ────────────────────────────────────────────────────────────

"""
    SummaryStats

データの要約統計量をまとめた構造体。
Named tuple の代わりに struct を使うことで、
ドキュメント・型チェック・多重ディスパッチが効きやすくなる。
"""
struct SummaryStats
    n::Int
    minimum::Float64
    maximum::Float64
    mean::Float64
    median::Float64
    std::Float64
    variance::Float64
    p25::Float64
    p75::Float64
    iqr::Float64
    skewness::Float64
    kurtosis::Float64
end

"""
    compute_stats(data::Vector{Float64}) -> SummaryStats

データベクトルから要約統計量を計算する。

# 例
```julia
data = randn(10_000)
stats = compute_stats(data)
println(stats.mean)    # ≈ 0.0
println(stats.std)     # ≈ 1.0
```
"""
function compute_stats(data::Vector{Float64})::SummaryStats
    isempty(data) && throw(ArgumentError("データが空です"))

    n      = length(data)
    mn     = minimum(data)
    mx     = maximum(data)
    mu     = mean(data)
    med    = median(data)
    sigma  = std(data)
    var_   = var(data)
    p25    = quantile(data, 0.25)
    p75    = quantile(data, 0.75)
    iqr_   = p75 - p25

    # 歪度（skewness）— 分布の非対称性
    # 正: 右に長い裾、負: 左に長い裾
    skew = n >= 3 ? _skewness(data, mu, sigma) : 0.0

    # 尖度（kurtosis）— 分布の尖り具合
    # 正規分布 = 0（excess kurtosis）
    kurt = n >= 4 ? _kurtosis(data, mu, sigma) : 0.0

    return SummaryStats(n, mn, mx, mu, med, sigma, var_, p25, p75, iqr_, skew, kurt)
end

# 内部関数（アンダースコアで外部向けでないことを示す）
function _skewness(data, mu, sigma)
    n = length(data)
    sigma == 0.0 && return 0.0
    s = sum(((x - mu) / sigma)^3 for x in data)
    return s * n / ((n-1) * (n-2))
end

function _kurtosis(data, mu, sigma)
    n = length(data)
    sigma == 0.0 && return 0.0
    s = sum(((x - mu) / sigma)^4 for x in data)
    # excess kurtosis（正規分布が 0 になる調整済み）
    return n*(n+1)/((n-1)*(n-2)*(n-3)) * s - 3*(n-1)^2/((n-2)*(n-3))
end

"""
    stats_to_dict(s::SummaryStats) -> Dict{String, Any}

SummaryStats を JSON シリアライズ可能な Dict に変換する。
Web 版 API のレスポンス生成に使用。
"""
function stats_to_dict(s::SummaryStats)::Dict{String, Any}
    return Dict{String, Any}(
        "n"        => s.n,
        "min"      => round(s.minimum,  digits=4),
        "max"      => round(s.maximum,  digits=4),
        "mean"     => round(s.mean,     digits=4),
        "median"   => round(s.median,   digits=4),
        "std"      => round(s.std,      digits=4),
        "variance" => round(s.variance, digits=4),
        "p25"      => round(s.p25,      digits=4),
        "p75"      => round(s.p75,      digits=4),
        "iqr"      => round(s.iqr,      digits=4),
        "skewness" => round(s.skewness, digits=4),
        "kurtosis" => round(s.kurtosis, digits=4),
    )
end

"""
    format_stats(s::SummaryStats) -> String

SummaryStats を人間が読める文字列に変換する。
CLI 版の表示に使用。
"""
function format_stats(s::SummaryStats)::String
    lines = [
        "  サンプル数   : $(s.n)",
        "  最小値       : $(round(s.minimum,  digits=4))",
        "  最大値       : $(round(s.maximum,  digits=4))",
        "  平均         : $(round(s.mean,     digits=4))",
        "  中央値       : $(round(s.median,   digits=4))",
        "  標準偏差     : $(round(s.std,      digits=4))",
        "  第1四分位数  : $(round(s.p25,      digits=4))",
        "  第3四分位数  : $(round(s.p75,      digits=4))",
        "  四分位範囲   : $(round(s.iqr,      digits=4))",
        "  歪度         : $(round(s.skewness, digits=4))",
        "  尖度（excess）: $(round(s.kurtosis, digits=4))",
    ]
    return join(lines, "\n")
end

# ────────────────────────────────────────────────────────────
# ヒストグラム生成
# ────────────────────────────────────────────────────────────

"""
    HistogramData

ヒストグラムのビン（区間）ごとのカウント・比率を保持。
"""
struct HistogramData
    edges::Vector{Float64}   # ビンの境界値（length = n_bins + 1）
    counts::Vector{Int}      # 各ビンのカウント
    freqs::Vector{Float64}   # 各ビンの相対頻度（合計 = 1）
    bin_width::Float64
end

"""
    compute_histogram(data::Vector{Float64}; bins::Int=20) -> HistogramData

データのヒストグラムを計算する。

- `bins`: ビン（区間）の数（デフォルト 20）
- Sturges の公式など自動ビン数決定は今後の拡張点

# 例
```julia
data = randn(10_000)
hist = compute_histogram(data, bins=30)
for i in 1:length(hist.counts)
    println("$(hist.edges[i]) - $(hist.edges[i+1]): $(hist.counts[i])")
end
```
"""
function compute_histogram(data::Vector{Float64}; bins::Int=20)::HistogramData
    isempty(data) && throw(ArgumentError("データが空です"))
    bins < 1       && throw(ArgumentError("ビン数は 1 以上にしてください"))

    mn = minimum(data)
    mx = maximum(data)
    mn == mx && (mx = mn + 1.0)  # すべて同値の場合のフォールバック

    bin_width = (mx - mn) / bins
    edges     = [mn + i * bin_width for i in 0:bins]
    counts    = zeros(Int, bins)

    for x in data
        idx = floor(Int, (x - mn) / bin_width) + 1
        idx = clamp(idx, 1, bins)  # 最大値が最後のビンに入るよう調整
        counts[idx] += 1
    end

    n     = length(data)
    freqs = counts ./ n

    return HistogramData(edges, counts, freqs, bin_width)
end

"""
    histogram_to_dict(h::HistogramData) -> Dict{String, Any}

HistogramData を JSON シリアライズ可能な Dict に変換する。
Web 版のグラフ描画 (Chart.js) 用データ形式。
"""
function histogram_to_dict(h::HistogramData)::Dict{String, Any}
    # ビンの中央値をラベルとして使う
    centers = [(h.edges[i] + h.edges[i+1]) / 2 for i in 1:length(h.counts)]
    return Dict{String, Any}(
        "labels" => [round(c, digits=3) for c in centers],
        "counts" => h.counts,
        "freqs"  => [round(f, digits=6) for f in h.freqs],
        "edges"  => [round(e, digits=3) for e in h.edges],
        "bin_width" => round(h.bin_width, digits=6),
    )
end

"""
    ascii_histogram(h::HistogramData; width::Int=40) -> String

CLI 向け ASCII ヒストグラムを生成する。
依存ライブラリ不要で、ターミナルに直接表示できる。
"""
function ascii_histogram(h::HistogramData; width::Int=40)::String
    max_count = maximum(h.counts)
    lines     = String[]
    push!(lines, "  ヒストグラム（各 ■ ≈ $(round(max_count/width, digits=1)) 件）")
    push!(lines, "  " * "-"^(width+18))

    for i in 1:length(h.counts)
        bar_len = max_count > 0 ? round(Int, h.counts[i] / max_count * width) : 0
        lo  = round(h.edges[i],   digits=2)
        hi  = round(h.edges[i+1], digits=2)
        bar = "■" ^ bar_len
        pct = round(h.freqs[i] * 100, digits=1)
        push!(lines, @sprintf("  [%8.2f - %8.2f] %s %5.1f%%", lo, hi, bar, pct))
    end

    return join(lines, "\n")
end

# Printf は標準ライブラリ（using が必要）
using Printf
