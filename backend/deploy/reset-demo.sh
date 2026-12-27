#!/bin/sh
# Nightly: wipe the demo and load it fresh (cron 04:25).
docker exec drive sh -c 'python manage.py flush --noinput && rm -rf /data/media/inspections /data/media/licenses && python manage.py seed_demo'
