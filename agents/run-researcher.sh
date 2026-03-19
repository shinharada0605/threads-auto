#!/bin/bash
# ネタ収集エージェント起動スクリプト
# 使い方: bash agents/run-researcher.sh <account_id>

set -e

BASE_DIR="$(cd "$(dirname "$0")/.." && pwd)"
ACCOUNT_ID=$1
LOG_FILE="$BASE_DIR/logs/$(date +%Y-%m-%d).log"

ACCOUNT=$(jq -r ".accounts[] | select(.id == \"$ACCOUNT_ID\")" "$BASE_DIR/config/accounts.json")
KNOWLEDGE_DIR=$(echo "$ACCOUNT" | jq -r '.knowledge_dir')

echo "[$(date)] ネタ収集エージェント開始: $ACCOUNT_ID" >> "$LOG_FILE"

claude -p "
以下のファイルを読み込んで、ネタ収集エージェントとしてリサーチを実行してください。

指示書: $BASE_DIR/agents/researcher.md
テーマツリー: $BASE_DIR/$KNOWLEDGE_DIR/topics.json
投稿履歴: $BASE_DIR/state/post-history.json
ペルソナ: $BASE_DIR/$KNOWLEDGE_DIR/persona.md
アカウント設定: $BASE_DIR/config/accounts.json（youtube_api_keyを使用）

結果は $BASE_DIR/state/research-results.json に保存してください。
" --allowedTools "Read,Write,Bash" 2>> "$LOG_FILE"

echo "[$(date)] ネタ収集エージェント完了" >> "$LOG_FILE"
