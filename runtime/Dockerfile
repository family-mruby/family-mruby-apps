# The released Family mruby (the native Linux build) in a container, for
# running apps while they are written. No firmware is built: the .deb from
# the GitHub release is installed as it is. tools/fmrb_dev/runtime.rb builds
# this with the .deb (downloaded and checked against runtime/release.env)
# and entrypoint.sh in the build context.
#
# The .deb wants Ubuntu 26.04 (glibc 2.43, wlroots 0.19), hence the base.
FROM ubuntu:26.04

ARG FMRB_VERSION
ARG FMRB_ARCH
COPY family-mruby_${FMRB_VERSION}_${FMRB_ARCH}.deb /tmp/family-mruby.deb
# socat relays the debug server, which the package build serves on
# 127.0.0.1 only, to a port docker can publish.
RUN apt-get update -qq \
 && DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --no-install-recommends \
      /tmp/family-mruby.deb socat \
 && rm -rf /var/lib/apt/lists/* /tmp/family-mruby.deb
COPY entrypoint.sh /usr/local/bin/fmrb-apps-entrypoint
RUN chmod 755 /usr/local/bin/fmrb-apps-entrypoint

LABEL org.family-mruby.apps.runtime-version="${FMRB_VERSION}"
ENTRYPOINT ["/usr/local/bin/fmrb-apps-entrypoint"]
