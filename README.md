## Gopeed + Rclone (Docker Compose)

This setup runs:
- `gopeed` (web UI/API on port `9999`)
- `rclone-sync` (polls done tasks and moves completed files to your rclone remote)

It uses your existing:
- `rclone.conf`
- `rclone_options.conf`

## Option A: Use published Gopeed image

```bash
docker compose up -d --build
```

Uses `docker-compose.yml` with image `liwei2633/gopeed`.

## Option B: Build Gopeed from zip URL

```bash
docker compose -f docker-compose.zip.yml up -d --build
```

Uses `Dockerfile.gopeed-zip` and downloads:
- `https://gopeed.com/api/download?tpl=gopeed-web-v1.9.1-linux-amd64.zip`

## Option C: Install as host services (no container)

Interactive menu command:

```bash
./argopeed
```

From menu you can:
- Install/Update host services
- Start services
- Stop services
- Restart services
- Check service status
- Uninstall services

After install, command alias-like launcher is available system-wide:

```bash
argopeed
```

This installs and manages:
- `argopeed-gopeed.service`
- `argopeed-rclone-sync.service`

## How sync works

- Every `POLL_INTERVAL` seconds, `rclone-sync` calls:
  - `GET http://gopeed:9999/api/v1/tasks?status=done`
- For each task with `status=done`, it reads filename from:
  - `name` (fallback: `meta.opts.name`)
- If file exists at `/downloads/<filename>`, it runs:
  - `rclone move /downloads/<filename> <REMOTE_PATH>`
- Processed task IDs are saved in:
  - `/state/processed_tasks.txt`

## Paths

- Gopeed downloads volume: `./downloads`
- Gopeed storage volume: `./gopeed-storage`
- Sync state volume: `./state`

## Remote path

`REMOTE_PATH` is read from `rclone_options.conf`.
Your current value is:
- `Ftp:/public_html/Aio`

You can override it in compose via env `REMOTE_PATH`.
