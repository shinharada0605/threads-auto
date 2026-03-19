#!/bin/bash
# 監視エージェント — 異常検知・安全装置
# 使い方: bash agents/supervisor.sh

set -e

BASE_DIR="$(cd "$(dirname "$0")/.." && pwd)"
LOG_FILE="$BASE_DIR/logs/$(date +%Y-%m-%d).log"
SAFETY_CONFIG="$BASE_DIR/config/safety.json"
MAX_ERRORS=$(jq -r '.max_consecutive_errors' "$SAFETY_CONFIG")
MAX_POSTS=$(jq -r '.max_posts_per_day' "$SAFETY_CONFIG")

echo "[$(date)] 監視エージェント: チェック開始" >> "$LOG_FILE"

# --- チェック 1: KILL SWITCH ---
if [ -f "$BASE_DIR/KILL_SWITCH" ]; then
    echo "[$(date)] KILL SWITCH 有効。全投稿を停止中。" >> "$LOG_FILE"
    echo "KILL SWITCHが有効です。解除: rm $BASE_DIR/KILL_SWITCH"
    exit 1
fi

# --- チェック 2: 連続エラーチェック ---
QUEUE_FILE="$BASE_DIR/state/post-queue.json"
if [ -f "$QUEUE_FILE" ] && [ -s "$QUEUE_FILE" ]; then
    CONSECUTIVE_ERRORS=$(jq '[.posts[] | select(.status == "error")] | length' "$QUEUE_FILE" 2>/dev/null || echo "0")

    if [ "$CONSECUTIVE_ERRORS" -ge "$MAX_ERRORS" ]; then
        echo "[$(date)] 連続エラー${CONSECUTIVE_ERRORS}回検出。KILL SWITCHを有効化。" >> "$LOG_FILE"
        echo "連続エラー${CONSECUTIVE_ERRORS}回により自動停止 $(date)" > "$BASE_DIR/KILL_SWITCH"
        echo "連続エラー${CONSECUTIVE_ERRORS}回により緊急停止しました。"
        exit 1
    fi
fi

# --- チェック 3: 今日の投稿数チェック ---
HISTORY_FILE="$BASE_DIR/state/post-history.json"
TODAY=$(date +%Y-%m-%d)

if [ -f "$HISTORY_FILE" ] && [ -s "$HISTORY_FILE" ]; then
    TODAY_COUNT=$(jq --arg today "$TODAY" '[.posts[] | select(.posted_at != null and (.posted_at | startswith($today)))] | length' "$HISTORY_FILE" 2>/dev/null || echo "0")

    if [ "$TODAY_COUNT" -ge "$MAX_POSTS" ]; then
        echo "[$(date)] 1日の投稿上限（${MAX_POSTS}件）に到達。以降の投稿をスキップ。" >> "$LOG_FILE"
        echo "本日の投稿上限（${MAX_POSTS}件）に達しています。"
        exit 1
    fi
    echo "[$(date)] 本日の投稿数: ${TODAY_COUNT}/${MAX_POSTS}" >> "$LOG_FILE"
fi

echo "[$(date)] 監視エージェント: 異常なし" >> "$LOG_FILE"
