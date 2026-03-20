# ============================================================
# app/vanilla/main.jl
# バニラ版 — Julia 単体 CLI シミュレーター
#
# 【特徴】
#   - 追加パッケージ最小限（Statistics のみ、標準ライブラリ）
#   - ターミナルに ASCII ヒストグラムを表示
#   - 共通ドメインロジック (core/) を再利用
#   - インタラクティブ選択メニュー付き
#
# 【起動方法】
#   cd app/vanilla
#   julia --project=. -e 'using Pkg; Pkg.instantiate()'
#   julia --project=. main.jl
#
# 【引数付き起動】
#   julia --project=. main.jl --demo   # デモモード（選択なし）
# ============================================================

# ── コアロジックの読み込み ──────────────────────────────────
# include は Python の import に近い（ファイルをその場に展開）
const CORE_DIR = joinpath(@__DIR__, "..", "core")
include(joinpath(CORE_DIR, "Simulation.jl"))
include(joinpath(CORE_DIR, "Statistics.jl"))

using Printf
using Dates

# ────────────────────────────────────────────────────────────
# 表示ユーティリティ
# ────────────────────────────────────────────────────────────

"""ターミナル幅に合わせた区切り線を表示"""
separator(char='─', n=60) = println(char ^ n)

"""カラー付きタイトル表示（ANSI エスケープコード）"""
function print_title(title::String)
    println("\033[1;34m" * "  ╔══ $title ══╗" * "\033[0m")
end

"""成功メッセージ（緑色）"""
print_success(msg) = println("\033[32m✓ $msg\033[0m")

"""エラーメッセージ（赤色）"""
print_error(msg)   = println("\033[31m✗ $msg\033[0m")

# ────────────────────────────────────────────────────────────
# ベンチマーク計測ユーティリティ
# ────────────────────────────────────────────────────────────

"""
    timed_simulate(sim) -> (result, elapsed_ms)

シミュレーションを実行し、経過時間も返す。
`@elapsed` マクロは実行時間を秒単位で返す Julia の組み込みマクロ。
"""
function timed_simulate(sim::AbstractSimulation)
    elapsed = @elapsed result = simulate(sim)
    return result, elapsed * 1000  # ミリ秒に変換
end

# ────────────────────────────────────────────────────────────
# 各シミュレーションの実行・表示
# ────────────────────────────────────────────────────────────

"""
    run_dice_demo()

ダイスシミュレーションのデモを実行・表示する。
"""
function run_dice_demo(; faces=6, trials=100_000, bins=faces)
    println()
    print_title("ダイスシミュレーション")
    println()
    println("  設定: $(faces)面ダイス × $(trials)回")
    println()

    sim = DiceSimulation(faces, trials)
    result, elapsed = timed_simulate(sim)

    # 結果の表示
    println(describe(result))
    println()

    # 統計量
    stats = compute_stats(result.data)
    println("【統計量】")
    println(format_stats(stats))
    println()

    # ヒストグラム（ダイスは整数値なのでビン数=面数が自然）
    hist = compute_histogram(result.data; bins=faces)
    println("【目の出方】")
    for i in 1:length(hist.counts)
        pct = round(hist.freqs[i] * 100, digits=2)
        bar = "█" ^ round(Int, hist.freqs[i] * 200)
        @printf("  %2d の目: %6d 回 (%5.2f%%) %s\n",
                i, hist.counts[i], pct, bar)
    end
    println()
    @printf("  ⏱  計算時間: %.2f ms（$(trials) 試行）\n", elapsed)
    print_success("完了")
end

"""
    run_normal_demo()

正規分布シミュレーションのデモを実行・表示する。
"""
function run_normal_demo(; mean=170.0, std=6.0, trials=100_000, bins=30)
    println()
    print_title("正規分布シミュレーション")
    println()
    println("  設定: 平均 $(mean), 標準偏差 $(std), サンプル数 $(trials)")
    println("  例: 日本人男性の身長分布（平均170cm, SD6cm）")
    println()

    sim = NormalSimulation(mean, std, trials)
    result, elapsed = timed_simulate(sim)

    println(describe(result))
    println()

    stats = compute_stats(result.data)
    println("【統計量】")
    println(format_stats(stats))
    println()

    # ASCII ヒストグラムで分布の形を可視化
    hist = compute_histogram(result.data; bins=bins)
    println("【分布の形（ASCII ヒストグラム）】")
    println(ascii_histogram(hist, width=35))
    println()

    # 68-95-99.7 ルールの確認
    println("【正規分布の 68-95-99.7 ルール確認】")
    within_1σ = count(x -> abs(x - mean) <= std,     result.data) / trials * 100
    within_2σ = count(x -> abs(x - mean) <= 2*std,   result.data) / trials * 100
    within_3σ = count(x -> abs(x - mean) <= 3*std,   result.data) / trials * 100
    @printf("  μ±1σ 内: %5.2f%% （理論値: 68.27%%）\n", within_1σ)
    @printf("  μ±2σ 内: %5.2f%% （理論値: 95.45%%）\n", within_2σ)
    @printf("  μ±3σ 内: %5.2f%% （理論値: 99.73%%）\n", within_3σ)
    println()

    @printf("  ⏱  計算時間: %.2f ms（$(trials) サンプル）\n", elapsed)
    print_success("完了")
