FROM alpine:3.21

RUN apk add --no-cache bash curl jq rclone ca-certificates tzdata

COPY gopeed-rclone-sync.sh /usr/local/bin/gopeed-rclone-sync.sh
RUN chmod +x /usr/local/bin/gopeed-rclone-sync.sh

ENTRYPOINT ["/usr/local/bin/gopeed-rclone-sync.sh"]
