#!/bin/bash
# 投稿エージェント — Threads APIで投稿を実行
# 使い方: bash agents/poster.sh <account_id> <slot_index>

set -e

BASE_DIR="$(cd "$(dirname "$0")/.." && pwd)"
ACCOUNT_ID=$1
SLOT_INDEX=$2

# --- KILL SWITCH チェック ---
if [ -f "$BASE_DIR/KILL_SWITCH" ]; then
    echo "[$(date)] KILL SWITCH が有効です。投稿を中止します。"
    exit 0
fi

# --- 設定読み込み ---
ACCOUNT=$(jq -r ".accounts[] | select(.id == \"$ACCOUNT_ID\")" "$BASE_DIR/config/accounts.json")
THREADS_USER_ID=$(echo "$ACCOUNT" | jq -r '.threads_user_id')
ACCESS_TOKEN=$(echo "$ACCOUNT" | jq -r '.access_token')
QUEUE_FILE="$BASE_DIR/state/post-queue.json"
LOG_FILE="$BASE_DIR/logs/$(date +%Y-%m-%d).log"

if [ ! -f "$QUEUE_FILE" ]; then
    echo "[$(date)] キューファイルが存在しません" >> "$LOG_FILE"
    exit 0
fi

# --- 該当スロットの投稿を取得 ---
POST=$(jq -r ".posts[$SLOT_INDEX] // empty" "$QUEUE_FILE")

if [ -z "$POST" ]; then
    echo "[$(date)] スロット$SLOT_INDEX に投稿がありません" >> "$LOG_FILE"
    exit 0
fi

# 既に投稿済みならスキップ
STATUS=$(echo "$POST" | jq -r '.status // "pending"')
if [ "$STATUS" = "posted" ]; then
    echo "[$(date)] スロット$SLOT_INDEX は投稿済みです" >> "$LOG_FILE"
    exit 0
fi

POST_ID=$(echo "$POST" | jq -r '.id')
CONTENT=$(echo "$POST" | jq -r '.content')
POST_TYPE=$(echo "$POST" | jq -r '.post_type')
COMMENT_CONTENT=$(echo "$POST" | jq -r '.comment_content // empty')

echo "[$(date)] 投稿開始: $POST_ID (type: $POST_TYPE)" >> "$LOG_FILE"

# --- Step 1: メディアコンテナ作成 ---
CREATE_RESPONSE=$(curl -s -X POST "https://graph.threads.net/v1.0/$THREADS_USER_ID/threads" \
    --data-urlencode "text=$CONTENT" \
    -d "media_type=TEXT" \
    -d "access_token=$ACCESS_TOKEN")

CREATION_ID=$(echo "$CREATE_RESPONSE" | jq -r '.id // empty')

if [ -z "$CREATION_ID" ]; then
    ERROR=$(echo "$CREATE_RESPONSE" | jq -r '.error.message // "不明なエラー"')
    echo "[$(date)] エラー: $ERROR" >> "$LOG_FILE"
    jq --arg id "$POST_ID" --arg err "$ERROR" --arg ts "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
        '.posts |= map(if .id == $id then . + {"status": "error", "error": $err, "error_at": $ts} else . end)' \
        "$QUEUE_FILE" > "$QUEUE_FILE.tmp" && mv "$QUEUE_FILE.tmp" "$QUEUE_FILE"
    exit 1
fi

# --- Step 2: 公開（3秒待機） ---
sleep 3

PUBLISH_RESPONSE=$(curl -s -X POST "https://graph.threads.net/v1.0/$THREADS_USER_ID/threads_publish" \
    -d "creation_id=$CREATION_ID" \
    -d "access_token=$ACCESS_TOKEN")

THREADS_POST_ID=$(echo "$PUBLISH_RESPONSE" | jq -r '.id // empty')

if [ -z "$THREADS_POST_ID" ]; then
    ERROR=$(echo "$PUBLISH_RESPONSE" | jq -r '.error.message // "公開に失敗"')
    echo "[$(date)] 公開エラー: $ERROR" >> "$LOG_FILE"
    jq --arg id "$POST_ID" --arg err "$ERROR" --arg ts "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
        '.posts |= map(if .id == $id then . + {"status": "error", "error": $err, "error_at": $ts} else . end)' \
        "$QUEUE_FILE" > "$QUEUE_FILE.tmp" && mv "$QUEUE_FILE.tmp" "$QUEUE_FILE"
    exit 1
fi

echo "[$(date)] 投稿成功: $THREADS_POST_ID" >> "$LOG_FILE"

# --- Step 3: コメント投稿（comment_bait型 or affiliate型の場合） ---
if [ -n "$COMMENT_CONTENT" ]; then
    sleep 5

    COMMENT_CREATE=$(curl -s -X POST "https://graph.threads.net/v1.0/$THREADS_USER_ID/threads" \
        --data-urlencode "text=$COMMENT_CONTENT" \
        -d "media_type=TEXT" \
        -d "reply_to_id=$THREADS_POST_ID" \
        -d "access_token=$ACCESS_TOKEN")

    COMMENT_CREATION_ID=$(echo "$COMMENT_CREATE" | jq -r '.id // empty')

    if [ -n "$COMMENT_CREATION_ID" ]; then
        sleep 3
        curl -s -X POST "https://graph.threads.net/v1.0/$THREADS_USER_ID/threads_publish" \
            -d "creation_id=$COMMENT_CREATION_ID" \
            -d "access_token=$ACCESS_TOKEN" > /dev/null
        echo "[$(date)] コメント投稿成功" >> "$LOG_FILE"
    fi
fi

# --- Step 4: 履歴更新 ---
TIMESTAMP=$(date -u +%Y-%m-%dT%H:%M:%SZ)

# post-queue.jsonのステータス更新
jq --arg id "$POST_ID" --arg tid "$THREADS_POST_ID" --arg ts "$TIMESTAMP" \
    '.posts |= map(if .id == $id then . + {"status": "posted", "threads_post_id": $tid, "posted_at": $ts} else . end)' \
    "$QUEUE_FILE" > "$QUEUE_FILE.tmp" && mv "$QUEUE_FILE.tmp" "$QUEUE_FILE"

# post-history.jsonに追加（直近100件を保持）
HISTORY_FILE="$BASE_DIR/state/post-history.json"
jq --argjson post "$POST" --arg tid "$THREADS_POST_ID" --arg ts "$TIMESTAMP" \
    '.posts = [($post + {"threads_post_id": $tid, "posted_at": $ts, "status": "posted"})] + .posts | .posts = .posts[:100]' \
    "$HISTORY_FILE" > "$HISTORY_FILE.tmp" && mv "$HISTORY_FILE.tmp" "$HISTORY_FILE"

echo "[$(date)] 完了: $POST_ID → $THREADS_POST_ID" >> "$LOG_FILE"
