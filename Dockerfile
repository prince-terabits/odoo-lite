# Odoo Lite: single-process Odoo sized for a 1 GB box (Render Starter/Standard, any small VPS).
# ODOO_BRANCH=19.0 is stable; "master" is what 20/odoo tracks (pre-release, not for real business).
FROM python:3.12-slim-bookworm

ARG ODOO_BRANCH=19.0
ARG KEEP_LANGS="fr es"

RUN apt-get update && apt-get install -y --no-install-recommends \
        git gcc libpq-dev libjpeg62-turbo-dev zlib1g-dev libxml2-dev libxslt1-dev \
        postgresql-client fonts-dejavu-core wkhtmltopdf libmagic1 \
    && git clone --depth 1 --branch "$ODOO_BRANCH" https://github.com/odoo/odoo.git /opt/odoo \
    && rm -rf /opt/odoo/.git /opt/odoo/doc /opt/odoo/setup /opt/odoo/debian \
    # ponytail: python-ldap dropped (needs libldap build deps, only used by auth_ldap); re-add if you install auth_ldap
    && grep -v -i python-ldap /opt/odoo/requirements.txt > /tmp/req.txt \
    && pip install --no-cache-dir -r /tmp/req.txt \
    && apt-get purge -y gcc git && apt-get autoremove -y && rm -rf /var/lib/apt/lists/* /root/.cache \
    # Image diet (same layer, or the bytes stay in the image): i18n is ~70% of addons/.
    # Keep only KEEP_LANGS, drop test suites, precompile .pyc so a cold boot skips compiling.
    && cd /opt/odoo && find . -path '*/i18n/*.po' $(for l in $KEEP_LANGS; do printf " ! -name %s.po ! -name %s_*.po" $l $l; done) -delete \
    && find addons odoo/addons -type d \( -name tests -o -path '*/static/tests' \) -prune -exec rm -rf {} + \
    && python -m compileall -q -j0 /opt/odoo > /dev/null

COPY odoo-lite.conf /etc/odoo/odoo.conf
COPY start.sh /start.sh
RUN chmod +x /start.sh && useradd -m odoo && mkdir -p /var/lib/odoo && chown odoo /var/lib/odoo
USER odoo

CMD ["/start.sh"]
