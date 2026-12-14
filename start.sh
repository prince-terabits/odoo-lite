#!/bin/sh
# start.sh        -> init DB if empty, then serve on $PORT
# start.sh init   -> only init, then exit (run on your laptop, not on the 512 MB box)
set -e
export MALLOC_ARENA_MAX=2   # glibc per-thread arenas bloat threaded Python by 100+ MB; caps it
DB="${ODOO_DB:-odoo}"
ODOO="python /opt/odoo/odoo-bin -c /etc/odoo/odoo.conf -d $DB --db-filter=^${DB}$"

# Marker is written last, so an init killed halfway (timeout, OOM) is redone on the next `init`.
DONE=$(psql -d "$DB" -tAc "select value from ir_config_parameter where key='odoo_lite.init_done'" 2>/dev/null || true)
if [ "$DONE" != 1 ] && [ "$1" != init ]; then
    # Serve mode never touches the schema: a host that auto-restarts (Render) would otherwise run
    # one install per restart, all racing on the same DB until each dies on lock_timeout.
    echo "Database '$DB' is not initialized. Run once: docker run ... odoo-lite /start.sh init" >&2
    exit 1
fi
if [ "$DONE" != 1 ]; then
    # One process per module: peak RAM is one module's install, not all of them at once.
    # --no-http: no web server/threads during install.
    $ODOO -i base --stop-after-init --no-http
    # No persistent disk on free hosting: keep attachments/images in Postgres.
    psql -d "$DB" -c "insert into ir_config_parameter (key, value) values ('ir_attachment.location', 'db')
                      on conflict (key) do update set value = 'db'"
    for m in $(echo "${ODOO_MODULES:-}" | tr ',' ' '); do
        $ODOO -i "$m" --stop-after-init --no-http
    done
    # Pre-build JS/CSS bundles into the DB. Built lazily on first page load they cost ~4 s and
    # push the web process from ~140 MB to ~300 MB (measured), which it never gives back.
    python /opt/odoo/odoo-bin shell -c /etc/odoo/odoo.conf -d "$DB" --no-http <<'EOF'
for b in ('web.assets_web', 'web.assets_web_print', 'web.assets_frontend'):
    bundle = env['ir.qweb']._get_asset_bundle(b)
    bundle.js(); bundle.css()
env.cr.commit()
EOF
    psql -d "$DB" -c "insert into ir_config_parameter (key, value) values ('odoo_lite.init_done', '1')
                      on conflict (key) do update set value = '1'"
fi
[ "$1" = "init" ] && exit 0

exec $ODOO --http-port="${PORT:-8069}"
