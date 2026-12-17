# At http scope. Only the bare home path is eligible for the download page.
# Keep JSON requests, protocol upgrades and non-read requests on CLIProxyAPI.
map "$request_method:$uri:$http_upgrade:$http_accept" $cpa_show_home {
    default                             0;
    ~*^(GET|HEAD):/::.*application/json  0;
    ~^(GET|HEAD):/::                    1;
}

map $uri $cpa_home_vary {
    default "";
    /       Accept;
}
