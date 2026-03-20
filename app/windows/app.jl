# ============================================================
# app/windows/app.jl
# Windows GUI 版 — Gtk.jl ベースのデスクトップアプリ
#
# 【設計方針】
#   - Gtk.jl（GTK+ バインディング）でクロスプラットフォーム GUI
#   - Windows / macOS / Linux すべてで動作
#   - 共通コア (core/) を再利用
#   - シンプルな MVC 的分離（ウィジェット定義 / イベント / 描画）
#
# 【起動方法】
#   cd app/windows
#   julia --project=. -e 'using Pkg; Pkg.instantiate()'
#   julia --project=. app.jl
#
# 【Windows での注意】
#   GTK+ ランタイムが必要です。
#   julia> ] add Gtk  を実行すると自動でインストールされます。
#
# 【代替案（Julia 単体で GUI が難しい場合）】
#   → app/windows/README.md を参照
# ============================================================

using Gtk
using Printf

# ── コアロジックの読み込み ──────────────────────────────────
const CORE_DIR = joinpath(@__DIR__, "..", "core")
include(joinpath(CORE_DIR, "Simulation.jl"))
include(joinpath(CORE_DIR, "Statistics.jl"))

# ────────────────────────────────────────────────────────────
# UI 構成定数
# ────────────────────────────────────────────────────────────
const APP_TITLE  = "Julia 統計シミュレーター"
const APP_WIDTH  = 800
const APP_HEIGHT = 600
const MARGIN     = 12

# ────────────────────────────────────────────────────────────
# アプリケーション状態（mutable struct で可変状態を管理）
# ────────────────────────────────────────────────────────────

"""
    AppState

アプリ全体の可変状態を保持する。
GUI アプリでは副作用が避けられないため、
状態を一か所にまとめることで追跡しやすくする。
"""
mutable struct AppState
    current_tab::Symbol       # :dice | :normal | :pi
    last_result               # SimulationResult or nothing
    last_stats                # SummaryStats or nothing
    is_running::Bool          # シミュレーション実行中フラグ

    AppState() = new(:dice, nothing, nothing, false)
end

const state = AppState()

# ────────────────────────────────────────────────────────────
# ウィジェット構築ヘルパー
# ────────────────────────────────────────────────────────────

"""ラベル付きスピンボタン（数値入力）を作成"""
function labeled_spin(label_text, min_val, max_val, default_val, step=1.0)
    lbl  = GtkLabel(label_text)
    adj  = GtkAdjustment(default_val, min_val, max_val, step, step*10, 0)
    spin = GtkSpinButton(adj, step, 0)
    set_gtk_property!(spin, :value, default_val)
    box  = GtkBox(:h)
    set_gtk_property!(box, :spacing, 8)
    push!(box, lbl)
    push!(box, spin)
    set_gtk_property!(lbl, :width_request, 120)
    return box, spin
end

"""セクションタイトルラベルを作成"""
function section_label(text)
    lbl = GtkLabel("<b>$text</b>")
    set_gtk_property!(lbl, :use_markup, true)
    set_gtk_property!(lbl, :xalign, 0.0)
    return lbl
end

# ────────────────────────────────────────────────────────────
# 結果テキスト生成
# ────────────────────────────────────────────────────────────

"""
    format_result_text(result, stats) -> String

シミュレーション結果を表示用テキストに変換する。
"""
function format_result_text(result::SimulationResult, stats::SummaryStats)::String
    lines = String[]

    push!(lines, "=" ^ 52)
    push!(lines, "  " * result.label)
    push!(lines, "=" ^ 52)
    push!(lines, "")

    meta = result.metadata
    if meta["type"] == "pi"
        push!(lines, @sprintf("  推定 π     = %.8f", meta["pi_estimate"]))
        push!(lines, @sprintf("  真の π     = %.8f", Float64(π)))
        push!(lines, @sprintf("  誤差        = %.2e", meta["error"]))
        push!(lines, @sprintf("  精度        = %.6f%%", meta["error"]/π * 100))
        push!(lines, "")
        push!(lines, "  【収束過程（サンプリング）】")
        data = result.data
        n    = length(data)
        for milestone in [100, 1_000, 10_000, 100_000, min(1_000_000, n)]
            milestone <= n || continue
            push!(lines, @sprintf("  %8d 点: π ≈ %.6f", milestone, data[milestone]))
        end
    else
        push!(lines, "  【統計量】")
        push!(lines, format_stats(stats))
        push!(lines, "")
    end

    push!(lines, "=" ^ 52)
    return join(lines, "\n")
end

"""
    format_ascii_hist(result, stats) -> String

ASCII ヒストグラムを生成する（ダイス・正規分布用）。
"""
function format_ascii_hist(result::SimulationResult)::String
    meta = result.metadata
    if meta["type"] == "dice"
        faces  = meta["faces"]
        trials = meta["trials"]
        hist   = compute_histogram(result.data; bins=faces)
        lines  = ["  【目の出方】", ""]
        for i in 1:faces
            pct = round(hist.freqs[i] * 100, digits=2)
            bar = "█" ^ round(Int, hist.freqs[i] * 150)
            push!(lines, @sprintf("  %2d: %6d回 (%5.2f%%) %s", i, hist.counts[i], pct, bar))
        end
        return join(lines, "\n")
    elseif meta["type"] == "normal"
        hist = compute_histogram(result.data; bins=25)
        return ascii_histogram(hist, width=30)
    else
        return ""
    end
