# ============================================================
# app/web/server.jl
# Web アプリ版 — HTTP.jl ベースの JSON API サーバー
#
# 【設計方針】
#   - HTTP.jl を使ったシンプルな REST API
#   - フロントエンドは public/index.html（純粋な HTML/JS）
#   - Julia は計算のみ担当、描画は Chart.js（ブラウザ側）
#   - 共通コア (core/) を再利用
#
# 【起動方法】
#   cd app/web
#   julia --project=. -e 'using Pkg; Pkg.instantiate()'
#   julia --project=. server.jl
#   → http://localhost:8080 を開く
#
# 【API エンドポイント】
#   GET  /                           → public/index.html を返す
#   GET  /health                     → {"status":"ok"}
#   POST /api/simulate/dice          → ダイスシミュレーション
#   POST /api/simulate/normal        → 正規分布シミュレーション
#   POST /api/simulate/pi            → モンテカルロ π 推定
# ============================================================

using HTTP
using JSON3

# ── コアロジックの読み込み ──────────────────────────────────
const CORE_DIR = joinpath(@__DIR__, "..", "core")
include(joinpath(CORE_DIR, "Simulation.jl"))
include(joinpath(CORE_DIR, "Statistics.jl"))

# ────────────────────────────────────────────────────────────
# レスポンスヘルパー
# ────────────────────────────────────────────────────────────

"""JSON レスポンスを生成（CORS ヘッダー付き）"""
function json_response(data; status=200)
    body = JSON3.write(data)
    return HTTP.Response(
        status,
        [
            "Content-Type"                 => "application/json; charset=utf-8",
            "Access-Control-Allow-Origin"  => "*",   # 開発用（本番では絞る）
            "Access-Control-Allow-Methods" => "GET, POST, OPTIONS",
            "Access-Control-Allow-Headers" => "Content-Type",
        ],
        body
    )
end

"""エラーレスポンスを生成"""
function error_response(msg::String; status=400)
    return json_response(Dict("error" => msg); status=status)
end

"""静的ファイルを返す"""
function static_file_response(path::String)
    isfile(path) || return HTTP.Response(404, "Not Found")

    ext = splitext(path)[2]
    content_type = Dict(
        ".html" => "text/html; charset=utf-8",
        ".css"  => "text/css",
        ".js"   => "application/javascript",
        ".json" => "application/json",
        ".png"  => "image/png",
        ".ico"  => "image/x-icon",
    )
    ct = get(content_type, ext, "application/octet-stream")

    return HTTP.Response(200, ["Content-Type" => ct], read(path))
end

# ────────────────────────────────────────────────────────────
# リクエストパーサー
# ────────────────────────────────────────────────────────────

"""POST リクエストのボディを Dict として解析"""
function parse_body(req::HTTP.Request)::Dict
    body = String(req.body)
    isempty(body) && return Dict()
    return JSON3.read(body, Dict)
end

"""Dict から Int 値を安全に取得（デフォルト値付き）"""
function get_int(d::Dict, key::String, default::Int)::Int
    val = get(d, key, default)
    return Int(val)
end

"""Dict から Float64 値を安全に取得（デフォルト値付き）"""
function get_float(d::Dict, key::String, default::Float64)::Float64
    val = get(d, key, default)
    return Float64(val)
end

# ────────────────────────────────────────────────────────────
# API ハンドラー
# ────────────────────────────────────────────────────────────

"""
    handle_dice(req) -> HTTP.Response

POST /api/simulate/dice

リクエストボディ:
  { "faces": 6, "trials": 100000, "bins": 6 }

レスポンス:
  { "label": "...", "stats": {...}, "histogram": {...} }
"""
function handle_dice(req::HTTP.Request)
    params = try parse_body(req) catch; Dict() end

    faces  = clamp(get_int(params,   "faces",  6),      2,   1000)
    trials = clamp(get_int(params,   "trials", 100_000), 1, 5_000_000)
    bins   = clamp(get_int(params,   "bins",   faces),  2,    100)

    sim    = DiceSimulation(faces, trials)
    result = simulate(sim)
    stats  = compute_stats(result.data)
    hist   = compute_histogram(result.data; bins=bins)

    return json_response(Dict(
        "label"     => result.label,
        "stats"     => stats_to_dict(stats),
        "histogram" => histogram_to_dict(hist),
        "metadata"  => result.metadata,
    ))
end