end

"""
    run_pi_demo()

モンテカルロ π 推定のデモを実行・表示する。
"""
function run_pi_demo(; trials=1_000_000)
    println()
    print_title("モンテカルロ法による π 推定")
    println()
    println("  原理: 正方形にランダムに点を打ち、円の中に入った割合から π を推定")
    println("  点数: $(trials)")
    println()

    sim = MonteCarloPi(trials)
    result, elapsed = timed_simulate(sim)

    pi_est = result.metadata["pi_estimate"]
    error  = result.metadata["error"]

    @printf("  推定 π = %.8f\n",   pi_est)
    @printf("  真の π = %.8f\n",   Float64(π))
    @printf("  誤差   = %.8f\n",   error)
    @printf("  精度   = %.4f%%\n", error/π * 100)
    println()

    # 推定値の収束過程を表示（サンプリング）
    println("【推定値の収束過程】")
    milestones = [100, 1_000, 10_000, 100_000, trials]
    filter!(x -> x <= trials, milestones)
    unique!(milestones)

    for n in milestones
        pi_at_n = result.data[n]
        err_at_n = abs(pi_at_n - π)
        @printf("  %8d 点時点: π ≈ %.6f  (誤差 %.6f)\n", n, pi_at_n, err_at_n)
    end
    println()

    @printf("  ⏱  計算時間: %.2f ms（$(trials) 点）\n", elapsed)
    print_success("完了")
end

# ────────────────────────────────────────────────────────────
# ベンチマーク: Julia の速さを体感
# ────────────────────────────────────────────────────────────

"""
    run_benchmark()

試行回数を変えながら Julia の計算速度をベンチマーク表示する。
"""
function run_benchmark()
    println()
    print_title("Julia スピードベンチマーク")
    println()
    println("  ダイスシミュレーションの試行回数 vs 計算時間")
    println()
    @printf("  %-15s  %12s  %15s\n", "試行回数", "計算時間(ms)", "1回あたり(ns)")
    println("  " * "─"^50)

    for n in [1_000, 10_000, 100_000, 1_000_000, 10_000_000]
        sim = DiceSimulation(6, n)
        elapsed_ms = @elapsed(simulate(sim)) * 1000
        per_trial_ns = elapsed_ms * 1e6 / n  # 1回あたりナノ秒

        @printf("  %-15s  %12.3f  %15.2f\n",
                format_number(n), elapsed_ms, per_trial_ns)
    end

    println()
    println("  → 1000万回でも数十ミリ秒！Julia の数値計算速度を体感してください。")
    println()
end

"""整数を読みやすい形式にフォーマット（例: 1_000_000 → 1,000,000）"""
function format_number(n::Int)::String
    s = string(n)
    # 3桁ごとにカンマを挿入
    result = ""
    for (i, c) in enumerate(reverse(s))
        i > 1 && (i-1) % 3 == 0 && (result = "," * result)
        result = c * result
    end
    return result
end

# ────────────────────────────────────────────────────────────
# メインメニュー
# ────────────────────────────────────────────────────────────

function print_menu()
    separator('═')
    println()
    print_title("Julia モンテカルロ 統計シミュレーター")
    println()
    println("  Julia の高速数値計算を体験しよう！")
    println()
    println("  ┌───────────────────────────────────────────┐")
    println("  │  1. ダイスシミュレーション（$(100_000) 回）  │")
    println("  │  2. 正規分布シミュレーション              │")
    println("  │  3. モンテカルロ π 推定（$(1_000_000) 点）   │")
    println("  │  4. スピードベンチマーク                  │")
    println("  │  5. 全デモを順番に実行                    │")
    println("  │  0. 終了                                  │")
    println("  └───────────────────────────────────────────┘")
    println()
    print("  番号を入力してください → ")
end

function run_all_demos()
    run_dice_demo()
    separator()
    run_normal_demo()
    separator()
    run_pi_demo()
    separator()
    run_benchmark()
end

"""
    main()

CLI エントリーポイント。引数に応じてデモモードかメニューモードで起動。
"""
function main()
    # --demo フラグが渡された場合は全デモを自動実行
    if "--demo" in ARGS
        println("\n🎯 デモモードで全シミュレーションを実行します...\n")
        run_all_demos()
        return
    end

    # インタラクティブメニューモード
    separator('═')
    while true
        print_menu()

        choice = try
            line = readline()
            strip(line)
        catch
            break
        end

        separator()

        if choice == "1"
            run_dice_demo()
        elseif choice == "2"
            run_normal_demo()
        elseif choice == "3"
            run_pi_demo()
        elseif choice == "4"
            run_benchmark()
        elseif choice == "5"
            run_all_demos()
        elseif choice == "0"
            println("\n  終了します。Julia を楽しんでいただけましたか？ 👋\n")
            break
        else
            print_error("無効な選択です。0〜5 の番号を入力してください。")
        end

        separator('═')
    end
end

# Julia スクリプトのエントリーポイント規約
# @__FILE__ == PROGRAM_FILE のとき「直接実行された」ことを判定
if abspath(PROGRAM_FILE) == @__FILE__
    main()
end
