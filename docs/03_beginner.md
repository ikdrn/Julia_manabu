# Julia ガイド — 初学者向け

> **前提**: 何らかのプログラミング経験あり（Python / JavaScript / Ruby など）
> **目標**: Julia の基本文法を理解し、サンプルコードを読んで自分で変更できるようになる

---

## Julia の基本文法（Python との比較）

### 変数と型

```julia
# Julia は型を書かなくても動く（動的型付け）
x = 42          # Int64 と推論される
y = 3.14        # Float64
s = "こんにちは"  # String

# 型を明示することもできる（パフォーマンス最適化に効く）
z::Float64 = 100.0

# Python との比較
# Python: x = 42    （全く同じ）
# Julia:  x = 42    （全く同じ！）
```

### 関数の定義

```julia
# 基本的な書き方
function greet(name::String)
    return "こんにちは、$(name)さん！"
end

# 1行スタイル（シンプルな関数はこれが多い）
greet(name) = "こんにちは、$(name)さん！"

# 呼び出し
println(greet("Julia"))  # → こんにちは、Juliaさん！
```

### ループと条件分岐

```julia
# for ループ
for i in 1:5
    println(i)
end

# while ループ
count = 0
while count < 3
    count += 1
    println("count = $count")
end

# if 文
x = 10
if x > 5
    println("大きい")
elseif x == 5
    println("ちょうど5")
else
    println("小さい")
end
```

### 配列とブロードキャスト

```julia
# 配列の作成
numbers = [1, 2, 3, 4, 5]

# ブロードキャスト（. をつけると全要素に適用）
doubled = numbers .* 2      # [2, 4, 6, 8, 10]
squares = numbers .^ 2      # [1, 4, 9, 16, 25]

# Python との比較
# Python:  [x * 2 for x in numbers]  または  numpy array
# Julia:   numbers .* 2              （ドット構文で直感的！）
```

---

## Julia の重要概念：多重ディスパッチ

これが Julia 最大の特徴です。**関数は同じ名前でも、引数の型によって違う実装が呼ばれます**。

```julia
# 「面積を計算する」という操作を、形ごとに実装
struct Circle
    radius::Float64
end

struct Rectangle
    width::Float64
    height::Float64
end

# 同じ関数名 `area` を型ごとに定義
area(c::Circle)    = π * c.radius^2
area(r::Rectangle) = r.width * r.height

# 呼び出すと Julia が自動的に正しい実装を選ぶ
c = Circle(5.0)
r = Rectangle(3.0, 4.0)

println(area(c))  # → 78.53...（円の面積）
println(area(r))  # → 12.0（四角形の面積）
```

**なぜこれが便利なのか？**

- 新しい形（Triangle など）を追加したいとき、既存のコードを変えずに `area(t::Triangle) = ...` を追加するだけ
- Python の `if isinstance(...)` による型チェックが不要になる
- ライブラリを拡張するときに、ライブラリのコードを書き換えずに拡張できる（**オープン拡張**）

---

## サンプルコードの読み方

### app/core/Simulation.jl の構造

```julia
# ① 型（データ構造）の定義
struct DiceSimulation
    faces::Int      # ダイスの面数
    trials::Int     # 試行回数
end

# ② 関数の定義（多重ディスパッチを活用）
function simulate(sim::DiceSimulation)
    # rand(1:sim.faces, sim.trials) は
    # 「1 から sim.faces の整数を sim.trials 個生成」
    results = rand(1:sim.faces, sim.trials)
    return results
end
```

**コードの読み方のコツ:**

1. `struct` → データの「型」を定義している
2. `function f(x::型名)` → その型専用の処理
3. `rand(...)` → 乱数生成（Julia 標準で超高速）
4. `[...]` → 配列リテラル

---

## 実際にコードを変えてみよう

### Step 1: バニラ版を動かす

```bash
cd app/vanilla
julia --project=. -e 'using Pkg; Pkg.instantiate()'
julia --project=. main.jl
```

### Step 2: ダイスの面数を変える

`app/vanilla/main.jl` の中の：

```julia
sim = DiceSimulation(faces=6, trials=100_000)
```

これを：

```julia
sim = DiceSimulation(faces=20, trials=1_000_000)
```

に変えてみましょう。20 面ダイスを 100 万回振った統計が出ます。

### Step 3: 新しいシミュレーションを追加してみよう

`app/core/Simulation.jl` に以下を追加：

```julia
# コイン投げシミュレーション（新しい型）
struct CoinFlip
    trials::Int
end

# simulate 関数の新しいメソッド（既存コードを変えずに追加！）
function simulate(sim::CoinFlip)
    # rand(Bool, n) は true/false をランダムに n 個生成
    results = rand(Bool, sim.trials)
    heads_count = count(results)
    tails_count = sim.trials - heads_count
    return (heads=heads_count, tails=tails_count,
            heads_ratio=heads_count/sim.trials)
end
```

---

## よく使うパッケージ

| パッケージ名 | 用途 | 他の言語での相当物 |
|---|---|---|
| `Statistics` | 平均・標準偏差など（標準ライブラリ） | Python: statistics |
| `Random` | 乱数生成（標準ライブラリ） | Python: random |
| `Plots` | グラフ描画 | Python: matplotlib |
| `HTTP` | HTTP サーバー・クライアント | Python: flask / requests |
| `JSON3` | JSON の解析・生成 | Python: json |
| `DataFrames` | 表形式データ操作 | Python: pandas |

---

## パッケージ管理の方法

Julia のパッケージ管理は `Pkg` で行います：

```julia
# REPL（対話環境）で ] を押すとパッケージモードに入る
# または次のように書く

using Pkg

Pkg.add("Plots")          # パッケージを追加
Pkg.instantiate()         # Project.toml に書かれた全パッケージをインストール
Pkg.status()              # インストール済みパッケージを確認
```

`Project.toml` は Python の `requirements.txt` に相当します。
`Manifest.toml` は正確なバージョン固定（Python の `pip freeze` 相当）です。

---

## Julia REPL（対話環境）の活用

```bash
julia  # REPL 起動
```

```julia
# 計算を試す
1 + 1        # → 2
sqrt(2)      # → 1.4142...
rand(5)      # → ランダムな数字が5つ

# ヘルプを見る（? を押してから関数名）
?rand

# パッケージモード（] を押す）
# add HTTP

# シェルモード（; を押す）
# ls
```

---

## よくあるハマりポイント

### 1. インデックスが 1 始まり

```julia
a = [10, 20, 30]
a[1]  # → 10（最初の要素）
a[0]  # → エラー！（Julia は 1 始まり）
```

Python や JavaScript の経験者は最初に戸惑います。

### 2. 文字列は ダブルクォートのみ

```julia
s1 = "Hello"   # OK
s2 = 'H'       # Char（文字1文字）型になる
s3 = 'Hello'   # エラー！（複数文字に ' は使えない）
```

### 3. 初回起動・コンパイルが遅い

Julia は JIT コンパイルのため、**最初に関数を呼ぶときだけ遅い**（プリコンパイル時間）。
2 回目以降は高速です。`PackageCompiler.jl` でシステムイメージを作るとこれを解消できます。

---

## 次のステップ

- `app/vanilla/main.jl` のコードをすべて読んで、理解できるか確認しましょう
- [Julia 公式ドキュメント](https://docs.julialang.org/en/v1/) で気になった部分を調べましょう
- エキスパート向けの設計解説は → [docs/04_expert.md](04_expert.md)
