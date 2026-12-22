# Include in the HTTPS server block for the static site. Do not catch other paths.
location = /partners { return 302 /partners/; }
location = /partners/ {
    try_files /partners/index.html =404;
    types { }
    default_type text/html;
    charset utf-8;
    add_header Content-Security-Policy "default-src 'none'; img-src 'self'; script-src 'self'; style-src 'self'; connect-src 'self'; base-uri 'none'; frame-ancestors 'none'; form-action 'self'";
    add_header X-Content-Type-Options nosniff;
    add_header Cache-Control no-cache;
    add_header Referrer-Policy no-referrer;
    limit_except GET { deny all; }
}
location ~ "^/partners/icons/(?:(?:88api|infistar)\.png|(?:ethergate|apple|windows|github|arrow-right|arrow-up-right|book|chevron-right|circle-check|cube|file-pencil|plus|x)\.svg)$" {
    try_files $uri =404;
    types { image/png png; image/svg+xml svg; }
    add_header X-Content-Type-Options nosniff;
    add_header Cache-Control "public, max-age=86400";
    limit_except GET { deny all; }
}

# Retired PNG. Do not forward stale image requests to the API.
location = /partners/icons/ethergate.png {
    add_header X-Robots-Tag "noindex, noimageindex" always;
    add_header Cache-Control "no-store" always;
    return 410;
}

location ~ "^/partners/apply\.(css|js)$" {
    try_files $uri =404;
    types { text/css css; application/javascript js; }
    add_header X-Content-Type-Options nosniff;
    add_header Cache-Control no-cache;
    limit_except GET { deny all; }
}

location = /partners/apply {
    if ($request_method != POST) { return 405; }
    if ($args != "") { return 400; }
    access_log off;
    client_max_body_size 24k;
    client_body_buffer_size 32k;
    client_body_timeout 10s;
    proxy_pass_request_headers off;
    proxy_set_header Origin $http_origin;
    proxy_set_header Content-Type $content_type;
    proxy_set_header X-Intake-Source $remote_addr;
    proxy_connect_timeout 2s;
    proxy_read_timeout 8s;
    proxy_next_upstream off;
    proxy_pass http://unix:/etc/nginx/conf.d/cpa-intake.sock:/partners/apply;
}
