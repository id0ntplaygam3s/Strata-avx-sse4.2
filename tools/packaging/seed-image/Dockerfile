# Seed image: the stock Strata app plus custom AVX-floor engine packages,
# baked in at a path the components mount does NOT shadow, and seeded into
# it on first start by seed-and-exec.sh. Whole story: docs/DEPLOY-PASCAL-AVX.md
#
# Build context must contain:
#   components/       the built packages, laid out exactly as they sit on the
#                     host: components/engine/<pkg-dir>/ and
#                     components/shapes/q4_lite/<pkg-dir>/
#                     (engine-component.json min_driver patched when the host
#                     driver is older than 575.51 - see the deploy doc)
#   seed-and-exec.sh  the wrapper next to this Dockerfile (keep them together)
#
#   docker build -t <you>/strata-pascal-avx:<app>-eng<engine> .
#
# The tag should pin the app+engine pair, e.g. 0.2.31-eng0.1.79: the seed
# packages are built against one engine release, so every upstream app or
# engine bump means rebuilding and re-pushing this image.
FROM ghcr.io/niko1221/strata:0.2.31-cuda12
COPY components/ /opt/strata-seed/
COPY seed-and-exec.sh /opt/strata/seed-and-exec.sh
RUN chmod +x /opt/strata/seed-and-exec.sh
ENTRYPOINT ["/opt/strata/seed-and-exec.sh"]
CMD ["run"]
