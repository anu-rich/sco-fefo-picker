# Web Gateway (Apache + InterSystems Web Gateway) in front of IRIS, with its configuration copied
# into the image instead of bind-mounted, so nothing is written to the host's working tree.
# CSP.conf and CSP.ini are copied unchanged from intersystems-community/sco-community-setup-example,
# commit 6e01194, folder webgateway/ (MIT licence, see LICENSE in this folder); the sed below removes
# their CR line endings inside the image.
FROM containers.intersystems.com/intersystems/webgateway:2026.1
COPY CSP.conf CSP.ini /webgateway-shared/
RUN sed -i 's/\r$//' /webgateway-shared/CSP.conf /webgateway-shared/CSP.ini
