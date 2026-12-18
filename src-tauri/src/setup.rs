//! An external link may suggest a public HTTPS base only. All existing
//! credential, verification and write paths stay behind user interaction.
use crate::catalog::endpoint;

pub fn address(link: &str) -> Option<String> {
    if link.len() > 800 || !link.bytes().all(|b| b.is_ascii_graphic()) { return None; }
    let value = link.strip_prefix("cpaclient://setup?url=")?;
    if value.contains(['&', '+', '#']) { return None; }
    let raw = reqwest::Url::parse(&format!("https://setup.invalid/?url={value}")).ok()?
        .query_pairs().next()?.1.into_owned();
    if raw.len() > 240 || !raw.starts_with("https://")
        || !raw.bytes().all(|c| c.is_ascii_alphanumeric() || b":/._-".contains(&c))
        || raw[8..].split('/').next()?.ends_with(':')
    { return None; }
    let canonical = endpoint(&raw).ok()?;
    let url = reqwest::Url::parse(&canonical).ok()?;
    let host = url.domain()?;
    let (_, suffix) = host.rsplit_once('.')?;
    if suffix.len() < 2 || !suffix.bytes().all(|b| b.is_ascii_alphabetic())
        || matches!(suffix, "localhost" | "local" | "localdomain" | "internal" | "lan" | "home" | "arpa")
        || !host.split('.').all(|label| {
            (1..=63).contains(&label.len()) && !label.starts_with("xn--")
                && !label.starts_with('-') && !label.ends_with('-')
                && label.bytes().all(|b| b.is_ascii_alphanumeric() || b == b'-')
        })
        || raw[8..].contains("//") || !url.path().ends_with("/v1") || url.path().ends_with("/v1/v1")
    { return None; }
    Some(canonical)
}

#[test]
fn setup_links_are_address_only() {
    let cases: Vec<(String, Option<String>)> =
        serde_json::from_str(include_str!("../../script/setup-cases.json")).unwrap();
    for (link, expected) in cases {
        assert_eq!(address(&link), expected, "{link}");
    }
}
