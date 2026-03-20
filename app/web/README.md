# Web アプリ版 — HTTP.jl + Chart.js

> **特徴**: Julia が JSON API サーバーを担当し、フロントエンドはブラウザ上の HTML/JavaScript で描画する構成

---

## アーキテクチャ

```
ブラウザ (index.html + Chart.js)
        ↕ HTTP POST /api/simulate/...
Julia HTTP.jl サーバー (server.jl)
        ↓ include
app/core/Simulation.jl + Statistics.jl
```

---

## 必要な環境

- Julia 1.9 以上
- インターネット接続（Chart.js を CDN から読み込む）

---

## 起動手順

### 1. 依存パッケージのインストール

```bash
cd app/web
julia --project=. -e 'using Pkg; Pkg.instantiate()'
```

インストールされるパッケージ：
- `HTTP.jl` — HTTP サーバー・クライアント
- `JSON3.jl` — 高速 JSON シリアライゼーション

### 2. サーバー起動

```bash
julia --project=. server.jl
```

出力例：
```
[ Info: Julia 統計シミュレーター Web サーバー起動中...
[ Info: Julia バージョン: 1.10.0
[ Info: http://localhost:8080 でアクセス可能
[ Info: 終了するには Ctrl+C を押してください
```

### 3. ブラウザで確認

```
http://localhost:8080
```

---

## API 仕様

### `POST /api/simulate/dice`

```json
リクエスト:
{
  "faces":  6,
  "trials": 100000,
  "bins":   6
}

レスポンス:
{
  "label": "6面ダイス（100000回）",
  "stats": {
    "n": 100000, "mean": 3.4983, "std": 1.7076,
    "min": 1, "max": 6, "median": 3.5, ...
  },
  "histogram": {
    "labels": [1, 2, 3, 4, 5, 6],
    "counts": [16700, 16635, ...],
    "freqs":  [0.167, 0.166, ...]
  }
}
```

### `POST /api/simulate/normal`

```json
リクエスト:
{
  "mean":   170.0,
  "std":    6.0,
  "trials": 100000,
  "bins":   40
}
```

### `POST /api/simulate/pi`

```json
リクエスト:
{
  "trials": 1000000
}

レスポンス:
{
  "pi_estimate": 3.14159265,
  "true_pi":     3.14159265358979,
  "error":       0.00000001,
  "convergence": [[100, 3.16], [200, 3.14], ...]
}
```

### `GET /health`

```json
{ "status": "ok", "julia": "1.10.0", "timestamp": "2024-..." }
```

---

## デプロイに関する注意

### Vercel への直接デプロイは非対応

Vercel は Julia ランタイムを公式サポートしていません。

### 推奨デプロイ先

| プラットフォーム | 方法 | 難易度 |
|---|---|---|
| **Fly.io** | Dockerfile を使う | ★★☆ |
| **Render.com** | Docker コンテナ | ★★☆ |
| **Railway** | Docker ベース | ★★☆ |
| AWS ECS | Docker + Task 定義 | ★★★ |

### Dockerfile（例）

```dockerfile
FROM julia:1.10

WORKDIR /app
COPY app/core/ ./core/
COPY app/web/ ./

# 依存パッケージをプリコンパイル
RUN julia --project=. -e 'using Pkg; Pkg.instantiate(); Pkg.precompile()'

ENV PORT=8080
EXPOSE 8080

CMD ["julia", "--project=.", "server.jl"]
```

---

## ファイル構成

```
app/web/
├── server.jl         ← Julia HTTP サーバー（このファイルを実行）
├── Project.toml      ← パッケージ依存定義
├── public/
│   └── index.html    ← フロントエンド（HTML + JavaScript + Chart.js）
└── README.md         ← このファイル

（依存）
app/core/
├── Simulation.jl
└── Statistics.jl
```

---

## 開発時のヒント

### Julia の初回起動が遅い場合

Julia は JIT コンパイルのため、最初のリクエストだけ遅いことがあります。
`PackageCompiler.jl` でシステムイメージを作成すると改善できます：

```julia
using PackageCompiler
create_sysimage([:HTTP, :JSON3]; sysimage_path="sys.so", precompile_execution_file="server.jl")
```

起動時：
```bash
julia --sysimage=sys.so --project=. server.jl
```

### ポート変更

環境変数 `PORT` で変更可能：

```bash
PORT=3000 julia --project=. server.jl
```
