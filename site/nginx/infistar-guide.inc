# Include in the CPA HTTPS server with the static site's root.
location = /guides/infistar { return 302 /guides/infistar/; }
location = /guides/infistar/ {
    try_files /guides/infistar/index.html =404;
    types { }
    default_type text/html;
    charset utf-8;
    add_header Content-Security-Policy "default-src 'none'; img-src 'self'; style-src 'self'; base-uri 'none'; frame-ancestors 'none'; form-action 'none'";
    add_header X-Content-Type-Options nosniff;
    add_header Cache-Control no-cache;
    add_header Referrer-Policy no-referrer;
    limit_except GET { deny all; }
}
location ~ "^/guides/infistar/(?:guide\.css|tools\.png|configured\.png)$" {
    try_files $uri =404;
    types { text/css css; image/png png; }
    add_header X-Content-Type-Options nosniff;
    add_header Cache-Control no-cache;
    limit_except GET { deny all; }
}