"""
    handle_normal(req) -> HTTP.Response

POST /api/simulate/normal

リクエストボディ:
  { "mean": 170.0, "std": 6.0, "trials": 100000, "bins": 30 }
"""
function handle_normal(req::HTTP.Request)
    params = try parse_body(req) catch; Dict() end

    mean_v = get_float(params, "mean",   170.0)
    std_v  = max(get_float(params, "std", 6.0), 0.001)  # 0以下を防止
    trials = clamp(get_int(params, "trials", 100_000), 1, 5_000_000)
    bins   = clamp(get_int(params, "bins",   30),       2,   100)

    sim    = NormalSimulation(mean_v, std_v, trials)
    result = simulate(sim)
    stats  = compute_stats(result.data)
    hist   = compute_histogram(result.data; bins=bins)

    return json_response(Dict(
        "label"     => result.label,
        "stats"     => stats_to_dict(stats),
        "histogram" => histogram_to_dict(hist),
        "metadata"  => result.metadata,
    ))
end

"""
    handle_pi(req) -> HTTP.Response

POST /api/simulate/pi

リクエストボディ:
  { "trials": 1000000 }
"""
function handle_pi(req::HTTP.Request)
    params = try parse_body(req) catch; Dict() end

    trials = clamp(get_int(params, "trials", 1_000_000), 100, 10_000_000)

    sim    = MonteCarloPi(trials)
    result = simulate(sim)

    # 収束曲線のデータ（間引いて送信）
    n_points   = min(200, trials)
    step       = max(1, trials ÷ n_points)
    indices    = 1:step:trials
    convergence = [(i, result.data[i]) for i in indices]

    return json_response(Dict(
        "label"       => result.label,
        "pi_estimate" => result.metadata["pi_estimate"],
        "true_pi"     => Float64(π),
        "error"       => result.metadata["error"],
        "inside_count"=> result.metadata["inside_count"],
        "trials"      => trials,
        "convergence" => convergence,  # [(n, pi_estimate), ...]
    ))
end

"""
    handle_health(req) -> HTTP.Response

GET /health — ヘルスチェック
"""
function handle_health(req::HTTP.Request)
    return json_response(Dict(
        "status"     => "ok",
        "julia"      => string(VERSION),
        "timestamp"  => string(Dates.now()),
    ))
end

# ────────────────────────────────────────────────────────────
# ルーター
# ────────────────────────────────────────────────────────────

const PUBLIC_DIR = joinpath(@__DIR__, "public")

"""
    router(req) -> HTTP.Response

すべてのリクエストをここで受け取り、適切なハンドラーに振り分ける。
HTTP.jl では @router マクロも使えるが、
可読性のため手動ルーターで実装（初学者が追いやすい）。
"""
function router(req::HTTP.Request)
    method = req.method
    path   = HTTP.URI(req.target).path

    # CORS プリフライト（OPTIONS）への対応
    if method == "OPTIONS"
        return HTTP.Response(204, [
            "Access-Control-Allow-Origin"  => "*",
            "Access-Control-Allow-Methods" => "GET, POST, OPTIONS",
            "Access-Control-Allow-Headers" => "Content-Type",
        ])
    end

    # ルーティングテーブル
    # method == "POST" のみ必要な API には必ず "POST" チェックを行う
    if path == "/" || path == "/index.html"
        return static_file_response(joinpath(PUBLIC_DIR, "index.html"))

    elseif path == "/health"
        return handle_health(req)

    elseif path == "/api/simulate/dice" && method == "POST"
        return handle_dice(req)

    elseif path == "/api/simulate/normal" && method == "POST"
        return handle_normal(req)

    elseif path == "/api/simulate/pi" && method == "POST"
        return handle_pi(req)

    elseif startswith(path, "/")
        # その他の静的ファイル（存在すれば返す）
        file_path = joinpath(PUBLIC_DIR, lstrip(path, '/'))
        return static_file_response(file_path)

    else
        return HTTP.Response(404, "Not Found")
    end
end

# ────────────────────────────────────────────────────────────
# エラーハンドリングラッパー
# ────────────────────────────────────────────────────────────

"""
    safe_router(req) -> HTTP.Response

router をラップし、予期しない例外をキャッチして 500 エラーを返す。
本番環境ではスタックトレースを外部に露出させないことが重要。
"""
function safe_router(req::HTTP.Request)
    try
        return router(req)
    catch e
        @error "リクエスト処理中にエラーが発生しました" exception=(e, catch_backtrace())
        return error_response("Internal Server Error"; status=500)
    end
end

# ────────────────────────────────────────────────────────────
# サーバー起動
# ────────────────────────────────────────────────────────────

using Dates

const PORT = parse(Int, get(ENV, "PORT", "8080"))
const HOST = get(ENV, "HOST", "0.0.0.0")

function start_server()
    @info "Julia 統計シミュレーター Web サーバー起動中..."
    @info "Julia バージョン: $(VERSION)"
    @info "http://$(HOST == "0.0.0.0" ? "localhost" : HOST):$(PORT) でアクセス可能"
    @info "終了するには Ctrl+C を押してください"
    println()

    HTTP.serve(safe_router, HOST, PORT)
end

start_server()
