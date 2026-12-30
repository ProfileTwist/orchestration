# Pass the request as-is (path + query) to SoloHer's Cloudflare Pages site
set $pages_origin https://soloher.pages.dev;
proxy_pass $pages_origin;
proxy_set_header Host soloher.pages.dev;
proxy_ssl_server_name on;
proxy_ssl_name soloher.pages.dev;
proxy_http_version 1.1;
proxy_set_header Connection "";
proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
proxy_set_header X-Forwarded-Host $host;
proxy_set_header X-Forwarded-Proto https;
# Stream audio instead of buffering whole recordings in the container
proxy_buffering off;
proxy_read_timeout 60s;
