#!/bin/bash
# 初期セットアップスクリプト
# 使い方: bash setup.sh

set -e

echo "=== Threads自動投稿システム セットアップ ==="
echo ""

# stateディレクトリの初期化
echo "状態ファイルを初期化中..."
mkdir -p state logs
echo '{"posts": []}' > state/post-history.json
echo '{"posts": []}' > state/post-queue.json
echo '{"metrics": []}' > state/metrics.json
echo '{}' > state/analysis.json
echo '{}' > state/research-results.json

# accounts.jsonの作成
if [ ! -f config/accounts.json ]; then
    cp config/accounts.json.template config/accounts.json
    echo ""
    echo "config/accounts.json を作成しました。"
    echo "以下の値を記入してください："
    echo "  - threads_user_id"
    echo "  - access_token"
    echo "  - client_secret"
    echo "  - youtube_api_key"
    echo ""
    echo "  vi config/accounts.json"
else
    echo "config/accounts.json は既に存在します。スキップしました。"
fi

# 実行権限の付与
chmod +x run.sh agents/*.sh

echo ""
echo "セットアップ完了！"
echo ""
echo "次のステップ："
echo "  1. config/accounts.json にトークン等を記入"
echo "  2. bash run.sh で手動テスト実行"
echo "  3. bash agents/poster.sh ai_sidejob 0 で投稿テスト"
echo "  4. crontab -e でcronを設定"
