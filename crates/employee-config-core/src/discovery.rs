use serde::{Deserialize, Serialize};
use url::{Host, Url};

use crate::AppError;

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct ProtocolConfiguration {
    pub protocol: String,
    pub candidates: Vec<String>,
    #[serde(default)]
    pub default_model: String,
    #[serde(default)]
    pub default_source: String,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct ClientConfiguration {
    pub schema_version: u32,
    pub protocols: Vec<ProtocolConfiguration>,
}

pub(crate) fn api_base(input: &str) -> Result<Url, AppError> {
    let trimmed = input.trim();
    let mut url = Url::parse(trimmed).map_err(|_| AppError::InvalidAddress)?;
    if !url.username().is_empty()
        || url.password().is_some()
        || url.query().is_some()
        || url.fragment().is_some()
    {
        return Err(AppError::InvalidAddress);
    }
    let loopback = match url.host() {
        Some(Host::Ipv4(address)) => address.is_loopback(),
        Some(Host::Ipv6(address)) => address.is_loopback(),
        _ => false,
    };
    if url.scheme() != "https" && !(url.scheme() == "http" && loopback) {
        return Err(AppError::InvalidAddress);
    }
    if url.host_str().is_none() {
        return Err(AppError::InvalidAddress);
    }
    let path = url.path().trim_end_matches('/');
    let base = path.strip_suffix("/v1").unwrap_or(path);
    url.set_path(&format!("{base}/v1"));
    Ok(url)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn base_preserves_prefix_and_normalizes_version_once() {
        for input in ["https://example.org/org/v1/", "https://example.org/org"] {
            assert_eq!(api_base(input).unwrap().as_str(), "https://example.org/org/v1");
        }
    }

    #[test]
    fn endpoint_accepts_https_and_loopback_http() {
        assert_eq!(
            api_base("https://cpa.example.test/base/")
                .unwrap()
                .as_str(),
            "https://cpa.example.test/base/v1"
        );
        assert!(api_base("http://127.0.0.1:8788").is_ok());
        assert!(api_base("http://127.23.45.67:8788").is_ok());
        assert!(api_base("http://[::1]:8788").is_ok());
        assert!(api_base("http://localhost:8788").is_err());
        assert!(api_base("http://cpa.example.test").is_err());
    }

    #[test]
    fn endpoint_rejects_secret_bearing_or_ambiguous_urls() {
        for value in [
            "https://user:secret@example.test",
            "https://example.test?key=secret",
            "https://example.test/#fragment",
        ] {
            let error = api_base(value).unwrap_err().to_string();
            assert!(!error.contains("secret"));
            assert!(!error.contains("user"));
        }
    }
}
