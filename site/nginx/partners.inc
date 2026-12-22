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
