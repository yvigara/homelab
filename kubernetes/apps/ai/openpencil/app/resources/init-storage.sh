#!/bin/sh
# Creates the bucket and a user that can reach nothing else. Safe to re-run.
set -eu

until rc alias set rustfs http://rustfs.storage.svc.cluster.local:9000 "$RUSTFS_ROOT_USER" "$RUSTFS_ROOT_PASSWORD" >/dev/null 2>&1; do
  echo "waiting for rustfs..."
  sleep 2
done

rc mb --ignore-existing rustfs/openpencil-files
rc admin policy create rustfs openpencil /config/s3-policy.json
rc admin user add rustfs "$S3_ACCESS_KEY_ID" --secret-from-env S3_SECRET_ACCESS_KEY
rc admin policy attach rustfs openpencil --user "$S3_ACCESS_KEY_ID"
