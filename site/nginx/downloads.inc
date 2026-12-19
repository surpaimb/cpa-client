# Include in the HTTPS server block. Inherit root from that server.
# Internal rewrite keeps the home URL and the original API proxy intact.
add_header Vary $cpa_home_vary;
if ($cpa_show_home) {
    rewrite ^/$ /downloads/ last;
}

# CPA Client download page
location = /download { return 302 /downloads/; }
location = /download/ { return 302 /downloads/; }
location = /downloads { return 302 /downloads/; }
location = /downloads/index.html { return 302 /downloads/; }

location = /downloads/ {
    try_files /releases/current/index.html /downloads/index.html =404;
    types { }
    default_type text/html;
    charset utf-8;
    add_header Vary Accept;
    add_header X-Content-Type-Options nosniff;
    add_header Cache-Control no-cache;
    add_header Referrer-Policy no-referrer;
    add_header Content-Security-Policy "default-src 'none'; img-src 'self'; script-src 'self'; style-src 'self'; base-uri 'none'; frame-ancestors 'none'; form-action 'self'";
    limit_except GET { deny all; }
}

location = /downloads/downloads.css {
    types { }
    default_type text/css;
    add_header X-Content-Type-Options nosniff;
    add_header Cache-Control no-cache;
    limit_except GET { deny all; }
}
location = /downloads/downloads.js {
    types { }
    default_type application/javascript;
    add_header X-Content-Type-Options nosniff;
    add_header Cache-Control no-cache;
    limit_except GET { deny all; }
}
location = /downloads/cpa.png {
    types { }
    default_type image/png;
    add_header X-Content-Type-Options nosniff;
    add_header Cache-Control "public, max-age=86400";
    limit_except GET { deny all; }
}
location ~ "^/downloads/links/(?:modelflare\.svg|new-api\.png|sub2api\.svg|cc-switch\.png|opencode\.svg|cherry-studio\.png)$" {
    try_files $uri =404;
    types { image/png png; image/svg+xml svg; }
    add_header X-Content-Type-Options nosniff;
    add_header Cache-Control "public, max-age=86400";
    limit_except GET { deny all; }
}
location = /downloads/update.json {
    try_files /releases/current/update.json =404;
    types { }
    default_type application/json;
    add_header X-Content-Type-Options nosniff;
    add_header Cache-Control no-store;
    limit_except GET { deny all; }
}
location = /downloads/SHA256SUMS.txt {
    try_files /releases/current/SHA256SUMS.txt /downloads/SHA256SUMS.txt =404;
    types { }
    default_type text/plain;
    add_header X-Content-Type-Options nosniff;
    add_header Cache-Control no-cache;
    limit_except GET { deny all; }
}
# Only the two published installer formats and their versioned checksums.
location ~ "^/downloads/CPA-(?<cpa_sum_version>[0-9]{1,9}\.[0-9]{1,9}\.[0-9]{1,9})-SHA256SUMS\.txt$" {
    try_files /releases/$cpa_sum_version/SHA256SUMS.txt =404;
    types { }
    default_type text/plain;
    add_header X-Content-Type-Options nosniff;
    limit_except GET { deny all; }
}

location ~ "^/downloads/(?<cpa_file>CPA-(?<cpa_version>[0-9]{1,9}\.[0-9]{1,9}\.[0-9]{1,9})-(?:macos-universal\.dmg|windows-x64-setup\.exe))$" {
    try_files /releases/$cpa_version/$cpa_file $uri =404;
    types { }
    default_type application/octet-stream;
    add_header Content-Disposition 'attachment; filename="$cpa_file"';
    add_header X-Content-Type-Options nosniff;
    limit_except GET { deny all; }
}
