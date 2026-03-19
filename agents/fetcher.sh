#!/bin/bash
# データ取得エージェント — 投稿のメトリクスをThreads APIから取得
# 使い方: bash agents/fetcher.sh <account_id>

set -e

BASE_DIR="$(cd "$(dirname "$0")/.." && pwd)"
ACCOUNT_ID=$1

ACCOUNT=$(jq -r ".accounts[] | select(.id == \"$ACCOUNT_ID\")" "$BASE_DIR/config/accounts.json")
ACCESS_TOKEN=$(echo "$ACCOUNT" | jq -r '.access_token')
HISTORY_FILE="$BASE_DIR/state/post-history.json"
METRICS_FILE="$BASE_DIR/state/metrics.json"
LOG_FILE="$BASE_DIR/logs/$(date +%Y-%m-%d).log"

echo "[$(date)] データ取得エージェント開始" >> "$LOG_FILE"

# 投稿履歴からThreads投稿IDを取得し、メトリクスを取得
UPDATED=0
jq -r '.posts[] | select(.threads_post_id != null and .threads_post_id != "") | .threads_post_id' "$HISTORY_FILE" 2>/dev/null | while read -r POST_ID; do

    # 既にメトリクス取得済みかチェック
    EXISTS=$(jq --arg id "$POST_ID" '[.metrics[] | select(.threads_post_id == $id)] | length' "$METRICS_FILE" 2>/dev/null || echo "0")
    if [ "$EXISTS" -gt 0 ]; then
        continue
    fi

    # Threads APIからメトリクス取得
    RESPONSE=$(curl -s "https://graph.threads.net/v1.0/$POST_ID?fields=id,text,timestamp,views,likes,replies,quotes&access_token=$ACCESS_TOKEN")

    ERROR=$(echo "$RESPONSE" | jq -r '.error // empty')
    if [ -n "$ERROR" ]; then
        echo "[$(date)] メトリクス取得エラー ($POST_ID): $(echo "$RESPONSE" | jq -r '.error.message')" >> "$LOG_FILE"
        continue
    fi

    VIEWS=$(echo "$RESPONSE" | jq -r '.views // 0')
    LIKES=$(echo "$RESPONSE" | jq -r '.likes // 0')
    REPLIES=$(echo "$RESPONSE" | jq -r '.replies // 0')
    QUOTES=$(echo "$RESPONSE" | jq -r '.quotes // 0')

    # メトリクスを記録
    jq --arg id "$POST_ID" --argjson views "$VIEWS" --argjson likes "$LIKES" \
       --argjson replies "$REPLIES" --argjson quotes "$QUOTES" \
       --arg ts "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
       '.metrics += [{"threads_post_id": $id, "views": $views, "likes": $likes, "replies": $replies, "quotes": $quotes, "fetched_at": $ts}]' \
       "$METRICS_FILE" > "$METRICS_FILE.tmp" && mv "$METRICS_FILE.tmp" "$METRICS_FILE"

    echo "[$(date)] 取得: $POST_ID (views=$VIEWS, likes=$LIKES)" >> "$LOG_FILE"

    sleep 1  # レート制限対策
done

# post-history.jsonにメトリクスをマージ
if [ -s "$METRICS_FILE" ] && [ "$(jq '.metrics | length' "$METRICS_FILE")" -gt 0 ]; then
    jq --slurpfile metrics "$METRICS_FILE" '
        .posts |= [.[] | . as $post |
            if $post.threads_post_id then
                ($metrics[0].metrics[] | select(.threads_post_id == $post.threads_post_id)) as $m |
                if $m then $post + {"views": $m.views, "likes": $m.likes, "replies": $m.replies, "quotes": $m.quotes} else $post end
            else $post end
        ]
    ' "$HISTORY_FILE" > "$HISTORY_FILE.tmp" && mv "$HISTORY_FILE.tmp" "$HISTORY_FILE"
fi

echo "[$(date)] データ取得エージェント完了" >> "$LOG_FILE"
