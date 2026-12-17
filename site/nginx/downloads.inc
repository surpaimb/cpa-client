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
    try_files /downloads/index.html =404;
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
location = /downloads/SHA256SUMS.txt {
    types { }
    default_type text/plain;
    add_header X-Content-Type-Options nosniff;
    add_header Cache-Control no-cache;
    limit_except GET { deny all; }
}
location = /downloads/CPA-0.2.2-macos-universal.dmg {
    types { }
    default_type application/octet-stream;
    add_header Content-Disposition 'attachment; filename="CPA-0.2.2-macos-universal.dmg"';
    add_header X-Content-Type-Options nosniff;
    limit_except GET { deny all; }
}

location = /downloads/CPA-0.2.2-windows-x64-setup.exe {
    types { }
    default_type application/octet-stream;
    add_header Content-Disposition 'attachment; filename="CPA-0.2.2-windows-x64-setup.exe"';
    add_header X-Content-Type-Options nosniff;
    limit_except GET { deny all; }
}
