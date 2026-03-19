#!/bin/bash
# Threads自動投稿 — 日次実行スクリプト
# 使い方: bash run.sh [account_id]
# デフォルト: ai_sidejob

set -e

BASE_DIR="$(cd "$(dirname "$0")" && pwd)"
ACCOUNT_ID="${1:-ai_sidejob}"
LOG_FILE="$BASE_DIR/logs/$(date +%Y-%m-%d).log"

mkdir -p "$BASE_DIR/logs"

echo "========================================" >> "$LOG_FILE"
echo "[$(date)] 日次実行開始: $ACCOUNT_ID" >> "$LOG_FILE"
echo "========================================" >> "$LOG_FILE"

# --- KILL SWITCH チェック ---
if [ -f "$BASE_DIR/KILL_SWITCH" ]; then
    echo "[$(date)] KILL SWITCH が有効です。全処理をスキップします。" >> "$LOG_FILE"
    echo "KILL SWITCHが有効です。解除するには KILL_SWITCH ファイルを削除してください。"
    exit 0
fi

# --- アカウント設定チェック ---
ACCOUNT=$(jq -r ".accounts[] | select(.id == \"$ACCOUNT_ID\")" "$BASE_DIR/config/accounts.json")
if [ -z "$ACCOUNT" ] || [ "$ACCOUNT" = "null" ]; then
    echo "エラー: アカウント '$ACCOUNT_ID' が見つかりません"
    exit 1
fi

THREADS_USER_ID=$(echo "$ACCOUNT" | jq -r '.threads_user_id')
ACCESS_TOKEN=$(echo "$ACCOUNT" | jq -r '.access_token')
if [ -z "$THREADS_USER_ID" ] || [ -z "$ACCESS_TOKEN" ]; then
    echo "エラー: threads_user_id または access_token が未設定です"
    echo "config/accounts.json を編集してください"
    exit 1
fi

KNOWLEDGE_DIR=$(echo "$ACCOUNT" | jq -r '.knowledge_dir')

# --- 1. 監視エージェント（事前チェック）---
echo "[$(date)] Step 1: 監視エージェント（事前チェック）" >> "$LOG_FILE"
echo "Step 1/5: 監視エージェント..."
bash "$BASE_DIR/agents/supervisor.sh" 2>> "$LOG_FILE"

# --- 2. データ取得エージェント（前日のデータ取得）---
echo "[$(date)] Step 2: データ取得エージェント" >> "$LOG_FILE"
echo "Step 2/5: データ取得エージェント..."
bash "$BASE_DIR/agents/fetcher.sh" "$ACCOUNT_ID" 2>> "$LOG_FILE"

# --- 3. 分析エージェント ---
echo "[$(date)] Step 3: 分析エージェント" >> "$LOG_FILE"
echo "Step 3/5: 分析エージェント..."
claude -p "
$BASE_DIR/agents/analyst.md の指示に従い、以下のファイルを分析してフィードバックを生成してください。

- メトリクス: $BASE_DIR/state/metrics.json
- 投稿履歴: $BASE_DIR/state/post-history.json

結果は $BASE_DIR/state/analysis.json に保存してください。
データが空の場合は、デフォルトのフィードバック（全パターン均等に試す）を出力してください。
" --allowedTools "Read,Write" 2>> "$LOG_FILE"

# --- 4. ネタ収集エージェント ---
echo "[$(date)] Step 4: ネタ収集エージェント" >> "$LOG_FILE"
echo "Step 4/5: ネタ収集エージェント..."
bash "$BASE_DIR/agents/run-researcher.sh" "$ACCOUNT_ID" 2>> "$LOG_FILE"

# --- 5. 執筆エージェント（投稿生成）---
echo "[$(date)] Step 5: 執筆エージェント" >> "$LOG_FILE"
echo "Step 5/5: 執筆エージェント..."
claude -p "
$BASE_DIR/agents/writer.md の指示に従い、投稿を生成してください。

- ペルソナ: $BASE_DIR/$KNOWLEDGE_DIR/persona.md
- テーマツリー: $BASE_DIR/$KNOWLEDGE_DIR/topics.json
- 投稿パターン: $BASE_DIR/$KNOWLEDGE_DIR/patterns.json
- 1行目ストック: $BASE_DIR/$KNOWLEDGE_DIR/hooks.json
- NGワード: $BASE_DIR/$KNOWLEDGE_DIR/ng-words.txt
- リサーチ結果: $BASE_DIR/state/research-results.json
- 分析エージェントのフィードバック: $BASE_DIR/state/analysis.json
- 投稿履歴: $BASE_DIR/state/post-history.json

結果は $BASE_DIR/state/post-queue.json に保存してください。
10本の投稿を生成し、品質スコア7.0以上のもののみキューに入れてください。
" --allowedTools "Read,Write" 2>> "$LOG_FILE"

echo "" >> "$LOG_FILE"
echo "[$(date)] 日次実行完了" >> "$LOG_FILE"
echo ""
echo "日次実行完了。投稿キュー: $BASE_DIR/state/post-queue.json"
echo "投稿はcronにより各タイムスロットで自動実行されます。"