end

# ────────────────────────────────────────────────────────────
# メインウィンドウ構築
# ────────────────────────────────────────────────────────────

function build_ui()
    # ── メインウィンドウ ──
    win = GtkWindow(APP_TITLE, APP_WIDTH, APP_HEIGHT)
    set_gtk_property!(win, :resizable, true)

    # メインの縦レイアウト
    main_vbox = GtkBox(:v)
    set_gtk_property!(main_vbox, :spacing, MARGIN)
    set_gtk_property!(main_vbox, :margin, MARGIN)
    push!(win, main_vbox)

    # ── タイトル ──
    title_lbl = GtkLabel("<span size='large' weight='bold'>⚡ Julia 統計シミュレーター</span>")
    set_gtk_property!(title_lbl, :use_markup, true)
    set_gtk_property!(title_lbl, :xalign, 0.0)
    push!(main_vbox, title_lbl)

    subtitle_lbl = GtkLabel("Julia の高速数値計算を体験しよう — ダイス / 正規分布 / π 推定")
    set_gtk_property!(subtitle_lbl, :xalign, 0.0)
    push!(main_vbox, subtitle_lbl)

    # ── ノートブック（タブ） ──
    notebook = GtkNotebook()
    push!(main_vbox, notebook)
    set_gtk_property!(notebook, :expand, true)

    # ── 結果テキストエリア（共通） ──
    result_view    = GtkTextView()
    result_scroll  = GtkScrolledWindow()
    set_gtk_property!(result_view,   :editable,     false)
    set_gtk_property!(result_view,   :monospace,    true)
    set_gtk_property!(result_view,   :wrap_mode,    0)  # GTK_WRAP_NONE
    set_gtk_property!(result_scroll, :min_content_height, 240)
    push!(result_scroll, result_view)

    # ────────────────────────────────────────────────────────
    # タブ 1: ダイスシミュレーション
    # ────────────────────────────────────────────────────────
    dice_page = GtkBox(:v)
    set_gtk_property!(dice_page, :spacing, MARGIN)
    set_gtk_property!(dice_page, :margin, MARGIN)

    push!(dice_page, section_label("ダイスシミュレーション設定"))

    dice_faces_row,  dice_faces_spin  = labeled_spin("面数:", 2, 100, 6, 1.0)
    dice_trials_row, dice_trials_spin = labeled_spin("試行回数:", 1000, 5_000_000, 100_000, 1000.0)
    push!(dice_page, dice_faces_row)
    push!(dice_page, dice_trials_row)

    dice_run_btn = GtkButton("▶  ダイスシミュレーション実行")
    push!(dice_page, dice_run_btn)

    push!(notebook, dice_page)
    set_gtk_property!(notebook, :tab_label_text, dice_page, "🎲 ダイス")

    # ────────────────────────────────────────────────────────
    # タブ 2: 正規分布
    # ────────────────────────────────────────────────────────
    normal_page = GtkBox(:v)
    set_gtk_property!(normal_page, :spacing, MARGIN)
    set_gtk_property!(normal_page, :margin, MARGIN)

    push!(normal_page, section_label("正規分布シミュレーション設定"))

    normal_mean_row,   normal_mean_spin   = labeled_spin("平均 (μ):", -10000, 10000, 170.0, 1.0)
    normal_std_row,    normal_std_spin    = labeled_spin("標準偏差 (σ):", 0.01, 1000, 6.0, 0.5)
    normal_trials_row, normal_trials_spin = labeled_spin("サンプル数:", 1000, 5_000_000, 100_000, 1000.0)

    push!(normal_page, normal_mean_row)
    push!(normal_page, normal_std_row)
    push!(normal_page, normal_trials_row)

    hint_lbl = GtkLabel("ヒント: 平均170, SD6 = 日本人男性身長分布のモデル")
    set_gtk_property!(hint_lbl, :xalign, 0.0)
    push!(normal_page, hint_lbl)

    normal_run_btn = GtkButton("▶  正規分布シミュレーション実行")
    push!(normal_page, normal_run_btn)

    push!(notebook, normal_page)
    set_gtk_property!(notebook, :tab_label_text, normal_page, "📊 正規分布")

    # ────────────────────────────────────────────────────────
    # タブ 3: π 推定
    # ────────────────────────────────────────────────────────
    pi_page = GtkBox(:v)
    set_gtk_property!(pi_page, :spacing, MARGIN)
    set_gtk_property!(pi_page, :margin, MARGIN)

    push!(pi_page, section_label("モンテカルロ法 π 推定"))

    pi_desc = GtkLabel(
        "正方形の中にランダムに点を打ち、\n" *
        "円の内側に入った点の割合 × 4 ≈ π\n\n" *
        "点が多いほど精度が上がります！"
    )
    set_gtk_property!(pi_desc, :xalign, 0.0)
    push!(pi_page, pi_desc)

    pi_trials_row, pi_trials_spin = labeled_spin("点の数:", 1000, 10_000_000, 1_000_000, 10000.0)
    push!(pi_page, pi_trials_row)

    pi_run_btn = GtkButton("▶  π を推定する")
    push!(pi_page, pi_run_btn)

    push!(notebook, pi_page)
    set_gtk_property!(notebook, :tab_label_text, pi_page, "🔵 π 推定")

    # ────────────────────────────────────────────────────────
    # 結果表示エリア（すべてのタブで共通）
    # ────────────────────────────────────────────────────────
    push!(main_vbox, GtkLabel(""))  # スペーサー
    result_label = section_label("シミュレーション結果")
    push!(main_vbox, result_label)
    push!(main_vbox, result_scroll)

    # ステータスバー
    statusbar = GtkStatusbar()
    push!(main_vbox, statusbar)
    ctx_id = Gtk.context_id(statusbar, "main")

    # ────────────────────────────────────────────────────────
    # イベントハンドラー
    # ────────────────────────────────────────────────────────

    """テキストビューに文字列を設定するヘルパー"""
    function set_result_text(text::String)
        buf = Gtk.GtkTextBuffer(result_view)
        Gtk.set_text(buf, text)
    end

    """ステータスバーにメッセージを表示"""
    function set_status(msg::String)
        Gtk.push!(statusbar, ctx_id, msg)
    end

    # ── ダイス実行 ──
    signal_connect(dice_run_btn, "clicked") do widget
        state.is_running && return

        faces  = round(Int, get_gtk_property(dice_faces_spin,  :value, Float64))
        trials = round(Int, get_gtk_property(dice_trials_spin, :value, Float64))

        set_status("ダイスシミュレーション実行中... ($faces 面 × $trials 回)")
        state.is_running = true

        # @async で UI をブロックしないように実行
        @async begin
            elapsed = @elapsed begin
                sim    = DiceSimulation(faces, trials)
                result = simulate(sim)
                stats  = compute_stats(result.data)
                ascii  = format_ascii_hist(result)
                text   = format_result_text(result, stats) * "\n\n" * ascii
            end

            # Gtk のスレッドセーフ更新
            Gtk.@sigatom begin
                set_result_text(text)
                set_status(@sprintf("✓ 完了 (%.1f ms | %d 回)", elapsed*1000, trials))
                state.is_running = false
            end
        end
    end

    # ── 正規分布実行 ──
    signal_connect(normal_run_btn, "clicked") do widget
        state.is_running && return

        mean_v = get_gtk_property(normal_mean_spin,   :value, Float64)
        std_v  = get_gtk_property(normal_std_spin,    :value, Float64)
        trials = round(Int, get_gtk_property(normal_trials_spin, :value, Float64))

        set_status("正規分布シミュレーション実行中... N($mean_v, $(std_v)²) × $trials")
        state.is_running = true

        @async begin
            elapsed = @elapsed begin
                sim    = NormalSimulation(mean_v, std_v, trials)
                result = simulate(sim)
                stats  = compute_stats(result.data)
                ascii  = format_ascii_hist(result)
                text   = format_result_text(result, stats) * "\n\n" * ascii
            end

            Gtk.@sigatom begin
                set_result_text(text)
                set_status(@sprintf("✓ 完了 (%.1f ms | %d サンプル)", elapsed*1000, trials))
                state.is_running = false
            end
        end
    end

    # ── π 推定実行 ──
    signal_connect(pi_run_btn, "clicked") do widget
        state.is_running && return

        trials = round(Int, get_gtk_property(pi_trials_spin, :value, Float64))

        set_status("π を推定中... ($trials 点)")
        state.is_running = true

        @async begin
            elapsed = @elapsed begin
                sim    = MonteCarloPi(trials)
                result = simulate(sim)
                stats  = compute_stats(result.data)  # 収束曲線の統計
                text   = format_result_text(result, stats)
            end

            Gtk.@sigatom begin
                set_result_text(text)
                pi_est = result.metadata["pi_estimate"]
                set_status(@sprintf("✓ 完了 (%.1f ms) | 推定 π = %.8f", elapsed*1000, pi_est))
                state.is_running = false
            end
        end
    end

    # ── ウィンドウ閉じるイベント ──
    signal_connect(win, "destroy") do widget
        Gtk.gtk_quit()
    end

    return win
end

# ────────────────────────────────────────────────────────────
# アプリ起動
# ────────────────────────────────────────────────────────────

function main()
    @info "Julia 統計シミュレーター GUI 版を起動中..."
    @info "Julia バージョン: $(VERSION)"

    win = build_ui()
    showall(win)

    @info "GUI ウィンドウを開きました"
    Gtk.gtk_main()
end

if abspath(PROGRAM_FILE) == @__FILE__
    main()
end
