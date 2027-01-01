FROM nginx:1.27-alpine
ENV NGINX_ENTRYPOINT_LOCAL_RESOLVERS=1
COPY deploy/nginx.conf /etc/nginx/templates/default.conf.template
COPY index.html live.html style.css *.js /usr/share/nginx/html/
