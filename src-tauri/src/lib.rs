#[cfg(windows)]
mod catalog;
#[cfg(windows)]
mod setup;
#[cfg(windows)]
mod claude;
#[cfg(windows)]
mod desktop;
#[cfg(windows)]
mod tools;
#[cfg(windows)]
mod detection;
#[cfg(windows)]
mod profile;
#[cfg(windows)]
mod storage;
#[cfg(windows)]
mod updates;
#[cfg(windows)]
mod first_launch;
#[cfg(windows)]
pub use desktop::run;

#[cfg(not(windows))]
pub fn run() {
    eprintln!("CPA 0.2 for Windows requires Windows");
}
